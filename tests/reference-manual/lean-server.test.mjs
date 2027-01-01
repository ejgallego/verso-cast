// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import assert from "node:assert/strict";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { delimiter, join } from "node:path";
import { test } from "node:test";
import { withLeanServer } from "../../tools/lean-server.mjs";

// Exercise real pipes and JSON-RPC, with a different fake Lake per test.
async function fakeLake(t, script) {
  const root = await mkdtemp(join(tmpdir(), "cast-server-"));
  const path = process.env.PATH;
  t.after(async () => {
    process.env.PATH = path;
    await rm(root, { recursive: true, force: true });
  });
  process.env.PATH = script ? root + delimiter + path : root;
  if (script) await writeFile(join(root, "lake"), "#!/bin/sh\n" + script + "\n", { mode: 0o755 });
  return (timeout, run = () => assert.fail("unexpected initialization")) =>
    withLeanServer(root, run, timeout);
}

test("missing Lake preserves the spawn error", async t => {
  const runServer = await fakeLake(t);
  await assert.rejects(runServer(5000), { code: "ENOENT" });
});

test("early exit preserves stderr and status", async t => {
  const runServer = await fakeLake(t, 'echo "cannot start" >&2\nexit 23');
  await assert.rejects(runServer(5000), /exited.*23.*cannot start/s);
});

test("Lake exits while a worker holds the pipes", { timeout: 5000 }, async t => {
  const runServer = await fakeLake(t, 'echo "worker failed" >&2\nsleep 8 &\nexit 23');
  await assert.rejects(runServer(2000), /exited.*23.*worker failed/s);
});

test("deadline stops a live server and its worker", { timeout: 5000 }, async t => {
  const runServer = await fakeLake(t, "sleep 8\nexit 0");
  await assert.rejects(runServer(150), /timed out.*150 ms/);
});

test("deadline releases a blocked notification writer", { timeout: 5000 }, async t => {
  // Answer the first request, then stop reading. The next large notification
  // backs up behind the first one even after pending requests are disposed.
  const reply = JSON.stringify({ jsonrpc: "2.0", id: 0, result: { capabilities: {} } });
  const runServer = await fakeLake(t, `printf 'Content-Length: ${reply.length}\\r\\n\\r\\n${reply}'\nexec sleep 8`);
  let initialized = false;
  await assert.rejects(runServer(800, async ({ connection }) => {
    initialized = true;
    const textDocument = { uri: "file:///test.lean", version: 1 };
    const text = "x".repeat(1024 * 1024);
    await connection.sendNotification("textDocument/didOpen", { textDocument: { ...textDocument, languageId: "lean", text } });
    await connection.sendNotification("textDocument/didChange", { textDocument: { ...textDocument, version: 2 }, contentChanges: [{ text }] });
    await connection.sendRequest("textDocument/waitForDiagnostics", { uri: textDocument.uri, version: 2 });
  }), /timed out.*800 ms/);
  assert.ok(initialized);
});
