import assert from "node:assert/strict";
import { renderToStaticMarkup } from "react-dom/server";
import { chromium } from "playwright";
import { openTestRuntime } from "./runtime.mjs";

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
  assert.match(docHtml, /<code[^>]*class="hl lean"/, "highlighted code is wrapped in .hl.lean");
  assert.match(docHtml, /<span class="keyword token" data-verso-token="true">theorem<\/span>/);
  assert.match(docHtml, /<span class="const token" data-verso-token="true" data-binding="const-Nat\.add">Nat\.add<\/span>/);
  assert.match(docHtml, /<span class="literal string token" data-verso-token="true">&quot;ok&quot;<\/span>/);
  assert.match(docHtml, /<span class="comment line token" data-verso-token="true">-- note<\/span>/);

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
