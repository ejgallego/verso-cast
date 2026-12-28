import assert from "node:assert/strict";
import { writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import * as React19 from "react";
import { renderToStaticMarkup, renderToString } from "react-dom/server";
import { build } from "esbuild";
import { chromium } from "playwright";
import { createBoundary } from "verso-cast/boundary";
import { stageProgram, serveDemo } from "../tools/demo.mjs";
import { hostRuntimeBuilds, openTestRuntime, root } from "./runtime.mjs";
import { selectiveTree } from "./browser/hydration-tree.mjs";

const { nodePaths, aliases: builds } = hostRuntimeBuilds();
const requireRuntime = createRequire(resolve(root, "tests/host-runtimes/package.json"));

// Server rendering through the Lean renderer: client-only components never run.
const never = () => { throw Error("a client-only component ran on the server"); };
const ssrRegistry = { "run-placement": never, "blueprint-graph": never, "blueprint-theorem": never, badge: never };
let documentHtml;
const strings = [];
const { runtime } = await openTestRuntime("+VersoCastTests.HostComponents:vir", {
  configureBindings(bindings) {
    const convert = bindings["js.string"];
    bindings["js.string"] = text => { strings.push(text); return convert(text); };
  },
});
try {
  // Probe the native boundary, including a value JSON cannot represent.
  let seen;
  const Probe = runtime.call("VersoCastTests.HostComponents.probe", props => { seen = props; return null; });
  function mount(overrides = {}) {
    const payload = { callback() {} };
    payload.self = payload;
    strings.length = 0;
    renderToStaticMarkup(React19.createElement(Probe, {
      identity: "id", name: "widget", reset: "fixed", payload, ...overrides,
    }));
    assert.equal(seen.componentProps.payload, payload);
    assert.equal(seen.componentProps.payload.callback, payload.callback);
    assert.ok(!("json" in seen));
    assert.ok(!strings.some(s => s.startsWith("{") || s.startsWith("[")));
    return seen.resetKey;
  }
  const first = mount();
  assert.ok(strings.includes("payload"), "the probe observes props preparation");
  assert.equal(mount(), first, "new props at unchanged reset key");
  assert.notEqual(mount({ reset: "changed" }), first);
  // Equal byte lengths ensure the field contents distinguish these keys.
  assert.notEqual(mount({ identity: "ix" }), first);
  assert.notEqual(mount({ name: "gadget" }), first);
  assert.notEqual(mount({ identity: "π", name: "x", reset: "y" }),
    mount({ identity: "πx", name: "y", reset: "" }));
  assert.notEqual(mount({ identity: "π", name: "x:y", reset: "" }),
    mount({ identity: "π", name: "x", reset: ":y" }));
  renderToStaticMarkup(React19.createElement(Probe, { identity: "id", name: "direct", reset: "fixed" }));
  assert.equal(seen.name, "widget");
  assert.ok(!("componentProps" in seen));
  assert.notEqual(seen.resetKey, first, "a change of target kind resets even with the same identity and name");
  const directKey = seen.resetKey;
  renderToStaticMarkup(React19.createElement(Probe, { identity: "ix", name: "direct", reset: "fixed" }));
  assert.notEqual(seen.resetKey, directKey);

  strings.length = 0;
  assert.equal(renderToStaticMarkup(React19.createElement(Probe,
    { identity: "id", name: "absent", reset: "fixed" })), "missing");
  assert.ok(!strings.includes("payload"), "an absent component skips props preparation");

  const wrappers = { fn: never, memo: React19.memo(never),
    forward: React19.forwardRef(never), lazy: React19.lazy(never) };
  const registry = Object.assign(Object.create({ inherited: never }), wrappers, {
    element: React19.createElement("i"), local: { $$typeof: Symbol("react.memo") }, tag: "span",
  });
  for (const key of [...Object.keys(registry), "inherited", "missing"]) {
    const { typed, legacy } = runtime.call("VersoCastTests.HostComponents.lookup", registry, key);
    assert.equal(typed, wrappers[key] ?? null, key);
    assert.equal(legacy, typed, key);
  }
  const { Boundary } = createBoundary(React19);
  const View = runtime.call("VersoCastTests.HostComponents.create", Boundary, ssrRegistry);
  const document = React19.createElement(View, { version: 1 });
  documentHtml = renderToString(document);
  const html = renderToStaticMarkup(document);
  assert.match(html, /<figure class="vir-verso-block" data-verso-block="[^"]+" data-verso-kind="host-component" data-verso-extension="blueprint-graph" data-static="graph">Graph of 3 nodes<\/figure>/,
    "a mount's static fallback stands in on the server, with the block's attributes");
  assert.doesNotMatch(html, /data-run|data-badge|data-theorem|role="alert"/, "client-only components render nothing");
  assert.match(html, /\[block extension: absent\][^]*absent child/,
    "a name whose registry entry is not a component keeps the visible fallback");
  assert.match(html, /\[block extension: toString\]/, "an inherited property is not a component");
  assert.match(html, /Before[^]*after\.[^]*The end\./, "the rest of the document renders");
  assert.match(html, /<aside [^>]*data-verso-extension="lean-note"[^>]*>Loading note<\/aside>/);
  assert.doesNotMatch(html, /Note 1|Inside /, "the boundary keeps the live Lean child out of SSR");

  // Inspect the actual boundary protocol. Render only direct children here
  // so the compiled Lean callbacks run with their original typed values.
  const direct = [];
  const Inspect = props => {
    if (!props.name.startsWith("lean-")) return null;
    assert.ok(!("component" in props) && !("componentProps" in props) && !("json" in props));
    direct.push({ name: props.name, reset: props.resetKey, inline: props.inline });
    return props.children;
  };
  const Local = runtime.call("VersoCastTests.HostComponents.create", Inspect, {});
  const resets = [1, 2, 3].map(version => {
    direct.length = 0;
    const live = renderToStaticMarkup(React19.createElement(Local, { version }));
    assert.match(live, new RegExp("Note " + version));
    assert.match(live, /Inside <em>Lean<\/em>/);
    assert.deepEqual(direct.map(m => [m.name, m.inline]), [["lean-note", false], ["lean-badge", true]]);
    return direct[0].reset;
  });
  assert.equal(resets[0], resets[1], "fresh input can share a reset key");
  assert.notEqual(resets[1], resets[2], "the explicit Lean reset key reaches the boundary");
} finally { runtime.dispose(); }

