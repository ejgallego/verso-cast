// Bundle a self-contained comparison that also runs directly from file://.
import { execFileSync } from "node:child_process";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";

const root = fileURLToPath(new URL("..", import.meta.url));
const lake = (...args) => execFileSync("lake", args, {
  cwd: root, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"],
});
lake("exe", "cast-assets");
const path = resolve(root, JSON.parse(lake("--json", "query", "+VersoCastPortal:vir")));
const { packages } = JSON.parse(await readFile(path, "utf8"));
const wasm = await readFile(resolve(root, ".vir/runtime.wasm"), "base64");
const members = await Promise.all(packages.map(p => readFile(resolve(dirname(path), p.path), "base64")));
const bundle = await build({
  absWorkingDir: root, entryPoints: ["examples/browser/portal.mjs"], bundle: true,
  minify: true, write: false, format: "esm", target: "es2022", legalComments: "inline",
  define: { CAST_WASM: JSON.stringify(wasm), CAST_PACKAGES: JSON.stringify(members) },
});
const template = await readFile(resolve(root, "examples/browser/portal.html"), "utf8");
const out = resolve(root, "_out/portal/index.html");
await mkdir(dirname(out), { recursive: true });
await writeFile(out, template.replace("/* bundle */", () => bundle.outputFiles[0].text));
console.log(out);
