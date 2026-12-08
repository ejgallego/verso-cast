import assert from "node:assert/strict";
import { resolve } from "node:path";
import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { chromium } from "playwright";
import { stageBrowserDemo, serveDemo } from "../tools/demo.mjs";
import { openTestRuntime, root } from "./runtime.mjs";

const target = "+VersoCastTests.Debug:vir";
const { runtime } = await openTestRuntime(target);
try {
  const call = (name, ...args) => runtime.call(`VersoCastTests.Debug.${name}`, ...args);
  assert.deepEqual(call("historyLabels", 8n), ["u7", "u6", "u5", "u4", "u3", "u2"], "newest six, newest first");
  for (const [totals, tick] of [[[5n], 1n], [[10n], 1n], [[11n], 10n], [[125n, 45n], 100n], [[20000n], 1000n], [[], 1n]])
    assert.equal(call("autoScaleFor", totals), tick, `auto scale for ${totals}`);
  assert.equal(call("width", 100n, 120000000n), "48.00px");
  assert.equal(call("width", 1n, 800000n), "32.00px");
  assert.equal(call("width", 10n, 1234567n), "4.93px", "hundredths are zero-padded");
  assert.equal(call("format", 1250000n), "1.3 ms");
  assert.equal(call("format", 0n), "0.0 ms");

  const html = renderToStaticMarkup(createElement(call("View")));
  assert.match(html, /data-verso-debug-panel="true" data-verso-tick-ms="100"/, "auto scale fits the slowest update");
  const labels = [...html.matchAll(/<span[^>]*>(edit 2|edit 1|initial)<\/span>/g)].map(match => match[1]);
  assert.deepEqual(labels, ["edit 2", "edit 1", "initial"], "newest update first");
  assert.match(html, /aria-label="edit 2: 125.0 ms; Elaboration 120.0 ms, Kernel check 3.0 ms, Evaluate 1.2 ms, Encode 0.8 ms"/);
  assert.match(html, /data-verso-phase="snapshot-wait" data-verso-nanos="120000000"/);
  assert.match(html, /width:48.00px;background-color:light-dark\(#0969da, #4493f8\)/, "segment widths follow the shared scale");
  assert.match(html, /timing unavailable/, "missing timing is shown, not drawn as zero");
  assert.match(html, />Elaboration 120.0 ms</, "legend values are readable without hovering");
  assert.match(html, /payload 12.0 kB/);
  assert.match(html, /monotonic clock/);
} finally { runtime.dispose(); }

const directory = resolve(root, "_out/debug-panel");
await stageBrowserDemo(target, directory, "tests/browser/debug.mjs");
const { server, url } = await serveDemo(directory);
let browser;
try {
  browser = await chromium.launch();
  const page = await browser.newPage();
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("console", message => { if (message.type() === "error") errors.push(message.text()); });
  await page.goto(url);
  const panel = page.locator("[data-verso-debug-panel]");
  await panel.waitFor();
  const segment = panel.locator('[data-verso-phase="snapshot-wait"]').first();
  const width = async () => (await segment.boundingBox()).width;
  assert.ok(Math.abs(await width() - 48) < 0.5, "auto: 120 ms at 100 ms per 40 px tick");
  await panel.locator("select").selectOption("10");
  assert.equal(await panel.getAttribute("data-verso-tick-ms"), "10");
  assert.ok(Math.abs(await width() - 480) < 0.5, "a finer scale widens bars proportionally");
  await panel.locator("select").selectOption("1");
  const track = panel.locator('[role="img"]').first().locator("..");
  assert.ok(await track.evaluate(node => node.scrollWidth > node.clientWidth), "long bars scroll, not shrink");
  await panel.locator("select").selectOption("auto");
  assert.equal(await panel.getAttribute("data-verso-tick-ms"), "100");
  assert.deepEqual(errors, [], "no runtime or React warnings");
} finally {
  await browser?.close();
  server.close();
}
console.log("Debug panel: history, auto/fixed scales, SSR markup and Chromium scale changes PASS");
