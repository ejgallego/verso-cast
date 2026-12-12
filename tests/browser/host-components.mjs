// Bundled once per runtime: React 19, React 18 (the VS Code Infoview) and
// preact/compat (static sites), by aliasing "react". The Lean renderer's
// bindings import "react" too, so the whole page runs on the selected runtime.
import * as React from "react";
import { createRoot, hydrateRoot } from "react-dom/client";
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

// A Blueprint graph: rejects a node it does not know, while rendering, and
// lays out again only when its nodes change. Registered memoized, it renders
// again only when its props change.
let layouts = 0, graphRenders = 0;
function BlueprintGraph({ nodes, attributes }) {
  graphRenders++;
  if (nodes.includes("bad")) throw Error("unknown node bad");
  React.useEffect(() => { layouts++; }, [nodes]);
  return h("figure", { ...attributes, "data-graph": nodes.join(",") }, `graph of ${nodes.length}`);
}

// A Blueprint theorem around Verso content, as a memoized component object.
const BlueprintTheorem = React.memo(function BlueprintTheorem({ label, attributes, children }) {
  return h("div", { ...attributes, "data-theorem": label }, h("strong", null, "Theorem"), children);
});

function Badge({ label }) {
  return h("mark", { "data-badge": label }, label);
}

// "absent" is not a component, and "toString" only an inherited property:
// the checked lookup must refuse both.
const registry = { "run-placement": RunPlacement, "blueprint-graph": React.memo(BlueprintGraph),
  "blueprint-theorem": BlueprintTheorem, badge: Badge, absent: h("div") };

const runtime = await openReactRuntime();
const View = runtime.call("VersoCastTests.HostComponents.create", Boundary, registry);
const root = createRoot(document.getElementById("app"));
let revision = 0;
let committed = 0;
function Commit({ children, revision }) {
  React.useLayoutEffect(() => { committed = revision; });
  return children;
}

// A host whose onError throws still shows the fallback.
function checkThrowingReporter() {
  const { Boundary } = createBoundary(React, { onError: () => { throw Error("reporter failed"); } });
  const Fails = () => { throw Error("component failed"); };
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "reporter";
  createRoot(container).render(h("p", null, "kept ",
    h(Boundary, { resetKey: "r", name: "fails", inline: true }, h(Fails))));
}

// Hydrate server markup: the first render repeats it, then the component takes over.
const errors = [], clicks = [];
let preserved, insert, resolveGraph, rejectGraph;
function hydrateDocument(html) {
  const { Boundary } = createBoundary(React, { hydrate: true });
  const Document = runtime.call("VersoCastTests.HostComponents.create", Boundary, registry);
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "whole";
  container.innerHTML = html;
  const article = container.querySelector("article");
  preserved = () => article === container.querySelector("article");
  hydrateRoot(container, h(Document, { version: 1 }),
    { onRecoverableError: error => errors.push(String(error)) });
}

function lazyGraph() {
  const graph = React.lazy(() => new Promise((resolve, reject) => {
    resolveGraph = () => resolve({ default: BlueprintGraph });
    rejectGraph = () => reject(Error("graph loader failed"));
  }));
  const Document = runtime.call("VersoCastTests.HostComponents.create", Boundary,
    { ...registry, "blueprint-graph": graph });
  const container = document.body.appendChild(document.createElement("div"));
  container.className = "lazy";
  createRoot(container).render(h(Document, { version: 1 }));
}

function hydrate(serverHtml) {
  const { Boundary } = createBoundary(React, { hydrate: true });
  const Live = ({ text, attributes }) => h("b", { ...attributes, "data-client": "" }, text);
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "hydrated";
  container.innerHTML = serverHtml;
  const Button = ({ attributes }) => h("button", attributes, "inserted");
  const extra = document.body.appendChild(document.createElement("div"));
  extra.id = "inserted";
  const extraRoot = createRoot(extra);
  insert = id => extraRoot.render(h(Boundary, { resetKey: "added", component: Button, json: "{}",
    attributes: { onClick: () => clicks.push(id) },
    staticFallback: () => { throw Error("late placeholder"); } }));
  hydrateRoot(container, h(Boundary, { resetKey: "h", name: "live", component: Live, json: '{"text":"live"}',
    attributes: { "data-verso-block": "b1" }, staticFallback: h("i", { "data-fallback": "yes" }, "static") }),
    { onRecoverableError: error => errors.push(String(error)) });

}

window.castHost = Object.freeze({
  runtime: document.documentElement.dataset.runtime,
  version: React.version,
  render(version, focus = "") {
    root.render(h(React.StrictMode, null,
      h(Commit, { revision: ++revision }, h(View, { version, focus }))));
    return revision;
  },
  committed: () => committed,
  runs: () => runs.map(({ id, source, signal }) => ({ id, source, aborted: signal?.aborted ?? null })),
  layouts: () => layouts,
  graphRenders: () => graphRenders,
  caught: () => caught.slice(),
  checkThrowingReporter,
  hydrate, hydrateDocument, lazyGraph,
  errors: () => errors.slice(),
  preserved: () => preserved(),
  insert: id => insert(id),
  clicks: () => clicks.slice(),
  finishGraph(fail) {
    if (!resolveGraph) throw Error("lazy graph never started");
    if (fail) rejectGraph(); else resolveGraph();
    resolveGraph = rejectGraph = undefined;
  },
  unmount: () => root.unmount(),
});
