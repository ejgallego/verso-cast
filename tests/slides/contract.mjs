import assert from "node:assert/strict";
import { Children, isValidElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";

function roots(node, result = []) {
  if (!isValidElement(node)) return result;
  if (node.props["data-verso-block"]) result.push(node);
  Children.forEach(node.props.children, child => roots(child, result));
  return result;
}

export function checkSlidesContract(runtime) {
  const render = (kind, field = "title") => runtime.call("CastSlides.Contract.render", kind, field);
  const visits = (kind, field = "title") => runtime.call("CastSlides.Contract.visits", kind, field);
  const rejected = ["style", "onClick", "onclick", "key", "ref", "children",
    "dangerouslySetInnerHTML", "__proto__", "data-verso-block", "data-verso-focus",
    "data-", "data-invalid space", "aria-unknown", "tabindex"];
  for (const kind of ["attr", "wrap", "styled"]) {
    for (const field of rejected) {
      const html = renderToStaticMarkup(render(kind, field));
      assert.match(html, new RegExp(`data-verso-extension="Slides.${kind}"`), `${kind}/${field}: identifiable fallback`);
      assert.match(html, /&lt;payload&gt;/, "unsupported attributes keep escaped children");
      assert.doesNotMatch(html, /retained/, "decline atomically, not a partial attribute application");
      assert.equal(visits(kind, field), kind === "styled" ? 0n : 1n, "fallback consumes children once");
    }
    const valid = renderToStaticMarkup(render(kind));
    assert.match(valid, /title="value"/);
    assert.match(valid, /class="[^"]*retained/);
    assert.doesNotMatch(valid, /extension:|data-verso-extension=/);
  }
  const nested = roots(render("nested"));
  assert.equal(visits("nested"), 2n);
  assert.equal(nested.length, 3, "heading plus two visible code roots; no discarded wrappers");
  for (const node of nested.slice(1)) {
    assert.equal(node.props.title, "outer title", "outer attributes apply last");
    assert.equal(node.props["data-probe"], "ok");
    assert.equal(node.props["data-verso-focus"], "cursor");
    assert.ok(node.key && node.key !== "value");
  }
  assert.match(nested[2].props.className, /inner outer$/);
  assert.doesNotMatch(nested[1].props.className, /inner/);
  for (const kind of ["zero-columns", "incomplete-row", "row-headers", "cell-gap"]) {
    assert.match(renderToStaticMarkup(render(kind)), /Slides.table/);
    assert.equal(visits(kind), 1n, "declined tables do not consume a cell before fallback");
  }
  assert.match(renderToStaticMarkup(render("table")), /<tbody>/);
  assert.equal(visits("table"), 1n, "valid table consumes each cell once");
  for (const mapped of [false, true]) {
    const imageTree = runtime.call("CastSlides.Contract.renderImages", mapped);
    const images = [];
    const collect = node => {
      if (!isValidElement(node)) return;
      if (node.type === "img") images.push(node);
      Children.forEach(node.props.children, collect);
    };
    collect(imageTree);
    assert.equal(images.length, mapped ? 2 : 1);
    assert.equal(images[0].props.src, "https://example.invalid/remote.svg");
    assert.equal(images[0].props.alt, "Remote <image>");
    assert.equal(images[0].props.style.width, "10px");
    assert.equal(images[0].props.style.height, "12px");
    if (mapped) {
      assert.equal(images[1].props.src, "published/known.svg");
      assert.equal(images[1].props.style.width, "80px");
      assert.equal(images[1].props.style.height, undefined, "dimensions do not leak between images");
      assert.notEqual(images[0].props.style, images[1].props.style);
    }
    const html = renderToStaticMarkup(imageTree);
    assert.match(html, /Slides.image/);
    assert.match(html, /Unresolved children/);
    assert.match(html, /Empty URL children/);
    assert.match(html, /Remote &lt;image&gt;/);
  }
  const renderCode = (source, block, simple = false) => runtime.call("CastSlides.Contract.renderCode", source, block, simple);
  for (const block of [false, true]) {
    const tree = renderCode("", block);
    const html = renderToStaticMarkup(tree);
    assert.match(html, /fragment fade-up/);
    assert.match(html, /data-fragment-index="7"/);
    assert.match(html, /data-slide-code-block="true"/);
    assert.match(html, /fragment slide-click-only/);
    assert.match(html, /data-fragment-index="9"/);
    assert.match(html, /data-tactic-range="4-12"/);
    assert.match(html, /has-info warning/);
    assert.match(html, /command-output error/);
    assert.match(html, /verso-message information/);
    assert.match(html, /&lt;failure&gt;/);
    assert.doesNotMatch(html, /HIDDEN HOVER|FALLBACK SOURCE|extension:|data-verso-extension=/);
    if (block) {
      assert.match(html, /data-slide-panel-requested="true"/);
      assert.match(html, /r-stretch/);
    }
    // No invalid block elements nested inside an inline code tree.
    assert.doesNotMatch(html, /<div/);
    const siblingKeys = node => {
      if (!isValidElement(node)) return;
      const elements = [];
      Children.forEach(node.props.children, child => { if (isValidElement(child)) elements.push(child); });
      assert.equal(new Set(elements.map(node => node.key)).size, elements.length, "code sibling keys are distinct");
      elements.forEach(siblingKeys);
    };
    siblingKeys(tree);
    assert.match(renderToStaticMarkup(renderCode("", block, true)), /simple &lt;code&gt;/);
    for (const source of ["not JSON", "{}", JSON.stringify({ nextKey: 1, tokens: { bad: {} }, messageContents: {}, goals: {}, code: {}, top: null })]) {
      const fallback = renderToStaticMarkup(renderCode(source, block));
      assert.match(fallback, /Slides.slideCode/);
      assert.match(fallback, /FALLBACK SOURCE/);
    }
  }
  console.log(`Slides adapter contract: ${rejected.length * 3} attribute declines, nested props/focus, tables, images, typed code/keys and export errors PASS`);
}
