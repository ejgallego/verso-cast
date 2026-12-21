// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createElement, useInsertionEffect, useLayoutEffect, useMemo, useRef } from "react";
import { clock, nanos } from "./preview-document.mjs";

export { createPreviewDocument } from "./preview-document.mjs";
export { PreviewPanel, PreviewContent, PreviewTiming } from "./preview-panel.mjs";

function attemptFor(selection, committed) {
  if (!selection || selection.signal.aborted) return { selection: null };
  let live = false;
  const attempt = {
    selection,
    current: () => live && committed.current === attempt && !selection.signal.aborted,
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

function Display({ host, state, retryOnIdle }) {
  const { owner, selection, panel, ...props } = host;
  useLayoutEffect(() => {
    if (state.matchesSelection) owner?.commit(selection, state.lastGood.version);
    else if (retryOnIdle) owner?.retryOnIdle(selection);
  }, [owner, selection, state.matchesSelection, state.lastGood, retryOnIdle]);
  return createElement(panel, { ...props, state });
}

/** One stable Lean page type per runtime. A new type remounts all its hooks.
 * The owner observes the editor above the widget, even during loading. */
export function Preview({ page: Page, ...host }) {
  const committed = useRef(null);
  const { selection } = host;
  const attempt = useMemo(() => attemptFor(selection, committed), [selection, Page]);
  // Retire removed attempts before layout effects can deliver a reply.
  // Suspense disconnects layout effects on hide but keeps insertion effects.
  // Only change the ref here. Aborting can notify hosts synchronously.
  useInsertionEffect(() => {
    committed.current = attempt;
    return () => { if (committed.current === attempt) committed.current = null; };
  }, [attempt]);
  return createElement(Page, { host, attempt, clock, display: Display });
}
