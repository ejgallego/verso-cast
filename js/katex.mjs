import { createElement, useMemo } from "react";

// Optional leaf: the caller owns the KaTeX bundle, CSS/fonts and source policy.
// Create once, then pass this stable component to Renderers.mathComponent?.
// `prelude` is TeX read before every formula, such as a project's
// `\newcommand` definitions. Each formula reads it afresh, so no formula's
// own definitions reach another.
export function createMathComponent(katex, { prelude = "" } = {}) {
  return function MathFormula({ source, children: _children, ...attributes }) {
    const displayMode = attributes["data-verso-math-mode"] === "display";
    const html = useMemo(() => katex.renderToString(prelude ? `${prelude}\n${source}` : source, {
      displayMode,
      output: "htmlAndMathml",
      throwOnError: false,
      trust: false,
      // KaTeX mutates this object for definitions. Never share it across leaves.
      macros: {},
    }), [source, displayMode]);
    // Only KaTeX-produced HTML enters this boundary; not caller-provided markup.
    // Producing content during render also makes this leaf usable by React SSR.
    return createElement("span", { ...attributes, dangerouslySetInnerHTML: { __html: html } });
  };
}
