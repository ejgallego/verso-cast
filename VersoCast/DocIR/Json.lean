/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR.Types
public import VersoCast.DocIR.ExportTable
public import Lean.Data.Json

/-! Native `ToJson` and `FromJson` codecs for `verso-cast-ir` v1 (`Payload := Json`).

Pure Lean (zero `Vir.*` imports). Browser VIR entry points never import this
module — they parse the identical wire format via V8-native `Js.JSON.parse`
in `VersoCast.DocIR.Js` so `Lean.Data.Json` and `Std.Internal.Parsec` stay out
of browser Wasm bundles. -/

public section
namespace VersoCast.DocIR
open Lean

private def optField [ToJson α] (name : String) : Option α → List (String × Json)
  | some v => [(name, Lean.toJson v)]
  | none => []

private def getOptField? [FromJson α] (json : Json) (name : String) : Except String (Option α) :=
  match json.getObjVal? name with
  | .ok .null => pure none
  | .ok v => some <$> Lean.fromJson? v
  | .error _ => pure none

private def mathModeToJson : Lean.Doc.MathMode → Json
  | .inline => .str "inline"
  | .display => .str "display"

private def mathModeFromJson? : Json → Except String Lean.Doc.MathMode
  | .str "inline" => pure .inline
  | .str "display" => pure .display
  | other => throw s!"expected MathMode \"inline\" or \"display\", got {other.compress}"

namespace LinkTarget

def toJson : LinkTarget → Json
  | .external url => Json.mkObj [("kind", .str "external"), ("target", .str url)]
  | .siteRelative path => Json.mkObj [("kind", .str "siteRelative"), ("target", .str path)]
  | .anchor id => Json.mkObj [("kind", .str "anchor"), ("target", .str id)]
  | .localTarget id => Json.mkObj [("kind", .str "local"), ("target", .str id)]

def fromJson? (json : Json) : Except String LinkTarget := do
  let kind ← json.getObjValAs? String "kind"
  let target ← json.getObjValAs? String "target"
  match kind with
  | "external" => pure (.external target)
  | "siteRelative" => pure (.siteRelative target)
  | "anchor" => pure (.anchor target)
  | "local" => pure (.localTarget target)
  | other => throw s!"unknown LinkTarget kind: {other}"

instance : ToJson LinkTarget := ⟨LinkTarget.toJson⟩
instance : FromJson LinkTarget := ⟨LinkTarget.fromJson?⟩

end LinkTarget

namespace TableAlign

instance : ToJson TableAlign where
  toJson a := .str a.toTag

instance : FromJson TableAlign where
  fromJson?
    | .str s => match ofTag? s with
      | some a => pure a
      | none => throw s!"unknown TableAlign: {s}"
    | other => throw s!"expected TableAlign string, got {other.compress}"

end TableAlign

namespace DeclKind

instance : ToJson DeclKind where
  toJson k := .str k.toTag

instance : FromJson DeclKind where
  fromJson?
    | .str s => pure (ofTag s)
    | j => throw s!"expected DeclKind string, got {j.compress}"

end DeclKind

namespace Visibility

instance : ToJson Visibility where
  toJson v := .str v.toTag

instance : FromJson Visibility where
  fromJson?
    | .str s => match ofTag? s with
      | some v => pure v
      | none => throw s!"unknown Visibility: {s}"
    | other => throw s!"expected Visibility string, got {other.compress}"

end Visibility

namespace DeclModifier

instance : ToJson DeclModifier where
  toJson m := .str m.toTag

instance : FromJson DeclModifier where
  fromJson?
    | .str s => match ofTag? s with
      | some m => pure m
      | none => throw s!"unknown DeclModifier: {s}"
    | other => throw s!"expected DeclModifier string, got {other.compress}"

end DeclModifier

namespace DeclSectionKind

instance : ToJson DeclSectionKind where
  toJson k := .str k.toTag

instance : FromJson DeclSectionKind where
  fromJson?
    | .str s => pure (ofTag s)
    | j => throw s!"expected DeclSectionKind string, got {j.compress}"

end DeclSectionKind

