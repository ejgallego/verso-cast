import assert from "node:assert/strict";

export async function checkPortal(browser, url, name) {
  const page = await browser.newPage({ viewport: { width: 430, height: 360 } });
  page.setDefaultTimeout(5000);
  const errors = [];
  page.on("pageerror", e => errors.push(e.message));
  page.on("console", m => { if (m.type() === "error") errors.push(m.text()); });
  await page.goto(new URL(name + ".html", url).href);
  await page.waitForFunction(() => window.castHoversReady);
  await page.evaluate(() => {
    const panel = document.createElement("section");
    panel.innerHTML = '<button>Before</button><div id="clip"><div id="portal"></div></div><button>After</button>';
    document.body.prepend(panel);
    const layer = document.body.appendChild(document.createElement("div"));
    layer.id = "layer";
    document.body.style.setProperty("--verso-hover-delay", "80ms");
    layer.style.setProperty("--verso-hover-bg", "rgb(244, 249, 253)");
    // A listener registered before VIR's document listener must be able to
    // detect a portal belonging to this panel without querying other roots.
    window.escapes = 0;
    document.addEventListener("keydown", event => {
      if (event.key === "Escape" && !event.defaultPrevented &&
          !panel.querySelector("[data-verso-hover-anchor]")) window.escapes++;
    });
    window.portalView = window.mountPortal("portal", layer);
    window.portalView();
  });
  await page.addStyleTag({ content: `
    #clip { overflow: hidden; height: 46px; width: 330px; transform: translateX(4px) }
    #clip pre { position: relative; }
    #layer p { margin: 0 }
  ` });
  const app = page.locator("#portal");
  const code = app.locator("pre code.hl").first();
  const first = code.locator(".var.token");
  const token = code.locator(".const.token");
  const popup = page.locator("#layer [data-verso-hover-portal]");
  const mark = app.locator("[data-verso-hover-anchor]");
  const press = key => page.keyboard.press(key);
  await code.locator('[tabindex="0"]').waitFor();
  const source = await code.textContent();
  await token.hover();
  await popup.waitFor();
  assert.equal(await code.textContent(), source, "copying source excludes both CSS and tooltip text");
  assert.equal(await mark.textContent(), "Nat.add");
  assert.equal(await popup.locator("p .docstring").textContent(), "Addition of natural numbers.");
  assert.equal(await popup.evaluate(el => getComputedStyle(el).backgroundColor), "rgb(244, 249, 253)");
  const geometry = await popup.evaluate(el => {
    const a = document.querySelector("[data-verso-hover-anchor]").getBoundingClientRect();
    const p = el.getBoundingClientRect();
    const clip = document.querySelector("#clip").getBoundingClientRect();
    return { gap: p.top - a.bottom, x: a.left + a.width / 2, y: (a.bottom + p.top) / 2,
      outside: p.bottom > clip.bottom,
      visible: el.contains(document.elementFromPoint(p.left + 5, p.bottom - 5)) };
  });
  assert.ok(geometry.gap >= 0 && geometry.gap <= 10 && geometry.outside && geometry.visible,
    name + " floating geometry " + JSON.stringify(geometry));
  await page.mouse.move(geometry.x, geometry.y);
  await popup.hover();
  await page.waitForTimeout(210); // survive VIR's pointer travel grace period
  assert.equal(await popup.count(), 1);
  const text = await popup.locator(".docstring").evaluate(el => {
    const range = document.createRange();
    range.selectNodeContents(el);
    return range.getBoundingClientRect().toJSON();
  });
  await page.mouse.move(text.left + 1, text.y + text.height / 2);
  await page.mouse.down();
  await page.mouse.move(text.right - 1, text.y + text.height / 2, { steps: 6 });
  await page.mouse.up();
  assert.equal(await page.evaluate(() => getSelection().toString()), "Addition of natural numbers.");
  await page.mouse.move(0, 0);
  await popup.waitFor({ state: "detached" });
  await mark.waitFor({ state: "detached" });

  // The pointer can already be outside when the floating effect starts.
  await first.hover();
  await page.mouse.move(0, 0);
  await page.waitForTimeout(320);
  assert.equal(await popup.count(), 0, "a quick pass leaves no pending tooltip");
  await token.hover();
  await popup.waitFor();
  await token.click();
  await popup.waitFor({ state: "detached" });
  await page.mouse.move(0, 0);
  assert.equal(await page.locator("body").getAttribute("data-actions"), "1");
  // A later host listener relies on defaultPrevented even when the pointer
  // opened the tooltip and keyboard focus stayed outside both elements.
  const before = page.getByText("Before", { exact: true });
  await before.focus();
  await first.hover();
  await popup.waitFor();
  await page.evaluate(() => {
    window.hostKeys = [];
    document.addEventListener("keydown", event => {
      if (event.key === "Escape") window.hostKeys.push(event.defaultPrevented);
    });
  });
  await press("Escape");
  await popup.waitFor({ state: "detached" });
  assert.ok(await before.evaluate(el => document.activeElement === el));
  await press("Escape");
  assert.deepEqual(await page.evaluate(() => window.hostKeys), [true, false]);
  assert.equal(await page.evaluate(() => window.escapes), 1);
  await page.evaluate(() => { window.escapes = 0; });
  await first.hover();
  await first.click(); // restore the roving entry point
  // Firefox gives the scrolling pre a native Tab stop. Start immediately
  // before the token so Tab and Escape are consecutive on both browsers.
  await app.locator("pre").first().evaluate(pre => { pre.tabIndex = -1; });
  await before.focus();
  await page.mouse.move(0, 0);
  await press("Tab");
  await press("Escape");
  await popup.waitFor({ state: "detached" });
  assert.equal(await page.evaluate(() => window.escapes), 0);
  await press("Escape");
  assert.equal(await page.evaluate(() => window.escapes), 1);
  // Escape kept focus on the token. A new pointer preview must still close
  // on exit, while the subsequent keyboard preview stays open.
  await first.hover();
  await page.locator('#layer [data-verso-hover-portal="pointer"]').waitFor();
  await page.mouse.move(0, 0);
  await popup.waitFor({ state: "detached" });
  assert.ok(await first.evaluate(el => document.activeElement === el));
  await press("Enter");
  await code.locator(".var.token[aria-describedby]").waitFor();
  assert.equal(await first.getAttribute("aria-describedby"), await popup.getAttribute("id"));
  assert.equal(await popup.evaluate(el => getComputedStyle(el).animationName), "none");
  await press("End");
  await code.locator(".const.token[aria-describedby]").waitFor();
  assert.equal(await token.getAttribute("aria-describedby"), await popup.getAttribute("id"));
  await press("Enter");
  await popup.waitFor({ state: "detached" });
  assert.equal(await page.locator("body").getAttribute("data-actions"), "2");
  await press("Home");
  await press("End");
  await code.locator(".const.token[aria-describedby]").waitFor();
  // Force a flip and horizontal clamping, then scroll the token back up.
  await page.locator("#clip").evaluate(el => { el.style.marginTop = "160px"; });
  await page.setViewportSize({ width: 340, height: 260 });
  await page.waitForFunction(() => {
    const tip = document.querySelector("[data-verso-hover-portal]").getBoundingClientRect();
    const token = document.querySelector("[data-verso-hover-anchor]").getBoundingClientRect();
    return tip.top >= 0 && tip.bottom <= token.top && tip.left >= 0 && tip.right <= innerWidth;
  });
  await page.evaluate(() => scrollTo(0, 150));
  await page.waitForFunction(() => {
    const tip = document.querySelector("[data-verso-hover-portal]").getBoundingClientRect();
    const token = document.querySelector("[data-verso-hover-anchor]").getBoundingClientRect();
    return tip.top >= token.bottom && tip.bottom <= innerHeight;
  });
  // A second highlighter inside the tooltip shares its destination. Only
  // the newest layer may handle the first Escape.
  await popup.evaluate(el => {
    el.appendChild(document.createElement("div")).id = "nested";
    window.mountPortal("nested", document.getElementById("layer"))();
  });
  const nested = page.locator("#nested pre .var.token[tabindex]").first();
  await nested.focus();
  await popup.nth(1).waitFor();
  await press("Escape");
  await popup.nth(1).waitFor({ state: "detached" });
  assert.ok(await nested.evaluate(el => document.activeElement === el));
  assert.equal(await mark.textContent(), "Nat.add");
  await popup.evaluate(el => el.appendChild(document.createElement("button")).focus());
  await page.evaluate(() => window.castHovers.unmount("nested"));
  await press("Escape");
  await popup.waitFor({ state: "detached" });
  assert.ok(await token.evaluate(el => document.activeElement === el));
  await press("Home");
  await popup.waitFor();
  await press("End");
  await mark.filter({ hasText: "Nat.add" }).waitFor();
  await page.evaluate(() => window.portalView({ variant: 1 }));
  await popup.waitFor({ state: "detached" });
  await mark.waitFor({ state: "detached" });
  await press("Home");
  await popup.waitFor();
  await page.evaluate(() => window.castHovers.unmount("portal"));
  await popup.waitFor({ state: "detached" });
  if (await page.evaluate(() => window.castHovers.hasActivity)) {
    // Hiding the tree releases the anchor. Revealing it must not resurrect
    // an invisible tooltip that still consumes Escape.
    const activity = mode => page.evaluate(mode =>
      window.castHovers.activity(mode, document.getElementById("layer")), mode);
    const origin = page.locator("#activity pre .var.token").first();
    await activity("visible");
    await origin.hover();
    await popup.waitFor();
    await activity("hidden");
    await origin.waitFor({ state: "hidden" });
    await page.mouse.move(0, 0);
    await activity("visible");
    await origin.waitFor();
    await popup.waitFor({ state: "detached" });
    await origin.hover();
    await popup.waitFor();
    await page.evaluate(() => window.castHovers.unmount("activity"));
    await popup.waitFor({ state: "detached" });
  }
  assert.deepEqual(errors, [], name);
  await page.close();
  console.log(name, "portal clipping, source, pointer travel, selection, nested Escape, ARIA, resize, scroll, edits and unmount PASS");
}
