import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { createVirRuntime } from "lean-vir/vir-runtime-node";
import { createBrowserHostBindings } from "lean-vir/host-bindings";
import { createBrowserReactHostBindings } from "lean-vir/react-host-bindings";

export const root = fileURLToPath(new URL("..", import.meta.url));

/** Bundle the React 19 host and the static site adapter separately. */
export function hostRuntimeBuilds() {
  const modules = resolve(root, "tests/host-runtimes/node_modules");
  if (!existsSync(resolve(modules, "preact")))
    throw Error("Preact is missing: run `npm run setup:host-runtimes`");
  return { nodePaths: [modules], aliases: {
    react19: {},
    preact: { react: "preact/compat", "react-dom": "preact/compat", "react/jsx-runtime": "preact/jsx-runtime" },
  } };
}

// Public Lake queries, not paths inferred from OLean locations.
export function query(target, { cwd = root } = {}) {
  return resolve(cwd, JSON.parse(execFileSync("lake", ["--json", "query", target], {
    cwd, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"],
  })));
}

export async function openTestRuntime(target = "+VersoCastTests:vir", { cwd = root, configureBindings } = {}) {
  execFileSync("lake", ["exe", "cast-assets"], { cwd: root, stdio: "inherit" });
  const identity = JSON.parse(await readFile(resolve(root, ".vir/runtime.json"), "utf8"));
  const wasmBytes = await readFile(resolve(root, ".vir/runtime.wasm"));
  assert.equal(createHash("sha256").update(wasmBytes).digest("hex"), identity.sha256);
  const runtime = await createVirRuntime({
    requireHostBindings: true,
    wasmBytes,
    irPackageSet: pathToFileURL(query(target, { cwd })).href,
    fetchBytes: url => readFile(fileURLToPath(url)),
    // VIR owns this fresh provider and its cleanup, not a copied host adapter.
    defaultHostBindings: () => {
      const bindings = createBrowserHostBindings({ reactHostBindings: createBrowserReactHostBindings });
      configureBindings?.(bindings);
      return bindings;
    },
  });
  return { runtime, identity };
}
