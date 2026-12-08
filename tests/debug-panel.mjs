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
  const ms = value => BigInt(value * 1e6);
  for (const [total, range] of [[0, 1e5], [1e5, 1e5], [1e5 + 1, 2e5], [ms(131), ms(200)], [ms(201), ms(500)],
      [ms(501), ms(1000)], [ms(3100), ms(5000)]])
    assert.equal(call("autoRangeFor", BigInt(total)), BigInt(range), `1–2–5 range for ${total} ns`);
  assert.equal(call("percent", ms(200), ms(131)), "65.50%");
  assert.equal(call("percent", 0n, 0n), "0.00%");
  assert.equal(call("width", 100n, ms(120)), "48.00px");
  assert.equal(call("width", 10n, 1234567n), "4.93px", "hundredths are zero-padded");
  assert.equal(call("format", 1250000n), "1.3 ms");
  assert.equal(call("format", 0n), "0.0 ms");
  assert.equal(call("format", ms(1424)), "1.42 s", "seconds from one second");
  assert.equal(call("format", ms(1005)), "1.01 s", "seconds round and zero-pad");

  const html = renderToStaticMarkup(createElement(call("View")));
  assert.match(html, /data-verso-scale="auto" data-verso-range-nanos="200000000"/, "auto range fits the span");
  assert.match(html, />20.0 ms \/ tick</, "ten ticks span the range");
  assert.match(html, />Last edit · v3 · edit → content committed</);
  assert.match(html, />131.0 ms</, "the headline total is the measured span, not the phase sum");
  assert.equal([...html.matchAll(/role="img"/g)].length, 1, "one bar: the last completed update");
  assert.match(html, /aria-label="Last edit · v3: 131.0 ms; Lean processing 120.0 ms, Snapshot wait 0.3 ms,/);
  assert.match(html, /width:65.50%"[^>]*data-verso-total-nanos="131000000"/, "the bar fills its share of the range");
  assert.match(html, /width:91.60%;background-color:[^"]*" title="Lean processing: 120.0 ms"/, "segments split the bar");
  assert.match(html, />Render \/ commit 2.5 ms</, "legend values are readable without hovering");
  assert.match(html, /payload 12.0 kB/);
  assert.match(html, /paint are not measured/);
  assert.match(renderToStaticMarkup(createElement(call("EmptyView"))), /No completed update yet/);
  const unavailable = renderToStaticMarkup(createElement(call("UnavailableView")));
  assert.match(unavailable, /timing unavailable/, "missing timing is shown, not drawn as zero");
  assert.doesNotMatch(unavailable, /role="img"/);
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
  const segment = panel.locator('[data-verso-phase="lean"]');
  const width = async () => (await segment.boundingBox()).width;
  const track = await panel.locator('[role="img"]').locator("..").boundingBox();
  assert.ok(Math.abs(await width() - track.width * 0.655 * 0.916) < 1, "auto: shares of the range, then of the span");
  await panel.locator("select").selectOption("10");
  assert.equal(await panel.getAttribute("data-verso-scale"), "10");
  assert.ok(Math.abs(await width() - 480) < 0.5, "fixed: 120 ms at 10 ms per 40 px tick");
  await panel.locator("select").selectOption("1");
  const scroller = panel.locator('[role="img"]').locator("../..");
  assert.ok(await scroller.evaluate(node => node.scrollWidth > node.clientWidth), "long bars scroll, not shrink");
  await panel.locator("select").selectOption("auto");
  assert.equal(await panel.getAttribute("data-verso-scale"), "auto");
  assert.deepEqual(errors, [], "no runtime or React warnings");
} finally {
  await browser?.close();
  server.close();
}
console.log("Debug panel: last update, 1–2–5 auto range, fixed scales, SSR markup and Chromium widths PASS");
