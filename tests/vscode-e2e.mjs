// Real-editor acceptance for the reference-manual preview: an isolated VS Code
// with the installed Lean extension and a real Lean server. It types into a
// sample page without saving, and checks that the preview follows each edit and
// that the timing panel's phases partition a total bounded by the observed time.
// Opt-in: it needs VS Code, the Lean extension and, by default, Xvfb.
//   node tests/vscode-e2e.mjs [--page Manual/BasicTypes/Empty.lean] [--display current] [--extensions-dir DIR]
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { root } from "./runtime.mjs";

const option = (name, fallback) => {
  const index = process.argv.indexOf(`--${name}`);
  return index < 0 ? fallback : process.argv[index + 1];
};
const manual = resolve(root, ".local/reference-manual");
const pagePath = option("page", "Manual/BasicTypes/Empty.lean");
const file = join(manual, pagePath);
const port = 9400 + Math.floor(Math.random() * 400);
const sleep = ms => new Promise(done => setTimeout(done, ms));
const log = (...args) => console.log(`[${(performance.now() / 1000).toFixed(1)}s]`, ...args);
if (!existsSync(file)) throw Error(`${pagePath} not found: run node tools/setup-reference-manual.mjs --build first`);

// The first prose line of the page body: edits there change visible text only.
const source = readFileSync(file, "utf8");
const digest = createHash("sha256").update(source).digest("hex");
const lines = source.split("\n");
const docLine = lines.findIndex(line => line.startsWith("#doc"));
const editLine = lines.findIndex((line, index) => index > docLine && /^[A-Z][a-z]+ [a-z]/.test(line)) + 1;
assert.ok(docLine >= 0 && editLine > 0, "the page has a prose line to edit");
const anchor = lines[editLine - 1].slice(0, 30);

// An isolated profile: only the Lean extension, no auto-save, no restored state.
const extensions = resolve(option("extensions-dir", join(homedir(), ".vscode/extensions")));
const versions = new Intl.Collator("en", { numeric: true });
// Platform suffixes belong to directory names. Compare manifest versions,
// preferring a stable release over prereleases of the same version.
function compareVersions(a, b) {
  const [left, preA] = a.split("+")[0].split("-", 2);
  const [right, preB] = b.split("+")[0].split("-", 2);
  return versions.compare(left, right) || Number(!!preB) - Number(!!preA) || versions.compare(a, b);
}
const installed = readdirSync(extensions).filter(name => /^leanprover\.lean4-\d+\.\d+\.\d+/.test(name))
  .map(name => ({ name, version: JSON.parse(readFileSync(join(extensions, name, "package.json"), "utf8")).version }))
  .sort((a, b) => compareVersions(a.version, b.version));
if (!installed.length) throw Error(`No Lean VS Code extension found in ${extensions}`);
const { name: lean, version } = installed.at(-1);
if (compareVersions(version, "0.0.246") < 0)
  throw Error(`React 19 preview requires Lean VS Code 0.0.246 or newer. Found ${version} in ${extensions}. Use --extensions-dir to select another installation.`);
log(`Lean VS Code ${version}`);
const scratch = mkdtempSync(join(tmpdir(), "cast-vscode-"));
mkdirSync(join(scratch, "user/User"), { recursive: true });
mkdirSync(join(scratch, "extensions"));
symlinkSync(join(extensions, lean), join(scratch, "extensions", lean));
writeFileSync(join(scratch, "user/User/settings.json"), JSON.stringify({
  "files.autoSave": "off", "files.hotExit": "off", "workbench.startupEditor": "none",
  "window.restoreWindows": "none", "chat.disableAIFeatures": true, "update.mode": "none",
  "extensions.autoUpdate": false, "security.workspace.trust.enabled": false, "git.enabled": false,
  // The classic textarea input accepts DevTools text insertion.
  "editor.editContext": false,
}));

const children = [];
const environment = { ...process.env };
if (option("display", "xvfb") === "xvfb") {
  const display = `:${100 + Math.floor(Math.random() * 400)}`;
  children.push(spawn("Xvfb", [display, "-screen", "0", "1920x1200x24"], { stdio: "ignore" }));
  environment.DISPLAY = display;
  await sleep(1000);
}
children.push(spawn("code", [`--user-data-dir=${join(scratch, "user")}`, `--extensions-dir=${join(scratch, "extensions")}`,
  `--remote-debugging-port=${port}`, "--disable-workspace-trust", "--new-window", manual,
  "--goto", `${file}:${editLine}:1`], { stdio: "ignore", env: environment, detached: true }));

