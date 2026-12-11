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
// lays out again only when its nodes change.
let layouts = 0;
function BlueprintGraph({ nodes, attributes }) {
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
const registry = { "run-placement": RunPlacement, "blueprint-graph": BlueprintGraph,
  "blueprint-theorem": BlueprintTheorem, badge: Badge, absent: "not a component" };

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
function hydrate(serverHtml) {
  const { Boundary } = createBoundary(React, { hydrate: true });
  const Live = ({ text, attributes }) => h("b", { ...attributes, "data-client": "" }, text);
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "hydrated";
  container.innerHTML = serverHtml;
  const errors = [];
  hydrateRoot(container, h(Boundary, { resetKey: "h", name: "live", component: Live, json: '{"text":"live"}',
    attributes: { "data-verso-block": "b1" }, staticFallback: h("i", { "data-fallback": "yes" }, "static") }),
    { onRecoverableError: error => errors.push(String(error)) });
  return errors;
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
  caught: () => caught.slice(),
  checkThrowingReporter,
  hydrate,
  unmount: () => root.unmount(),
});
