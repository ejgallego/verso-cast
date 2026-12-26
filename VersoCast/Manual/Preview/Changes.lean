/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Lean.Data.Json
import Std.Data.HashMap

public section
namespace VersoCast.Manual.Preview

-- Only interpret generated fields inside SubVerso token kinds.
private inductive Position where
  | other | token | tok | kind | syntaxKind | varFields | varName

private def Position.child (pos : Position) (key : String) : Position :=
  match pos, key with
  | _, "token" => .token
  | .token, "tok" => .tok
  | .tok, "kind" => .kind
  | .kind, "var" => .varFields
  | .varFields, "name" => .varName
  | .kind, "keyword" | .kind, "delim" | .kind, "operator"
  | .kind, "bracket" | .kind, "separator" => .syntaxKind
  | _, _ => .other

-- Re-elaborating a Markdown example can change the command part of its
-- FVarIds. Keep the local index and require a consistent, one-to-one
-- renaming within this payload, including IDs that stayed the same.
private structure Commands where
  forward : Std.HashMap String String := {}
  reverse : Std.HashMap String String := {}

private def generatedVar? (name : String) : Option (String × String) := do
  let ["_cmd", cmd, "_uniq", idx] := name.splitOn "." | none
  guard (cmd.isNat && idx.isNat)
  return (cmd, idx)

private abbrev Compare := StateT (Option Commands) Option

private def compareVar (left right : String) : Compare Unit := do
  let some names ← get | return ← guard (left == right)
  let some (a, i) := generatedVar? left | return ← guard (left == right)
  let some (b, j) := generatedVar? right | failure
  guard (i == j)
  match names.forward[a]? with
  | some prev => guard (prev == b)
  | none =>
    guard (!names.reverse.contains b)
    set (some (Commands.mk (names.forward.insert a b) (names.reverse.insert b a)))

private partial def compareData (pos : Position) (left right : Lean.Json) : Compare Unit := do
  match pos, left, right with
  | .varName, .str a, .str b => compareVar a b
  | _, .obj a, .obj b => sameFields a.toList b.toList
  | _, .arr a, .arr b =>
    guard (a.size == b.size)
    for x in a, y in b do compareData .other x y
  | _, _, _ => guard (left == right)
where
  sameFields : List (String × Lean.Json) → List (String × Lean.Json) → Compare Unit
    | (key, value) :: xs, (key', value') :: ys => do
      guard (key == key')
      let skip := match pos with
        | .syntaxKind => key == "occurrence"
        | _ => false
      unless skip do compareData (pos.child key) value value'
      sameFields xs ys
    | [], [] => pure ()
    | _, _ => failure

/-- Ignore renumbered tokens after an edit above highlighted Lean code. -/
def dataEqualIgnoringOccurrences (left right : Lean.Json) : Bool :=
  ((compareData .other left right).run none).isSome

/-- Only the Manual adapter's highlighted payloads have known token semantics. -/
def sameExtensionData (name : Lean.Name) (left right : Lean.Json) : Bool :=
  match name with
  | `Verso.Genre.Manual.leanFromMarkdown =>
    ((compareData .other left right).run (some {})).isSome
  | `Verso.Genre.Manual.InlineLean.Inline.lean | `Verso.Genre.Manual.InlineLean.Inline.name
  | `Verso.Genre.Manual.InlineLean.Block.lean | `Verso.Genre.Manual.InlineLean.Block.signature
  | `Verso.Genre.Manual.InlineLean.Block.leanOutput
  | `Verso.Genre.Manual.tacticInline | `Verso.Genre.Manual.Block.lean
  | `Verso.Genre.Manual.Block.internalSignature | `Verso.Genre.Manual.Block.fieldSignature
  | `Verso.Genre.Manual.Block.constructorSignature | `Verso.Genre.Manual.Block.docstring =>
    dataEqualIgnoringOccurrences left right
  | _ => left == right

end VersoCast.Manual.Preview