async function connect(target) {
  const socket = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((done, fail) => { socket.onopen = done; socket.onerror = fail; });
  const client = { next: 0, pending: new Map(), contexts: new Set(), errors: [] };
  socket.onmessage = event => {
    const message = JSON.parse(event.data);
    if (message.id) client.pending.get(message.id)?.(message);
    else if (message.method === "Runtime.executionContextCreated") client.contexts.add(message.params.context.id);
    else if (message.method === "Runtime.executionContextDestroyed") client.contexts.delete(message.params.executionContextId);
    else if (message.method === "Runtime.exceptionThrown")
      client.errors.push(message.params.exceptionDetails.exception?.description ?? message.params.exceptionDetails.text);
  };
  client.send = (method, params = {}) => new Promise((done, fail) => {
    const id = ++client.next;
    client.pending.set(id, done);
    setTimeout(() => fail(Error(`DevTools ${method} timed out`)), 20000);
    socket.send(JSON.stringify({ id, method, params }));
  });
  client.eval = async (expression, contextId) => {
    const reply = await client.send("Runtime.evaluate", { expression, contextId, returnByValue: true, awaitPromise: true });
    if (reply.result?.exceptionDetails) throw Error(reply.result.exceptionDetails.exception?.description ?? "evaluation failed");
    return reply.result?.result?.value;
  };
  client.close = () => socket.close();
  await client.send("Runtime.enable");
  await sleep(300);
  return client;
}

