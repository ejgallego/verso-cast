// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import { openReactRuntime } from "../../tools/browser-runtime.mjs";

// Each bundle needs a runtime bound to its own React build.
export async function withPreviewRuntime(check) {
  const runtime = await openReactRuntime();
  try {
    return await check(onDecoded => runtime.call("VersoCastTests.PreviewClient.Page", onDecoded));
  } finally {
    runtime.dispose();
  }
}

// Small synthetic fixtures mirror the generated VIR representation. The
// reference manual uses real server output from the same native writer.
export function part(title, content = [], subParts = []) {
  return { title: [{ kind: "text", value: title }], titleString: title,
    metadata: { kind: "none" }, content, subParts };
}

export const paragraph = text => ({ kind: "para", value: [{ kind: "text", value: text }] });

export function sourceEntry(path, line) {
  const point = n => ({ line: String(n), character: "0" });
  return { path, range: { start: point(line), end: point(line + 1) } };
}

export function payload(document, entries = []) {
  return { document, sourceMap: { entries },
    documentBytes: new TextEncoder().encode(JSON.stringify(document)).length };
}

export function previewReply(uri, version) {
  return { uri, version, snapshotRef: {}, hasErrors: false, ...payload(part(`page ${version}`)) };
}
