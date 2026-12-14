// Mounts VersoCastTests.SnippetCapabilities.HoverView for snippet-capabilities.mjs.
// Bundled once per runtime (React 19, React 18, preact/compat) by aliasing "react".
import * as React from "react";
import { createRoot } from "react-dom/client";
import { createBoundary } from "verso-cast/boundary";
import { openReactRuntime } from "../../tools/browser-runtime.mjs";

const runtime = await openReactRuntime();
const View = runtime.call("VersoCastTests.SnippetCapabilities.HoverView");
const CustomTokenView = runtime.call("VersoCastTests.SnippetCapabilities.CustomTokenView");
const roots = new Map();
// The protected fixture mounts separately from the ordinary hover tests.
const failures = [];
const { Boundary, useBoundarySignal } = createBoundary(React, {
  onError: (error, info) => failures.push([error.message, info.name]),
});
let fail = true;
function HostHover({ text }) {
  const signal = useBoundarySignal();
  if (!signal) throw Error("missing hover signal");
  window.protectedHover.signal = signal;
  if (fail && text === "Nat.add") throw Error("host hover failed");
  return React.createElement("span", { "data-protected-hover": true }, text);
}
window.protectedHover = {
  mount() {
    const node = document.createElement("div");
    node.id = "protected";
    document.body.prepend(node);
    const root = createRoot(node);
    roots.set(node.id, root);
    root.render(React.createElement(React.StrictMode, null,
      runtime.call("VersoCastTests.SnippetCapabilities.protectedCode", Boundary, HostHover)));
  },
  recover() { fail = false; },
  failures,
};
window.customTokens = {
  mount() {
    const node = document.createElement("div");
    node.id = "custom-tokens";
    document.body.prepend(node);
    const root = createRoot(node);
    roots.set(node.id, root);
    root.render(React.createElement(React.StrictMode, null, React.createElement(CustomTokenView)));
  },
};

const render = (id, props = {}, Component = View) => {
  let root = roots.get(id);
  if (!root) {
    const container = document.getElementById(id) ?? document.body.appendChild(
      Object.assign(document.createElement("div"), { id }));
    roots.set(id, root = createRoot(container));
  }
  root.render(React.createElement(React.StrictMode, null, React.createElement(Component, props)));
};
window.mountPortal = (id, target) => {
  const PortalView = runtime.call("VersoCastTests.SnippetCapabilities.PortalView", target);
  return props => render(id, props, PortalView);
};
window.mountMarkdown = (id, target) => {
  const math = props => React.createElement("span", { "data-formula": props["data-verso-math-mode"] }, props.source);
  const View = runtime.call("VersoCastTests.SnippetCapabilities.markdownView", target, math);
  return source => render(id, { source }, View);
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
let portalActivityChild;
const activity = (mode, layer) => {
  if (layer) portalActivityChild ??= React.createElement(
    runtime.call("VersoCastTests.SnippetCapabilities.PortalView", layer));
  let root = roots.get("activity");
  if (!root) {
    const container = document.body.appendChild(Object.assign(document.createElement("div"), { id: "activity" }));
    roots.set("activity", root = createRoot(container));
  }
  root.render(React.createElement(React.StrictMode, null,
    React.createElement(React.Activity, { mode }, layer ? portalActivityChild : activityChild)));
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
        // Even a pointer event before passive effects must not retain a
        // detached token as the dismissal trigger.
        document.querySelector("#immediate .var.token").dispatchEvent(
          new MouseEvent("mouseover", { bubbles: true }));
        unmount("immediate");
      }
    } finally { options.vnode = previous; }
    window.retainedHandlers = () => handlers.filter(ref => ref.deref()).length;
    return handlers.length;
  },
  retained: () => released.filter(ref => ref.deref()).length, released: () => released.length });
render("app");
window.castHoversReady = true;
