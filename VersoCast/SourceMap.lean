/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Lean.Data.Json.FromToJson

/-!
# Source maps

Where each top-level block and heading of a document sits in its source, by
render path. A client finds the block at an editor cursor locally, so following
the cursor needs no request. `VersoCast.SourceMap.Concrete` builds a map from
the source syntax Verso retains for a finished document.
-/

public section
namespace VersoCast

/-- An editor position in LSP coordinates: a zero-based line and UTF-16 column. -/
structure SourcePosition where
  line : Nat
  character : Nat
  deriving BEq, Repr, Lean.ToJson, Lean.FromJson

def SourcePosition.lt (left right : SourcePosition) : Bool :=
  left.line < right.line || (left.line == right.line && left.character < right.character)

/-- The source range of the block or heading at a render path; `stop` is exclusive. -/
structure SourceMap.Entry where
  path : String
  start : SourcePosition
  stop : SourcePosition
  deriving BEq, Repr, Lean.ToJson, Lean.FromJson

/-- Disjoint ranges in source order, one per top-level block or heading.
Nested list or directive content belongs to its enclosing block. -/
structure SourceMap where
  entries : Array SourceMap.Entry := #[]
  deriving BEq, Repr, Inhabited, Lean.ToJson, Lean.FromJson

/-- The render path at `position`, or none between blocks or outside the document. -/
def SourceMap.find? (map : SourceMap) (position : SourcePosition) : Option String :=
  map.entries.find? (fun entry => !position.lt entry.start && position.lt entry.stop) |>.map (·.path)

end VersoCast
