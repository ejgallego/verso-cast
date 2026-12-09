/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR.ExportTable.Types
public import Lean.Data.Json
public import Std.Data.HashMap
public import SubVerso.Highlighting.Highlighted
public import SubVerso.Highlighting.Export

/-! Native `ToJson`/`FromJson` codecs and `SubVerso.Highlighting` lowering for
`VersoCast.DocIR.ExportTable`. Pure Lean (zero `Vir.*` imports); browser VIR
entry points import `VersoCast.DocIR.ExportTable.Types` instead so
`Lean.Data.Json` stays out of Wasm bundles. -/

public section
namespace VersoCast.DocIR
open Lean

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

instance : FromJson TokenKindTag where
  fromJson?
    | .str s => match ofTag? s with
      | some k => pure k
      | none => throw s!"unknown TokenKindTag: {s}"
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

partial def toJson : FormatNode → Json
  | .nil => .null
  | .line => Json.num 1
  | .align force => .arr #[Json.num 2, .bool force]
  | .text s => .str s
  | .nest indent body => .arr #[Json.num 3, Lean.toJson indent, body.toJson]
  | .append l r => .arr #[Json.num 4, l.toJson, r.toJson]
  | .group body false => .arr #[Json.num 5, body.toJson]
  | .group body true => .arr #[Json.num 6, body.toJson]
  | .tag n body => .arr #[Json.num 7, Json.num n, body.toJson]

partial def fromJson? : Json → Except String FormatNode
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
      return .nest (← Lean.fromJson? indentJson) (← fromJson? bodyJson)
    | 4 =>
      let some lJson := items[1]? | throw "FormatNode.append missing left"
      let some rJson := items[2]? | throw "FormatNode.append missing right"
      if items.size != 3 then throw "FormatNode.append expects 3 items"
      return .append (← fromJson? lJson) (← fromJson? rJson)
    | 5 =>
      let some bodyJson := items[1]? | throw "FormatNode.group missing body"
      if items.size != 2 then throw "FormatNode.group expects 2 items"
      return .group (← fromJson? bodyJson) false
    | 6 =>
      let some bodyJson := items[1]? | throw "FormatNode.group(fill) missing body"
      if items.size != 2 then throw "FormatNode.group(fill) expects 2 items"
      return .group (← fromJson? bodyJson) true
    | 7 =>
      let some idJson := items[1]? | throw "FormatNode.tag missing id"
      let some bodyJson := items[2]? | throw "FormatNode.tag missing body"
      if items.size != 3 then throw "FormatNode.tag expects 3 items"
      return .tag (← Lean.fromJson? idJson) (← fromJson? bodyJson)
    | other => throw s!"unknown FormatNode tag: {other}"
  | other => throw s!"expected FormatNode, got {other.compress}"

instance : ToJson FormatNode := ⟨FormatNode.toJson⟩
instance : FromJson FormatNode := ⟨FormatNode.fromJson?⟩

end FormatNode

namespace FormatAnnotation

def toJson (ann : FormatAnnotation) : Json :=
  let fields : List (String × Json) := [("k", Lean.toJson ann.kind)] ++
    match ann.bind? with
    | some b => [("bind", .str b)]
    | none => []
  Json.mkObj fields

def fromJson? (json : Json) : Except String FormatAnnotation := do
  let kind ← json.getObjValAs? TokenKindTag "k"
  let bind? ← match json.getObjVal? "bind" with
    | .ok .null => pure none
    | .ok v => some <$> Lean.fromJson? v
    | .error _ => pure none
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
into a pure semantic `RichFormat` with zero raw CSS strings. -/
def ofSubVersoJson? (raw : String) : Option RichFormat :=
  match parse raw with
  | .ok rf => some rf
  | .error _ => none
where
  parse (raw : String) : Except String RichFormat := do
    let json ← Json.parse raw
    let fmt ← json.getObjValAs? FormatNode "fmt"
    let mut anns : Array (Nat × FormatAnnotation) := #[]
    match json.getObjVal? "annotations" with
    | .ok (.obj entries) =>
      for (k, v) in entries.toList do
        let some id := k.toNat? | throw s!"non-numeric annotation key: {k}"
        let css ← v.getObjValAs? String "cssClass"
        let kind := (TokenKindTag.ofCssClass? css).getD .unknown
        let bind? ← match v.getObjVal? "binding" with
          | .ok .null => pure none
          | .ok b => some <$> Lean.fromJson? b
          | .error _ => pure none
        anns := anns.push (id, { kind, bind? })
    | _ => pure ()
    let sorted := anns.qsort fun a b => a.1 < b.1
    return { fmt, annotations := sorted }

end RichFormat

private def optField [ToJson α] (name : String) : Option α → List (String × Json)
  | some v => [(name, Lean.toJson v)]
  | none => []

private def getOptField? [FromJson α] (json : Json) (name : String) : Except String (Option α) :=
  match json.getObjVal? name with
  | .ok .null => pure none
  | .ok v => some <$> Lean.fromJson? v
  | .error _ => pure none

namespace ExportToken

