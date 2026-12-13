/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Lean.Data.Lsp.BasicAux

/-!
# Source maps

Where each top-level block and heading of a document sits in its source, by
render path. A client finds the block at an editor cursor locally, so following
the cursor needs no request. `VersoCast.SourceMap.Concrete` builds a map from
the source syntax Verso retains for a finished document.
-/

public section
namespace VersoCast
open Lean (Lsp.Position Lsp.Range)

/-- The LSP range of the block or heading at a render path; its end is exclusive. -/
structure SourceMap.Entry where
  path : String
  range : Lsp.Range
  deriving BEq, Repr, Lean.ToJson, Lean.FromJson

/-- Disjoint ranges in source order, one per top-level block or heading.
Nested list or directive content belongs to its enclosing block. -/
structure SourceMap where
  entries : Array SourceMap.Entry := #[]
  deriving BEq, Repr, Inhabited, Lean.ToJson, Lean.FromJson

/-- The render path at an LSP position, or none between blocks or outside the document.
A position at a block's end, where the cursor sits while typing at the end of a
paragraph or heading, selects that block unless another starts there. -/
def SourceMap.find? (map : SourceMap) (position : Lsp.Position) : Option String :=
  let within := map.entries.find? fun { range, .. } =>
    compare position range.start != .lt && compare position range.end == .lt
  (within.orElse fun _ =>
    map.entries.find? fun { range, .. } => compare position range.end == .eq).map (·.path)

/-- Find the nearest mapped source ancestor, including the path itself.
Fragments and transparent extensions need not have DOM nodes. Only whole
path segments match, so block 1 cannot capture block 10. -/
def SourceMap.locate? (map : SourceMap) (path : String) : Option SourceMap.Entry := Id.run do
  let mut best : Option SourceMap.Entry := none
  for entry in map.entries do
    if entry.path == path then return some entry
    if path.startsWith (entry.path ++ "-") && best.all (·.path.length < entry.path.length) then
      best := some entry
  return best

end VersoCast
