// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { spawn } from "node:child_process";
import { once } from "node:events";
import { PassThrough } from "node:stream";
import { pathToFileURL } from "node:url";
import { createMessageConnection, StreamMessageReader, StreamMessageWriter } from "vscode-jsonrpc/node.js";

// Scope the worker and its RPC sessions to one test or fixture capture.
export async function withLeanServer(root, run, timeoutMs = 120000) {
  const ownGroup = process.platform !== "win32";
  const child = spawn("lake", ["serve", "--", "-DstderrAsMessages=false"], {
    cwd: root, stdio: ["pipe", "pipe", "pipe"], detached: ownGroup,
  });
  await once(child, "spawn");
  let stderr = "";
  child.stderr.on("data", chunk => { stderr = (stderr + chunk).slice(-8000); });
  // vscode-jsonrpc 8 rethrows failed writes in an async Promise executor.
  // Keep the writer open until the child's close event supplies its diagnostics.
  const input = new PassThrough();
  input.pipe(child.stdin);
  child.stdin.on("error", error => {
    if (error.code !== "EPIPE" && !(stopping && error.code === "ERR_STREAM_DESTROYED")) fail(error);
  });
  const connection = createMessageConnection(new StreamMessageReader(child.stdout), new StreamMessageWriter(input));
  connection.onNotification(() => {});
  // Disposal rejects requests, but notifications wait for their writes.
  // Drain buffered data locally if the child has stopped reading.
  connection.onDispose(() => {
    input.unpipe(child.stdin);
    input.resume();
  });
  connection.listen();
  // JSON-RPC keeps pending requests alive after stream closure. Dispose the
  // connection to reject them, including initialize and shutdown.
  let failure, stopping = false, terminated = false;
  function fail(error) {
    failure ??= error;
    connection.dispose();
  }
  const closed = new Promise(resolve => {
    let drain;
    function recordExit(code, signal) {
      if (!stopping) failure ??= Error(`Lean server exited (${signal ?? code})\n${stderr}`);
    }
    child.once("exit", (code, signal) => {
      clearTimeout(deadline);
      // Allow the last diagnostics to drain. Descendants can hold the
      // pipes open after Lake exits, even for the full benchmark timeout.
      drain = setTimeout(() => {
        recordExit(code, signal);
        terminate();
      }, 100);
    });
    child.on("error", fail);
    child.once("close", (code, signal) => {
      clearTimeout(drain);
      recordExit(code, signal);
      connection.dispose();
      resolve();
    });
  });
  function terminate() {
    if (terminated) return;
    terminated = true;
    connection.dispose();
    child.stdin.destroy();
    child.stdout.destroy();
    child.stderr.destroy();
    // The process group can still have workers after its leader exits.
    if (ownGroup) {
      try { process.kill(-child.pid, "SIGKILL"); return; }
      catch { /* Fall back to the immediate child. */ }
    }
    if (child.exitCode === null && child.signalCode === null) child.kill("SIGKILL");
  }
  const deadline = setTimeout(() => {
    failure ??= Error(`Lean server timed out after ${timeoutMs} ms\n${stderr}`);
    terminate();
  }, timeoutMs);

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
    const result = await run({ connection, openDocument, rpcAt, endOfFile });
    if (failure) throw failure;
    return result;
  } catch (error) {
    throw failure ?? error;
  } finally {
    clearTimeout(deadline);
    stopping = true;
    const kill = setTimeout(terminate, 3000);
    try {
      if (!failure) {
        await connection.sendRequest("shutdown");
        await connection.sendNotification("exit");
      }
    } catch {
      // The server can close its pipes during shutdown.
    } finally {
      input.end();
      connection.dispose();
      await closed;
      clearTimeout(kill);
    }
  }
}
