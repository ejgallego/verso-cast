import React from "react";
import { renderPage, usePage } from "../../js/preview.mjs";

// Demo chrome, not part of the headless acquisition API.
const headerStyle = { display: "flex", alignItems: "center", gap: "1em", position: "sticky",
  top: 0, zIndex: 1, colorScheme: "light dark",
  background: "var(--vscode-editor-background, light-dark(#ffffff, #0d1117))", padding: ".5em 0" };
const statusStyle = { margin: 0, minWidth: 0, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" };
const noteStyle = { margin: "6px 0 0", fontSize: "0.85em",
  color: "var(--vscode-descriptionForeground, light-dark(#57606a, #9198a1))" };
const historyLength = 6;
const timingNotes = ["React render/commit time is excluded; use npm run bench:render for renderer costs."];

function kilobytes(bytes) {
  const tenths = Math.floor((bytes + 50) / 100);
  return `${Math.floor(tenths / 10)}.${tenths % 10} kB`;
}

export function PanelView({ bridge, state }) {
  const [debug, setDebug] = React.useState(false);
  const [report, setReport] = React.useState({ samples: [], details: [], notes: timingNotes });
  const recorded = React.useRef({ lastId: null, count: 0 });
  React.useEffect(() => {
    const update = state.lastUpdate;
    if (!update || update.id === recorded.current.lastId) return;
    recorded.current.lastId = update.id;
    const index = recorded.current.count++;
    const base = index === 0 ? "initial" : `edit ${index}`;
    const sample = update.ok ? { label: base, phases: update.phases } :
      { label: `${base} (${update.kind || "failed"})`, phases: [] };
    setReport(previous => ({
      ...previous,
      samples: [sample, ...previous.samples].slice(0, historyLength),
      details: update.ok ? [["payload", kilobytes(update.bytes)]] : previous.details,
    }));
  }, [state.lastUpdate]);
  const message = state.status.kind === "loading" ? "Loading page…" :
    state.status.kind === "error" ? state.status.message :
    state.status.kind === "idle" ? "Waiting for a page…" : "";
  return React.createElement("section", { "data-cast-preview-current": state.matchesSelection },
    React.createElement("header", { "data-cast-preview-shell": true, style: headerStyle },
      React.createElement("label", { style: { whiteSpace: "nowrap" } },
        React.createElement("input", { type: "checkbox", checked: debug,
          onChange: event => setDebug(event.target.checked) }), " Debug"),
      React.createElement("p", { role: "status", title: message, style: statusStyle }, message)),
    debug && React.createElement("div", { "data-cast-debug": true },
      React.createElement("p", { style: noteStyle },
        "Whole checked page · raw document · no website traversal"),
      bridge.debugPanel && React.createElement(bridge.debugPanel, { reportJson: JSON.stringify(report) })),
    renderPage(bridge, state, { debug }));
}

export function PreviewPanel({ selection, decode, view, debugPanel }) {
  const state = usePage(selection, decode);
  return React.createElement(PanelView, { bridge: { view, debugPanel }, state });
}
