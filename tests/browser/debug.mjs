import { createElement } from "react";
import { createRoot } from "react-dom/client";
import { openReactRuntime } from "../../tools/browser-runtime.mjs";

const runtime = await openReactRuntime();
const View = runtime.call("VersoCastTests.Debug.View");
const root = createRoot(document.getElementById("app"));
window.addEventListener("pagehide", () => { try { root.unmount(); } finally { runtime.dispose(); } }, { once: true });
root.render(createElement(View));
