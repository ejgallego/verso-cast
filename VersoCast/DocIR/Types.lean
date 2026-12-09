/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Verso.Doc
public import VersoCast.DocIR.ExportTable.Types

/-! Pure parameterized AST for `verso-cast-ir` v1 (`DeclSnippet`, `Envelope`,
and closed `VersoCast.DocIR.Genre (Payload : Type)`).

Parameterizing `custom` extension payloads over `Payload : Type` lets pure
native build/CLI/HTML/TeX code instantiate `Payload := Lean.Json` (in
`VersoCast.DocIR.Json`) while browser VIR code instantiates `Payload := Js.Any`
without pulling `Lean.Data.Json` or `Std.Internal.Parsec` into Wasm bundles. -/

public section
namespace VersoCast.DocIR

/-- Explicit URL categories so renderers never guess whether a link is external,
site-root-relative (needs deployment base prefix), same-page anchor, or
popup-local (`idPrefix`-scoped). -/
inductive LinkTarget where
  | external (url : String)
  | siteRelative (path : String)
  | anchor (id : String)
  | localTarget (id : String)
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

/-- Column alignment for typed `BlockExt.table`. -/
inductive TableAlign where
  | left
  | center
  | right
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

namespace TableAlign

def toTag : TableAlign → String
  | .left => "left"
  | .center => "center"
  | .right => "right"

def ofTag? : String → Option TableAlign
  | "left" => some .left
  | "center" => some .center
  | "right" => some .right
  | _ => none

end TableAlign

/-- Closed v1 typed inline extensions for `VersoCast.DocIR.Genre`. -/
inductive InlineExt (Payload : Type) where
  /-- Highlighted Lean code referencing `exports.code[codeId]`. -/
  | highlighted (codeId : Nat)
  /-- TeX math inline referencing a host-supplied macro prelude (`preludeFor`). -/
  | mathWithPrelude (mode : Lean.Doc.MathMode) (source : String) (preludeId : String)
  /-- Categorized link whose visible children live in `Inline.other`. -/
  | typedLink (target : LinkTarget)
  /-- Defining technical term (`deftech`). -/
  | deftech (key : String)
  /-- Reference to a technical term (`tech`). -/
  | tech (key : String)
  /-- Typed cross-reference (e.g. declaration, section, theorem label). -/
  | crossRef (target : String) (kind : String)
  /-- Versioned escape hatch; unknown extensions degrade visibly while preserving children. -/
  | custom (ns : String) (ver : Nat) (payload : Payload)
deriving Repr, BEq

instance [Inhabited Payload] : Inhabited (InlineExt Payload) := ⟨.highlighted 0⟩

/-- Closed v1 typed block extensions for `VersoCast.DocIR.Genre`. -/
inductive BlockExt (Payload : Type) where
  /-- Highlighted Lean code block referencing `exports.code[codeId]`. -/
  | highlighted (codeId : Nat)
  /-- Compiler diagnostic / output referencing `exports.messageContents[msgId]`. -/
  | compilerOutput (severity : Severity) (msgId : Nat) (summarize : Bool) (expandTraces : Array String)
  /-- Row-major table; cell blocks live in `Block.other`'s `content` array. -/
  | table (columns : Nat) (header : Bool) (alignment? : Option (Array TableAlign))
  /-- Callout / admonition block (e.g. `note`, `warning`, `tip`). -/
  | admonition (kind : String) (title? : Option String)
  /-- Docstring heading/section container. -/
  | docstringSection (level : Nat) (title : String)
  /-- Declaration or member signature referencing `exports.code[codeId]`. -/
  | signature (codeId : Nat)
  /-- Versioned escape hatch; unknown extensions degrade visibly while preserving children. -/
  | custom (ns : String) (ver : Nat) (payload : Payload)
deriving Repr, BEq

instance [Inhabited Payload] : Inhabited (BlockExt Payload) := ⟨.highlighted 0⟩

/-- Parameterized `Verso.Doc.Genre` for `verso-cast-ir` v1. -/
@[expose]
def Genre (Payload : Type) : Verso.Doc.Genre where
  PartMetadata := Unit
  Block := BlockExt Payload
  Inline := InlineExt Payload
  TraverseContext := Unit
  TraverseState := Unit

instance [Repr Payload] : Repr (Genre Payload).Inline := inferInstanceAs (Repr (InlineExt Payload))
instance [BEq Payload] : BEq (Genre Payload).Inline := inferInstanceAs (BEq (InlineExt Payload))
instance [Repr Payload] : Repr (Genre Payload).Block := inferInstanceAs (Repr (BlockExt Payload))
instance [BEq Payload] : BEq (Genre Payload).Block := inferInstanceAs (BEq (BlockExt Payload))

/-- Shorthand for a `DocIR` inline tree. -/
abbrev DocInline (Payload : Type) := Verso.Doc.Inline (Genre Payload)

