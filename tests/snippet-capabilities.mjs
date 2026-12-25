import assert from "node:assert/strict";
import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { resolve } from "node:path";
import { chromium } from "playwright";
import { hostRuntimeBuilds, openTestRuntime, root } from "./runtime.mjs";
import { writeFile } from "node:fs/promises";
import { build } from "esbuild";
import { stageProgram, serveDemo } from "../tools/demo.mjs";
import { checkPortal } from "./portal-hovers.mjs";

const { runtime } = await openTestRuntime("+VersoCastTests.SnippetCapabilities:vir");
let docHtml, bareHtml, blocksHtml, inlinesHtml;
const exported = root => renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderExport", root));
try {
  docHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderDocument", false));
  bareHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderDocument", true));
  blocksHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderBlocks", true));
  inlinesHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderInlines"));

  // Entry points and chrome.
  assert.match(docHtml, /<article[^>]*class="vir-verso-document"/);
  assert.match(bareHtml, /<article[^>]*class="vir-verso-bare"/);
  assert.match(blocksHtml, /<div[^>]*class="vir-verso-bare"/, "renderBlocks wraps in a div with the requested chrome");
  assert.doesNotMatch(blocksHtml, /<article|<section/, "renderBlocks emits no part wrapper");
  assert.match(inlinesHtml, /<span[^>]*class="vir-verso-inline"/, "renderInlines renders phrasing content");
  assert.doesNotMatch(inlinesHtml, /<(div|p|article|section)\b/, "renderInlines emits no block content");

  // Links: renderLink? replaces matching destinations; others stay plain anchors.
  assert.match(docHtml, /<button[^>]*data-custom-link="Nat\.add"[^>]*>custom decl<\/button>/);
  assert.match(inlinesHtml, /<button[^>]*data-custom-link="Nat\.zero"[^>]*>decl<\/button>/);
  assert.match(docHtml, /<a href="#sec-1">local section<\/a>/);
  assert.match(docHtml, /<a href="https:\/\/lean-lang\.org\/">external<\/a>/);

  // Styling lives in the sheet: no inline style on Cast's own elements, and
  // tokens carry Verso's own class names.
  for (const html of [docHtml, bareHtml, blocksHtml, inlinesHtml])
    assert.match(html, /<style\b/, "standalone renders still include the shared stylesheet");
  assert.doesNotMatch(docHtml, /color-scheme/i, "Cast never forces color-scheme");
  assert.doesNotMatch(docHtml, /<article[^>]*style=/, "document root uses the stylesheet");
  assert.doesNotMatch(docHtml, /<span[^>]*data-verso-token="true"[^>]*style=/, "tokens carry no inline style");
  assert.match(docHtml, /<code class="hl lean" data-verso-hovers="true">/,
    "highlighted code is wrapped in .hl.lean, marked for its hovers");
  // Tokens carry their index in the hover table; no hover is open before a pointer.
  assert.match(docHtml, /<span class="keyword token" data-verso-token="true" data-verso-token-index="0">theorem<\/span>/);
  assert.match(docHtml, /<span class="const token" data-verso-token="true" data-binding="const-Nat\.add" data-verso-token-index="1">Nat\.add<\/span>/);
  assert.match(docHtml, /<span class="literal string token" data-verso-token="true" data-verso-token-index="2">&quot;ok&quot;<\/span>/);
  assert.match(docHtml, /<span class="comment line token" data-verso-token="true" data-verso-token-index="3">-- note<\/span>/);
  assert.doesNotMatch(docHtml, /<span[^>]*data-verso-hover-popover|@scope/, "SSR renders no open hover");
  assert.doesNotMatch(docHtml, /data-verso-token-index[^>]*tabindex/i, "static code adds no tab stops");
  const actions = renderToStaticMarkup(createElement(runtime.call("VersoCastTests.SnippetCapabilities.HoverView")));
  assert.match(actions, /data-verso-token-action/);
  assert.doesNotMatch(actions, /data-verso-token-index[^>]*(?:tabindex|role="button")/i);
  assert.doesNotMatch(docHtml, /data-verso-hover=/, "Verso's own hover attribute keeps its meaning");
  const never = () => { throw Error("hover mounted on the server"); };
  const protectedTree = runtime.call("VersoCastTests.SnippetCapabilities.protectedCode", never, never);
  const fragment = protectedTree.props.children;
  assert.equal(fragment.key, "root");
  assert.deepEqual(fragment.props.children.filter(child => typeof child !== "string")
    .map(child => [child.key, child.props["data-verso-token-index"]]),
    [["0", 0], ["2", 1], ["4", 2], ["6", 3]],
    "React keys count spaces while numeric occurrence indices count tokens only");
  const protectedHtml = renderToStaticMarkup(protectedTree);
  assert.match(protectedHtml, /Nat\.add/);
  assert.doesNotMatch(protectedHtml, /data-verso-hover-popover/);
  const staticHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderStatic"));
  assert.match(staticHtml, /<code class="hl lean"><span class="keyword token" data-verso-token="true">theorem<\/span>/,
    "Highlighter.plain draws static code");
  assert.doesNotMatch(staticHtml, /<code[^>]*data-verso-hovers|<span[^>]*data-verso-token-index/);

  // TokenHooks.renderContent? customizes inner token markup while preserving outer attributes.
  const customHtml = renderToStaticMarkup(createElement(runtime.call("VersoCastTests.SnippetCapabilities.CustomTokenView")));
  const customSpan = '<span class="const token" data-verso-token="true" data-binding="const-Mathlib.Algebra.foo" ' +
    'data-verso-token-index="1" data-verso-token-action="true">' +
    '<span class="bp_decl_namespace">Mathlib.Algebra.</span>foo</span>';
  assert.equal(customHtml.split(customSpan).length - 1, 2,
    "renderContent? and activateAt? apply identically to code and codeExport");
  assert.equal(customHtml.split('<span class="keyword token" data-verso-token="true" data-verso-token-index="0">theorem</span>').length - 1, 2,
    "renderContent? falls back to token.content when returning none");

  // renderExport draws the dedup tables directly, with the same token markup.
  const constant = '<span class="const token" data-verso-token="true" data-binding="const-Nat.add">Nat.add</span>';
  assert.equal(exported("shared"),
    `<code class="hl lean"><span class="keyword token" data-verso-token="true">theorem</span> ${constant} ${constant}</code>`);
  assert.equal(exported("cycle"), "<span>none</span>", "a cyclic table is rejected, not recursed forever");
  assert.equal(exported("missing"), "<span>none</span>", "a missing key is rejected");
  const nested = runtime.call("VersoCastTests.SnippetCapabilities.nestedStrings");
  const groups = nested.props.children.props.children;
  assert.deepEqual(groups.map(group => group.key), ["0", "1"]);
  for (const [i, group] of groups.entries()) {
    assert.deepEqual(group.props.children.map(child =>
      [child.key, child.props["data-verso-token-index"], child.props.className]), [
      ["0", i * 2, "literal string token"],
      ["1", i * 2 + 1, "literal string interpolation token"],
    ]);
  }
} finally {
  runtime.dispose();
}
console.log("Snippet SSR: chrome, renderBlocks, renderInlines, renderLink?, Verso token markup and renderExport PASS");

