import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { copyFile, mkdir, readFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";
import { chromium } from "playwright";
import { renderToStaticMarkup } from "react-dom/server";
import { stageProgram, serveDemo } from "../../tools/demo.mjs";
import { openTestRuntime } from "../runtime.mjs";
import { pages } from "./pages.mjs";
import { checkManualExtensions } from "./extension-assertions.mjs";

const root = fileURLToPath(new URL("../..", import.meta.url));
const manual = resolve(root, ".local/reference-manual");
const handledExtensions = ["Verso.Genre.Manual.Block.table", "Verso.Genre.Manual.Block.paragraph",
  "Verso.Genre.Manual.Block.internalSignature", "Verso.Genre.Manual.Block.fieldSignature",
  "Verso.Genre.Manual.InlineLean.Block.exampleFile", "Verso.Genre.Manual.InlineLean.Block.exampleLeanFile",
  "Manual.example", "Manual.syntax", "Manual.grammar", "Manual.keyword", "Manual.figure",
  "Manual.attr", "Manual.attrs", "Manual.syntaxKind", "Manual.TODO",
  "Verso.Genre.Manual.index", "Verso.Genre.Manual.see"];
const run = args => execFileSync("lake", args, { cwd: manual, stdio: "inherit" });
run(["build", "CastManualPreview", ...pages.map(page => `+${page.module}:olean`)]);
run(["env", "lean", "--run", "cast-preview/ExportPages.lean"]);
const output = resolve(root, "_out/reference-manual");
await stageProgram("CastManualPreview", output, { cwd: manual });
// The retained Infoview package still arrives through a separate RPC. This
// fixture tests that exact package; only the static program uses site loading.
await copyFile(resolve(manual, ".vir/runtime.wasm"), resolve(output, "widget-runtime.wasm"));
await copyFile(resolve(manual, ".cast-preview/widget.irpkg"), resolve(output, "widget.irpkg"));
for (const { name } of pages)
  for (const suffix of ["json", "typed.json"])
    await copyFile(resolve(manual, `.cast-preview/${name}.${suffix}`), resolve(output, `${name}.${suffix}`));
// Original images referenced by the selected Monadic Syntax page. Keep their
// published paths; do not fetch web assets or replace them with mock images.
await mkdir(resolve(output, "static/screenshots"), { recursive: true });
for (const name of ["do-return-hl-1.png", "do-return-hl-2.png"])
  await copyFile(resolve(manual, "static/screenshots", name), resolve(output, "static/screenshots", name));
const { runtime } = await openTestRuntime("+CastManualPreview:vir", { cwd: manual });
const staticPages = [], inventory = [], documents = [];
try {
  for (const { name, module } of pages) {
    const input = await readFile(resolve(output, `${name}.json`), "utf8");
    const html = renderToStaticMarkup(runtime.call("CastManualPreview.renderDocument", input));
    const typedInput = await readFile(resolve(output, `${name}.typed.json`), "utf8");
    // Same actual server-side Part, generated writer and compiled renderer.
    // Compare final HTML, not the intentionally different wire schemas.
    const envelope = JSON.stringify({ jsonrpc: "2.0", id: 1, result: typedInput });
    const typed = JSON.parse(JSON.parse(envelope).result);
    const typedHtml = renderToStaticMarkup(runtime.callWith(
      { argumentRepresentation: "json-safe-v1" }, "CastManualPreview.renderPart", typed));
    assert.equal(typedHtml, html, `${module}: generated codec preserves rendered output`);
    staticPages.push(html);
    await writeFile(resolve(output, `${name}.ssr.html`), html);
    const extensions = {};
    const visit = value => {
      if (!value || typeof value !== "object") return;
      const name = value.other?.container?.name;
      if (name) extensions[name] = (extensions[name] ?? 0) + 1;
      Object.values(value).forEach(child => Array.isArray(child) ? child.forEach(visit) : visit(child));
    };
    const document = JSON.parse(input);
    documents.push(document);
    visit(document);
    inventory.push({ module, extensions });
  }
  checkManualExtensions(runtime, documents);
} finally { runtime.dispose(); }
const html = (await readFile(resolve(root, "examples/browser/index.html"), "utf8"))
  .replace('<div id="app">', '<label>Sample page <select id="sample"></select></label><div id="app">')
  .replace('<script type="module"', '<details><summary>React SSR comparison</summary><div id="ssr"></div></details><script type="module"');
await writeFile(resolve(output, "index.html"), html);
await build({ absWorkingDir: root, entryPoints: ["tests/reference-manual/browser.mjs"],
  outfile: resolve(output, "app.js"), bundle: true, format: "esm", target: "es2022" });
// Sanity check that these really are different elaborated documents.
assert.notEqual(await readFile(resolve(output, "intro.json"), "utf8"),
  await readFile(resolve(output, "empty.json"), "utf8"));
const { server, url } = await serveDemo(output);
let browser;
try {
  browser = await chromium.launch();
  const page = await browser.newPage();
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("console", message => { if (message.type() === "error") errors.push(message.text()); });
  await page.goto(url);
  const heading = name => page.locator("#app").getByRole("heading", { name, exact: true });
  try { await heading("Introduction").waitFor({ timeout: 10000 }); }
  catch (error) {
    console.error("Initial preview errors:", errors);
    console.error("Initial preview DOM:", await page.locator("#app").textContent());
    throw error;
  }
  await page.getByText("Typographical Conventions", { exact: true }).first().waitFor();
  const toolbar = page.locator("[data-cast-preview-shell]");
  const toolbarBackground = () => toolbar.evaluate(node => getComputedStyle(node).backgroundColor);
  await page.emulateMedia({ colorScheme: "dark" });
  assert.equal(await toolbarBackground(), "rgb(13, 17, 23)", "sticky toolbar uses the dark fallback");
  await page.emulateMedia({ colorScheme: "light" });
  assert.equal(await toolbarBackground(), "rgb(255, 255, 255)", "sticky toolbar uses the light fallback");
  const debug = page.getByRole("checkbox", { name: "Debug", exact: true });
  assert.equal(await debug.isChecked(), false);
  assert.equal(await page.locator('article [data-verso-render-id]').count(), 0);
  assert.equal(await page.locator('[data-cast-debug]').count(), 0);
  assert.equal(await page.locator('article input[type="checkbox"]').count(), 0, "debug controls belong outside the document");
  for (const name of ["Verso.Genre.Manual.InlineLean.Block.lean",
    "Verso.Genre.Manual.InlineLean.Block.leanOutput", "Manual.proofState", "Manual.example",
    "Verso.Genre.Manual.InlineLean.Block.syntaxError", "Verso.Genre.Manual.Block.docstring",
    "Verso.Genre.Manual.Block.docstringSection", "Verso.Genre.Manual.Block.constructorSignature"])
    assert.equal((await page.locator("#app").textContent()).includes(`[block extension: ${name}]`), false, name);
  assert.ok(await page.locator('pre[data-verso-kind="lean"]').count());
  assert.ok(await page.locator('pre[data-verso-kind="proof-state"]').count());
  for (const name of ["Manual.keywordOf", "Verso.Genre.Manual.InlineLean.Inline.lean",
    "Verso.Genre.Manual.tacticInline", "Verso.Genre.Manual.leanFromMarkdown",
    "Verso.Genre.Manual.deftech", "Verso.Genre.Manual.tech"])
    assert.equal(await page.locator(`#app [data-verso-extension="${name}"]`).count(), 0, name);
  const token = page.locator('[data-verso-token="true"]').first();
  assert.ok(await token.count());
  const tokenColor = await token.evaluate(node => getComputedStyle(node).color);
  await page.evaluate(() => document.documentElement.style.setProperty("--vscode-symbolIcon-keywordForeground", "rgb(150, 80, 180)"));
  assert.equal(await token.evaluate(node => getComputedStyle(node).color), "rgb(150, 80, 180)");
  await page.evaluate(() => document.documentElement.style.removeProperty("--vscode-symbolIcon-keywordForeground"));
  assert.equal(await token.evaluate(node => getComputedStyle(node).color), tokenColor);
  const example = page.locator('details[data-verso-kind="example"]').first();
  assert.equal(await example.evaluate(node => node.open), false);
  await example.locator("summary").click();
  assert.equal(await example.evaluate(node => node.open), true);
  await example.getByText("This is an example of an example.", { exact: true }).waitFor();
  await example.evaluate(node => { window.retainedExample = node; });
  await page.evaluate(() => window.manualPreview.editExample("Edited example body, with the disclosure still open."));
  await example.getByText("Edited example body, with the disclosure still open.", { exact: true }).waitFor();
  assert.equal(await example.evaluate(node => node === window.retainedExample && node.open), true,
    "an actual document-content edit must preserve disclosure state and DOM");
  const callsBeforeDebug = await page.evaluate(() => window.manualPreview.calls);
  await debug.check();
  await page.locator('[data-cast-debug]').waitFor();
  await page.waitForFunction(() => document.querySelector('article [data-verso-identity-origin]'));
  assert.equal(await example.evaluate(node => node === window.retainedExample && node.open), true);
  assert.equal(await page.evaluate(() => window.manualPreview.calls), callsBeforeDebug, "debug changes do not request the document again");
  // Timings were kept while Debug was off: the panel shows them without a request.
  const timing = page.locator("[data-verso-debug-panel]");
  const bar = timing.locator('[data-verso-total-nanos]');
  assert.equal(await bar.count(), 1, "one bar: the last completed update");
  assert.equal(await page.locator('[data-cast-preview-shell] [data-verso-debug-panel]').count(), 1,
    "the timing is pinned with the controls");
  assert.match(await timing.textContent(), /Last edit · v\d+/);
  assert.equal(await bar.locator('[data-verso-phase="snapshot-wait"]').getAttribute("data-verso-nanos"),
    String(callsBeforeDebug * 1e6), "the latest update, with the server's phases");
  const headline = timing.locator("[data-verso-debug-headline]");
  assert.match(await headline.textContent(), / · \d+\.\d kB$/, "the payload sits beside the total");
  assert.match(await headline.locator("span").last().getAttribute("title"), /^payload \d+\.\d kB$/);
  assert.match(await headline.textContent(), /server only/);
  assert.match(await headline.locator("span").first().getAttribute("title"), /Only the phases measured by the server/);
  await timing.locator("summary").click();
  await timing.locator("select").selectOption("1");
  // A reply that takes its reported server time partitions edit → commit fully.
  await page.evaluate(() => window.manualPreview.timed(true));
  await page.evaluate(() => window.manualPreview.edit());
  await page.waitForFunction(count => window.manualPreview.calls === count + 1, callsBeforeDebug);
  await page.waitForFunction(expected => document.querySelector('[data-verso-debug-panel] [data-verso-total-nanos] [data-verso-phase="snapshot-wait"]')
    ?.getAttribute("data-verso-nanos") === expected && document.querySelector('[data-verso-phase="render"]'),
    String((callsBeforeDebug + 1) * 1e6));
  await page.evaluate(() => window.manualPreview.timed(false));
  const phases = await bar.locator("[data-verso-phase]").evaluateAll(nodes =>
    nodes.map(node => [node.dataset.versoPhase, Number(node.dataset.versoNanos)]));
  assert.deepEqual(phases.map(([key]) => key), ["lean", "snapshot-wait", "checked-wait", "evaluate", "encode",
    "transport", "decode", "render"], "edit → commit as consecutive phases");
  assert.ok(phases.every(([, nanos]) => Number.isSafeInteger(nanos) && nanos >= 0), "no negative phase");
  const total = Number(await bar.getAttribute("data-verso-total-nanos"));
  const sum = phases.reduce((acc, [, nanos]) => acc + nanos, 0);
  assert.ok(Math.abs(total - sum) <= 4, `phases partition the measured span (${sum} vs ${total} ns)`);
  assert.ok(total >= (callsBeforeDebug + 1) * 1e6 + 9e5, "the span covers the server time");
  assert.match(await timing.textContent(), /edit → commit/);
  assert.match(await headline.locator("span").first().getAttribute("title"), /Keystroke-to-notification/,
    "the span's explanation is on hover");
  assert.equal(await timing.getAttribute("data-verso-scale"), "1", "the chosen scale survives new updates");
  assert.ok(await timing.locator("[data-verso-trend] [data-verso-sample-nanos]").count() >= 2,
    "the summary row shows the trend of recent updates");
  assert.equal(await timing.locator("details").evaluate(node => node.open), true, "details stay open across updates");
  // Pinned: the timing stays in view while the document scrolls beneath it.
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  const pinned = await timing.evaluate(node => node.getBoundingClientRect());
  assert.ok(pinned.top >= 0 && pinned.bottom <= await page.evaluate(() => window.innerHeight),
    "the timing stays in the viewport");
  await page.evaluate(() => window.scrollTo(0, 0));
  assert.equal(await example.evaluate(node => node === window.retainedExample && node.open), true,
    "a timed update still preserves document state");
  await debug.uncheck();
  await page.locator('[data-cast-debug]').waitFor({ state: "detached" });
  // Follow cursor: the block at the cursor is outlined and kept in view. The
  // page's source map answers locally: cursor moves never request anything.
  const follow = page.getByRole("checkbox", { name: "Follow cursor", exact: true });
  assert.equal(await follow.isChecked(), true, "follow cursor is on by default");
  const focused = page.locator("article .vir-verso-block-focused");
  const outlined = path => page.locator(`article .vir-verso-block-focused[data-verso-block="${path}"]`).waitFor();
  const callsBeforeCursor = await page.evaluate(() => window.manualPreview.calls);
  await page.evaluate(() => window.manualPreview.moveCursor(1));
  await outlined("part-root-block-0");
  assert.equal(await focused.count(), 1);
  // Time the held page through React commit. Assert work counts, not durations.
  const moves = await page.evaluate(async () => {
    const preview = window.manualPreview;
    const sample = async (line, character) => {
      preview.renderedBlocks.clear();
      const before = preview.articles, start = performance.now();
      await preview.moveCursor(line, character);
      return { ms: performance.now() - start, builds: preview.articles - before,
        blocks: [...preview.renderedBlocks],
        focused: [...document.querySelectorAll("#app article .vir-verso-block-focused")].map(n => n.dataset.versoBlock) };
    };
    const same = [], cross = [];
    for (let i = 0; i < 6; i++) {
      same.push(await sample(1 + i % 2, 1));
      cross.push(await sample(2 - i % 2, 0));
    }
    return { same, cross };
  });
  assert.ok(moves.same.every(move => move.builds === 0 && move.blocks.length === 0),
    "same-block cursor changes reuse the rendered page");
  for (const [i, move] of moves.cross.entries()) {
    const target = i % 2 ? "part-root-block-0" : "part-root-part-0-heading";
    assert.deepEqual(move.focused, [target], "the previous outline clears and the new one appears");
    assert.deepEqual(move.blocks, [target], "only the target block or heading is rebuilt");
  }
  for (const [kind, samples] of Object.entries(moves))
    console.log(`Intro cursor moves (${kind} block), ms: ${samples.map(move => move.ms.toFixed(1)).join(", ")}`);
  // The outline scrolls clear of the sticky header.
  await page.evaluate(() => window.manualPreview.moveCursor(35));
  await focused.waitFor({ state: "detached" });
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  assert.ok(await page.evaluate(() => window.scrollY > 0), "the page is long enough to scroll");
  await page.evaluate(() => window.manualPreview.moveCursor(1));
  await outlined("part-root-block-0");
  const [blockTop, shellBottom] = await page.evaluate(() => [
    document.querySelector("article .vir-verso-block-focused").getBoundingClientRect().top,
    document.querySelector("[data-cast-preview-shell]").getBoundingClientRect().bottom]);
  assert.ok(blockTop >= shellBottom, `the followed block is below the header (${blockTop} < ${shellBottom})`);
  await page.evaluate(() => window.manualPreview.moveCursor(2));
  await outlined("part-root-part-0-heading");
  assert.equal(await focused.count(), 1, "the heading at the cursor replaces the block");
  assert.ok(await focused.evaluate(node => /^H\d$/.test(node.tagName)), "a heading is outlined");
  assert.equal(await page.evaluate(() => window.manualPreview.calls), callsBeforeCursor, "cursor moves do not request");
  // During an edit the displayed page is older than the cursor: the outline stays.
  await page.evaluate(() => { window.manualPreview.hold(true); return window.manualPreview.edit(); });
  await page.evaluate(() => window.manualPreview.moveCursor(1));
  assert.equal(await focused.getAttribute("data-verso-block"), "part-root-part-0-heading",
    "a cursor in a newer version is not mapped through the displayed page");
  await page.evaluate(() => { window.manualPreview.hold(false); return window.manualPreview.release(); });
  await outlined("part-root-block-0");
  await follow.uncheck();
  await focused.waitFor({ state: "detached" });
  await follow.check();
  await outlined("part-root-block-0");
  await page.evaluate(() => window.manualPreview.moveCursor(35));
  await focused.waitFor({ state: "detached" });
  // Double-clicking a block reveals its source range in the editor.
  const revealed = () => page.evaluate(() => window.manualPreview.revealed);
  const range = (line, endLine) => ({ start: { line, character: 0 }, end: { line: endLine, character: 0 } });
  await page.locator('article [data-verso-block="part-root-block-0"]').first().dblclick({ position: { x: 2, y: 2 } });
  assert.deepEqual((await revealed()).at(-1), range(1, 2), "a block reveals its range");
  await page.locator('article [data-verso-block="part-root-part-0-heading"]').first().dblclick({ position: { x: 2, y: 2 } });
  assert.deepEqual((await revealed()).at(-1), range(2, 3), "a heading reveals its range");
  // An embedded renderer can number its blocks independently of the page.
  const beforeEmbedded = (await revealed()).length;
  await page.locator('#app article [data-verso-block="part-root-block-0"]').first().evaluate(block => {
    const child = document.createElement("span");
    child.dataset.versoBlock = "part-root-block-99";
    block.appendChild(child);
    try { child.dispatchEvent(new MouseEvent("dblclick", { bubbles: true })); }
    finally { child.remove(); }
  });
  assert.deepEqual((await revealed()).slice(beforeEmbedded), [range(1, 2)],
    "an unmapped embedded block reveals its mapped parent exactly once");
  const count = (await revealed()).length;
  await page.locator('article [data-verso-block="part-root-block-1"]').first().dblclick({ position: { x: 2, y: 2 } });
  assert.equal((await revealed()).length, count, "a block the source map does not place reveals nothing");
  const link = page.locator('article [data-verso-block="part-root-block-0"] a').first();
  if (await link.count()) {
    await link.evaluate(node => node.addEventListener("click", event => event.preventDefault()));
    await link.dblclick();
    assert.equal((await revealed()).length, count, "links keep their own clicks");
  }
  await page.evaluate(() => {
    const block = document.querySelector('article [data-verso-block="part-root-block-0"]');
    const marker = document.createComment("non-element-target");
    block.appendChild(marker);
    try { marker.dispatchEvent(new MouseEvent("dblclick", { bubbles: true })); }
    finally { marker.remove(); }
  });
  assert.equal((await revealed()).length, count, "non-Element dblclick targets are ignored without throwing");
  const guards = await page.evaluate(() => window.manualPreview.checkBridgeGuards());
  assert.deepEqual(guards.locateBad, [{ found: false }, { found: false }, { found: false }, { found: false }],
    "bridge.locate tolerates missing data or non-string paths");
  assert.equal(guards.omittedHeading, "Introduction", "bridge.view tolerates omitted optional props");
  assert.deepEqual(guards.invalidCursors, Array(4).fill({ heading: "Introduction", focused: false }),
    "bridge.view renders with null optional props and ignores invalid cursor coordinates without coercion");
  await page.evaluate(() => { window.manualPreview.hold(true); return window.manualPreview.edit(); });
  await page.locator('article [data-verso-block="part-root-block-0"]').first().dblclick({ position: { x: 2, y: 2 } });
  assert.equal((await revealed()).length, count, "a stale page is not mapped to the editor");
  await page.evaluate(() => { window.manualPreview.hold(false); return window.manualPreview.release(); });
  await page.locator('[data-cast-preview-current="true"]').waitFor();
  // Change highlighting is a Debug option and marks what the last update changed.
  const highlight = page.getByRole("checkbox", { name: "Highlight changes", exact: true });
  const changed = page.locator("article .vir-verso-block-changed");
  assert.equal(await highlight.count(), 0, "highlighting is offered under Debug");
  await page.evaluate(() => window.manualPreview.editExample("Highlighting is still off."));
  await example.getByText("Highlighting is still off.", { exact: true }).waitFor();
  assert.equal(await changed.count(), 0, "no change markers while highlighting is off");
  await debug.check();
  assert.equal(await highlight.isChecked(), false);
  await highlight.check();
  await page.evaluate(() => window.manualPreview.editExample("Highlighted edit to the example."));
  await example.getByText("Highlighted edit to the example.", { exact: true }).waitFor();
  assert.ok(await changed.count() >= 1, "the edited block is marked");
  assert.ok(await changed.evaluateAll(nodes => nodes.some(node => node.textContent.includes("Highlighted edit"))),
    "the marked block holds the edit");
  assert.ok(await changed.evaluateAll(nodes => nodes.every(node => !node.textContent.includes("Lean Language Reference"))),
    "unchanged blocks are not marked");
  const markers = await changed.count();
  await page.evaluate(() => window.manualPreview.moveCursor(2));
  await outlined("part-root-part-0-heading");
  assert.equal(await page.locator("#app article").getAttribute("data-verso-focus-block"),
    "part-root-part-0-heading", "debug reports the current path after a cursor move");
  assert.equal(await changed.count(), markers, "moving to another section keeps change markers");
  await page.evaluate(() => window.manualPreview.moveCursor(35));
  await focused.waitFor({ state: "detached" });
  assert.equal(await page.locator("#app article").getAttribute("data-verso-focus-block"), "");
  await page.evaluate(() => window.manualPreview.render());
  assert.equal(await changed.count(), markers, "a redraw keeps the markers of the same update");
  await highlight.uncheck();
  assert.equal(await changed.count(), 0);
  await debug.uncheck();
  await page.locator('[data-cast-debug]').waitFor({ state: "detached" });
  assert.equal(await example.evaluate(node => node === window.retainedExample && node.open), true,
    "focus and change markers preserve document state");
  assert.equal(await page.locator('article [data-verso-render-id]').count(), 0);
  await page.evaluate(() => { window.firstHeading = document.querySelector("article h1"); });
  const calls = await page.evaluate(() => window.manualPreview.calls);
  await page.evaluate(() => window.manualPreview.render());
  assert.equal(await page.evaluate(() => window.manualPreview.calls), calls);
  await page.evaluate(() => window.manualPreview.edit("file:///Unrelated.lean"));
  assert.equal(await page.evaluate(() => window.manualPreview.calls), calls);
  await page.evaluate(() => window.manualPreview.edit());
  await page.waitForFunction(expected => window.manualPreview.calls > expected, calls);
  await heading("Introduction").waitFor();
  assert.equal(await page.evaluate(() => window.firstHeading === document.querySelector("article h1")), true);
  assert.equal(await example.evaluate(node => node.open), true, "example disclosure survives a refresh");
  const previewLayout = () => page.evaluate(() => ({
    shellHeight: document.querySelector('[data-cast-preview-shell]').getBoundingClientRect().height,
    documentOffset: document.querySelector("#app article").getBoundingClientRect().top -
      document.querySelector("#app section").getBoundingClientRect().top,
  }));
  // Infoview is often narrow; status must not wrap into another shell row.
  await page.locator("#app").evaluate(node => { node.style.width = "280px"; });
  const readyLayout = await previewLayout();
  await page.evaluate(() => {
    window.manualPreview.hold(true);
    return window.manualPreview.edit();
  });
  await page.getByRole("status").filter({ hasText: "Loading page…" }).waitFor();
  assert.deepEqual(await previewLayout(), readyLayout,
    "loading feedback must not resize the shell or displace the retained document");
  assert.equal(await example.evaluate(node => node === window.retainedExample && node.open), true);
  await page.evaluate(() => {
    window.manualPreview.hold(false);
    return window.manualPreview.release();
  });
  await page.waitForFunction(() => document.querySelector('[role="status"]').textContent === "");
  assert.deepEqual(await previewLayout(), readyLayout, "completion must not displace the document");
  await page.evaluate(() => window.manualPreview.malformed(true));
  await page.getByRole("status").filter({ hasText: "Invalid manual preview:" }).waitFor();
  assert.deepEqual(await previewLayout(), readyLayout,
    "error feedback must not displace the last successful document either");
  const status = page.getByRole("status");
  assert.equal(await status.getAttribute("title"), await status.textContent(),
    "the full error remains available when visually truncated");
  await heading("Introduction").waitFor();
  await page.evaluate(() => window.manualPreview.malformed(false));
  await page.locator("#app").evaluate(node => { node.style.removeProperty("width"); });
  await page.evaluate(() => {
    window.manualPreview.hold(true);
    return window.manualPreview.edit();
  });
  assert.equal(await page.evaluate(() => window.manualPreview.pendingCount), 1,
    "the stale-reply test must actually hold a request");
  await page.getByRole("status").filter({ hasText: "Loading page…" }).waitFor();
  await page.evaluate(() => {
    window.manualPreview.hold(false);
    return window.manualPreview.select(1);
  });
  await heading("The Empty Type").waitFor();
  assert.equal(await page.evaluate(() => window.manualPreview.abortedCount), 1,
    "switching pages aborts the held request, whose reply deliberately ignores abort");
  assert.equal(await page.locator('#app [data-verso-extension="Verso.Genre.Manual.InlineLean.Inline.name"]').count(), 0);
  const beforeLateReply = await page.evaluate(() => window.manualPreview.entries);
  assert.equal(await page.evaluate(() => window.manualPreview.release()), 1,
    "the stale reply is delivered and its React work drained before checking the page");
  assert.equal(await page.evaluate(() => window.manualPreview.entries), beforeLateReply,
    "an aborted success never enters Wasm");
  assert.equal(await page.evaluate(() => window.manualPreview.pendingCount), 0);
  await heading("The Empty Type").waitFor();
  await page.screenshot({ path: resolve(output, "empty.png"), fullPage: true });
  await page.evaluate(() => window.manualPreview.select(0));
  await heading("Introduction").waitFor();
  await page.screenshot({ path: resolve(output, "intro.png"), fullPage: true });
  // Reset the edited fixture before comparing the original checked pages.
  await page.reload();
  await heading("Introduction").waitFor();
  const comparePage = () => page.evaluate(() => {
    const shape = node => {
      if (node.nodeType === Node.TEXT_NODE) return node.textContent || null;
      if (node.nodeType !== Node.ELEMENT_NODE) return null;
      const children = [];
      for (const child of node.childNodes) {
        const value = shape(child);
        if (value === null) continue;
        if (typeof value === "string" && typeof children.at(-1) === "string") children[children.length - 1] += value;
        else children.push(value);
      }
      return [node.tagName, children];
    };
    const live = document.querySelector("#app article"), ssr = document.querySelector("#ssr article");
    return { live: shape(live), ssr: shape(ssr),
      // Every inline and block fallback names its extension in this attribute.
      fallbacks: [...live.querySelectorAll("[data-verso-extension]")].map(node => node.dataset.versoExtension) };
  });
  for (const [index, sample] of pages.entries()) {
    await page.evaluate(index => window.manualPreview.select(index), index);
    await heading(sample.title).waitFor();
    await page.evaluate(html => { document.getElementById("ssr").innerHTML = html; }, staticPages[index]);
    const comparison = await comparePage();
    assert.deepEqual(comparison.live, comparison.ssr, `${sample.module}: live/SSR without parser repair`);
    inventory[index].fallbacks = comparison.fallbacks;
    for (const name of handledExtensions)
      assert.equal(comparison.fallbacks.includes(name), false, `${sample.module}: handled ${name}`);
    if (sample.name === "hovers") {
      const token = page.locator("#app .token").filter({ hasText: /^double$/ }).first();
      await page.evaluate(() => window.manualPreview.moveCursor(43));
      assert.ok(await token.evaluate(node => !!node.closest('[data-verso-focus="cursor"]')),
        "a fragment passes focus to the visible child that contains the token");
      await page.evaluate(() => window.manualPreview.moveCursor(35));
      await focused.waitFor({ state: "detached" });
      await token.dblclick();
      assert.deepEqual((await revealed()).at(-1), range(43, 44),
        "nested code resolves the source path of its enclosing fragment");
      const before = (await revealed()).length;
      await token.hover();
      await page.locator("#app [data-verso-hover-popover] .docstring").dblclick();
      assert.equal((await revealed()).length, before, "selecting hover text does not reveal source");
      await page.mouse.move(0, 0);
    }
    if (sample.name === "products") {
      assert.equal(await page.locator("#app table thead th").count(), 5);
      assert.equal(await page.locator("#app table tbody tr").count(), 5);
      assert.equal(await page.locator('#app table th[scope="col"]').count(), 5);
    }
    if (sample.name === "int") assert.ok(await page.locator('#app code[data-verso-math-mode="inline"]').count(),
      "math source remains visible without pretending a typesetter was loaded");
    if (sample.name === "monads") await page.waitForFunction(() => {
      const images = [...document.querySelectorAll("#app img")];
      return images.length === 2 && images.every(image => image.complete && image.naturalWidth > 0);
    });
    if (sample.name === "structures") assert.ok(await page.locator('#app summary code').count(),
      "stored rich example titles render as code, not flattened text");
    console.log(`${sample.module}: ${comparison.fallbacks.length} visible fallbacks; live/SSR PASS`);
    await page.screenshot({ path: resolve(output, `${sample.name}.png`), fullPage: true });
  }
  await heading(pages.at(-1).title).waitFor();
  assert.equal(await page.evaluate(() => window.manualPreview.referencePreserved), true,
    "the ordinary RPC snapshot reference is retained by identity, not decoded or cloned");
  assert.equal(await page.evaluate(() => window.manualPreview.sessionPreserved), true);
  assert.equal(await page.evaluate(() => window.manualPreview.signalPreserved), true,
    "Lean PageInfo retains the exact originating selection signal, not the composed RPC signal");
  const beforeStable = await page.evaluate(() => window.manualPreview.calls);
  await page.evaluate(() => window.manualPreview.renderPublic());
  assert.equal(await page.evaluate(() => window.manualPreview.calls), beforeStable,
    "stable public inputs do not refetch on a parent/cursor-only render");
  const beforeReplacement = await page.evaluate(() => window.manualPreview.lifecycle.length);
  const sameVersion = await page.evaluate(() => window.manualPreview.loadedPage.version);
  await page.evaluate(() => window.manualPreview.refreshPublic());
  assert.equal(await page.evaluate(() => window.manualPreview.calls), beforeStable + 1,
    "a host-owned replacement selection triggers exactly one request");
  assert.deepEqual(await page.evaluate(n => window.manualPreview.lifecycle.slice(n), beforeReplacement),
    ["invalidated", "committed"], "abort the old selection before committing a replacement");
  assert.equal(await page.evaluate(() => window.manualPreview.loadedPage.version), sameVersion);
  await page.evaluate(() => window.manualPreview.replaceSession());
  assert.equal(await page.evaluate(() => window.manualPreview.calls), beforeStable + 2);
  assert.equal(await page.evaluate(() => window.manualPreview.referencePreserved), true);
  assert.equal(await page.evaluate(() => window.manualPreview.sessionPreserved), true,
    "a newly accepted reference retains its own session, not the previous or a cursor session");
  assert.equal(await page.evaluate(() => window.manualPreview.signalPreserved), true,
    "a replacement session's page retains the new selection's signal");
  const beforeEdit = await page.evaluate(() => window.manualPreview.lifecycle.length);
  await page.evaluate(() => window.manualPreview.hold(true));
  await page.evaluate(() => window.manualPreview.edit());
  await page.locator('[data-cast-preview-current="false"]').waitFor();
  await heading(pages.at(-1).title).waitFor();
  assert.equal(await page.evaluate(() => window.manualPreview.loadedPage.signal.aborted), true,
    "retained last-good content keeps its now-aborted selection signal");
  assert.deepEqual(await page.evaluate(n => window.manualPreview.lifecycle.slice(n), beforeEdit), ["invalidated"]);
  await page.evaluate(() => { window.manualPreview.hold(false); return window.manualPreview.release(); });
  assert.deepEqual(await page.evaluate(n => window.manualPreview.lifecycle.slice(n), beforeEdit),
    ["invalidated", "committed"], "source edit cancellation invalidates once, before the reply");
  await page.locator('[data-cast-preview-current="true"]').waitFor();
  assert.equal(await page.evaluate(() => window.manualPreview.signalPreserved), true,
    "the refreshed page retains the new selection's signal");
  const hidden = await page.evaluate(async () => {
    const preview = window.manualPreview;
    preview.hold(true);
    await preview.edit();
    const calls = preview.calls;
    await preview.hide(true);
    const fallback = document.getElementById("app").textContent.includes("Waiting for page");
    await preview.release();
    await preview.hide(false);
    return { fallback, refetched: preview.calls !== calls, accepted: preview.referencePreserved };
  });
  assert.deepEqual(hidden, { fallback: true, refetched: false, accepted: true });
  const rejected = await page.evaluate(async () => {
    const preview = window.manualPreview;
    await preview.edit();
    await preview.edit();
    const before = preview.entries;
    await preview.reject({ code: -32602, message: "obsolete request" });
    const after = preview.entries;
    await preview.reject({ code: -32602, message: "active request" });
    preview.hold(false);
    return { obsolete: after - before, active: preview.entries > after };
  });
  assert.deepEqual(rejected, { obsolete: 0, active: true }, "only the live rejection enters Wasm");
  await page.getByText("active request", { exact: true }).waitFor();
  await page.evaluate(() => window.manualPreview.edit());
  await page.locator('[data-cast-preview-current="true"]').waitFor();
  console.log(await page.evaluate(() => window.manualPreview.checkPageState()));
  // A numeric prefix is not an ancestor. Trace construction as well as the
  // visible outline, since React may keep the DOM even after a needless rebuild.
  {
    const part = (name, content = [], subParts = []) =>
      ({ title: [{ text: name }], titleString: name, metadata: null, content, subParts });
    const paragraph = text => ({ para: [{ text }] });
    const sections = Array.from({ length: 11 }, (_, i) => part("Section " + i));
    sections[10].subParts.push(part("Nested", [
      { ul: [{ contents: [{ blockquote: [paragraph("Quoted")] }] }] },
    ]));
    const doc = part("Paths", Array.from({ length: 11 }, (_, i) => paragraph("Block " + i)), sections);
    const root = "part-root", section = root + "-part-10", nested = section + "-part-0";
    const list = nested + "-block-0", quote = list + "-item-0-block-0", child = quote + "-block-0";
    const paths = [root + "-block-1", root + "-block-10", nested + "-heading", child];
    const moves = await page.evaluate(args => window.manualPreview.traceFocus(...args), [doc, paths]);
    const ancestors = [root, section, nested];
    assert.deepEqual(moves, [
      { blocks: [paths[0]], parts: [root], focused: [paths[0]] },
      { blocks: [paths[1]], parts: [root], focused: [paths[1]] },
      { blocks: [paths[2]], parts: ancestors, focused: [paths[2]] },
      { blocks: [list, quote, child], parts: ancestors, focused: [child] },
      { blocks: [], parts: [], focused: [] },
    ]);
  }
  // The generated Lean-side decoder constructs Part from the parsed JS value.
  // Keep it separate from the retained widget's controlled RPC lifecycle gate.
  for (const [index, sample] of pages.entries()) {
    await page.evaluate(index => window.manualPreview.renderTyped(index), index);
    await heading(sample.title).waitFor();
    await page.evaluate(html => { document.getElementById("ssr").innerHTML = html; }, staticPages[index]);
    const comparison = await comparePage();
    assert.deepEqual(comparison.live, comparison.ssr, `${sample.module}: generated codec live/SSR`);
    console.log(`${sample.module}: generated writer → typed Part → live React/SSR PASS`);
  }
  await page.evaluate(() => window.manualPreview.renderTyped(0, true));
  await page.getByRole("alert").waitFor();
  await page.evaluate(() => window.manualPreview.renderTyped(0));
  await example.locator("summary").click();
  await example.evaluate(node => { window.typedExample = node; });
  await page.evaluate(() => window.manualPreview.renderTyped(0));
  assert.equal(await example.evaluate(node => node === window.typedExample && node.open), true,
    "reconstructing the same typed document retains the disclosure and DOM");
  await writeFile(resolve(output, "coverage.json"), JSON.stringify(inventory, null, 2) + "\n");
  await page.evaluate(() => window.manualPreview.dispose());
  assert.equal(await page.locator("#app").textContent(), "");
  assert.equal(await page.evaluate(() => window.manualPreview.activeRequest), false);
  await assert.rejects(page.evaluate(() => window.manualPreview.renderTyped(0)), /disposed/i);
  assert.deepEqual(errors, []);
  console.log("Real Manual pages / Chromium: decode, render, switching, refresh, stale/error recovery and disposal PASS");
} finally {
  try { await browser?.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}
