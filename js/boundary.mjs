// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.

/** An error boundary for host components, with a cancellation signal for their work.
 *
 * `createBoundary(React, options)` takes the host's React, so one module serves
 * React 19 and `preact/compat` (static sites).
 * Create it once and pass `Boundary` to Cast's renderers.
 *
 * `<Boundary resetKey name inline attributes staticFallback component componentProps>`,
 * or with `children` in place of `component` and `componentProps`:
 * - **Component.** Supply native componentProps and keep nested values stable
 *   when inputs are unchanged. The host supplies children and attributes.
 * - **Errors.** A child that throws while rendering, or in a lifecycle method,
 *   shows the fallback in its place. A mount may supply an `errorFallback`
 *   element, such as a token's built-in hover, in place of the retry UI.
 *   The optional error reporter still runs. Changing
 *   `resetKey` renders the child again; so does `retry`, until then.
 * - **Signal.** `useBoundarySignal()` gives the child an `AbortSignal` that
 *   aborts, synchronously at commit, when the boundary unmounts, when its child
 *   fails, and when `resetKey` changes. A changed signal is a new value, so
 *   effects that list it re-run. Under StrictMode an effect may first see an
 *   aborted signal, replaced at once: check `signal.aborted` before starting
 *   work. Clean up each effect's own work too. Its inputs can change while
 *   the boundary stays live. Outside a boundary the hook returns `null`.
 * - **Server rendering.** On the server the boundary renders `staticFallback`
 *   (an element, or a function returning one), or nothing, so client-only
 *   components never run there. While hydrating server markup, the boundary
 *   repeats that render, and renders the child right after; otherwise it
 *   renders the child straight away, including in a root that has already
 *   hydrated. React tells the boundary when it hydrates, also for content
 *   under `Suspense` that hydrates later. `preact/compat` cannot: a Preact
 *   host that hydrates wraps the root's element in the `HydrationRoot` this
 *   factory returns, `hydrate(<HydrationRoot>{app}</HydrationRoot>, container)`.
 *   It is harmless under React.
 * - **Attributes.** `attributes` also reach the static and error fallbacks:
 *   a static fallback element gets those it lacks (class names join), and a
 *   component element gets them as its `attributes` prop. So source
 *   navigation and highlights keep working.
 *
 * Options:
 * - `fallback({ error, name, inline, retry, attributes })` replaces the default
 *   fallback, an `[role="alert"]` (`span` when `inline`, else `div`) that Cast's
 *   stylesheet styles through `[data-verso-kind="host-error"]`. `retry` only
 *   retries the failure it was given for.
 * - `onError(error, { name, resetKey, componentStack })` reports a caught error.
 *   An exception it throws is logged, not raised. React already logs caught
 *   errors in development, so the default does nothing.
 */
/** Attributes with the same entries: each value the same, or a plain object or
 * array (such as `style`) whose entries are the same. Nothing deeper, so any
 * value, cyclic ones included, compares in bounded time. */
function sameAttributes(a, b, depth = 1) {
  if (Object.is(a, b)) return true;
  if (depth < 0 || !plain(a) || !plain(b) || Array.isArray(a) !== Array.isArray(b)) return false;
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length &&
    keys.every(key => Object.hasOwn(b, key) && sameAttributes(a[key], b[key], depth - 1));
}

function plain(value) {
  if (value === null || typeof value !== "object") return false;
  const prototype = Object.getPrototypeOf(value);
  return prototype === Object.prototype || prototype === Array.prototype || prototype === null;
}

const unsubscribed = () => () => {};

