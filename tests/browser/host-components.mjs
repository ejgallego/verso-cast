// Bundled once per runtime: React 19 (including the VS Code Infoview) and
// preact/compat (static sites), by aliasing "react". The Lean renderer's
// bindings import "react" too, so the whole page runs on the selected runtime.
import * as React from "react";
import { createRoot, hydrateRoot } from "react-dom/client";
import { createBoundary } from "verso-cast/boundary";
import { openReactRuntime } from "../../tools/browser-runtime.mjs";
import { selectiveTree } from "./hydration-tree.mjs";

const h = React.createElement;
const caught = [];
const { Boundary, useBoundarySignal } = createBoundary(React, {
  onError: (error, { name, resetKey }) =>
    caught.push({ errorName: error.name, message: error.message, name, resetKey }),
});

// A page can change while the individual placement keeps its reset key.
const RunPage = React.createContext(null);
const runs = [];
function RunPlacement({ id, source, attributes }) {
  const parent = useBoundarySignal();
  const page = React.useContext(RunPage);
  React.useEffect(() => {
    if (page === null || parent.aborted) return;
    const task = new AbortController();
    const signal = AbortSignal.any([parent, task.signal]);
    runs.push({ source, page, parent, signal });
    return () => task.abort();
  }, [parent, id, source, page]);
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
  "note-failure": () => { throw Error("note child failed"); },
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

// Mismatched bundles and malformed props should fail inside their own mounts.
function checkInvalidProps() {
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "old-program";
  createRoot(container).render(h("div", null, h("span", null, "kept"),
    h(Boundary, { name: "legacy", resetKey: "legacy", component: Badge, json: '{"label":"old"}' }),
    h(Boundary, { name: "array", resetKey: "array", component: Badge, componentProps: [] })));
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
const errors = [], clicks = [], buttonSignals = [];
let preserved, insert, resolveGraph, rejectGraph;
function hydrateDocument(html) {
  const { Boundary, HydrationRoot } = createBoundary(React);
  const Document = runtime.call("VersoCastTests.HostComponents.create", Boundary, registry);
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "whole";
  container.innerHTML = html;
  const article = container.querySelector("article");
  preserved = () => article === container.querySelector("article");
  hydrateRoot(container, h(HydrationRoot, null, h(Document, { version: 1 })),
    { onRecoverableError: error => errors.push(String(error)) });
}

// A Suspense boundary hydrates after the rest of the root: its mount must
// still repeat the server's render.
let selectiveSection;
function hydrateSelective(html) {
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "selective";
  container.innerHTML = html;
  const section = container.querySelector("section");
  selectiveSection = () => section === container.querySelector("section");
  hydrateRoot(container, selectiveTree(React, createBoundary(React)),
    { onRecoverableError: error => errors.push(String(error)) });
}

// A root that hydrated without mounts: the first mount inserted later renders
// live, never its placeholder.
let renderLate, lateTries = 0;
function hydrateEmpty() {
  const { Boundary, HydrationRoot } = createBoundary(React);
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "empty";
  container.innerHTML = "<article></article>";
  const late = hydrateRoot(container, h(HydrationRoot, null, h("article")),
    { onRecoverableError: error => errors.push(String(error)) });
  renderLate = () => late.render(h(HydrationRoot, null, h("article", null,
    h(Boundary, { resetKey: "late", name: "late",
      staticFallback: () => { lateTries++; throw Error("late placeholder"); } }, h("b", null, "late live")))));
}

// Attributes whose values refer to themselves still compare.
const Cyclic = ({ attributes }) => h("b", null, attributes.context.title);
let cyclicRoot;
function cyclic(title) {
  if (!cyclicRoot) {
    const container = document.body.appendChild(document.createElement("div"));
    container.id = "cyclic";
    cyclicRoot = createRoot(container);
  }
  const context = { title };
  context.self = context;
  cyclicRoot.render(h(Boundary, { resetKey: "cyclic", name: "cyclic", componentProps: {}, component: Cyclic,
    attributes: { context } }));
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
  const { Boundary, HydrationRoot, useBoundarySignal } = createBoundary(React);
  const Live = ({ text, attributes }) => h("b", { ...attributes, "data-client": "" }, text);
  const container = document.body.appendChild(document.createElement("div"));
  container.id = "hydrated";
  container.innerHTML = serverHtml;
  const Button = ({ attributes, ref, children, kind, callback, inherited }) => {
    const signal = useBoundarySignal();
    React.useLayoutEffect(() => { buttonSignals.push(signal); }, [signal]);
    if (inherited !== undefined) throw Error("unexpected inherited prop");
    if (ref != null || children != null || kind !== "action" || callback !== attributes.onClick)
      throw Error("reserved fields or native callback lost");
    return h("button", attributes, "inserted");
  };
  const extra = document.body.appendChild(document.createElement("div"));
  extra.id = "inserted";
  const extraRoot = createRoot(extra);
  insert = id => {
    const onClick = () => clicks.push(id);
    extraRoot.render(h(Boundary, { resetKey: "added", component: Button,
      componentProps: Object.freeze({ key: id, ref: "bad", children: "wrong", attributes: {},
        ["__proto__"]: { inherited: true }, kind: "action", callback: onClick }),
      attributes: { onClick },
      staticFallback: () => { throw Error("late placeholder"); } }));
  };
  hydrateRoot(container, h(HydrationRoot, null, h(Boundary, { resetKey: "h", name: "live", component: Live,
    componentProps: { text: "live" }, attributes: { "data-verso-block": "b1" },
    staticFallback: h("i", { "data-fallback": "yes" }, "static") })),
    { onRecoverableError: error => errors.push(String(error)) });
}

window.castHost = Object.freeze({
  runtime: document.documentElement.dataset.runtime,
  version: React.version,
  render(version, focus = "", page = 1) {
    root.render(h(React.StrictMode, null,
      h(RunPage.Provider, { value: page },
        h(Commit, { revision: ++revision }, h(View, { version, focus })))));
    return revision;
  },
  committed: () => committed,
  runs: () => runs.map(({ source, page, parent, signal }) => ({
    source, page, aborted: signal.aborted, parentAborted: parent.aborted,
    sameParent: parent === runs.at(-1).parent,
  })),
  layouts: () => layouts,
  graphRenders: () => graphRenders,
  caught: () => caught.slice(),
  checkThrowingReporter, checkInvalidProps,
  hydrate, hydrateDocument, lazyGraph, hydrateSelective, hydrateEmpty, cyclic,
  selectiveSection: () => selectiveSection(),
  renderLate: () => renderLate(),
  lateTries: () => lateTries,
  errors: () => errors.slice(),
  preserved: () => preserved(),
  insert: id => insert(id),
  clicks: () => clicks.slice(),
  keptSignal: () => buttonSignals.length === 1 && !buttonSignals[0].aborted,
  finishGraph(fail) {
    if (!resolveGraph) throw Error("lazy graph never started");
    if (fail) rejectGraph(); else resolveGraph();
    resolveGraph = rejectGraph = undefined;
  },
  unmount: () => root.unmount(),
});
