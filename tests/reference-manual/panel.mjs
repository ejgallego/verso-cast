import React from "react";
import { renderPage, usePage } from "../../js/preview.mjs";

// Demo chrome, not part of the headless acquisition API.
// Controls wrap in a narrow infoview; the status keeps its own one-line row so
// loading feedback never moves the document.
const headerStyle = { display: "grid", gap: ".25em", position: "sticky",
  top: 0, zIndex: 1, colorScheme: "light dark",
  background: "var(--vscode-editor-background, light-dark(#ffffff, #0d1117))", padding: ".5em 0" };
const controlsStyle = { display: "flex", flexWrap: "wrap", alignItems: "center", gap: ".25em 1em" };
const statusStyle = { margin: 0, minWidth: 0, height: "1.4em", lineHeight: "1.4em",
  whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" };
const noteStyle = { margin: "6px 0 0", fontSize: "0.85em",
  color: "var(--vscode-descriptionForeground, light-dark(#57606a, #9198a1))" };

function kilobytes(bytes) {
  const tenths = Math.floor((bytes + 50) / 100);
  return `${Math.floor(tenths / 10)}.${tenths % 10} kB`;
}

const nanos = ms => Math.round(ms * 1e6);

/** Partition one update from its start (the edit notification, else the request)
 * to the commit that showed it, as consecutive phases. The total is measured on
 * its own; an inconsistent sample falls back to the server phases. */
export function measure(update, committed, first) {
  const { notified, requested, received, decoded } = update.times ?? {};
  const server = update.phases.filter(phase => phase.key !== "decode");
  const serverNanos = server.reduce((sum, phase) => sum + phase.nanos, 0);
  const start = notified ?? requested;
  const label = `${notified !== undefined ? "Last edit" : first ? "Initial preview" : "Refresh"} · v${update.version}`;
  const ordered = [start, requested, received, decoded, committed].every(Number.isFinite) &&
    start <= requested && requested <= received && received <= decoded && decoded <= committed;
  if (!ordered || serverNanos > nanos(received - requested))
    return { measurement: { label, span: "server phases only", phases: server },
      note: "The browser readings were inconsistent with the server's; showing the server phases." };
  const phases = [
    ...(notified !== undefined ? [{ key: "lean", label: "Lean processing", nanos: nanos(requested - notified) }] : []),
    ...server,
    { key: "transport", label: "Transport", nanos: nanos(received - requested) - serverNanos },
    { key: "decode", label: "Decode", nanos: nanos(decoded - received) },
    { key: "render", label: "Render / commit", nanos: nanos(committed - decoded) }];
  return {
    measurement: { label, span: notified !== undefined ? "edit → content committed" : "request → content committed",
      phases, total: nanos(committed - start) },
    note: notified !== undefined
      ? "Lean processing runs from the edit notification until Lean reports the file processed and the page is requested: elaboration, the kernel check and progress reporting. Keystroke-to-notification and paint are not measured."
      : "Earlier elaboration is not measured; the request waits for nothing that Lean already finished." };
}

// The timing outlives the page render: recording it must not re-render the document.
function createTimingStore() {
  let value = { measurement: null, details: [], notes: [] };
  const listeners = new Set();
  return {
    get: () => value,
    set(next) { value = next; for (const listener of listeners) listener(); },
    subscribe(listener) { listeners.add(listener); return () => listeners.delete(listener); },
  };
}

function TimingPanel({ store, debugPanel }) {
  const report = React.useSyncExternalStore(store.subscribe, store.get);
  return debugPanel ? React.createElement(debugPanel, { reportJson: JSON.stringify(report) }) : null;
}

const toggle = (label, checked, set) => React.createElement("label", { style: { whiteSpace: "nowrap" } },
  React.createElement("input", { type: "checkbox", checked, onChange: event => set(event.target.checked) }), ` ${label}`);

/** The cursor to follow. While the displayed page is current it is the editor's;
 * during an edit it stays where it was, since newer positions address a version
 * the page does not show. Held in state with React's adjust-during-render pattern. */
function useFollowedCursor(position, current) {
  const [held, setHeld] = React.useState(null);
  const line = position?.line, character = position?.character;
  if (current && Number.isInteger(line) && Number.isInteger(character) &&
      (held?.line !== line || held?.character !== character)) {
    const cursor = { line, character };
    setHeld(cursor);
    return cursor;
  }
  return held;
}

// Followed blocks scroll clear of the sticky header, whose height the panel measures.
const followStyle = `[data-cast-preview] .vir-verso-block-focused {
  scroll-margin-top: calc(var(--cast-shell-height, 0px) + .5em); scroll-margin-bottom: .5em; }`;

export function PanelView({ bridge, state, position }) {
  const [debug, setDebug] = React.useState(false);
  const [followCursor, setFollowCursor] = React.useState(true);
  const [highlightChanges, setHighlightChanges] = React.useState(false);
  const cursor = useFollowedCursor(position, state.matchesSelection);
  const section = React.useRef(null), header = React.useRef(null), followed = React.useRef(null);
  // After each commit, bring a newly outlined block into view without moving focus.
  React.useEffect(() => {
    const node = section.current?.querySelector("article .vir-verso-block-focused") ?? null;
    if (node === followed.current) return;
    followed.current = node;
    if (!node) return;
    section.current.style.setProperty("--cast-shell-height", `${header.current?.offsetHeight ?? 0}px`);
    node.scrollIntoView({ block: "nearest" });
  });
  const [store] = React.useState(createTimingStore);
  const recorded = React.useRef({ lastId: null, completed: 0 });
  // Runs after the commit that shows this update's page: the measurement's end.
  React.useEffect(() => {
    const update = state.lastUpdate;
    if (!update || update.id === recorded.current.lastId) return;
    recorded.current.lastId = update.id;
    const previous = store.get();
    if (!update.ok) {
      store.set({ ...previous, details: [...previous.details.filter(([key]) => key !== "last update"),
        ["last update", update.kind || "failed"]] });
      return;
    }
    const { measurement, note } = measure(update, performance.now(), recorded.current.completed++ === 0);
    store.set({ measurement, details: [["payload", kilobytes(update.bytes)]], notes: [note] });
  }, [state.lastUpdate, store]);
  const message = state.status.kind === "loading" ? "Loading page…" :
    state.status.kind === "error" ? state.status.message :
    state.status.kind === "idle" ? "Waiting for a page…" : "";
  return React.createElement("section", { ref: section, "data-cast-preview": true,
    "data-cast-preview-current": state.matchesSelection },
    React.createElement("style", null, followStyle),
    React.createElement("header", { ref: header, "data-cast-preview-shell": true, style: headerStyle },
      React.createElement("div", { style: controlsStyle },
        toggle("Debug", debug, setDebug),
        toggle("Follow cursor", followCursor, setFollowCursor)),
      React.createElement("p", { role: "status", title: message, style: statusStyle }, message)),
    debug && React.createElement("div", { "data-cast-debug": true },
      React.createElement("div", { style: controlsStyle },
        toggle("Highlight changes", highlightChanges, setHighlightChanges)),
      React.createElement("p", { style: noteStyle },
        "Whole checked page · raw document · no website traversal"),
      React.createElement(TimingPanel, { store, debugPanel: bridge.debugPanel })),
    renderPage(bridge, state, { debug, cursor: followCursor ? cursor : null,
      highlightChanges: debug && highlightChanges }));
}

export function PreviewPanel({ selection, position, decode, view, debugPanel }) {
  const state = usePage(selection, decode);
  return React.createElement(PanelView, { bridge: { view, debugPanel }, state, position });
}