// Chromium: color-scheme comes from the host, bare chrome has no card,
// adapter containers lay out their blocks, and host CSS beats :where(...).
const browser = await chromium.launch();
try {
  const page = await browser.newPage();
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><style>
    .light-host { color-scheme: light; }
    .adaptive-host { color-scheme: light dark; }
    .verso-override { --verso-token-keyword: rgb(40, 50, 60); --verso-block-gap: 3px; }
    .class-override .keyword { color: rgb(10, 20, 30); }
    .vscode-override { --vscode-symbolIcon-keywordForeground: rgb(70, 80, 90); }
  </style></head><body>
    <div id="light" class="light-host">${docHtml}</div>
    <div id="adaptive" class="adaptive-host">${docHtml}</div>
    <div id="bare" class="light-host">${blocksHtml}</div>
    <div id="verso-var" class="light-host verso-override">${docHtml}</div>
    <div id="class-win" class="light-host class-override">${docHtml}</div>
    <div id="vscode-var" class="light-host vscode-override">${docHtml}</div>
  </body></html>`;
  await page.setContent(html);
  const luminance = color => color.match(/\d+/g).slice(0, 3).map(Number).reduce((s, n) => s + n, 0);

  await page.emulateMedia({ colorScheme: "dark" });
  const lightBg = await page.locator("#light .vir-verso-document").evaluate(n => getComputedStyle(n).backgroundColor);
  const adaptiveBg = await page.locator("#adaptive .vir-verso-document").evaluate(n => getComputedStyle(n).backgroundColor);
  assert.ok(luminance(lightBg) > 600, `light-only host must stay light under OS dark mode (got ${lightBg})`);
  assert.ok(luminance(adaptiveBg) < 150, `adaptive host must follow OS dark mode (got ${adaptiveBg})`);

  const bareBox = await page.locator("#bare .vir-verso-bare").evaluate(n => {
    const s = getComputedStyle(n);
    return { borderTopWidth: s.borderTopWidth, paddingTop: s.paddingTop, borderRadius: s.borderRadius };
  });
  assert.deepEqual(bareBox, { borderTopWidth: "0px", paddingTop: "0px", borderRadius: "0px" },
    "bare chrome omits card border, padding, and radius");

  const group = await page.locator('#light [data-verso-kind="paragraph-group"]').evaluate(n => {
    const s = getComputedStyle(n);
    return { display: s.display, rowGap: s.rowGap };
  });
  assert.deepEqual(group, { display: "grid", rowGap: "10px" }, "styles.part spaces an adapter's blocks");

  const inlineWhiteSpace = await page.locator('#light p code.hl.lean').first()
    .evaluate(n => getComputedStyle(n).whiteSpace);
  assert.equal(inlineWhiteSpace, "pre-wrap", "inline highlighted code keeps its spaces");

  const versoColor = await page.locator('#verso-var .hl.lean .keyword').first()
    .evaluate(n => getComputedStyle(n).color);
  assert.equal(versoColor, "rgb(40, 50, 60)", "--verso-token-keyword on ancestor overrides token color");

  const versoGap = await page.locator('#verso-var [data-verso-kind="paragraph-group"]')
    .evaluate(n => getComputedStyle(n).rowGap);
  assert.equal(versoGap, "3px", "--verso-block-gap themes styles.part containers");

  const classColor = await page.locator('#class-win .hl.lean .keyword').first()
    .evaluate(n => getComputedStyle(n).color);
  assert.equal(classColor, "rgb(10, 20, 30)", "single class selector overrides zero-specificity :where() without !important");

  const vscodeColor = await page.locator('#vscode-var .hl.lean .keyword').first()
    .evaluate(n => getComputedStyle(n).color);
  assert.equal(vscodeColor, "rgb(70, 80, 90)", "--vscode-* fallback still overrides token color");

  console.log("Snippet Chromium: host color-scheme, bare chrome, container layout, --verso-* and class overrides PASS");
} finally {
  await browser.close();
}

// Chromium on React 19 and preact/compat (static sites). Hovers
// open on a resting pointer, at their token, outside the scrolling pre and
// inside the viewport; other code closes them; clicks reach the hook once.
const { nodePaths, aliases: builds } = hostRuntimeBuilds();
const directory = resolve(root, "_out/snippet-hovers");
await stageProgram("VersoCastTests.SnippetCapabilities", directory);
for (const [name, alias] of Object.entries(builds)) {
  await build({ absWorkingDir: root, entryPoints: ["tests/browser/snippet-hovers.mjs"],
    outfile: resolve(directory, `${name}.js`), bundle: true, format: "esm", target: "es2022",
    alias, nodePaths, logLevel: "error" });
  // The spacer lets a token sit at the bottom of the viewport.
  await writeFile(resolve(directory, `${name}.html`), `<!doctype html><html lang="en"><meta charset="utf-8">
<title>Cast token hovers · ${name}</title><body style="margin:8px"><div id="app"></div>
<div id="spacer" style="height:2000px"></div><script type="module" src="${name}.js"></script></body></html>`);
}
const { server, url } = await serveDemo(directory);
const live = await chromium.launch();
try {
  for (const name of Object.keys(builds)) {
    await checkKeyboard(name);
    await checkHovers(name);
    await checkPortal(live, url, name);
  }
} finally {
  try { await live.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}

async function checkKeyboard(name) {
  const page = await live.newPage({ viewport: { width: 420, height: 360 } });
  page.setDefaultTimeout(5000);
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("console", message => { if (message.type() === "error") errors.push(message.text()); });
  await page.goto(new URL(`${name}.html`, url).href);
  const app = page.locator("#app");
  const stops = app.locator('[data-verso-token-index][tabindex="0"]');
  const popup = app.locator('[role="tooltip"]');
  const focused = app.locator('[data-verso-token-index]:focus-visible');
  const press = key => page.keyboard.press(key);
  const escapeClaimed = () => focused.evaluate(token => !token.dispatchEvent(
    new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })));
  await stops.nth(2).waitFor();
  assert.equal(await stops.count(), 3, "one tab stop per sample");
  await press("Tab");
  await press("Tab"); // no wait for passive effects
  await app.locator("p :focus").waitFor();
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  assert.equal(await app.locator('[data-verso-kind="lean"] [role="tooltip"]').count(), 0,
    "a fast Tab out of a sample leaves no stale tooltip");
  await press("Shift+Tab");
  await press("Shift+Tab");
  await press("Tab");
  await press("Escape"); // VIR must handle Escape immediately after Tab
  await popup.waitFor({ state: "detached" });
  assert.equal(await focused.textContent(), "x");
  await press("Enter");
  await popup.waitFor();
  assert.equal(await focused.textContent(), "x");
  assert.equal(await popup.textContent(), "Nat");
  const first = stops.first();
  await app.locator(".var.token[aria-describedby]").waitFor();
  const description = await first.getAttribute("aria-describedby");
  await first.dispatchEvent("keydown", { key: "Escape", isComposing: true });
  assert.equal(await first.getAttribute("aria-describedby"), description,
    "Escape during composition belongs to the input method");
  assert.equal(await popup.evaluate(node => getComputedStyle(node).animationName), "none",
    "keyboard inspection skips the pointer delay");
  await first.hover();
  await page.mouse.move(0, 0);
  assert.equal(await first.getAttribute("aria-describedby"), description);
  assert.equal(await popup.getAttribute("id"), description, "pointer travel keeps the keyboard popup");

  // Selection moves focus to the page or a focusable ancestor, e.g. a dialog.
  for (const focusable of [false, true]) {
    if (focusable) await app.evaluate(node => { node.tabIndex = -1; });
    const box = await popup.locator("code").evaluate(node => {
      const range = document.createRange();
      range.selectNodeContents(node);
      return range.getBoundingClientRect().toJSON();
    });
    await page.mouse.move(box.x + 1, box.y + box.height / 2);
    await page.mouse.down();
    await page.mouse.move(box.right - 1, box.y + box.height / 2, { steps: 5 });
    await page.mouse.up();
    assert.equal(await page.evaluate(() => getSelection().toString()), "Nat");
    await page.mouse.move(0, 0);
    await popup.waitFor({ state: "detached" });
    await first.click();
    await press("Enter");
    await app.locator(".var.token[aria-describedby]").waitFor();
    assert.equal(await first.getAttribute("aria-describedby"), await popup.getAttribute("id"));
    await page.mouse.move(0, 0);
  }
  await app.evaluate(node => node.removeAttribute("tabindex"));
  await press("ArrowRight");
  assert.equal(await focused.textContent(), "_");
  await press("End");
  await app.locator('.const.token[aria-describedby]').waitFor();
  assert.equal(await focused.getAttribute("role"), "button");
  assert.equal(await focused.getAttribute("aria-describedby"), await popup.getAttribute("id"));
  // Verify Chromium's accessible description, including the host's nested markup.
  const client = await page.context().newCDPSession(page);
  const { result } = await client.send("Runtime.evaluate", { expression: "document.activeElement" });
  const { nodes } = await client.send("Accessibility.getPartialAXTree", { objectId: result.objectId });
  assert.match(nodes[0].description.value, /Nat → Nat → Nat.*Addition of natural numbers\./s);
  await client.detach();
  await page.evaluate(() => window.castHovers.render("app", { variant: 1 }));
  await popup.waitFor({ state: "detached" });
  assert.equal(await focused.textContent(), "Nat.add", "editing the hover preserves focus");
  await app.locator("[aria-describedby]").waitFor({ state: "detached" });
  // Keep the same focused token while the edit removes and restores its action.
  await page.evaluate(() => window.castHovers.render("app", { variant: 2 }));
  await focused.and(app.locator(".var.token:not([role])")).waitFor();
  assert.equal(await focused.textContent(), "add", "a local name loses the button role");
  await page.evaluate(() => window.castHovers.render("app", { variant: 1 }));
  await focused.and(app.getByRole("button", { name: "Nat.add" })).waitFor();
  await press("Home");
  await press("End");
  await popup.filter({ hasText: "Addition, revised." }).waitFor();
  await page.evaluate(() => window.castHovers.render("app"));
  await popup.waitFor({ state: "detached" });
  await press("Tab");
  assert.equal(await app.locator("p :focus").textContent(), "theorem");
  await page.evaluate(() => {
    window.castHovers.render("app", { variant: 1 });
    return new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
  });
  assert.equal(await app.locator('[data-verso-kind="lean"] [role="tooltip"]').count(), 0,
    "undo after leaving the edited token must not resurrect its popup");
  await press("Shift+Tab");
  await popup.filter({ hasText: "Addition, revised." }).waitFor();
  await press("Shift+ArrowLeft");
  assert.equal(await focused.textContent(), "Nat.add", "modified arrows remain native");
  const claimed = await focused.evaluate(token => {
    const send = (options, prevented = false) => {
      const event = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true, ...options });
      if (prevented) event.preventDefault();
      return !token.dispatchEvent(event);
    };
    const modified = ["isComposing", "altKey", "ctrlKey", "metaKey", "shiftKey"]
      .map(flag => send({ [flag]: true }));
    send({}, true);
    return { modified, repeat: send({ key: " ", repeat: true }) };
  });
  assert.deepEqual(claimed, { modified: [false, false, false, false, false], repeat: true },
    "leave composition and shortcuts alone, claim repeated Space to prevent scrolling");
  assert.equal(await page.locator("body").getAttribute("data-actions"), null,
    "composition, shortcuts, prevented and repeated events do not activate a token");
  await page.keyboard.down("Enter");
  await page.keyboard.down("Enter");
  await page.keyboard.up("Enter");
  await press("Space");
  assert.equal(await page.locator("body").getAttribute("data-actions"), "2", "one action per press");
  assert.equal(await escapeClaimed(), true, "an open tooltip claims Escape on its token");
  await popup.waitFor({ state: "detached" });
  await app.locator("[aria-describedby]").waitFor({ state: "detached" });
  assert.equal(await focused.textContent(), "Nat.add", "Escape keeps focus");
  assert.equal(await escapeClaimed(), false, "a second Escape reaches the enclosing host");
  await press("ArrowLeft");
  assert.equal(await focused.textContent(), "by");
  assert.equal(await popup.count(), 0, "tokens without content have no tooltip");
  assert.equal(await escapeClaimed(), false, "a token without a tooltip leaves Escape to the host");
  await press("Home");
  await popup.waitFor();
  // A host control in a custom hover must keep its own activation.
  await popup.evaluate(node => {
    const button = node.appendChild(document.createElement("button"));
    button.textContent = "Details";
    button.onclick = () => { button.textContent = "Activated"; };
    button.focus();
  });
  await first.hover();
  await app.locator(".wildcard.token").first().hover();
  await page.mouse.move(0, 0);
  assert.equal(await popup.locator("button:focus").count(), 1, "pointer travel preserves control focus");
  await press("Enter");
  await popup.getByRole("button", { name: "Activated" }).waitFor();
  await popup.locator("button").evaluate(button =>
    button.addEventListener("keydown", event => event.preventDefault(), { once: true }));
  await press("Escape");
  assert.equal(await popup.locator("button:focus").count(), 1, "host controls can claim Escape");
  await press("Escape");
  await popup.waitFor({ state: "detached" });
  assert.equal(await focused.textContent(), "x", "closing a focused control returns to its token");
  await press("Enter");
  await popup.hover();
  await press("Tab");
  await popup.waitFor({ state: "detached" });
  assert.equal(await app.locator("p :focus").textContent(), "theorem");
  await press("Tab");
  await press("End");
  await app.locator(".exported .const.token").last().and(focused).waitFor();
  assert.equal(await stops.count(), 3, "moving through repeated export tokens preserves tab order");
  await press("Shift+Tab");
  assert.equal(await app.locator("p :focus").textContent(), "theorem");
  await press("Shift+Tab");
  await app.locator(".var.token[aria-describedby]").waitFor();
  // During a popup press Firefox can blur the token with no related target.
  // Canceling the press must restore normal blur dismissal.
  await popup.dispatchEvent("pointerdown", { pointerId: 72, pointerType: "mouse" });
  await first.dispatchEvent("focusout", { relatedTarget: null });
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  assert.equal(await popup.count(), 1, "a popup press protects a text selection");
  await popup.dispatchEvent("pointercancel", { pointerId: 72, pointerType: "mouse" });
  await page.evaluate(() => document.activeElement.blur());
  await popup.waitFor({ state: "detached" }); // no focusin follows a blur to the page
  await app.locator(".exported .const.token").first().hover();
  await popup.waitFor();
  await press("Escape");
  await popup.waitFor({ state: "detached" });
  // Mount inside interactive ancestors, followed by a normal sample to
  // ensure deferred entry effects have run before checking the exclusions.
  await page.evaluate(() => {
    for (const tag of ["a", "button", "div"]) {
      const wrapper = document.body.appendChild(document.createElement(tag));
      if (tag === "a") wrapper.href = "#";
      if (tag === "div") wrapper.contentEditable = "true";
      wrapper.className = "nested";
      wrapper.appendChild(document.createElement("span")).id = tag;
      window.castHovers.render(tag);
    }
    window.castHovers.render("after");
  });
  await page.locator('#after [tabindex="0"]').first().waitFor();
  assert.equal(await page.locator(".nested .hover-host").count(), 3);
  assert.equal(await page.locator('.nested [tabindex], .nested [role="button"]').count(), 0);
  assert.deepEqual(errors, [], `${name}: no keyboard errors`);
  await page.close();
  console.log(`Snippet keyboard on ${name}: tab order, navigation, description, actions and Escape PASS`);
}

async function checkHovers(name) {
  const page = await live.newPage({ viewport: { width: 900, height: 600 } });
  page.setDefaultTimeout(15_000);
  const errors = [];
  let testingFailure = false;
  page.on("pageerror", error => errors.push(error.message));
  page.on("console", message => {
    if (message.type() === "error" && !(testingFailure && /host hover failed|<HostHover>/.test(message.text())))
      errors.push(message.text());
  });
  await page.goto(new URL(`${name}.html`, url).href);
  await page.waitForFunction(() => window.castHoversReady);
  const app = page.locator("#app");
  const block = app.locator('[data-verso-kind="lean"]');
  await block.waitFor();
  const popover = page.locator("[data-verso-hover-popover]");
  const shown = () => page.waitForFunction(() => {
    const popover = document.querySelector("[data-verso-hover-popover]");
    return popover && getComputedStyle(popover).visibility === "visible";
  });

  // The constant sits past the pre's right edge: scroll it into view first.
  const constant = block.locator(".const.token");
  await constant.scrollIntoViewIfNeeded();
  await block.locator('[tabindex="0"]').waitFor();
  await block.evaluate(node => {
    window.tabWrites = 0;
    window.tabObserver = new MutationObserver(records => { window.tabWrites += records.length; });
    window.tabObserver.observe(node, { subtree: true, attributes: true, attributeFilter: ["tabindex"] });
  });
  await constant.hover();
  await popover.waitFor();
  assert.equal(await popover.count(), 1);
  assert.equal(await popover.locator("code").textContent(), "Nat → Nat → Nat");
  assert.equal(await popover.locator(".sep").count(), 1, "Verso's separator");
  assert.equal(await popover.locator(".docstring").textContent(), "Addition of natural numbers.");
  await shown();
  assert.equal(await page.evaluate(() => {
    window.tabObserver.disconnect();
    return window.tabWrites;
  }), 0, "opening a hover does not reset the group's tab order");
  const geometry = await page.evaluate(() => {
    const box = element => element.getBoundingClientRect().toJSON();
    const popover = document.querySelector("[data-verso-hover-popover]");
    const token = document.querySelector('#app [data-verso-kind="lean"] .const.token');
    const pre = document.querySelector('#app [data-verso-kind="lean"]');
    const p = box(popover);
    const hit = document.elementFromPoint(p.left + p.width / 2, p.bottom - 4);
    return { popover: p, token: box(token), pre: box(pre), hitInside: popover.contains(hit) };
  });
  assert.ok(Math.abs(geometry.popover.top - geometry.token.bottom) <= 1,
    `${name}: the popover hangs from its token (${geometry.popover.top} vs ${geometry.token.bottom})`);
  assert.ok(Math.abs(geometry.popover.left - geometry.token.left) <= 1, `${name}: the popover starts at its token`);
  assert.ok(geometry.popover.bottom > geometry.pre.bottom, "the popover extends past its pre");
  assert.ok(geometry.hitInside, "the scrolling pre does not clip the popover");

  // An edit that changes the token under an open hover, even keeping its
  // text, closes that hover; hovering again shows the new token in a new
  // host component, without the old one's state.
  await page.evaluate(() => { document.querySelector("[data-host-hover]").dataset.before = "true"; });
  await page.evaluate(() => window.castHovers.render("app", { variant: 1 }));
  await popover.waitFor({ state: "detached" });
  await page.mouse.move(0, 0);
  await constant.hover();
  await popover.waitFor();
  assert.equal(await popover.locator(".docstring").textContent(), "Addition, revised.");
  assert.equal(await popover.locator("[data-before]").count(), 0,
    `${name}: an edited token gets a new hover, not the old one's state`);
  await page.mouse.move(0, 0);
  await page.evaluate(() => window.castHovers.render("app", { variant: 0 }));
  await constant.hover();
  await popover.waitFor();

  // The pointer can travel from the token into the popover.
  await popover.hover();
  assert.equal(await popover.count(), 1, "the popover stays under the pointer");

  // Other code, or a token without a hover, closes it; leaving the code too.
  await block.locator(".keyword.token").hover();
  await popover.waitFor({ state: "detached" });
  await block.locator(".var.token").hover();
  await popover.waitFor();
  assert.equal(await popover.textContent(), "Nat");
  await page.mouse.move(0, 0);
  await popover.waitFor({ state: "detached" });

  // Inline code and exports hover the same way.
  await app.locator("p .const.token").hover();
  await popover.waitFor();
  assert.equal(await popover.locator("code").textContent(), "Nat → Nat → Nat");
  // An export repeats `Nat.add` through one token key: each occurrence
  // anchors its own hover, and only it is highlighted, once the hover shows.
  const occurrences = app.locator(".exported .const.token");
  assert.equal(await occurrences.count(), 2);
  for (const which of [0, 1, 0]) {
    await occurrences.nth(which).hover();
    await popover.waitFor();
    assert.equal(await popover.count(), 1, "one hover at a time");
    assert.equal(await popover.locator("[data-host-hover] code").textContent(), "Nat → Nat → Nat",
      "a host hover that uses hooks renders");
    await shown();
    const placed = await page.evaluate(which => {
      const tokens = [...document.querySelectorAll("#app .exported .const.token")];
      const hover = document.querySelector("[data-verso-hover-popover]").getBoundingClientRect();
      const lit = tokens.map(token => getComputedStyle(token).backgroundColor !== "rgba(0, 0, 0, 0)");
      return { left: hover.left, token: tokens[which].getBoundingClientRect().left, lit };
    }, which);
    assert.ok(Math.abs(placed.left - placed.token) <= 1, `${name}: occurrence ${which} anchors its hover (${placed.left} vs ${placed.token})`);
    assert.deepEqual(placed.lit, [which === 0, which === 1], `${name}: only the hovered occurrence is highlighted`);
  }

  // Another root on the page, with the same markup: a hover in one root
  // highlights nothing in the other.
  await page.evaluate(() => window.castHovers.render("second"));
  const second = page.locator("#second .exported .const.token");
  await second.first().waitFor();
  await occurrences.first().hover();
  await shown();
  assert.deepEqual(await page.evaluate(() => [...document.querySelectorAll("#second .hl.lean [data-verso-token-index]")]
    .filter(token => getComputedStyle(token).backgroundColor !== "rgba(0, 0, 0, 0)").length), 0,
    `${name}: a hover highlights only in its own root`);
  await second.first().hover();
  await shown();
  assert.equal(await page.locator("#second [data-verso-hover-popover]").count(), 1);
  assert.equal(await app.locator("[data-verso-hover-popover]").count(), 0);
  await page.mouse.move(0, 0);
  await page.evaluate(() => window.castHovers.unmount("second"));

  // Hidden, then shown again by React's Activity: hovers still open.
  if (await page.evaluate(() => window.castHovers.hasActivity)) {
    const frame = () => page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => setTimeout(resolve, 0))));
    const revealed = page.locator('#activity [data-verso-kind="lean"] .const.token').first();
    for (const mode of ["visible", "hidden", "visible"]) {
      await page.evaluate(mode => window.castHovers.activity(mode), mode);
      await revealed.waitFor({ state: mode === "hidden" ? "hidden" : "visible" });
      await frame();
    }
    await revealed.scrollIntoViewIfNeeded();
    await revealed.hover();
    await page.locator("#activity [data-verso-hover-popover]").waitFor({ timeout: 5_000 });
    await page.mouse.move(0, 0);
    await page.evaluate(() => window.castHovers.unmount("activity"));
  }

  // A token at the bottom of the viewport opens its hover above it.
  await page.evaluate(() => {
    window.scrollTo(0, 0);
    const token = document.querySelector("#app .exported .const.token");
    document.getElementById("app").style.marginTop =
      `${window.innerHeight - token.getBoundingClientRect().bottom - 2}px`;
  });
  // Point at it directly: a locator's hover would scroll it to the middle.
  const at = await occurrences.first().evaluate(token => {
    const box = token.getBoundingClientRect();
    return { x: box.left + box.width / 2, y: box.top + box.height / 2 };
  });
  await page.mouse.move(at.x, at.y);
  await shown();
  const bottom = await page.evaluate(() => ({
    popover: document.querySelector("[data-verso-hover-popover]").getBoundingClientRect().toJSON(),
    token: document.querySelector("#app .exported .const.token").getBoundingClientRect().toJSON(),
    height: window.innerHeight }));
  assert.ok(bottom.popover.top >= 0 && bottom.popover.bottom <= bottom.height,
    `${name}: the hover stays in the viewport (${bottom.popover.top}–${bottom.popover.bottom} of ${bottom.height})`);
  assert.ok(bottom.popover.bottom <= bottom.token.top + 1, `${name}: it opens above its token (${JSON.stringify(bottom)})`);
  await page.mouse.move(0, 0);
  await page.evaluate(() => { document.getElementById("app").style.marginTop = ""; });

  assert.equal(await occurrences.first().getAttribute("data-verso-token-action"), "true");
  assert.equal(await occurrences.first().evaluate(n => getComputedStyle(n).cursor), "pointer",
    "a token with an action shows a pointer");
  assert.equal(await app.locator(".exported .keyword.token").getAttribute("data-verso-token-action"), null);

  // A click reaches activate?, once; a double click, which selects, acts once.
  await occurrences.first().click();
  assert.equal(await page.locator("body").getAttribute("data-inspected"), "Nat.add");
  assert.equal(await page.locator("body").getAttribute("data-actions"), "1");
  await occurrences.first().dblclick();
  assert.equal(await page.locator("body").getAttribute("data-actions"), "2",
    `${name}: a double click acts once`);

  // In a short infoview a large scrollable hover must leave its anchor
  // clickable. Simulate a host rendering a nested code sample in the docs.
  await page.mouse.move(0, 0);
  await page.setViewportSize({ width: 420, height: 360 });
  await constant.evaluate(token => {
    document.getElementById("app").style.marginTop = "400px";
    token.scrollIntoView({ block: "center" });
  });
  await constant.hover();
  await shown();
  await popover.evaluate(el => {
    const nested = el.appendChild(document.createElement("code"));
    nested.className = "hl lean";
    const token = nested.appendChild(document.createElement("span"));
    token.dataset.versoTokenIndex = document.querySelector('#app [data-verso-kind="lean"] .const.token')
      .dataset.versoTokenIndex;
    token.textContent = "nested";
    el.append(" long docstring".repeat(200));
  });
  assert.equal(await popover.locator("[data-verso-token-index]").evaluate(el =>
    getComputedStyle(el).anchorName), "none", "an outer hover cannot mark nested code");
  const center = await constant.evaluate(el => {
    const box = el.getBoundingClientRect();
    const x = box.left + box.width / 2, y = box.top + box.height / 2;
    return { x, y, hit: document.elementFromPoint(x, y) === el };
  });
  assert.ok(center.hit, "a long hover does not cover its own token");
  await page.mouse.click(center.x, center.y);
  assert.equal(await page.locator("body").getAttribute("data-actions"), "3");
  await page.mouse.move(0, 0);
  await page.evaluate(() => { document.getElementById("app").style.marginTop = ""; });
  await page.setViewportSize({ width: 900, height: 600 });

  // Unmounted highlighters are released: mount, hover and unmount several
  // roots, then collect. A runtime may keep the last root's nodes alive.
  const cdp = await page.context().newCDPSession(page);
  for (let i = 0; i < 4; i++) {
    const id = `cycle-${i}`;
    await page.evaluate(id => window.castHovers.render(id), id);
    await page.locator(`#${id} .exported .const.token`).first().hover();
    await page.locator(`#${id} [data-verso-hover-popover]`).waitFor();
    await page.mouse.move(0, 0);
    await page.evaluate(id => window.castHovers.unmount(id), id);
  }
  await page.evaluate(() => new Promise(resolve => setTimeout(resolve, 50)));
  for (let i = 0; i < 3; i++) await cdp.send("HeapProfiler.collectGarbage");
  if (name === "preact") {
    // Unmount before Preact has a chance to run deferred effects. DOM weak
    // references alone miss cycles that keep only the VIR handles alive.
    assert.equal(await page.evaluate(() => window.castHovers.immediate()), 15);
    for (let i = 0; i < 8; i++) await cdp.send("HeapProfiler.collectGarbage");
    assert.equal(await page.evaluate(() => window.retainedHandlers()), 0,
      "same-task unmounts release their callbacks");
  }
  const retained = await page.evaluate(() => window.castHovers.retained());
  assert.ok(retained <= 3, `${name}: unmounted highlighters are collected (${retained} of 12 code elements retained)`);

  // A throwing host falls back at the token, without replacing the code.
  await page.evaluate(() => window.protectedHover.mount());
  const isolated = page.locator("#protected");
  const target = isolated.locator(".const.token");
  await target.evaluate(node => { window.originalToken = node; });
  testingFailure = true;
  await target.hover();
  await isolated.locator("[data-verso-hover-popover] .docstring").waitFor();
  testingFailure = false;
  assert.deepEqual(await page.evaluate(() => window.protectedHover.failures),
    [["host hover failed", "Token hover"]]);
  assert.equal(await target.evaluate(node => node === window.originalToken), true);
  await isolated.locator(".keyword.token").hover();
  await isolated.locator("[data-protected-hover]").filter({ hasText: "theorem" }).waitFor();
  // Keyboard inspection of the same host keeps its signal and state.
  await isolated.locator('[tabindex="0"]').waitFor();
  await page.evaluate(() => { window.savedSignal = window.protectedHover.signal; });
  await isolated.locator(".keyword.token").focus();
  await page.keyboard.press("Enter");
  await isolated.locator(".keyword.token[aria-describedby]").waitFor();
  assert.ok(await page.evaluate(() => window.savedSignal === window.protectedHover.signal &&
    !window.savedSignal.aborted));
  testingFailure = true;
  await page.keyboard.press("ArrowRight");
  await isolated.locator(".const.token[aria-describedby]").waitFor();
  const fallback = isolated.locator('[role="tooltip"]');
  await fallback.locator(".docstring").waitFor();
  assert.ok(await page.evaluate(() => window.savedSignal.aborted));
  const id = await target.getAttribute("aria-describedby");
  await target.hover();
  await page.mouse.move(0, 0);
  assert.equal(await fallback.getAttribute("id"), id);
  await page.keyboard.press("Escape");
  await fallback.waitFor({ state: "detached" });
  // Reopen by pointer and switch to keyboard on the same failed boundary.
  await target.hover();
  await fallback.locator(".docstring").waitFor();
  await page.keyboard.press("Enter");
  await isolated.locator(".const.token[aria-describedby]").waitFor();
  assert.equal(await target.getAttribute("aria-describedby"), await fallback.getAttribute("id"));
  assert.equal(await page.evaluate(() => window.protectedHover.failures.length), 3,
    "switching input on a failed token does not report it again");
  testingFailure = false;
  await page.keyboard.press("Escape");
  await fallback.waitFor({ state: "detached" });
  await page.evaluate(() => window.protectedHover.recover());
  await page.keyboard.press("Enter");
  await isolated.locator("[data-protected-hover]").filter({ hasText: "Nat.add" }).waitFor();
  await page.evaluate(() => window.castHovers.unmount("protected"));
  assert.ok(await page.evaluate(() => window.protectedHover.signal.aborted));

  // TokenHooks.renderContent? and activateAt?: nested spans still resolve to
  // the outer token for hovers, pointer clicks, double-clicks and keyboard activation.
  await page.evaluate(() => window.customTokens.mount());
  const custom = page.locator("#custom-tokens");
  const directNs = custom.locator(".direct-custom .bp_decl_namespace");
  const directToken = custom.locator(".direct-custom .const.token");
  await directNs.waitFor();
  assert.equal(await directToken.getAttribute("data-verso-token-action"), "true");
  assert.equal(await custom.locator(".direct-custom .keyword.token .bp_decl_namespace").count(), 0);
  // Hovering the nested namespace prefix opens the outer token's hover and highlights it.
  await directNs.hover();
  await custom.locator(".direct-custom [data-verso-hover-popover] .docstring")
    .filter({ hasText: "Qualified helper." }).waitFor();
  // Clicking the nested namespace prefix passes the outer token element to activateAt?.
  await directNs.click();
  const body = page.locator("body");
  assert.equal(await body.getAttribute("data-activated-name"), "Mathlib.Algebra.foo");
  assert.equal(await body.getAttribute("data-activated-index"), "1");
  assert.equal(await body.getAttribute("data-activated-token"), "true");
  assert.equal(await body.getAttribute("data-activated-class"), "const token");
  assert.equal(await body.getAttribute("data-activated-count"), "1");
  assert.equal(await body.getAttribute("data-shadowed-activate"), null,
    `${name}: activateAt? takes precedence over activate?`);
  // Double-clicking a nested span still activates only once.
  await directNs.dblclick();
  assert.equal(await body.getAttribute("data-activated-count"), "2",
    `${name}: double-clicking nested token content acts once`);
  // Dismiss the direct-custom hover before interacting with the codeExport line below it.
  await page.mouse.move(0, 0);
  await custom.locator(".direct-custom [data-verso-hover-popover]").waitFor({ state: "detached" });
  // Clicking the codeExport copy exercises the export rendering path identically.
  await custom.locator(".exported-custom .bp_decl_namespace").click();
  assert.equal(await body.getAttribute("data-activated-index"), "1");
  assert.equal(await body.getAttribute("data-activated-class"), "const token");
  assert.equal(await body.getAttribute("data-activated-count"), "3");
  await page.mouse.move(0, 0);
  // Keyboard activation (Enter & Space) passes the exact outer token DOM element.
  await custom.locator(".direct-custom [tabindex='0']").waitFor();
  await custom.locator(".direct-custom .keyword.token").focus();
  await page.keyboard.press("ArrowRight");
  assert.equal(await directToken.getAttribute("role"), "button");
  await page.keyboard.press("Enter");
  assert.equal(await body.getAttribute("data-activated-index"), "1");
  assert.equal(await body.getAttribute("data-activated-token"), "true");
  assert.equal(await body.getAttribute("data-activated-count"), "4");
  await page.keyboard.press(" ");
  assert.equal(await body.getAttribute("data-activated-count"), "5");
  await page.evaluate(() => window.castHovers.unmount("custom-tokens"));

  assert.deepEqual(errors, [], `${name}: no errors`);
  await page.close();
  console.log(`Snippet hovers on ${name}: delayed popover at its token, unclipped, in the viewport, edited tokens, pointer travel, inline, repeated export tokens, separate roots, host hooks, single activation and release PASS`);
}
