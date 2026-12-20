import React from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { usePage } from "../js/preview.mjs";
import { withPreviewRuntime } from "./browser/preview-fixture.mjs";
import { checkEditorOwner } from "./reference-manual/widget.browser.mjs";

window.checkEditorOwner = () => withPreviewRuntime(first =>
  withPreviewRuntime(second => checkEditorOwner(first, second)));

const check = (value, message) => { if (!value) throw Error(message); };
globalThis.IS_REACT_ACT_ENVIRONMENT = true;

window.checkPreview = async () => {
  const container = document.getElementById("app");
  let root, selected, state, calls, decoder, decodedSignal, failure, onCommit, onRequest;
  const reply = (selection, documentJson = "good") => ({ uri: selection.uri, version: selection.expectedVersion,
    snapshotRef: Object.freeze({ __rpcref: 1 }), hasErrors: false, documentJson, sourceMapJson: "{}" });
  const makeSelection = (version = 1) => {
    const controller = new AbortController();
    return { controller, uri: "file:///Page.lean", expectedVersion: version, signal: controller.signal,
      notifiedAt: performance.now(),
      session: { call(method, params, options) {
        check(method === "VersoCast.Manual.Preview.Server.document", "method");
        check(params.expectedVersion === version, "version expectation");
        let resolve, reject;
        const promise = new Promise((accept, refuse) => { resolve = accept; reject = refuse; });
        calls.push({ resolve, reject, signal: options.abortSignal });
        onRequest?.();
        if (failure) throw Error("synchronous setup failure");
        return promise;
      } } };
  };
  function Probe() {
    const result = usePage(selected, decoder);
    React.useLayoutEffect(() => {
      state = result;
      const callback = onCommit;
      onCommit = undefined;
      callback?.();
    });
    return React.createElement("p", null, result.lastGood?.value ?? result.status.kind);
  }
  const render = () => root.render(React.createElement(React.StrictMode, null, React.createElement(Probe)));
  const settle = action => React.act(async () => { await action(); });
  const mount = async () => {
    calls = []; failure = false;
    decoder = (_session, signal, value) => {
      decodedSignal = signal;
      return value.documentJson === "bad" ?
        { ok: false, error: "bad input" } : { ok: true, value: value.documentJson };
    };
    selected = makeSelection();
    root = createRoot(container);
    await settle(render);
  };
  const replace = () => { selected.controller.abort(); selected = makeSelection(); render(); };
  await mount();
  check(calls.length === 2 && calls[0].signal.aborted, "StrictMode cancels its first setup");
  await settle(() => calls[0].resolve(reply(selected, "stale")));
  check(!state.lastGood, "ignored reply after StrictMode cleanup");
  await settle(() => calls[1].resolve({ ...reply(selected), hasErrors: true }));
  check(state.matchesSelection && state.lastGood.value === "good" && state.lastGood.hasErrors,
    "diagnostics are advisory and travel with the accepted snapshot");
  check(!("reply" in state.lastGood), "last-good state does not retain the raw reply");
  check(state.lastUpdate?.ok && state.lastUpdate.bytes === 4 &&
    state.lastUpdate.phases.some(phase => phase.key === "decode" && phase.nanos >= 0),
    "accepted update records payload size and browser decode timing");
  const times = state.lastUpdate.times;
  check(state.lastUpdate.version === 1 && times.notified === selected.notifiedAt &&
    times.notified <= times.requested && times.requested <= times.received && times.received <= times.decoded,
    "accepted update carries the edit time and ordered request/reply/decode readings");
  check(decodedSignal === selected.signal && decodedSignal !== calls[1].signal,
    "decoder receives the original selection signal, not the composed RPC signal");
  const count = calls.length;
  await settle(render);
  check(calls.length === count, "stable props do not refetch");
  const ordinaryDecoder = decoder;
  let obsoleteDecodes = 0;
  decoder = () => { obsoleteDecodes++; return { ok: true, value: "obsolete decoder" }; };
  await settle(render);
  check(!state.lastGood && !state.previousGood,
    "a replaced decoder never receives another decoder's page");
  const obsoleteRequest = calls.at(-1);
  // Resolve during the replacement commit, before passive effect cleanup.
  // Use normal browser scheduling here: act eagerly drains passive effects.
  globalThis.IS_REACT_ACT_ENVIRONMENT = false;
  try {
    const requested = new Promise(resolve => { onRequest = () => { onRequest = undefined; resolve(); }; });
    onCommit = () => {
      check(!obsoleteRequest.signal.aborted, "response crosses the commit/passive-cleanup gap");
      obsoleteRequest.resolve(reply(selected));
    };
    decoder = ordinaryDecoder;
    render();
    await requested;
  } finally { globalThis.IS_REACT_ACT_ENVIRONMENT = true; }
  await settle(() => {});
  check(obsoleteDecodes === 0 && !state.matchesSelection && state.lastGood.value === "good" && state.lastGood.hasErrors,
    "decoder-only replacement rejects the old reply and does not mark old data current");
  await settle(() => calls.at(-1).resolve(reply(selected)));
  check(state.matchesSelection && state.lastGood.hasErrors === false, "replacement decoder accepts its own response");
  check(decodedSignal === selected.signal && !decodedSignal.aborted && obsoleteRequest.signal.aborted,
    "replacing only the decoder cancels its request without aborting the selection");
  const old = selected;
  await settle(replace);
  check(old.signal.aborted && !state.matchesSelection && state.lastGood.value === "good",
    "abort before replacement; retain last-good without freshness");
  await settle(() => calls.at(-1).resolve({ ...reply(selected), uri: "file:///Other.lean" }));
  check(state.status.kind === "error" && state.lastGood.value === "good", "wrong URI rejected");
  await settle(replace);
  await settle(() => calls.at(-1).resolve({ ...reply(selected), version: 2 }));
  check(state.status.kind === "error", "wrong version rejected");
  await settle(replace);
  await settle(() => calls.at(-1).resolve(reply(selected, "bad")));
  check(state.status.kind === "error" && /bad input/.test(state.status.message), "explicit decode failure");
  const lastGood = state.lastGood;
  const genericError = "Could not load this page. Showing the last successful preview, if any.";
  for (const [error, message] of [
    [{ code: -32602, message: "  This module has no Verso document  " }, "This module has no Verso document"],
    [{ code: -32602, message: "  " }, genericError],
    [new Error("connection failed"), genericError],
  ]) {
    await settle(replace);
    await settle(() => calls.at(-1).reject(error));
    check(state.status.kind === "error" && state.status.message === message && state.lastGood === lastGood,
      `RPC rejection reports "${message}" without discarding the last-good page`);
  }
  failure = true;
  await settle(replace);
  check(calls.at(-1).signal.aborted && state.status.kind === "error",
    "synchronous setup failure rolls back acquired cancellation");
  failure = false;
  // Foreign decoder reentry replaces the selection before returning its value.
  decoder = () => { flushSync(replace); return { ok: true, value: "must not publish" }; };
  await settle(replace);
  const superseded = calls.at(-1);
  await settle(() => superseded.resolve(reply(selected)));
  // This decoder never accepted a page: had the superseded reply been
  // published, it would be this decoder's lastGood.
  check(superseded.signal.aborted && state.lastGood === null && !state.matchesSelection,
    "decoder reentry cannot publish a superseded reply");
  const pending = calls.at(-1);
  await settle(() => root.unmount());
  check(pending.signal.aborted, "native cleanup aborts without invoking Lean");
  await settle(() => pending.resolve(reply(selected, "late")));
  check(!container.textContent, "late reply after unmount ignored");

  // A runtime failure is fatal, not a recoverable parse error. React owns
  // unmount and request cleanup even if no further Lean callback can run.
  let caught;
  class Boundary extends React.Component {
    state = { error: null };
    static getDerivedStateFromError(error) { return { error }; }
    componentDidCatch(error) { caught = error; }
    render() { return this.state.error ? "failed" : this.props.children; }
  }
  // Change marking keeps the page of the previous version of the same file.
  calls = []; selected = makeSelection(1);
  decoder = (_session, _signal, value) => ({ ok: true, value: `${value.documentJson}@${value.version}` });
  root = createRoot(container);
  await settle(render);
  await settle(() => calls.at(-1).resolve(reply(selected, "page")));
  check(state.lastGood.value === "page@1" && state.previousGood === null, "a first page has no predecessor");
  for (const [version, expected] of [[2, "page@1"], [2, "page@1"], [3, "page@2"]]) {
    selected.controller.abort(); selected = makeSelection(version);
    await settle(render);
    await settle(() => calls.at(-1).resolve(reply(selected, "page")));
    check(state.lastGood.value === `page@${version}` && state.previousGood?.value === expected,
      `version ${version} is compared with ${expected}, also when refetched`);
  }
  // A new bridge (decoder and view of another runtime) starts its own history.
  decoder = (_session, _signal, value) => ({ ok: true, value: `${value.documentJson}@${value.version}'` });
  await settle(render);
  check(!state.lastGood && !state.previousGood, "a new decoder starts without the old runtime's pages");
  await settle(() => calls.at(-1).resolve(reply(selected, "page")));
  check(state.lastGood.value === "page@3'" && state.previousGood === null,
    "a new decoder's first page is not compared with another runtime's page");
  await settle(() => root.unmount());
  calls = []; selected = makeSelection();
  const fatal = Error("runtime unavailable");
  decoder = () => { throw fatal; };
  root = createRoot(container, { onCaughtError() {} });
  await settle(() => root.render(React.createElement(Boundary, null, React.createElement(Probe))));
  const fatalRequest = calls.at(-1);
  await settle(() => fatalRequest.resolve(reply(selected)));
  check(caught === fatal && fatalRequest.signal.aborted, "fatal error boundary retains error identity and cleans up");
  await settle(() => root.unmount());
  return "StrictMode, stale/reentrant replies, RPC errors, setup rollback, native cleanup, previous version and fatal recovery boundary PASS";
};
