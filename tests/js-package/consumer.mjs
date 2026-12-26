import assert from "node:assert/strict";
import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import katex from "katex";
import { createMathComponent } from "verso-cast/katex";
import { Preview, PreviewContent, PreviewPanel, PreviewTiming, createPreviewDocument } from "verso-cast/preview";
import * as React from "react";
import { createBoundary } from "verso-cast/boundary";

const owner = createPreviewDocument("file:///Page.lean");
let selected;
const disconnect = owner.connect({}, ({ selection }) => { selected = selection; });
assert.equal(selected.uri, "file:///Page.lean");
disconnect();
assert.ok(selected.signal.aborted);
for (const component of [Preview, PreviewContent, PreviewPanel, PreviewTiming])
  assert.equal(typeof component, "function");
assert.equal(renderToStaticMarkup(createElement(PreviewContent, { state: { lastGood: null } })), "");
assert.throws(() => renderToStaticMarkup(createElement(PreviewPanel, { state: { lastGood: null } })),
  /Rebuild the Lean widget and JS bundle together/);

const MathFormula = createMathComponent(katex);
const html = renderToStaticMarkup(createElement(MathFormula, {
  source: String.raw`\frac{a}{b}`, id: "external-formula", "data-verso-math-mode": "display",
}));
assert.match(html, /id="external-formula"/);
assert.match(html, /class="katex-display"/);
assert.match(html, /<math\b/);
assert.doesNotMatch(html, /katex-error/);
const { Boundary, useBoundarySignal } = createBoundary(React);
assert.equal(typeof useBoundarySignal, "function");
assert.equal(renderToStaticMarkup(createElement(Boundary, { resetKey: "a",
  staticFallback: createElement("i", null, "static") }, createElement("b"))), "<i>static</i>");
assert.throws(() => import.meta.resolve("verso-cast/js/katex.mjs"),
  { code: "ERR_PACKAGE_PATH_NOT_EXPORTED" });
