// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { openReactRuntime } from "./browser-runtime.mjs";

// Count the browser's outer parse on both sides. Both use the same Lean view
// and React root. Alternate which decoder goes first to spread GC and JIT costs.
window.measure = async (name, runs) => {
  const runtime = await openReactRuntime();
  const container = document.querySelector("main");
  const root = createRoot(container);
  try {
    const formats = {
      string: ["decodeHeld", await (await fetch(name + ".json")).json()],
      structured: ["decodeStructuredHeld", await (await fetch(name + ".typed.json")).json()],
    };
    const samples = { string: [], structured: [] };
    for (let round = -2; round < runs; round++) {
      for (const format of round % 2 ? ["string", "structured"] : ["structured", "string"]) {
        const [method, doc] = formats[format];
        const title = name + " edit " + round + " " + format;
        doc.titleString = title;
        doc.title = format === "string" ? [{ text: title }] : [{ kind: "text", value: title }];
        const wire = JSON.stringify({ document: format === "string" ? JSON.stringify(doc) : doc });
        const start = performance.now();
        const { document: input } = JSON.parse(wire);
        const received = performance.now();
        const held = runtime.call("CastManualPreview." + method, input);
        const decoded = performance.now();
        const tree = runtime.call("CastManualPreview.renderHeld", held);
        flushSync(() => root.render(tree));
        const committed = performance.now();
        if (!tree || !container.querySelector("article")?.textContent.includes(title))
          throw Error(name + " failed to commit " + title);
        if (round >= 0) samples[format].push({ parse: received - start, decode: decoded - received,
          render: committed - decoded, total: committed - start });
      }
    }
    return samples;
  } finally {
    root.unmount();
    runtime.dispose();
  }
};