/-- Shorthand for a `DocIR` block tree. -/
abbrev DocBlock (Payload : Type) := Verso.Doc.Block (Genre Payload)

/-- Declaration kind for `DeclSnippet` (matches Lean declaration kinds plus an
open `other` fallback). -/
inductive DeclKind where
  | «theorem»
  | lemma
  | «def»
  | «abbrev»
  | «structure»
  | «class»
  | «inductive»
  | «axiom»
  | «opaque»
  | «instance»
  | ctor
  | recursor
  | primitive
  | other (name : String)
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

namespace DeclKind

def toTag : DeclKind → String
  | .«theorem» => "theorem"
  | .lemma => "lemma"
  | .«def» => "def"
  | .«abbrev» => "abbrev"
  | .«structure» => "structure"
  | .«class» => "class"
  | .«inductive» => "inductive"
  | .«axiom» => "axiom"
  | .«opaque» => "opaque"
  | .«instance» => "instance"
  | .ctor => "ctor"
  | .recursor => "recursor"
  | .primitive => "primitive"
  | .other name => name

def ofTag : String → DeclKind
  | "theorem" => .«theorem»
  | "lemma" => .lemma
  | "def" => .«def»
  | "abbrev" => .«abbrev»
  | "structure" => .«structure»
  | "class" => .«class»
  | "inductive" => .«inductive»
  | "axiom" => .«axiom»
  | "opaque" => .«opaque»
  | "instance" => .«instance»
  | "ctor" => .ctor
  | "recursor" => .recursor
  | "primitive" => .primitive
  | s => .other s

end DeclKind

/-- Declaration or member visibility. -/
inductive Visibility where
  | «public»
  | «private»
  | «protected»
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

namespace Visibility

def toTag : Visibility → String
  | .«public» => "public"
  | .«private» => "private"
  | .«protected» => "protected"

def ofTag? : String → Option Visibility
  | "public" => some .«public»
  | "private" => some .«private»
  | "protected" => some .«protected»
  | _ => none

end Visibility

/-- Declaration modifiers preserved alongside `DeclKind`. -/
inductive DeclModifier where
  | «unsafe»
  | «partial»
  | «noncomputable»
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

namespace DeclModifier

def toTag : DeclModifier → String
  | .«unsafe» => "unsafe"
  | .«partial» => "partial"
  | .«noncomputable» => "noncomputable"

def ofTag? : String → Option DeclModifier
  | "unsafe" => some .«unsafe»
  | "partial" => some .«partial»
  | "noncomputable" => some .«noncomputable»
  | _ => none

end DeclModifier

/-- Member (field, constructor, method) inside a `DeclSection`. -/
structure DeclMember (Payload : Type) where
  owner : String
  name : String
  visibility : Visibility := .«public»
  /-- Index into `exports.code`. -/
  signature : Nat
  inheritedFrom : Array String := #[]
  docstring? : Option (Array (DocBlock Payload)) := none
deriving Repr, BEq

instance : Inhabited (DeclMember Payload) := ⟨{ owner := "", name := "", signature := 0 }⟩

/-- Semantic category for a `DeclSection`. -/
inductive DeclSectionKind where
  | fields
  | constructors
  | methods
  | instances
  | parents
  | other (name : String)
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

namespace DeclSectionKind

def toTag : DeclSectionKind → String
  | .fields => "fields"
  | .constructors => "constructors"
  | .methods => "methods"
  | .instances => "instances"
  | .parents => "parents"
  | .other name => name

def ofTag : String → DeclSectionKind
  | "fields" => .fields
  | "constructors" => .constructors
  | "methods" => .methods
  | "instances" => .instances
  | "parents" => .parents
  | s => .other s

end DeclSectionKind

/-- Section of a declaration (e.g. fields, constructors, methods, parents). -/
structure DeclSection (Payload : Type) where
  kind : DeclSectionKind
  label : String
  /-- Parent type signatures indexing `exports.code`. -/
  parents : Array Nat := #[]
  members : Array (DeclMember Payload) := #[]
deriving Repr, BEq

instance : Inhabited (DeclSection Payload) := ⟨{ kind := .fields, label := "" }⟩

/-- Canonical content-only declaration snippet stored once per project.
Manifest metadata (`statusKey`, `uses`/`usedBy`, `origin`, `adoptedDocstring`)
lives solely in the consumer's manifest and is joined at render time. -/
structure DeclSnippet (Payload : Type) where
  /-- Scope-erased full Lean declaration name. -/
  decl : String
  declKind : DeclKind
  /-- Recovered original kind when a body-hidden exported theorem/def/opaque
  appears in the environment as `.axiomInfo`. -/
  originalKind? : Option DeclKind := none
  bodyHidden : Bool := false
  visibility : Visibility := .«public»
  modifiers : Array DeclModifier := #[]
  /-- Wide signature indexing `exports.code`. -/
  signatureWide : Nat
  /-- Optional narrow signature indexing `exports.code`; omitted when equal to `signatureWide`. -/
  signatureNarrow? : Option Nat := none
  /-- Optional definition body indexing `exports.code`. -/
  body? : Option Nat := none
  /-- Normalized declaration docstring (distinct from `sections`). -/
  docstring? : Option (Array (DocBlock Payload)) := none
  sections : Array (DeclSection Payload) := #[]
