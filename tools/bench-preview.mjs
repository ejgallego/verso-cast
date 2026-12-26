// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { execFileSync } from "node:child_process";
import { copyFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { parseArgs } from "node:util";
import { chromium } from "playwright";
import { build } from "esbuild";
import { serveDemo, stageProgram } from "./demo.mjs";
import { pages } from "../tests/reference-manual/pages.mjs";

const { values } = parseArgs({ options: {
  runs: { type: "string", default: "7" }, incremental: { type: "boolean" },
} });
const mode = values.incremental ? "incremental" : "preview";
const runs = Number(values.runs);
if (!Number.isSafeInteger(runs) || runs < 1) throw Error("Expected a positive integer for --runs");
const cwd = resolve(".local/reference-manual");
const site = resolve("_out/bench", mode);
const run = args => execFileSync("lake", args, { cwd, stdio: "inherit" });
execFileSync("node", ["tools/setup-reference-manual.mjs"], { stdio: "inherit" });
run(["build", "CastManualPreview", ...pages.map(p => "+" + p.module + ":olean")]);
run(["env", "lean", "--run", "cast-preview/ExportPages.lean"]);
await stageProgram("CastManualPreview", site, { cwd });
const suffixes = values.incremental ? [".typed.json"] : [".json", ".typed.json"];
for (const { name } of pages)
  for (const suffix of suffixes)
    await copyFile(resolve(cwd, ".cast-preview", name + suffix), resolve(site, name + suffix));
await writeFile(resolve(site, "index.html"), '<main></main><script type="module" src="bench.js"></script>');
await build({ entryPoints: [`tools/bench-${mode}.browser.mjs`], bundle: true, format: "esm",
  define: { "process.env.NODE_ENV": '"production"' }, outfile: resolve(site, "bench.js") });
const { server, url } = await serveDemo(site);
let browser;
try {
  browser = await chromium.launch();
  const page = await browser.newPage();
  page.on("pageerror", error => console.error(error));
  await page.goto(url);
  const results = {};
  for (const { name } of pages) {
    const samples = await page.evaluate(([name, runs]) => window.measure(name, runs), [name, runs]);
    results[name] = samples;
    for (const [format, rows] of Object.entries(samples)) {
      const median = key => rows.map(r => r[key]).sort((a,b) => a-b)[Math.floor(rows.length / 2)].toFixed(1);
      if (values.incremental)
        console.log(name, format, "edit", median("edit"), "ms, cursor", median("cursor"), "ms, pair", median("total"), "ms");
      else
        console.log(name, format, "decode", median("decode"), "ms, reply through commit", median("total"), "ms");
    }
  }
  await writeFile(resolve(site, "samples.json"), JSON.stringify({ chromium: browser.version(), results }, null, 2));
} finally {
  try { await browser?.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}
