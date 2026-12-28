// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { openReactRuntime } from "./browser-runtime.mjs";
import { compareRenders } from "./compare-renders.mjs";

window.measure = async (name, runs, highlightChanges, bodyEdit) => {
  using cleanup = new DisposableStack();
  const runtime = await openReactRuntime();
  cleanup.defer(() => runtime.dispose());
  const input = await (await fetch(name + (bodyEdit ? ".page.json" : ".typed.json"))).json();
  return compareRenders(runtime, name, bodyEdit ? input.document : input,
    { runs, highlightChanges, sourceMap: bodyEdit ? input.sourceMap : undefined });
};