const report = { page: pagePath, line: editLine, edits: [] };
let workbench, preview, context;
try {
  // The workbench, then the infoview frame that hosts the mounted preview.
  for (let attempt = 0; attempt < 240 && !context; attempt++) {
    await sleep(1000);
    const targets = await fetch(`http://localhost:${port}/json/list`).then(response => response.json()).catch(() => []);
    const page = targets.find(target => target.type === "page" && target.url.includes("workbench"));
    if (page && !workbench) workbench = await connect(page);
    for (const target of targets.filter(target => target.type === "iframe")) {
      const client = await connect(target).catch(() => null);
      if (!client) continue;
      for (const id of client.contexts)
        if (await client.eval("!!document.querySelector('[data-cast-preview-shell]') && !!document.querySelector('article')", id).catch(() => false)) {
          preview = client; context = id;
        }
      if (client !== preview) client.close();
      if (context) break;
    }
  }
  assert.ok(context, "the preview mounts in the infoview");
  log(`preview mounted for ${pagePath}`);
  const state = () => preview.eval(`(() => {
    const panel = document.querySelector('[data-verso-debug-panel]'), bar = panel?.querySelector('[data-verso-total-nanos]');
    const headline = panel?.querySelector('[data-verso-debug-headline] span')?.textContent ?? '';
    return { status: document.querySelector('[data-cast-preview-shell] [role=status]')?.textContent ?? '',
      text: document.querySelector('article')?.innerText ?? '', headline,
      focus: document.querySelector('article .vir-verso-block-focused')?.getAttribute('data-verso-block') ?? '',
      focused: [...document.querySelectorAll('article .vir-verso-block-focused')].map(node => node.textContent),
      changed: [...document.querySelectorAll('article .vir-verso-block-changed')].map(node => node.textContent),
      version: Number(headline.match(/· v(\\d+)/)?.[1] ?? NaN),
      total: Number(bar?.dataset.versoTotalNanos ?? NaN),
      phases: [...(bar?.querySelectorAll('[data-verso-phase]') ?? [])].map(node => [node.dataset.versoPhase, Number(node.dataset.versoNanos)]) };
  })()`, context);
  const milliseconds = nanos => (nanos / 1e6).toFixed(1);
  const describe = sample => `${sample.headline}: ${milliseconds(sample.total)} ms = ` +
    sample.phases.map(([key, nanos]) => `${key} ${milliseconds(nanos)}`).join(" + ");
  const partitions = sample => sample.phases.length > 0 && sample.phases.every(([, nanos]) => nanos >= 0) &&
    Math.abs(sample.phases.reduce((sum, [, nanos]) => sum + nanos, 0) - sample.total) <= 8;

  // Debug on, then its Highlight changes option; Follow cursor is on by default.
  const click = label => preview.eval(`[...document.querySelectorAll('section label')]
    .find(node => node.textContent.trim() === ${JSON.stringify(label)})?.querySelector('input').click() ?? false`, context);
  await click("Debug");
  await sleep(300);
  await click("Highlight changes");
  await sleep(500);
  assert.ok(await preview.eval(`[...document.querySelectorAll('section label')]
    .find(node => node.textContent.trim() === "Highlight changes")?.querySelector('input').checked === true`, context),
    "Highlight changes is on");
  let sample = await state();
  log("initial:", describe(sample));
  assert.match(sample.headline, /Initial preview · v1/, "the initial load is measured");
  assert.ok(partitions(sample), "initial phases partition the total");
  report.initial = sample.phases;

  // Without a window manager the window never gains focus: emulate it.
  await workbench.send("Emulation.setFocusEmulationEnabled", { enabled: true });
  const focus = () => workbench.eval("(() => { const area = document.querySelector('.editor-group-container.active .monaco-editor textarea'); area.focus(); return document.activeElement === area && !area.readOnly; })()");
  assert.ok(await focus(), "the editor accepts input");
  const position = await workbench.eval("document.getElementById('status.editor.selection')?.innerText ?? ''");
  assert.match(position, new RegExp(`Ln ${editLine}, Col 1`), `the cursor starts the line "${anchor}…"`);
  const insert = text => workbench.send("Input.insertText", { text });
  const settle = async (word, after) => {
    for (let poll = 0; poll < 2400; poll++) {
      await sleep(50);
      const current = await state();
      if (current.text.includes(word) && current.version > after && current.phases.some(([key]) => key === "render") &&
          current.focused.some(text => text.includes(word))) return current;
    }
    throw Error(`"${word}" never reached the preview`);
  };

  let version = sample.version;
  for (const word of ["Alpha", "Bravo", "Charlie"]) {
    const started = performance.now();
    await focus();
    await insert(`${word} `);
    sample = await settle(word, version);
    const observed = performance.now() - started;
    log(`${word}: visible after ${observed.toFixed(0)} ms; ${describe(sample)}`);
    assert.match(sample.headline, /Last edit · v\d+ · edit → commit/);
    assert.ok(partitions(sample), `${word}: phases partition the total`);
    assert.ok(sample.total / 1e6 <= observed + 100, `${word}: the measured total is bounded by the observed time`);
    assert.ok(sample.phases.find(([key]) => key === "lean")?.[1] > 0, `${word}: Lean processing is measured`);
    assert.equal(sample.status.trim(), "", `${word}: the status settles`);
    assert.match(sample.focus, /^part-root(-part-\d+)*-block-\d+$/, `${word}: the cursor's block is followed`);
    assert.equal(sample.focused.length, 1, `${word}: one block is outlined`);
    assert.ok(sample.changed.some(text => text.includes(word)), `${word}: the edited block is highlighted`);
    if (sample.changed.length > 2) log("  changed:", sample.changed.map(text => JSON.stringify(text.slice(0, 70))).join(" / "));
    assert.ok(sample.changed.length <= 2, `${word}: only the edit is highlighted (${sample.changed.length})`);
    report.edits.push({ word, observedMs: Math.round(observed), version: sample.version, total: sample.total, phases: sample.phases });
    version = sample.version;
  }
  // A burst of keystrokes: the preview shows and measures the final version.
  for (const character of "Delta ") { await insert(character); await sleep(30); }
  sample = await settle("Delta", version + 5);
  log("burst:", describe(sample));
  assert.ok(partitions(sample), "burst: phases partition the total");
  // Double-clicking a section heading in the preview reveals its source in the editor.
  const heading = await preview.eval(`(() => {
    const node = document.querySelector('article [data-verso-block$="-heading"]:not([data-verso-block="part-root-heading"])');
    node?.dispatchEvent(new MouseEvent("dblclick", { bubbles: true }));
    return node?.textContent.trim() ?? "";
  })()`, context);
  const headingLine = lines.findIndex(line => line.replace(/^#+ /, "") === heading && /^#+ /.test(line)) + 1;
  assert.ok(headingLine > 0, `the heading "${heading}" is in the source`);
  let revealedAt = "";
  for (let poll = 0; poll < 100 && !revealedAt.startsWith(`Ln ${headingLine},`); poll++) {
    await sleep(50);
    revealedAt = await workbench.eval("document.getElementById('status.editor.selection')?.innerText ?? ''");
  }
  assert.match(revealedAt, new RegExp(`^Ln ${headingLine},`), `double-click reveals "${heading}" (${revealedAt})`);
  log(`double-click "${heading}": editor at ${revealedAt}`);
  assert.deepEqual(preview.errors, [], "the widget throws no errors");
} finally {
  workbench?.close();
  preview?.close();
  for (const child of children.reverse()) try { process.kill(-child.pid); } catch { try { child.kill(); } catch {} }
  // Electron helpers outlive the launcher: end every process of this profile.
  spawnSync("pkill", ["-f", `user-data-dir=${join(scratch, "user")}`]);
  await sleep(1000);
  rmSync(scratch, { recursive: true, force: true });
}
assert.equal(createHash("sha256").update(readFileSync(file, "utf8")).digest("hex"), digest, "the page on disk is unchanged");
const output = resolve(root, "_out/vscode-e2e");
mkdirSync(output, { recursive: true });
writeFileSync(join(output, "report.json"), JSON.stringify(report, null, 2));
console.log("VS Code preview: real Lean server, typed edits and bursts, cursor focus, change highlights, double-click to source, timing partitions PASS");
