// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createElement } from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { openReactRuntime } from "./browser-runtime.mjs";
import { sourceEntry } from "../tests/browser/preview-fixture.mjs";

const heading = "part-root-heading";
const section = "part-root-part-0-heading";

window.measure = async (name, runs) => {
  using cleanup = new DisposableStack();
  const runtime = await openReactRuntime();
  cleanup.defer(() => runtime.dispose());
  const views = runtime.call("CastManualPreview.benchmarkViews");
  const doc = await (await fetch(name + ".typed.json")).json();
  const session = {}, { signal } = new AbortController();
  const sourceMap = { entries: [sourceEntry(heading, 1), sourceEntry(section, 2)] };
  const samples = { full: [], incremental: [] };
  const roots = {};
  // Register cleanup as we acquire each resource. Both roots must unmount before VIR.
  for (const mode of Object.keys(samples)) {
    const container = document.createElement("div");
    document.querySelector("main").append(container);
    cleanup.defer(() => container.remove());
    const root = createRoot(container);
    cleanup.defer(() => root.unmount());
    roots[mode] = { container, root };
  }
  let previous;
  for (let version = 0; version < runs + 3; version++) {
    const title = name + " edit " + version;
    const document = { ...doc, titleString: title, title: [{ kind: "text", value: title }] };
    const data = views.decode(session, signal, { uri: "file:///" + name, version, snapshotRef: {},
      hasErrors: false, sourceMap, document, documentBytes: 0 });
    if (!data) throw Error("Cannot decode " + name);

    const order = version % 2 ? ["full", "incremental"] : ["incremental", "full"];
    const commit = (phase, cursorLine, focus) => {
      const times = {};
      for (const mode of order) {
        const { container, root } = roots[mode];
        const start = performance.now();
        flushSync(() => root.render(createElement(views[mode],
          { data, previous, matchesSelection: true, cursorLine, cursorCharacter: 0 })));
        times[mode] = performance.now() - start;
        const paths = kind => [...container.querySelectorAll("article .vir-verso-block-" + kind)]
          .map(node => node.dataset.versoBlock);
        if (!container.querySelector("article")?.textContent.includes(title) ||
            paths("focused").join() !== focus || paths("changed").join() !== (previous ? heading : ""))
          throw Error(`${name} ${mode} v${version} failed to commit the expected title and markers after ${phase}`);
      }
      // Compare before the next phase can repair a transient mismatch.
      if (!roots.full.container.isEqualNode(roots.incremental.container))
        throw Error(`${name} v${version} full and incremental DOM differ after ${phase}`);
      return times;
    };
    const edit = commit("edit", 1, heading);
    const cursor = commit("cursor move", 2, section);
    // Discard the mount and two warmup pairs.
    if (version >= 3) {
      for (const mode of order)
        samples[mode].push({ edit: edit[mode], cursor: cursor[mode], total: edit[mode] + cursor[mode] });
    }
    previous = data;
  }
  return samples;
};
