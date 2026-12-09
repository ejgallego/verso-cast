/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR.ExportTable.Types
public import Lean.Data.Json
public import Std.Data.HashMap
public import SubVerso.Highlighting.Highlighted
public import SubVerso.Highlighting.Export

/-! Native `ToJson`/`FromJson` codecs and `SubVerso.Highlighting` lowering for
`VersoCast.DocIR.ExportTable`.

Pure Lean (zero `Verso.*`, zero `Vir.*` imports); lives in the dedicated
`VersoCastDocIR` library so `precompileModules := true` native consumers can
import and link it without pulling VIR C objects into the build.

Forward-compatibility policy:
- Unknown `TokenKindTag` strings decode as `.unknown` rather than failing.
- Unknown object fields are ignored on decode.
- Every recursive parser and remapper is total (fuel-bounded, zero `partial`). -/

public section
namespace VersoCast.DocIR
open Lean

/-- Default recursion fuel for decoding untrusted nested JSON structures. -/
def maxJsonParseDepth : Nat := 128

/-- Shared optional JSON object field serializer (omits `none`). -/
def optJsonField [ToJson α] (name : String) : Option α → List (String × Json)
  | some v => [(name, Lean.toJson v)]
  | none => []

/-- Shared optional JSON object field parser (treats missing or `null` as `none`). -/
def getOptJsonField? [FromJson α] (json : Json) (name : String) : Except String (Option α) :=
  match json.getObjVal? name with
  | .ok .null => pure none
  | .ok v => some <$> Lean.fromJson? v
  | .error _ => pure none

namespace TokenKindTag

def ofSubVerso : SubVerso.Highlighting.Token.Kind → TokenKindTag
  | .keyword .. => .keyword
  | .delim .. => .delim
  | .const .. => .const
  | .anonCtor .. => .anonCtor
  | .var .. => .var
  | .wildcard .. => .wildcard
  | .str _ true => .strInterpolation
  | .str _ false => .str
  | .option .. => .option
  | .docComment => .docComment
  | .sort .. => .sort
  | .levelVar .. => .levelVar
  | .levelOp .. => .levelOp
  | .levelConst .. => .levelConst
  | .moduleName .. => .moduleName
  | .withType .. => .withType
  | .num .. => .num
  | .char .. => .char
  | .lineComment => .lineComment
  | .blockComment => .blockComment
  | .commentDelim => .commentDelim
  | .operator .. => .operator
  | .bracket .. => .bracket
  | .separator .. => .separator
  | .unknown => .unknown

instance : ToJson TokenKindTag where
  toJson k := Json.str k.toTag

/-- Forward-compatible decoder: unknown token kind strings degrade to `.unknown`
so adding a new SubVerso token kind does not break existing v1 readers. -/
instance : FromJson TokenKindTag where
  fromJson?
    | .str s => pure ((ofTag? s).getD .unknown)
    | other => throw s!"expected TokenKindTag string, got {other.compress}"

end TokenKindTag

namespace Severity

def ofSubVerso : SubVerso.Highlighting.Highlighted.Span.Kind → Severity
  | .error => .error
  | .warning => .warning
  | .info => .info

def toSubVerso : Severity → SubVerso.Highlighting.Highlighted.Span.Kind
  | .error => .error
  | .warning => .warning
  | .info => .info

instance : ToJson Severity where
  toJson s := Json.str s.toTag

instance : FromJson Severity where
  fromJson?
    | .str s => match ofTag? s with
      | some sev => pure sev
      | none => throw s!"unknown Severity: {s}"
    | other => throw s!"expected Severity string, got {other.compress}"

end Severity

namespace FormatNode

def toJson : FormatNode → Json
  | .nil => .null
  | .line => Json.num 1
  | .align force => .arr #[Json.num 2, .bool force]
  | .text s => .str s
  | .nest indent body => .arr #[Json.num 3, Lean.toJson indent, body.toJson]
  | .append l r => .arr #[Json.num 4, l.toJson, r.toJson]
  | .group body false => .arr #[Json.num 5, body.toJson]
  | .group body true => .arr #[Json.num 6, body.toJson]
  | .tag n body => .arr #[Json.num 7, Json.num n, body.toJson]

