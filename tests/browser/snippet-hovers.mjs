import { createElement } from "react";
import { createRoot } from "react-dom/client";
import { openReactRuntime } from "../../tools/browser-runtime.mjs";

// Mounts VersoCastTests.SnippetCapabilities.HoverView for snippet-capabilities.mjs.
const runtime = await openReactRuntime();
const View = runtime.call("VersoCastTests.SnippetCapabilities.HoverView");
createRoot(document.getElementById("app")).render(createElement(View, {}));
window.castHoversReady = true;
