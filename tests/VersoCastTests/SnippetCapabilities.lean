/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast
public import VersoCast.Manual
public import VersoCast.Highlighting
import VersoCast.Highlighting.Markdown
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

/-- The blocks with `Highlighter.plain`: static code, without hover markup. -/
@[vir_export]
def renderStatic : ReactM Node := do
  let styles ← Renderer.Styles.create
  let renderers ← Manual.createRenderers styles (some .plain)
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

/-- Repeated subtrees restart sibling keys but continue the occurrence table.
Both string classes come from the same token constructor. -/
@[vir_export]
def nestedStrings : ReactM Node := do
  let highlighter ← Highlighting.Highlighter.create
  let some node ← highlighter.codeExport
    #[{ kind := .str none false, content := "a" }, { kind := .str none true, content := "b" }]
    #[.token 0, .token 1, .seq #[0, 1], .seq #[2, 2]] 3 | return ← Node.text (← js#"")
  return node

/-- A long line in a narrow block, so its `pre` scrolls and a hover must
escape it: `x : Nat`, a hole and a keyword without docs, then an editable name.
Variant 1 revises the docstring. Variant 2 replaces the constant with a local. -/
private def wideLine (variant : Float) : SubVerso.Highlighting.Highlighted :=
  .seq #[
    .token { kind := .var ⟨`x⟩ "Nat" none, content := "x" },
    .text " ",
    .token { kind := .wildcard "Nat → Nat" none, content := "_" },
    .text " ",
    .token { kind := .keyword none none none, content := "by" },
    .text (String.ofList (List.replicate 30 ' ')),
    if variant == 2 then
      .token { kind := .var ⟨`add⟩ "Nat → Nat → Nat" none, content := "add" }
    else
      .token { kind := .const `Nat.add "Nat → Nat → Nat"
                 (some (if variant == 1 then "Addition, revised." else "Addition of natural numbers.")) true none,
               content := "Nat.add" }]

/-- A click records the clicked constant on `<body>`, as a host opening its
declaration would, and counts the actions. -/
private def inspectHooks : Highlighting.TokenHooks where
  activate? := fun token => match token.kind with
    | .const name .. => some <| Browser.DomM.toRuntime do
      let some body := Js.Nullable.toOption
          (← Browser.Document.querySelector (← Browser.Document.current) (← js#"body")) | return
      Browser.Element.setAttribute body (← js#"data-inspected") (← JsValue.ofString name.toString)
      let count ← match Js.Nullable.toOption (← Browser.Element.getAttribute body (← js#"data-actions")) with
        | some text => pure ((← JsValue.toString text).toNat?.getD 0)
        | none => pure 0
      Browser.Element.setAttribute body (← js#"data-actions") (← JsValue.ofString (toString (count + 1)))
    | _ => none

/-- Manual blocks with hovers (a code block and an inline name), and an export
drawn by `Highlighter.codeExport`, all through one highlighter, for Chromium. -/
private def hoverView (portalTarget? : Option Browser.Element) : ReactM (FunctionComponent Props) := do
  let styles ← Renderer.Styles.create
  -- A host hover may use hooks: it renders in its own component.
  let highlighter ← Highlighting.Highlighter.create { inspectHooks with
    hover := fun token => do
      let id ← Hooks.useId
      let some content ← Highlighting.hoverContent Highlighting.plainDocs token.kind | return none
      if portalTarget?.isSome then
        return some (← jsx%{<div data-host-hover={id}><p>{pure content}</p></div>})
      return some (← jsx%{<span data-host-hover={id}>{pure content}</span>}) }
      (portalTarget? := portalTarget?)
  let renderers ← Manual.createRenderers styles (some highlighter)
  let variantKey ← js#"variant"
  let blocks (variant : Float) : Array (Block Genre.Manual) := #[
    .other { name := `Verso.Genre.Manual.InlineLean.Block.lean,
             data := .arr #[Lean.toJson (wideLine variant), .null, .null, .null] } #[],
    .para #[.text "Inline ",
      .other { name := `Verso.Genre.Manual.InlineLean.Inline.name,
               data := Lean.toJson sampleHighlight } #[]]]
  FunctionComponent.ofLean fun (props : Props) => do
    let variant ← match ← Js.cast? (target := Js Float) (← Js.Object.get props variantKey) with
      | some value => JsValue.toFloat value
      | none => pure 0
    let some exported ← highlighter.codeExport exportTokens exportCode 3 | jsx%{<span>none</span>}
    jsx%{<div className="hover-host" style={← js%{ "width" := (← js#"320px") }}>
      {Renderer.renderBlocks styles (blocks variant) { chrome := .bare } renderers}
      <pre className="exported">{pure exported}</pre></div>}

@[vir_export]
def HoverView : ReactM (FunctionComponent Props) := hoverView none

@[vir_export]
def PortalView (target : Browser.Element) : ReactM (FunctionComponent Props) :=
  hoverView (some target)

@[vir_export]
def markdownView (target : Browser.Element) (math : FunctionComponent Props) :
    ReactM (FunctionComponent Props) := do
  let styles ← Renderer.Styles.create
  let highlighter ← Highlighting.Highlighter.create {
    hover := ← Highlighting.createMarkdownHover styles (some math)
  } (portalTarget? := some target)
  FunctionComponent.ofLean fun (props : Props) => do
    let some text ← Js.cast? (target := Js.String) (← Js.Object.get props (← js#"source"))
      | return ← Node.text (← js#"")
    let doc ← JsValue.toString text
    highlighter.code (.token {
      kind := .const `Nat.add "Nat.add : Nat → Nat → Nat" (some doc) true none, content := "Nat.add" })

