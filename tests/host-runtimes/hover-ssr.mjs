// Run in a separate Node process so the VIR bindings and renderer use the
// same Preact instance, without affecting the React tests.
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { createElement } from "preact/compat";
import { renderToString } from "preact-render-to-string";

registerHooks({
  resolve(name, context, next) {
    if (name === "react" || name === "react-dom" || name === "react-dom/client")
      return next(name === "react-dom/client" ? "preact/compat/client" : "preact/compat",
        { ...context, parentURL: import.meta.url });
    return next(name, context);
  },
});
const { openTestRuntime } = await import("../runtime.mjs");
const { runtime } = await openTestRuntime("+VersoCastTests.SnippetCapabilities:vir");
try {
  const View = runtime.call("VersoCastTests.SnippetCapabilities.HoverView");
  const Custom = runtime.call("VersoCastTests.SnippetCapabilities.CustomTokenView");
  const live = () => runtime.hostState.leanObjectHandleCells.size;
  const baseline = live();
  for (let i = 0; i < 5; i++) {
    assert.match(renderToString(createElement(View)), /data-verso-hovers/);
    assert.match(renderToString(createElement(Custom)), /bp_decl_namespace/);
  }
  // Finalizers can release handles that keep other handles alive.
  for (let i = 0; i < 10 && live() > baseline; i++) {
    global.gc();
    await new Promise(resolve => setImmediate(resolve));
  }
  assert.equal(live(), baseline, "server rendering retains no per-render VIR handles");
  console.log("Preact hover SSR releases VIR handles PASS");
} finally { runtime.dispose(); }
