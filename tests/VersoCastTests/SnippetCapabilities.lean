/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast
public import VersoCast.Manual
public import VersoCast.Highlighting
meta import Vir.Attributes

/-! VIR exports exercising Spec v2 C1 (`renderBlocks`, `renderInlines`,
`Options.chrome := .bare`, `Options.idPrefix`), C3 (zero-specificity `:where`
theming, `color-scheme` inheritance, `data-verso-token-kind` + `.hl.lean`),
and C4 (`Renderers.renderLink?`, `renderMath` with `preludeId?`). -/

public section
namespace VersoCastTests.SnippetCapabilities
open Verso Verso.Doc VersoCast Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private def sampleHighlight : SubVerso.Highlighting.Highlighted :=
  .seq #[
    .token { kind := .keyword none none none, content := "theorem" },
    .text " ",
    .token { kind := .const `Nat.add "Nat → Nat → Nat" none true none, content := "Nat.add" },
    .text " ",
    .token { kind := .str (some "ok") false, content := "\"ok\"" },
    .text " ",
    .token { kind := .lineComment, content := "-- note" }
  ]

private def sampleBlocks : Array (Block Genre.Manual) := #[
  .para #[
    .text "See ",
    .link #[.text "local section"] "#sec-1",
    .text " and ",
    .link #[.text "custom decl"] "decl://Nat.add",
    .text " and ",
    .link #[.text "external"] "https://lean-lang.org/",
    .text " ",
    .footnote "n1" #[.text "Scoped note"],
    .text " ",
    .other { name := `Verso.Genre.Manual.InlineLean.Inline.name,
             data := Lean.toJson sampleHighlight } #[]
  ],
  .code "plain block"
]

private def samplePart : Part Genre.Manual :=
  .mk #[.text "Snippet Host"] "Snippet Host" none sampleBlocks #[]

private def linkRenderers (styles : Renderer.Styles) : ReactM (Renderer.Renderers Genre.Manual) := do
  let base ← Manual.createRenderers styles
  return { base with
    renderLink? := fun key destination children => do
      if destination.startsWith "decl://" then
        let target := (destination.drop 7).toString
        return some (← jsx%{<button key={← JsValue.ofString key} type="button"
          data-custom-link={← JsValue.ofString target}>{Js.Array.ofArray (← children ())}</button>})
      else return none
  }

@[vir_export]
def renderDocument (bare : Bool) (idPrefix : String) : ReactM (Js Node) := do
  let styles ← Renderer.Styles.create
  let renderers ← linkRenderers styles
  Renderer.render styles samplePart
    { chrome := if bare then .bare else .document, idPrefix }
    renderers

@[vir_export]
def renderBlocks (bare : Bool) (idPrefix : String) : ReactM (Js Node) := do
  let styles ← Renderer.Styles.create
  let renderers ← linkRenderers styles
  Renderer.renderBlocks styles sampleBlocks
    { chrome := if bare then .bare else .document, idPrefix }
    renderers

@[vir_export]
def renderInlines (idPrefix : String) : ReactM (Js Node) := do
  let styles ← Renderer.Styles.create
  let renderers ← linkRenderers styles
  let inlines : Array (Inline Genre.Manual) := #[
    .text "Inline ",
    .link #[.text "target"] "#ref",
    .text " ",
    .link #[.text "decl"] "decl://Nat.zero",
    .footnote "f0" #[.text "Inline note"]
  ]
  Renderer.renderInlines styles inlines { chrome := .bare, idPrefix } renderers

@[vir_export]
def renderMathPrelude (math : FunctionComponent Props) (preludeId : String) : ReactM (Js Node) := do
  let styles ← Renderer.Styles.create
  Renderer.renderMath styles "math-prelude" .inline "\\NN" #[] (some math) (some preludeId)

end VersoCastTests.SnippetCapabilities
