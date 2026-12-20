import assert from "node:assert/strict";
import { mock } from "node:test";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { build } from "esbuild";
import { chromium } from "playwright";
import { serveDemo } from "../tools/demo.mjs";
import { createPreviewDocument } from "verso-cast/preview";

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
  owner.reject(first);
  owner.progress(18, false);
  assert.notEqual(current, first);
  const retry = current;
  owner.reject(retry);
  owner.progress(18, false);
  assert.equal(current, retry, "duplicate idle cannot retry a second rejection");
  detach();
  const disconnect = connect();
  owner.commit(first, 18);
  assert.ok(first.signal.aborted);
  assert.equal(current.notifiedAt, 5);
  owner.commit(current, 17);
  owner.commit(current, 19);
  assert.equal(current.notifiedAt, 5, "a mismatched version cannot consume an edit");
  owner.commit(current, 18);
  assert.equal(current.notifiedAt, undefined);
  owner.change(19, 10);
  owner.stop({ reason: "shutdown" });
  owner.restart();
  assert.equal(current.expectedVersion, 19);
  assert.equal(current.notifiedAt, undefined);
  const old = current;
  const clock = mock.method(performance, "now", () => { throw Error("no clock"); });
  try { owner.change(20); }
  finally { clock.mock.restore(); }
  assert.ok(old.signal.aborted, "a failed clock cannot prevent edit invalidation");
  owner.restart();
  const untimed = current;
  assert.equal(untimed.expectedVersion, 20);
  assert.equal(untimed.notifiedAt, undefined);
  owner.progress(20, false);
  assert.notEqual(current, untimed, "the pending edit still gets one retry after restart");
  const before = publications;
  current.signal.addEventListener("abort", () => owner.close());
  owner.restart();
  assert.equal(current, null, "a synchronous close from an abort listener wins over restart");
  assert.equal(publications, before + 1);
  disconnect();
}

const output = resolve("_out/preview-client");
await mkdir(output, { recursive: true });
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
  const bundle = await build({ entryPoints: ["tests/preview-lifetime.browser.mjs"],
    bundle: true, write: false, format: "iife", globalName: "lifetime",
    define: { "process.env.NODE_ENV": '"production"' } });
  await page.addScriptTag({ content: bundle.outputFiles[0].text });
  console.log(await page.evaluate(() => window.lifetime.checkLifetime()));
  assert.deepEqual(errors, []);
} finally {
  try { await browser?.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}
