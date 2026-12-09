/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual.Preview.Changes
meta import VersoCast.Manual.Preview.Changes

/-! Change highlighting's content equality ignores highlighted code's
source-offset `occurrence` numbering, and nothing else. -/

namespace VersoCastTests.PreviewChanges
open Lean VersoCast.Manual.Preview

private meta def token (occurrence : String) (text := "def") : Json :=
  json% {"token": {"tok": {"kind": {"keyword": {"occurrence": $occurrence}}, "content": $text}}}

#guard dataEqualIgnoringOccurrences (token "definition-1680") (token "definition-1686")
#guard !dataEqualIgnoringOccurrences (token "definition-1680") (token "definition-1680" "theorem")
#guard dataEqualIgnoringOccurrences (.arr #[token "a", .null]) (.arr #[token "b", .null])
#guard !dataEqualIgnoringOccurrences (.arr #[token "a"]) (.arr #[token "a", token "a"])
#guard !dataEqualIgnoringOccurrences (json% {"a": 1}) (json% {"a": 1, "b": 2})
#guard dataEqualIgnoringOccurrences (json% {"a": 1, "occurrence": 3}) (json% {"a": 1})

end VersoCastTests.PreviewChanges
