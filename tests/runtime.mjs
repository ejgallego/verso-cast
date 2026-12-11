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

/** The other React runtimes hosts use, React 18 (the VS Code Infoview) and
 * preact/compat (static sites), as esbuild aliases for "react". They live in
 * tests/host-runtimes: their peer ranges conflict with this package's React 19. */
export function hostRuntimeBuilds() {
  const modules = resolve(root, "tests/host-runtimes/node_modules");
  if (!existsSync(resolve(modules, "preact")) || !existsSync(resolve(modules, "react")))
    throw Error("React 18 and Preact are missing: run `npm run setup:host-runtimes`");
  return { nodePaths: [modules], aliases: {
    react19: {},
    react18: { react: resolve(modules, "react"), "react-dom": resolve(modules, "react-dom") },
    preact: { react: "preact/compat", "react-dom": "preact/compat", "react/jsx-runtime": "preact/jsx-runtime" },
  } };
}

// Public Lake queries, not paths inferred from OLean locations.
export function query(target, { cwd = root } = {}) {
  return resolve(cwd, JSON.parse(execFileSync("lake", ["--json", "query", target], {
    cwd, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"],
  })));
}

export async function openTestRuntime(target = "+VersoCastTests:vir", { cwd = root } = {}) {
  execFileSync("lake", ["exe", "cast-assets"], { cwd: root, stdio: "inherit" });
  const identity = JSON.parse(await readFile(resolve(root, ".vir/runtime.json"), "utf8"));
  const wasmBytes = await readFile(resolve(root, ".vir/runtime.wasm"));
  assert.equal(createHash("sha256").update(wasmBytes).digest("hex"), identity.sha256);
  const runtime = await createVirRuntime({
    wasmBytes,
    irPackageSet: pathToFileURL(query(target, { cwd })).href,
    fetchBytes: url => readFile(fileURLToPath(url)),
    // VIR owns this fresh provider and its cleanup, not a copied host adapter.
    defaultHostBindings: () => createBrowserHostBindings({
      reactHostBindings: createBrowserReactHostBindings,
    }),
  });
  return { runtime, identity };
}
