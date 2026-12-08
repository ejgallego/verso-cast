// Renderer benchmark over real Lean reference-manual pages.
//
//   npm run bench:render -- [--runs 15] [--warmup 3] [--profile out.cpuprofile]
//
// Times the compiled widget's code, the same Wasm and React used by the infoview
// preview, in separately timed calls: decoding the page JSON in Lean; the
// RpcJson alternative (see toRpcJson); the typed
// alternative, JavaScript parsing of the generated writer's output converted by
// VIR's compiler-emitted codec through `callWith`; building the React element
// tree in Lean from the held page; and React server rendering. A scaling series repeats one
// page's content to check that cost grows linearly with document size.
// Workstation evidence, not a regression threshold: compare runs from one machine.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { access, mkdir, readFile, writeFile } from "node:fs/promises";
import { cpus } from "node:os";
import { resolve } from "node:path";
import { performance } from "node:perf_hooks";
import { Session } from "node:inspector/promises";
import { parseArgs } from "node:util";
import { renderToStaticMarkup } from "react-dom/server";
import { openTestRuntime, root } from "../tests/runtime.mjs";
import { pages } from "../tests/reference-manual/pages.mjs";
import { manualRevision } from "./setup-reference-manual.mjs";

const { values: options } = parseArgs({ options: {
  runs: { type: "string", default: "15" }, warmup: { type: "string", default: "3" },
  profile: { type: "string" }, output: { type: "string", default: "_out/bench/render.json" },
} });
const runs = Number(options.runs), warmup = Number(options.warmup);
if (!(runs > 0 && warmup >= 0)) throw Error("--runs must be positive and --warmup non-negative");

const manual = resolve(root, ".local/reference-manual");
const run = (cwd, command, args) => execFileSync(command, args, { cwd, stdio: "inherit" });
const capture = (cwd, command, args) => execFileSync(command, args, { cwd, encoding: "utf8" }).trim();
// Idempotent: refreshes the copied widget sources, then builds what is measured.
run(root, "node", ["tools/setup-reference-manual.mjs"]);
run(manual, "lake", ["build", "CastManualPreview", ...pages.map(page => `+${page.module}:olean`)]);
const exported = name => resolve(manual, `.cast-preview/${name}.json`);
try { await Promise.all(pages.map(({ name }) => access(exported(name)))); }
catch { run(manual, "lake", ["env", "lean", "--run", "cast-preview/ExportPages.lean"]); }
const typedExport = name => resolve(manual, `.cast-preview/${name}.typed.json`);
const documents = await Promise.all(pages.map(async page => ({ ...page,
  json: await readFile(exported(page.name), "utf8"), typed: await readFile(typedExport(page.name), "utf8") })));

const { runtime, identity } = await openTestRuntime("+CastManualPreview:vir", { cwd: manual });
const time = action => { const start = performance.now(); const result = action(); return [performance.now() - start, result]; };
const jsonSafe = { argumentRepresentation: "json-safe-v1" };
// VIR's former RpcJson ABI: a parsed JSON value as tagged constructors, which
// VIR's object codec materializes directly. One-field constructors use `value`,
// several-field ones `fields`. JSON numbers are mantissa/10^exponent.
function toRpcJson(value) {
  if (value === null) return { kind: "null" };
  if (typeof value === "boolean") return { kind: "bool", value };
  if (typeof value === "string") return { kind: "string", value };
  if (typeof value === "number") {
    const [digits, power = "0"] = String(value).split("e");
    const [whole, fraction = ""] = digits.split(".");
    let exponent = fraction.length - Number(power), mantissa = BigInt(whole + fraction);
    if (exponent < 0) { mantissa *= 10n ** BigInt(-exponent); exponent = 0; }
    return { kind: "number", fields: { mantissa, exponent: BigInt(exponent) } };
  }
  if (Array.isArray(value)) return { kind: "array", value: value.map(toRpcJson) };
  const keys = Object.keys(value);
  return { kind: "object", fields: { keys, values: keys.map(key => toRpcJson(value[key])) } };
}
function measure(json, typed) {
  const [decode, held] = time(() => runtime.call("CastManualPreview.decodeHeld", json));
  // The generated codec path: the same page from the generated writer, parsed
  // by JavaScript and converted by VIR's compiler-emitted codec, without Lean JSON.
  const [typedDecode] = time(() => runtime.callWith(jsonSafe, "CastManualPreview.holdPart", JSON.parse(typed)));
  const [render, tree] = time(() => runtime.call("CastManualPreview.renderHeld", held));
  if (tree === null) throw Error("benchmark page failed to decode");
  const [ssr] = time(() => renderToStaticMarkup(tree));
  // The infoview has already parsed the RPC reply natively; time only the
  // shell's conversion and VIR's codec, then the ordinary FromJson in Lean.
  const parsed = JSON.parse(json);
  const [rpcjson, rpcHeld] = time(() => runtime.call("CastManualPreview.decodeRpcJsonHeld", toRpcJson(parsed)));
  if (runtime.call("CastManualPreview.renderHeld", rpcHeld) === null) throw Error("RpcJson path failed to decode");
  return { decode, rpcjson, typed: typedDecode, render, ssr };
}
const quantile = (sorted, q) => {
  const index = (sorted.length - 1) * q, low = Math.floor(index);
  return sorted[low] + (sorted[Math.ceil(index)] - sorted[low]) * (index - low);
};
const summarize = samples => {
  const sorted = [...samples].sort((a, b) => a - b);
  return { median: quantile(sorted, 0.5), p25: quantile(sorted, 0.25), p75: quantile(sorted, 0.75), min: sorted[0] };
};
const phases = ["decode", "rpcjson", "typed", "render", "ssr"];