/-- Compact tagged-array JSON encoding for `DocInline Json`. -/
partial def docInlineToJson : DocInline Json → Json
  | .text s => .arr #[.str "text", .str s]
  | .linebreak s => .arr #[.str "linebreak", .str s]
  | .emph xs => .arr #[.str "emph", Json.arr (xs.map docInlineToJson)]
  | .bold xs => .arr #[.str "bold", Json.arr (xs.map docInlineToJson)]
  | .code s => .arr #[.str "code", .str s]
  | .math mode source => .arr #[.str "math", mathModeToJson mode, .str source]
  | .link xs url => .arr #[.str "link", .str url, Json.arr (xs.map docInlineToJson)]
  | .footnote name xs => .arr #[.str "footnote", .str name, Json.arr (xs.map docInlineToJson)]
  | .image alt url => .arr #[.str "image", .str alt, .str url]
  | .concat xs => .arr #[.str "concat", Json.arr (xs.map docInlineToJson)]
  | .other ext xs =>
    let children := Json.arr (xs.map docInlineToJson)
    match ext with
    | .highlighted codeId => .arr #[.str "hl", Lean.toJson codeId]
    | .mathWithPrelude mode source preludeId =>
      .arr #[.str "math", mathModeToJson mode, .str source, .str preludeId]
    | .typedLink target => .arr #[.str "typedLink", Lean.toJson target, children]
    | .deftech key => .arr #[.str "deftech", .str key, children]
    | .tech key => .arr #[.str "tech", .str key, children]
    | .crossRef target kind => .arr #[.str "crossRef", .str target, .str kind, children]
    | .custom ns ver payload => .arr #[.str "custom", .str ns, Lean.toJson ver, payload, children]

/-- Parser for `DocInline Json` tagged-array wire format. -/
partial def docInlineFromJson? (json : Json) : Except String (DocInline Json) := do
  let .arr items := json | throw s!"expected DocInline array, got {json.compress}"
  let some (Json.str tag) := items[0]? | throw "DocInline missing string tag"
  let parseChildren (v : Json) : Except String (Array (DocInline Json)) := do
    let .arr xs := v | throw s!"expected inline children array, got {v.compress}"
    xs.mapM docInlineFromJson?
  match tag with
  | "text" =>
    if items.size != 2 then throw "DocInline.text expects 2 items"
    return .text (← Lean.fromJson? items[1]!)
  | "linebreak" =>
    if items.size != 2 then throw "DocInline.linebreak expects 2 items"
    return .linebreak (← Lean.fromJson? items[1]!)
  | "emph" =>
    if items.size != 2 then throw "DocInline.emph expects 2 items"
    return .emph (← parseChildren items[1]!)
  | "bold" =>
    if items.size != 2 then throw "DocInline.bold expects 2 items"
    return .bold (← parseChildren items[1]!)
  | "code" =>
    if items.size != 2 then throw "DocInline.code expects 2 items"
    return .code (← Lean.fromJson? items[1]!)
  | "math" =>
    if items.size == 3 then
      return .math (← mathModeFromJson? items[1]!) (← Lean.fromJson? items[2]!)
    else if items.size == 4 then
      let mode ← mathModeFromJson? items[1]!
      let source ← Lean.fromJson? items[2]!
      match items[3]! with
      | .null => return .math mode source
      | v => return .other (.mathWithPrelude mode source (← Lean.fromJson? v)) #[]
    else
      throw "DocInline.math expects 3 or 4 items"
  | "link" =>
    if items.size != 3 then throw "DocInline.link expects 3 items"
    return .link (← parseChildren items[2]!) (← Lean.fromJson? items[1]!)
  | "typedLink" =>
    if items.size != 3 then throw "DocInline.typedLink expects 3 items"
    return .other (.typedLink (← Lean.fromJson? items[1]!)) (← parseChildren items[2]!)
  | "footnote" =>
    if items.size != 3 then throw "DocInline.footnote expects 3 items"
    return .footnote (← Lean.fromJson? items[1]!) (← parseChildren items[2]!)
  | "image" =>
    if items.size != 3 then throw "DocInline.image expects 3 items"
    return .image (← Lean.fromJson? items[1]!) (← Lean.fromJson? items[2]!)
  | "concat" =>
    if items.size != 2 then throw "DocInline.concat expects 2 items"
    return .concat (← parseChildren items[1]!)
  | "hl" =>
    if items.size != 2 then throw "DocInline.hl expects 2 items"
    return .other (.highlighted (← Lean.fromJson? items[1]!)) #[]
  | "deftech" =>
    if items.size != 3 then throw "DocInline.deftech expects 3 items"
    return .other (.deftech (← Lean.fromJson? items[1]!)) (← parseChildren items[2]!)
  | "tech" =>
    if items.size != 3 then throw "DocInline.tech expects 3 items"
    return .other (.tech (← Lean.fromJson? items[1]!)) (← parseChildren items[2]!)
  | "crossRef" =>
    if items.size != 4 then throw "DocInline.crossRef expects 4 items"
    return .other (.crossRef (← Lean.fromJson? items[1]!) (← Lean.fromJson? items[2]!))
      (← parseChildren items[3]!)
  | "custom" =>
    if items.size != 5 then throw "DocInline.custom expects 5 items"
    return .other (.custom (← Lean.fromJson? items[1]!) (← Lean.fromJson? items[2]!) items[3]!)
      (← parseChildren items[4]!)
  | other => throw s!"unknown DocInline tag: {other}"

