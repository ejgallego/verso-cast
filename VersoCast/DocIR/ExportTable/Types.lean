/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module

/-! Pure Lean types and bounded walkers for `verso-cast-ir` v1 `ExportTable`.

Intentionally imports neither `Lean.Data.Json`, nor `SubVerso`, nor `Vir.*`,
so browser VIR entry points can share these exact types and bounds-checked
walkers with zero risk of pulling `Lean.Data.Json` or `Std.Internal.Parsec`
into Wasm bundles. -/

public section
namespace VersoCast.DocIR

/-- Semantic token kind tag in 1-to-1 bijection with `SubVerso.Highlighting.Token.Kind`
and its CSS classes. Single Lean-owned source of truth shared by static HTML and React. -/
inductive TokenKindTag where
  | keyword
  | delim
  | const
  | anonCtor
  | var
  | wildcard
  | str
  | strInterpolation
  | option
  | docComment
  | sort
  | levelVar
  | levelOp
  | levelConst
  | moduleName
  | withType
  | num
  | char
  | lineComment
  | blockComment
  | commentDelim
  | operator
  | bracket
  | separator
  | unknown
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

namespace TokenKindTag

def toTag : TokenKindTag → String
  | .keyword => "keyword"
  | .delim => "delim"
  | .const => "const"
  | .anonCtor => "anonCtor"
  | .var => "var"
  | .wildcard => "wildcard"
  | .str => "str"
  | .strInterpolation => "strInterpolation"
  | .option => "option"
  | .docComment => "docComment"
  | .sort => "sort"
  | .levelVar => "levelVar"
  | .levelOp => "levelOp"
  | .levelConst => "levelConst"
  | .moduleName => "moduleName"
  | .withType => "withType"
  | .num => "num"
  | .char => "char"
  | .lineComment => "lineComment"
  | .blockComment => "blockComment"
  | .commentDelim => "commentDelim"
  | .operator => "operator"
  | .bracket => "bracket"
  | .separator => "separator"
  | .unknown => "unknown"

def ofTag? : String → Option TokenKindTag
  | "keyword" => some .keyword
  | "delim" => some .delim
  | "const" => some .const
  | "anonCtor" => some .anonCtor
  | "var" => some .var
  | "wildcard" => some .wildcard
  | "str" => some .str
  | "strInterpolation" => some .strInterpolation
  | "option" => some .option
  | "docComment" => some .docComment
  | "sort" => some .sort
  | "levelVar" => some .levelVar
  | "levelOp" => some .levelOp
  | "levelConst" => some .levelConst
  | "moduleName" => some .moduleName
  | "withType" => some .withType
  | "num" => some .num
  | "char" => some .char
  | "lineComment" => some .lineComment
  | "blockComment" => some .blockComment
  | "commentDelim" => some .commentDelim
  | "operator" => some .operator
  | "bracket" => some .bracket
  | "separator" => some .separator
  | "unknown" => some .unknown
  | _ => none

/-- Canonical `data-verso-token-kind` attribute value. -/
def dataKind (k : TokenKindTag) : String := k.toTag

/-- Canonical CSS class matching `SubVerso.Highlighting.Token.Kind.cssClass`. -/
def cssClass : TokenKindTag → String
  | .var => "var"
  | .wildcard => "wildcard"
  | .strInterpolation => "literal string interpolation"
  | .str => "literal string"
  | .sort => "sort"
  | .const => "const"
  | .option => "option"
  | .docComment => "doc-comment"
  | .keyword => "keyword"
  | .delim => "built-in delim"
  | .anonCtor => "const anon-ctor"
  | .num => "literal number"
  | .char => "literal char"
  | .lineComment => "comment line"
  | .blockComment => "comment block"
  | .commentDelim => "comment delimiter"
  | .operator => "punctuation operator"
  | .bracket => "punctuation bracket"
  | .separator => "punctuation separator"
  | .unknown => "unknown"
  | .withType => "typed"
  | .levelConst => "level-const"
  | .levelVar => "level-var"
  | .levelOp => "level-op"
  | .moduleName => "module-name"

/-- Inverse of `cssClass`, used when lowering upstream SubVerso rich-format JSON
annotations into semantic tags without copying raw CSS strings. -/
def ofCssClass? : String → Option TokenKindTag
  | "var" => some .var
  | "wildcard" => some .wildcard
  | "literal string interpolation" => some .strInterpolation
  | "literal string" => some .str
  | "sort" => some .sort
  | "const" => some .const
  | "option" => some .option
  | "doc-comment" => some .docComment
  | "keyword" => some .keyword
  | "built-in delim" => some .delim
  | "const anon-ctor" => some .anonCtor
  | "literal number" => some .num
  | "literal char" => some .char
  | "comment line" => some .lineComment
  | "comment block" => some .blockComment
  | "comment delimiter" => some .commentDelim
  | "punctuation operator" => some .operator
  | "punctuation bracket" => some .bracket
  | "punctuation separator" => some .separator
  | "unknown" => some .unknown
  | "typed" => some .withType
  | "level-const" => some .levelConst
  | "level-var" => some .levelVar
  | "level-op" => some .levelOp
  | "module-name" => some .moduleName
  | _ => none