export function createBoundary(React, { fallback, onError } = {}) {
  const { Component, cloneElement, createContext, createElement, isValidElement, useContext,
    useLayoutEffect, useRef, useState, useSyncExternalStore } = React;
  const SignalContext = createContext(null);
  const HydrationContext = createContext(null);
  const onServer = typeof document === "undefined";
  const showError = fallback ?? (({ name, inline, retry, attributes }) => createElement(inline ? "span" : "div",
    { ...attributes, role: "alert", "data-verso-kind": "host-error", "data-verso-host": name },
    `${name} failed to render. `,
    createElement("button", { type: "button", onClick: retry, "aria-label": `Retry ${name}` }, "Retry")));

  function Mounted({ component, componentProps, attributes, children }) {
    const kept = useRef(attributes);
    if (!componentProps || typeof componentProps !== "object" || Array.isArray(componentProps))
      throw new TypeError("Expected native componentProps. Rebuild the Lean program and JS boundary together.");
    // Copy only component-owned fields. The input can be shared or frozen.
    const { key: _key, ref: _ref, attributes: _attrs, children: _children,
      __proto__: _proto, ...props } = componentProps;
    // Cast builds `attributes` afresh on every render. Keep the previous object
    // while its contents are the same, so `memo` components skip renders that
    // change nothing; a changed callback is a new value and comes through.
    if (!sameAttributes(kept.current, attributes)) kept.current = attributes;
    props.attributes = kept.current;
    return createElement(component, props, children);
  }

  /** Marks its children as hydrating until its own first commit, for
   * `preact/compat`, whose `useSyncExternalStore` ignores the server snapshot.
   * Each root has its own, and it ends whether or not the root has mounts. */
  function HydrationRoot({ children }) {
    const [store] = useState(() => {
      const listeners = new Set();
      return {
        hydrating: true,
        subscribe: listener => { listeners.add(listener); return () => listeners.delete(listener); },
        end() { this.hydrating = false; for (const listener of [...listeners]) listener(); },
      };
    });
    useLayoutEffect(() => store.end(), []);
    return createElement(HydrationContext.Provider, { value: store }, children);
  }

  // Each gate asks whether its own first render hydrates: React answers with
  // the server snapshot while hydrating (also when a Suspense boundary hydrates
  // after the rest), and re-renders with the client one after.
  function Gate({ live, staticFallback }) {
    const store = useContext(HydrationContext);
    const ready = useSyncExternalStore(store ? store.subscribe : unsubscribed,
      () => !store?.hydrating, () => false);
    if (onServer || !ready) return staticFallback();
    // A pending lazy host must suspend only its own mount.
    return createElement(React.Suspense, { fallback: null }, live());
  }

  class Boundary extends Component {
    constructor(props) {
      super(props);
      this.state = { error: null, resetKey: props.resetKey, controller: new AbortController() };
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
      if (this.state.controller.signal.aborted && !this.state.error)
        this.setState({ controller: new AbortController() });
    }

    componentDidUpdate(_props, previous) {
      if (previous.controller !== this.state.controller) previous.controller.abort();
    }

    componentDidCatch(error, info) {
      this.state.controller.abort();
      try {
        onError?.(error, { name: this.props.name, resetKey: this.props.resetKey,
          componentStack: info?.componentStack });
      } catch (reportError) {
        console.error("verso-cast/boundary: onError threw", reportError);
      }
    }

    componentWillUnmount() {
      this.state.controller.abort();
    }

    render() {
      const { name = "component", inline = false, attributes, staticFallback, component, componentProps,
        children } = this.props;
      const failure = this.state.error;
      if (failure) {
        if (this.props.errorFallback != null) return this.props.errorFallback;
        const retry = () => this.setState(state => state.error === failure ?
          { error: null, controller: new AbortController() } : null);
        return showError({ error: failure.value, name, inline, retry, attributes: { ...attributes } });
      }
      const live = () => component
        ? createElement(Mounted, { component, componentProps, attributes }, children)
        : children;
      const placeholder = () => {
        const node = typeof staticFallback === "function" ? staticFallback() : staticFallback;
        if (!attributes || !isValidElement(node)) return node ?? null;
        // An element gets the attributes it lacks; a component, as `attributes`.
        return cloneElement(node, typeof node.type === "string" ? merge(attributes, node.props) : { attributes: { ...attributes } });
      };
      return createElement(SignalContext.Provider, { value: this.state.controller.signal },
        createElement(Gate, { live, staticFallback: placeholder }));
    }
  }

  /** The signal of the nearest boundary, or `null` outside one. */
  const useBoundarySignal = () => useContext(SignalContext);
  return Object.freeze({ Boundary, HydrationRoot, useBoundarySignal, SignalContext });
}

/** Navigation attributes the element lacks; class names join. */
function merge(attributes, own) {
  const added = {};
  for (const [name, value] of Object.entries(attributes)) {
    if (name === "className" && own.className) added.className = `${value} ${own.className}`;
    else if (!(name in own)) added[name] = value;
  }
  return added;
}
