import React from "react";
import { EditorContext, EnvPosContext, useClientNotificationEffect, useServerNotificationEffect,
  useEvent, useRpcSession } from "@leanprover/infoview";
import VirShell from "__VIR_SHELL__";
import { PreviewPanel } from "./panel.mjs";

// The registered module composes the public VIR shell with a native owner.
// No copied shell, Wasm-dependent cleanup, or global "latest snapshot" callback.
export function ReferencePage({ uri, ...bridge }) {
  const position = React.useMemo(() => ({ uri, line: 0, character: 0 }), [uri]);
  return React.createElement(EnvPosContext.Provider, { value: position },
    React.createElement(PageAtUri, { key: uri, uri, ...bridge }));
}

function PageAtUri({ uri, position, decode, view, locate, debugPanel }) {
  const session = useRpcSession();
  const editor = React.useContext(EditorContext);
  const owner = React.useRef(null);
  const [processing, setProcessing] = React.useState(false);
  const [version, setVersion] = React.useState(undefined);
  const [refresh, setRefresh] = React.useState(0);
  const [stopped, setStopped] = React.useState(false);
  const [selection, setSelection] = React.useState(null);
  // When the latest edit was observed, for timing edit → content.
  const editedAt = React.useRef(undefined);
  const invalidate = () => {
    owner.current?.abort();
    setSelection(null);
  };
  useClientNotificationEffect("textDocument/didChange", event => {
    if (event.textDocument.uri !== uri || event.contentChanges.length === 0) return;
    editedAt.current = performance.now();
    invalidate();
    setVersion(event.textDocument.version);
    setProcessing(true);
  }, [uri]);
  useServerNotificationEffect("$/lean/fileProgress", event => {
    if (event.textDocument.uri !== uri) return;
    const busy = event.processing.length > 0;
    if (busy && owner.current && !owner.current.signal.aborted) {
      invalidate();
      // Preserve the invalidation even when React batches busy + finished back
      // to processing=false. Repeated busy notifications do not refresh again.
      setRefresh(value => value + 1);
    }
    setProcessing(busy);
  }, [uri]);
  // The infoview republishes the server state often, edits included: a reason
  // when it has stopped, undefined while it runs. Only a reason stops the preview.
  useEvent(editor.events.serverStopped, reason => {
    if (!reason) { setStopped(false); return; }
    invalidate(); setStopped(true);
  }, [uri]);
  useEvent(editor.events.serverRestarted, () => {
    invalidate(); setStopped(false); setProcessing(false); setVersion(undefined);
    setRefresh(value => value + 1);
  }, [uri]);
  React.useLayoutEffect(() => {
    if (processing || stopped) return;
    const controller = new AbortController();
    owner.current = controller;
    const notifiedAt = editedAt.current;
    editedAt.current = undefined;
    setSelection(Object.freeze({ session, uri, expectedVersion: version, signal: controller.signal, notifiedAt }));
    return () => { controller.abort(); owner.current = null; };
  }, [session, uri, version, processing, stopped, refresh]);
  // Highlight a block's source range in the editor, from a double-click in the preview.
  const reveal = React.useCallback(range => { editor.revealLocation({ uri, range }).catch(() => {}); }, [editor, uri]);
  return React.createElement(PreviewPanel, { selection, position, decode, view, locate, debugPanel, reveal });
}

export default function Widget(props) {
  return React.createElement(VirShell, { ...props, pageHost: ReferencePage });
}
