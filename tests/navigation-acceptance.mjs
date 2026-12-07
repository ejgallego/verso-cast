import assert from "node:assert/strict";
import { resolve } from "node:path";
import { Children, isValidElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { chromium } from "playwright";
import { openTestRuntime, root } from "./runtime.mjs";
import { stageBrowserDemo, serveDemo } from "../tools/demo.mjs";

const b = index => `part-root-block-${index}`;
const fragmentChildren = [`${b(1)}-block-1-block-0`, `${b(1)}-block-1-block-1`, `${b(1)}-block-2`];
const term = `${b(4)}-item-0-term`;
const description = `${b(4)}-item-0-description`;
const cases = [
  ["part-root-heading", [["H1", "part-root-heading"]]],
  [b(0), [["P", b(0)]]],
  [b(1), fragmentChildren.map(path => ["P", path])],
  [`${b(1)}-block-1`, fragmentChildren.slice(0, 2).map(path => ["P", path])],
  ...fragmentChildren.map(path => [path, [["P", path]]]),
  [b(2), [["UL", b(2)]]],
  [`${b(2)}-item-0`, [["LI", `${b(2)}-item-0`]]],
  [`${b(2)}-item-0-block-0`, [["P", `${b(2)}-item-0-block-0`]]],
  [`${b(2)}-item-0-block-1-item-0`, [["LI", `${b(2)}-item-0-block-1-item-0`]]],
  [`${b(2)}-item-0-block-1-item-0-block-0`, [["P", `${b(2)}-item-0-block-1-item-0-block-0`]]],
  [`${b(3)}-item-0`, [["LI", `${b(3)}-item-0`]]],
  [`${b(4)}-item-0`, [["DT", term], ["DD", description]]],
  [term, [["DT", term]]],
  [description, [["DD", description]]],
  [`${description}-block-0`, [["P", `${description}-block-0`]]],
  [b(5), [["BLOCKQUOTE", b(5)]]],
  [`${b(5)}-block-0`, [["P", `${b(5)}-block-0`]]],
  [b(6), [["ASIDE", b(6)]]],
  [`${b(6)}-block-0`, [["P", `${b(6)}-block-0`]]],
  [b(7), [["DIV", b(7)]]],
  [`${b(7)}-block-0`, [["P", `${b(7)}-block-0`]]],
  ["part-root-part-0-heading", [["H2", "part-root-part-0-heading"]]],
  ...[9, 10, 11].map(index => [b(index), [["OL", b(index)]]]),
  [`${b(1)}-block-0`, []], // Empty fragment.
  [`${b(1)}-block-3`, []], // Hidden extension inside a focused fragment.
  [b(8), []],
  [`${b(8)}-block-0`, []],
  ["not-a-path", []],
  ["", []], // Clear focus without losing the independent change marker.
];
const changed = fragmentChildren[0];
const signature = nodes => nodes.map(({ tag, path, key }) => [tag, path, key]);
function collect(node, nodes = []) {
  if (!isValidElement(node)) return nodes;
  const path = node.props["data-verso-block"] ?? node.props["data-verso-list-item"];
  if (path) nodes.push({ tag: node.type.toUpperCase(), path, key: node.key,
    start: node.props.start,
    focused: node.props["data-verso-focus"] === "cursor",
    changed: node.props["data-verso-change"] === "changed", classes: node.props.className });
  Children.forEach(node.props.children, child => collect(child, nodes));
  return nodes;
}
const { runtime } = await openTestRuntime("+VersoCastTests.Navigation:vir");
try {
  const render = path => runtime.call("VersoCastTests.Navigation.render", path);
  const initial = collect(render(""));
  assert.deepEqual(initial.filter(node => node.tag === "OL").map(node => node.start),
    ["2", "7", "-2", "0", "4"], "SSR preserves signed ordered-list starts");
  assert.match(renderToStaticMarkup(render("")), /start="-2"/);
  assert.deepEqual(initial.filter(node => /^H\d$/.test(node.tag)).map(node => node.tag),
    ["H1", "H2", "H3", "H4", "H5", "H6", "H6", "H6"], "custom heading levels clamp at h6");
  assert.match(renderToStaticMarkup(render("")), /id="nav-leaf"/);
  assert.equal(renderToStaticMarkup(render("")).match(/<style\b/g)?.length, 1,
    "SSR emits the shared stylesheet once, outside the document element");
  for (const [path, expected] of cases) {
    const nodes = collect(render(path));
    assert.deepEqual(nodes.filter(node => node.focused).map(node => [node.tag, node.path]).sort(),
      [...expected].sort(), `SSR focus ${path}`);
    assert.deepEqual(signature(nodes), signature(initial), "focus never changes content keys or addresses");
    assert.deepEqual(nodes.filter(node => node.changed).map(node => node.path), [changed]);
    for (const node of nodes) assert.equal(node.classes.includes("vir-verso-block-focused"), node.focused);
  }
  assert.doesNotMatch(renderToStaticMarkup(render(b(8))), /HIDDEN/);
  const decorated = path => runtime.call("VersoCastTests.Navigation.renderDecorated", path);
  const roots = collect(decorated(""));
  const visible = roots.filter(node => node.classes.includes("decorated"));
  assert.deepEqual(visible.map(node => node.tag), ["P", "P", "BLOCKQUOTE"]);
  assert.equal(visible[1].classes.match(/decorated/g).length, 2, "nested transparent decorators compose");
  assert.ok(roots.every(node => node.path !== "not-a-path" && node.key !== "not-a-key"));
  const focusedRoots = collect(decorated(b(0)));
  assert.deepEqual(signature(focusedRoots), signature(roots), "root decoration preserves identities under focus");
  assert.deepEqual(focusedRoots.filter(node => node.focused).map(node => node.path), visible.map(node => node.path));
  assert.doesNotMatch(renderToStaticMarkup(decorated(b(0))), /HIDDEN/);
  console.log(`Navigation SSR: ${cases.length} focus cases, stable keys, independent change markers and clamped custom headings PASS`);
} finally { runtime.dispose(); }

const directory = resolve(root, "_out/navigation");
await stageBrowserDemo("+VersoCastTests.Navigation:vir", directory, "tests/browser/navigation.mjs");
const { server, url } = await serveDemo(directory);
let browser;
try {
  browser = await chromium.launch();
  const page = await browser.newPage();
  page.setDefaultTimeout(15_000);
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("console", message => { if (message.type() === "error") errors.push(message.text()); });
  await page.goto(url);
  await page.locator("#app article").waitFor();
  assert.deepEqual(await page.locator("#app ol").evaluateAll(nodes =>
    nodes.map(node => [node.getAttribute("start"), node.start])),
    [["2", 2], ["7", 7], ["-2", -2], ["0", 0], ["4", 4]],
    "Chromium receives the authored start, including negative and zero values");
  await page.evaluate(() => { window.retainedNavigation = [...document.querySelectorAll(
    "#app [data-verso-block], #app [data-verso-list-item]")]; });
  for (const [path, expected] of cases) {
    await page.evaluate(path => window.castNavigation.update(path), path);
    await page.waitForFunction(expected => {
      const actual = [...document.querySelectorAll('#app [data-verso-focus="cursor"]')].map(node =>
        [node.tagName, node.dataset.versoBlock ?? node.dataset.versoListItem]);
      return JSON.stringify(actual.sort()) === JSON.stringify([...expected].sort());
    }, expected);
    const actual = await page.locator('#app [data-verso-focus="cursor"]').evaluateAll(nodes => nodes.map(node =>
      [node.tagName, node.dataset.versoBlock ?? node.dataset.versoListItem]));
    assert.deepEqual(actual.sort(), [...expected].sort(), `Chromium focus ${path}`);
    assert.equal(await page.evaluate(() => {
      const current = [...document.querySelectorAll("#app [data-verso-block], #app [data-verso-list-item]")];
      return current.length === window.retainedNavigation.length &&
        current.every((node, index) => node === window.retainedNavigation[index]);
    }), true, "focus changes preserve every addressed DOM node");
    assert.deepEqual(await page.locator('#app [data-verso-change="changed"]').evaluateAll(nodes =>
      nodes.map(node => node.dataset.versoBlock)), [changed]);
  }
  // Presentation supplied by the shared stylesheet and per-level styles.
  const focusedPath = b(0);
  await page.evaluate(path => window.castNavigation.update(path), focusedPath);
  await page.locator(`#app [data-verso-block="${focusedPath}"][data-verso-focus="cursor"]`).waitFor();
  const presentation = await page.evaluate(path => {
    const app = document.getElementById("app");
    const style = node => getComputedStyle(node);
    const [first, second] = app.querySelector('[data-verso-list-item="part-root-block-2-item-0"]').children;
    return {
      sheets: document.querySelectorAll("style[data-precedence]").length,
      sheetInsideDocument: !!app.querySelector("article style"),
      listItemGap: second.getBoundingClientRect().top - first.getBoundingClientRect().bottom,
      gridGap: app.querySelector(`[data-verso-block="part-root-block-1-block-1-block-0"]`).getBoundingClientRect().top -
        app.querySelector(`[data-verso-block="${path}"]`).getBoundingClientRect().bottom,
      headingSizes: [...app.querySelectorAll("h1,h2,h3,h4,h5,h6")].map(node => parseFloat(style(node).fontSize)),
      focusOutline: style(app.querySelector('[data-verso-focus="cursor"]')).outlineStyle,
      changeMarker: style(app.querySelector('[data-verso-change="changed"]')).boxShadow,
    };
  }, focusedPath);
  assert.equal(presentation.sheets, 1, "one hoisted stylesheet for the page");
  assert.equal(presentation.sheetInsideDocument, false, "React 19 hoists the stylesheet out of the document");
  assert.ok(presentation.listItemGap > 0, `blocks inside a list item are spaced (${presentation.listItemGap}px)`);
  assert.ok(presentation.gridGap > 0 && presentation.gridGap < 16, `grid gaps are not doubled (${presentation.gridGap}px)`);
  const sizes = presentation.headingSizes;
  assert.equal(sizes.length, 8);
  for (let level = 1; level < 6; level++) assert.ok(sizes[level] < sizes[level - 1], `h${level + 1} is smaller than h${level}`);
  assert.deepEqual(sizes.slice(5), [sizes[5], sizes[5], sizes[5]], "levels past h6 reuse the h6 style");
  assert.equal(presentation.focusOutline, "solid", "the focused block is visibly marked");
  assert.notEqual(presentation.changeMarker, "none", "the changed block is visibly marked");
  const background = async () => page.locator("#app article").evaluate(node => getComputedStyle(node).backgroundColor);
  const luminance = color => color.match(/\d+/g).slice(0, 3).map(Number).reduce((sum, value) => sum + value, 0);
  assert.ok(luminance(await background()) > 600, "light scheme keeps a light surface");
  await page.emulateMedia({ colorScheme: "dark" });
  assert.ok(luminance(await background()) < 150, "dark scheme fallbacks follow the user's preference");
  await page.emulateMedia({ colorScheme: "light" });
  await page.evaluate(() => window.castNavigation.dispose());
  assert.equal(await page.locator("#app").textContent(), "");
  assert.deepEqual(errors, []);
  console.log(`Navigation Chromium: ${cases.length} focus cases, marker clearing, DOM retention, presentation and disposal PASS`);
} finally {
  try { await browser?.close(); }
  finally { await new Promise(resolve => server.close(resolve)); }
}
