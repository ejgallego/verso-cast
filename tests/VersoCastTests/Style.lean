/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Renderer.Style.Sheet
public import SubVerso.Highlighting.Highlighted
meta import VersoCast.Renderer.Style.Sheet
meta import SubVerso.Highlighting.Highlighted

/-! The stylesheet colours every SubVerso token kind through exactly one class
group, so a new kind or a renamed class fails here instead of rendering plain. -/

namespace VersoCastTests.Style
open SubVerso.Highlighting VersoCast.Renderer.Style

/-- One sample per `Token.Kind` constructor. -/
private def kinds : List Token.Kind := [
  .keyword none none none, .delim none none none, .const `x "" none false none, .anonCtor `x "" none none,
  .var ⟨`x⟩ "" none, .wildcard "" none, .str none false, .str none true, .option `x `x none,
  .docComment, .sort none, .levelVar `u, .levelOp "+", .levelConst 0, .moduleName `X,
  .withType "", .num none none, .char 'c', .lineComment, .blockComment, .commentDelim,
  .operator none none none, .bracket none none none, .separator none none none, .unknown]

/-- The colour groups a kind's class words select. -/
private def groups (kind : Token.Kind) : List String :=
  let words := kind.cssClass.splitOn " "
  tokenColors.filterMap fun (color, classes) =>
    if classes.any words.contains then some color else none

/-- Kinds Verso leaves uncoloured too. -/
private def plain (kind : Token.Kind) : Bool := kind.cssClass == "unknown" || kind.cssClass == "typed"

#guard kinds.all fun kind => (groups kind).length == if plain kind then 0 else 1

-- Every class the sheet names is one SubVerso emits.
#guard tokenColors.all fun (_, classes) =>
  classes.all fun c => kinds.any fun kind => (kind.cssClass.splitOn " ").contains c

/-- A selector with every `:where(...)` group removed. -/
private partial def outsideWhere (selector : List Char) : List Char :=
  match selector with
  | ':' :: 'w' :: 'h' :: 'e' :: 'r' :: 'e' :: '(' :: rest => outsideWhere (skip 1 rest)
  | c :: rest => c :: outsideWhere rest
  | [] => []
where
  skip : Nat → List Char → List Char
  | 0, rest => rest
  | depth, '(' :: rest => skip (depth + 1) rest
  | depth + 1, ')' :: rest => skip depth rest
  | depth, _ :: rest => skip depth rest
  | _, [] => []

/-- A rule's selectors: a conditional group's one nested rule is checked
through it, and keyframes have none. -/
private def selectors (rule : String) : List String :=
  if rule.startsWith "@keyframes " then []
  else if rule.startsWith "@supports " then [(rule.splitOn "{")[1]!]
  else [(rule.splitOn "{").head!]

-- Pseudo-elements must follow :where(). The caption's ::before adds
-- type specificity only, so a host class still wins.
#guard rules.all fun rule => (selectors rule).all fun selector =>
  let base := (selector.trimAscii.dropSuffix "::before").toString
  !base.contains "::" && (outsideWhere base.toList).all (" >+~*,".contains ·)
-- The only at-rules are the ones `selectors` reads.
#guard rules.all fun rule => !rule.startsWith "@" ||
  rule.startsWith "@keyframes " || rule.startsWith "@supports "
#guard !(outsideWhere ":where(.a) .b".toList).all (" >+~*,".contains ·)
#guard sheetId.startsWith "vir-verso-cast-"

end VersoCastTests.Style