private def fromJsonFuel : Nat → Json → Except String FormatNode
  | 0, _ => throw s!"FormatNode JSON exceeded maxDepth ({maxJsonParseDepth})"
  | fuel + 1, json =>
    match json with
    | .null => pure .nil
    | .str s => pure (.text s)
    | .num n =>
      if n == (1 : JsonNumber) then pure .line
      else throw s!"unexpected FormatNode number: {n}"
    | .arr items => do
      let some tagJson := items[0]? | throw "empty FormatNode array"
      let tag ← Lean.fromJson? (α := Nat) tagJson
      match tag with
      | 2 =>
        let some forceJson := items[1]? | throw "FormatNode.align missing force"
        if items.size != 2 then throw "FormatNode.align expects 2 items"
        return .align (← Lean.fromJson? forceJson)
      | 3 =>
        let some indentJson := items[1]? | throw "FormatNode.nest missing indent"
        let some bodyJson := items[2]? | throw "FormatNode.nest missing body"
        if items.size != 3 then throw "FormatNode.nest expects 3 items"
        return .nest (← Lean.fromJson? indentJson) (← fromJsonFuel fuel bodyJson)
      | 4 =>
        let some lJson := items[1]? | throw "FormatNode.append missing left"
        let some rJson := items[2]? | throw "FormatNode.append missing right"
        if items.size != 3 then throw "FormatNode.append expects 3 items"
        return .append (← fromJsonFuel fuel lJson) (← fromJsonFuel fuel rJson)
      | 5 =>
        let some bodyJson := items[1]? | throw "FormatNode.group missing body"
        if items.size != 2 then throw "FormatNode.group expects 2 items"
        return .group (← fromJsonFuel fuel bodyJson) false
      | 6 =>
        let some bodyJson := items[1]? | throw "FormatNode.group(fill) missing body"
        if items.size != 2 then throw "FormatNode.group(fill) expects 2 items"
        return .group (← fromJsonFuel fuel bodyJson) true
      | 7 =>
        let some idJson := items[1]? | throw "FormatNode.tag missing id"
        let some bodyJson := items[2]? | throw "FormatNode.tag missing body"
        if items.size != 3 then throw "FormatNode.tag expects 3 items"
        return .tag (← Lean.fromJson? idJson) (← fromJsonFuel fuel bodyJson)
      | other => throw s!"unknown FormatNode tag: {other}"
    | other => throw s!"expected FormatNode, got {other.compress}"

def fromJson? (json : Json) : Except String FormatNode :=
  fromJsonFuel (maxJsonParseDepth + 1) json

instance : ToJson FormatNode := ⟨FormatNode.toJson⟩
instance : FromJson FormatNode := ⟨FormatNode.fromJson?⟩

end FormatNode

namespace FormatAnnotation

def toJson (ann : FormatAnnotation) : Json :=
  Json.mkObj <| [("k", Lean.toJson ann.kind)] ++ optJsonField "bind" ann.bind?

def fromJson? (json : Json) : Except String FormatAnnotation := do
  let kind ← json.getObjValAs? TokenKindTag "k"
  let bind? ← getOptJsonField? json "bind"
  return { kind, bind? }

instance : ToJson FormatAnnotation := ⟨FormatAnnotation.toJson⟩
instance : FromJson FormatAnnotation := ⟨FormatAnnotation.fromJson?⟩

end FormatAnnotation

namespace RichFormat

