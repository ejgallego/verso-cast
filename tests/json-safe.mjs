import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const lock = JSON.parse(await readFile(resolve(root, "lake-manifest.json"), "utf8"));
const virCommit = lock.packages.find(pkg => pkg.name === "lean_vir").rev;
const toolchain = (await readFile(resolve(root, "lean-toolchain"), "utf8")).trim();
// A Lean release can carry several VIR revisions. The unqualified SDK on
// v4.37.1 is still for VIR 24. Preserve explicit sources for unreleased pins.
const tag = toolchain.split(":").at(-1);
const env = { ...process.env };
env.VIR_SDK_EXPECT_COMMIT ||= virCommit;
if (!["ARCHIVE", "URL", "TAG", "COMMIT", "REPO"].some(key => env[`VIR_SDK_${key}`])) {
  env.VIR_SDK_URL = `https://github.com/leanprover/lean-vir/releases/download/${tag}/lean-vir-sdk-${virCommit}.tar.gz`;
}
const lake = args => execFileSync("lake", args, {
  cwd: root, env, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"],
});
const query = target => resolve(root, JSON.parse(lake(["--json", "query", target])));
lake(["build", "cast-codec-input", "+VersoCastTests.JsonSafe:vir"]);
const sdkManifest = query("@lean_vir:virSdk");
const sdk = dirname(sdkManifest);
const identity = JSON.parse(await readFile(sdkManifest, "utf8"));
assert.equal(identity.leanToolchain, toolchain);
assert.equal(identity.packageFormatVersion, 14);
assert.equal(identity.manifestVersion, 17);
assert.equal(identity.runtimeAbiVersion, 5);
assert.equal(identity.gitCommit, virCommit,
  "the SDK must match the locked VIR source");
for (const file of identity.files) {
  const bytes = await readFile(resolve(sdk, file.path));
  assert.equal(createHash("sha256").update(bytes).digest("hex"), file.sha256, file.path);
}
const { createVirRuntime } = await import(pathToFileURL(resolve(sdk, "js/vir-runtime-node.js")));
const packageSet = query("+VersoCastTests.JsonSafe:vir");
// A compiled native writer produces the String; the ordinary RPC envelope does
// not adapt the typed payload. This is not an editor/LSP connection acceptance.
const encoded = lake(["exe", "cast-codec-input"]).trimEnd();
const envelope = JSON.stringify({ jsonrpc: "2.0", id: 1, result: encoded });
assert.equal(JSON.parse(envelope).result, encoded);
const document = JSON.parse(JSON.parse(envelope).result);
const { data } = document.content[1].fields.container;
// Lean.Json fields travel as ordinary parsed JSON, unlike typed Nat/Int.
assert.equal(data.decimal, -0.0000012345678901234567);
assert.deepEqual(data.nested, [null, true, "λ\n🦀"]);
const expected = ["Typed document λ", "Short", "Context", "作者|Zoë", "note\nquote\"",
  "2026-10-20", "canonical", "xref", "chapter", "900719925474099312345",
  "false", "true", "letter:🦀", "false", "true", "99",
  "-12345678901234567", "22", "3", "dotted", "last", "blank",
  "Child", "nat:900719925474099312345", "machine", "0"];

for (const profile of ["vir-upstream.wasm", "vir-upstream.dev.wasm"]) {
  const runtime = await createVirRuntime({
    requireHostBindings: true,
    wasmBytes: await readFile(resolve(sdk, "wasm", profile)),
    irPackageSet: pathToFileURL(packageSet).href,
    fetchBytes: url => readFile(fileURLToPath(url)),
  });
  const entry = "VersoCastTests.JsonSafe.observe";
  const observe = input => runtime.callWith({ argumentRepresentation: "json-safe-v1" }, entry, input);
  try {
    assert.deepEqual(observe(document), expected, "independent typed field observations");
    assert.deepEqual(runtime.call(entry, runtime.call("VersoCastTests.JsonSafe.fixture")), expected,
      "the native profile has the same JS Number round-trip for Lean.Json fields");
    const duplicate = structuredClone(document);
    const properties = duplicate.content[1].fields.container.properties;
    properties.push({ ...structuredClone(properties.find(p => p.snd === "last")), snd: "replacement" });
    const replaced = [...expected]; replaced[20] = "replacement";
    assert.deepEqual(observe(duplicate), replaced, "library insertion owns duplicate handling");
    const badKey = structuredClone(document);
    badKey.content[1].fields.container.properties.push({ fst: { kind: "anonymous" }, snd: "invalid" });
    assert.throws(() => observe(badKey), /all-string Name chain/);
    const badPriority = structuredClone(document);
    badPriority.metadata.value.searchPriority.val = "100";
    assert.throws(() => observe(badPriority));
    const badInteger = structuredClone(document);
    badInteger.metadata.value.id.value.id = "0900719925474099312345";
    assert.throws(() => observe(badInteger));
    assert.deepEqual(observe(document), expected, "recovery after rejected inputs");
    console.log(`${profile}: native writer → RPC String → parse → callWith → typed Part observations PASS`);
  } finally { runtime.dispose(); }
  assert.throws(() => observe(document), /disposed/i);
}
console.log(`Matched SDK ${identity.gitCommit}: ${identity.files.length} payload hashes verified`);
