/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module

/-! Pure Lean types, reader interface, and total O(V+E) DAG/cycle validator
for `verso-cast-ir` v1 `ExportTable`.

Intentionally imports NOTHING outside `Init` (no `Lean.Data.Json`,
`Std.Internal.Parsec`, `SubVerso`, `Verso`, or `Vir.*`), so browser VIR entry
points share these exact types and contracts with zero risk of pulling native
JSON parsers into Wasm bundles.

Every recursive function in this module is total (fuel-bounded, zero `partial`). -/

public section
namespace VersoCast.DocIR

/-- Semantic token kind tag in 1-to-1 bijection with `SubVerso.Highlighting.Token.Kind`
and its CSS classes. Single Lean-owned source of truth guarded against
`SubVerso.Highlighting.Token.Kind.cssClass` for every constructor. -/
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

/-- Diagnostic severity shared across code spans and points. -/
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
Heavy hover payloads live lazily in `exports.tokenInfos[info?]`.

Field semantics:
- `decl?`: populated ONLY for actual Lean declarations (`.const`, `.anonCtor`,
  and `.option`'s `declName`), never overloaded with keyword parser kinds,
  level variables, or module names.
- `bind?`: populated ONLY for local binder variables (`var-<id>`) and syntax
  occurrence tokens (`kw-occ-<id>`).
- `isDef`: whether this token introduces a definition site.
- `opt?`: option name for `.option` tokens. -/
structure ExportToken where
  k : TokenKindTag
  c : String
  decl? : Option String := none
  bind? : Option String := none
  isDef : Bool := false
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

/-- Abstract monadic reader over an `ExportTable` (implemented by decoded
`ExportTable` under `Id`, and by lazy browser `Js.Any` handles under `RuntimeM`
so walkers and renderers share one interface). -/
class ExportReader (m : Type → Type) (τ : Type) where
  token? : τ → Nat → m (Option ExportToken)
  tokenInfo? : τ → Nat → m (Option ExportTokenInfo)
  code? : τ → Nat → m (Option ExportCodeNode)
  msg? : τ → Nat → m (Option ExportMsgNode)
  goal? : τ → Nat → m (Option ExportGoal)

instance : ExportReader Id ExportTable where
  token? t i := t.tokens[i]?
  tokenInfo? t i := t.tokenInfos[i]?
  code? t i := t.code[i]?
  msg? t i := t.messageContents[i]?
  goal? t i := t.goals[i]?

/-- Safety bounds enforced on `ExportTable` validation and walks (protects
against both cyclic references and exponential shallow DAG blowup). -/
structure WalkLimits where
  maxDepth : Nat := 128
  maxNodes : Nat := 50000
deriving Repr, Inhabited, BEq

/-- Memoized per-node metrics computed during the linear O(V+E) DAG check:
`depth` is the longest path below this node, and `expandedNodes` is the
tree-expanded node count (saturated at `limits.maxNodes + 1`). -/
structure NodeStats where
  depth : Nat := 0
  expandedNodes : Nat := 0
deriving Repr, Inhabited, BEq

/-- An `ExportTable` whose cross-table indices, acyclicity, and per-node
`(depth, expandedNodes)` metrics have been verified in a single O(V+E) pass.
Supports O(1) root budget checks via `checkCode`, `checkMessage`, and `checkRoots`. -/
structure ValidatedExportTable where
  private mk ::
  table : ExportTable
  limits : WalkLimits
  codeStats : Array NodeStats
  msgStats : Array NodeStats
  goalStats : Array NodeStats
deriving Repr, BEq

namespace ExportTable

private inductive VisitColor where
  | unvisited
  | visiting
  | done
deriving DecidableEq, Inhabited

private structure DagState where
  codeColor : Array VisitColor
  codeStats : Array NodeStats
  msgColor : Array VisitColor
  msgStats : Array NodeStats
  goalColor : Array VisitColor
  goalStats : Array NodeStats

private abbrev DagM := StateT DagState (Except String)

private def satAdd (cap a b : Nat) : Nat :=
  let sum := a + b
  if sum > cap then cap else sum

private def checkTokenBounds (table : ExportTable) (tokId : Nat) : Except String Unit := do
  let some tok := table.tokens[tokId]?
    | throw s!"out-of-bounds token index: {tokId} (size {table.tokens.size})"
  if let some infoId := tok.info? then
    if table.tokenInfos[infoId]?.isNone then
      throw s!"out-of-bounds tokenInfo index: {infoId} (size {table.tokenInfos.size})"

private inductive DagTarget where
  | code (id : Nat)
  | msg (id : Nat)
  | goal (id : Nat)

/-- Single total O(V+E) 3-color memoized DFS computing `(depth, expandedNodes)`
with saturating arithmetic (`cap := limits.maxNodes + 1`). Fuel is bounded by
`table.code.size + table.messageContents.size + table.goals.size + 1`, so every
unvisited node can be entered at most once without `partial`. -/
private def visitDag (table : ExportTable) (cap : Nat) : Nat → DagTarget → DagM NodeStats
  | 0, _ => throw "ExportTable DAG validation exhausted node fuel (cyclic graph)"
  | fuel + 1, .code id => do
    let some node := table.code[id]?
      | throw s!"out-of-bounds code index: {id} (size {table.code.size})"
    let st ← get
    match st.codeColor[id]! with
    | .done => return st.codeStats[id]!
    | .visiting => throw s!"cyclic reference detected in ExportTable at code[{id}]"
    | .unvisited =>
      set { st with codeColor := st.codeColor.set! id .visiting }
      let stats ← match node with
        | .token tokId =>
          checkTokenBounds table tokId
          pure { depth := 1, expandedNodes := 2 }
        | .text _ | .unparsed _ =>
          pure { depth := 0, expandedNodes := 1 }
        | .seq items => do
          let mut maxD := 0
          let mut total := 1
          for item in items do
            let child ← visitDag table cap fuel (.code item)
            maxD := max maxD (child.depth + 1)
            total := satAdd cap total child.expandedNodes
          pure { depth := maxD, expandedNodes := total }
        | .span info inner => do
          let mut maxD := 0
          let mut total := 1
          for (_, msgId) in info do
            let m ← visitDag table cap fuel (.msg msgId)
            maxD := max maxD (m.depth + 1)
            total := satAdd cap total m.expandedNodes
          let c ← visitDag table cap fuel (.code inner)
          maxD := max maxD (c.depth + 1)
          total := satAdd cap total c.expandedNodes
          pure { depth := maxD, expandedNodes := total }
        | .tactics goalIds _ _ inner => do
          let mut maxD := 0
          let mut total := 1
          for goalId in goalIds do
            let g ← visitDag table cap fuel (.goal goalId)
            maxD := max maxD (g.depth + 1)
            total := satAdd cap total g.expandedNodes
          let c ← visitDag table cap fuel (.code inner)
          maxD := max maxD (c.depth + 1)
          total := satAdd cap total c.expandedNodes
          pure { depth := maxD, expandedNodes := total }
        | .point _ msgId => do
          let m ← visitDag table cap fuel (.msg msgId)
          pure { depth := m.depth + 1, expandedNodes := satAdd cap 1 m.expandedNodes }
      modify fun s => { s with
        codeColor := s.codeColor.set! id .done
        codeStats := s.codeStats.set! id stats }
      return stats
  | fuel + 1, .msg id => do
    let some node := table.messageContents[id]?
      | throw s!"out-of-bounds messageContents index: {id} (size {table.messageContents.size})"
    let st ← get
    match st.msgColor[id]! with
    | .done => return st.msgStats[id]!
    | .visiting => throw s!"cyclic reference detected in ExportTable at messageContents[{id}]"
    | .unvisited =>
      set { st with msgColor := st.msgColor.set! id .visiting }
      let stats ← match node with
        | .text _ => pure { depth := 0, expandedNodes := 1 }
        | .goal goalId => do
          let g ← visitDag table cap fuel (.goal goalId)
          pure { depth := g.depth + 1, expandedNodes := satAdd cap 1 g.expandedNodes }
        | .term codeId => do
          let c ← visitDag table cap fuel (.code codeId)
          pure { depth := c.depth + 1, expandedNodes := satAdd cap 1 c.expandedNodes }
        | .trace _ inner children _ => do
          let m ← visitDag table cap fuel (.msg inner)
          let mut maxD := m.depth + 1
          let mut total := satAdd cap 1 m.expandedNodes
          for childId in children do
            let ch ← visitDag table cap fuel (.msg childId)
            maxD := max maxD (ch.depth + 1)
            total := satAdd cap total ch.expandedNodes
          pure { depth := maxD, expandedNodes := total }
        | .append items => do
          let mut maxD := 0
          let mut total := 1
          for item in items do
            let ch ← visitDag table cap fuel (.msg item)
            maxD := max maxD (ch.depth + 1)
            total := satAdd cap total ch.expandedNodes
          pure { depth := maxD, expandedNodes := total }
      modify fun s => { s with
        msgColor := s.msgColor.set! id .done
        msgStats := s.msgStats.set! id stats }
      return stats
  | fuel + 1, .goal id => do
    let some goal := table.goals[id]?
      | throw s!"out-of-bounds goal index: {id} (size {table.goals.size})"
    let st ← get
    match st.goalColor[id]! with
    | .done => return st.goalStats[id]!
    | .visiting => throw s!"cyclic reference detected in ExportTable at goals[{id}]"
    | .unvisited =>
      set { st with goalColor := st.goalColor.set! id .visiting }
      let mut maxD := 0
      let mut total := 1
      for hyp in goal.hypotheses do
        for tokId in hyp.names do
          checkTokenBounds table tokId
          maxD := max maxD 1
          total := satAdd cap total 1
        let ty ← visitDag table cap fuel (.code hyp.typeAndVal)
        maxD := max maxD (ty.depth + 1)
        total := satAdd cap total ty.expandedNodes
      let concl ← visitDag table cap fuel (.code goal.conclusion)
      maxD := max maxD (concl.depth + 1)
      total := satAdd cap total concl.expandedNodes
      let stats : NodeStats := { depth := maxD, expandedNodes := total }
      modify fun s => { s with
        goalColor := s.goalColor.set! id .done
        goalStats := s.goalStats.set! id stats }
      return stats

/-- Validate every token, code, message, and goal entry in `table` in a single
linear O(V+E) pass, checking bounds, acyclicity, and memoizing per-node
`(depth, expandedNodes)` metrics.

Note: this inspects the entire table (including hover-only messages and goals),
so it is intended for build-time / offline / golden-fixture validation. Browser
VIR renderers should read entries lazily through `ExportReader` and enforce
depth/node budgets on rendered subtrees rather than running full-table
validation eagerly at load time. -/
def validate (table : ExportTable) (limits : WalkLimits := {}) : Except String ValidatedExportTable := do
  for h : i in [0:table.tokens.size] do
    if let some infoId := table.tokens[i].info? then
      if table.tokenInfos[infoId]?.isNone then
        throw s!"tokens[{i}] references out-of-bounds tokenInfos[{infoId}]"
  let fuel := table.code.size + table.messageContents.size + table.goals.size + 1
  let cap := limits.maxNodes + 1
  let init : DagState := {
    codeColor := Array.replicate table.code.size .unvisited
    codeStats := Array.replicate table.code.size {}
    msgColor := Array.replicate table.messageContents.size .unvisited
    msgStats := Array.replicate table.messageContents.size {}
    goalColor := Array.replicate table.goals.size .unvisited
    goalStats := Array.replicate table.goals.size {}
  }
  let ((), final) ← (do
    for i in [0:table.code.size] do
      discard <| visitDag table cap fuel (.code i)
    for i in [0:table.messageContents.size] do
      discard <| visitDag table cap fuel (.msg i)
    for i in [0:table.goals.size] do
      discard <| visitDag table cap fuel (.goal i)).run init
  return {
    table, limits
    codeStats := final.codeStats
    msgStats := final.msgStats
    goalStats := final.goalStats
  }

/-- Total fuel-based plain-text extraction over any `ExportReader` (zero `partial`). -/
def plainTextM {m : Type → Type} [Monad m] {τ : Type} [ExportReader m τ]
    (reader : τ) (codeId : Nat) (limits : WalkLimits := {}) : m (Except String String) := do
  match ← (go (limits.maxDepth + 1) codeId).run (0, "") with
  | .ok ((), (_, out)) => return .ok out
  | .error e => return .error e
where
  go : Nat → Nat → StateT (Nat × String) (ExceptT String m) Unit
    | 0, _ => throw s!"ExportTable.plainText exceeded maxDepth ({limits.maxDepth})"
    | fuel + 1, id => do
      let (count, acc) ← get
      let next := count + 1
      if next > limits.maxNodes then
        throw s!"ExportTable.plainText exceeded maxNodes ({limits.maxNodes})"
      set (next, acc)
      let some node ← liftM (m := m) (ExportReader.code? reader id)
        | throw s!"out-of-bounds code index: {id}"
      match node with
      | .token tokId =>
        let some tok ← liftM (m := m) (ExportReader.token? reader tokId)
          | throw s!"out-of-bounds token index: {tokId}"
        modify fun (n, s) => (n, s ++ tok.c)
      | .text s | .unparsed s =>
        modify fun (n, s0) => (n, s0 ++ s)
      | .seq items =>
        for item in items do
          go fuel item
      | .span _ inner | .tactics _ _ _ inner =>
        go fuel inner
      | .point _ _ => pure ()

/-- Extract plain source text from `codeId` while enforcing `WalkLimits` (total, zero `partial`). -/
def plainText (table : ExportTable) (codeId : Nat) (limits : WalkLimits := {}) : Except String String :=
  plainTextM (m := Id) table codeId limits

end ExportTable

namespace ValidatedExportTable

/-- O(1) check that `codeId` is in-bounds and within `maxDepth` and `maxNodes`. -/
def checkCode (v : ValidatedExportTable) (codeId : Nat) : Except String NodeStats := do
  let some stats := v.codeStats[codeId]?
    | throw s!"out-of-bounds code index: {codeId} (size {v.table.code.size})"
  if stats.depth > v.limits.maxDepth then
    throw s!"ExportTable code[{codeId}] exceeded maxDepth ({v.limits.maxDepth})"
  if stats.expandedNodes > v.limits.maxNodes then
    throw s!"ExportTable code[{codeId}] exceeded maxNodes ({v.limits.maxNodes})"
  return stats

/-- O(1) check that `msgId` is in-bounds and within `maxDepth` and `maxNodes`. -/
def checkMessage (v : ValidatedExportTable) (msgId : Nat) : Except String NodeStats := do
  let some stats := v.msgStats[msgId]?
    | throw s!"out-of-bounds messageContents index: {msgId} (size {v.table.messageContents.size})"
  if stats.depth > v.limits.maxDepth then
    throw s!"ExportTable messageContents[{msgId}] exceeded maxDepth ({v.limits.maxDepth})"
  if stats.expandedNodes > v.limits.maxNodes then
    throw s!"ExportTable messageContents[{msgId}] exceeded maxNodes ({v.limits.maxNodes})"
  return stats

/-- O(roots) check validating a set of root `codeIds` and `msgIds` against one
shared `limits.maxNodes` expanded-node budget. -/
def checkRoots (v : ValidatedExportTable) (codeIds msgIds : Array Nat) : Except String Nat := do
  let mut total := 0
  for codeId in codeIds do
    let stats ← v.checkCode codeId
    total := total + stats.expandedNodes
    if total > v.limits.maxNodes then
      throw s!"ExportTable roots exceeded shared maxNodes ({v.limits.maxNodes})"
  for msgId in msgIds do
    let stats ← v.checkMessage msgId
    total := total + stats.expandedNodes
    if total > v.limits.maxNodes then
      throw s!"ExportTable roots exceeded shared maxNodes ({v.limits.maxNodes})"
  return total

end ValidatedExportTable

end VersoCast.DocIR
