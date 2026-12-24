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

export function previewReply(uri, version) {
  const title = `page ${version}`;
  return {
    uri, version, snapshotRef: {}, hasErrors: false, sourceMapJson: '{"entries":[]}',
    documentJson: JSON.stringify({ title: [{ text: title }], titleString: title,
      metadata: null, content: [], subParts: [] }),
  };
}
