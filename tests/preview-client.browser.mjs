// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import React from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { createPreviewDocument, Preview, PreviewContent, PreviewPanel, PreviewTiming } from "verso-cast/preview";
import { createInfoviewWidget } from "verso-cast/infoview";
import Shell, { EditorContext, EnvPosContext, peer } from "./reference-manual/infoview-peer.mjs";
import { paragraph, payload, previewReply, sourceEntry, withPreviewRuntime } from "./browser/preview-fixture.mjs";
import { checkEditorOwner } from "./reference-manual/widget.browser.mjs";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;
window.checkEditorOwner = () => withPreviewRuntime(async first => {
  const result = await withPreviewRuntime(second => checkEditorOwner(first, second));
  await checkCustomPanel(first);
  return result + " / shared host with custom panel PASS";
});
window.checkPreview = () => withPreviewRuntime(async createPage => {
  await checkVersionContract(createPage);
  return (await checkReplies(createPage)) + " / shared version contract PASS";
});

const check = (value, message) => { if (!value) throw Error(message); };
const settle = action => React.act(async () => { await action(); });

// The page checks the reply before decode. The editor owner independently
// checks display acknowledgements, including ones from other panel hosts.
async function checkVersionContract(createPage) {
  const uri = "file:///Versions.lean";
  const root = createRoot(document.getElementById("app"));
  let state, decoded;
  const page = createPage(() => { decoded = true; });
  function Panel(props) {
    React.useLayoutEffect(() => { state = props.state; });
    return null;
  }
  try {
    for (const [source, version, accept] of [
      ["unknown", 0, true],
      ["progress", 17, false], ["progress", 18, true], ["progress", 19, true],
      ["edit", 17, false], ["edit", 18, true], ["edit", 19, false],
    ]) {
      const owner = createPreviewDocument(uri);
      if (source === "edit") owner.change(18);
      if (source !== "unknown") owner.progress(18, false);
      const session = { async call() { return previewReply(uri, version); } };
      let active;
      const detach = owner.connect(session, update => { active = update.selection; });
      const selection = active;
      const label = source + " at v" + version;
      try {
        decoded = false;
        // Withhold automatic acknowledgement so we can exercise the host
        // with exactly the same input even when the page rejects it.
        await settle(() => root.render(React.createElement(Preview, { page, selection, panel: Panel })));
        check(decoded === accept && state.matchesSelection === accept, "Lean admission for " + label);
        // Only a valid commit disarms the retry on the next idle event.
        owner.retryOnIdle(selection);
        owner.commit(selection, version);
        owner.progress(undefined, false);
        check((active === selection) === accept, "owner admission for " + label);
      } finally { detach(); }
    }
  } finally { await settle(() => root.unmount()); }
}

