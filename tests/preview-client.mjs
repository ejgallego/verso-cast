import assert from "node:assert/strict";
import { mock } from "node:test";
import { writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { build } from "esbuild";
import { chromium } from "playwright";
import { serveDemo, stageProgram } from "../tools/demo.mjs";
import { createPreviewDocument } from "verso-cast/preview";

// A late worker notification can provide version evidence while stopped.
// It must never offer Retry or suppress a reentrant shutdown publication.
{
  const owner = createPreviewDocument("file:///Stopped.lean");
  const updates = [];
  const detach = owner.connect({}, update => updates.push(update));
  updates[0].selection.signal.addEventListener("abort", () => owner.fail(17));
  owner.stop({ reason: "shutdown" });
  owner.progress(18, true);
  owner.fail(18);
  owner.progress(18, false);
  owner.refresh();
  assert.equal(updates.length, 2);
  assert.equal(updates[1].processing, "idle");
  assert.equal(updates[1].selection, null);
  owner.restart();
  assert.equal(updates[2].selection.minVersion, 18);
  detach();
}

// Editor subscriptions can miss an edit. A newer busy worker proves the
// old exact version is obsolete, whereas a stray idle notification cannot.
{
  const owner = createPreviewDocument("file:///Skipped.lean");
  let current;
  const detach = owner.connect({}, update => { current = update.selection; });
  owner.change(18);
  owner.progress(18, true);
  owner.progress(18, false);
  owner.commit(current, 18);
  const old = current;
  owner.progress(19, true);
  owner.progress(18, false);
  assert.ok(old.signal.aborted && !current, "late idle cannot complete the new worker");
  owner.progress(19, false);
  assert.equal(current.minVersion, 19);
  assert.equal(current.expectedVersion, undefined);
  owner.change(20, 5);
  owner.progress(21, true);
  owner.progress(21, false);
  assert.ok(!current.document.pendingEdit && current.notifiedAt === undefined,
    "a skipped edit cannot inherit timing from the superseded edit");
  owner.change(22, 6);
  owner.fail(23);
  owner.progress(23, false);
  assert.equal(current, null, "idle cannot clear a newer worker failure");
  owner.refresh();
  assert.equal(current.minVersion, 23);
  assert.equal(current.expectedVersion, undefined);
  assert.equal(current.notifiedAt, undefined);
  detach();
}

// A stopped server may report the only evidence that the file changed.
for (const fatal of [false, true]) {
  const owner = createPreviewDocument("file:///StoppedEdit.lean");
  const updates = [];
  const detach = owner.connect({}, update => updates.push(update));
  owner.change(18, 5);
  owner.progress(18, false);
  owner.commit(updates.at(-1).selection, 18);
  owner.stop({ reason: "shutdown" });
  const count = updates.length;
  if (fatal) owner.fail(19);
  else owner.progress(19, true);
  owner.refresh();
  assert.equal(updates.length, count, "the stopped panel must stay quiet");
  owner.restart();
  owner.progress(19, false);
  const { selection } = updates.at(-1);
  assert.equal(selection.minVersion, 19);
  assert.equal(selection.expectedVersion, undefined);
  assert.equal(selection.notifiedAt, undefined);
  detach();
}

// A failed or detached request must leave the edit available for the next
// generation. A successful commit attributes it once, even on a decoder retry.
{
  const owner = createPreviewDocument("file:///Page.lean");
  let current, publications = 0;
  const connect = () => owner.connect({}, ({ selection }) => { current = selection; publications++; });
  const detach = connect();
  owner.change(18, 5);
  owner.restart();
  const first = current;
  const facts = first.document;
  assert.ok(Object.isFrozen(facts) && facts.pendingEdit && facts.expectedVersion === 18);
  assert.ok(Object.values(facts).every(value => ["number", "boolean", "string", "undefined"].includes(typeof value)),
    "only scalar editor facts may survive a generation");
  owner.progress(18, false);
  assert.equal(first.document, facts, "a duplicate notification preserves the same snapshot");
  owner.retryOnIdle(first);
  owner.progress(19, false);
  assert.equal(current, first, "a different version cannot spend the retry for v18");
  owner.progress(18, false);
  assert.notEqual(current, first);
  const retry = current;
  assert.equal(retry.document.epoch, facts.epoch);
  assert.ok(retry.document.revision > facts.revision);
  owner.retryOnIdle(first);
  owner.progress(18, false);
  assert.equal(current, retry, "a retired selection cannot arm another idle notification");
  detach();
  const disconnect = connect();
  owner.commit(first, 18);
  assert.ok(first.signal.aborted);
  assert.equal(current.notifiedAt, 5);
  owner.commit(current, 17);
  owner.commit(current, 19);
  assert.equal(current.notifiedAt, 5, "a mismatched version cannot consume an edit");
  const pending = current.document;
  owner.commit(current, 18);
  assert.equal(current.notifiedAt, undefined);
  assert.ok(pending.pendingEdit && !current.document.pendingEdit, "commit leaves earlier snapshots intact");
  const committed = current.document;
  owner.commit(current, 18);
  assert.equal(current.document, committed, "replaying a layout effect preserves identity");
  owner.change(19, 10);
  owner.stop({ reason: "shutdown" });
  owner.restart();
  assert.equal(current.expectedVersion, 19);
  assert.equal(current.notifiedAt, undefined);
  assert.equal(current.document.pendingEdit, false, "an explicit shutdown drops the pending edit");
  const old = current;
  const clock = mock.method(performance, "now", () => { throw Error("no clock"); });
  try { owner.change(20); }
  finally { clock.mock.restore(); }
  assert.ok(old.signal.aborted, "a failed clock cannot prevent edit invalidation");
  owner.restart();
  const untimed = current;
  assert.equal(untimed.expectedVersion, 20);
  assert.equal(untimed.notifiedAt, undefined);
  assert.ok(untimed.document.pendingEdit, "a restart preserves the edit without a clock");
  owner.close();
  owner.change(20, 15);
  owner.progress(20, false);
  owner.commit(untimed, 20);
  assert.equal(current.document.epoch, untimed.document.epoch + 1);
  assert.equal(current.notifiedAt, 15, "a late same-version commit cannot consume a reopened edit");
  const before = publications;
  current.signal.addEventListener("abort", () => owner.close());
  owner.restart();
  assert.equal(current, null, "a synchronous close from an abort listener wins over restart");
  assert.equal(publications, before + 1);
  disconnect();
}

const output = await stageProgram("VersoCastTests.PreviewClient", resolve("_out/preview-client"));
await writeFile(resolve(output, "index.html"), '<div id="app"></div><script type="module" src="app.js"></script>');
await build({ entryPoints: ["tests/preview-client.browser.mjs"], outfile: resolve(output, "app.js"),
  bundle: true, format: "esm", plugins: [{ name: "editor-peer", setup(builder) {
    builder.onResolve({ filter: /^(@leanprover\/infoview|__VIR_SHELL__)$/ }, () =>
      ({ path: resolve("tests/reference-manual/infoview-peer.mjs") }));
  } }] });
const { server, url } = await serveDemo(output);
let browser;
try {
  browser = await chromium.launch();
  const page = await browser.newPage();
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("console", message => { if (message.type() === "error") errors.push(message.text()); });
  await page.goto(url);
  await page.waitForFunction(() => window.checkPreview);
  console.log(await page.evaluate(() => window.checkPreview()));
  console.log(await page.evaluate(() => window.checkEditorOwner()));
  // Test removal and reveal without development StrictMode's effect replay.
  await build({ entryPoints: ["tests/preview-lifetime.browser.mjs"],
    bundle: true, outfile: resolve(output, "lifetime.js"), format: "esm",
    define: { "process.env.NODE_ENV": '"production"' } });
  console.log(await page.evaluate(async () => (await import("./lifetime.js")).checkLifetime()));
  assert.deepEqual(errors, []);
} finally {
  try { await browser?.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}
