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
    layer.style.cssText = "--verso-hover-bg: rgb(244, 249, 253); --verso-hover-delay: 80ms";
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
    return { gap: p.top - a.bottom, outside: p.bottom > clip.bottom,
      visible: el.contains(document.elementFromPoint(p.left + 5, p.bottom - 5)) };
  });
  assert.ok(geometry.gap >= 0 && geometry.gap <= 10 && geometry.outside && geometry.visible,
    name + " floating geometry " + JSON.stringify(geometry));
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
  await page.mouse.move(0, 0);
  await popup.waitFor({ state: "detached" });
  assert.equal(await page.locator("body").getAttribute("data-actions"), "1");
  await first.hover();
  await first.click(); // restore the roving entry point
  // Firefox gives the scrolling pre a native Tab stop. Start immediately
  // before the token so Tab and Escape are consecutive on both browsers.
  await app.locator("pre").first().evaluate(pre => { pre.tabIndex = -1; });
  await page.getByText("Before", { exact: true }).focus();
  await press("Tab");
  await press("Escape");
  await popup.waitFor({ state: "detached" });
  assert.equal(await page.evaluate(() => window.escapes), 0);
  await press("Escape");
  assert.equal(await page.evaluate(() => window.escapes), 1);
  await press("Enter");
  await code.locator(".var.token[aria-describedby]").waitFor();
  assert.equal(await first.getAttribute("aria-describedby"), await popup.getAttribute("id"));
  assert.equal(await popup.evaluate(el => getComputedStyle(el).animationName), "none");
  await press("End");
  await code.locator(".const.token[aria-describedby]").waitFor();
  assert.equal(await token.getAttribute("aria-describedby"), await popup.getAttribute("id"));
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
  await popup.evaluate(el => el.appendChild(document.createElement("button")).focus());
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
  assert.deepEqual(errors, [], name);
  await page.close();
  console.log(name, "portal clipping, source, pointer travel, selection, nested Escape, ARIA, resize, scroll, edits and unmount PASS");
}
