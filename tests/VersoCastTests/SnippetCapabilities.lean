/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast
public import VersoCast.Manual
public import VersoCast.Highlighting
meta import Vir.Attributes

/-! VIR exports for embedding Verso content: `render` and `renderBlocks` with
either chrome, `renderInlines`, `Renderers.renderLink?`, the zero-specificity
stylesheet, Verso's token classes, `styles.part` containers, and token hovers. -/

public section
namespace VersoCastTests.SnippetCapabilities
open Verso Verso.Doc VersoCast Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private def sampleHighlight : SubVerso.Highlighting.Highlighted :=
  .seq #[
    .token { kind := .keyword none none none, content := "theorem" },
    .text " ",
    .token { kind := .const `Nat.add "Nat → Nat → Nat" (some "Addition of natural numbers.") true none,
             content := "Nat.add" },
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
  .code "plain block",
  -- An adapter container: Manual renders a paragraph group as a `div`.
  .other { name := `Verso.Genre.Manual.Block.paragraph, data := .null }
    #[.para #[.text "Grouped one"], .para #[.text "Grouped two"]]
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
def renderDocument (bare : Bool) : ReactM Node := do
  let styles ← Renderer.Styles.create
  let renderers ← linkRenderers styles
  Renderer.render styles samplePart { chrome := if bare then .bare else .document } renderers

@[vir_export]
def renderBlocks (bare : Bool) : ReactM Node := do
  let styles ← Renderer.Styles.create
  let renderers ← linkRenderers styles
  Renderer.renderBlocks styles sampleBlocks { chrome := if bare then .bare else .document } renderers

/-- The blocks with `hooks := none`: static code, without hover markup. -/
@[vir_export]
def renderStatic : ReactM Node := do
  let styles ← Renderer.Styles.create
  let renderers ← Manual.createRenderers styles none
  Renderer.renderBlocks styles sampleBlocks { chrome := .bare } renderers

@[vir_export]
def renderInlines : ReactM Node := do
  let styles ← Renderer.Styles.create
  let renderers ← linkRenderers styles
  let inlines : Array (Inline Genre.Manual) := #[
    .text "Inline ",
    .link #[.text "target"] "#ref",
    .text " ",
    .link #[.text "decl"] "decl://Nat.zero",
    .footnote "f0" #[.text "Inline note"]
  ]
  Renderer.renderInlines styles inlines {} renderers

/-- A dense export: `theorem Nat.add Nat.add`, whose space and constant are
shared nodes, then a cycle and a missing token. -/
private def exportTokens : Array SubVerso.Highlighting.Token := #[
  { kind := .keyword none none none, content := "theorem" },
  { kind := .const `Nat.add "Nat → Nat → Nat" none true none, content := "Nat.add" }]

private def exportCode : Array SubVerso.Highlighting.Export.Highlighted := #[
  .token 0, .text " ", .token 1, .seq #[0, 1, 2, 1, 2],
  .seq #[3, 4],
  .token 7]

@[vir_export]
def renderExport (root : String) : ReactM Node := do
  let root := match root with | "shared" => 3 | "cycle" => 4 | _ => 5
  match ← Highlighting.renderExport exportTokens exportCode root with
  | some node => jsx%{<code className="hl lean">{pure node}</code>}
  | none => jsx%{<span>none</span>}

/-- A long line in a narrow block, so its `pre` scrolls and a hover must
escape it: `x : Nat`, a hole and a keyword without docs, then `Nat.add`. -/
private def wideLine : SubVerso.Highlighting.Highlighted :=
  .seq #[
    .token { kind := .var ⟨`x⟩ "Nat" none, content := "x" },
    .text " ",
    .token { kind := .wildcard "Nat → Nat" none, content := "_" },
    .text " ",
    .token { kind := .keyword none none none, content := "by" },
    .text (String.ofList (List.replicate 30 ' ')),
    .token { kind := .const `Nat.add "Nat → Nat → Nat" (some "Addition of natural numbers.") true none,
             content := "Nat.add" }]

/-- A click records the clicked constant on `<body>`, as a host opening its
declaration would. -/
private def inspectHooks : Highlighting.Hooks where
  activate? := fun token => match token.kind with
    | .const name .. => some <| Browser.DomM.toRuntime do
      let some body := Js.Nullable.toOption
          (← Browser.Document.querySelector (← Browser.Document.current) (← js#"body")) | return
      Browser.Element.setAttribute body (← js#"data-inspected") (← JsValue.ofString name.toString)
    | _ => none

/-- Manual blocks with hovers (a code block and an inline name), and an export
drawn by `Highlighter.codeExport`, for Chromium. -/
@[vir_export]
def HoverView : ReactM (FunctionComponent Props) := do
  let styles ← Renderer.Styles.create
  let renderers ← Manual.createRenderers styles (some inspectHooks)
  -- A host hover may use hooks: it renders in its own component.
  let highlighter ← Highlighting.Highlighter.create { inspectHooks with
    hover := fun token => do
      let id ← Hooks.useId
      let some content ← Highlighting.hoverContent Highlighting.plainDocs token.kind | return none
      return some (← jsx%{<span data-host-hover={id}>{pure content}</span>}) }
  let blocks : Array (Block Genre.Manual) := #[
    .other { name := `Verso.Genre.Manual.InlineLean.Block.lean,
             data := .arr #[Lean.toJson wideLine, .null, .null, .null] } #[],
    .para #[.text "Inline ",
      .other { name := `Verso.Genre.Manual.InlineLean.Inline.name,
               data := Lean.toJson sampleHighlight } #[]]]
  FunctionComponent.ofLean fun (_ : Props) => do
    let some exported ← highlighter.codeExport exportTokens exportCode 3 | jsx%{<span>none</span>}
    jsx%{<div id="hover-host" style={← js%{ "width" := (← js#"320px") }}>
      {Renderer.renderBlocks styles blocks { chrome := .bare } renderers}
      <pre id="exported">{pure exported}</pre></div>}

end VersoCastTests.SnippetCapabilities
