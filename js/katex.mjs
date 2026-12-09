import { createElement, useMemo } from "react";

// Optional leaf: the caller owns the KaTeX bundle, CSS/fonts and source policy.
// Create once, then pass this stable component to Renderers.mathComponent?.
// Optional `preludeFor(preludeId)` returns a TeX macro prelude prepended to the
// formula source (using the same prepend rule as static pages).
export function createMathComponent(katex, options = {}) {
  const preludeFor = typeof options?.preludeFor === "function" ? options.preludeFor : null;
  return function MathFormula({ source, preludeId, children: _children, ...attributes }) {
    const displayMode = attributes["data-verso-math-mode"] === "display";
    const resolvedPreludeId = preludeId ?? attributes["data-verso-math-prelude"];
    const html = useMemo(() => {
      const prelude = preludeFor && resolvedPreludeId != null
        ? (preludeFor(resolvedPreludeId) ?? "")
        : "";
      const input = prelude ? `${prelude}\n${source}` : source;
      return katex.renderToString(input, {
        displayMode,
        output: "htmlAndMathml",
        throwOnError: false,
        trust: false,
        // KaTeX mutates this object for definitions. Never share it across leaves.
        macros: {},
      });
    }, [source, displayMode, resolvedPreludeId]);
    // Only KaTeX-produced HTML enters this boundary; not caller-provided markup.
    // Producing content during render also makes this leaf usable by React SSR.
    return createElement("span", { ...attributes, dangerouslySetInnerHTML: { __html: html } });
  };
}
