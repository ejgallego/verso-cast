// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import React from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { createPreviewDocument, Preview, PreviewPanel, PreviewTiming } from "verso-cast/preview";
import { paragraph, previewReply, withPreviewRuntime } from "./browser/preview-fixture.mjs";

const check = (condition, message) => { if (!condition) throw Error(message); };

export async function checkLifetime() {
  await withPreviewRuntime(checkHistory);
  const { replaced, removed, reply } = await withPreviewRuntime(exerciseLifetime);
  // Invoke all three native handlers after disposal. Any entry into the retired
  // interpreter throws here, without a chained catch hiding the failure.
  replaced.resolve(reply);
  removed.reject(Error("late failure"));
  removed.recover(Error("late handler failure"));
  return "React " + React.version + " production: queued replies, Activity, navigation, removal, Suspense reveal and disposal PASS";
}

function exerciseLifetime(createPage) {
  const requests = [];
  let decodes = 0;
  // Drive delivery directly from a layout effect. A real Promise can settle
  // in this interval when React yields before passive cleanup.
  const session = { call(_method, _params, { abortSignal }) {
    return { then(resolve, reject) {
      const request = { resolve, reject, abortSignal };
      requests.push(request);
      return { catch(recover) { request.recover = recover; return Promise.resolve(); } };
    } };
  } };
  const selection = { uri: "file:///Page.lean", session, signal: new AbortController().signal };
  const reply = previewReply(selection.uri, 1);
  const owner = {
    commits: [],
    commit(source, version) { this.commits.push({ source, version }); },
  };
  const page = createPage(() => { decodes++; });
  const waiting = new Promise(() => {});
  const div = document.body.appendChild(document.createElement("div"));
  const root = createRoot(div);
  let onLayout, replaced;
  function Panel({ state }) {
    React.useLayoutEffect(() => { onLayout?.(); });
    return React.createElement("p", null, state.status.kind);
  }
  function Gate({ hidden }) { if (hidden) throw waiting; return null; }
  function Replacement({ request }) {
    React.useLayoutEffect(() => {
      check(!request.abortSignal.aborted && !div.querySelector("p"), "outgoing page removed before passive cleanup");
      request.resolve(reply);
    }, []);
    return null;
  }
  function show(hidden, source = selection, component = page) {
    flushSync(() => root.render(React.createElement(React.Suspense, { fallback: "waiting" },
      React.createElement(Preview, { page: component, selection: source, owner, panel: Panel }), React.createElement(Gate, { hidden }))));
  }
  try {
    for (const hidden of [false, true]) {
      show(false);
      if (hidden) show(true);
      const request = requests.at(-1);
      flushSync(() => root.render(React.createElement(Replacement, { request })));
      check(request.abortSignal.aborted && !selection.signal.aborted, "only the request was retired");
      check(decodes === 0, "removed page decoded a reply during the unmount commit");
    }

    show(false);
    show(true);
    check(div.textContent.includes("waiting") && !requests.at(-1).abortSignal.aborted, "hidden request remains live");
    flushSync(() => requests.at(-1).resolve(reply));
    check(owner.commits.length === 0, "a hidden reply cannot advance the displayed version");
    show(false);
    check(owner.commits.length === 1 && owner.commits[0].source === selection &&
      owner.commits[0].version === 1, "reveal acknowledges the validated version on its original selection");
    check(div.textContent === "ready" && requests.length === 3 && decodes === 1,
      "a hidden page must reveal its reply without restarting or decoding twice");

    show(false, { ...selection });
    replaced = requests.at(-1);
    show(false);
    check(div.textContent === "loading" && owner.commits.length === 1,
      "returning to the original selection starts a new request without recommitting the old page");
    // A different page implementation can reuse the live selection. Deliver
    // the outgoing reply during the new page's layout, before passive cleanup.
    const old = requests.at(-1);
    onLayout = () => {
      check(!old.abortSignal.aborted, "the replaced request has not been cleaned up yet");
      old.resolve(reply);
      onLayout = undefined;
    };
    show(false, selection, createPage(() => { decodes++; }));
    check(!onLayout && decodes === 1, "the retired page must not decode during a same-selection swap");
  } finally {
    root.unmount();
    div.remove();
  }
  check(requests.length === 6 && requests.every(request => request.abortSignal.aborted) &&
    !selection.signal.aborted, "replacement and unmount cancel only the individual attempts");
  return { replaced, removed: requests.at(-1), reply };
}