instance : ToJson (DocInline Json) := ⟨docInlineToJson⟩
instance : FromJson (DocInline Json) := ⟨docInlineFromJson?⟩

/-- Compact tagged-array JSON encoding for `DocBlock Json`. -/
partial def docBlockToJson : DocBlock Json → Json
  | .para xs => .arr #[.str "para", Json.arr (xs.map docInlineToJson)]
  | .code s => .arr #[.str "code", .str s]
  | .ul items =>
    .arr #[.str "ul", Json.arr (items.map fun item => Json.arr (item.contents.map docBlockToJson))]
  | .ol start items =>
    .arr #[.str "ol", Lean.toJson start,
      Json.arr (items.map fun item => Json.arr (item.contents.map docBlockToJson))]
  | .dl items =>
    .arr #[.str "dl", Json.arr (items.map fun item =>
      .arr #[Json.arr (item.term.map docInlineToJson), Json.arr (item.desc.map docBlockToJson)])]
  | .blockquote xs => .arr #[.str "blockquote", Json.arr (xs.map docBlockToJson)]
  | .concat xs => .arr #[.str "concat", Json.arr (xs.map docBlockToJson)]
  | .other ext xs =>
    let children := Json.arr (xs.map docBlockToJson)
    match ext with
    | .highlighted codeId => .arr #[.str "hl", Lean.toJson codeId]
    | .compilerOutput sev msgId summarize expandTraces =>
      .arr #[.str "compilerOutput", Lean.toJson sev, Lean.toJson msgId,
        .bool summarize, Lean.toJson expandTraces]
    | .table cols header align? =>
      let alignJson := match align? with
        | some a => Lean.toJson a
        | none => .null
      .arr #[.str "table", Lean.toJson cols, .bool header, alignJson, children]
    | .admonition kind title? =>
      let titleJson := match title? with
        | some t => .str t
        | none => .null
      .arr #[.str "admonition", .str kind, titleJson, children]
    | .docstringSection level title =>
      .arr #[.str "docstringSection", Lean.toJson level, .str title, children]
    | .signature codeId => .arr #[.str "signature", Lean.toJson codeId]
    | .custom ns ver payload => .arr #[.str "custom", .str ns, Lean.toJson ver, payload, children]

