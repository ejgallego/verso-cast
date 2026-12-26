import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { spawn, execFileSync } from "node:child_process";
import { readFile } from "node:fs/promises";
import { fileURLToPath, pathToFileURL } from "node:url";
import { resolve } from "node:path";
import { once } from "node:events";
import { createMessageConnection, StreamMessageReader, StreamMessageWriter } from "vscode-jsonrpc/node.js";

const root = fileURLToPath(new URL("..", import.meta.url));
const lake = args => execFileSync("lake", args, { cwd: root, stdio: "inherit" });
lake(["build", "+VersoCastTests.PreviewServer:olean", "+VersoCastDemo:olean"]);
lake(["exe", "cast-assets"]);
const identity = JSON.parse(await readFile(resolve(root, ".vir/runtime.json"), "utf8"));
const uri = pathToFileURL(resolve(root, "tests/VersoCastTests/PreviewServer.lean")).href;
const original = await readFile(fileURLToPath(uri), "utf8");
const child = spawn("lake", ["serve", "--", "-DstderrAsMessages=false"], {
  cwd: root, stdio: ["pipe", "pipe", "pipe"],
});
let stderr = "";
child.stderr.on("data", chunk => { stderr = (stderr + chunk).slice(-8000); });
const connection = createMessageConnection(new StreamMessageReader(child.stdout), new StreamMessageWriter(child.stdin));
connection.onNotification(() => {});
connection.listen();
const deadline = setTimeout(() => { console.error(stderr); child.kill("SIGKILL"); }, 120000);
async function openDocument(uri, text, version) {
  await connection.sendNotification("textDocument/didOpen", {
    textDocument: { uri, languageId: "lean", version, text },
  });
  await connection.sendRequest("textDocument/waitForDiagnostics", { uri, version });
}

const endOfFile = text => ({ line: text.split("\n").length - 1, character: 0 });
const rpcAt = (uri, position) => (sessionId, method, params) => connection.sendRequest("$/lean/rpc/call", {
  textDocument: { uri }, position, sessionId, method, params,
});
const rpc = rpcAt(uri, endOfFile(original));

// The browser fixture loads Wasm by URL. Exercise the actual editor RPC in
// the demo's own file worker so a missing Vir.Infoview import fails here.
async function checkEmbeddedRuntime() {
  const path = resolve(root, "examples/VersoCastDemo.lean");
  const uri = pathToFileURL(path).href;
  const text = await readFile(path, "utf8");
  await openDocument(uri, text, 1);
  const { sessionId } = await connection.sendRequest("$/lean/rpc/connect", { uri });
  const call = rpcAt(uri, endOfFile(text));
  const reply = await call(sessionId, "Lean.Vir.Infoview.readRuntime", {});
  assert.equal(reply.contentId, identity.contentId);
  assert.equal(createHash("sha256").update(reply.wasmBase64, "base64").digest("hex"), identity.sha256);
  await connection.sendNotification("textDocument/didClose", { textDocument: { uri } });
  console.log("Infoview: embedded runtime identity and Wasm match cast-assets PASS");
}