// The boundary alone, on each runtime's server renderer.
const throwing = () => { throw Error("must not run"); };
// Static markup for the exact-output checks; hydration needs React's
// Suspense markers, so the selective tree renders to a hydratable string.
const preactServer = requireRuntime("preact-render-to-string").renderToString;
const serverRenderers = {
  react19: [React19, renderToStaticMarkup, renderToString],
  preact: [requireRuntime("preact/compat"), preactServer, preactServer],
};
const hydration = {}, selective = {};
for (const [label, [React, render, hydratable]] of Object.entries(serverRenderers)) {
  const { Boundary } = createBoundary(React);
  const h = React.createElement;
  assert.equal(render(h(Boundary, { resetKey: "a", staticFallback: h("i", null, "static") }, h(throwing))),
    "<i>static</i>", `${label}: server renders the static fallback`);
  assert.equal(render(h(Boundary, { resetKey: "a", staticFallback: () => h("i", null, "lazy") }, h(throwing))),
    "<i>lazy</i>", `${label}: a static fallback may be a function`);
  assert.equal(render(h("p", null, h(Boundary, { resetKey: "a" }, h(throwing)))), "<p></p>",
    `${label}: server renders nothing without one`);
  // What the browser check below hydrates.
  hydration[label] = render(h(Boundary, { resetKey: "h", name: "live", component: throwing, componentProps: {},
    attributes: { "data-verso-block": "b1" }, staticFallback: h("i", { "data-fallback": "yes" }, "static") }));
  selective[label] = hydratable(selectiveTree(React, createBoundary(React)));
  assert.match(selective[label], /<article><i>first<\/i>.*<section><i>second<\/i><\/section>/,
    `${label}: a hydration root adds no markup`);
  assert.equal(hydration[label], '<i data-fallback="yes" data-verso-block="b1">static</i>',
    `${label}: the static fallback carries the mount's attributes`);
}
console.log("Host components SSR: static fallbacks with attributes, client-only components, checked lookup and fallbacks on React 19 and preact/compat PASS");

