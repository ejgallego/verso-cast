// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.

// An edit must invalidate the old selection even when it cannot be timed.
export function browserNow() {
  try { return performance.now(); }
  catch { return undefined; }
}

export function acceptsVersion(selection, version) {
  return Number.isSafeInteger(version) && version >= 0 &&
    (selection.expectedVersion === undefined || version === selection.expectedVersion) &&
    (selection.minVersion === undefined || version >= selection.minVersion);
}

/** One open document in one host. The host forwards events for this URI and
 * connects a stable session for the lifetime of each generation. An RPC session can restart
 * without starting a new document epoch. Closing ends the current epoch.
 * Only a connected generation holds an RPC session and a React setter. */
export function createPreviewDocument(uri) {
  let connection, controller, selection = null;
  let closed = false, stopped = false, processing = "idle", retry = "none";
  let generation = 0;
  let epoch = 0, expectedVersion;
  let facts = {};

  function replace(retryOnIdle = "none") {
    const turn = ++generation;
    const old = controller;
    controller = undefined;
    selection = null;
    retry = retryOnIdle;
    old?.abort();
    if (generation !== turn) return; // A synchronous abort listener replaced us.
    if (connection && !closed && !stopped && processing === "idle") {
      controller = new AbortController();
      // Replacing a decoder retains this selection. Its lower bound can
      // advance on commit, but cannot follow a later open of the same URI.
      const open = facts;
      const { signal } = controller;
      selection = Object.freeze({ uri, session: connection.session, expectedVersion, signal,
        get notifiedAt() { return signal.aborted ? undefined : open.edit?.at; },
        get minVersion() { return open.minVersion; } });
    }
    connection?.publish({ selection, epoch, processing });
  }

  function progress(version, next) {
    // vscode-lean4 has no didOpen subscription. Lean announces a new worker
    // with busy progress. A late idle alone must not reopen a closed page.
    if (closed && next !== "busy") return;
    closed = false;
    // A closing worker can still report progress. Until an edit or commit
    // confirms the new document, a new worker can start at a lower version.
    // Keep each guess separate so a retired selection retains its own floor.
    if (facts.reopening && version != null && facts.minVersion !== undefined && version !== facts.minVersion) {
      if (next !== "busy") return;
      facts = { reopening: true };
    }
    if (version != null && facts.minVersion !== undefined && version < facts.minVersion) return;
    const newer = expectedVersion === undefined && Number.isSafeInteger(version) &&
      version >= 0 && (facts.minVersion === undefined || version > facts.minVersion);
    if (newer) facts.minVersion = version;
    if (stopped) return;
    if (!newer && processing === next) {
      // A matching idle may race a restarted request. Allow one retry,
      // without turning repeated rejections and idle events into a loop.
      if (next === "idle" && retry === "pending") replace("used");
      return;
    }
    if (!newer && processing === "failed" && next === "idle") return;
    processing = next;
    replace();
  }

  return {
    connect(session, publish) {
      const token = { session, publish };
      connection = token;
      replace(facts.edit && processing === "idle" ? "pending" : "none");
      return () => {
        if (connection !== token) return;
        connection = undefined;
        replace();
      };
    },
    close() {
      epoch++;
      closed = true;
      processing = "idle";
      expectedVersion = undefined;
      facts = { reopening: true };
      replace();
    },
    change(version, at = browserNow()) {
      if (!Number.isSafeInteger(version) || version < 0 ||
          (!facts.reopening && facts.minVersion !== undefined && version < facts.minVersion)) return;
      closed = false;
      expectedVersion = version;
      facts = { minVersion: version, edit: { at } };
      processing = "busy";
      replace();
    },
    progress(version, busy) { progress(version, busy ? "busy" : "idle"); },
    fail(version) { progress(version, "failed"); },
    stop(reason) {
      // Restart File clears a worker stop without restarting the server.
      // Repeated "running" events also accompany ordinary cursor movement.
      if (!reason && !stopped) return;
      stopped = !!reason;
      processing = "idle";
      if (stopped) facts.edit = undefined;
      replace();
    },
    restart() {
      stopped = false;
      processing = "idle";
      replace(facts.edit ? "pending" : "none");
    },
    refresh() {
      if (processing !== "failed") return;
      processing = "idle";
      replace();
    },

    // Only the commit that displayed this page consumes the pending edit.
    commit(source, version) {
      if (!source || source !== selection || source.signal.aborted ||
          !acceptsVersion(source, version)) return;
      facts.reopening = false;
      facts.minVersion = version;
      facts.edit = undefined;
      retry = "none";
    },
    reject(source) {
      if (source && source === selection && retry !== "used") retry = "pending";
    },
  };
}
