// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { execFileSync } from "node:child_process";
import { copyFile, readFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { parseArgs } from "node:util";
import { chromium } from "playwright";
import { build } from "esbuild";
import { withLeanServer } from "./lean-server.mjs";
import { pairedSavings, summarize } from "./bench-stats.mjs";
import { serveDemo, stageProgram } from "./demo.mjs";
import { pages } from "../tests/reference-manual/pages.mjs";

const { values } = parseArgs({ options: {
  runs: { type: "string" }, incremental: { type: "boolean" },
  "body-edit": { type: "boolean", default: false },
  "highlight-changes": { type: "boolean", default: false },
} });
const mode = values.incremental ? "incremental" : "preview";
const bodyEdit = values["body-edit"];
if (bodyEdit && !values.incremental) throw Error("--body-edit requires --incremental");
const highlightChanges = values["highlight-changes"];
if (highlightChanges && !values.incremental) throw Error("--highlight-changes requires --incremental");
const runs = Number(values.runs ?? (values.incremental ? 8 : 7));
if (!Number.isSafeInteger(runs) || runs < 1) throw Error("Expected a positive integer for --runs");
const cwd = resolve(".local/reference-manual");
const site = resolve("_out/bench", mode + (bodyEdit ? "-body" : "") + (highlightChanges ? "-highlighted" : ""));
if (values.incremental) console.log("Change highlighting", highlightChanges ? "on" : "off");
const run = args => execFileSync("lake", args, { cwd, stdio: "inherit" });
execFileSync("node", ["tools/setup-reference-manual.mjs"], { stdio: "inherit" });
run(["build", "CastManualPreview", ...pages.map(p => "+" + p.module + ":olean")]);
await stageProgram("CastManualPreview", site, { cwd });
const mapSizes = {};
if (bodyEdit) {
  // Capture the document and its source map from the same checked snapshot.
  // Shut down Lean before measuring either renderer.
  await withLeanServer(cwd, async ({ connection, openDocument, rpcAt }) => {
    for (const { name, module } of pages) {
      const path = resolve(cwd, module.replaceAll(".", "/") + ".lean");
      const uri = pathToFileURL(path).href;
      await openDocument(uri, await readFile(path, "utf8"), 1);
      try {
        const { sessionId } = await connection.sendRequest("$/lean/rpc/connect", { uri });
        const { document, sourceMap, hasErrors } = await rpcAt(uri, { line: 0, character: 0 })(
          sessionId, "VersoCast.Manual.Preview.Server.document", { expectedVersion: 1 });
        if (hasErrors || !sourceMap.entries.length) throw Error("Invalid checked page " + module);
        mapSizes[name] = sourceMap.entries.length;
        console.log(module, mapSizes[name], "mapped ranges");
        await writeFile(resolve(site, name + ".page.json"), JSON.stringify({ document, sourceMap }));
      } finally {
        await connection.sendNotification("textDocument/didClose", { textDocument: { uri } });
      }
    }
  }, 600000);
} else {
  run(["env", "lean", "--run", "cast-preview/ExportPages.lean"]);
  const suffixes = values.incremental ? [".typed.json"] : [".json", ".typed.json"];
  for (const { name } of pages)
    for (const suffix of suffixes)
      await copyFile(resolve(cwd, ".cast-preview", name + suffix), resolve(site, name + suffix));
}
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
    results[name] = await page.evaluate(args => window.measure(...args), [name, runs, highlightChanges, bodyEdit]);
    if (errors.length) break;
  }
}
// Include errors from the final page and teardown before reporting any measurements.
if (errors.length) throw new AggregateError(errors, "Uncaught browser errors during preview benchmark");

const paired = values.incremental ? {} : undefined;
const editOnly = values.incremental ? {} : undefined;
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
    editOnly[name] = pairedSavings(samples, "edit");
    for (const [phase, { medianSavedMs, wins, runs }] of [["edit", editOnly[name]], ["pair", paired[name]]])
      console.log(name, phase, "median savings", medianSavedMs.toFixed(1), "ms, incremental wins", `${wins}/${runs}`);
  }
}
await writeFile(resolve(site, "samples.json"), JSON.stringify({ chromium: chromiumVersion,
  highlightChanges: values.incremental ? highlightChanges : undefined, results, paired, editOnly,
  mapSizes: bodyEdit ? mapSizes : undefined }, null, 2));
