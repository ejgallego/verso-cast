import React from "react";
import { createRoot } from "react-dom/client";
import { createVirRuntime } from "lean-vir";
import { createBrowserHostBindings } from "lean-vir/host-bindings";
import { createBrowserReactHostBindings } from "lean-vir/react-host-bindings";
import { compareRenders } from "../../tools/compare-renders.mjs";
import { openReactRuntime } from "../../tools/browser-runtime.mjs";
import { payload, sourceEntry } from "../browser/preview-fixture.mjs";
import { pages } from "./pages.mjs";
import { Preview, PreviewContent, PreviewPanel } from "verso-cast/preview";
import { checkPageState } from "./preview-state.mjs";

// Controlled RPC transport only: real Wasm, Lean decoder, Cast, React and DOM.
// This tests the client lifecycle, not the actual editor/LSP connection.
const staticPages = await Promise.all(pages.map(async ({ name }) =>
  (await fetch(`${name}.ssr.html`)).text()));
const typedDocuments = await Promise.all(pages.map(async ({ name }) =>
  (await fetch(`${name}.typed.json`)).json()));
const documents = [...typedDocuments];
const showStatic = index => {
  const pane = document.getElementById("ssr");
  if (pane) pane.innerHTML = staticPages[index];
};
// Test-only synchronization: act drains React updates/effects and reply handlers,
// including stale replies. Interactive controls still use ordinary React events.
async function settle(action) {
  const previous = globalThis.IS_REACT_ACT_ENVIRONMENT;
  globalThis.IS_REACT_ACT_ENVIRONMENT = true;
  try { await React.act(async () => { await action(); }); }
  finally { globalThis.IS_REACT_ACT_ENVIRONMENT = previous; }
}
let current = 0, malformed = false, hold = false, timed = false, pending = [], calls = 0, documentVersion = 1;
let lastReply, lastRequestSignal, cursorLine = 35, cursorCharacter = 0, articles = 0;
const renderedBlocks = new Set();
const renderedParts = new Set();
// Stub source map: lines 1 and 2 address a block and a heading of any page.
const sampleEntries = [
  sourceEntry("part-root-block-0", 1), sourceEntry("part-root-part-0-heading", 2),
  // The hover tour's first code block is a concat with no DOM of its own.
  sourceEntry("part-root-part-0-block-1", 43),
];
const session = { call(method, params, options) {
  if (method !== "VersoCast.Manual.Preview.Server.document" || params.expectedVersion !== documentVersion)
    throw Error(`unexpected preview request: ${method}`);
  calls++;
  // Call n reports n ms of snapshot wait. Instant replies deliberately
  // overreport encoding time to test the server-only fallback on slow clients.
  const encodeNanos = timed ? 4e5 : 60e9;
  const timing = [["snapshot-wait", "Snapshot", calls * 1e6], ["checked-wait", "Check", 2e5],
    ["evaluate", "Evaluate", 3e5], ["encode", "Encode", encodeNanos]].map(([key, label, nanos]) => ({ key, label, nanos }));
  const result = { uri, version: documentVersion, snapshotRef: Object.freeze({ __rpcref: calls }),
    ...payload(malformed ? null : documents[current], sampleEntries), hasErrors: false, timing };
  lastReply = result;
  lastRequestSignal = options.abortSignal;
  // Deliberately ignore abort for held replies: the native selection guard must work.
  if (hold) return new Promise((resolve, reject) => pending.push({
    signal: options.abortSignal, resolve: () => resolve(result), reject,
  }));
  if (options.abortSignal.aborted) return Promise.reject(Error("aborted"));
  // Timed replies take at least the server time they report, as a real one does.
  if (timed) return new Promise((resolve, reject) => setTimeout(() =>
    options.abortSignal.aborted ? reject(Error("aborted")) : resolve(result), calls + 2));
  return Promise.resolve(result);
} };
const runtime = await createVirRuntime({
  requireHostBindings: true,
  wasmUrl: new URL("widget-runtime.wasm", location.href).href,
  irPackageSet: [new Uint8Array(await (await fetch("widget.irpkg")).arrayBuffer())],
  defaultHostBindings: () => createBrowserHostBindings({
    reactHostBindings(lifecycle) {
      const bindings = createBrowserReactHostBindings(lifecycle);
      const create = bindings["react.node.createElement"];
      return { ...bindings, "react.node.createElement": (tag, props, children) => {
        if (tag === "article") articles++;
        if (props?.["data-verso-block"]) renderedBlocks.add(props["data-verso-block"]);
        if (props?.["data-verso-part"]) renderedParts.add(props["data-verso-part"]);
        return create(tag, props, children);
      } };
    },
  }),
});
// Count attempts at the Wasm boundary, including a callback that enters
// Lean and then discards a stale result without updating React.
let entries = 0;
const callClosure = runtime.callClosure;
runtime.callClosure = function (...args) {
  entries++;
  return callClosure.apply(this, args);
};
const View = runtime.call("CastManualPreview.createComponent");
const root = createRoot(document.getElementById("app"));
let typedRuntime;
let publicSession = session, loadedPage, loadedValue, bridgeHandles, selection, controller;
const lifecycle = [];
// Observe committed state in a test-only layout effect, never a precommit
// publication callback. Production request and presentation code are unchanged.
const revealed = [];
function TestHost({ selection, position, page, view, locate, inspect }) {
  if (typeof page !== "function") throw Error("Missing Lean preview component");
  bridgeHandles = { page, view, locate };
  return React.createElement(Preview, { selection, page, panel: TestPanel,
    bridge: { view, locate }, position, inspect });
}
function TestPanel({ state, bridge, position, inspect }) {
  React.useLayoutEffect(() => {
    if (!state.matchesSelection) return;
    loadedValue = state.lastGood.value;
    loadedPage = inspect(state.lastGood.value);
    lifecycle.push("committed");
  }, [state.lastGood, state.matchesSelection, inspect]);
  return React.createElement(PreviewPanel, { bridge, state, position,
    reveal: range => revealed.push(range) });
}
let uri = "file:///Manual/Intro.lean";
let hidden = false;
const waiting = new Promise(() => {});
function Gate() { if (hidden) throw waiting; return null; }
const render = () => root.render(React.createElement(React.Suspense, { fallback: "Waiting for page" },
  React.createElement(View, { pos: { uri, line: cursorLine, character: cursorCharacter }, pageHost: TestHost, selection }),
  React.createElement(Gate)));
