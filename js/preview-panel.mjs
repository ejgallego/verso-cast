// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import React, { createElement } from "react";
import { clock } from "./preview-document.mjs";

/** Mount in the header even when hidden, so each committed update is timed. */
export function PreviewTiming({ state, visible }) {
  return state.timing ? createElement(state.timing, { clock, visible: !!visible, update: state.update }) : null;
}

/** Opaque Lean data is forwarded unchanged; native React owns its reachability.
 * cursor, an LSP {line, character} in the displayed page's version, outlines the
 * block or heading there. highlightChanges marks the blocks that changed from
 * state.previousGood. */
export function PreviewContent({ state, debug = false, cursor = null, highlightChanges = false }) {
  if (!state.lastGood) return null;
  const data = state.lastGood.value;
  // The view treats a missing `previous` or cursor as none.
  return createElement(state.view, {
    data, previous: highlightChanges ? state.previousGood?.value : undefined,
    matchesSelection: state.matchesSelection, debug,
    cursorLine: cursor?.line, cursorCharacter: cursor?.character,
  });
}

const headerStyle = { display: "grid", gap: ".25em", position: "sticky",
  top: 0, zIndex: 1, colorScheme: "light dark",
  background: "var(--vscode-editor-background, light-dark(#ffffff, #0d1117))", padding: ".5em 0" };
const controlsStyle = { display: "flex", flexWrap: "wrap", alignItems: "center", gap: ".25em 1em" };
const statusStyle = { margin: 0, minWidth: 0, height: "1.4em", lineHeight: "1.4em",
  whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" };

const toggle = (label, checked, set, title) => createElement("label", { style: { whiteSpace: "nowrap" }, title },
  createElement("input", { type: "checkbox", checked, onChange: event => set(event.target.checked) }), ` ${label}`);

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
function revealOnDoubleClick(locate, state, reveal) {
  return event => {
    if (!reveal || !locate || !state.lastGood || !state.matchesSelection) return;
    if (!(event.target instanceof Element)) return;
    if (event.target.closest("a, button, input, select, textarea, summary")) return;
    // The bridge resolves fragments. If an embedded renderer uses an unmapped
    // path, keep looking for a mapped block in the enclosing document.
    for (let node = event.target.closest("article [data-verso-block]"); node;
        node = node.parentElement?.closest("article [data-verso-block]")) {
      const located = locate(state.lastGood.value, node.getAttribute("data-verso-block"));
      if (located.found) { reveal(located.range); return; }
    }
  };
}

/** Default preview controls. Hosts can customize recovery and diagnostics
 * while sharing cursor tracking, timing and navigation to source. */
export function PreviewPanel({ bridge, state, position, reveal, retry,
  retryLabel = "Retry", pageErrorTitle = "Page has Lean errors" }) {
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
  const pageHasErrors = state.matchesSelection && state.lastGood.hasErrors;
  const message = retry ? "Lean could not finish checking this file." :
    state.status.kind === "loading" ? "Loading page…" :
    state.status.kind === "error" ? state.status.message :
    state.status.kind === "idle" ? "Waiting for a page…" :
    pageHasErrors ? "Page has Lean errors" : "";
  return createElement("section", { ref: section, "data-cast-preview": true,
    "data-cast-preview-current": state.matchesSelection,
    "data-cast-page-errors": pageHasErrors ? "true" : undefined,
    onDoubleClick: revealOnDoubleClick(bridge?.locate, state, reveal) },
    createElement("style", null, followStyle),
    // Debug stays pinned with the controls, so the document scrolls beneath it.
    createElement("header", { ref: header, "data-cast-preview-shell": true, style: headerStyle },
      createElement("div", { style: controlsStyle },
        retry && createElement("button", { type: "button", onClick: retry }, retryLabel),
        toggle("Debug", debug, setDebug, "Timing of the whole checked page, decoded from the raw document without website traversal"),
        toggle("Follow cursor", followCursor, setFollowCursor),
        debug && toggle("Highlight changes", highlightChanges, setHighlightChanges)),
      createElement("p", { role: "status", title: pageHasErrors ? pageErrorTitle : message, style: statusStyle }, message),
      createElement(PreviewTiming, { state, visible: debug })),
    createElement(PreviewContent, { state, debug, cursor: followCursor ? cursor : null,
      highlightChanges: debug && highlightChanges }));
}
