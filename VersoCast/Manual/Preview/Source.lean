/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public meta import Verso.Doc.Concrete
public meta import VersoCast.RenderPath

/-!
# Source positions to render paths

Maps a source position to the renderer address of the block or heading that
contains it, using the source syntax Verso retains for a finished document.
-/

public meta section
namespace VersoCast.Manual.Preview.Source
open Lean Verso.Doc.Elab

private def contains (stx : Syntax) (pos : String.Pos.Raw) : Bool :=
  -- Elaborated block terms carry noncanonical synthetic ranges from `withRef`.
  match stx.getRange? (canonicalOnly := false) with
  | some range => range.start ≤ pos && pos < range.stop
  | none => false

/-- The enclosing top-level block or heading of `pos`, as a `RenderPath`.
`FinishedPart.toSyntax` keeps block and part indices, so these addresses match
the evaluated document's. Nested list or directive content selects its
enclosing block; an included document selects its inclusion's heading.
Positions between blocks or outside the document have no focus. -/
partial def focusAt (part : FinishedPart) (pos : String.Pos.Raw)
    (path : String := RenderPath.root) : Option String := do
  match part with
  | .included name =>
    if contains name.raw pos then some (RenderPath.heading path) else none
  | .mk _ title _ _ _ blocks children _ =>
    if contains title pos then return RenderPath.heading path
    for (block, index) in blocks.zipIdx do
      if contains block.raw pos then
        return RenderPath.child path "block" index
    for (child, index) in children.zipIdx do
      if let some found := focusAt child pos (RenderPath.child path "part" index) then
        return found
    none

/-- The focus in a module's finished Verso document, from its final environment. -/
def focusIn (env : Environment) (text : FileMap) (pos : Lsp.Position) : Option String :=
  let source := Verso.Doc.Concrete.docEnvironmentExt.getState env
  let finished := source.partState.partContext.toPartFrame.close text.source.rawEndPos
  focusAt finished (text.lspPosToUtf8Pos pos)

end VersoCast.Manual.Preview.Source
