/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual.Preview.Changes
meta import VersoCast.Manual.Preview.Changes

/-! Distinguish generated token identities from changes to the highlighted code. -/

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

private meta def varToken (name : String) (text := "x") (ty := "Nat") : Json :=
  json% {"token": {"tok": {"kind": {"var": {"name": $name, "type": $ty}}, "content": $text}}}

private meta def sameMarkdown := sameExtensionData `Verso.Genre.Manual.leanFromMarkdown

-- Two real IDs for the same variable in the Integers manual after inserting prose.
private meta def before := varToken "_cmd.17664742729104720762._uniq.11970"
private meta def after := varToken "_cmd.14908822244904823428._uniq.11970"

#guard sameMarkdown before after
#guard sameMarkdown (.arr #[before, token "a", before]) (.arr #[after, token "b", after])
#guard !sameMarkdown before (varToken "_cmd.14908822244904823428._uniq.11971")
#guard !sameMarkdown before (varToken "_cmd.14908822244904823428._uniq.11970" "y")
#guard !sameMarkdown before (varToken "_cmd.14908822244904823428._uniq.11970" "x" "Int")
#guard !sameMarkdown before (varToken "_cmd.bad._uniq.11970")
#guard !sameMarkdown (varToken "x") (varToken "y")
#guard !sameMarkdown (json% {"var": {"name": "_cmd.1._uniq.2"}})
  (json% {"var": {"name": "_cmd.3._uniq.2"}})
-- A rename must not collapse distinct bindings or split a repeated one.
#guard !sameMarkdown (.arr #[before, after]) (.arr #[after, after])
#guard !sameMarkdown (.arr #[after, after]) (.arr #[before, after])
#guard !dataEqualIgnoringOccurrences before after
#guard !sameExtensionData `Verso.Genre.Manual.InlineLean.Inline.lean before after
#guard !sameExtensionData `Custom.directive before after

end VersoCastTests.PreviewChanges
