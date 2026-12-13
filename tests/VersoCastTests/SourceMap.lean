/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.SourceMap
meta import VersoCast.SourceMap.Concrete

/-! Source maps built from synthetic finished parts: paths, LSP positions,
gaps, and an included document's anchor. -/

namespace VersoCastTests.SourceMap
open Lean Verso.Doc.Elab VersoCast

/-- Syntax spanning `[start, stop)` of the source. -/
private meta def span (start stop : Nat) : Syntax :=
  .atom (.synthetic ⟨start⟩ ⟨stop⟩) "x"

-- Lines start at offsets 0, 6, 12, 18, 24 and 30.
private meta def source : String := "title\nblock\n\nhead\nbody\ninc\n"

private meta def part : FinishedPart :=
  .mk (span 0 34) (span 0 5) #[] "title" none #[⟨span 6 11⟩] #[
    .mk (span 13 26) (span 13 17) #[] "head" none #[⟨span 18 22⟩] #[] ⟨22⟩,
    .included ⟨span 23 26⟩] ⟨34⟩

private meta def map : SourceMap :=
  { entries := SourceMap.Concrete.entries (FileMap.ofString source) part }

#guard map.entries.map (·.path) ==
  #["part-root-heading", "part-root-block-0", "part-root-part-0-heading",
    "part-root-part-0-block-0", "part-root-part-1-heading"]
#guard map.find? { line := 0, character := 2 } == some "part-root-heading"
#guard map.find? { line := 1, character := 0 } == some "part-root-block-0"
#guard map.find? { line := 1, character := 5 } == some "part-root-block-0"  -- typing at a block's end
#guard map.find? { line := 0, character := 5 } == some "part-root-heading"  -- and at a heading's
#guard map.find? { line := 1, character := 6 } == none  -- past the end
#guard map.find? { line := 2, character := 0 } == none  -- a blank line
#guard map.find? { line := 3, character := 1 } == some "part-root-part-0-heading"
#guard map.find? { line := 4, character := 3 } == some "part-root-part-0-block-0"
#guard map.find? { line := 5, character := 0 } == some "part-root-part-1-heading"  -- an inclusion
#guard map.find? { line := 9, character := 0 } == none
#guard (Lean.fromJson? (Lean.toJson map) : Except String SourceMap).toOption == some map

#guard (map.locate? "part-root-block-0-block-1-block-0").map (·.path) == some "part-root-block-0"
#guard (map.locate? "part-root-part-0-block-0-item-2-block-1").map (·.path) ==
  some "part-root-part-0-block-0"
private meta def nested : SourceMap := { entries := #[
  { range := ⟨⟨0, 0⟩, ⟨0, 1⟩⟩, path := "part-root-block-1" },
  { range := ⟨⟨0, 0⟩, ⟨0, 1⟩⟩, path := "part-root-block-1-block-0" }] }
#guard (nested.locate? "part-root-block-10-block-0").isNone
#guard (nested.locate? "part-root-block-1-block-0-block-2").map (·.path) ==
  some "part-root-block-1-block-0"

end VersoCastTests.SourceMap