// Use a native Promise and the normal React scheduler. A flushSync edit can
// overtake a decoded response whose state update has not yet been rendered.
async function checkHistory(createPage) {
  const uri = "file:///History.lean";
  const owner = createPreviewDocument(uri);
  const calls = [], displayed = [], reveals = [];
  let decodes = 0, selection, state, mode = "visible";
  const page = createPage(() => { decodes++; });
  const session = { call(_method, _params, { abortSignal }) {
    return new Promise(resolve => calls.push({ resolve, abortSignal }));
  } };
  const div = document.body.appendChild(document.createElement("div"));
  const root = createRoot(div);
  function Panel(props) {
    React.useLayoutEffect(() => {
      state = props.state;
      displayed.push(state.lastGood?.version);
    });
    return React.createElement(React.Fragment, null,
      React.createElement(PreviewTiming, { state: props.state, visible: true }),
      React.createElement(PreviewPanel, { ...props,
        bridge: { locate: () => ({ found: true, range: {} }) },
        reveal: range => reveals.push(range) }));
  }
  const render = () => root.render(React.createElement(React.Activity, { mode },
    React.createElement(Preview, { page, owner, selection, panel: Panel })));
  const edit = version => flushSync(() => {
    owner.change(version);
    owner.progress(version, false);
  });
  async function deliver(version) {
    const reply = previewReply(uri, version);
    reply.document.content = [paragraph("text")];
    const before = state;
    calls.at(-1).resolve(reply);
    for (let i = 0; i < 120; i++) {
      if (state !== before && state.matchesSelection && state.lastGood.version === version) return;
      await new Promise(requestAnimationFrame);
    }
    throw Error("No commit for version " + version);
  }
  let detach;
  try {
    flushSync(() => {
      detach = owner.connect(session, update => { selection = update.selection; render(); });
    });
    await deliver(1);
    edit(2);
    const queued = calls.at(-1);
    queued.resolve(previewReply(uri, 2));
    await Promise.resolve();
    check(decodes === 2 && state.lastGood.version === 1, "replace after decode and before commit");
    edit(3);
    await deliver(3);
    check(queued.abortSignal.aborted && !displayed.includes(2) && state.previousGood?.version === 1,
      "a superseded candidate cannot be displayed or become the comparison page");

    // Activity restarts the request on the same selection after it consumed the edit.
    check(selection.notifiedAt === undefined, "committing the edit clears its timestamp");
    const count = calls.length;
    flushSync(() => { mode = "hidden"; render(); });
    flushSync(() => { mode = "visible"; render(); });
    check(calls.length === count + 1, "reveal starts one new request");
    await deliver(3);
    const samples = Array.from(div.querySelectorAll("[data-verso-sample-nanos]"), tick => tick.title);
    check(samples.length === 3 && samples[1].startsWith("Last edit · v3") &&
      samples[2].startsWith("Refresh · v3"), "one measurement per edit, got " + samples);

    const block = div.querySelector("article [data-verso-block]");
    const reveal = () => block.dispatchEvent(new MouseEvent("dblclick", { bubbles: true }));
    reveal();
    owner.change(4);
    reveal();
    check(reveals.length === 1, "an edit disables navigation before React replaces the panel");
  } finally {
    detach?.();
    root.unmount();
    div.remove();
  }
}
