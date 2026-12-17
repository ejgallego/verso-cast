// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createElement, useEffect, useInsertionEffect, useMemo, useRef, useState } from "react";
import { acceptsVersion } from "./preview-document.mjs";
export { createPreviewDocument } from "./preview-document.mjs";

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

// Hosts without a VIR bridge can use the same hook and a native decoder.
function nativeRequest(session, signal, { params, resolve, reject }) {
  return () => {
    const controller = new AbortController();
    try {
      const abortSignal = AbortSignal.any([signal, controller.signal]);
      const pending = session.call("VersoCast.Manual.Preview.Server.document", params, { abortSignal });
      Promise.resolve(pending).then(
        reply => { if (!abortSignal.aborted) resolve(reply); },
        error => { if (!abortSignal.aborted) reject(error); });
    } catch (error) {
      controller.abort();
      throw error;
    }
    return () => controller.abort();
  };
}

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
export function usePage(selection, decode, request = nativeRequest) {
  const committed = useRef(null);
  const [state, setState] = useState({ attempt: null, lastGood: null,
    previousGood: null, lastUpdate: null, status: { kind: "idle" } });

  const attempt = useMemo(() => {
    if (!selection || selection.signal.aborted) return null;
    const token = {};
    let live = false, notified, requested;
    const current = () => live && committed.current === token && !selection.signal.aborted;
    const publish = (update, version) => {
      const valid = () => current() && (version === undefined || acceptsVersion(selection, version));
      if (!valid()) return;
      setState(previous => valid() ? { ...update(previous), attempt: token } : previous);
    };
    const failed = (message, kind = "failed") => {
      const lastUpdate = { id: ++nextUpdateId, ok: false, kind, phases: [] };
      publish(previous => ({ ...previous, lastUpdate, status: { kind: "error", message } }));
    };
    const receive = reply => {
      const received = performance.now();
      if (reply?.uri !== selection.uri || !acceptsVersion(selection, reply.version) ||
          typeof reply.documentJson !== "string" || typeof reply.sourceMapJson !== "string" ||
          typeof reply.hasErrors !== "boolean" ||
          !reply.snapshotRef || typeof reply.snapshotRef !== "object") {
        failed("Preview reply does not match the requested page/version", "invalid");
        return;
      }
      const { hasErrors, version } = reply;
      const result = decode(selection.session, selection.signal, reply);
      const decoded = performance.now();
      // Decoding may call foreign code; invalidation/reentry must still win.
      if (!current() || !acceptsVersion(selection, version)) return;
      if (!result.ok) { failed(`Invalid manual preview: ${result.error}`, "invalid"); return; }
      const phases = [...serverTiming(reply),
        { key: "decode", label: "Decode", nanos: Math.round(Math.max(0, decoded - received) * 1e6) }];
      const lastUpdate = { id: ++nextUpdateId, ok: true, version,
        bytes: utf8Bytes(reply.documentJson), phases, times: { notified, requested, received, decoded } };
      const lastGood = { selection, decode, value: result.value, version, hasErrors };
      publish(previous => {
        const prior = previous.lastGood?.decode === decode &&
          previous.lastGood.selection.uri === selection.uri ? previous.lastGood : null;
        // A refetch of the same version keeps comparing with the version before it.
        const previousGood = !prior ? null : prior.version !== version ? prior : previous.previousGood;
        return { lastGood, previousGood, lastUpdate, status: { kind: "ready" } };
      }, version);
    };
    const handle = action => value => {
      if (!current()) return;
      try { action(value); }
      catch (error) {
        // Preserve a thrown decoder/runtime failure for the error boundary.
        publish(previous => ({ ...previous, status: { kind: "fatal", error } }));
      }
    };
    const params = selection.expectedVersion === undefined ? {} :
      { expectedVersion: selection.expectedVersion };
    const setup = request(selection.session, selection.signal, {
      params, resolve: handle(receive), reject: handle(error => {
        const message = error?.code === -32602 && typeof error.message === "string" ? error.message.trim() : "";
        failed(message || "Could not load this page. Showing the last successful preview, if any.");
      }),
    });
    return { token, start() {
      if (selection.signal.aborted) return;
      live = true;
      notified = Number.isFinite(selection.notifiedAt) ? selection.notifiedAt : undefined;
      requested = performance.now();
      let cleanup;
      try { cleanup = setup(); }
      catch {
        // Both setup implementations roll back before propagating the error.
        failed("Could not start the preview request");
      }
      return () => { live = false; cleanup?.(); };
    } };
  }, [selection, decode, request]);

  // Retire the token on replacement or removal before other layout effects
  // can deliver a reply. Suspense disconnects layout effects on hide, but
  // keeps insertion effects. Only touch the ref here: abort can notify hosts
  // synchronously and must stay in passive cleanup.
  useInsertionEffect(() => {
    committed.current = attempt?.token;
    return () => { committed.current = null; };
  }, [attempt]);
  useEffect(() => attempt?.start(), [attempt]);

  const matchesRequest = !!attempt && state.attempt === attempt.token;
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
