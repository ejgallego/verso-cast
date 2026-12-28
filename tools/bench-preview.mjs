// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { execFileSync } from "node:child_process";
import { copyFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { parseArgs } from "node:util";
import { chromium } from "playwright";
import { build } from "esbuild";
import { pairedSavings, summarize } from "./bench-stats.mjs";
import { serveDemo, stageProgram } from "./demo.mjs";
import { pages } from "../tests/reference-manual/pages.mjs";

const { values } = parseArgs({ options: {
  runs: { type: "string" }, incremental: { type: "boolean" },
  "highlight-changes": { type: "boolean", default: false },
} });
const mode = values.incremental ? "incremental" : "preview";
const highlightChanges = values["highlight-changes"];
if (highlightChanges && !values.incremental) throw Error("--highlight-changes requires --incremental");
const runs = Number(values.runs ?? (values.incremental ? 8 : 7));
if (!Number.isSafeInteger(runs) || runs < 1) throw Error("Expected a positive integer for --runs");
const cwd = resolve(".local/reference-manual");
const site = resolve("_out/bench", highlightChanges ? "incremental-highlighted" : mode);
if (values.incremental) console.log("Change highlighting", highlightChanges ? "on" : "off");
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

const errors = [];
const results = {};
let chromiumVersion;
{
  await using cleanup = new AsyncDisposableStack();
  const { server, url } = await serveDemo(site);
  cleanup.use(server);
  const browser = cleanup.use(await chromium.launch());
  chromiumVersion = browser.version();
  const page = await browser.newPage();
  page.on("pageerror", error => errors.push(error));
  await page.goto(url);
  for (const { name } of pages) {
    results[name] = await page.evaluate(args => window.measure(...args), [name, runs, highlightChanges]);
    if (errors.length) break;
  }
}
// Include errors from the final page and teardown before reporting any measurements.
if (errors.length) throw new AggregateError(errors, "Uncaught browser errors during preview benchmark");

const paired = values.incremental ? {} : undefined;
for (const [name, samples] of Object.entries(results)) {
  for (const [format, rows] of Object.entries(samples)) {
    const median = key => summarize(rows.map(row => row[key])).median.toFixed(1);
    if (values.incremental)
      console.log(name, format, "edit", median("edit"), "ms, cursor", median("cursor"), "ms, pair", median("total"), "ms");
    else
      console.log(name, format, "decode", median("decode"), "ms, reply through commit", median("total"), "ms");
  }
  if (paired) {
    paired[name] = pairedSavings(samples);
    const { medianSavedMs, wins, runs } = paired[name];
    console.log(name, "median paired savings", medianSavedMs.toFixed(1), "ms, incremental wins", `${wins}/${runs}`);
  }
}
await writeFile(resolve(site, "samples.json"), JSON.stringify({ chromium: chromiumVersion,
  highlightChanges: values.incremental ? highlightChanges : undefined, results, paired }, null, 2));
