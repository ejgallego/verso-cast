// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import React from "react";
import { createRoot } from "react-dom/client";
import { Preview, PreviewTiming } from "../../js/preview.mjs";

// Exercise the real Lean component independently of the manual's controls.
// The host doesn't yet know the exact version, but its live minimum can rise.
export async function checkPageState(page, documentJson, settle) {
  const check = (condition, message) => { if (!condition) throw Error(message); };
  const container = document.createElement("div");
  const root = createRoot(container);
  const uri = "file:///Unknown.lean", calls = [];
  let state, selection, controller, minimum = 18;
  const session = { call(_method, params, { abortSignal }) {
    check(!("expectedVersion" in params), "unknown version should be omitted");
    return new Promise((resolve, reject) => calls.push({ resolve, reject, abortSignal }));
  } };
  const reply = version => ({ uri, version, documentJson, sourceMapJson: '{"entries":[]}',
    hasErrors: true, snapshotRef: {}, timing: [null, { nanos: -1 }] });
  function Panel({ state: result }) {
    React.useLayoutEffect(() => { state = result; });
    return React.createElement(PreviewTiming, { state: result, visible: true });
  }
  const replace = () => settle(() => {
    controller?.abort();
    controller = new AbortController();
    selection = { session, signal: controller.signal, uri, get minVersion() { return minimum; } };
    root.render(React.createElement(React.StrictMode, null,
      React.createElement(Preview, { page, selection, panel: Panel })));
  });
  const deliver = value => settle(() => calls.at(-1).resolve(value));
  try {
    await replace();
    check(calls.length === 2 && calls[0].abortSignal.aborted, "StrictMode retires the first setup");
    await settle(() => calls[0].resolve(reply(18)));
    check(!state.lastGood, "canceled setup published");
    let reads = 0;
    await deliver({ ...reply(17), get documentJson() { reads++; return documentJson; } });
    check(!reads && state.status.kind === "error", "reject older versions before decode");
    await replace();
    await deliver(reply(18));
    const first = state.lastGood;
    check(state.matchesSelection && first.hasErrors && first.selection === selection, "advisory diagnostics and provenance");
    await replace();
    await deliver({ ...reply(19), get documentJson() { minimum = 20; return documentJson; } });
    check(!state.matchesSelection && state.lastGood === first, "a changed floor during decode wins");
    await replace();
    await deliver(reply(20));
    check(state.matchesSelection && state.previousGood === first, "remember the last accepted version");
    await replace();
    await deliver(reply(20));
    check(state.previousGood === first, "a refetch keeps the earlier comparison");
    check(container.querySelectorAll("[data-verso-sample-nanos]").length === 3,
      "count only successful commits, once each");
    await replace();
    await deliver({ ...reply(20), snapshotRef: null });
    check(state.status.kind === "error" && !state.matchesSelection && state.lastGood.version === 20,
      "invalid RPC reference retains a disabled previous page");
    await replace();
    await deliver(reply(21));
    check(state.matchesSelection && state.lastGood.version === 21, "page recovers after invalid data");

    // 105 days in nanoseconds exceeds Number.MAX_SAFE_INTEGER.
    const now = performance.now.bind(performance);
    Object.defineProperty(performance, "now", { configurable: true, value: () => now() + 105 * 86400000 });
    try {
      await replace();
      await deliver({ ...reply(22), timing: [{ key: "encode", label: "Encode", nanos: 120 }] });
      check(state.matchesSelection && state.lastGood.version === 22 &&
        container.querySelector("[data-verso-debug-headline]").textContent.includes("server only") &&
        container.querySelector('[data-verso-phase="encode"]').dataset.versoNanos === "120",
        "unavailable browser time preserves the page and server phases");
    } finally { delete performance.now; }

    const lastGood = state.lastGood;
    await replace();
    await deliver({ ...reply(23), get timing() { throw Error("bad timing getter"); } });
    check(state.status.kind === "error" && !state.matchesSelection && state.lastGood === lastGood,
      "an exception processing a reply keeps the previous page disabled");
    await replace();
    await settle(() => calls.at(-1).reject({ get code() { throw Error("bad error getter"); } }));
    check(state.status.kind === "error" && !state.matchesSelection && state.lastGood === lastGood,
      "an exception processing an RPC rejection fails visibly too");
    await replace();
    let atAbort;
    await deliver({ ...reply(23), get documentJson() {
      controller.abort();
      atAbort = window.manualPreview.entries;
      throw Error("retired while decoding");
    } });
    check(atAbort === window.manualPreview.entries && state.lastGood === lastGood,
      "a retired request's exception handler never enters Lean");
    await replace();
    await deliver(reply(23));
    check(state.matchesSelection && state.lastGood.version === 23 && state.previousGood === lastGood,
      "a valid page after an exception recovers with the correct history");

    // Deliver inside the next component's layout effect, after removal but
    // before passive cleanup. The old selection deliberately stays live.
    let answer, signal, delivered = false;
    session.call = (_method, _params, options) => {
      signal = options.abortSignal;
      return { then(resolve) { answer = resolve; return Promise.resolve(); } };
    };
    await replace();
    function Replacement() {
      React.useLayoutEffect(() => {
        if (delivered) return;
        check(!signal.aborted, "replacement layout precedes passive cleanup");
        answer({ ...reply(24), get documentJson() { reads++; return documentJson; } });
        delivered = true;
      }, []);
      return null;
    }
    await settle(() => root.render(React.createElement(Replacement)));
    check(delivered && !reads && signal.aborted && !selection.signal.aborted,
      "removed page ignored the reply and retired only its request");

    session.call = () => { throw Error("session unavailable"); };
    await replace();
    check(state.status.kind === "error" && !state.matchesSelection, "sync setup failed visibly");
  } finally {
    controller?.abort();
    await settle(() => root.unmount());
  }
  return "Lean preview: StrictMode, live version checks, history, timing, diagnostics and recovery PASS";
}
