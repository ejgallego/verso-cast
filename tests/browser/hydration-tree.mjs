// Server and client must build the same tree, so both import it from here.
// The second mount sits under Suspense, which React hydrates in a later pass
// than the rest of the root.
export function selectiveTree(React, { Boundary, HydrationRoot }) {
  const h = React.createElement;
  const item = id => h(Boundary, { resetKey: id, name: id, staticFallback: h("i", null, id) }, h("b", null, id));
  return h(HydrationRoot, null, h("article", null, item("first"),
    h(React.Suspense, { fallback: null }, h("section", null, item("second")))));
}
