// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createElement } from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { openReactRuntime } from "./browser-runtime.mjs";
import { sourceEntry } from "../tests/browser/preview-fixture.mjs";

const heading = "part-root-heading";
const section = "part-root-part-0-heading";

window.measure = async (name, runs) => {
  const runtime = await openReactRuntime();
  const roots = {};
  try {
    const views = runtime.call("CastManualPreview.benchmarkViews");
    const doc = await (await fetch(name + ".typed.json")).json();
    const session = {}, { signal } = new AbortController();
    const sourceMap = { entries: [sourceEntry(heading, 1), sourceEntry(section, 2)] };
    const samples = { full: [], incremental: [] };
    // Keep two mounted roots so both paths update the preceding version.
    for (const mode of Object.keys(samples)) {
      const container = document.createElement("div");
      document.querySelector("main").append(container);
      roots[mode] = { container, root: createRoot(container) };
    }
    let previous;
    for (let version = 0; version < runs + 3; version++) {
      const title = name + " edit " + version;
      const document = { ...doc, titleString: title, title: [{ kind: "text", value: title }] };
      const data = views.decode(session, signal, { uri: "file:///" + name, version, snapshotRef: {},
        hasErrors: false, sourceMap, document, documentBytes: 0 });
      if (!data) throw Error("Cannot decode " + name);
      for (const mode of version % 2 ? ["full", "incremental"] : ["incremental", "full"]) {
        const { container, root } = roots[mode];
        const commit = cursorLine => {
          const start = performance.now();
          flushSync(() => root.render(createElement(views[mode],
            { data, previous, matchesSelection: true, cursorLine, cursorCharacter: 0 })));
          const elapsed = performance.now() - start;
          const paths = kind => [...container.querySelectorAll("article .vir-verso-block-" + kind)]
            .map(node => node.dataset.versoBlock);
          if (!container.querySelector("article")?.textContent.includes(title) ||
              paths("focused").join() !== (cursorLine === 1 ? heading : section) ||
              paths("changed").join() !== (previous ? heading : ""))
            throw Error(`${name} ${mode} v${version} line ${cursorLine} failed to commit the expected edit and markers`);
          return elapsed;
        };
        const edit = commit(1);
        const cursor = commit(2);
        // Discard the mount and two warmup pairs.
        if (version >= 3) samples[mode].push({ edit, cursor, total: edit + cursor });
      }
      // Check the whole subtree after both cursor moves, outside the timed commits.
      if (!roots.full.container.isEqualNode(roots.incremental.container))
        throw Error(`${name} v${version} full and incremental DOM differ after cursor movement`);
      previous = data;
    }
    return samples;
  } finally {
    for (const { container, root } of Object.values(roots)) {
      root.unmount();
      container.remove();
    }
    runtime.dispose();
  }
};