end TokenKindTag

/-- Diagnostic severity shared across code spans, points, and compiler output blocks. -/
inductive Severity where
  | error
  | warning
  | info
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

namespace Severity

def toTag : Severity → String
  | .error => "error"
  | .warning => "warning"
  | .info => "info"

def ofTag? : String → Option Severity
  | "error" => some .error
  | "warning" => some .warning
  | "info" => some .info
  | _ => none

end Severity

/-- Compact semantic `Std.Format` AST for reflowable hover signatures, types, and goals. -/
inductive FormatNode where
  | nil
  | line
  | align (force : Bool)
  | text (value : String)
  | nest (indent : Int) (body : FormatNode)
  | append (left right : FormatNode)
  | group (body : FormatNode) (fill : Bool)
  | tag (id : Nat) (body : FormatNode)
deriving Repr, Inhabited, BEq, Hashable

/-- Semantic annotation for a tagged region in a `RichFormat` tree (zero raw CSS strings). -/
structure FormatAnnotation where
  kind : TokenKindTag
  bind? : Option String := none
deriving Repr, Inhabited, BEq, Hashable

/-- Reflowable pretty-printed tree + sorted `(tagId, semantic annotation)` pairs. -/
structure RichFormat where
  fmt : FormatNode
  annotations : Array (Nat × FormatAnnotation) := #[]
deriving Repr, Inhabited, BEq, Hashable

/-- Lightweight eager-render token entry in `exports.tokens`.
Heavy hover payloads live in `exports.tokenInfos[info?]`. -/
structure ExportToken where
  k : TokenKindTag
  c : String
  decl? : Option String := none
  bind? : Option String := none
  isDef? : Option Bool := none
  opt? : Option String := none
  info? : Option Nat := none
deriving Repr, Inhabited, BEq, Hashable

/-- Heavy hover payload stored lazily in `exports.tokenInfos`. -/
structure ExportTokenInfo where
  signature? : Option String := none
  type? : Option String := none
  doc? : Option String := none
  signatureFormat? : Option RichFormat := none
  typeFormat? : Option RichFormat := none
  value? : Option String := none
deriving Repr, Inhabited, BEq, Hashable

def ExportTokenInfo.isEmpty (info : ExportTokenInfo) : Bool :=
  info.signature?.isNone &&
  info.type?.isNone &&
  info.doc?.isNone &&
  info.signatureFormat?.isNone &&
  info.typeFormat?.isNone &&
  info.value?.isNone

/-- Compact tagged-array code node in `exports.code`, 1-to-1 with
`SubVerso.Highlighting.Highlighted`. -/
inductive ExportCodeNode where
  | token (tokenId : Nat)
  | text (value : String)
  | unparsed (value : String)
  | seq (codeIds : Array Nat)
  | span (info : Array (Severity × Nat)) (codeId : Nat)
  | tactics (goalIds : Array Nat) (startPos endPos : Nat) (codeId : Nat)
  | point (severity : Severity) (msgId : Nat)
deriving Repr, Inhabited, BEq, Hashable

/-- Remapped `SubVerso.Highlighting.Export.MessageContents` node in `exports.messageContents`. -/
inductive ExportMsgNode where
  | text (value : String)
  | goal (goalId : Nat)
  | term (codeId : Nat)
  | trace (cls : String) (msgId : Nat) (children : Array Nat) (collapsed : Bool)
  | append (msgIds : Array Nat)
deriving Repr, Inhabited, BEq, Hashable

/-- Hypothesis inside an `ExportGoal` (`names` index `exports.tokens`; `typeAndVal` indexes `exports.code`). -/
structure ExportHypothesis where
  names : Array Nat
  typeAndVal : Nat
  ppType? : Option RichFormat := none
deriving Repr, Inhabited, BEq, Hashable

/-- Remapped `SubVerso.Highlighting.Export.Goal` in `exports.goals`. -/
structure ExportGoal where
  name? : Option String := none
  goalPrefix : String
  hypotheses : Array ExportHypothesis
  conclusion : Nat
  ppConclusion? : Option RichFormat := none
deriving Repr, Inhabited, BEq, Hashable

