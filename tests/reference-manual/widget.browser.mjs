import React from "react";
import { createRoot } from "react-dom/client";
import Widget from "./widget.mjs";
import { EditorContext, peer } from "./infoview-peer.mjs";
import { previewReply } from "../browser/preview-fixture.mjs";

export async function checkEditorOwner(createPage, replacementPage) {
  const check = (value, message) => { if (!value) throw Error(message); };
  const act = action => React.act(async () => { await action(); });
  const uri = "file:///Page.lean";
  let version = 1;
  const calls = [], selectionSignals = [];
  peer.session = { call(method, params, options) {
    check(method === "VersoCast.Manual.Preview.Server.document", "manual preview RPC");
    check(params.expectedVersion === undefined || params.expectedVersion === version, "selected version");
    let resolve;
    const promise = new Promise(accept => { resolve = accept; });
    const reply = previewReply(uri, version);
    const call = { signal: options.abortSignal, expected: params.expectedVersion, read: false,
      resolve: (version = reply.version) => resolve({ ...reply, version,
        get documentJson() { call.read = true; return reply.documentJson; } }) };
    calls.push(call);
    return promise;
  } };
  const onDecoded = signal => {
    check(signal instanceof AbortSignal && signal !== calls.at(-1).signal,
      "the Lean snapshot holds the selection signal, distinct from the composed RPC signal");
    selectionSignals.push(signal);
  };
  let page = createPage(onDecoded);
  const root = createRoot(document.getElementById("app"));
  let generation = 1, hidden = false, host = 1;
  let editor = { events: { serverStopped: "stopped", serverRestarted: "restarted" } };
  const pending = new Promise(() => {});
  function Gate() { if (hidden) throw pending; return null; }
  const render = () => root.render(React.createElement(React.StrictMode, null,
    React.createElement(React.Suspense, { fallback: React.createElement("b", null, "waiting") },
      React.createElement(EditorContext.Provider, { value: editor },
        React.createElement(Widget, { key: host, pos: { uri }, generation, page })), React.createElement(Gate))));
  const progress = (processing, version) =>
    peer.notify("$/lean/fileProgress", { textDocument: { uri, version }, processing });
  const current = () => document.querySelector("section").dataset.castPreviewCurrent === "true";
  try {
    await act(render);
    await act(() => calls.at(-1).resolve());
    check(calls.length === 1 && calls[0].read && current() && !selectionSignals[0].aborted, "initial checked page");
    await act(() => { progress([{}]); progress([]); });
    check(calls.length === 2 && calls[0].signal.aborted && !current(),
      "batched busy/finished replaces a same-version selection exactly once");
    await act(() => calls.at(-1).resolve());
    check(current(), "same-version preview recovers");
    check(selectionSignals[0].aborted && !selectionSignals[1].aborted,
      "same-version replacement aborts the old selection and passes a fresh signal");
    await act(() => { progress([]); progress([]); render(); });
    check(calls.length === 2 && current(), "idle/cursor-only updates do not refetch");
    await act(() => { progress([{}]); progress([{}]); });
    check(calls.at(-1).signal.aborted && calls.length === 2, "duplicate busy notifications only invalidate");
    await act(() => { progress([]); progress([]); });
    check(calls.length === 3, "one replacement after a processing run");
    const late = calls.at(-1);
    await act(() => {
      version++;
      peer.notify("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [{ text: "edited" }] });
      progress([{}]); progress([]);
    });
    check(late.signal.aborted && calls.length === 4, "edit and batched completion replace once");
    await act(() => late.resolve());
    check(!current() && !late.read, "late reply cannot revive an aborted selection");
    await act(() => calls.at(-1).resolve());
    check(current(), "edited page accepted");
    await act(() => peer.notify("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [] }));
    check(current() && calls.length === 4, "empty edits ignored like Lean's worker");
    // VS Code republishes "not stopped" as an undefined reason, edits included.
    await act(() => { peer.notify("stopped", undefined); peer.notify("stopped", null); });
    check(current() && !calls.at(-1).signal.aborted && calls.length === 4,
      "running-server notifications neither abort nor refetch");
    await act(() => {
      version++;
      peer.notify("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [{ text: "again" }] });
      peer.notify("stopped", undefined);
      progress([{}]); progress([]);
    });
    check(calls.length === 5, "an edit amid running-server notifications still refreshes");
    await act(() => calls.at(-1).resolve());
    check(current(), "that edit is accepted");
    await act(() => peer.notify("stopped", { message: "Lean server has stopped.", reason: "test" }));
    check(calls.at(-1).signal.aborted && !current(), "server stop aborts immediately");
    // Restart File only clears the worker stop reason. There is no serverRestarted.
    await act(() => { peer.notify("stopped", undefined); peer.notify("stopped", undefined); });
    check(calls.length === 6 && calls.at(-1).expected === version, "worker recovery refreshes once");
    await act(() => calls.at(-1).resolve());
    check(current(), "restarted page accepted");
    const prior = selectionSignals.at(-1);
    version = 18;
    await act(() => {
      peer.notify("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [{ text: "v18" }] });
      check(prior.aborted, "host execution owners abort before React cleanup");
      progress([], 17);
    });
    check(calls.length === 6 && !current(), "stale idle cannot finish a newer edit");
    await act(() => { peer.notify("stopped", undefined); peer.notify("restarted"); });
    const restarted = calls.at(-1);
    const before = selectionSignals.length;
    await act(() => restarted.resolve(17));
    check(!current() && !restarted.read && selectionSignals.length === before && restarted.expected === 18,
      "restart retains the edit version and rejects v17 before decode");
    await act(() => { progress([{}], 17); progress([], 17); });
    check(calls.at(-1) === restarted && !restarted.signal.aborted, "stale progress after restart is inert");
    await act(() => { progress([], 18); progress([], 18); });
    check(calls.length === 8 && calls.at(-1).expected === 18, "matching progress replaces the stale attempt");
    await act(() => calls.at(-1).resolve());
    check(current() && selectionSignals.length === before + 1, "v18 recovers");
    await act(() => {
      peer.notify("textDocument/didClose", { textDocument: { uri } });
      peer.notify("stopped", undefined);
      peer.notify("restarted");
      progress([], 18);
    });
    check(!current() && calls.length === 8 && !document.querySelector("article"),
      "closed documents stay closed and release displayed content");
    // A final busy/idle pair from the old worker can outlive didClose.
    await act(() => { progress([{}], 18); progress([], 18); });
    const closing = calls.at(-1);
    version = 1;
    // Lean starts a reopened worker with busy progress. VS Code forwards no didOpen.
    await act(() => { progress([{}], version); progress([], 18); });
    check(closing.signal.aborted && calls.at(-1) === closing, "late idle cannot finish the new worker");
    await act(() => progress([], version));
    check(closing.signal.aborted && calls.at(-1) !== closing, "v1 supersedes late v18 progress after close");
    await act(() => closing.resolve());
    check(!current() && !closing.read && !document.querySelector("article"),
      "the old worker cannot publish into the reopened page");
    await act(() => calls.at(-1).resolve());
    check(current() && document.querySelector("article").textContent === "page 1", "reopen resets the version floor");
    const old = calls.at(-1);
    await act(() => {
      progress([{}], 0);
      peer.notify("textDocument/didChange", { textDocument: { uri, version: 0 }, contentChanges: [{}] });
    });
    check(current() && !old.signal.aborted, "commit restores the lower bound for progress and edits");
    await act(() => {
      peer.notify("textDocument/didClose", { textDocument: { uri } });
      progress([{}], version);
      progress([], version);
    });
    const opened = calls.length;
    check(old.signal.aborted && !current() && calls.at(-1) !== old &&
      calls.filter(call => !call.signal.aborted).length === 1, "same-version open starts a new epoch");
    await act(() => calls.at(-1).resolve());
    check(current(), "new epoch accepts its own reply");
    await act(() => {
      peer.notify("textDocument/didClose", { textDocument: { uri } });
      progress([{}], 18); progress([], 18);
      version = 2;
      peer.notify("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [{}] });
    });
    check(!document.querySelector("article") && calls.length === opened,
      "a busy new epoch cannot resurrect the previous page");
    await act(() => progress([], version));
    await act(() => calls.at(-1).resolve());
    check(current() && calls.at(-1).expected === version, "an edit alone reopens at a lower version");
    // A selected RPC session with no editor version learns its floor only on
    // the first successful commit. Swapping the Lean page keeps this selection.
    version = 18;
    await act(() => {
      peer.notify("textDocument/didClose", { textDocument: { uri } });
      progress([{}]); progress([]);
    });
    await act(() => calls.at(-1).resolve());
    const active = selectionSignals.at(-1);
    const seen = selectionSignals.length;
    page = replacementPage(onDecoded);
    await act(render);
    check(!document.querySelector("article") && !active.aborted,
      "replacing the Lean page drops runtime data but keeps the host selection");
    const swapped = calls.at(-1);
    await act(() => swapped.resolve(17));
    check(!active.aborted && !current() && !swapped.read && selectionSignals.length === seen,
      "a replacement page must check the committed floor before decoding v17");
    page = replacementPage(onDecoded);
    await act(render);
    await act(() => calls.at(-1).resolve());
    check(current() && selectionSignals.at(-1) === active && selectionSignals.length === seen + 1,
      "v18 can recover with the original live selection");
    const count = calls.length;
    await act(() => progress([{ kind: 2 }], 17));
    check(current() && !active.aborted, "fatal progress from an older version is ignored");
    await act(() => {
      version++;
      peer.notify("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [{}] });
      progress([{ kind: 1 }, { kind: 2 }], version);
    });
    const retry = document.querySelector("header button");
    check(!current() && calls.length === count && retry?.textContent === "Retry" &&
      document.querySelector("article").textContent === "page 18",
      "fatal progress offers retry without waiting for idle or discarding last-good content");
    await act(() => retry.click());
    check(calls.length === count + 1 && calls.at(-1).expected === 19, "retry requests the current edit");
    await act(() => calls.at(-1).resolve());
    check(current() && !document.querySelector("header button"), "successful retry clears terminal status");

    await act(() => { progress([{ kind: 2 }], version); progress([], version); });
    check(document.querySelector("header button") && calls.length === count + 1,
      "a trailing idle alone cannot clear fatal progress");
    await act(() => {
      peer.notify("stopped", undefined);
      progress([{}], version);
      progress([], version);
    });
    check(calls.length === count + 2 && calls.at(-1).expected === version, "Restart File retries the same version");
    await act(() => calls.at(-1).resolve());
    check(current() && !document.querySelector("header button"), "worker progress clears fatal status");

    const previous = selectionSignals.at(-1);
    const decoded = selectionSignals.length;
    generation++;
    page = createPage(onDecoded);
    await act(render);
    check(previous.aborted && !document.querySelector("article") && calls.at(-1).expected === 19,
      "replacement discards runtime data and keeps the open document version");
    await act(() => calls.at(-1).resolve(18));
    check(!current() && !calls.at(-1).read && selectionSignals.length === decoded,
      "replacement rejects a stale reply before decode");
    await act(() => progress([], 19));
    await act(() => calls.at(-1).resolve());
    check(current(), "replacement recovers on matching progress");

    await act(() => { progress([{}], 19); progress([], 19); });
    const inFlight = calls.at(-1);
    const beforeGap = selectionSignals.length;
    generation = null;
    await act(render);
    const detached = calls.length;
    check(inFlight.signal.aborted && !document.querySelector("section"), "loading detaches the old runtime");
    await act(() => {
      version++;
      Object.defineProperty(performance, "now", { configurable: true, value: () => { throw Error("no clock"); } });
      try { peer.notify("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [{}] }); }
      finally { delete performance.now; }
      progress([], version);
    });
    check(calls.length === detached, "no requests without a runtime");
    generation = 3;
    page = replacementPage(onDecoded);
    await act(render);
    check(calls.length > detached && calls.slice(detached).every(call => call.expected === 20) &&
      calls.filter(call => !call.signal.aborted).length === 1, "edit during loading survives");
    await act(() => inFlight.resolve());
    check(!current() && !inFlight.read && selectionSignals.length === beforeGap,
      "a late reply cannot enter the detached runtime");
    const resumed = calls.at(-1);
    await act(() => progress([], version + 1));
    check(calls.at(-1) === resumed && !resumed.signal.aborted, "unrelated idle preserves the pending edit");
    await act(() => progress([], version));
    const retrying = calls.at(-1);
    check(resumed.signal.aborted && retrying !== resumed, "resuming an untimed edit allows an in-flight retry");
    await act(() => retrying.resolve(version - 1));
    await act(() => { progress([], version); progress([], version); });
    check(!retrying.read && !current() && calls.at(-1) === retrying,
      "a failed retry cannot loop on idle notifications");
    await act(() => { progress([{}], version); progress([], version); });
    await act(() => calls.at(-1).resolve());
    check(current(), "new progress after a failed retry recovers the edit");

    await act(() => { progress([{}], version); progress([], version); });
    const held = calls.at(-1), beforeHide = calls.length, beforeDecode = selectionSignals.length;
    hidden = true;
    await act(render);
    check(document.querySelector("b") && !held.signal.aborted, "Suspense keeps the session connected");
    await act(() => held.resolve());
    check(selectionSignals.length === beforeDecode + 1 && calls.length === beforeHide,
      "a reply during Suspense reaches the original decoder exactly once");
    hidden = false;
    await act(render);
    // React 19 development StrictMode replays passive effects on reveal.
    if (held.signal.aborted) {
      check(calls.length === beforeHide + 1 && !current(), "effect replay retires the old selection");
      await act(() => calls.at(-1).resolve());
    }
    check(current(), "the editor recovers on reveal");

    // A new editor can supply different event sources for the same file.
    const oldEditor = calls.at(-1);
    editor = { events: { serverStopped: "new-stop", serverRestarted: "new-restart" } };
    await act(render);
    await act(() => peer.notify("restarted"));
    check(calls.at(-1) === oldEditor && current(), "the old editor has unsubscribed");
    await act(() => peer.notify("new-restart"));
    check(oldEditor.signal.aborted && calls.at(-1).expected === version && peer.subscriptions === 5,
      "the new editor refreshes exactly one connected page");
    await act(() => calls.at(-1).resolve());

    // A full host remount reacquires the file without the previous version.
    host++;
    version = 1;
    await act(render);
    check(!current() && calls.at(-1).expected === undefined, "a fresh host starts at an unknown version");
    await act(() => calls.at(-1).resolve());
    check(current(), "a remounted host can accept a lower first version");
    generation = null;
    await act(render);
    version = 18;
    await act(() => {
      peer.notify("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [{}] });
      progress([], version);
    });
    generation = 4;
    page = createPage(onDecoded);
    await act(render);
    const gap = calls.at(-1);
    await act(() => gap.resolve(17));
    check(!gap.read && !current() && gap.expected === 18, "v18 during loading prevents decoding v17");
    await act(() => progress([], 18));
    await act(() => calls.at(-1).resolve());
    check(current() && gap.signal.aborted, "the replacement accepts v18 after matching idle");
  } finally { await act(() => root.unmount()); }
  check(peer.subscriptions === 0 && calls.at(-1).signal.aborted, "native owner unsubscribes and aborts on unmount");
  check(selectionSignals.at(-1).aborted, "unmount also aborts the selection observed by the decoder");
  return "Editor owner: batched progress, stale restart replies, recovery, reopen, widget replacement and unmount PASS";
}
