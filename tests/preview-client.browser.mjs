// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import React from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { Preview, PreviewContent } from "verso-cast/preview";
import { previewReply, withPreviewRuntime } from "./browser/preview-fixture.mjs";
import { checkEditorOwner } from "./reference-manual/widget.browser.mjs";

globalThis.IS_REACT_ACT_ENVIRONMENT = true;
window.checkEditorOwner = () => withPreviewRuntime(first =>
  withPreviewRuntime(second => checkEditorOwner(first, second)));
window.checkPreview = () => withPreviewRuntime(checkReplies);

const check = (value, message) => { if (!value) throw Error(message); };
const settle = action => React.act(async () => { await action(); });

// Only the editor transport is controlled. Observe the state committed by
// the compiled page and render its last successful snapshot through Cast.
async function checkReplies(createPage) {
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
  function Panel({ state: result }) {
    React.useLayoutEffect(() => { state = result; });
    if (fatal && result.matchesSelection) throw fatal;
    return React.createElement(PreviewContent, { state: result });
  }
  function replace(version = 1) {
    controller?.abort();
    controller = new AbortController();
    selection = { uri, session, expectedVersion: version, signal: controller.signal };
    root.render(React.createElement(React.StrictMode, null, React.createElement(Boundary, null,
      React.createElement(Preview, { page, selection, panel: Panel }))));
  }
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
      !("reply" in first) && container.textContent === "page 1", "retain only the checked snapshot and its provenance");
    function checkFailure(message) {
      check(!state.matchesSelection && state.status.kind === "error" && state.lastGood === first &&
        container.textContent === "page 1", message + " must keep the previous page visible and stale");
    }
    for (const [field, value] of [
      ["documentJson", 42], ["sourceMapJson", null], ["uri", undefined], ["snapshotRef", null],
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
      await deliver({ ...good, ...mismatch, get documentJson() { read = true; return good.documentJson; } });
      checkFailure("mismatched header");
      check(!read, "reject the wrong file or a newer version before reading the document");
    }
    await settle(replace);
    await deliver({ ...good, documentJson: "{" });
    checkFailure("bad JSON");
    check(state.status.message.startsWith("Invalid manual preview:"), "decode failure is visible");

    await settle(replace);
    await deliver({ ...good, get uri() { throw Error("unreadable reply"); } });
    checkFailure("throwing getter");
    check(state.status.message === "Could not process the preview response.",
      "an exception in the response handler reaches the recovery callback");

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
      throw Error("session unavailable");
    };
    await settle(replace);
    session.call = request;
    checkFailure("synchronous setup failure");
    check(failedSignal.aborted && !selection.signal.aborted, "failed setup rolls back only the request signal");

    // The same selection can acquire a higher floor while decoding.
    await settle(() => replace(2));
    duringDecode = () => { selection.minVersion = 3; };
    await deliver(previewReply(uri, 2));
    check(!selection.signal.aborted && !state.matchesSelection && state.lastGood === first,
      "a higher live floor prevents a decoded page entering history");

    // A foreign callback can replace the selection before the decoder returns.
    await settle(() => replace(2));
    const superseded = calls.at(-1);
    duringDecode = () => flushSync(() => replace(3));
    await deliver(previewReply(uri, 2));
    duringDecode = null;
    check(superseded.abortSignal.aborted && !state.matchesSelection && state.lastGood === first,
      "a superseded decode cannot publish or alter the comparison page");
    await deliver(previewReply(uri, 3));
    check(state.matchesSelection && state.previousGood === first && container.textContent === "page 3",
      "recovery compares against the last accepted version");

    await settle(() => replace(4));
    fatal = Error("panel failed");
    await deliver(previewReply(uri, 4));
    check(caught === fatal && calls.at(-1).abortSignal.aborted, "the error boundary unmounts the request");
  } finally {
    await settle(() => root.unmount());
    controller?.abort();
  }
  return "Lean preview: malformed replies, RPC errors, rollback, reentry, history and error boundary PASS";
}
