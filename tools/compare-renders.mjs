// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createElement } from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { sourceEntry } from "../tests/browser/preview-fixture.mjs";

// Keep the edited node and both cursor positions fixed across versions.
// The paragraph fixture changes only the inline text, preserving every path.
function scenario(doc, sourceMap) {
  if (!sourceMap) return {
    entries: [sourceEntry("part-root-heading", 1), sourceEntry("part-root-part-0-heading", 2)],
    edit: value => ({ ...doc, titleString: value, title: [{ kind: "text", value }] }),
  };
  const index = doc.content.findIndex(block => block.kind === "para");
  const paragraph = doc.content[index];
  const target = sourceMap.entries.find(entry => entry.path === "part-root-block-" + index);
  const move = sourceMap.entries.findLast(entry => entry.path.endsWith("-heading"));
  if (!paragraph || !target || !move) throw Error("Missing mapped paragraph or heading in " + doc.titleString);
  return {
    entries: [target, move],
    edit(value) {
      const updated = { ...paragraph, value: [...paragraph.value, { kind: "text", value }] };
      return { ...doc, content: doc.content.with(index, updated) };
    },
  };
}

// CI exercises a mount and one edit without collecting timings. The
// benchmark adds two warmup versions and then records the requested pairs.
export function compareRenders(runtime, name, doc, { highlightChanges = false, runs = 0, sourceMap } = {}) {
  using cleanup = new DisposableStack();
  const views = runtime.call("CastManualPreview.benchmarkViews");
  const session = {}, { signal } = new AbortController();
  const { entries, edit: editDocument } = scenario(doc, sourceMap);
  const [target, move] = entries;
  sourceMap ??= { entries };
  const samples = { full: [], incremental: [] };
  const roots = {};
  // Register cleanup as we acquire each resource. Both roots must unmount before VIR.
  for (const mode of Object.keys(samples)) {
    const container = document.createElement("div");
    document.body.append(container);
    cleanup.defer(() => container.remove());
    const root = createRoot(container);
    cleanup.defer(() => root.unmount());
    roots[mode] = { container, root };
  }
  let previous;
  const versions = runs ? runs + 3 : 2;
  for (let version = 0; version < versions; version++) {
    const marker = name + " edit [" + version + "]";
    const document = editDocument(marker);
    // Derive the oracle independently of whether we passed a previous
    // snapshot to the incremental view.
    const changedPath = highlightChanges && version > 0 ? target.path : undefined;
    const data = views.decode(session, signal, { uri: "file:///" + name, version, snapshotRef: {},
      hasErrors: false, sourceMap, document });
    if (!data) throw Error("Cannot decode " + name);

    const order = version % 2 ? ["full", "incremental"] : ["incremental", "full"];
    const commit = (phase, { path, range }) => {
      const cursorLine = Number(range.start.line), cursorCharacter = Number(range.start.character);
      const times = {};
      for (const mode of order) {
        const { container, root } = roots[mode];
        const start = runs ? performance.now() : 0;
        flushSync(() => root.render(createElement(views[mode],
          { data, previous, matchesSelection: true, cursorLine, cursorCharacter,
            changedPath: mode === "full" ? changedPath : undefined })));
        if (runs) times[mode] = performance.now() - start;
        const paths = kind => [...container.querySelectorAll("article .vir-verso-block-" + kind)]
          .map(node => node.dataset.versoBlock);
        if (!container.querySelector("article")?.textContent.includes(marker) ||
            paths("focused").join() !== path || paths("changed").join() !== (changedPath ?? ""))
          throw Error(`${name} ${mode} v${version} failed to commit the expected text and markers after ${phase}`);
      }
      // Compare before the next phase can repair a transient mismatch.
      if (!roots.full.container.isEqualNode(roots.incremental.container))
        throw Error(`${name} v${version} full and incremental DOM differ after ${phase}`);
      return times;
    };
    const edit = commit("edit", target);
    const cursor = commit("cursor move", move);
    // Discard the mount and two warmup pairs.
    if (version >= 3) {
      for (const mode of order)
        samples[mode].push({ edit: edit[mode], cursor: cursor[mode], total: edit[mode] + cursor[mode] });
    }
    if (highlightChanges) previous = data;
  }
  return samples;
}