const change = async (version, text) => {
  await connection.sendNotification("textDocument/didChange", {
    textDocument: { uri, version }, contentChanges: [{ text }],
  });
  await connection.sendRequest("textDocument/waitForDiagnostics", { uri, version });
};
try {
  await connection.sendRequest("initialize", { processId: process.pid, rootUri: pathToFileURL(root).href,
    capabilities: { lean: { rpcWireFormat: "v1" } } });
  await connection.sendNotification("initialized", {});
  await checkEmbeddedRuntime();
  await openDocument(uri, original, 1);
  const { sessionId } = await connection.sendRequest("$/lean/rpc/connect", { uri });
  const document = params => rpc(sessionId, "VersoCast.Manual.Preview.Server.document", params);
  const first = await document({ expectedVersion: 1 });
  assert.equal(first.uri, uri);
  assert.equal(first.version, 1);
  assert.equal(first.document.titleString, "Preview original");
  assert.equal(first.document.title[0].kind, "text");
  assert.equal(first.documentBytes, Buffer.byteLength(JSON.stringify(first.document)));
  assert.ok(!("documentJson" in first || "sourceMapJson" in first));
  assert.ok(Object.hasOwn(first.snapshotRef, "__rpcref"), "native RPC reference, not a stringified handle");
  assert.deepEqual(first.timing.map(phase => phase.key), ["snapshot-wait", "checked-wait", "evaluate", "encode"],
    "server reports its four monotonic phase timings");
  assert.ok(first.timing.every(phase => Number.isInteger(phase.nanos) && phase.nanos >= 0));
  const anchored = await connection.sendRequest("$/lean/rpc/call", {
    textDocument: { uri }, position: { line: 0, character: 0 }, sessionId,
    method: "VersoCast.Manual.Preview.Server.document", params: { expectedVersion: 1 },
  });
  assert.deepEqual(anchored.document, first.document, "imported RPC works at a stable header anchor");
  const query = { snapshotRef: first.snapshotRef };
  // Follow-cursor: the source map places render paths through retained source syntax.
  const lineOf = prefix => original.split("\n").findIndex(line => line.startsWith(prefix));
  const positionOf = ({ line, character }) => {
    assert.match(line, /^\d+$/);
    assert.match(character, /^\d+$/);
    return { line: Number(line), character: Number(character) };
  };
  const entries = first.sourceMap.entries.map(({ path, range }) => ({
    path, range: { start: positionOf(range.start), end: positionOf(range.end) },
  }));
  const before = (a, b) => a.line < b.line || (a.line === b.line && a.character < b.character);
  // Mirrors SourceMap.find?: a range, else a range ending exactly here.
  const same = (a, b) => a.line === b.line && a.character === b.character;
  const focus = (line, character = 2) => (entries.find(({ range }) =>
    !before({ line, character }, range.start) && before({ line, character }, range.end)) ??
    entries.find(({ range }) => same({ line, character }, range.end)))?.path ?? null;
  assert.deepEqual(entries.map(entry => entry.path), ["part-root-heading", "part-root-block-0",
    "part-root-block-1", "part-root-part-0-heading", "part-root-part-0-block-0"], "source order");
  assert.equal(focus(lineOf("A checked page")), "part-root-block-0");
  assert.equal(focus(lineOf("over two lines")), "part-root-block-1", "a block's later lines select it");
  assert.equal(focus(lineOf("# A section")), "part-root-part-0-heading");
  assert.equal(focus(lineOf("Section text")), "part-root-part-0-block-0");
  assert.equal(focus(lineOf("Section text") - 1, 0), null, "blank lines select nothing");
  // The cursor at the end of a line, as while typing there, keeps its block.
  const endOf = prefix => original.split("\n")[lineOf(prefix)].length;
  assert.equal(focus(lineOf("A checked page"), endOf("A checked page")), "part-root-block-0");
  assert.equal(focus(lineOf("over two lines"), endOf("over two lines")), "part-root-block-1");
  assert.equal(focus(lineOf("# A section"), endOf("# A section")), "part-root-part-0-heading");
  assert.equal(focus(lineOf("Section text"), endOf("Section text")), "part-root-part-0-block-0");
  assert.equal(focus(0, 0), null, "the module header selects nothing");
  assert.equal(await rpc(sessionId, "PreviewServerProbe.title", query), "Preview original");
  await assert.rejects(document({ expectedVersion: 2 }), error => error.code === -32801);
  await change(2, original.replace("Preview original", "Preview edited"));
  await assert.rejects(rpc(sessionId, "PreviewServerProbe.title", query), error => error.code === -32801);
  const second = await document({ expectedVersion: 2 });
  assert.equal(await rpc(sessionId, "PreviewServerProbe.title", { snapshotRef: second.snapshotRef }), "Preview edited");
  await change(3, original.replace("#doc (Manual)", "#check cast_missing_declaration\n\n#doc (Manual)"));
  const erroneous = await document({ expectedVersion: 3 });
  assert.equal(erroneous.hasErrors, true, "a recovered page remains available to preview");
  assert.equal(await rpc(sessionId, "PreviewServerProbe.title", { snapshotRef: erroneous.snapshotRef }), "Preview original");
  await assert.rejects(rpc(sessionId, "PreviewServerProbe.admit", { snapshotRef: erroneous.snapshotRef }), /errors/);
  await change(4, original);
  const recovered = await document({ expectedVersion: 4 });
  assert.equal(await rpc(sessionId, "PreviewServerProbe.title", { snapshotRef: recovered.snapshotRef }), "Preview original");
  const other = await connection.sendRequest("$/lean/rpc/connect", { uri });
  await assert.rejects(rpc(other.sessionId, "PreviewServerProbe.title", { snapshotRef: recovered.snapshotRef }),
    error => error.code === -32602 && /RPC reference/i.test(error.message));
  // A genuine same-version worker replacement, not a substituted scheduler task.
  await connection.sendNotification("textDocument/didClose", { textDocument: { uri } });
  await openDocument(uri, original, 4);
  await assert.rejects(rpc(sessionId, "PreviewServerProbe.title", { snapshotRef: recovered.snapshotRef }),
    error => error.code === -32900, "old RPC session must retire after a same-version restart");
  const replacement = await connection.sendRequest("$/lean/rpc/connect", { uri });
  assert.notEqual(replacement.sessionId, sessionId);
  const fresh = await rpc(replacement.sessionId, "VersoCast.Manual.Preview.Server.document", { expectedVersion: 4 });
  assert.equal(await rpc(replacement.sessionId, "PreviewServerProbe.admit", { snapshotRef: fresh.snapshotRef }), "Preview original");
  console.log("Native LSP/RPC: version guards, real same-version worker restart, preview/error admission and recovery PASS");
} finally {
  clearTimeout(deadline);
  const exited = child.exitCode === null && child.signalCode === null ? once(child, "exit") : Promise.resolve();
  const kill = setTimeout(() => child.kill("SIGKILL"), 3000);
  try {
    await connection.sendRequest("shutdown").catch(() => {});
    await connection.sendNotification("exit").catch(() => {});
    child.stdin.end();
  } finally {
    connection.dispose();
    try { await exited; } finally { clearTimeout(kill); }
  }
}
