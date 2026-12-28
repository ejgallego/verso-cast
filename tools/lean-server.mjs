// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { spawn } from "node:child_process";
import { pathToFileURL } from "node:url";
import { once } from "node:events";
import { createMessageConnection, StreamMessageReader, StreamMessageWriter } from "vscode-jsonrpc/node.js";

// Scope the worker and its RPC sessions to one test or fixture capture.
export async function withLeanServer(root, run, timeoutMs = 120000) {
  const child = spawn("lake", ["serve", "--", "-DstderrAsMessages=false"], {
    cwd: root, stdio: ["pipe", "pipe", "pipe"],
  });
  let stderr = "";
  child.stderr.on("data", chunk => { stderr = (stderr + chunk).slice(-8000); });
  const connection = createMessageConnection(new StreamMessageReader(child.stdout), new StreamMessageWriter(child.stdin));
  connection.onNotification(() => {});
  connection.listen();
  const deadline = setTimeout(() => { console.error(stderr); child.kill("SIGKILL"); }, timeoutMs);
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
  try {
    await connection.sendRequest("initialize", { processId: process.pid, rootUri: pathToFileURL(root).href,
      capabilities: { lean: { rpcWireFormat: "v1" } } });
    await connection.sendNotification("initialized", {});
    return await run({ connection, openDocument, rpcAt, endOfFile });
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
}