const directory = resolve(root, "_out/host-components");
await stageProgram("VersoCastTests.HostComponents", directory);
for (const [name, alias] of Object.entries(builds)) {
  await build({ absWorkingDir: root, entryPoints: ["tests/browser/host-components.mjs"],
    outfile: resolve(directory, `${name}.js`), bundle: true, format: "esm", target: "es2022",
    alias, nodePaths, logLevel: "error" });
  await writeFile(resolve(directory, `${name}.html`), `<!doctype html>
<html lang="en" data-runtime="${name}"><meta charset="utf-8"><title>Cast host components · ${name}</title>
<div id="app"></div><script type="module" src="${name}.js"></script></html>`);
}

const { server, url } = await serveDemo(directory);
let browser;
try {
  browser = await chromium.launch();
  for (const name of Object.keys(builds)) await check(name);
} finally {
  try { await browser?.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}

async function check(name) {
  const page = await browser.newPage();
  page.setDefaultTimeout(15_000);
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  // React reports caught errors on the console, and the boundary a failing reporter.
  page.on("console", message => {
    if (message.type() === "error" && !/unknown node bad|note child failed|Lean note render failed|component failed|reporter failed|graph loader failed|Expected native componentProps|<Mounted>|BlueprintGraph|Fails|Lazy|error boundary/i
      .test(message.text())) errors.push(message.text());
  });
  await page.goto(new URL(`${name}.html`, url).href);
  await page.waitForFunction(() => window.castHost);
  const version = await page.evaluate(() => window.castHost.version);
  const label = name === "preact" ? "preact/compat" : `${name} (${version})`;
  const show = async (...args) => {
    const revision = await page.evaluate(args => window.castHost.render(...args), args);
    await page.waitForFunction(revision => window.castHost.committed() >= revision, revision);
  };
  const runs = () => page.evaluate(() => window.castHost.runs());
  // Effects may run after the commit (Preact defers them to a frame): wait for
  // the run a render should start, then check that it is the only live one.
  const liveRun = async source => {
    await page.waitForFunction(source => window.castHost.runs().some(run => !run.aborted && run.source === source),
      source);
    return (await runs()).filter(run => !run.aborted);
  };
  const settle = () => page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => setTimeout(resolve, 0))));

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
  const note = page.locator('#app aside[data-verso-extension="lean-note"]');
  assert.equal(await note.locator("p em").textContent(), "Lean", "a typed inline child inside a typed block");
  assert.equal(await note.locator("strong").textContent(), "Note 1");
  const notePath = await note.getAttribute("data-verso-block");
  assert.ok(notePath);
  const theorem = page.locator("div[data-theorem=thm-1]");
  assert.equal(await theorem.locator("p").textContent(), "Every graph is finite here.",
    `${label}: a memoized component wraps the extension's rendered children`);
  assert.match(await page.locator("#app").textContent(), /\[block extension: absent\][^]*\[block extension: toString\]/);
  assert.deepEqual((await liveRun("#eval 1")).map(run => run.source), ["#eval 1"],
    `${label}: one live run after setup, including Strict Mode replay`);

  await settle();
  const started = (await runs()).length;
  const layouts = await page.evaluate(() => window.castHost.layouts());
  const graphRenders = await page.evaluate(() => window.castHost.graphRenders());
  await show(1, path);
  assert.equal(await placement.getAttribute("data-verso-focus"), "cursor");
  await settle();
  assert.equal((await runs()).length, started, `${label}: a cursor move does not restart the placement`);
  assert.equal(await page.evaluate(() => window.castHost.layouts()), layouts,
    `${label}: a cursor move gives the graph the same nodes array`);
  assert.equal(await page.evaluate(() => window.castHost.graphRenders()), graphRenders,
    `${label}: a cursor move elsewhere does not re-render a memoized component`);

  await show(2, notePath);
  assert.equal(await note.getAttribute("data-verso-focus"), "cursor");
  assert.equal(await note.locator("strong").textContent(), "Note 2", "current input at the same reset key");
  assert.equal(await note.locator("small").textContent(), "Note 1", "the Lean hook retains its initial state");
  const alert = page.locator("[role=alert][data-verso-host=blueprint-graph]");
  await alert.waitFor();
  assert.equal(await alert.evaluate(node => node.tagName), "DIV");
  assert.ok(await alert.getAttribute("data-verso-block"), `${label}: the error fallback keeps navigation`);
  assert.equal(await alert.locator("button").getAttribute("aria-label"), "Retry blueprint-graph");
  assert.equal(await placement.count(), 1, `${label}: a failing component leaves the document`);
  assert.match(await page.locator("#app").textContent(), /The end\./);
  await settle();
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
  assert.equal(await alert.count(), 0, `${label}: a changed graph revision resets the boundary`);

  await show(3);
  assert.equal(await note.getAttribute("data-verso-focus"), null);
  assert.equal(await note.locator("strong").textContent(), "Note 3");
  assert.equal(await note.locator("small").textContent(), "Note 1", "reset keeps a healthy child mounted");
  await page.waitForFunction(() => document.querySelector("section[data-run=p1]")?.textContent === "run p1: #eval 2");
  assert.deepEqual((await liveRun("#eval 2")).map(run => run.source), ["#eval 2"],
    `${label}: a new source key starts one run`);
  assert.ok((await runs()).filter(run => run.source === "#eval 1").every(run => run.parentAborted),
    `${label}: resetting the source aborts the old boundary signal`);

  const noteError = page.locator('[role=alert][data-verso-host=lean-note]');
  await show(4, notePath);
  await noteError.waitFor();
  assert.equal(await noteError.getAttribute("data-verso-focus"), "cursor");
  assert.equal(await placement.count(), 1, "a failure in the Lean subtree stays local");
  await show(5);
  assert.equal(await noteError.count(), 1, "same key holds the error until retry");
  await noteError.locator("button").click();
  await note.locator("strong", { hasText: "Note 5" }).waitFor();
  await show(4);
  await noteError.waitFor();
  await show(6);
  await note.locator("strong", { hasText: "Note 6" }).waitFor();
  assert.equal(await noteError.count(), 0, "a new key recovers without retry");

  // Throw from the typed Lean render itself, independently of the JS child.
  await show(7);
  await noteError.waitFor();
  assert.ok((await page.evaluate(() => window.castHost.caught())).some(entry =>
    entry.name === "lean-note" && entry.errorName === "LeanError" && entry.message.includes("Lean note render failed")));
  assert.equal(await placement.count(), 1);
  await show(9);
  await note.locator("strong", { hasText: "Note 9" }).waitFor();

  await show(9, "", 2);
  await page.waitForFunction(() => window.castHost.runs().some(run => run.page === 2));
  const updated = await runs();
  assert.ok(updated.at(-2).sameParent && !updated.at(-2).parentAborted,
    `${label}: changing the page keeps the placement's boundary alive`);
  assert.deepEqual(updated.filter(run => !run.aborted).map(run => run.page), [2],
    `${label}: effect cleanup stops work for the previous page`);

  const removed = await page.evaluate(() => {
    window.castHost.unmount();
    return window.castHost.runs();
  });
  assert.ok(removed.every(run => run.aborted && run.parentAborted),
    `${label}: unmount aborts both task and boundary signals before returning`);

  await page.evaluate(() => window.castHost.checkInvalidProps());
  for (const name of ["legacy", "array"]) {
    await page.locator(`#old-program [role=alert][data-verso-host="${name}"]`).waitFor();
    assert.ok((await page.evaluate(() => window.castHost.caught())).some(entry =>
      entry.name === name && entry.message.includes("Expected native componentProps")),
      `${name} input reports a local error without mounting the component`);
  }
  assert.equal(await page.locator("#old-program span").textContent(), "kept");

  await page.evaluate(() => window.castHost.checkThrowingReporter());
  await page.locator("#reporter [role=alert]").waitFor();
  assert.equal(await page.locator("#reporter p").textContent(), "kept fails failed to render. Retry",
    `${label}: a throwing onError still leaves the fallback in place`);

  await page.evaluate(html => window.castHost.hydrate(html), hydration[name]);
  await page.locator("#hydrated b[data-client]").waitFor();
  assert.equal(await page.locator("#hydrated").innerHTML(), '<b data-verso-block="b1" data-client="">live</b>',
    `${label}: hydration starts from the server's fallback, then the component replaces it`);
  let inserted;
  for (const id of [1, 2]) {
    await page.evaluate(id => window.castHost.insert(id), id);
    await settle();
    const button = page.locator("#inserted button");
    if (!inserted) inserted = await button.elementHandle();
    else assert.ok(await button.evaluate((node, previous) => node === previous, inserted),
      "a reserved key in the payload cannot remount the component");
    await button.click();
  }
  assert.ok(await page.evaluate(() => window.castHost.keptSignal()),
    "a fresh callback at an unchanged reset key keeps the live signal");
  assert.deepEqual(await page.evaluate(() => window.castHost.clicks()), [1, 2],
    "post-hydration insertions start live and use the latest native callbacks");
  await page.evaluate(html => window.castHost.hydrateSelective(html), selective[name]);
  await page.waitForFunction(() => document.querySelectorAll("#selective b").length === 2);
  assert.equal(await page.locator("#selective i").count(), 0);
  assert.ok(await page.evaluate(() => window.castHost.selectiveSection()),
    `${label}: a mount under Suspense hydrates from the server's markup, later than the rest`);

  await page.evaluate(() => window.castHost.hydrateEmpty());
  await settle();
  await page.evaluate(() => window.castHost.renderLate());
  await page.locator("#empty b").waitFor();
  assert.equal(await page.evaluate(() => window.castHost.lateTries()), 0,
    `${label}: the first mount in a root that hydrated without any renders live`);

  for (const title of ["old", "old", "new"]) {
    await page.evaluate(title => window.castHost.cyclic(title), title);
    await page.waitForFunction(title => document.querySelector("#cyclic b")?.textContent === title, title);
  }
  assert.equal(await page.locator("#cyclic [role=alert]").count(), 0, `${label}: cyclic attributes compare`);

  await page.evaluate(html => window.castHost.hydrateDocument(html), documentHtml);
  const graph = page.locator("#whole figure[data-graph]");
  await graph.waitFor();
  await page.locator("#whole aside strong", { hasText: "Note 1" }).waitFor();
  assert.ok(await page.evaluate(() => window.castHost.preserved()), "hydration preserves the article");
  assert.equal(await graph.getAttribute("data-static"), null, "fallback decorations stay local");
  assert.deepEqual(await page.evaluate(() => window.castHost.errors()), [], `${label}: no hydration mismatch`);

  for (const fail of [false, true]) {
    await page.evaluate(() => window.castHost.lazyGraph());
    const doc = page.locator(".lazy").last();
    await doc.locator("section[data-run]").waitFor();
    assert.match(await doc.innerText(), /The end/);
    assert.equal(await doc.locator("[role=alert], figure").count(), 0, "only the pending mount waits");
    await page.evaluate(fail => window.castHost.finishGraph(fail), fail);
    await doc.locator(fail ? "[role=alert]" : "figure[data-graph]").waitFor();
    assert.equal(await doc.locator("section[data-run]").count(), 1);
  }

  assert.deepEqual(errors, [], `${label}: no uncaught errors or unexpected console errors`);
  await page.close();
  console.log(`Host components Chromium on ${label}: mount, attributes, children, inline, cursor stability, crash containment, retry, reset, signals, reporter failure and hydration PASS`);
}
