import assert from "node:assert/strict";
import { writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { chromium } from "playwright";
import { Children, isValidElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { openTestRuntime } from "./runtime.mjs";
import { prepareComparison } from "../tools/comparison.mjs";
import { serveDemo } from "../tools/demo.mjs";

const { directory, cast, standard, versoHasBlockFootnoteInParagraph } = await prepareComparison();
const { runtime } = await openTestRuntime("+VersoCastTests.Offline:vir");
let browser;
let server;
try {
  const frozenStyle = Object.freeze({ color: "rgb(1, 2, 3)" });
  const probe = () => Children.toArray(runtime.call("VersoCastTests.Offline.propsProbe", frozenStyle).props.children);
  const first = probe();
  const second = probe();
  assert.notEqual(first[0].props, second[0].props, "renderer allocates fresh props");
  for (const nodes of [first, second]) {
    for (const node of nodes) {
      assert.equal(node.props.style, frozenStyle, "native style identity preserved");
      assert.equal(node.props.className, "caller-class", "explicit attributes override defaults");
    }
    assert.equal(nodes[0].props.id, "caller-id");
    assert.equal(nodes[0].props["data-verso-changed-block-count"], "0", "diagnostic fields reserved");
    assert.ok(nodes[1].key.endsWith("math-key"), "renderer math key reserved");
    assert.equal(nodes[1].props["data-verso-math-mode"], "inline");
  }
  assert.deepEqual(frozenStyle, { color: "rgb(1, 2, 3)" });
  for (const count of [0n, 1n, 16n, 128n]) {
    assert.equal(runtime.call("VersoCastTests.Offline.extensionWork", count), 2n * count,
      "one dispatch per visible extension; hidden descendants skipped");
  }
  const ordinaryEvents = ["part:root", "inline", "block", "part:child", "inline", "block", "inline", "block"];
  const eventsByMode = [ordinaryEvents, ordinaryEvents,
    ["part:root", "inline", "header:1", "block", "part:child", "inline", "header:2", "block", "inline", "block"],
    ["part:root"], ["part:root", "inline", "block", "part:child", "inline", "block"]];
  function headings(node, found = []) {
    if (!isValidElement(node)) return found;
    if (typeof node.type === "string" && /^h[1-6]$/.test(node.type)) found.push(node);
    Children.forEach(node.props.children, child => headings(child, found));
    return found;
  }
  let fallbackHtml;
  for (const [mode, expected] of eventsByMode.entries()) {
    const node = runtime.call("VersoCastTests.Offline.partContract", BigInt(mode));
    assert.deepEqual(node.props["data-contract-events"].split("|"), expected,
      "metadata is stripped only locally; one dispatch precedes each section's content");
    const html = renderToStaticMarkup(node);
    if (mode === 0) fallbackHtml = html;
    if (mode === 1) assert.equal(html, fallbackHtml, "delegating to default is equivalent to returning none");
    const headers = headings(node);
    assert.equal(headers.length, mode === 3 ? 0 : mode === 4 ? 2 : 3);
    if (mode === 2) {
      assert.deepEqual(headers.map(header => [header.type, header.props["data-contract-header"]]),
        [["h1", "root"], ["h2", "child"], ["h2", undefined]],
        "a custom parent header must not leak to a metadata-free child");
      assert.equal(headers[0].props["data-verso-focus"], "cursor");
      assert.equal(headers[0].props["data-verso-change"], "changed");
    }
    if (mode === 3) assert.doesNotMatch(html, /root title|root body|child title|plain title/);
    if (mode === 4) {
      assert.doesNotMatch(html, /child title|child body/);
      assert.match(html, /plain title/);
      assert.match(html, /plain body/);
    }
  }
  console.log("Part extension contract: lazy dispatch, local metadata stripping, fallback/default, custom headers and hidden sections PASS");
  assert.ok(!cast.includes('id="vir-verso-document"'), "no shared fixed document id");
  assert.ok(cast.includes('data-cast-initial="ready"'), "React SSR evaluates the extension component's initial hook state");
  assert.ok(cast.includes('data-cast-inline-visits="1"'), "hidden inline children are not eagerly rendered");
  assert.ok(cast.includes('data-cast-block-visits="2"'), "hidden block children are not eagerly rendered");
  for (const html of [cast, standard]) {
    assert.ok(html.includes("&lt;script&gt;unsafe()&lt;/script&gt;"), "escaped inline code");
    assert.ok(html.includes("&lt;escaped&gt;"), "escaped block code");
    assert.ok(!html.includes("HIDDEN"), "extension can omit its children");
  }
  const output = resolve(directory, "index.html");
  browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1800, height: 1100 } });
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("console", message => { if (message.type() === "error") errors.push(message.text()); });
  const served = await serveDemo(directory);
  server = served.server;
  await page.goto(served.url);
  await page.locator("#live article").waitFor();
  const summaries = await page.evaluate(() => {
    function summary(id) {
      const root = document.getElementById(id);
      const text = element => element.textContent.replace(/\s+/g, "");
      // SSR markup carries the shared stylesheet ahead of the document; it is not content.
      const visibleText = element => {
        const copy = element.cloneNode(true);
        for (const sheet of copy.querySelectorAll("style")) sheet.remove();
        return text(copy);
      };
      const collect = (selector, project = text) => [...root.querySelectorAll(selector)].map(project);
      // Whitelist semantic observations; deliberately not a DOM/layout snapshot.
      return {
        // Document-instance namespaces differ; logical anchors are the same.
        headings: collect("h1,h2,h3,h4,h5,h6", e => [e.tagName, text(e), e.id.replace(/^(live|ssr|verso)-/, "")]),
        emphasis: collect("em"), strong: collect("strong"),
        links: collect("a", e => [e.getAttribute("href"), text(e)]),
        images: collect("img", e => [e.getAttribute("src"), e.getAttribute("alt")]),
        codeBlocks: collect("pre", e => e.textContent.trim()),
        lists: collect("ul,ol", e => [e.tagName, e.getAttribute("start"), text(e)]),
        descriptions: collect("dt,dd", e => [e.tagName, text(e)]),
        quotations: collect("blockquote"), footnotes: collect(".vir-verso-footnote,details.footnote"),
        summaries: collect("details:not(.footnote) > summary"),
        tables: collect("table", e => [...e.querySelectorAll("tr")].map(row =>
          [...row.children].map(cell => [cell.tagName, text(cell)]))),
        highlights: collect("mark"), notices: collect("aside"),
        sections: collect("[data-fixture-section]", e => e.getAttribute("data-fixture-section")),
        math: collect("code[data-verso-math-mode],code.math", e => [
          e.getAttribute("data-verso-math-mode") || (e.classList.contains("inline") ? "inline" : "display"),
          text(e)]),
        content: visibleText(root).replace(/\[(?:inlineextension:unknown|blockextension:unknown|unsupportedinline|unsupportedblock)\]/g, ""),
        unsupportedChildren: ["Unsupportedinlinechild", "Unsupportedblockchild"].map(t => visibleText(root).includes(t)),
      };
    }
    return { live: summary("live"), cast: summary("cast"), verso: summary("verso") };
  });
  // Cast SSR and live React must agree before any interaction. Compare parsed
  // element/text structure, ignoring comments and empty text nodes, not CSS.
  const structures = await page.evaluate(() => {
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
    return {
      live: shape(document.querySelector("#live > div")),
      ssr: shape(document.querySelector("#cast > div")),
      footnoteInsideLiveParagraph: !!document.querySelector("#live p .vir-verso-footnote"),
      footnoteInsideSsrParagraph: !!document.querySelector("#cast p .vir-verso-footnote"),
      versoDetailsInsideParagraph: !!document.querySelector("#verso p details"),
    };
  });
  assert.deepEqual(structures.live, structures.ssr, "Cast SSR must not need HTML parser repair");
  assert.equal(structures.footnoteInsideLiveParagraph, true);
  assert.equal(structures.footnoteInsideSsrParagraph, true);
  const ids = await page.locator("[id]").evaluateAll(nodes => nodes.map(node => node.id));
  assert.equal(new Set(ids).size, ids.length, "comparison instances have unique DOM ids");
  // Observe the reference bug without requiring future Verso versions to retain it.
  structures.versoParserRepair = versoHasBlockFootnoteInParagraph && !structures.versoDetailsInsideParagraph;
  // Each backend must preserve the fixture's essentials. Their differences
  // are reported, not used as a universal backend-equivalence contract.
  for (const [backend, summary] of Object.entries(summaries)) {
    assert.deepEqual(summary.sections, ["root", "child"], `${backend}: metadata`);
    assert.deepEqual(summary.headings, [["H1", "1.Offlinecomparison", "section-root"],
      ["H2", "1.1.Childsection", "section-child"]]);
    assert.deepEqual(summary.links, [["https://lean-lang.org/", "Lean"]]);
    assert.deepEqual(summary.images, [["fixture.svg", "Fixture image"]]);
    assert.deepEqual(summary.lists, [["UL", null, "Unordereditem"], ["OL", "3", "Ordereditem"]]);
    assert.deepEqual(summary.math, [["inline", "x<y"], ["display", "x^2"]]);
    assert.deepEqual(summary.emphasis, ["emphasis", "nestedemphasis", "summary"]);
    assert.deepEqual(summary.strong, ["strong"]);
    assert.deepEqual(summary.codeBlocks, ["#check Nat\n-- <escaped>"]);
    assert.deepEqual(summary.descriptions, [["DT", "Term"], ["DD", "Definition"]]);
    assert.deepEqual(summary.quotations, ["Quotation"]);
    assert.deepEqual(summary.footnotes, ["[note]Footnotebody"]);
    assert.deepEqual(summary.summaries, ["Richsummary<title>", "Nestedsummary"]);
    assert.deepEqual(summary.tables, [[[ ["TH", "Leftheader"], ["TH", "Rightheader"] ],
      [ ["TD", "Leftcell"], ["TD", "Rightcell"] ]]]);
    assert.deepEqual(summary.highlights, ["Highlightednestedemphasis"]);
    assert.deepEqual(summary.notices, ["NoticechildNestednotice", "Nestednotice"]);
    assert.deepEqual(summary.unsupportedChildren, [true, true]);
    assert.ok(summary.content.includes("Concatenatedparagraph"));
    assert.ok(summary.content.includes("Childcontent"));
  }
  const differingObservations = Object.keys(summaries.cast).filter(key =>
    JSON.stringify(summaries.cast[key]) !== JSON.stringify(summaries.verso[key]));
  await writeFile(resolve(directory, "observations.json"),
    JSON.stringify({ ...summaries, differingObservations, validity: structures }, null, 2) + "\n");
  await page.locator("#live mark").click();
  await page.locator('#live mark[data-cast-initial="clicked"]').waitFor();
  const summariesLive = page.locator('#live details[data-verso-kind="summary"]');
  await summariesLive.first().locator("summary").first().click();
  await summariesLive.nth(1).locator("summary").click();
  assert.equal(await summariesLive.evaluateAll(nodes => nodes.every(node => node.open)), true);
  await page.evaluate(() => { window.retainedSummary = document.querySelector('#live details[data-verso-kind="summary"]'); });
  await page.evaluate(() => { window.retainedMark = document.querySelector("#live mark"); });
  for (let update = 0; update < 20; update++) {
    await page.evaluate(() => window.castComparison.update());
    await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    assert.equal(await page.locator("#live mark").getAttribute("data-cast-initial"), "clicked");
    assert.equal(await page.evaluate(() => window.retainedMark === document.querySelector("#live mark")), true);
    assert.equal(await page.evaluate(() => window.retainedSummary === document.querySelector('#live details[data-verso-kind="summary"]')), true);
    assert.equal(await summariesLive.evaluateAll(nodes => nodes.every(node => node.open)), true,
      "nested disclosure state survives redraws");
  }
  assert.deepEqual(errors, [], "live React reports no nesting/runtime errors");
  console.log(`Offline fixture checks PASS; differing observations: ${differingObservations.join(", ") || "none"}`);
  console.log(`Illustrative comparison: ${pathToFileURL(output).href}`);
  await page.screenshot({ path: resolve(directory, "comparison.png"), fullPage: true });
  await page.evaluate(() => window.castComparison.dispose());
  assert.equal(await page.locator("#live").textContent(), "");
} finally {
  try { await browser?.close(); }
  finally {
    try { if (server) await new Promise(resolve => server.close(resolve)); }
    finally { runtime.dispose(); }
  }
}
