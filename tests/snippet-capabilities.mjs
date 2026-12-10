import assert from "node:assert/strict";
import { renderToStaticMarkup } from "react-dom/server";
import { resolve } from "node:path";
import { chromium } from "playwright";
import { openTestRuntime, root } from "./runtime.mjs";
import { stageBrowserDemo, serveDemo } from "../tools/demo.mjs";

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
  assert.doesNotMatch(docHtml, /color-scheme/i, "Cast never forces color-scheme");
  assert.doesNotMatch(docHtml, /<article[^>]*style=/, "document root uses the stylesheet");
  assert.doesNotMatch(docHtml, /<span[^>]*data-verso-token="true"[^>]*style=/, "tokens carry no inline style");
  assert.match(docHtml, /<code class="hl lean" data-verso-code="--verso-hover-[A-Za-z0-9]+"/,
    "highlighted code is wrapped in .hl.lean, scoped for its hovers");
  // Tokens carry their index in the hover table; no hover is open before a pointer.
  assert.match(docHtml, /<span class="keyword token" data-verso-token="true" data-verso-token-index="0">theorem<\/span>/);
  assert.match(docHtml, /<span class="const token" data-verso-token="true" data-binding="const-Nat\.add" data-verso-token-index="1">Nat\.add<\/span>/);
  assert.match(docHtml, /<span class="literal string token" data-verso-token="true" data-verso-token-index="2">&quot;ok&quot;<\/span>/);
  assert.match(docHtml, /<span class="comment line token" data-verso-token="true" data-verso-token-index="3">-- note<\/span>/);
  assert.doesNotMatch(docHtml, /<span[^>]*data-verso-hover-popover|anchor-name: --verso-hover-/, "SSR renders no open hover");
  assert.doesNotMatch(docHtml, /data-verso-hover=/, "Verso's own hover attribute keeps its meaning");
  const staticHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderStatic"));
  assert.match(staticHtml, /<code class="hl lean"><span class="keyword token" data-verso-token="true">theorem<\/span>/,
    "hooks := none draws static code");
  assert.doesNotMatch(staticHtml, /<code[^>]*data-verso-code|<span[^>]*data-verso-token-index/);

  // renderExport draws the dedup tables directly, with the same token markup.
  const constant = '<span class="const token" data-verso-token="true" data-binding="const-Nat.add">Nat.add</span>';
  assert.equal(exported("shared"),
    `<code class="hl lean"><span class="keyword token" data-verso-token="true">theorem</span> ${constant} ${constant}</code>`);
  assert.equal(exported("cycle"), "<span>none</span>", "a cyclic table is rejected, not recursed forever");
  assert.equal(exported("missing"), "<span>none</span>", "a missing key is rejected");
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

// Chromium, live React: hovers open on a resting pointer, at their token,
// outside the scrolling pre; other code closes them; clicks reach the hook.
const directory = resolve(root, "_out/snippet-hovers");
await stageBrowserDemo("VersoCastTests.SnippetCapabilities", directory, "tests/browser/snippet-hovers.mjs");
const { server, url } = await serveDemo(directory);
const live = await chromium.launch();
try {
  const page = await live.newPage();
  page.setDefaultTimeout(15_000);
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("console", message => { if (message.type() === "error") errors.push(message.text()); });
  await page.goto(url);
  const block = page.locator('#hover-host [data-verso-kind="lean"]');
  await block.waitFor();
  const popover = page.locator("[data-verso-hover-popover]");

  // The constant sits past the pre's right edge: scroll it into view first.
  const constant = block.locator(".const.token");
  await constant.scrollIntoViewIfNeeded();
  await constant.hover();
  await popover.waitFor();
  assert.equal(await popover.count(), 1);
  assert.equal(await popover.locator("code").textContent(), "Nat → Nat → Nat");
  assert.equal(await popover.locator(".sep").count(), 1, "Verso's separator");
  assert.equal(await popover.locator(".docstring").textContent(), "Addition of natural numbers.");
  await page.waitForFunction(() =>
    getComputedStyle(document.querySelector("[data-verso-hover-popover]")).visibility === "visible");
  const geometry = await page.evaluate(() => {
    const box = element => element.getBoundingClientRect().toJSON();
    const popover = document.querySelector("[data-verso-hover-popover]");
    const token = document.querySelector('#hover-host [data-verso-kind="lean"] .const.token');
    const pre = document.querySelector('#hover-host [data-verso-kind="lean"]');
    const p = box(popover);
    const hit = document.elementFromPoint(p.left + p.width / 2, p.bottom - 4);
    return { popover: p, token: box(token), pre: box(pre), hitInside: popover.contains(hit) };
  });
  assert.ok(Math.abs(geometry.popover.top - geometry.token.bottom) <= 1,
    `the popover hangs from its token (${geometry.popover.top} vs ${geometry.token.bottom})`);
  assert.ok(Math.abs(geometry.popover.left - geometry.token.left) <= 1, "the popover starts at its token");
  assert.ok(geometry.popover.bottom > geometry.pre.bottom, "the popover extends past its pre");
  assert.ok(geometry.hitInside, "the scrolling pre does not clip the popover");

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
  await page.locator("#hover-host p .const.token").hover();
  await popover.waitFor();
  assert.equal(await popover.locator("code").textContent(), "Nat → Nat → Nat");
  // An export repeats `Nat.add` through one token key: each occurrence
  // anchors its own hover, and only it is highlighted.
  const occurrences = page.locator("#exported .const.token");
  assert.equal(await occurrences.count(), 2);
  for (const which of [0, 1, 0]) {
    await occurrences.nth(which).hover();
    await popover.waitFor();
    assert.equal(await popover.count(), 1, "one hover at a time");
    assert.equal(await popover.locator("[data-host-hover] code").textContent(), "Nat → Nat → Nat",
      "a host hover that uses hooks renders");
    const placed = await page.evaluate(which => {
      const tokens = [...document.querySelectorAll("#exported .const.token")];
      const hover = document.querySelector("[data-verso-hover-popover]").getBoundingClientRect();
      const lit = tokens.map(token => getComputedStyle(token).backgroundColor !== "rgba(0, 0, 0, 0)");
      return { left: hover.left, token: tokens[which].getBoundingClientRect().left, lit };
    }, which);
    assert.ok(Math.abs(placed.left - placed.token) <= 1, `occurrence ${which} anchors its hover (${placed.left} vs ${placed.token})`);
    assert.deepEqual(placed.lit, [which === 0, which === 1], "only the hovered occurrence is highlighted");
  }
  assert.equal(await occurrences.first().getAttribute("data-verso-token-action"), "true");
  assert.equal(await occurrences.first().evaluate(n => getComputedStyle(n).cursor), "pointer",
    "a token with an action shows a pointer");
  assert.equal(await page.locator("#exported .keyword.token").getAttribute("data-verso-token-action"), null);

  // A click reaches Hooks.activate?.
  await page.locator("#exported .const.token").first().click();
  assert.equal(await page.locator("body").getAttribute("data-inspected"), "Nat.add");
  assert.deepEqual(errors, []);
  console.log("Snippet hovers: delayed popover at its token, unclipped, pointer travel, inline, repeated export tokens, host hooks and activate PASS");
} finally {
  try { await live.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}