const replaceSelection = notifiedAt => {
  if (controller) { controller.abort(); lifecycle.push("invalidated"); }
  controller = new AbortController();
  selection = Object.freeze({ session: publicSession, uri, expectedVersion: documentVersion,
    signal: controller.signal, notifiedAt });
  render();
};
const edit = (target = uri) => {
  if (target !== uri) return;
  documentVersion++;
  replaceSelection(performance.now());
};
const editExample = text => {
  const document = structuredClone(documents[0]);
  let edited = false;
  const visit = value => {
    if (!value || typeof value !== "object" || edited) return;
    const name = value.fields?.container?.name;
    if (value.kind === "other" && name?.fields?.str === "example" && name.fields.pre.fields?.str === "Manual") {
      // The first child is the summary; change the actual first body paragraph.
      const paragraph = value.fields.content.slice(1).find(child => child.kind === "para");
      if (!paragraph) throw Error("reference example has no body paragraph");
      paragraph.value = [{ kind: "text", value: text }];
      edited = true;
      return;
    }
    Object.values(value).forEach(child => Array.isArray(child) ? child.forEach(visit) : visit(child));
  };
  visit(document);
  if (!edited) throw Error("reference example not found");
  documents[0] = document;
  edit();
};
window.manualPreview = {
  get entries() { return entries; },
  get loadedPage() { return loadedPage; },
  get referencePreserved() { return loadedPage?.snapshotRef === lastReply?.snapshotRef; },
  get sessionPreserved() { return loadedPage?.session === publicSession; },
  get signalPreserved() {
    return !!selection && loadedPage?.signal === selection.signal && loadedPage.signal !== lastRequestSignal;
  },
  get lifecycle() { return [...lifecycle]; },
  refreshPublic: () => settle(replaceSelection),
  renderPublic: () => settle(render),
  replaceSession: () => settle(() => { publicSession = { ...session }; replaceSelection(); }),
  // Also exercise the same decoder directly, outside the RPC and editor shell.
  async renderTyped(index, malformed = false) {
    if (!pages[index]) throw Error("unknown sample page");
    typedRuntime ??= await openReactRuntime();
    await settle(() => root.render(typedRuntime.call("CastManualPreview.renderStructured",
      malformed ? null : typedDocuments[index])));
  },
  async checkRenderParity() {
    typedRuntime ??= await openReactRuntime();
    const index = pages.findIndex(page => page.name === "intro");
    // The local body benchmark supplies the complete map from the Lean server.
    const paragraph = sourceEntry("part-root-block-0", 1);
    paragraph.range.start.character = "3";
    const sourceMap = { entries: [paragraph, sourceEntry("part-root-part-3-heading", 2)] };
    for (const highlightChanges of [false, true]) {
      compareRenders(typedRuntime, "intro", typedDocuments[index], { highlightChanges });
      compareRenders(typedRuntime, "intro", typedDocuments[index], { highlightChanges, sourceMap });
    }
  },
  get calls() { return calls; },
  get revealed() { return [...revealed]; },
  checkPageState: () => checkPageState(bridgeHandles.page, documents[1], settle),
  // Exercise the compiled decoder and view on a small, deterministic source map.
  async traceFocus(doc, paths) {
    const uri = "file:///Paths.lean";
    const entries = paths.map((path, index) => sourceEntry(path, index + 1));
    const session = { async call() {
      return { uri, version: 1, snapshotRef: {}, hasErrors: false,
        ...payload(doc, entries) };
    } };
    const controller = new AbortController();
    const selection = { session, uri, expectedVersion: 1, signal: controller.signal };
    const host = document.createElement("div");
    const scratch = createRoot(host);
    const move = line => settle(() => scratch.render(React.createElement(Preview, {
      page: bridgeHandles.page, selection, panel: PreviewContent, cursor: { line, character: 0 },
    })));
    const moves = [];
    try {
      await move(0);
      for (const line of [...entries.map(e => Number(e.range.start.line)), 0]) {
        renderedBlocks.clear();
        renderedParts.clear();
        await move(line);
        moves.push({ blocks: [...renderedBlocks].sort(), parts: [...renderedParts].sort(),
          focused: [...host.querySelectorAll("[data-verso-focus=cursor]")].map(n => n.dataset.versoBlock) });
      }
      return moves;
    } finally {
      controller.abort();
      await settle(() => scratch.unmount());
    }
  },
  async checkBridgeGuards() {
    const { view, locate } = bridgeHandles;
    const locateBad = [
      locate(null, "part-root-block-0"),
      locate(undefined, "part-root-block-0"),
      locate(loadedValue, null),
      locate(loadedValue, 42),
    ];
    const host = document.createElement("div");
    const scratch = createRoot(host);
    try {
      await settle(() => scratch.render(React.createElement(view, { data: loadedValue })));
      const omittedHeading = host.querySelector("article h1")?.textContent ?? "";
      const invalidCursors = [];
      for (const [cursorLine, cursorCharacter] of [[NaN, 0], [1, 0.5], ["1", 0], [Infinity, 0]]) {
        await settle(() => scratch.render(React.createElement(view, {
          data: loadedValue, previous: null, debug: null, matchesSelection: null,
          cursorLine, cursorCharacter,
        })));
        invalidCursors.push({
          heading: host.querySelector("article h1")?.textContent ?? "",
          focused: !!host.querySelector(".vir-verso-block-focused"),
        });
      }
      return { locateBad, omittedHeading, invalidCursors };
    } finally {
      await settle(() => scratch.unmount());
    }
  },
  get activeRequest() { return !!controller && !controller.signal.aborted; },
  get pendingCount() { return pending.length; },
  get abortedCount() { return pending.filter(reply => reply.signal.aborted).length; },
  async select(index) {
    if (!pages[index]) throw Error("unknown sample page");
    current = index; uri = `file:///${pages[index].module.replaceAll(".", "/")}.lean`;
    const picker = document.getElementById("sample");
    if (picker) picker.value = String(index);
    showStatic(index); await settle(replaceSelection);
  },
  edit: target => settle(() => edit(target)),
  get articles() { return articles; },
  renderedBlocks,
  moveCursor: (line, character = 0) => settle(() => {
    cursorLine = line;
    cursorCharacter = character;
    render();
  }),
  timed(value) { timed = value; },
  editExample: text => settle(() => editExample(text)),
  render: () => settle(render),
  malformed: value => settle(() => { malformed = value; edit(); }),
  hold(value) { hold = value; },
  hide: value => settle(() => { hidden = value; render(); }),
  reject: error => settle(() => pending.shift().reject(error)),
  async release() {
    const replies = pending; pending = [];
    await settle(() => { replies.forEach(reply => reply.resolve()); });
    return replies.length;
  },
  dispose() {
    try { controller.abort(); root.unmount(); }
    finally { try { typedRuntime?.dispose(); } finally { runtime.dispose(); } }
  },
};
const picker = document.getElementById("sample");
if (picker) {
  pages.forEach(({ title }, index) => picker.add(new Option(title, String(index))));
  picker.addEventListener("change", () => window.manualPreview.select(Number(picker.value)));
}
showStatic(0);
await settle(replaceSelection);
