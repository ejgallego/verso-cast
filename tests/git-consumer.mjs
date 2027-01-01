import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const revision = execFileSync("git", ["rev-parse", "HEAD"], { cwd: root, encoding: "utf8" }).trim();
const committed = path => execFileSync("git", ["show", `${revision}:${path}`], {
  cwd: root, encoding: "utf8",
});
const sourceUrl = pathToFileURL(root).href;
const temporary = await mkdtemp(resolve(tmpdir(), "verso-cast-git-consumer-"));
const lake = (cwd, ...args) => execFileSync("lake", args, {
  cwd, stdio: "inherit", env: { ...process.env, LAKE_ARTIFACT_CACHE: "false" },
});

async function prepare(name, fixture, files, oldDependency, newDependency) {
  const directory = resolve(temporary, name);
  await mkdir(directory);
  const config = committed(`${fixture}/lakefile.lean`);
  assert.equal(config.split(oldDependency).length, 2, "fixture has exactly one dependency to replace");
  await writeFile(resolve(directory, "lakefile.lean"), config.replace(oldDependency, newDependency));
  await writeFile(resolve(directory, "lean-toolchain"), committed("lean-toolchain"));
  for (const file of files) {
    const target = resolve(directory, file);
    await mkdir(dirname(target), { recursive: true });
    await writeFile(target, committed(`${fixture}/${file}`));
  }
  return directory;
}

async function checkLock(directory, dependency, manifest = "lake-manifest.json") {
  const lock = JSON.parse(await readFile(resolve(directory, "lake-manifest.json"), "utf8"));
  const direct = lock.packages.find(pkg => pkg.name === dependency);
  assert.equal(direct?.type, "git");
  assert.equal(direct.url, sourceUrl);
  assert.equal(direct.rev, revision);
  const pins = JSON.parse(committed(manifest)).packages.filter(pkg => pkg.type === "git");
  for (const pin of pins) {
    const actual = lock.packages.find(pkg => pkg.name === pin.name);
    assert.equal(actual?.type, "git", `${pin.name}: no local dependency override`);
    assert.equal(actual.rev, pin.rev, `${pin.name}: preserved pin`);
  }
  return lock;
}

// Use the disposable Git consumer so the edit cannot touch a developer's
// checkout. Observe the program retained at widget elaboration, not an mtime.
async function checkWidgetRebuild(directory) {
  const helper = resolve(directory, ".lake/packages/verso-cast/VersoCast/Renderer/Identity.lean");
  const original = await readFile(helper, "utf8");
  const edited = original.replace('s!"fp-{', 's!"test-fp-{');
  assert.notEqual(edited, original, "private renderer dependency still contains the test marker");

  const fingerprint = resolve(directory, "fingerprint.txt");
  const widget = committed("examples/VersoCastDemo.lean");
  await mkdir(resolve(directory, "PreviewConsumer"), { recursive: true });
  await writeFile(resolve(directory, "PreviewConsumer/Widget.lean"),
    widget + '\n#eval IO.FS.writeFile "fingerprint.txt" VersoCastDemo.irPackage.fingerprint\n');
  async function build() {
    lake(directory, "build", "+PreviewConsumer.Widget:olean");
    return readFile(fingerprint, "utf8");
  }

  const before = await build();
  await writeFile(helper, edited);
  assert.notEqual(await build(), before, "private renderer edit must invalidate the captured program");
  await writeFile(helper, original);
  assert.equal(await build(), before, "reverting the edit restores the widget fingerprint");
  assert.equal(await build(), before, "a no-op rebuild preserves the widget fingerprint");
}

try {
  console.log(`Clean Git consumers: committed Cast ${revision} (not working-tree edits)`);
  const gitSource = `from git ${JSON.stringify(sourceUrl)} @ ${JSON.stringify(revision)}`;
  const core = await prepare("core", "tests/downstream", ["Consumer.lean", "Consumer/GenreAdapters.lean", "ConsumerServer.lean", "Main.lean"],
    'require «verso-cast» from "../.."', `require «verso-cast» ${gitSource}`);
  lake(core, "build", "Consumer", "Consumer.GenreAdapters", "ConsumerServer");
  lake(core, "exe", "consumer");
  const coreLock = await checkLock(core, "«verso-cast»");
  assert.ok(!coreLock.packages.some(pkg => pkg.name === "«verso-slides»"), "core does not depend on Slides");
  console.log("Core Git consumer: public API, Manual/Page/Post factories and native identity helpers PASS");
  await rm(core, { recursive: true, force: true });

  const slides = await prepare("slides", "tests/slides", ["CastSlides/PublicApi.lean"],
    'require «verso-cast-slides» from "../../packages/slides"',
    `require «verso-cast-slides» ${gitSource} / "packages/slides"`);
  lake(slides, "build", "CastSlides.PublicApi");
  const slidesLock = await checkLock(slides, "«verso-cast-slides»", "packages/slides/lake-manifest.json");
  const adapter = slidesLock.packages.find(pkg => pkg.name === "«verso-cast-slides»");
  assert.equal(adapter.subDir, "packages/slides");
  const cast = slidesLock.packages.find(pkg => pkg.name === "«verso-cast»");
  assert.equal(cast?.type, "path", "Slides uses its same-checkout core");
  const castDirectory = resolve(slides, cast.dir);
  assert.ok(castDirectory.startsWith(slides + sep), "core stays inside the fresh consumer checkout");
  assert.equal(execFileSync("git", ["rev-parse", "HEAD"], { cwd: castDirectory, encoding: "utf8" }).trim(), revision);
  assert.equal(await readFile(resolve(castDirectory, "lean-toolchain"), "utf8"), committed("lean-toolchain"));
  console.log("Slides Git-subdirectory consumer: public API and same-checkout core PASS");
  await rm(slides, { recursive: true, force: true });

  const preview = await prepare("preview", "tests/preview-consumer",
    ["PreviewConsumer.lean", "package.json", "package-lock.json"],
    'require «verso-cast» from "../.."', `require «verso-cast» ${gitSource}`);
  // This optional API reaches VIR's Infoview bundle. Install its own locked
  // tool, not tooling found accidentally in the source checkout's ancestors.
  execFileSync("npm", ["ci"], { cwd: preview, stdio: "inherit" });
  lake(preview, "build", "PreviewConsumer");
  await checkLock(preview, "«verso-cast»");
  await checkWidgetRebuild(preview);
  console.log("Optional Preview Git consumer: explicit locked bundle tooling and public APIs PASS");
} finally {
  // Only the directory created by this invocation, including failed builds.
  await rm(temporary, { recursive: true, force: true });
}
