// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createElement, useInsertionEffect, useLayoutEffect, useMemo, useRef } from "react";
import { acceptsVersion, browserNow } from "./preview-document.mjs";

export function useCommit(committed, token) {
  // Retire the token on replacement or removal before other layout effects
  // can deliver a reply. Suspense disconnects layout effects on hide, but
  // keeps insertion effects. Only touch the ref here: abort can notify hosts
  // synchronously and must stay in passive cleanup.
  useInsertionEffect(() => {
    committed.current = token;
    return () => { if (committed.current === token) committed.current = null; };
  }, [token]);
}

// Timing is optional. Lean checks the range of every nanosecond reading.
const nanos = ms => Number.isFinite(ms) ? Math.round(ms * 1e6) : undefined;
const clock = () => nanos(browserNow());

function attemptFor(selection, committed) {
  if (!selection || selection.signal.aborted) return { selection: null };
  let live = false;
  const attempt = {
    selection,
    current: () => live && committed.current === attempt && !selection.signal.aborted,
    eligible: version => !selection.signal.aborted && acceptsVersion(selection, version),
    // Only the native setup and its cleanup may outlive the interpreter.
    start: (setup, failed) => () => {
      if (selection.signal.aborted) return;
      live = true;
      attempt.notified = nanos(selection.notifiedAt);
      attempt.requested = clock();
      let cleanup;
      try { cleanup = setup(); }
      catch { if (attempt.current()) failed(); }
      return () => { live = false; cleanup?.(); };
    },
  };
  return attempt;
}

function Display({ host, state }) {
  const { owner, selection, panel, ...props } = host;
  useLayoutEffect(() => {
    if (state.matchesSelection) owner?.commit(selection, state.lastGood.version);
    else if (state.status.kind === "error") owner?.reject(selection);
  }, [owner, selection, state.matchesSelection, state.lastGood, state.status.kind]);
  return createElement(panel, { ...props, state });
}

/** One stable Lean page type per runtime. A new type remounts all its hooks.
 * The owner observes the editor above the widget, even during loading. */
export function Preview({ page: Page, ...host }) {
  const committed = useRef(null);
  const { selection } = host;
  const attempt = useMemo(() => attemptFor(selection, committed), [selection, Page]);
  useCommit(committed, attempt);
  return createElement(Page, { host, attempt, clock, display: Display });
}

/** Mount in the header even when hidden, so each committed update is timed. */
export function PreviewTiming({ state, visible }) {
  return state.timing ? createElement(state.timing, { clock, visible: !!visible, update: state.update }) : null;
}

/** Opaque Lean data is forwarded unchanged; native React owns its reachability.
 * cursor, an LSP {line, character} in the displayed page's version, outlines the
 * block or heading there. highlightChanges marks the blocks that changed from
 * state.previousGood. */
export function pageElement(view, state, { debug = false, cursor = null, highlightChanges = false } = {}) {
  if (!state.lastGood) return null;
  const data = state.lastGood.value;
  // The view treats a missing `previous` or cursor as none.
  return createElement(view, {
    data, previous: highlightChanges ? state.previousGood?.value : undefined,
    matchesSelection: state.matchesSelection, debug,
    cursorLine: cursor?.line, cursorCharacter: cursor?.character,
  });
}

/** Render using the view of the same Lean runtime as the accepted page. */
export function PreviewContent({ state, ...options }) {
  return pageElement(state.view, state, options);
}
