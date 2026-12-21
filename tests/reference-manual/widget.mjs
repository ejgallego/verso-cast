import React from "react";
import { EditorContext, EnvPosContext, useClientNotificationEffect, useServerNotificationEffect,
  useEvent, useRpcSession } from "@leanprover/infoview";
import { createPreviewDocument, Preview } from "verso-cast/preview";
import VirShell from "__VIR_SHELL__";
import { PanelView } from "./panel.mjs";

const DocumentOwner = React.createContext(null);

function ReferencePage({ uri, ...bridge }) {
  const position = React.useMemo(() => ({ uri, line: 0, character: 0 }), [uri]);
  return React.createElement(EnvPosContext.Provider, { value: position },
    React.createElement(PageAtUri, { key: uri, uri, ...bridge }));
}

function PageAtUri({ uri, position, page: Page, ...bridge }) {
  const session = useRpcSession();
  const editor = React.useContext(EditorContext);
  const owner = React.useContext(DocumentOwner);
  const [page, setPage] = React.useState({ selection: null, epoch: 0 });
  // A Suspense hide disconnects layout effects while the request stays live.
  React.useEffect(() => owner.connect(session, setPage), [owner, session]);
  const reveal = React.useCallback(range => { editor.revealLocation({ uri, range }).catch(() => {}); }, [editor, uri]);
  return React.createElement(Preview, { key: page.epoch, page: Page, owner, selection: page.selection,
    panel: PanelView, bridge, position, reveal, retry: page.processing === "failed" ? owner.refresh : undefined });
}

// VIR replaces its loaded component on each package generation. Observe the
// editor above that boundary, even while there is no runtime to show a page.
function OpenDocument({ uri, children }) {
  const editor = React.useContext(EditorContext);
  const [owner] = React.useState(() => createPreviewDocument(uri));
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
  return React.createElement(DocumentOwner.Provider, { value: owner }, children);
}

export default function Widget(props) {
  const uri = props.pos.uri;
  return React.createElement(OpenDocument, { key: uri, uri },
    React.createElement(VirShell, { ...props, pageHost: ReferencePage }));
}
