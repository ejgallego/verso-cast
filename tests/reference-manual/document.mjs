// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.

/** One open document in one host. The host forwards events for this URI and
 * supplies a stable session in a layout effect. An RPC session can restart
 * without starting a new document epoch. A real open always starts one.
 * Only a connected generation holds an RPC session and a React setter. */
export function createPreviewDocument(uri) {
  let connection, controller, selection = null;
  let closed = false, stopped = false, processing = "idle", retry = false;
  let generation = 0;
  let epoch = 0, expectedVersion;
  let facts = {};

  function replace(retryOnIdle = false) {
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
        get notifiedAt() { return signal.aborted ? undefined : open.editedAt; },
        get minVersion() { return open.minVersion; } });
    }
    connection?.publish({ selection, epoch, processing });
  }

  function progress(version, next) {
    if (closed || stopped) return;
    if (version != null && facts.minVersion !== undefined && version < facts.minVersion) return;
    const newer = expectedVersion === undefined && Number.isSafeInteger(version) &&
      version >= 0 && (facts.minVersion === undefined || version > facts.minVersion);
    if (newer) facts.minVersion = version;
    if (!newer && !retry && (processing === next || processing === "failed")) return;
    processing = next;
    replace();
  }

  return {
    connect(session, publish) {
      const token = { session, publish };
      connection = token;
      replace(facts.editedAt !== undefined && processing === "idle");
      return () => {
        if (connection !== token) return;
        connection = undefined;
        replace();
      };
    },
    open(version) {
      epoch++;
      closed = false;
      processing = "idle";
      expectedVersion = Number.isSafeInteger(version) && version >= 0 ? version : undefined;
      facts = { minVersion: expectedVersion };
      replace();
    },
    close() {
      epoch++;
      closed = true;
      processing = "idle";
      expectedVersion = undefined;
      facts = {};
      replace();
    },
    change(version, at = performance.now()) {
      if (closed || !Number.isSafeInteger(version) || version < 0 ||
          (facts.minVersion !== undefined && version < facts.minVersion)) return;
      expectedVersion = facts.minVersion = version;
      facts.editedAt = at;
      processing = "busy";
      replace();
    },
    progress(version, busy) { progress(version, busy ? "busy" : "idle"); },
    fail(version) { progress(version, "failed"); },
    stop(reason) {
      if (!reason) return;
      stopped = true;
      processing = "idle";
      facts.editedAt = undefined;
      replace();
    },
    restart() {
      stopped = false;
      processing = "idle";
      // Matching idle can race the first reply from a restarted RPC server.
      replace(facts.editedAt !== undefined);
    },
    refresh() {
      if (processing !== "failed") return;
      processing = "idle";
      replace();
    },

    // Only the commit that displayed this page consumes the pending edit.
    commit(source, version) {
      if (!source || source !== selection || source.signal.aborted) return;
      facts.minVersion = version;
      facts.editedAt = undefined;
      retry = false;
    },
    reject(source) {
      if (source && source === selection) retry = true;
    },
  };
}