// A second consumer supplies its renderers and panel without owning an editor subscription.
async function checkCustomPanel(createPage) {
  const container = document.getElementById("app");
  const root = createRoot(container);
  const page = createPage(() => {});
  const calls = [], reveals = [];
  const editor = { events: { serverStopped: "stop", serverRestarted: "restart" },
    async revealLocation(location) { reveals.push(location); } };
  const extension = () => null;
  let panel, anchor;
  const Widget = createInfoviewWidget(Shell, props => {
    check(["idle", "busy", "failed"].includes(props.processing), "panel receives processing state on every render");
    const position = React.useContext(EnvPosContext);
    React.useLayoutEffect(() => { panel = props; anchor = position; });
    return React.createElement(PreviewPanel, { ...props, pageErrorTitle: "Check individual blocks",
      retry: props.processing === "failed" && props.retry, retryLabel: "Retry preview" });
  });
  const render = (uri, line) => {
    const pos = { uri, line, character: 3 };
    root.render(React.createElement(EditorContext.Provider, { value: editor },
      React.createElement(Widget, { pos, generation: 1, page, extension })));
  };
  const first = "file:///One.lean", second = "file:///Two.lean";
  const session = uri => ({ async call(_method, _params, { abortSignal }) {
    calls.push(abortSignal);
    const reply = previewReply(uri, 1);
    const name = ["Test", "input"].reduce((pre, str) => ({ kind: "str", fields: { pre, str } }),
      { kind: "anonymous" });
    const container = { name, id: { kind: "none" }, properties: [], data: null };
    reply.document.content = [
      { kind: "other", fields: { container, content: [] } }, paragraph("Next"),
    ];
    const entries = [11, 12].map((line, index) => sourceEntry("part-root-block-" + index, line));
    return { ...reply, ...payload(reply.document, entries),
      hasErrors: uri === first };
  } });
  try {
    peer.session = session(first);
    await settle(() => render(first, 11));
    const signal = panel.state.lastGood.selection.signal;
    check(panel.state.matchesSelection && panel.bridge.extension === extension && peer.subscriptions === 5,
      "the shell forwards native extensions to a connected custom panel");
    check(container.querySelector('[role="status"]').title === "Check individual blocks" &&
      container.querySelector("section").dataset.castPageErrors === "true", "diagnostics remain advisory");
    const header = anchor;
    const input = () => container.querySelector("article input");
    const original = input();
    check(original?.dataset.versoFocus === "cursor" && !original.disabled, "extension receives focus");
    original.value = "in progress";
    await settle(() => render(first, 12));
    check(input() === original && original.value === "in progress" && !original.dataset.versoFocus,
      "moving focus off an extension preserves its native state");
    check(anchor === header && anchor.uri === first && panel.position.line === 12 && calls.length === 1,
      "cursor movement reaches the panel without moving the RPC anchor or reloading the document");
    peer.session = session(second);
    await settle(() => render(second, 13));
    const checkHealthy = () => check(!container.querySelector("header button") &&
      container.querySelector('[role="status"]').textContent === "",
      "a healthy page with retry={false} has no retry button or failure message");
    checkHealthy();
    check(signal.aborted && calls[0].aborted && panel.state.matchesSelection && !panel.state.previousGood &&
      panel.state.lastGood.selection.session === peer.session && anchor.uri === second,
      "switching files retires the first selection and starts independent session and history");
    await settle(() => peer.notify("textDocument/didClose", { textDocument: { uri: first } }));
    check(!calls.at(-1).aborted && calls.length === 2 && peer.subscriptions === 5, "old URI events are inert");
    const range = { start: { line: 2, character: 0 }, end: { line: 3, character: 0 } };
    const retained = input();
    const toggle = name => [...container.querySelectorAll("header label")]
      .find(label => label.textContent.trim() === name)?.querySelector("input");
    await settle(() => toggle("Debug").click());
    await settle(() => toggle("Highlight changes").click());
    await settle(() => toggle("Follow cursor").click());
    await settle(() => toggle("Debug").click());
    check(!toggle("Highlight changes") && calls.length === 2, "panel controls stay local");
    panel.reveal(range);
    check(reveals[0].uri === second && reveals[0].range === range, "reveal targets the active file");
    await settle(() => peer.notify("$/lean/fileProgress", {
      textDocument: { uri: second, version: 1 }, processing: [{ kind: 2 }],
    }));
    const retry = container.querySelector("header button");
    check(input() === retained && retained.disabled, "stale snapshot disables even an unfocused extension");
    check(retry?.textContent === "Retry preview" && !panel.state.matchesSelection,
      "a custom panel retains its retry action after fatal progress");
    await settle(() => retry.click());
    check(input() === retained && !retained.disabled, "the successful retry restores the same extension");
    check(panel.state.matchesSelection && calls.length === 3, "the shared owner handles the retry");
    checkHealthy();
    await settle(() => toggle("Debug").click());
    check(toggle("Highlight changes").checked && !toggle("Follow cursor").checked,
      "retry preserves the panel settings, including a hidden toggle");
    peer.session = session(first);
    await settle(() => render(first, 11));
    check(!toggle("Debug").checked && toggle("Follow cursor").checked && !toggle("Highlight changes"),
      "a new document starts with fresh panel settings");
  } finally { await settle(() => root.unmount()); }
  check(peer.subscriptions === 0 && calls.at(-1).aborted, "custom panel unmount releases the host");
}

// A synchronous RPC failure belongs to the individual setup. Strict Mode
// starts another request with the very same selection before settlement.
async function checkStartReplay(createPage) {
  const uri = "file:///Replay.lean";
  const owner = createPreviewDocument(uri);
  const page = createPage(() => {});
  const root = createRoot(document.getElementById("app"));
  const signals = [], commits = [];
  let finish, disconnect;
  const session = { call(_method, _params, { abortSignal }) {
    signals.push(abortSignal);
    if (signals.length === 1) throw Error("session unavailable");
    return new Promise(resolve => { finish = resolve; });
  } };
  function Panel({ state }) {
    React.useLayoutEffect(() => { commits.push(state.status.kind); });
    return null;
  }
  try {
    await settle(() => {
      disconnect = owner.connect(session, ({ selection }) => {
        root.render(React.createElement(React.StrictMode, null,
          React.createElement(Preview, { page, owner, selection, panel: Panel })));
      });
    });
    check(signals.length === 2 && signals[0].aborted, "Strict Mode replaced the failed setup");
    await settle(() => owner.progress(undefined, false));
    check(signals.length === 2 && !signals[1].aborted, "idle must not retry a superseded failure");
    await settle(() => finish(previewReply(uri, 1)));
    check(!commits.includes("error") && commits.at(-1) === "ready",
      "the replayed request succeeds without showing the earlier error");
  } finally {
    await settle(() => root.unmount());
    disconnect?.();
  }
}

