// Bundled once per runtime: React 19, React 18 (the VS Code Infoview) and
// preact/compat (static sites), by aliasing "react". The Lean renderer's
// bindings import "react" too, so the whole page runs on the selected runtime.
import * as React from "react";
import { createRoot } from "react-dom/client";
import { createBoundary } from "verso-cast/boundary";
import { openReactRuntime } from "../../tools/browser-runtime.mjs";

const h = React.createElement;
const caught = [];
const { Boundary, useBoundarySignal } = createBoundary(React, {
  onError: (error, { name, resetKey }) => caught.push({ message: error.message, name, resetKey }),
});

// A Verso Run placement: starts work for its source, cancelled by the boundary's signal.
const runs = [];
function RunPlacement({ id, source, attributes }) {
  const signal = useBoundarySignal();
  React.useEffect(() => { runs.push({ id, source, signal }); }, [signal, id, source]);
  return h("section", { ...attributes, "data-run": id }, `run ${id}: ${source}`);
}

// A Blueprint graph: rejects a node it does not know, while rendering.
function BlueprintGraph({ nodes, attributes }) {
  if (nodes.includes("bad")) throw Error("unknown node bad");
  return h("figure", { ...attributes, "data-graph": nodes.join(",") }, `graph of ${nodes.length}`);
}

function Badge({ label }) {
  return h("mark", { "data-badge": label }, label);
}

// "absent" is not a function: the checked lookup must refuse it.
const registry = { "run-placement": RunPlacement, "blueprint-graph": BlueprintGraph, badge: Badge,
  absent: "not a component" };

const runtime = await openReactRuntime();
const root = createRoot(document.getElementById("app"));
let revision = 0;
let committed = 0;
function Commit({ node, revision }) {
  React.useLayoutEffect(() => { committed = revision; });
  return node;
}
window.castHost = Object.freeze({
  runtime: document.documentElement.dataset.runtime,
  version: React.version,
  render(version, focus = "") {
    const node = runtime.call("VersoCastTests.HostComponents.render", Boundary, registry,
      BigInt(version), focus);
    root.render(h(React.StrictMode, null, h(Commit, { node, revision: ++revision })));
    return revision;
  },
  committed: () => committed,
  runs: () => runs.map(({ id, source, signal }) => ({ id, source, aborted: signal?.aborted ?? null })),
  caught: () => caught.slice(),
  unmount: () => root.unmount(),
});
