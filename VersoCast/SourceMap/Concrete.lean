/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public meta import Verso.Doc.Concrete
public meta import VersoCast.SourceMap
public meta import VersoCast.RenderPath

/-!
# Source maps from Verso's retained syntax

Builds a `SourceMap` from the finished document Verso keeps in a module's
environment. Ported from the Blueprint preview prototype's cursor lookup.
-/

public meta section
namespace VersoCast.SourceMap.Concrete
open Lean Verso.Doc.Elab

private def entry? (text : FileMap) (path : String) (stx : Syntax) : Option SourceMap.Entry := do
  -- Elaborated block terms carry noncanonical synthetic ranges from `withRef`.
  let range ← stx.getRange? (canonicalOnly := false)
  let position (pos : String.Pos.Raw) : SourcePosition :=
    let lsp := text.utf8PosToLspPos pos
    { line := lsp.line, character := lsp.character }
  return { path, start := position range.start, stop := position range.stop }

/-- Entries for a part and its descendants, in source order. `FinishedPart.toSyntax`
keeps block and part indices, so these paths match the evaluated document's.
A part's heading is its selection syntax: the first field spans the whole part.
An included document maps its inclusion to its heading, never foreign ranges. -/
partial def entries (text : FileMap) (part : FinishedPart) (path : String := RenderPath.root)
    (acc : Array SourceMap.Entry := #[]) : Array SourceMap.Entry :=
  match part with
  | .included name => acc ++ (entry? text (RenderPath.heading path) name.raw).toArray
  | .mk _ title _ _ _ blocks children _ =>
    let acc := acc ++ (entry? text (RenderPath.heading path) title).toArray
    let acc := blocks.zipIdx.foldl (init := acc) fun acc (block, index) =>
      acc ++ (entry? text (RenderPath.child path "block" index) block.raw).toArray
    children.zipIdx.foldl (init := acc) fun acc (child, index) =>
      entries text child (RenderPath.child path "part" index) acc

/-- The source map of a module's Verso document, from its final environment. -/
def ofEnvironment (env : Environment) (text : FileMap) : SourceMap :=
  let source := Verso.Doc.Concrete.docEnvironmentExt.getState env
  { entries := entries text (source.partState.partContext.toPartFrame.close text.source.rawEndPos) }

end VersoCast.SourceMap.Concrete
