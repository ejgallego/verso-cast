import { createRoot } from "react-dom/client";
import { createVirRuntime } from "lean-vir";
import { createBrowserHostBindings } from "lean-vir/host-bindings";
import { createBrowserReactHostBindings } from "lean-vir/react-host-bindings";

const bytes = s => Uint8Array.from(atob(s), c => c.charCodeAt(0));
const runtime = await createVirRuntime({
  requireHostBindings: true,
  wasmBytes: bytes(CAST_WASM),
  irPackageSet: CAST_PACKAGES.map(bytes),
  defaultHostBindings: () => createBrowserHostBindings({ reactHostBindings: createBrowserReactHostBindings }),
});
document.head.appendChild(document.createElement("style")).textContent = runtime.call("VersoCastPortal.css");
const template = document.querySelector("template");
const layer = document.querySelector("#layer");
const sources = runtime.call("VersoCastPortal.sources");
const preview = document.createElement("aside");
for (const [mode, destination] of [["Inline", null], ["Portal", layer]]) {
  const panel = template.content.firstElementChild.cloneNode(true);
  panel.querySelector("h2").textContent = mode;
  panel.querySelector(".path").textContent = destination ? "Rendered Markdown" : "Markdown source";
  document.querySelector("main").appendChild(panel);
  const pre = panel.querySelector("pre");
  if (!destination) pre.after(preview);
  const source = panel.querySelector("output");
  const status = panel.querySelector(".status");
  let original;
  new MutationObserver(() => {
    const code = pre.querySelector("code.hl");
    if (!code) return;
    original ??= code.textContent;
    source.textContent = code.textContent;
    const clean = code.textContent === original;
    status.textContent = clean ? "Source only" : "Includes hover";
    status.classList.toggle("changed", !clean);
    if (destination) {
      const selected = code.querySelector("[data-verso-hover-anchor]")?.textContent;
      preview.textContent = sources[selected] ?? "";
    }
    if (destination && !panel.dataset.ready && code.querySelector('[tabindex="0"]')) {
      panel.dataset.ready = "true";
      if (document.activeElement === document.body && innerWidth >= 820) code.querySelector(".const").focus();
    }
  }).observe(pre, { childList: true, subtree: true, attributes: true });
  createRoot(pre).render(runtime.call("VersoCastPortal.sample", destination));
}
document.querySelector("#clip").onchange = e => document.body.classList.toggle("clipped", e.target.checked);
