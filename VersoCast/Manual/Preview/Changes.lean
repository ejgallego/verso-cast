/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Lean.Data.Json

public section
namespace VersoCast.Manual.Preview

-- Only SubVerso's token.tok.kind.<syntax kind>.occurrence is an offset.
-- Other fields, even those named occurrence, can carry authored content.
private inductive Position where
  | other | token | tok | kind | syntaxKind

private def Position.child (pos : Position) (key : String) : Position :=
  match pos, key with
  | _, "token" => .token
  | .token, "tok" => .tok
  | .tok, "kind" => .kind
  | .kind, "keyword" | .kind, "delim" | .kind, "operator"
  | .kind, "bracket" | .kind, "separator" => .syntaxKind
  | _, _ => .other

private partial def compareData (pos : Position) : Lean.Json → Lean.Json → Bool
  | .obj left, .obj right => sameFields left.toList right.toList
  | .arr left, .arr right => left.isEqv right (compareData .other)
  | left, right => left == right
where
  sameFields : List (String × Lean.Json) → List (String × Lean.Json) → Bool
    | (key, value) :: left, (key', value') :: right =>
      let skip := match pos with
        | .syntaxKind => key == "occurrence"
        | _ => false
      key == key' && (skip || compareData (pos.child key) value value') && sameFields left right
    | [], [] => true
    | _, _ => false

/-- Ignore renumbered tokens after an edit above highlighted Lean code. -/
def dataEqualIgnoringOccurrences : Lean.Json → Lean.Json → Bool := compareData .other

/-- Only the Manual adapter's highlighted payloads have known token semantics. -/
def sameExtensionData (name : Lean.Name) (left right : Lean.Json) : Bool :=
  match name with
  | `Verso.Genre.Manual.InlineLean.Inline.lean | `Verso.Genre.Manual.InlineLean.Inline.name
  | `Verso.Genre.Manual.InlineLean.Block.lean | `Verso.Genre.Manual.InlineLean.Block.signature
  | `Verso.Genre.Manual.InlineLean.Block.leanOutput | `Verso.Genre.Manual.leanFromMarkdown
  | `Verso.Genre.Manual.tacticInline | `Verso.Genre.Manual.Block.lean
  | `Verso.Genre.Manual.Block.internalSignature | `Verso.Genre.Manual.Block.fieldSignature
  | `Verso.Genre.Manual.Block.constructorSignature | `Verso.Genre.Manual.Block.docstring =>
    dataEqualIgnoringOccurrences left right
  | _ => left == right

end VersoCast.Manual.Preview