def toJson (tok : ExportToken) : Json :=
  Json.mkObj <|
    [("k", Lean.toJson tok.k), ("c", .str tok.c)] ++
    optField "decl" tok.decl? ++
    optField "bind" tok.bind? ++
    optField "isDef" tok.isDef? ++
    optField "opt" tok.opt? ++
    optField "info" tok.info?

def fromJson? (json : Json) : Except String ExportToken := do
  let k ← json.getObjValAs? TokenKindTag "k"
  let c ← json.getObjValAs? String "c"
  let decl? ← getOptField? json "decl"
  let bind? ← getOptField? json "bind"
  let isDef? ← getOptField? json "isDef"
  let opt? ← getOptField? json "opt"
  let info? ← getOptField? json "info"
  return { k, c, decl?, bind?, isDef?, opt?, info? }

instance : ToJson ExportToken := ⟨ExportToken.toJson⟩
instance : FromJson ExportToken := ⟨ExportToken.fromJson?⟩

end ExportToken

namespace ExportTokenInfo

def toJson (info : ExportTokenInfo) : Json :=
  Json.mkObj <|
    optField "signature" info.signature? ++
    optField "type" info.type? ++
    optField "doc" info.doc? ++
    optField "signatureFormat" info.signatureFormat? ++
    optField "typeFormat" info.typeFormat? ++
    optField "value" info.value?

def fromJson? (json : Json) : Except String ExportTokenInfo := do
  let _ ← json.getObj?
  let signature? ← getOptField? json "signature"
  let type? ← getOptField? json "type"
  let doc? ← getOptField? json "doc"
  let signatureFormat? ← getOptField? json "signatureFormat"
  let typeFormat? ← getOptField? json "typeFormat"
  let value? ← getOptField? json "value"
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
    optField "ppType" hyp.ppType?

def fromJson? (json : Json) : Except String ExportHypothesis := do
  let names ← json.getObjValAs? (Array Nat) "names"
  let typeAndVal ← json.getObjValAs? Nat "typeAndVal"
  let ppType? ← getOptField? json "ppType"
  return { names, typeAndVal, ppType? }

instance : ToJson ExportHypothesis := ⟨ExportHypothesis.toJson⟩
instance : FromJson ExportHypothesis := ⟨ExportHypothesis.fromJson?⟩

end ExportHypothesis

namespace ExportGoal

def toJson (goal : ExportGoal) : Json :=
  Json.mkObj <|
    optField "name" goal.name? ++
    [("goalPrefix", .str goal.goalPrefix),
     ("hypotheses", Json.arr (goal.hypotheses.map ExportHypothesis.toJson)),
     ("conclusion", Lean.toJson goal.conclusion)] ++
    optField "ppConclusion" goal.ppConclusion?

def fromJson? (json : Json) : Except String ExportGoal := do
  let name? ← getOptField? json "name"
  let goalPrefix ← json.getObjValAs? String "goalPrefix"
  let hypotheses ← json.getObjValAs? (Array ExportHypothesis) "hypotheses"
  let conclusion ← json.getObjValAs? Nat "conclusion"
  let ppConclusion? ← getOptField? json "ppConclusion"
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

/-- Lower a `SubVerso.Highlighting.Token` into lightweight `ExportToken` +
deduplicated lazy `ExportTokenInfo`. -/
def addToken (tok : SubVerso.Highlighting.Token) : StateM Builder Nat := do
  let bindStr := tok.kind.binding
  let bind? := if bindStr.isEmpty then none else some bindStr
  let k := TokenKindTag.ofSubVerso tok.kind
  let (decl?, isDef?, opt?, info) : Option String × Option Bool × Option String × ExportTokenInfo :=
    match tok.kind with
    | .const name sig docs isDef sigFmt =>
      (some name.toString, if isDef then some true else none, none,
       { signature? := some sig, doc? := docs, signatureFormat? := sigFmt.bind RichFormat.ofSubVersoJson? })
    | .anonCtor name sig docs sigFmt =>
      (some name.toString, none, none,
       { signature? := some sig, doc? := docs, signatureFormat? := sigFmt.bind RichFormat.ofSubVersoJson? })
    | .var _ type tyFmt =>
      (none, none, none,
       { type? := some type, typeFormat? := tyFmt.bind RichFormat.ofSubVersoJson? })
    | .wildcard type tyFmt =>
      (none, none, none,
       { type? := some type, typeFormat? := tyFmt.bind RichFormat.ofSubVersoJson? })
    | .option name declName docs =>
      (some declName.toString, none, some name.toString, { doc? := docs })
    | .keyword name _ docs | .delim name _ docs
    | .operator name _ docs | .bracket name _ docs | .separator name _ docs =>
      (name.map (·.toString), none, none, { doc? := docs })
    | .sort doc? =>
      (none, none, none, { doc? := doc? })
    | .str decoded _ =>
      (none, none, none, { value? := decoded })
    | .num type? tyFmt =>
      (none, none, none,
       { type? := type?, typeFormat? := tyFmt.bind RichFormat.ofSubVersoJson? })
    | .char ch =>
      (none, none, none, { value? := some (String.singleton ch) })
    | .withType type =>
      (none, none, none, { type? := some type })
    | .levelVar name | .moduleName name =>
      (some name.toString, none, none, {})
    | .levelOp op =>
      (none, none, none, { value? := some op })
    | .levelConst n =>
      (none, none, none, { value? := some (toString n) })
    | .docComment | .lineComment | .blockComment | .commentDelim | .unknown =>
      (none, none, none, {})
  let info? ← internTokenInfo info
  internToken { k, c := tok.content, decl?, bind?, isDef?, opt?, info? }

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

