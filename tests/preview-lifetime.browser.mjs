// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import React from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { usePage } from "../js/preview.mjs";

// Drive delivery directly from a layout effect. A real Promise can settle in
// this same interval when React yields before passive cleanup. This avoids
// relying on a particular frame budget or on a busy loop to force the yield.
export async function checkLifetime() {
  const check = (condition, message) => { if (!condition) throw Error(message); };
  const selection = { uri: "file:///Page.lean", session: {}, signal: new AbortController().signal };
  const reply = { uri: selection.uri, version: 1, hasErrors: false, documentJson: "{}",
    sourceMapJson: "{}", snapshotRef: {} };
  const waiting = new Promise(() => {});
  const div = document.body.appendChild(document.createElement("div"));
  const root = createRoot(div);
  let resolve, starts = 0, stops = 0, decodes = 0;
  const request = (_session, _signal, handlers) => () => {
    starts++;
    resolve = handlers.resolve;
    return () => { stops++; };
  };
  const decode = () => { decodes++; return { ok: true, value: "page" }; };
  function Page() {
    const state = usePage(selection, decode, request);
    return React.createElement("p", null, state.status.kind);
  }
  function Gate({ hidden }) { if (hidden) throw waiting; return null; }
  function Replacement({ priorStops }) {
    React.useLayoutEffect(() => {
      check(stops === priorStops && !div.querySelector("p"), "outgoing page removed before passive cleanup");
      resolve(reply);
    }, []);
    return null;
  }
  function show(hidden) {
    flushSync(() => root.render(React.createElement(React.Suspense, { fallback: "waiting" },
      React.createElement(Page), React.createElement(Gate, { hidden }))));
  }
  try {
    for (const hidden of [false, true]) {
      show(false);
      if (hidden) show(true);
      const priorStops = stops;
      flushSync(() => root.render(React.createElement(Replacement, { priorStops })));
      check(stops === priorStops + 1 && !selection.signal.aborted, "only the request was retired");
      check(decodes === 0, "removed page decoded a reply during the unmount commit");
    }

    show(false);
    show(true);
    check(div.textContent.includes("waiting") && stops === 2, "hidden request remains live");
    flushSync(() => resolve(reply));
    show(false);
    check(div.textContent === "ready" && starts === 3 && decodes === 1,
      "a hidden page must reveal its reply without restarting or decoding twice");
  } finally {
    root.unmount();
    div.remove();
  }
  check(stops === 3, "unmount cleans up each request exactly once");
  return "React " + React.version + " production: removal and Suspense reveal PASS";
}