// Only the editor transport is controlled. Observe the state committed by
// the compiled page and render its last successful snapshot through Cast.
async function checkReplies(createPage) {
  await checkStartReplay(createPage);
  const uri = "file:///Page.lean";
  const calls = [];
  let controller, selection, state, duringDecode, fatal, caught;
  const session = { call(_method, _params, { abortSignal }) {
    return new Promise((resolve, reject) => calls.push({ resolve, reject, abortSignal }));
  } };
  const page = createPage(() => duringDecode?.());
  const container = document.getElementById("app");
  const root = createRoot(container, { onCaughtError() {} });
  class Boundary extends React.Component {
    state = { error: null };
    static getDerivedStateFromError(error) { return { error }; }
    componentDidCatch(error) { caught = error; }
    render() { return this.state.error ? "failed" : this.props.children; }
  }
  function Panel({ state: result, mode }) {
    React.useLayoutEffect(() => { state = result; });
    if (fatal && result.matchesSelection) throw fatal;
    return React.createElement(React.Fragment, null,
      React.createElement(PreviewContent, { state: result }),
      React.createElement(React.Activity, { mode },
        React.createElement(PreviewTiming, { state: result, visible: true })));
  }
  function render(mode = "visible") {
    root.render(React.createElement(React.StrictMode, null, React.createElement(Boundary, null,
      React.createElement(Preview, { page, selection, panel: Panel, mode }))));
  }
  function replace(version = 1) {
    controller?.abort();
    controller = new AbortController();
    selection = { uri, session, expectedVersion: version, signal: controller.signal };
    render();
  }
  const content = () => container.querySelector("article")?.textContent;
  const deliver = reply => settle(() => calls.at(-1).resolve(reply));
  const good = previewReply(uri, 1);
  try {
    await settle(replace);
    check(calls.length === 2 && calls[0].abortSignal.aborted, "StrictMode retires its first setup");
    let reads = 0;
    await deliver({ ...good, get version() { return ++reads; }, hasErrors: true });
    const first = state.lastGood;
    check(reads === 1 && first.version === 1, "the decoder and policy share a single checked version");
    check(state.matchesSelection && first.selection === selection && first.hasErrors &&
      !("reply" in first) && content() === "page 1", "retain only the checked snapshot and its provenance");
    // Reconnect layout effects without making another request.
    await settle(() => render("hidden"));
    await settle(() => render("visible"));
    function checkFailure(message) {
      check(!state.matchesSelection && state.status.kind === "error" && state.lastGood === first &&
        content() === "page 1", message + " must keep the previous page visible and stale");
    }
    for (const [field, value] of [
      ["document", 42], ["sourceMap", null], ["uri", undefined], ["snapshotRef", null],
      ["hasErrors", "false"], ["version", 1.5], ["version", -1],
      ["version", Number.MAX_SAFE_INTEGER + 1], ["version", NaN], ["version", "1"],
    ]) {
      await settle(replace);
      await deliver({ ...good, [field]: value });
      checkFailure(field);
      check(state.status.message.includes(field), "name the invalid field " + field);
    }
    for (const mismatch of [{ uri: "file:///Other.lean" }, { version: 2 }]) {
      await settle(replace);
      let read = false;
      await deliver({ ...good, ...mismatch, get document() { read = true; return good.document; } });
      checkFailure("mismatched header");
      check(!read, "reject the wrong file or a newer version before reading the document");
    }
    await settle(replace);
    await deliver({ ...good, document: { ...good.document, content: [{ kind: "invalid" }] } });
    checkFailure("unknown block constructor");
    check(state.status.message.startsWith("Invalid manual preview:"), "decode failure is visible");

    // VIR rethrows the original JS value, including null and undefined.
    for (const reason of [Error("unreadable reply"), null, undefined]) {
      await settle(replace);
      await deliver({ ...good, get uri() { throw reason; } });
      checkFailure("throwing getter");
      check(state.status.message === "Could not process the preview response.",
        "an exception in the response handler reaches the recovery callback");
    }

    // Abort inside the first handler, before its rejected promise runs catch.
    await settle(replace);
    const { signal } = controller;
    await deliver({ ...good, get uri() {
      controller.abort();
      throw Error("retired during reply");
    } });
    check(signal.aborted && state.lastGood === first && state.status.kind !== "error",
      "aborted recovery must preserve the previous page without reporting an error");

    const fallback = "Could not load this page. Showing the last successful preview, if any.";
    for (const [error, message] of [
      [{ code: -32602, message: "  This module has no Verso document  " }, "This module has no Verso document"],
      [{ code: -32602, message: "  " }, fallback],
      [Error("connection failed"), fallback],
    ]) {
      await settle(replace);
      await settle(() => calls.at(-1).reject(error));
      checkFailure("RPC rejection");
      check(state.status.message === message, "show only non-blank invalidParams messages");
    }
    const request = session.call;
    let failedSignal;
    session.call = (_method, _params, { abortSignal }) => {
      failedSignal = abortSignal;
      throw { code: -32602, message: "Invalid preview request" };
    };
    await settle(replace);
    session.call = request;
    checkFailure("synchronous RPC failure");
    check(state.status.message === "Invalid preview request" && !selection.signal.aborted,
      "a thrown RPC reason follows the same policy as a rejection");

    // The host can retire a selection before React replaces the panel.
    await settle(() => replace(2));
    check(failedSignal.aborted, "replacement releases the failed request");
    const pending = calls.at(-1);
    check(!pending.abortSignal.aborted, "the pending request starts live");
    controller.abort();
    check(pending.abortSignal.aborted, "owner abort cancels the mounted request synchronously");
    let readAfterAbort = false;
    await deliver({ ...previewReply(uri, 2), get uri() { readAfterAbort = true; return uri; } });
    check(!readAfterAbort && !state.matchesSelection && state.lastGood === first,
      "a late reply after owner abort is ignored before reading its header");

    // The same selection can acquire a higher floor while decoding.
    await settle(() => replace(2));
    duringDecode = () => { selection.minVersion = 3; };
    await deliver(previewReply(uri, 2));
    check(!selection.signal.aborted && !state.matchesSelection && state.lastGood === first,
      "a higher live floor prevents a decoded page entering history");

    // Queue the update without replacing the selection. Only a live check
    // when React processes the action can see this higher floor.
    await settle(() => replace(2));
    let decoded = false;
    duringDecode = () => { decoded = true; };
    await settle(async () => {
      calls.at(-1).resolve(previewReply(uri, 2));
      await Promise.resolve();
      check(decoded && state.lastGood === first, "raise the floor between decode and render");
      selection.minVersion = 3;
    });
    check(state.lastGood === first && state.status.kind === "loading",
      "a queued version below the live floor cannot displace the displayed page");

    // A standalone host can replace the selection without aborting it.
    // Batch the reply and render together, before effect cleanup retires it.
    await settle(() => replace(2));
    const prior = selection;
    decoded = false;
    await settle(async () => {
      calls.at(-1).resolve(previewReply(uri, 2));
      await Promise.resolve();
      check(decoded && state.lastGood === first, "swap selections after decode and before commit");
      selection = { ...prior, expectedVersion: 3 };
      render();
    });
    check(!prior.signal.aborted && state.status.kind === "loading" && state.lastGood === first,
      "the new selection rejects a queued reply even when both share a live signal");

    // A foreign callback can replace the selection before the decoder returns.
    await settle(() => replace(2));
    const superseded = calls.at(-1);
    duringDecode = () => flushSync(() => replace(3));
    await deliver(previewReply(uri, 2));
    duringDecode = null;
    check(superseded.abortSignal.aborted && !state.matchesSelection && state.lastGood === first,
      "a superseded decode cannot publish or alter the comparison page");
    await deliver(previewReply(uri, 3));
    check(state.matchesSelection && state.previousGood === first && content() === "page 3",
      "recovery compares against the last accepted version");
    const samples = Array.from(container.querySelectorAll("[data-verso-sample-nanos]"), tick => tick.title);
    check(samples.length === 2 && samples[0].startsWith("Initial preview · v1") &&
      samples[1].startsWith("Refresh · v3"), "expected one timing sample per accepted page, got " + samples);

    await settle(() => replace(4));
    fatal = Error("panel failed");
    await deliver(previewReply(uri, 4));
    check(caught === fatal && calls.at(-1).abortSignal.aborted, "the error boundary unmounts the request");

    // A malformed adapter fails during setup, before React receives a cleanup.
    await settle(() => root.render(null));
    fatal = caught = null;
    const invalidRequests = [];
    session.call = (_method, _params, { abortSignal }) => {
      invalidRequests.push(abortSignal);
      return undefined;
    };
    await settle(replace);
    check(caught && container.textContent === "failed", "a non-Promise result reaches the error boundary");
    check(invalidRequests.length && invalidRequests.every(signal => signal.aborted) && !selection.signal.aborted,
      "failed setup releases every request without retiring the host selection");
  } finally {
    await settle(() => root.unmount());
    controller?.abort();
  }
  return "Lean preview: malformed replies, RPC errors, rollback, owner abort, reentry, history, timing and error boundary PASS";
}
