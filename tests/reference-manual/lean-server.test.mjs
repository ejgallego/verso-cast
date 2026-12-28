// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import assert from "node:assert/strict";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { delimiter, join } from "node:path";
import test from "node:test";
import { withLeanServer } from "../../tools/lean-server.mjs";

// A real child process exercises JSON-RPC's pending request and stream cleanup.
test("a missing initialize response rejects on worker exit or deadline", { timeout: 5000 }, async () => {
  const root = await mkdtemp(join(tmpdir(), "cast-server-"));
  const path = process.env.PATH;
  try {
    const run = () => assert.fail("initialize never completed");
    process.env.PATH = root;
    await assert.rejects(withLeanServer(root, run, 5000), { code: "ENOENT" });
    process.env.PATH = root + delimiter + path;
    const lake = join(root, "lake");
    await writeFile(lake, '#!/bin/sh\necho "cannot start" >&2\nexit 23\n', { mode: 0o755 });
    await assert.rejects(withLeanServer(root, run, 5000), /exited.*23.*cannot start/s);
    await writeFile(lake, "#!/bin/sh\nexec sleep 30\n");
    await assert.rejects(withLeanServer(root, run, 150), /timed out.*150 ms/);
    // Killing just the shell leaves the worker holding both output pipes.
    await writeFile(lake, "#!/bin/sh\nsleep 8\nexit 0\n");
    await assert.rejects(withLeanServer(root, run, 150), /timed out.*150 ms/);
  } finally {
    process.env.PATH = path;
    await rm(root, { recursive: true, force: true });
  }
});
