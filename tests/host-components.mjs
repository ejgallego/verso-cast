import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync } from "node:fs";
import { writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import * as React19 from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { build } from "esbuild";
import { chromium } from "playwright";
import { createBoundary } from "verso-cast/boundary";
import { stageProgram, serveDemo } from "../tools/demo.mjs";
import { openTestRuntime, root } from "./runtime.mjs";

// React 18 and preact/compat live in their own package: their peer ranges
// conflict with this package's React 19.
const runtimes = resolve(root, "tests/host-runtimes");
if (!existsSync(resolve(runtimes, "node_modules/preact")))
  execFileSync("npm", ["ci", "--no-audit", "--no-fund"], { cwd: runtimes, stdio: "inherit" });
const requireRuntime = createRequire(resolve(runtimes, "package.json"));
const modules = resolve(runtimes, "node_modules");

// Server rendering through the Lean renderer: client-only components never run.
const ssrRegistry = {
  "run-placement": () => { throw Error("a client-only component ran on the server"); },
  "blueprint-graph": () => { throw Error("a client-only component ran on the server"); },
  badge: () => { throw Error("a client-only component ran on the server"); },
};
const { runtime } = await openTestRuntime("+VersoCastTests.HostComponents:vir");
try {
  const { Boundary } = createBoundary(React19);
  const html = renderToStaticMarkup(runtime.call("VersoCastTests.HostComponents.render",
    Boundary, ssrRegistry, 1n, ""));
  assert.match(html, /<figure class="graph-static">Graph of 3 nodes<\/figure>/,
    "a mount's static fallback stands in on the server");
  assert.doesNotMatch(html, /data-run|data-badge|role="alert"/, "client-only components render nothing");
  assert.match(html, /\[block extension: absent\][^]*absent child/,
    "a name the registry lacks, or holds a non-function for, keeps the visible fallback");
  assert.match(html, /Before[^]*after\.[^]*The end\./, "the rest of the document renders");
} finally { runtime.dispose(); }

// The boundary alone, on each runtime's server renderer.
const throwing = () => { throw Error("must not run"); };
const serverRenderers = {
  "React 19": [React19, renderToStaticMarkup],
  "React 18": [requireRuntime("react"), requireRuntime("react-dom/server").renderToStaticMarkup],
  "preact/compat": [requireRuntime("preact/compat"), requireRuntime("preact-render-to-string").renderToString],
};
for (const [label, [React, render]] of Object.entries(serverRenderers)) {
  const { Boundary } = createBoundary(React);
  const h = React.createElement;
  assert.equal(render(h(Boundary, { resetKey: "a", staticFallback: h("i", null, "static") }, h(throwing))),
    "<i>static</i>", `${label}: server renders the static fallback`);
  assert.equal(render(h("p", null, h(Boundary, { resetKey: "a" }, h(throwing)))), "<p></p>",
    `${label}: server renders nothing without one`);
}
console.log("Host components SSR: static fallbacks, client-only components, checked lookup and fallbacks on React 19, React 18 and preact/compat PASS");

const directory = resolve(root, "_out/host-components");
await stageProgram("VersoCastTests.HostComponents", directory);
const builds = {
  react19: {},
  react18: { react: resolve(modules, "react"), "react-dom": resolve(modules, "react-dom") },
  preact: { react: "preact/compat", "react-dom": "preact/compat", "react/jsx-runtime": "preact/jsx-runtime" },
};
for (const [name, alias] of Object.entries(builds)) {
  await build({ absWorkingDir: root, entryPoints: ["tests/browser/host-components.mjs"],
    outfile: resolve(directory, `${name}.js`), bundle: true, format: "esm", target: "es2022",
    alias, nodePaths: [modules], logLevel: "error" });
  await writeFile(resolve(directory, `${name}.html`), `<!doctype html>
<html lang="en" data-runtime="${name}"><meta charset="utf-8"><title>Cast host components · ${name}</title>
<div id="app"></div><script type="module" src="${name}.js"></script></html>`);
}

const { server, url } = await serveDemo(directory);
let browser;
try {
  browser = await chromium.launch();
  for (const name of Object.keys(builds)) {
    const page = await browser.newPage();
    page.setDefaultTimeout(15_000);
    const errors = [];
    // React 18's development build also re-dispatches errors a boundary
    // caught as global error events; the assertions below show containment.
    page.on("pageerror", error => {
      if (!(name === "react18" && error.message === "unknown node bad")) errors.push(error.message);
    });
    // React reports caught errors on the console; only those are expected.
    page.on("console", message => {
      if (message.type() === "error" && !/unknown node bad|BlueprintGraph|error boundary/i.test(message.text()))
        errors.push(message.text());
    });
    await page.goto(new URL(`${name}.html`, url).href);
    await page.waitForFunction(() => window.castHost);
    const version = await page.evaluate(() => window.castHost.version);
    const label = name === "preact" ? "preact/compat" : `${name} (${version})`;
    const show = async (version, focus = "") => {
      const revision = await page.evaluate(([version, focus]) => window.castHost.render(version, focus),
        [version, focus]);
      await page.waitForFunction(revision => window.castHost.committed() >= revision, revision);
      // StrictMode replaces the signal after its simulated remount: let that settle.
      await page.evaluate(() => new Promise(resolve => setTimeout(resolve, 0)));
    };
    const runs = () => page.evaluate(() => window.castHost.runs());
    const live = async () => (await runs()).filter(run => !run.aborted);

    await show(1);
    const placement = page.locator("section[data-run=p1]");
    await placement.waitFor();
    assert.equal(await placement.textContent(), "run p1: #eval 1");
    assert.equal(await placement.getAttribute("data-verso-extension"), "run-placement",
      `${label}: the component receives Cast's attributes for its root`);
    const path = await placement.getAttribute("data-verso-block");
    assert.ok(path, `${label}: source navigation reaches the component's root`);
    assert.equal(await page.locator("figure[data-graph='a,b,c']").count(), 1);
    assert.equal(await page.locator("p mark[data-badge=new]").count(), 1, `${label}: inline mount in its paragraph`);
    assert.match(await page.locator("#app").textContent(), /\[block extension: absent\]/);
    assert.deepEqual((await live()).map(run => run.source), ["#eval 1"],
      `${label}: one live run; StrictMode's simulated unmount aborted the others`);

    const started = (await runs()).length;
    await show(1, path);
    assert.equal(await placement.getAttribute("data-verso-focus"), "cursor");
    assert.equal((await runs()).length, started, `${label}: a cursor move does not restart the placement`);
    assert.equal((await live()).length, 1);

    await show(2);
    const alert = page.locator("[role=alert][data-verso-host=blueprint-graph]");
    await alert.waitFor();
    assert.equal(await alert.evaluate(node => node.tagName), "DIV");
    assert.equal(await placement.count(), 1, `${label}: a failing component leaves the document`);
    assert.match(await page.locator("#app").textContent(), /The end\./);
    assert.equal((await runs()).length, started, `${label}: another block's failure restarts nothing`);
    const caught = await page.evaluate(() => window.castHost.caught());
    assert.ok(caught.length >= 1 && caught.every(entry => entry.name === "blueprint-graph" &&
      entry.message === "unknown node bad"), `${label}: onError receives the error and the mount's name`);

    await alert.locator("button").click();
    await alert.waitFor();
    assert.ok((await page.evaluate(() => window.castHost.caught())).length > caught.length,
      `${label}: retry renders the component again`);

    await show(1);
    await page.locator("figure[data-graph='a,b,c']").waitFor();
    assert.equal(await alert.count(), 0, `${label}: new props reset the boundary`);

    await show(3);
    await page.waitForFunction(() => document.querySelector("section[data-run=p1]")?.textContent === "run p1: #eval 2");
    assert.deepEqual((await live()).map(run => run.source), ["#eval 2"],
      `${label}: new props abort the old run's signal and start one`);

    await page.evaluate(() => window.castHost.unmount());
    assert.deepEqual(await live(), [], `${label}: unmounting aborts the live signal`);
    assert.deepEqual(errors, [], `${label}: no uncaught errors or unexpected console errors`);
    await page.close();
    console.log(`Host components Chromium on ${label}: mount, attributes, inline, cursor stability, crash containment, retry, reset and signals PASS`);
  }
} finally {
  try { await browser?.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}
