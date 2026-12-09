import assert from "node:assert/strict";
import { renderToStaticMarkup } from "react-dom/server";
import katex from "katex";
import { chromium } from "playwright";
import { createMathComponent } from "verso-cast/katex";
import { openTestRuntime } from "./runtime.mjs";

const { runtime } = await openTestRuntime("+VersoCastTests.SnippetCapabilities:vir");
let docHtml, bareHtml, blocksHtml, inlinesHtml;
try {
  docHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderDocument", false, ""));
  bareHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderDocument", true, "p1-"));
  blocksHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderBlocks", true, "pop-2-"));
  inlinesHtml = renderToStaticMarkup(runtime.call("VersoCastTests.SnippetCapabilities.renderInlines", "inl-3-"));

  // C1: chrome (.document vs .bare), renderBlocks, renderInlines, idPrefix.
  assert.match(docHtml, /<article[^>]*class="vir-verso-document"/);
  assert.match(bareHtml, /<article[^>]*class="vir-verso-bare"/);
  assert.match(blocksHtml, /<div[^>]*class="vir-verso-bare"/, "renderBlocks wraps in bare div without synthetic article");
  assert.doesNotMatch(blocksHtml, /<article|<section/, "renderBlocks emits no Part wrapper");
  assert.match(inlinesHtml, /<span[^>]*class="vir-verso-inline"/, "renderInlines renders phrasing content");

  assert.match(bareHtml, /href="#p1-sec-1"/, "idPrefix scopes same-container #fragment hrefs");
  assert.match(bareHtml, /id="p1-fn-n1"/, "idPrefix scopes footnote ids");
  assert.match(bareHtml, /href="https:\/\/lean-lang\.org\/"/, "idPrefix leaves external links untouched");
  assert.match(blocksHtml, /href="#pop-2-sec-1"/);
  assert.match(blocksHtml, /id="pop-2-fn-n1"/);
  assert.match(inlinesHtml, /href="#inl-3-ref"/);
  assert.match(inlinesHtml, /id="inl-3-fn-f0"/);

  // C4: renderLink? intercepts matching destinations while falling back cleanly for others.
  assert.match(docHtml, /<button[^>]*data-custom-link="Nat\.add"[^>]*>custom decl<\/button>/);
  assert.match(inlinesHtml, /<button[^>]*data-custom-link="Nat\.zero"[^>]*>decl<\/button>/);

  // C4: renderMath with preludeId? passes data-verso-math-prelude to createMathComponent({ preludeFor }).
  const MathFormula = createMathComponent(katex, {
    preludeFor: id => id === "default" ? String.raw`\newcommand{\NN}{\mathbb{N}}` : "",
  });
  const mathHtml = renderToStaticMarkup(
    runtime.call("VersoCastTests.SnippetCapabilities.renderMathPrelude", MathFormula, "default"));
  assert.match(mathHtml, /data-verso-math-prelude="default"/);
  assert.match(mathHtml, /class="katex"/);
  assert.match(mathHtml, /mathbb/, "preludeId macro expands in renderMath");
  assert.doesNotMatch(mathHtml, /#cc0000|katex-error/);

  // C3: zero inline style props on standard elements / tokens and zero color-scheme forcing.
  assert.doesNotMatch(docHtml, /color-scheme/i, "Cast stylesheet and markup never force color-scheme");
  assert.doesNotMatch(docHtml, /<article[^>]*style=/, "document root uses stylesheet, not inline style");
  assert.doesNotMatch(docHtml, /<span[^>]*data-verso-token="true"[^>]*style=/, "tokens have zero inline style");
  assert.match(docHtml, /<code[^>]*class="hl lean"/, "highlighted code emits .hl.lean");
  assert.match(docHtml, /class="token keyword"[^>]*data-verso-token="true"[^>]*data-verso-token-kind="keyword"/);
  assert.match(docHtml, /class="token const"[^>]*data-verso-token="true"[^>]*data-verso-token-kind="const"/);
  assert.match(docHtml, /class="token literal string"[^>]*data-verso-token="true"[^>]*data-verso-token-kind="str"/);
  assert.match(docHtml, /class="token comment line"[^>]*data-verso-token="true"[^>]*data-verso-token-kind="lineComment"/);
} finally {
  runtime.dispose();
}
console.log("Snippet C1/C3/C4 SSR: chrome, renderBlocks, renderInlines, idPrefix, renderLink?, preludeFor and token hooks PASS");

// Chromium checks: color-scheme inheritance (light host stays light under OS dark mode!),
// bare chrome has no card border/padding, and single-class / --verso-* overrides beat :where(...).
const browser = await chromium.launch();
try {
  const page = await browser.newPage();
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><style>
    .light-host { color-scheme: light; }
    .adaptive-host { color-scheme: light dark; }
    .verso-override { --verso-token-keyword: rgb(40, 50, 60); }
    .class-override .token.keyword { color: rgb(10, 20, 30); }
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

  const versoColor = await page.locator('#verso-var [data-verso-token-kind="keyword"]').first()
    .evaluate(n => getComputedStyle(n).color);
  assert.equal(versoColor, "rgb(40, 50, 60)", "--verso-token-keyword on ancestor overrides token color");

  const classColor = await page.locator('#class-win .token.keyword').first()
    .evaluate(n => getComputedStyle(n).color);
  assert.equal(classColor, "rgb(10, 20, 30)", "single class selector overrides zero-specificity :where() without !important");

  const vscodeColor = await page.locator('#vscode-var [data-verso-token-kind="keyword"]').first()
    .evaluate(n => getComputedStyle(n).color);
  assert.equal(vscodeColor, "rgb(70, 80, 90)", "--vscode-* fallback still overrides token color");

  console.log("Snippet C1/C3/C4 Chromium: color-scheme inheritance, bare chrome, --verso-* and single-class override PASS");
} finally {
  await browser.close();
}