// One page's content repeated k times: same blocks, growing size.
const base = documents.reduce((a, b) => (a.json.length >= b.json.length ? a : b));
const repeated = factor => {
  const part = JSON.parse(base.json);
  part.content = Array.from({ length: factor }, () => part.content).flat();
  part.subParts = Array.from({ length: factor }, () => part.subParts).flat();
  return JSON.stringify(part);
};
const repeatedTyped = factor => {
  const part = JSON.parse(base.typed);
  part.content = Array.from({ length: factor }, () => part.content).flat();
  part.subParts = Array.from({ length: factor }, () => part.subParts).flat();
  return JSON.stringify(part);
};
const scaling = [1, 2, 4, 8].map(factor => ({ name: `${base.name}×${factor}`, factor,
  json: repeated(factor), typed: repeatedTyped(factor) }));
const cases = [...documents, ...scaling];

let profiler;
try {
  for (let round = 0; round < warmup; round++) for (const { json, typed } of cases) measure(json, typed);
  if (options.profile) {
    profiler = new Session(); profiler.connect();
    await profiler.post("Profiler.enable");
    await profiler.post("Profiler.setSamplingInterval", { interval: 1000 });
    await profiler.post("Profiler.start");
  }
  const samples = new Map(cases.map(({ name }) => [name, Object.fromEntries(phases.map(phase => [phase, []]))]));
  // Rotate the starting case each round so no case always runs first.
  for (let round = 0; round < runs; round++)
    for (let offset = 0; offset < cases.length; offset++) {
      const { name, json, typed } = cases[(round + offset) % cases.length];
      const result = measure(json, typed);
      for (const phase of phases) samples.get(name)[phase].push(result[phase]);
    }
  if (profiler) {
    const { profile } = await profiler.post("Profiler.stop");
    await mkdir(resolve(options.profile, ".."), { recursive: true });
    await writeFile(resolve(options.profile), JSON.stringify(profile));
  }

  const results = cases.map(({ name, factor, json }) => ({
    name, factor, bytes: Buffer.byteLength(json),
    ...Object.fromEntries(phases.map(phase => [phase, summarize(samples.get(name)[phase])])),
  }));
  const ms = value => value.toFixed(2).padStart(8);
  console.log(`\n${runs} runs after ${warmup} warm-up rounds; median ms (p25–p75)\n`);
  console.log(`${"page".padEnd(14)}${"kB".padStart(7)}  ${phases.map(phase => phase.padStart(22)).join("")}`);
  for (const result of results)
    console.log(`${result.name.padEnd(14)}${(result.bytes / 1000).toFixed(1).padStart(7)}  ` + phases.map(phase =>
      `${ms(result[phase].median)} (${result[phase].p25.toFixed(1)}–${result[phase].p75.toFixed(1)})`.padStart(22)).join(""));
  // Linear growth keeps the cost per kB flat across the series.
  const series = results.filter(result => result.factor);
  console.log("\nscaling, median µs per kB:");
  for (const result of series)
    console.log(`  ×${result.factor}: ` + phases.map(phase =>
      `${phase} ${(result[phase].median * 1000 / (result.bytes / 1000)).toFixed(1)}`).join(", "));

  const dirty = capture(root, "git", ["status", "--porcelain", "--untracked-files=no"]) !== "";
  const report = {
    format: "verso-cast-render-bench-1", date: new Date().toISOString(), runs, warmup,
    cast: capture(root, "git", ["rev-parse", "HEAD"]) + (dirty ? "+dirty" : ""),
    manual: manualRevision, runtime: identity.sha256,
    node: process.version, cpu: `${cpus()[0].model} ×${cpus().length}`,
    profile: options.profile ?? null, results,
    raw: Object.fromEntries(samples),
  };
  await mkdir(resolve(root, options.output, ".."), { recursive: true });
  await writeFile(resolve(root, options.output), JSON.stringify(report, null, 2) + "\n");
  console.log(`\nReport: ${options.output}` + (options.profile ? `\nCPU profile: ${options.profile}` : ""));
  console.log(`Runtime ${identity.sha256.slice(0, 12)}, input digest ${createHash("sha256")
    .update(documents.map(document => document.json).join("\n")).digest("hex").slice(0, 12)}`);
} finally {
  profiler?.disconnect();
  runtime.dispose();
}