/-- Parser for `DocBlock Json` tagged-array wire format. -/
partial def docBlockFromJson? (json : Json) : Except String (DocBlock Json) := do
  let .arr items := json | throw s!"expected DocBlock array, got {json.compress}"
  let some (Json.str tag) := items[0]? | throw "DocBlock missing string tag"
  let parseBlocks (v : Json) : Except String (Array (DocBlock Json)) := do
    let .arr xs := v | throw s!"expected block children array, got {v.compress}"
    xs.mapM docBlockFromJson?
  let parseInlines (v : Json) : Except String (Array (DocInline Json)) := do
    let .arr xs := v | throw s!"expected inline children array, got {v.compress}"
    xs.mapM docInlineFromJson?
  let parseListItems (v : Json) : Except String (Array (Lean.Doc.ListItem (DocBlock Json))) := do
    let .arr xs := v | throw s!"expected list items array, got {v.compress}"
    xs.mapM fun entry => do return ⟨← parseBlocks entry⟩
  match tag with
  | "para" =>
    if items.size != 2 then throw "DocBlock.para expects 2 items"
    return .para (← parseInlines items[1]!)
  | "code" =>
    if items.size != 2 then throw "DocBlock.code expects 2 items"
    return .code (← Lean.fromJson? items[1]!)
  | "ul" =>
    if items.size != 2 then throw "DocBlock.ul expects 2 items"
    return .ul (← parseListItems items[1]!)
  | "ol" =>
    if items.size != 3 then throw "DocBlock.ol expects 3 items"
    return .ol (← Lean.fromJson? items[1]!) (← parseListItems items[2]!)
  | "dl" =>
    if items.size != 2 then throw "DocBlock.dl expects 2 items"
    let .arr entries := items[1]! | throw "DocBlock.dl items must be an array"
    let parsed ← entries.mapM fun entry => do
      let .arr pair := entry | throw "DocBlock.dl item must be [term, desc]"
      if pair.size != 2 then throw "DocBlock.dl item expects 2 items"
      return (⟨← parseInlines pair[0]!, ← parseBlocks pair[1]!⟩ :
        Lean.Doc.DescItem (DocInline Json) (DocBlock Json))
    return .dl parsed
  | "blockquote" =>
    if items.size != 2 then throw "DocBlock.blockquote expects 2 items"
    return .blockquote (← parseBlocks items[1]!)
  | "concat" =>
    if items.size != 2 then throw "DocBlock.concat expects 2 items"
    return .concat (← parseBlocks items[1]!)
  | "hl" =>
    if items.size != 2 then throw "DocBlock.hl expects 2 items"
    return .other (.highlighted (← Lean.fromJson? items[1]!)) #[]
  | "compilerOutput" =>
    if items.size != 5 then throw "DocBlock.compilerOutput expects 5 items"
    return .other (.compilerOutput (← Lean.fromJson? items[1]!) (← Lean.fromJson? items[2]!)
      (← Lean.fromJson? items[3]!) (← Lean.fromJson? items[4]!)) #[]
  | "table" =>
    if items.size != 5 then throw "DocBlock.table expects 5 items"
    let align? ← match items[3]! with
      | .null => pure none
      | v => some <$> Lean.fromJson? v
    return .other (.table (← Lean.fromJson? items[1]!) (← Lean.fromJson? items[2]!) align?)
      (← parseBlocks items[4]!)
  | "admonition" =>
    if items.size != 4 then throw "DocBlock.admonition expects 4 items"
    let title? ← match items[2]! with
      | .null => pure none
      | v => some <$> Lean.fromJson? v
    return .other (.admonition (← Lean.fromJson? items[1]!) title?) (← parseBlocks items[3]!)
  | "docstringSection" =>
    if items.size != 4 then throw "DocBlock.docstringSection expects 4 items"
    return .other (.docstringSection (← Lean.fromJson? items[1]!) (← Lean.fromJson? items[2]!))
      (← parseBlocks items[3]!)
  | "signature" =>
    if items.size != 2 then throw "DocBlock.signature expects 2 items"
    return .other (.signature (← Lean.fromJson? items[1]!)) #[]
  | "custom" =>
    if items.size != 5 then throw "DocBlock.custom expects 5 items"
    return .other (.custom (← Lean.fromJson? items[1]!) (← Lean.fromJson? items[2]!) items[3]!)
      (← parseBlocks items[4]!)
  | other => throw s!"unknown DocBlock tag: {other}"

instance : ToJson (DocBlock Json) := ⟨docBlockToJson⟩
instance : FromJson (DocBlock Json) := ⟨docBlockFromJson?⟩

namespace DeclMember

def toJson (member : DeclMember Json) : Json :=
  Json.mkObj <|
    [("owner", .str member.owner), ("name", .str member.name)] ++
    (if member.visibility == .«public» then [] else [("visibility", Lean.toJson member.visibility)]) ++
    [("signature", Lean.toJson member.signature)] ++
    (if member.inheritedFrom.isEmpty then [] else [("inheritedFrom", Lean.toJson member.inheritedFrom)]) ++
    optField "docstring" member.docstring?

def fromJson? (json : Json) : Except String (DeclMember Json) := do
  let owner ← json.getObjValAs? String "owner"
  let name ← json.getObjValAs? String "name"
  let visibility := (← getOptField? json "visibility").getD .«public»
  let signature ← json.getObjValAs? Nat "signature"
  let inheritedFrom := (← getOptField? json "inheritedFrom").getD #[]
  let docstring? ← getOptField? json "docstring"
  return { owner, name, visibility, signature, inheritedFrom, docstring? }

instance : ToJson (DeclMember Json) := ⟨DeclMember.toJson⟩
instance : FromJson (DeclMember Json) := ⟨DeclMember.fromJson?⟩

end DeclMember

namespace DeclSection

def toJson (sec : DeclSection Json) : Json :=
  Json.mkObj <|
    [("kind", Lean.toJson sec.kind), ("label", .str sec.label)] ++
    (if sec.parents.isEmpty then [] else [("parents", Lean.toJson sec.parents)]) ++
    (if sec.members.isEmpty then [] else [("members", Json.arr (sec.members.map DeclMember.toJson))])

def fromJson? (json : Json) : Except String (DeclSection Json) := do
  let kind ← json.getObjValAs? DeclSectionKind "kind"
  let label ← json.getObjValAs? String "label"
  let parents := (← getOptField? json "parents").getD #[]
  let members := (← getOptField? json "members").getD #[]
  return { kind, label, parents, members }