def toJson (rf : RichFormat) : Json :=
  let base : List (String × Json) := [("fmt", Lean.toJson rf.fmt)]
  let fields := if rf.annotations.isEmpty then base
    else base ++ [("annotations", Json.arr (rf.annotations.map fun (id, ann) =>
      Json.arr #[Lean.toJson id, Lean.toJson ann]))]
  Json.mkObj fields

def fromJson? (json : Json) : Except String RichFormat := do
  let fmt ← json.getObjValAs? FormatNode "fmt"
  let annotations ← match json.getObjVal? "annotations" with
    | .ok .null => pure #[]
    | .ok (.arr items) => items.mapM fun item => do
      let .arr pair := item | throw "expected [tagId, annotation] pair"
      if pair.size != 2 then throw "expected 2-element annotation pair"
      let id ← Lean.fromJson? (α := Nat) pair[0]!
      let ann ← Lean.fromJson? (α := FormatAnnotation) pair[1]!
      return (id, ann)
    | .ok other => throw s!"expected annotations array, got {other.compress}"
    | .error _ => pure #[]
  return { fmt, annotations }

instance : ToJson RichFormat := ⟨RichFormat.toJson⟩
instance : FromJson RichFormat := ⟨RichFormat.fromJson?⟩

/-- Lower an upstream `SubVerso.Highlighting.formatDataToJson` string
(`{"fmt": ..., "annotations": {"0": {"cssClass": "...", "binding": "..."}}}`)
into a pure semantic `RichFormat` with zero raw CSS strings.
Reports an error if JSON is malformed or carries an unrecognized `cssClass`. -/
def ofSubVersoJson (raw : String) : Except String RichFormat := do
  let json ← Json.parse raw
  let fmt ← json.getObjValAs? FormatNode "fmt"
  let mut anns : Array (Nat × FormatAnnotation) := #[]
  match json.getObjVal? "annotations" with
  | .ok (.obj entries) =>
    for (k, v) in entries.toList do
      let some id := k.toNat? | throw s!"non-numeric annotation key: {k}"
      let css ← v.getObjValAs? String "cssClass"
      let some kind := TokenKindTag.ofCssClass? css
        | throw s!"unrecognized SubVerso cssClass in rich format annotation: {css}"
      let bind? ← getOptJsonField? v "binding"
      anns := anns.push (id, { kind, bind? })
  | .ok .null | .error _ => pure ()
  | .ok other => throw s!"expected annotations object, got {other.compress}"
  let sorted := anns.qsort fun a b => a.1 < b.1
  return { fmt, annotations := sorted }

/-- Lenient lowering for build-time callers that prefer dropping malformed rich
format strings over failing compilation. -/
def ofSubVersoJson? (raw : String) : Option RichFormat :=
  (ofSubVersoJson raw).toOption

end RichFormat

namespace ExportToken

def toJson (tok : ExportToken) : Json :=
  Json.mkObj <|
    [("k", Lean.toJson tok.k), ("c", .str tok.c)] ++
    optJsonField "decl" tok.decl? ++
    optJsonField "bind" tok.bind? ++
    (if tok.isDef then [("isDef", .bool true)] else []) ++
    optJsonField "opt" tok.opt? ++
    optJsonField "info" tok.info?

def fromJson? (json : Json) : Except String ExportToken := do
  let k ← json.getObjValAs? TokenKindTag "k"
  let c ← json.getObjValAs? String "c"
  let decl? ← getOptJsonField? json "decl"
  let bind? ← getOptJsonField? json "bind"
  let isDef := (← getOptJsonField? json "isDef").getD false
  let opt? ← getOptJsonField? json "opt"
  let info? ← getOptJsonField? json "info"
  return { k, c, decl?, bind?, isDef, opt?, info? }

instance : ToJson ExportToken := ⟨ExportToken.toJson⟩
instance : FromJson ExportToken := ⟨ExportToken.fromJson?⟩

end ExportToken

namespace ExportTokenInfo

def toJson (info : ExportTokenInfo) : Json :=
  Json.mkObj <|
    optJsonField "signature" info.signature? ++
    optJsonField "type" info.type? ++
    optJsonField "doc" info.doc? ++
    optJsonField "signatureFormat" info.signatureFormat? ++
    optJsonField "typeFormat" info.typeFormat? ++
    optJsonField "value" info.value?

def fromJson? (json : Json) : Except String ExportTokenInfo := do
  let _ ← json.getObj?
  let signature? ← getOptJsonField? json "signature"
  let type? ← getOptJsonField? json "type"
  let doc? ← getOptJsonField? json "doc"
  let signatureFormat? ← getOptJsonField? json "signatureFormat"
  let typeFormat? ← getOptJsonField? json "typeFormat"
  let value? ← getOptJsonField? json "value"
  return { signature?, type?, doc?, signatureFormat?, typeFormat?, value? }

instance : ToJson ExportTokenInfo := ⟨ExportTokenInfo.toJson⟩
instance : FromJson ExportTokenInfo := ⟨ExportTokenInfo.fromJson?⟩

end ExportTokenInfo

namespace ExportCodeNode

def toJson : ExportCodeNode → Json
  | .token tokenId => .arr #[.str "t", Lean.toJson tokenId]
  | .text value => .arr #[.str "s", .str value]
  | .unparsed value => .arr #[.str "u", .str value]
  | .seq codeIds => .arr #[.str "seq", Lean.toJson codeIds]
  | .span info codeId =>
    let spans := Json.arr (info.map fun (sev, msgId) => .arr #[Lean.toJson sev, Lean.toJson msgId])
    .arr #[.str "span", spans, Lean.toJson codeId]
  | .tactics goalIds startPos endPos codeId =>
    .arr #[.str "tactics", Lean.toJson goalIds, Lean.toJson startPos, Lean.toJson endPos, Lean.toJson codeId]
  | .point severity msgId => .arr #[.str "point", Lean.toJson severity, Lean.toJson msgId]

def fromJson? (json : Json) : Except String ExportCodeNode := do
  let .arr items := json | throw s!"expected ExportCodeNode array, got {json.compress}"
  let some (Json.str tag) := items[0]? | throw "ExportCodeNode missing string tag"
  match tag with
  | "t" =>
    if items.size != 2 then throw "ExportCodeNode.token expects 2 items"
    return .token (← Lean.fromJson? items[1]!)
  | "s" =>
    if items.size != 2 then throw "ExportCodeNode.text expects 2 items"
    return .text (← Lean.fromJson? items[1]!)
  | "u" =>
    if items.size != 2 then throw "ExportCodeNode.unparsed expects 2 items"
    return .unparsed (← Lean.fromJson? items[1]!)
  | "seq" =>
    if items.size != 2 then throw "ExportCodeNode.seq expects 2 items"
    return .seq (← Lean.fromJson? items[1]!)
  | "span" =>
    if items.size != 3 then throw "ExportCodeNode.span expects 3 items"
    let .arr rawSpans := items[1]! | throw "ExportCodeNode.span info must be an array"
    let info ← rawSpans.mapM fun entry => do
      let .arr pair := entry | throw "ExportCodeNode.span entry must be [severity, msgId]"
      if pair.size != 2 then throw "ExportCodeNode.span entry expects 2 items"
      return (← Lean.fromJson? pair[0]!, ← Lean.fromJson? pair[1]!)
    return .span info (← Lean.fromJson? items[2]!)
  | "tactics" =>
    if items.size != 5 then throw "ExportCodeNode.tactics expects 5 items"
    return .tactics
      (← Lean.fromJson? items[1]!)
      (← Lean.fromJson? items[2]!)
      (← Lean.fromJson? items[3]!)
      (← Lean.fromJson? items[4]!)
  | "point" =>
    if items.size != 3 then throw "ExportCodeNode.point expects 3 items"
    return .point (← Lean.fromJson? items[1]!) (← Lean.fromJson? items[2]!)
  | other => throw s!"unknown ExportCodeNode tag: {other}"

instance : ToJson ExportCodeNode := ⟨ExportCodeNode.toJson⟩
instance : FromJson ExportCodeNode := ⟨ExportCodeNode.fromJson?⟩

end ExportCodeNode

namespace ExportMsgNode

def toJson : ExportMsgNode → Json
  | .text value => .arr #[.str "text", .str value]
  | .goal goalId => .arr #[.str "goal", Lean.toJson goalId]
  | .term codeId => .arr #[.str "term", Lean.toJson codeId]
  | .trace cls msgId children collapsed =>
    .arr #[.str "trace", .str cls, Lean.toJson msgId, Lean.toJson children, .bool collapsed]
  | .append msgIds => .arr #[.str "append", Lean.toJson msgIds]

def fromJson? (json : Json) : Except String ExportMsgNode := do
  let .arr items := json | throw s!"expected ExportMsgNode array, got {json.compress}"
  let some (Json.str tag) := items[0]? | throw "ExportMsgNode missing string tag"
  match tag with
  | "text" =>
    if items.size != 2 then throw "ExportMsgNode.text expects 2 items"
    return .text (← Lean.fromJson? items[1]!)
  | "goal" =>
    if items.size != 2 then throw "ExportMsgNode.goal expects 2 items"
    return .goal (← Lean.fromJson? items[1]!)
  | "term" =>
    if items.size != 2 then throw "ExportMsgNode.term expects 2 items"
    return .term (← Lean.fromJson? items[1]!)
  | "trace" =>
    if items.size != 5 then throw "ExportMsgNode.trace expects 5 items"
    return .trace
      (← Lean.fromJson? items[1]!)
      (← Lean.fromJson? items[2]!)
      (← Lean.fromJson? items[3]!)
      (← Lean.fromJson? items[4]!)
  | "append" =>
    if items.size != 2 then throw "ExportMsgNode.append expects 2 items"
    return .append (← Lean.fromJson? items[1]!)
  | other => throw s!"unknown ExportMsgNode tag: {other}"

instance : ToJson ExportMsgNode := ⟨ExportMsgNode.toJson⟩
instance : FromJson ExportMsgNode := ⟨ExportMsgNode.fromJson?⟩

end ExportMsgNode

namespace ExportHypothesis

def toJson (hyp : ExportHypothesis) : Json :=
  Json.mkObj <|
    [("names", Lean.toJson hyp.names), ("typeAndVal", Lean.toJson hyp.typeAndVal)] ++
    optJsonField "ppType" hyp.ppType?

def fromJson? (json : Json) : Except String ExportHypothesis := do
  let names ← json.getObjValAs? (Array Nat) "names"
  let typeAndVal ← json.getObjValAs? Nat "typeAndVal"
  let ppType? ← getOptJsonField? json "ppType"
  return { names, typeAndVal, ppType? }

instance : ToJson ExportHypothesis := ⟨ExportHypothesis.toJson⟩
instance : FromJson ExportHypothesis := ⟨ExportHypothesis.fromJson?⟩

end ExportHypothesis

namespace ExportGoal

def toJson (goal : ExportGoal) : Json :=
  Json.mkObj <|
    optJsonField "name" goal.name? ++
    [("goalPrefix", .str goal.goalPrefix),
     ("hypotheses", Json.arr (goal.hypotheses.map ExportHypothesis.toJson)),
     ("conclusion", Lean.toJson goal.conclusion)] ++
    optJsonField "ppConclusion" goal.ppConclusion?

def fromJson? (json : Json) : Except String ExportGoal := do
  let name? ← getOptJsonField? json "name"
  let goalPrefix ← json.getObjValAs? String "goalPrefix"
  let hypotheses ← json.getObjValAs? (Array ExportHypothesis) "hypotheses"
  let conclusion ← json.getObjValAs? Nat "conclusion"
  let ppConclusion? ← getOptJsonField? json "ppConclusion"
  return { name?, goalPrefix, hypotheses, conclusion, ppConclusion? }

instance : ToJson ExportGoal := ⟨ExportGoal.toJson⟩
instance : FromJson ExportGoal := ⟨ExportGoal.fromJson?⟩

end ExportGoal

namespace ExportTable

def toJson (table : ExportTable) : Json :=
  Json.mkObj [
    ("tokens", Json.arr (table.tokens.map ExportToken.toJson)),
    ("tokenInfos", Json.arr (table.tokenInfos.map ExportTokenInfo.toJson)),
    ("code", Json.arr (table.code.map ExportCodeNode.toJson)),
    ("messageContents", Json.arr (table.messageContents.map ExportMsgNode.toJson)),
    ("goals", Json.arr (table.goals.map ExportGoal.toJson))
  ]

def fromJson? (json : Json) : Except String ExportTable := do
  let tokens ← json.getObjValAs? (Array ExportToken) "tokens"
  let tokenInfos ← json.getObjValAs? (Array ExportTokenInfo) "tokenInfos"
  let code ← json.getObjValAs? (Array ExportCodeNode) "code"
  let messageContents ← json.getObjValAs? (Array ExportMsgNode) "messageContents"
  let goals ← json.getObjValAs? (Array ExportGoal) "goals"
  return { tokens, tokenInfos, code, messageContents, goals }

instance : ToJson ExportTable := ⟨ExportTable.toJson⟩
instance : FromJson ExportTable := ⟨ExportTable.fromJson?⟩

/-- Decode and validate an `ExportTable` in one step (returns a `ValidatedExportTable`). -/
def fromJsonValidated? (json : Json) (limits : WalkLimits := {}) :
    Except String ValidatedExportTable := do
  let table ← fromJson? json
  table.validate limits

/-- Deterministic interning builder for constructing dense, deduplicated `ExportTable`s. -/
structure Builder where
  table : ExportTable := {}
  tokenIndex : Std.HashMap ExportToken Nat := {}
  tokenInfoIndex : Std.HashMap ExportTokenInfo Nat := {}
  codeIndex : Std.HashMap ExportCodeNode Nat := {}
  msgIndex : Std.HashMap ExportMsgNode Nat := {}
  goalIndex : Std.HashMap ExportGoal Nat := {}
deriving Inhabited

namespace Builder

def internTokenInfo (info : ExportTokenInfo) : StateM Builder (Option Nat) := do
  if info.isEmpty then return none
  let b ← get
  if let some id := b.tokenInfoIndex[info]? then
    return some id
  let id := b.table.tokenInfos.size
  set { b with
    table := { b.table with tokenInfos := b.table.tokenInfos.push info }
    tokenInfoIndex := b.tokenInfoIndex.insert info id }
  return some id

def internToken (tok : ExportToken) : StateM Builder Nat := do
  let b ← get
  if let some id := b.tokenIndex[tok]? then return id
  let id := b.table.tokens.size
  set { b with
    table := { b.table with tokens := b.table.tokens.push tok }
    tokenIndex := b.tokenIndex.insert tok id }
  return id

def internCode (node : ExportCodeNode) : StateM Builder Nat := do
  let b ← get
  if let some id := b.codeIndex[node]? then return id
  let id := b.table.code.size
  set { b with
    table := { b.table with code := b.table.code.push node }
    codeIndex := b.codeIndex.insert node id }
  return id

def internMsg (node : ExportMsgNode) : StateM Builder Nat := do
  let b ← get
  if let some id := b.msgIndex[node]? then return id
  let id := b.table.messageContents.size
  set { b with
    table := { b.table with messageContents := b.table.messageContents.push node }
    msgIndex := b.msgIndex.insert node id }
  return id

def internGoal (goal : ExportGoal) : StateM Builder Nat := do
  let b ← get
  if let some id := b.goalIndex[goal]? then return id
  let id := b.table.goals.size
  set { b with
    table := { b.table with goals := b.table.goals.push goal }
    goalIndex := b.goalIndex.insert goal id }
  return id

private def nonEmpty? (s : String) : Option String :=
  if s.isEmpty then none else some s

private def optNonEmpty? : Option String → Option String
  | some s => nonEmpty? s
  | none => none

/-- Lower a `SubVerso.Highlighting.Token` into lightweight `ExportToken` +
deduplicated lazy `ExportTokenInfo`.

- `decl?` is set ONLY for actual Lean declarations (`.const`, `.anonCtor`, and
  `.option`'s `declName`) so interactive declaration inspection never fires on
  keywords, level variables, or module names.
- `bind?` is set ONLY for local variables (`var-<id>`) and syntax occurrence
  tokens (`kw-occ-<id>`), omitting redundant `const-` fields and upstream's
  hash-dependent `sort-<hash>`. -/
def addToken (tok : SubVerso.Highlighting.Token) : StateM Builder Nat := do
  let bind? : Option String := match tok.kind with
    | .var ⟨v⟩ .. => nonEmpty? v.toString |>.map ("var-" ++ ·)
    | .keyword _ (some occ) _
    | .delim _ (some occ) _
    | .operator _ (some occ) _
    | .bracket _ (some occ) _
    | .separator _ (some occ) _ => nonEmpty? occ |>.map ("kw-occ-" ++ ·)
    | _ => none
  let k := TokenKindTag.ofSubVerso tok.kind
  let (decl?, isDef, opt?, info) : Option String × Bool × Option String × ExportTokenInfo :=
    match tok.kind with
    | .const name sig docs isDef sigFmt =>
      (some name.toString, isDef, none,
       { signature? := nonEmpty? sig, doc? := optNonEmpty? docs,
         signatureFormat? := sigFmt.bind RichFormat.ofSubVersoJson? })
    | .anonCtor name sig docs sigFmt =>
      (some name.toString, false, none,
       { signature? := nonEmpty? sig, doc? := optNonEmpty? docs,
         signatureFormat? := sigFmt.bind RichFormat.ofSubVersoJson? })
    | .var _ type tyFmt =>
      (none, false, none,
       { type? := nonEmpty? type, typeFormat? := tyFmt.bind RichFormat.ofSubVersoJson? })
    | .wildcard type tyFmt =>
      (none, false, none,
       { type? := nonEmpty? type, typeFormat? := tyFmt.bind RichFormat.ofSubVersoJson? })
    | .option name declName docs =>
      (some declName.toString, false, some name.toString, { doc? := optNonEmpty? docs })
    | .keyword _ _ docs | .delim _ _ docs
    | .operator _ _ docs | .bracket _ _ docs | .separator _ _ docs =>
      (none, false, none, { doc? := optNonEmpty? docs })
    | .sort doc? =>
      (none, false, none, { doc? := optNonEmpty? doc? })
    | .str decoded _ =>
      (none, false, none, { value? := decoded })
    | .num type? tyFmt =>
      (none, false, none,
       { type? := optNonEmpty? type?, typeFormat? := tyFmt.bind RichFormat.ofSubVersoJson? })
    | .char ch =>
      (none, false, none, { value? := some (String.singleton ch) })
    | .withType type =>
      (none, false, none, { type? := nonEmpty? type })
    | .levelVar name | .moduleName name =>
      (none, false, none, { value? := nonEmpty? name.toString })
    | .levelOp op =>
      (none, false, none, { value? := nonEmpty? op })
    | .levelConst n =>
      (none, false, none, { value? := some (toString n) })
    | .docComment | .lineComment | .blockComment | .commentDelim | .unknown =>
      (none, false, none, {})
  let info? ← internTokenInfo info
  internToken { k, c := tok.content, decl?, bind?, isDef, opt?, info? }

mutual
  partial def addHighlighted (hl : SubVerso.Highlighting.Highlighted) : StateM Builder Nat := do
    let node : ExportCodeNode ← match hl with
      | .token tok => .token <$> addToken tok
      | .text s => pure (.text s)
      | .unparsed s => pure (.unparsed s)
      | .seq items => .seq <$> items.mapM addHighlighted
      | .span info content => do
        let remapped ← info.mapM fun (sev, msg) => do
          return (Severity.ofSubVerso sev, ← addMessageContents msg)
        pure (.span remapped (← addHighlighted content))
      | .tactics goals startPos endPos content => do
        let goalIds ← goals.mapM addGoal
        pure (.tactics goalIds startPos endPos (← addHighlighted content))
      | .point sev msg =>
        pure (.point (Severity.ofSubVerso sev) (← addMessageContents msg))
    internCode node

  partial def addMessageContents
      (msg : SubVerso.Highlighting.Highlighted.MessageContents SubVerso.Highlighting.Highlighted) :
      StateM Builder Nat := do
    let node : ExportMsgNode ← match msg with
      | .text s => pure (.text s)
      | .goal g => .goal <$> addGoal g
      | .term hl => .term <$> addHighlighted hl
      | .trace cls inner children collapsed => do
        let innerId ← addMessageContents inner
        let childIds ← children.mapM addMessageContents
        pure (.trace cls.toString innerId childIds collapsed)
      | .append items => .append <$> items.mapM addMessageContents
    internMsg node

  partial def addGoal
      (goal : SubVerso.Highlighting.Highlighted.Goal SubVerso.Highlighting.Highlighted) :
      StateM Builder Nat := do
    let hypotheses ← goal.hypotheses.mapM fun hyp => do
      let names ← hyp.names.mapM addToken
      let typeAndVal ← addHighlighted hyp.typeAndVal
      return ({ names, typeAndVal, ppType? := hyp.ppType.bind RichFormat.ofSubVersoJson? } : ExportHypothesis)
    let conclusion ← addHighlighted goal.conclusion
    internGoal {
      name? := goal.name
      goalPrefix := goal.goalPrefix
      hypotheses
      conclusion
      ppConclusion? := goal.ppConclusion.bind RichFormat.ofSubVersoJson?
    }
end

def addMessage (msg : SubVerso.Highlighting.Highlighted.Message) : StateM Builder (Severity × Nat) := do
  return (Severity.ofSubVerso msg.severity, ← addMessageContents msg.contents)

private structure RemapState where
  tokens : Std.HashMap Nat Nat := {}
  code : Std.HashMap Nat Nat := {}
  msgs : Std.HashMap Nat Nat := {}
  goals : Std.HashMap Nat Nat := {}
deriving Inhabited

private abbrev RemapM := StateT RemapState (ExceptT String (StateM Builder))

private def remapToken (src : SubVerso.Highlighting.Export) (key : Nat) : RemapM Nat := do
  if let some id := (← get).tokens[key]? then return id
  let some tok := src.tokens.get? key
    | throw s!"missing SubVerso.Export token key {key}"
  let id ← (addToken tok : StateM Builder Nat)
  modify fun st => { st with tokens := st.tokens.insert key id }
  return id

private inductive RemapTarget where
  | code (key : Nat)
  | msg (key : Nat)
  | goal (key : Nat)

private def remapFuel (src : SubVerso.Highlighting.Export) (maxDepth : Nat) :
    Nat → RemapTarget → RemapM Nat
  | 0, _ => throw s!"SubVerso.Export remap exceeded maxDepth ({maxDepth})"
  | fuel + 1, .goal key => do
    if let some id := (← get).goals[key]? then return id
    let some g := src.goals.get? key
      | throw s!"missing SubVerso.Export goal key {key}"
    let hypotheses ← g.hypotheses.mapM fun hyp => do
      let names ← hyp.names.mapM (remapToken src)
      let typeAndVal ← remapFuel src maxDepth fuel (.code hyp.typeAndVal)
      return ({ names, typeAndVal, ppType? := hyp.ppType.bind RichFormat.ofSubVersoJson? } : ExportHypothesis)
    let conclusion ← remapFuel src maxDepth fuel (.code g.conclusion)
    let id ← (internGoal {
      name? := g.name
      goalPrefix := g.goalPrefix
      hypotheses
      conclusion
      ppConclusion? := g.ppConclusion.bind RichFormat.ofSubVersoJson?
    } : StateM Builder Nat)
    modify fun st => { st with goals := st.goals.insert key id }
    return id
  | fuel + 1, .msg key => do
    if let some id := (← get).msgs[key]? then return id
    let some m := src.messageContents.get? key
      | throw s!"missing SubVerso.Export messageContents key {key}"
    let node : ExportMsgNode ← match m with
      | .text s => pure (.text s)
      | .goal gKey => .goal <$> remapFuel src maxDepth fuel (.goal gKey)
      | .term cKey => .term <$> remapFuel src maxDepth fuel (.code cKey)
      | .trace cls inner children collapsed => do
        let innerId ← remapFuel src maxDepth fuel (.msg inner)
        let childIds ← children.mapM fun child => remapFuel src maxDepth fuel (.msg child)
        pure (.trace cls.toString innerId childIds collapsed)
      | .append items => .append <$> items.mapM fun item => remapFuel src maxDepth fuel (.msg item)
    let id ← (internMsg node : StateM Builder Nat)
    modify fun st => { st with msgs := st.msgs.insert key id }
    return id
  | fuel + 1, .code key => do
    if let some id := (← get).code[key]? then return id
    let some c := src.code.get? key
      | throw s!"missing SubVerso.Export code key {key}"
    let node : ExportCodeNode ← match c with
      | .token tokKey => .token <$> remapToken src tokKey
      | .text s => pure (.text s)
      | .unparsed s => pure (.unparsed s)
      | .seq items => .seq <$> items.mapM fun item => remapFuel src maxDepth fuel (.code item)
      | .span info inner => do
        let remapped ← info.mapM fun (sev, mKey) => do
          return (Severity.ofSubVerso sev, ← remapFuel src maxDepth fuel (.msg mKey))
        pure (.span remapped (← remapFuel src maxDepth fuel (.code inner)))
      | .tactics goalKeys startPos endPos inner => do
        let goalIds ← goalKeys.mapM fun gKey => remapFuel src maxDepth fuel (.goal gKey)
        pure (.tactics goalIds startPos endPos (← remapFuel src maxDepth fuel (.code inner)))
      | .point sev mKey =>
        pure (.point (Severity.ofSubVerso sev) (← remapFuel src maxDepth fuel (.msg mKey)))
    let id ← (internCode node : StateM Builder Nat)
    modify fun st => { st with code := st.code.insert key id }
    return id

/-- Total fuel-based remapper from an upstream `SubVerso.Highlighting.Export`
table into dense per-table arrays in `Builder`, preserving DAG sharing. -/
def addSubVersoExport (src : SubVerso.Highlighting.Export) (rootKey : Nat)
    (maxDepth : Nat := 128) : ExceptT String (StateM Builder) Nat := do
  let (codeId, _) ← (remapFuel src maxDepth (maxDepth + 1) (.code rootKey)).run {}
  return codeId

end Builder

/-- Convenience entry point for exporting a single `Highlighted` value into a fresh `ExportTable`. -/
def ofHighlighted (hl : SubVerso.Highlighting.Highlighted) : ExportTable × Nat :=
  let (rootId, builder) := (Builder.addHighlighted hl).run {}
  (builder.table, rootId)

end ExportTable

end VersoCast.DocIR
