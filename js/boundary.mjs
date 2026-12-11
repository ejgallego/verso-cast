// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.

/** An error boundary for host components, with a cancellation signal for their work.
 *
 * `createBoundary(React, options)` takes the host's React, so one module serves
 * React 18 (the VS Code Infoview), React 19 and `preact/compat` (static sites).
 * Create it once per runtime and pass `Boundary` to Cast's renderers.
 *
 * `<Boundary resetKey name inline staticFallback>{child}</Boundary>`:
 * - **Errors.** A child that throws while rendering, or in a lifecycle method,
 *   shows the fallback in its place; the rest of the document stays. Changing
 *   `resetKey` or calling `retry` renders the child again.
 * - **Signal.** `useBoundarySignal()` gives the child an `AbortSignal` that aborts
 *   when the boundary unmounts, when its child fails, and when `resetKey` changes.
 *   A changed signal is a new value, so effects that list it re-run: start work
 *   in an effect, pass it the signal, and list the signal in its dependencies.
 *   Outside a boundary the hook returns `null`.
 * - **Server rendering.** On the server, and in the first render of a hydrated
 *   root, the boundary renders `staticFallback`, or nothing, so client-only
 *   components never run there and hydration matches the server's markup.
 *   Client roots render the child straight away.
 *
 * Options:
 * - `fallback({ error, name, inline, retry })` replaces the default fallback,
 *   an inline `[role="alert"]` (`span` when `inline`, else `div`) that Cast's
 *   stylesheet styles through `[data-verso-kind="host-error"]`.
 * - `onError(error, { name, resetKey, componentStack })` reports a caught error.
 *   React already logs caught errors in development, so the default does nothing.
 */
export function createBoundary(React, { fallback, onError } = {}) {
  const { Component, createContext, createElement, useContext, useSyncExternalStore } = React;
  const SignalContext = createContext(null);
  const showError = fallback ?? (({ name, inline, retry }) => createElement(inline ? "span" : "div",
    { role: "alert", "data-verso-kind": "host-error", "data-verso-host": name },
    `${name} failed to render. `,
    createElement("button", { type: "button", onClick: retry }, "Retry")));

  function ClientOnly({ children, staticFallback }) {
    // The server snapshot is used by server renderers and while hydrating;
    // `typeof document` covers renderers that read only the client snapshot.
    const client = useSyncExternalStore(subscribeNever, hasDocument, isServer);
    return client ? children : staticFallback ?? null;
  }

  class Boundary extends Component {
    constructor(props) {
      super(props);
      this.state = { error: null, resetKey: props.resetKey, controller: new AbortController() };
      this.retry = () => this.setState({ error: null, controller: new AbortController() });
    }

    static getDerivedStateFromProps(props, state) {
      if (Object.is(props.resetKey, state.resetKey)) return null;
      // The superseded controller is aborted once this render commits.
      return { error: null, resetKey: props.resetKey, controller: new AbortController() };
    }

    static getDerivedStateFromError(error) {
      return { error: { value: error } };
    }

    componentDidMount() {
      // StrictMode unmounts and remounts the same instance: replace the
      // signal the simulated unmount aborted.
      if (this.state.controller.signal.aborted) this.setState({ controller: new AbortController() });
    }

    componentDidUpdate(_props, previous) {
      if (previous.controller !== this.state.controller) previous.controller.abort();
    }

    componentDidCatch(error, info) {
      this.state.controller.abort();
      onError?.(error, { name: this.props.name, resetKey: this.props.resetKey,
        componentStack: info?.componentStack });
    }

    componentWillUnmount() {
      this.state.controller.abort();
    }

    render() {
      const { name = "component", inline = false, staticFallback, children } = this.props;
      if (this.state.error) {
        return showError({ error: this.state.error.value, name, inline, retry: this.retry });
      }
      return createElement(SignalContext.Provider, { value: this.state.controller.signal },
        createElement(ClientOnly, { staticFallback }, children));
    }
  }

  /** The signal of the nearest boundary, or `null` outside one. */
  const useBoundarySignal = () => useContext(SignalContext);
  return Object.freeze({ Boundary, useBoundarySignal, SignalContext });
}

const subscribeNever = () => () => {};
const hasDocument = () => typeof document !== "undefined";
const isServer = () => false;
