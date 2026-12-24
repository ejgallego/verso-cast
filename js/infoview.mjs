// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import React from "react";
import { EditorContext, EnvPosContext, useClientNotificationEffect, useServerNotificationEffect,
  useEvent, useRpcSession } from "@leanprover/infoview";
import { createPreviewDocument, Preview, PreviewPanel } from "./preview.mjs";

const DocumentContext = React.createContext(null);

// VIR replaces its loaded component on each package generation. Observe the
// editor above that boundary, even while there is no runtime to show a page.
function OpenDocument({ position, children }) {
  const { uri } = position;
  const editor = React.useContext(EditorContext);
  const [owner] = React.useState(() => createPreviewDocument(uri));
  const value = React.useMemo(() => ({ owner, position }), [owner, position]);
  useClientNotificationEffect("textDocument/didChange", event => {
    if (event.textDocument.uri === uri && event.contentChanges.length)
      owner.change(event.textDocument.version);
  }, [editor, uri, owner]);
  useClientNotificationEffect("textDocument/didClose", event => {
    if (event.textDocument.uri === uri) owner.close();
  }, [editor, uri, owner]);
  useServerNotificationEffect("$/lean/fileProgress", event => {
    if (event.textDocument.uri !== uri) return;
    // LeanFileProgressKind.fatalError may be the final notification.
    if (event.processing.some(range => range.kind === 2)) owner.fail(event.textDocument.version);
    else owner.progress(event.textDocument.version, event.processing.length > 0);
  }, [editor, uri, owner]);
  useEvent(editor.events.serverStopped, owner.stop, [editor, owner]);
  useEvent(editor.events.serverRestarted, owner.restart, [editor, owner]);
  return React.createElement(DocumentContext.Provider, { value }, children);
}

function ConnectedPage({ owner, position, page, panel, bridge }) {
  const { uri } = position;
  const session = useRpcSession();
  const editor = React.useContext(EditorContext);
  const [document, publish] = React.useState({ selection: null, epoch: 0, processing: "idle" });
  // Suspense can disconnect layout effects while the request stays live.
  React.useEffect(() => owner.connect(session, publish), [owner, session]);
  const reveal = React.useCallback(range => {
    editor.revealLocation({ uri, range }).catch(() => {});
  }, [editor, uri]);
  return React.createElement(Preview, { key: document.epoch, page, owner, selection: document.selection,
    panel, bridge, position, reveal, processing: document.processing,
    retry: document.processing === "failed" ? owner.refresh : undefined });
}

/** Call once at module scope. The registered VIR shell receives the original
 * widget props plus a stable pageHost for the Lean entry point. */
export function createInfoviewWidget(VirShell, panel = PreviewPanel) {
  function PageHost({ page, ...bridge }) {
    // Only the page RPCs use the header anchor. Keep the cursor for the panel.
    const { owner, position } = React.useContext(DocumentContext);
    const { uri } = position;
    const anchor = React.useMemo(() => ({ uri, line: 0, character: 0 }), [uri]);
    return React.createElement(EnvPosContext.Provider, { value: anchor },
      React.createElement(ConnectedPage, { owner, position, page, panel, bridge }));
  }

  return function Widget(props) {
    return React.createElement(OpenDocument, { key: props.pos.uri, position: props.pos },
      React.createElement(VirShell, { ...props, pageHost: PageHost }));
  };
}
