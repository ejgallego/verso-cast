/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
public import VersoCast.Highlighting
public import VersoCast.Renderer
import VersoCast.Markdown

namespace VersoCast.Highlighting
open Lean.Vir Lean.Vir.React SubVerso.Highlighting
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private abbrev Blocks := Array (Verso.Doc.Block Verso.Doc.Genre.none)

/-- Create a `TokenHooks.hover` for a highlighter with a portal target.
Render the active token's docstring as Verso blocks with inert link labels
and optional host math. Unsupported or oversized docstrings stay verbatim.
Build once alongside the highlighter to reuse up to eight parsed strings. -/
public def createMarkdownHover (styles : Renderer.Styles)
    (mathComponent? : Option (FunctionComponent Props) := none) (maxBytes := 1024) :
    ReactM (Token → ReactM (Option Node)) := do
  -- Hover runs synchronously, even on a passing pointer. Bound both the
  -- parser input and the cache. Never retain a rendered node or DOM ref.
  let cache ← RuntimeRef.new ([] : List (String × Blocks))
  let parse (source : String) : ReactM Blocks := do
    if source.utf8ByteSize > maxBytes then return #[]
    let entries ← cache.get
    if let some (_, blocks) := entries.find? (·.1 == source) then return blocks
    let blocks := (Markdown.parseBlocks source).toOption.getD #[]
    cache.set ((source, blocks) :: entries.take 7)
    return blocks
  let renderDocs (source : String) : ReactM Node := do
    let blocks ← parse source
    if blocks.isEmpty then
      return ← jsx%{<span key="docs" className="docstring">{plainDocs source}</span>}
    let body ← Renderer.renderBlocks styles blocks { chrome := .bare, includeStylesheet := false } {
      hardLineBreaks := true
      mathComponent?
      renderLink? := fun key destination children => do
        let label ← children ()
        if label.isEmpty then return some (← plainDocs destination)
        return some (← jsx%{<span key={← JsValue.ofString key}>{Js.Array.ofArray label}</span>})
    }
    jsx%{<div key="docs" className="docstring">{pure body}</div>}
  return fun token => hoverContentWith renderDocs token.kind

end VersoCast.Highlighting
