/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module

public import Verso.Doc
import Verso.Markdown.HeaderMapping
import Lean.Data.Markdown

/-! Convert Lean's parsed Markdown directly to genre-independent Verso blocks.
Keep the parser and its source slices private to this module. -/
namespace VersoCast.Markdown
open Verso.Doc
variable {g : Genre} {s : String.Slice}

private partial def toInline : Lean.Markdown.Inline s → Except String (Inline g)
  | .text t | .escape _ t => pure (.text t.copy)
  | .entity _ value => pure (.text value)
  | .softBreak _ => pure (.text "\n")
  | .hardBreak .. => pure (.linebreak "\n")
  | .code _ content _ => pure (.code content.text)
  | .italic _ xs _ => .emph <$> xs.mapM toInline
  | .bold _ xs _ => .bold <$> xs.mapM toInline
  | .link _ xs _ target => do return .link (← xs.mapM toInline) target.destination
  | .autolink _ url _ email =>
    let text := url.copy
    pure (.link #[.text text] (if email then "mailto:" ++ text else text))
  | .math _ content _ display =>
    pure (.math (if display then .display else .inline) content.text)
  | .html .. => throw "Raw HTML in Markdown"
  | .image .. => throw "Image in Markdown"

private partial def toBlocks (input : Array (Lean.Markdown.Block s)) :
    Except String (Array (Block g)) := do
  let mut blocks := #[]
  let mut headers : Verso.Markdown.HeaderMapping := []
  for block in input do
    match block with
    | .paragraph xs => blocks := blocks.push (.para (← xs.mapM toInline))
    | .atxHeading level _ xs _ | .setextHeading level xs _ =>
      -- Like VersoManual's strongEmphHeaders', relative to the first heading.
      let (depth, next) := headers.addHeader level
      headers := next
      let title ← xs.mapM toInline
      blocks := blocks.push (.para #[if depth == 0 then .bold title else .emph title])
    | .fencedCode _ _ _ lines | .indentedCode lines =>
      let code := lines.foldl (fun acc line => (acc ++ line.text).push '\n') ""
      blocks := blocks.push (.code code)
    | .blockquote _ children => blocks := blocks.push (.blockquote (← toBlocks children))
    | .list kind _ items =>
      let entries ← items.mapM fun item => do
        let .listItem _ children := item | throw "Expected a Markdown list item"
        return ListItem.mk (← toBlocks children)
      blocks := blocks.push (match kind with
        | .bullet _ => .ul entries
        | .ordered start _ => .ol start entries)
    | .linkRefDef _ => continue -- Lean already resolved references in the inline pass.
    | .listItem .. => throw "Markdown list item outside a list"
    | .html .. => throw "Raw HTML in Markdown"
    | .thematicBreak .. => throw "Thematic break in Markdown"
  return blocks

/-- Parse a Markdown docstring, including dollar-delimited math, into ordinary
Verso blocks. Headings become emphasized paragraphs and code stays verbatim.
Link destinations are unvalidated. Apply the host's link policy before
turning a destination into a navigable link. Raw HTML, images
and thematic breaks return an error so callers can show the original source. -/
public def parseBlocks (markdown : String) : Except String (Array (Block g)) :=
  toBlocks (Lean.Markdown.parseDocument markdown.toSlice (extensions := { latexMath := true }))

end VersoCast.Markdown
