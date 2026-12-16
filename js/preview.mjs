// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createElement, useEffect, useLayoutEffect, useRef, useState } from "react";

/** The host owns selection.signal: abort it before replacing a selection or
 * stopping its execution owners. Selection is immutable and cursor-independent.
 * expectedVersion is exact when known. A host may supply a live minVersion
 * to reject older replies across retries when the exact version is unknown.
 * This hook owns only the request; its cleanup works without a live Lean runtime.
 * decode(session, signal, reply) receives the original selection signal, not the
 * composed request signal, and returns {ok, value?, error?}; value is opaque Lean data.
 * An optional selection.notifiedAt is the host's performance.now() reading of the
 * edit that produced the selection; lastUpdate.times carries it with this hook's
 * request, reply and decode readings, so a host can time edit → content.
 * previousGood is the last successful page of an earlier version of the same
 * file, kept for change marking: it retains one more decoded page.
 * Decoded pages are opaque data of the decoder's own runtime, so only pages from
 * the current decode are returned: after a decoder (bridge) replacement, lastGood
 * and previousGood are null until the new decoder accepts a page.
 */
let nextUpdateId = 0;

function serverTiming(reply) {
  if (!Array.isArray(reply?.timing)) return [];
  return reply.timing.filter(phase => phase && typeof phase.key === "string" &&
    typeof phase.label === "string" && Number.isFinite(phase.nanos) && phase.nanos >= 0)
    .map(phase => ({ key: phase.key, label: phase.label, nanos: Math.round(phase.nanos) }));
}

function utf8Bytes(text) {
  return new Blob([text]).size;
}

function acceptsVersion(selection, version) {
  return Number.isSafeInteger(version) && version >= 0 &&
    (selection.expectedVersion === undefined || version === selection.expectedVersion) &&
    (selection.minVersion === undefined || version >= selection.minVersion);
}

export function usePage(selection, decode) {
  const committed = useRef(null);
  const [state, setState] = useState({ selection: null, decode: null, lastGood: null,
    previousGood: null, lastUpdate: null, status: { kind: "idle" } });
  useLayoutEffect(() => {
    committed.current = { selection, decode };
    return () => { committed.current = null; };
  }, [selection, decode]);

  useEffect(() => {
    if (!selection || selection.signal.aborted) return;
    const controller = new AbortController();
    let live = true;
    const current = () => live && !controller.signal.aborted &&
      !selection.signal.aborted && committed.current?.selection === selection && committed.current.decode === decode;
    const publish = (update, version) => {
      const valid = () => current() && (version === undefined || acceptsVersion(selection, version));
      if (!valid()) return;
      setState(previous => valid() ? { ...update(previous), selection, decode } : previous);
    };
    const failed = (message, kind = "failed") => publish(previous => ({ ...previous,
      lastUpdate: { id: ++nextUpdateId, ok: false, kind, phases: [] },
      status: { kind: "error", message } }));
    const cleanup = () => { live = false; controller.abort(); };
    try {
      const requestSignal = AbortSignal.any([selection.signal, controller.signal]);
      publish(previous => ({ ...previous, status: { kind: "loading" } }));
      const notified = Number.isFinite(selection.notifiedAt) ? selection.notifiedAt : undefined;
      const requested = performance.now();
      const params = selection.expectedVersion === undefined ? {} :
        { expectedVersion: selection.expectedVersion };
      const request = selection.session.call("VersoCast.Manual.Preview.Server.document", params,
        { abortSignal: requestSignal });
      Promise.resolve(request).then(reply => {
        if (!current()) return;
        const received = performance.now();
        if (reply?.uri !== selection.uri || !acceptsVersion(selection, reply.version) ||
            typeof reply.documentJson !== "string" || typeof reply.sourceMapJson !== "string" ||
            typeof reply.hasErrors !== "boolean" ||
            !reply.snapshotRef || typeof reply.snapshotRef !== "object") {
          failed("Preview reply does not match the requested page/version", "invalid");
          return;
        }
        const result = decode(selection.session, selection.signal, reply);
        const decoded = performance.now();
        const decodeMs = Math.max(0, decoded - received);
        // Decoding may call foreign code; invalidation/reentry must still win.
        if (!current() || !acceptsVersion(selection, reply.version)) return;
        if (!result.ok) { failed(`Invalid manual preview: ${result.error}`, "invalid"); return; }
        const phases = [...serverTiming(reply),
          { key: "decode", label: "Decode", nanos: Math.round(decodeMs * 1e6) }];
        const lastUpdate = { id: ++nextUpdateId, ok: true, version: reply.version,
          bytes: utf8Bytes(reply.documentJson), phases, times: { notified, requested, received, decoded } };
        const lastGood = { selection, decode, value: result.value, version: reply.version };
        publish(previous => {
          const prior = previous.lastGood?.decode === decode &&
            previous.lastGood.selection.uri === selection.uri ? previous.lastGood : null;
          // A refetch of the same version keeps comparing with the version before it.
          const previousGood = !prior ? null : prior.version !== reply.version ? prior :
            previous.previousGood;
          return { lastGood, previousGood, lastUpdate, status: { kind: "ready" } };
        }, reply.version);
      }, error => {
        if (!current()) return;
        const message = error?.code === -32602 && typeof error.message === "string" ? error.message.trim() : "";
        failed(message || "Could not load this page. Showing the last successful preview, if any.");
      })
        .catch(error => {
          // A thrown decoder/runtime error is not malformed document input.
          publish(previous => ({ ...previous, status: { kind: "fatal", error } }));
        });
    } catch (error) {
      const selected = current();
      cleanup(); // rollback even when session.call throws before returning a Promise
      if (selected) setState(previous => ({ ...previous, selection, decode, status: { kind: "error",
        message: "Could not start the preview request" } }));
    }
    return cleanup;
  }, [selection, decode]);

  const matchesRequest = state.selection === selection && state.decode === decode;
  if (matchesRequest && state.status.kind === "fatal") throw state.status.error;
  const matchesSelection = !!selection && !selection.signal.aborted && matchesRequest &&
    state.lastGood?.selection === selection && state.status.kind === "ready" &&
    acceptsVersion(selection, state.lastGood.version);
  const status = !selection ? { kind: "idle" } : !matchesRequest ? { kind: "loading" } : state.status;
  // Another runtime's page must never reach this decoder's view.
  const own = page => page?.decode === decode ? page : null;
  return { lastGood: own(state.lastGood), previousGood: own(state.previousGood), lastUpdate: state.lastUpdate,
    status, matchesSelection };
}

/** Opaque Lean data is forwarded unchanged; native React owns its reachability.
 * cursor, an LSP {line, character} in the displayed page's version, outlines the
 * block or heading there. highlightChanges marks the blocks that changed from
 * state.previousGood. */
export function renderPage(bridge, state, { debug = false, cursor = null, highlightChanges = false } = {}) {
  if (!state.lastGood) return null;
  const data = state.lastGood.value;
  // The view treats a missing `previous` or cursor as none.
  return createElement(bridge.view, {
    data, previous: highlightChanges ? state.previousGood?.value : undefined,
    matchesSelection: state.matchesSelection, debug,
    cursorLine: cursor?.line, cursorCharacter: cursor?.character,
  });
}
