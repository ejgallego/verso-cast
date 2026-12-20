import React from "react";
import { usePage } from "../../js/preview.mjs";

// Controlled editor transport and keyed shell for the production native wrapper.
const listeners = new Map();
export const peer = {
  session: null,
  notify(key, event) { for (const callback of listeners.get(key) ?? []) callback(event); },
  get subscriptions() { return [...listeners.values()].reduce((n, set) => n + set.size, 0); },
};
export const EditorContext = React.createContext({ events: {
  serverStopped: "stopped", serverRestarted: "restarted",
} });
export const EnvPosContext = React.createContext(undefined);
export function useRpcSession() {
  const position = React.useContext(EnvPosContext);
  if (position.line !== 0 || position.character !== 0) throw Error("expected stable header anchor");
  return peer.session;
}
function useNotification(key, callback, dependencies) {
  React.useEffect(() => {
    let callbacks = listeners.get(key);
    if (!callbacks) listeners.set(key, callbacks = new Set());
    callbacks.add(callback);
    return () => callbacks.delete(callback);
  }, dependencies);
}
// Match vscode-lean4's subscription API. In particular it cannot forward didOpen.
export function useClientNotificationEffect(key, callback, dependencies) {
  if (key !== "textDocument/didChange" && key !== "textDocument/didClose")
    throw Error("Unsupported client notification: " + key);
  useNotification(key, callback, dependencies);
}
export const useServerNotificationEffect = useNotification;
export const useEvent = useNotification;

// These host-only checks use the native decoder fixture. The real manual
// browser suite exercises the compiled Lean page with the same host.
function FixturePage({ host, attempt, display }) {
  const state = usePage(attempt.selection, host.bridge.decode);
  return React.createElement(display, { host, state: { ...state, view: host.bridge.view } });
}

// The real shell keys its installed component by generation. During loading
// or after a runtime failure the shell can render without a page host.
export default function Shell({ pageHost, pos, generation, ...bridge }) {
  return generation == null ? null : React.createElement(pageHost, { key: generation, uri: pos.uri, page: FixturePage, ...bridge });
}
