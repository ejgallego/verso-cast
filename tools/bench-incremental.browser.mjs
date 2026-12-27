// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { openReactRuntime } from "./browser-runtime.mjs";
import { compareRenders } from "./compare-renders.mjs";

window.measure = async (name, runs, highlightChanges) => {
  using cleanup = new DisposableStack();
  const runtime = await openReactRuntime();
  cleanup.defer(() => runtime.dispose());
  const doc = await (await fetch(name + ".typed.json")).json();
  return compareRenders(runtime, name, doc, { runs, highlightChanges });
};