deriving Repr, BEq

instance : Inhabited (DeclSnippet Payload) := ⟨{ decl := "", declKind := .«def», signatureWide := 0 }⟩

/-- Format discriminator string for `verso-cast-ir` envelopes. -/
def formatName : String := "verso-cast-ir"

/-- Wire schema major version for Spec v2. -/
def formatVersion : Nat := 1

/-- Body of a `verso-cast-ir` v1 envelope: either a standalone declaration
(`kind: "decl"`) or a multi-record chunk (`kind: "decl-chunk"`). -/
inductive EnvelopeBody (Payload : Type) where
  | decl (payload : DeclSnippet Payload)
  | declChunk (records : Array (String × DeclSnippet Payload))
deriving Repr, BEq

instance : Inhabited (EnvelopeBody Payload) := ⟨.decl default⟩

/-- Portable `verso-cast-ir` v1 envelope. -/
structure Envelope (Payload : Type) where
  format : String := formatName
  version : Nat := formatVersion
  revision : String
  exports : ExportTable := {}
  body : EnvelopeBody Payload
deriving Repr, BEq

instance : Inhabited (Envelope Payload) := ⟨{ revision := "", body := .decl default }⟩

namespace Envelope

private partial def validateInline (table : ExportTable) (limits : ExportTable.WalkLimits) :
    DocInline Payload → Except String Unit
  | .text _ | .linebreak _ | .code _ | .math _ _ | .image _ _ => pure ()
  | .emph xs | .bold xs | .concat xs | .link xs _ | .footnote _ xs =>
    xs.forM (validateInline table limits)
  | .other ext xs => do
    match ext with
    | .highlighted codeId => discard <| table.validateCode codeId limits
    | .mathWithPrelude .. | .typedLink _ | .deftech _ | .tech _ | .crossRef .. | .custom .. => pure ()
    xs.forM (validateInline table limits)

private partial def validateBlock (table : ExportTable) (limits : ExportTable.WalkLimits) :
    DocBlock Payload → Except String Unit
  | .para xs => xs.forM (validateInline table limits)
  | .code _ => pure ()
  | .ul items => items.forM fun item => item.contents.forM (validateBlock table limits)
  | .ol _ items => items.forM fun item => item.contents.forM (validateBlock table limits)
  | .dl items => items.forM fun item => do
    item.term.forM (validateInline table limits)
    item.desc.forM (validateBlock table limits)
  | .blockquote xs | .concat xs => xs.forM (validateBlock table limits)
  | .other ext xs => do
    match ext with
    | .highlighted codeId | .signature codeId => discard <| table.validateCode codeId limits
    | .compilerOutput _ msgId _ _ => discard <| table.validateMessage msgId limits
    | .table .. | .admonition .. | .docstringSection .. | .custom .. => pure ()
    xs.forM (validateBlock table limits)

private def validateSnippet (table : ExportTable) (limits : ExportTable.WalkLimits)
    (snippet : DeclSnippet Payload) : Except String Unit := do
  discard <| table.validateCode snippet.signatureWide limits
  if let some narrowId := snippet.signatureNarrow? then
    discard <| table.validateCode narrowId limits
  if let some bodyId := snippet.body? then
    discard <| table.validateCode bodyId limits
  if let some blocks := snippet.docstring? then
    blocks.forM (validateBlock table limits)
  for section_ in snippet.sections do
    for parentId in section_.parents do
      discard <| table.validateCode parentId limits
    for member in section_.members do
      discard <| table.validateCode member.signature limits
      if let some blocks := member.docstring? then
        blocks.forM (validateBlock table limits)

/-- Validate envelope header (`format`, `version`), every cross-table index in
`exports`, and every reachable code/message reference across all snippets under
`limits` (enforcing both `maxDepth` and expanded-node `maxNodes`). -/
def validate (env : Envelope Payload) (limits : ExportTable.WalkLimits := {}) : Except String Unit := do
  if env.format != formatName then
    throw s!"unsupported envelope format: {env.format} (expected {formatName})"
  if env.version != formatVersion then
    throw s!"unsupported envelope version: {env.version} (expected {formatVersion})"
  env.exports.validateReferences
  match env.body with
  | .decl snippet => validateSnippet env.exports limits snippet
  | .declChunk records =>
    for (_, snippet) in records do
      validateSnippet env.exports limits snippet

end Envelope
end VersoCast.DocIR
