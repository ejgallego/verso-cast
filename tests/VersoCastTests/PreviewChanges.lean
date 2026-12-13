/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual.Preview.Changes
meta import VersoCast.Manual.Preview.Changes

/-! Change highlighting's content equality ignores highlighted code's
source-offset `occurrence` numbering, and nothing else. -/

namespace VersoCastTests.PreviewChanges
open Lean VersoCast.Manual.Preview

private meta def token (occurrence : String) (text := "def") (kind := "keyword") : Json :=
  let tokenKind := Json.mkObj [(kind, json% {"occurrence": $occurrence})]
  json% {"token": {"tok": {"kind": $tokenKind, "content": $text}}}

#guard ["keyword", "delim", "operator", "bracket", "separator"].all fun kind =>
  dataEqualIgnoringOccurrences (token "definition-1680" (kind := kind))
    (token "definition-1686" (kind := kind))
#guard !dataEqualIgnoringOccurrences (token "definition-1680") (token "definition-1680" "theorem")
#guard dataEqualIgnoringOccurrences (.arr #[token "a", .null]) (.arr #[token "b", .null])
#guard !dataEqualIgnoringOccurrences (.arr #[token "a"]) (.arr #[token "a", token "a"])
#guard !dataEqualIgnoringOccurrences (json% {"a": 1}) (json% {"a": 1, "b": 2})
#guard !dataEqualIgnoringOccurrences (json% {"a": 1, "occurrence": 3}) (json% {"a": 1})

#guard sameExtensionData `Verso.Genre.Manual.InlineLean.Block.lean (token "a") (token "b")
#guard !sameExtensionData `Custom.directive (token "a") (token "b")
#guard !sameExtensionData `Custom.directive (json% {"occurrence": 1}) (json% {"occurrence": 2})
#guard !dataEqualIgnoringOccurrences (json% {"keyword": {"occurrence": "a"}})
  (json% {"keyword": {"occurrence": "b"}})
#guard !dataEqualIgnoringOccurrences (token "a" (kind := "custom")) (token "b" (kind := "custom"))
#guard !dataEqualIgnoringOccurrences (token "a") (token "a" (kind := "operator"))

end VersoCastTests.PreviewChanges
