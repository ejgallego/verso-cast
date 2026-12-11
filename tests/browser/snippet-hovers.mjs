// Mounts VersoCastTests.SnippetCapabilities.HoverView for snippet-capabilities.mjs.
// Bundled once per runtime (React 19, React 18, preact/compat) by aliasing "react".
import * as React from "react";
import { createRoot } from "react-dom/client";
import { openReactRuntime } from "../../tools/browser-runtime.mjs";

const runtime = await openReactRuntime();
const View = runtime.call("VersoCastTests.SnippetCapabilities.HoverView");
const roots = new Map();
const render = (id, props = {}) => {
  let root = roots.get(id);
  if (!root) {
    const container = document.getElementById(id) ?? document.body.appendChild(
      Object.assign(document.createElement("div"), { id }));
    roots.set(id, root = createRoot(container));
  }
  root.render(React.createElement(React.StrictMode, null, React.createElement(View, props)));
};
// Unmount a root, holding only weak references to its code elements, so the
// test can check that nothing retains an unmounted highlighter.
const released = [];
const unmount = id => {
  const container = document.getElementById(id);
  for (const code of container.querySelectorAll("code.hl.lean")) released.push(new WeakRef(code));
  roots.get(id).unmount();
  roots.delete(id);
  container.remove();
};
window.castHovers = Object.freeze({ render, unmount,
  retained: () => released.filter(ref => ref.deref()).length, released: () => released.length });
render("app");
window.castHoversReady = true;
