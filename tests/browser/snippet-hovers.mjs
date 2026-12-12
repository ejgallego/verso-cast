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
// React 19.2's Activity runs effect cleanups when hidden, and the setups
// again when shown, without rendering again.
// Recreating View on reveal would repair a setter incorrectly published in render.
const activityChild = React.createElement(View);
const activity = mode => {
  let root = roots.get("activity");
  if (!root) {
    const container = document.body.appendChild(Object.assign(document.createElement("div"), { id: "activity" }));
    roots.set("activity", root = createRoot(container));
  }
  root.render(React.createElement(React.StrictMode, null,
    React.createElement(React.Activity, { mode }, activityChild)));
};
window.castHovers = Object.freeze({ render, unmount, activity, hasActivity: Boolean(React.Activity),
  async immediate() {
    // Observe the actual Lean callbacks, since detached DOM nodes alone
    // cannot tell us whether Preact retained the highlighter.
    const { options } = await import("preact");
    const previous = options.vnode;
    const handlers = [];
    options.vnode = vnode => {
      previous?.(vnode);
      if (vnode.type === "code" && vnode.props["data-verso-hovers"])
        handlers.push(new WeakRef(vnode.props.onMouseOver || vnode.props.onmouseover));
    };
    try {
      for (let i = 0; i < 5; i++) {
        render("immediate");
        unmount("immediate");
      }
    } finally { options.vnode = previous; }
    window.retainedHandlers = () => handlers.filter(ref => ref.deref()).length;
    return handlers.length;
  },
  retained: () => released.filter(ref => ref.deref()).length, released: () => released.length });
render("app");
window.castHoversReady = true;