/-- Deduplicated per-envelope / per-chunk dense arrays backing all highlighted code,
token hovers, compiler messages, and tactic goals. -/
structure ExportTable where
  tokens : Array ExportToken := #[]
  tokenInfos : Array ExportTokenInfo := #[]
  code : Array ExportCodeNode := #[]
  messageContents : Array ExportMsgNode := #[]
  goals : Array ExportGoal := #[]
deriving Repr, Inhabited, BEq

namespace ExportTable

/-- Safety bounds enforced on every recursive walk over `ExportTable` (protects
against both cyclic references and exponential shallow DAG blowup). -/
structure WalkLimits where
  maxDepth : Nat := 128
  maxNodes : Nat := 50000
deriving Repr, Inhabited, BEq

private abbrev WalkM := StateT Nat (Except String)

private def stepWalk (limits : WalkLimits) (depth : Nat) : WalkM Unit := do
  if depth > limits.maxDepth then
    throw s!"ExportTable walk exceeded maxDepth ({limits.maxDepth})"
  let count ← get
  let next := count + 1
  if next > limits.maxNodes then
    throw s!"ExportTable walk exceeded maxNodes ({limits.maxNodes})"
  set next

mutual
  private partial def validateTokenAt (table : ExportTable) (limits : WalkLimits) (depth : Nat)
      (tokenId : Nat) : WalkM Unit := do
    stepWalk limits depth
    let some tok := table.tokens[tokenId]?
      | throw s!"out-of-bounds token index: {tokenId} (size {table.tokens.size})"
    if let some infoId := tok.info? then
      if table.tokenInfos[infoId]?.isNone then
        throw s!"out-of-bounds tokenInfo index: {infoId} (size {table.tokenInfos.size})"

  private partial def validateGoalAt (table : ExportTable) (limits : WalkLimits) (depth : Nat)
      (goalId : Nat) : WalkM Unit := do
    stepWalk limits depth
    let some goal := table.goals[goalId]?
      | throw s!"out-of-bounds goal index: {goalId} (size {table.goals.size})"
    for hyp in goal.hypotheses do
      for tokId in hyp.names do
        validateTokenAt table limits (depth + 1) tokId
      validateCodeAt table limits (depth + 1) hyp.typeAndVal
    validateCodeAt table limits (depth + 1) goal.conclusion

  private partial def validateMsgAt (table : ExportTable) (limits : WalkLimits) (depth : Nat)
      (msgId : Nat) : WalkM Unit := do
    stepWalk limits depth
    let some msg := table.messageContents[msgId]?
      | throw s!"out-of-bounds messageContents index: {msgId} (size {table.messageContents.size})"
    match msg with
    | .text _ => pure ()
    | .goal goalId => validateGoalAt table limits (depth + 1) goalId
    | .term codeId => validateCodeAt table limits (depth + 1) codeId
    | .trace _ inner children _ =>
      validateMsgAt table limits (depth + 1) inner
      for child in children do
        validateMsgAt table limits (depth + 1) child
    | .append items =>
      for item in items do
        validateMsgAt table limits (depth + 1) item

  private partial def validateCodeAt (table : ExportTable) (limits : WalkLimits) (depth : Nat)
      (codeId : Nat) : WalkM Unit := do
    stepWalk limits depth
    let some node := table.code[codeId]?
      | throw s!"out-of-bounds code index: {codeId} (size {table.code.size})"
    match node with
    | .token tokId => validateTokenAt table limits (depth + 1) tokId
    | .text _ | .unparsed _ => pure ()
    | .seq items =>
      for item in items do
        validateCodeAt table limits (depth + 1) item
    | .span info inner =>
      for (_, msgId) in info do
        validateMsgAt table limits (depth + 1) msgId
      validateCodeAt table limits (depth + 1) inner
    | .tactics goalIds _ _ inner =>
      for goalId in goalIds do
        validateGoalAt table limits (depth + 1) goalId
      validateCodeAt table limits (depth + 1) inner
    | .point _ msgId =>
      validateMsgAt table limits (depth + 1) msgId
end

/-- Validate reachability from `codeId`, checking bounds, depth, and expanded-node
DAG budget. Returns the number of visited expanded nodes. -/
def validateCode (table : ExportTable) (codeId : Nat) (limits : WalkLimits := {}) : Except String Nat := do
  let (_, visited) ← (validateCodeAt table limits 0 codeId).run 0
  return visited

/-- Validate reachability from `msgId`, checking bounds, depth, and expanded-node
DAG budget. Returns the number of visited expanded nodes. -/
def validateMessage (table : ExportTable) (msgId : Nat) (limits : WalkLimits := {}) : Except String Nat := do
  let (_, visited) ← (validateMsgAt table limits 0 msgId).run 0
  return visited

