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

function kilobytes(bytes) {
  const tenths = Math.floor((bytes + 50) / 100);
  return `${Math.floor(tenths / 10)}.${tenths % 10} kB`;
}

const nanos = ms => Math.round(ms * 1e6);

/** Partition one update from its start (the edit notification, else the request)
 * to the commit that showed it, as consecutive phases. The total is measured on
 * its own; an inconsistent sample falls back to the server phases, with a warning. */
export function measure(update, committed, first) {
  const { notified, requested, received, decoded } = update.times ?? {};
  const server = update.phases.filter(phase => phase.key !== "decode");
  const serverNanos = server.reduce((sum, phase) => sum + phase.nanos, 0);
  const start = notified ?? requested;
  const label = `${notified !== undefined ? "Last edit" : first ? "Initial preview" : "Refresh"} · v${update.version}`;
  const ordered = [start, requested, received, decoded, committed].every(Number.isFinite) &&
    start <= requested && requested <= received && received <= decoded && decoded <= committed;
  if (!ordered || serverNanos > nanos(received - requested))
    return { measurement: { label, span: "server only", phases: server,
      about: "Only the phases measured by the server are included. Browser timings were inconsistent." },
      warning: "Browser readings were inconsistent with the server's; showing the server phases." };
  const phases = [
    ...(notified !== undefined ? [{ key: "lean", label: "Lean", nanos: nanos(requested - notified) }] : []),
    ...server,
    { key: "transport", label: "Transfer", nanos: nanos(received - requested) - serverNanos },
    { key: "decode", label: "Decode", nanos: nanos(decoded - received) },
    { key: "render", label: "Render", nanos: nanos(committed - decoded) }];
  return {
    measurement: { label, span: notified !== undefined ? "edit → commit" : "request → commit",
      phases, total: nanos(committed - start),
      about: notified !== undefined
        ? "From the edit notification to the React commit that shows the page. Lean runs until Lean reports the file processed and the page is requested: elaboration, the kernel check and progress reporting. Keystroke-to-notification and paint are not measured."
        : "From the request to the React commit that shows the page. Earlier elaboration is not measured; the request waits for nothing that Lean already finished." } };
}

// Updates shown in the trend strip.
const trendLength = 30;

// The timing outlives the page render: recording it must not re-render the document.
function createTimingStore() {
  let value = { measurement: null, details: [], notes: [], history: [] };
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

const toggle = (label, checked, set, title) => React.createElement("label", { style: { whiteSpace: "nowrap" }, title },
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

/** Double-click a block to reveal its source in the editor, as in VS Code's
 * Markdown preview. Links and controls keep their own clicks; nested content
 * reveals its enclosing top-level block. A stale page is not mapped. */
function revealOnDoubleClick(bridge, state, reveal) {
  return event => {
    if (!reveal || !bridge.locate || !state.lastGood || !state.matchesSelection) return;
    if (!(event.target instanceof Element)) return;
    if (event.target.closest("a, button, input, select, textarea, summary")) return;
    // The bridge resolves fragments. If an embedded renderer uses an unmapped
    // path, keep looking for a mapped block in the enclosing document.
    for (let node = event.target.closest("article [data-verso-block]"); node;
        node = node.parentElement?.closest("article [data-verso-block]")) {
      const located = bridge.locate(state.lastGood.value, node.getAttribute("data-verso-block"));
      if (located.found) { reveal(located.range); return; }
    }
  };
}

export function PanelView({ bridge, state, position, reveal, retry }) {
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
    const { measurement, warning } = measure(update, performance.now(), recorded.current.completed++ === 0);
    const total = measurement.total ?? measurement.phases.reduce((sum, phase) => sum + phase.nanos, 0);
    store.set({ measurement, details: [["payload", kilobytes(update.bytes)]], notes: warning ? [warning] : [],
      history: [...previous.history, { label: measurement.label, total }].slice(-trendLength) });
  }, [state.lastUpdate, store]);
  const message = retry ? "Lean could not finish checking this file." :
    state.status.kind === "loading" ? "Loading page…" :
    state.status.kind === "error" ? state.status.message :
    state.status.kind === "idle" ? "Waiting for a page…" : "";
  return React.createElement("section", { ref: section, "data-cast-preview": true,
    "data-cast-preview-current": state.matchesSelection, onDoubleClick: revealOnDoubleClick(bridge, state, reveal) },
    React.createElement("style", null, followStyle),
    // Debug stays pinned with the controls, so the document scrolls beneath it.
    React.createElement("header", { ref: header, "data-cast-preview-shell": true, style: headerStyle },
      React.createElement("div", { style: controlsStyle },
        retry && React.createElement("button", { type: "button", onClick: retry }, "Retry"),
        toggle("Debug", debug, setDebug, "Timing of the whole checked page, decoded from the raw document without website traversal"),
        toggle("Follow cursor", followCursor, setFollowCursor),
        debug && toggle("Highlight changes", highlightChanges, setHighlightChanges)),
      React.createElement("p", { role: "status", title: message, style: statusStyle }, message),
      debug && React.createElement("div", { "data-cast-debug": true },
        React.createElement(TimingPanel, { store, debugPanel: bridge.debugPanel }))),
    renderPage(bridge, state, { debug, cursor: followCursor ? cursor : null,
      highlightChanges: debug && highlightChanges }));
}

export function PreviewPanel({ owner, processing, selection, position, request, decode, view, locate, debugPanel, reveal }) {
  const state = usePage(selection, decode, request);
  React.useLayoutEffect(() => {
    if (state.matchesSelection) owner.commit(selection, state.lastGood.version);
    else if (state.status.kind === "error") owner.reject(selection);
  }, [owner, selection, state.matchesSelection, state.lastGood, state.status.kind]);
  return React.createElement(PanelView, { retry: processing === "failed" ? owner.refresh : undefined,
    bridge: { view, locate, debugPanel }, state, position, reveal });
}
