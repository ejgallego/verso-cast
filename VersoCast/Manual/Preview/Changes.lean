/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Lean.Data.Json

public section
namespace VersoCast.Manual.Preview

/-- Highlighted code numbers its token occurrences by source offset, so text
inserted above a code block renumbers them without changing what is shown.
One walk over both values, skipping `occurrence` fields in place: no copies.
Relies on `Lean.Json.obj`'s `TreeMap.Raw.toList` being canonically key-sorted. -/
partial def dataEqualIgnoringOccurrences : Lean.Json → Lean.Json → Bool
  | .obj left, .obj right => sameFields left.toList right.toList
  | .arr left, .arr right => left.isEqv right dataEqualIgnoringOccurrences
  | left, right => left == right
where
  sameFields : List (String × Lean.Json) → List (String × Lean.Json) → Bool
    | ("occurrence", _) :: left, right => sameFields left right
    | left, ("occurrence", _) :: right => sameFields left right
    | (key, value) :: left, (key', value') :: right =>
      key == key' && dataEqualIgnoringOccurrences value value' && sameFields left right
    | [], [] => true
    | _, _ => false

end VersoCast.Manual.Preview