/-- A host's live hover component can fail independently of the token tree. -/
@[vir_export]
def protectedCode (boundary host : FunctionComponent Props) : ReactM Node := do
  let highlighter ← Highlighting.Highlighter.create {
    hover := fun token => do
      let props ← js%{ "text" := (← JsValue.ofString token.content) }
      return some (← Node.functionComponent host props (← Js.Array.empty))
  } (boundary? := some boundary)
  highlighter.code sampleHighlight

/-- Qualified constant and plain keyword for testing `TokenHooks.renderContent?`
and `TokenHooks.activateAt?` across both `code` and `codeExport`. -/
private def qualifiedTokens : Array SubVerso.Highlighting.Token := #[
  { kind := .keyword none none none, content := "theorem" },
  { kind := .const `Mathlib.Algebra.foo "Nat → Nat" (some "Qualified helper.") true none,
    content := "Mathlib.Algebra.foo" }]

private def qualifiedHighlight : SubVerso.Highlighting.Highlighted :=
  .seq #[.token qualifiedTokens[0]!, .text " ", .token qualifiedTokens[1]!]

private def qualifiedExportCode : Array SubVerso.Highlighting.Export.Highlighted := #[
  .token 0, .text " ", .token 1, .seq #[0, 1, 2]]

private def splitQualified (text : String) : Option (String × String) :=
  match text.splitOn "." |>.reverse with
  | tail :: rest@(_ :: _) => some (String.intercalate "." rest.reverse ++ ".", tail)
  | _ => none

/-- Renders qualified constants with a nested muted namespace span and records
the activated token's outer DOM element on `<body>`. -/
@[vir_export]
def CustomTokenView : ReactM (FunctionComponent Props) := do
  let highlighter ← Highlighting.Highlighter.create {
    renderContent? := fun token => do
      match token.kind, splitQualified token.content with
      | .const .., some (prefixText, tail) =>
        let ns ← jsx%{<span key="ns" className="bp_decl_namespace">{ProofWidgets.Html.text prefixText}</span>}
        return some (← Node.fragment (← Js.Object.empty)
          (← Js.Array.ofArray #[ns, ← Node.text (← JsValue.ofString tail)]))
      | _, _ => return none
    -- Also set `activate?` to verify `activateAt?` takes precedence.
    activate? := fun token => match token.kind with
      | .const .. => some <| Browser.DomM.toRuntime do
        let some body := Js.Nullable.toOption
            (← Browser.Document.querySelector (← Browser.Document.current) (← js#"body")) | return
        Browser.Element.setAttribute body (← js#"data-shadowed-activate") (← js#"ran")
      | _ => none
    activateAt? := fun token => match token.kind with
      | .const name .. => some fun element => Browser.DomM.toRuntime do
        let some body := Js.Nullable.toOption
            (← Browser.Document.querySelector (← Browser.Document.current) (← js#"body")) | return
        let empty ← js#""
        let attrOrEmpty (attr : Js.String) : Browser.DomM Js.String := do
          pure ((Js.Nullable.toOption (← Browser.Element.getAttribute element attr)).getD empty)
        Browser.Element.setAttribute body (← js#"data-activated-name") (← JsValue.ofString name.toString)
        Browser.Element.setAttribute body (← js#"data-activated-index") (← attrOrEmpty (← js#"data-verso-token-index"))
        Browser.Element.setAttribute body (← js#"data-activated-token") (← attrOrEmpty (← js#"data-verso-token"))
        Browser.Element.setAttribute body (← js#"data-activated-class") (← attrOrEmpty (← js#"class"))
        let count ← match Js.Nullable.toOption (← Browser.Element.getAttribute body (← js#"data-activated-count")) with
          | some text => pure ((← JsValue.toString text).toNat?.getD 0)
          | none => pure 0
        Browser.Element.setAttribute body (← js#"data-activated-count") (← JsValue.ofString (toString (count + 1)))
      | _ => none
  }
  FunctionComponent.ofLean fun (_ : Props) => do
    let direct ← highlighter.code qualifiedHighlight
    let some exported ← highlighter.codeExport qualifiedTokens qualifiedExportCode 3 | jsx%{<span>none</span>}
    jsx%{<div className="vir-verso-bare custom-tokens">
      <pre className="direct-custom">{pure direct}</pre>
      <pre className="exported-custom">{pure exported}</pre></div>}

end VersoCastTests.SnippetCapabilities
