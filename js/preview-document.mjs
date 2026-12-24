// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.

// An edit must invalidate the old selection even when it cannot be timed.
function browserNow() {
  try { return performance.now(); }
  catch { return undefined; }
}

// Timing is optional. Lean checks the range of every nanosecond reading.
export const nanos = ms => Number.isFinite(ms) ? Math.round(ms * 1e6) : undefined;
export const clock = () => nanos(browserNow());

const versioned = value => Number.isSafeInteger(value) && value >= 0;
const older = (version, minimum) => minimum !== undefined && version < minimum;
const matches = (version, { minVersion, expectedVersion }) =>
  !older(version, minVersion) && (expectedVersion === undefined || version === expectedVersion);
const clean = { processing: "idle", closed: false, stopped: false, reopening: false,
  expectedVersion: undefined, minVersion: undefined, pendingEdit: false, notifiedAt: undefined };

// A retained selection continues to read its own last snapshot after
// replacement, including on same-URI reopen. Never capture the owner here.
function createSelection(uri, session, document, cause) {
  const controller = new AbortController();
  const { signal } = controller;
  const selection = Object.freeze({ uri, session, signal, cause, expectedVersion: document.expectedVersion,
    get document() { return document; },
    get minVersion() { return document.minVersion; },
    get notifiedAt() { return signal.aborted ? undefined : document.notifiedAt; } });
  return { controller, selection, awaitIdle: false, update(next) { document = next; } };
}

/** Observe one file above the replaceable VIR shell. Only frozen editor facts
 * survive disconnection. The page can ask for one more idle notification. */
export function createPreviewDocument(uri) {
  let document = Object.freeze({ ...clean, epoch: 0, revision: 0 });
  let connection, active;

  function replace(changes, cause = "progress") {
    // Even a batched busy → idle pair must retire the previous selection.
    const next = Object.freeze({ ...document, ...changes, revision: document.revision + 1 });
    document = next;
    const old = active;
    active = undefined;
    old?.controller.abort();
    if (document.revision !== next.revision || !connection) return; // Abort listeners can reenter.
    const { epoch, processing } = next;
    if (!next.closed && !next.stopped && processing === "idle")
      active = createSelection(uri, connection.session, next, cause);
    connection.publish({ selection: active?.selection ?? null, epoch, processing });
  }

  function progress(version, processing) {
    // There is no didOpen subscription. Only busy progress or an edit can
    // reopen a closed file. A closing worker can still report its old version.
    const { closed, reopening, minVersion, expectedVersion } = document;
    if (closed && processing !== "busy") return;
    const known = versioned(version);
    if (version != null && !known) return;
    const newWorker = reopening && known && minVersion !== undefined && version !== minVersion;
    if (newWorker && processing !== "busy") return;
    if (!newWorker && known && older(version, minVersion)) return;
    // Leave a pending edit and its single retry intact on unrelated idle.
    if (known && processing === "idle" && !matches(version, document)) return;
    // A newer worker can be the first evidence of a missed didChange.
    // The superseded edit's exact version and timing no longer apply.
    const advance = known && (newWorker || minVersion === undefined || version > minVersion);
    const facts = advance && expectedVersion !== undefined
      ? { minVersion: version, expectedVersion: undefined, pendingEdit: false, notifiedAt: undefined }
      : { minVersion: advance ? version : minVersion };
    // Only a restart can resume requests. Keep new version evidence without
    // changing the stopped panel or superseding its pending publication.
    if (document.stopped) {
      if (advance || closed)
        document = Object.freeze({ ...document, closed: false, ...facts });
      return;
    }
    if (!advance && document.processing === processing) {
      if (active?.awaitIdle) replace({}, "retry");
      return;
    }
    if (!advance && document.processing === "failed" && processing === "idle") return;
    replace({ closed: false, processing, ...facts });
  }

  return {
    connect(session, publish) {
      const token = { session, publish };
      connection = token;
      replace({}, "resume");
      return () => {
        if (connection !== token) return;
        connection = undefined;
        replace({});
      };
    },
    close() {
      replace({ ...clean, stopped: document.stopped, epoch: document.epoch + 1, closed: true, reopening: true });
    },
    change(version, at = browserNow()) {
      if (!versioned(version) || (!document.reopening && older(version, document.minVersion))) return;
      replace({ closed: false, reopening: false, processing: "busy",
        expectedVersion: version, minVersion: version, pendingEdit: true,
        notifiedAt: Number.isFinite(at) ? at : undefined });
    },
    progress(version, busy) { progress(version, busy ? "busy" : "idle"); },
    fail(version) { progress(version, "failed"); },
    stop(reason) {
      // Restart File clears a worker stop. Other "running" events are cursor noise.
      if (!reason && !document.stopped) return;
      replace({ stopped: !!reason, processing: "idle",
        ...(reason && { pendingEdit: false, notifiedAt: undefined }) });
    },
    restart() { replace({ stopped: false, processing: "idle" }, "resume"); },
    refresh() {
      if (document.processing === "failed") replace({ processing: "idle" });
    },
    retryOnIdle(source) {
      if (active && source === active.selection) active.awaitIdle = true;
    },
    commit(source, version) {
      // A layout effect may belong to a retired request, even for the same
      // file and version. Identity checks both the epoch and request revision.
      if (!active || source !== active.selection || source.signal.aborted ||
          !versioned(version) || !matches(version, document)) return;
      active.awaitIdle = false;
      if (version === document.minVersion && !document.pendingEdit && !document.reopening) return;
      document = Object.freeze({ ...document, minVersion: version,
        reopening: false, pendingEdit: false, notifiedAt: undefined });
      active.update(document);
    },
  };
}