/-- Validate all direct cross-table indices across every entry in `table`. -/
def validateReferences (table : ExportTable) : Except String Unit := do
  for h : i in [0:table.tokens.size] do
    if let some infoId := table.tokens[i].info? then
      if table.tokenInfos[infoId]?.isNone then
        throw s!"tokens[{i}] references out-of-bounds tokenInfos[{infoId}]"
  for h : i in [0:table.code.size] do
    match table.code[i] with
    | .token tokId =>
      if table.tokens[tokId]?.isNone then
        throw s!"code[{i}] references out-of-bounds tokens[{tokId}]"
    | .text _ | .unparsed _ => pure ()
    | .seq items =>
      for item in items do
        if table.code[item]?.isNone then
          throw s!"code[{i}] references out-of-bounds code[{item}]"
    | .span info inner =>
      for (_, msgId) in info do
        if table.messageContents[msgId]?.isNone then
          throw s!"code[{i}] references out-of-bounds messageContents[{msgId}]"
      if table.code[inner]?.isNone then
        throw s!"code[{i}] references out-of-bounds code[{inner}]"
    | .tactics goalIds _ _ inner =>
      for goalId in goalIds do
        if table.goals[goalId]?.isNone then
          throw s!"code[{i}] references out-of-bounds goals[{goalId}]"
      if table.code[inner]?.isNone then
        throw s!"code[{i}] references out-of-bounds code[{inner}]"
    | .point _ msgId =>
      if table.messageContents[msgId]?.isNone then
        throw s!"code[{i}] references out-of-bounds messageContents[{msgId}]"
  for h : i in [0:table.messageContents.size] do
    match table.messageContents[i] with
    | .text _ => pure ()
    | .goal goalId =>
      if table.goals[goalId]?.isNone then
        throw s!"messageContents[{i}] references out-of-bounds goals[{goalId}]"
    | .term codeId =>
      if table.code[codeId]?.isNone then
        throw s!"messageContents[{i}] references out-of-bounds code[{codeId}]"
    | .trace _ inner children _ =>
      if table.messageContents[inner]?.isNone then
        throw s!"messageContents[{i}] references out-of-bounds messageContents[{inner}]"
      for child in children do
        if table.messageContents[child]?.isNone then
          throw s!"messageContents[{i}] references out-of-bounds messageContents[{child}]"
    | .append items =>
      for item in items do
        if table.messageContents[item]?.isNone then
          throw s!"messageContents[{i}] references out-of-bounds messageContents[{item}]"
  for h : i in [0:table.goals.size] do
    let goal := table.goals[i]
    for hyp in goal.hypotheses do
      for tokId in hyp.names do
        if table.tokens[tokId]?.isNone then
          throw s!"goals[{i}] hypothesis references out-of-bounds tokens[{tokId}]"
      if table.code[hyp.typeAndVal]?.isNone then
        throw s!"goals[{i}] hypothesis references out-of-bounds code[{hyp.typeAndVal}]"
    if table.code[goal.conclusion]?.isNone then
      throw s!"goals[{i}] references out-of-bounds code[{goal.conclusion}]"

private partial def plainTextGo (table : ExportTable) (limits : WalkLimits) (depth : Nat)
    (codeId : Nat) : StateT (Nat × String) (Except String) Unit := do
  if depth > limits.maxDepth then
    throw s!"ExportTable.plainText exceeded maxDepth ({limits.maxDepth})"
  let (count, acc) ← get
  let next := count + 1
  if next > limits.maxNodes then
    throw s!"ExportTable.plainText exceeded maxNodes ({limits.maxNodes})"
  set (next, acc)
  let some node := table.code[codeId]?
    | throw s!"out-of-bounds code index: {codeId} (size {table.code.size})"
  match node with
  | .token tokId =>
    let some tok := table.tokens[tokId]?
      | throw s!"out-of-bounds token index: {tokId} (size {table.tokens.size})"
    modify fun (n, s) => (n, s ++ tok.c)
  | .text s | .unparsed s =>
    modify fun (n, acc) => (n, acc ++ s)
  | .seq items =>
    for item in items do
      plainTextGo table limits (depth + 1) item
  | .span _ inner | .tactics _ _ _ inner =>
    plainTextGo table limits (depth + 1) inner
  | .point _ _ => pure ()

/-- Extract plain source text from `codeId` while enforcing `WalkLimits`. -/
def plainText (table : ExportTable) (codeId : Nat) (limits : WalkLimits := {}) : Except String String := do
  let (_, (_, text)) ← (plainTextGo table limits 0 codeId).run (0, "")
  return text

end ExportTable
end VersoCast.DocIR