instance : ToJson (DeclSection Json) := ⟨DeclSection.toJson⟩
instance : FromJson (DeclSection Json) := ⟨DeclSection.fromJson?⟩

end DeclSection

namespace DeclSnippet

def toJson (snippet : DeclSnippet Json) : Json :=
  Json.mkObj <|
    [("decl", .str snippet.decl), ("declKind", Lean.toJson snippet.declKind)] ++
    optField "originalKind" snippet.originalKind? ++
    (if snippet.bodyHidden then [("bodyHidden", .bool true)] else []) ++
    (if snippet.visibility == .«public» then [] else [("visibility", Lean.toJson snippet.visibility)]) ++
    (if snippet.modifiers.isEmpty then [] else [("modifiers", Lean.toJson snippet.modifiers)]) ++
    [("signatureWide", Lean.toJson snippet.signatureWide)] ++
    optField "signatureNarrow" snippet.signatureNarrow? ++
    optField "body" snippet.body? ++
    optField "docstring" snippet.docstring? ++
    (if snippet.sections.isEmpty then [] else [("sections", Json.arr (snippet.sections.map DeclSection.toJson))])

def fromJson? (json : Json) : Except String (DeclSnippet Json) := do
  let decl ← json.getObjValAs? String "decl"
  let declKind ← json.getObjValAs? DeclKind "declKind"
  let originalKind? ← getOptField? json "originalKind"
  let bodyHidden := (← getOptField? json "bodyHidden").getD false
  let visibility := (← getOptField? json "visibility").getD .«public»
  let modifiers := (← getOptField? json "modifiers").getD #[]
  let signatureWide ← json.getObjValAs? Nat "signatureWide"
  let signatureNarrow? ← getOptField? json "signatureNarrow"
  let body? ← getOptField? json "body"
  let docstring? ← getOptField? json "docstring"
  let sections := (← getOptField? json "sections").getD #[]
  return {
    decl, declKind, originalKind?, bodyHidden, visibility, modifiers,
    signatureWide, signatureNarrow?, body?, docstring?, sections
  }

instance : ToJson (DeclSnippet Json) := ⟨DeclSnippet.toJson⟩
instance : FromJson (DeclSnippet Json) := ⟨DeclSnippet.fromJson?⟩

end DeclSnippet

namespace Envelope

def toJson (env : Envelope Json) : Json :=
  let (kind, bodyField) := match env.body with
    | .decl snippet => ("decl", ("payload", DeclSnippet.toJson snippet))
    | .declChunk records =>
      let sorted := records.qsort fun a b => a.1 < b.1
      let obj := Json.mkObj (sorted.toList.map fun (k, v) => (k, DeclSnippet.toJson v))
      ("decl-chunk", ("records", obj))
  Json.mkObj [
    ("format", .str env.format),
    ("version", Lean.toJson env.version),
    ("kind", .str kind),
    ("revision", .str env.revision),
    ("exports", ExportTable.toJson env.exports),
    bodyField
  ]

def fromJson? (json : Json) : Except String (Envelope Json) := do
  let format ← json.getObjValAs? String "format"
  if format != formatName then
    throw s!"unsupported envelope format: {format} (expected {formatName})"
  let version ← json.getObjValAs? Nat "version"
  if version != formatVersion then
    throw s!"unsupported envelope version: {version} (expected {formatVersion})"
  let kind ← json.getObjValAs? String "kind"
  let revision ← json.getObjValAs? String "revision"
  let exports ← json.getObjValAs? ExportTable "exports"
  let body ← match kind with
    | "decl" => .decl <$> json.getObjValAs? (DeclSnippet Json) "payload"
    | "decl-chunk" => do
      let raw ← json.getObjVal? "records"
      let entries ← raw.getObj?
      let mut records : Array (String × DeclSnippet Json) := #[]
      for (k, v) in entries.toList do
        records := records.push (k, ← DeclSnippet.fromJson? v)
      pure (.declChunk records)
    | other => throw s!"unsupported envelope kind: {other}"
  return { format, version, revision, exports, body }

instance : ToJson (Envelope Json) := ⟨Envelope.toJson⟩
instance : FromJson (Envelope Json) := ⟨Envelope.fromJson?⟩

/-- Parse and validate a `verso-cast-ir` v1 JSON string end-to-end. -/
def parseAndValidate (raw : String) (limits : ExportTable.WalkLimits := {}) :
    Except String (Envelope Json) := do
  let json ← Json.parse raw
  let env ← fromJson? json
  env.validate limits
  return env

end Envelope
end VersoCast.DocIR