mutual
  private partial def remapGoal (src : SubVerso.Highlighting.Export) (maxDepth depth key : Nat) : RemapM Nat := do
    if depth > maxDepth then throw s!"SubVerso.Export remap exceeded maxDepth ({maxDepth})"
    if let some id := (← get).goals[key]? then return id
    let some g := src.goals.get? key
      | throw s!"missing SubVerso.Export goal key {key}"
    let hypotheses ← g.hypotheses.mapM fun hyp => do
      let names ← hyp.names.mapM (remapToken src)
      let typeAndVal ← remapCode src maxDepth (depth + 1) hyp.typeAndVal
      return ({ names, typeAndVal, ppType? := hyp.ppType.bind RichFormat.ofSubVersoJson? } : ExportHypothesis)
    let conclusion ← remapCode src maxDepth (depth + 1) g.conclusion
    let id ← (internGoal {
      name? := g.name
      goalPrefix := g.goalPrefix
      hypotheses
      conclusion
      ppConclusion? := g.ppConclusion.bind RichFormat.ofSubVersoJson?
    } : StateM Builder Nat)
    modify fun st => { st with goals := st.goals.insert key id }
    return id

  private partial def remapMsg (src : SubVerso.Highlighting.Export) (maxDepth depth key : Nat) : RemapM Nat := do
    if depth > maxDepth then throw s!"SubVerso.Export remap exceeded maxDepth ({maxDepth})"
    if let some id := (← get).msgs[key]? then return id
    let some m := src.messageContents.get? key
      | throw s!"missing SubVerso.Export messageContents key {key}"
    let node : ExportMsgNode ← match m with
      | .text s => pure (.text s)
      | .goal gKey => .goal <$> remapGoal src maxDepth (depth + 1) gKey
      | .term cKey => .term <$> remapCode src maxDepth (depth + 1) cKey
      | .trace cls inner children collapsed => do
        let innerId ← remapMsg src maxDepth (depth + 1) inner
        let childIds ← children.mapM (remapMsg src maxDepth (depth + 1))
        pure (.trace cls.toString innerId childIds collapsed)
      | .append items => .append <$> items.mapM (remapMsg src maxDepth (depth + 1))
    let id ← (internMsg node : StateM Builder Nat)
    modify fun st => { st with msgs := st.msgs.insert key id }
    return id

  private partial def remapCode (src : SubVerso.Highlighting.Export) (maxDepth depth key : Nat) : RemapM Nat := do
    if depth > maxDepth then throw s!"SubVerso.Export remap exceeded maxDepth ({maxDepth})"
    if let some id := (← get).code[key]? then return id
    let some c := src.code.get? key
      | throw s!"missing SubVerso.Export code key {key}"
    let node : ExportCodeNode ← match c with
      | .token tokKey => .token <$> remapToken src tokKey
      | .text s => pure (.text s)
      | .unparsed s => pure (.unparsed s)
      | .seq items => .seq <$> items.mapM (remapCode src maxDepth (depth + 1))
      | .span info inner => do
        let remapped ← info.mapM fun (sev, mKey) => do
          return (Severity.ofSubVerso sev, ← remapMsg src maxDepth (depth + 1) mKey)
        pure (.span remapped (← remapCode src maxDepth (depth + 1) inner))
      | .tactics goalKeys startPos endPos inner => do
        let goalIds ← goalKeys.mapM (remapGoal src maxDepth (depth + 1))
        pure (.tactics goalIds startPos endPos (← remapCode src maxDepth (depth + 1) inner))
      | .point sev mKey =>
        pure (.point (Severity.ofSubVerso sev) (← remapMsg src maxDepth (depth + 1) mKey))
    let id ← (internCode node : StateM Builder Nat)
    modify fun st => { st with code := st.code.insert key id }
    return id
end

/-- Remap a root `key` from an upstream `SubVerso.Highlighting.Export` table
directly into dense per-table arrays in `Builder`, preserving DAG sharing while
enforcing `maxDepth`. -/
def addSubVersoExport (src : SubVerso.Highlighting.Export) (rootKey : Nat)
    (maxDepth : Nat := 128) : ExceptT String (StateM Builder) Nat := do
  let (codeId, _) ← (remapCode src maxDepth 0 rootKey).run {}
  return codeId

end Builder

/-- Convenience entry point for exporting a single `Highlighted` value into a fresh `ExportTable`. -/
def ofHighlighted (hl : SubVerso.Highlighting.Highlighted) : ExportTable × Nat :=
  let (rootId, builder) := (Builder.addHighlighted hl).run {}
  (builder.table, rootId)

end ExportTable

end VersoCast.DocIR
