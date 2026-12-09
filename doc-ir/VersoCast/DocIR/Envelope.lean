/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR.ExportTable
public import Lean.Data.Json

/-! Genre-agnostic `verso-cast-ir` v1 `Envelope` and `ValidatedEnvelope`.

Cast core owns only the portable envelope header (`format`, `version`, `kind`,
`revision`), the dense `ExportTable`, and validation. Client-specific schemas
(such as `verso-blueprint`'s `DeclSnippet` / `decl-chunk` payloads or custom
docstring genres) sit in the client package and plug into `Envelope Payload`. -/

public section
namespace VersoCast.DocIR
open Lean

/-- Format discriminator string for `verso-cast-ir` envelopes. -/
def formatName : String := "verso-cast-ir"

/-- Wire schema major version. -/
def formatVersion : Nat := 1

/-- Portable genre-agnostic `verso-cast-ir` v1 envelope.
`kind` names the client-owned payload contract (e.g. `"decl"`, `"decl-chunk"`);
`payload` carries the client's data referencing `exports`. -/
structure Envelope (Payload : Type) where
  format : String := formatName
  version : Nat := formatVersion
  kind : String
  revision : String
  exports : ExportTable := {}
  payload : Payload
deriving Repr, BEq

/-- An `Envelope` whose header (`format`, `version`) and `ExportTable` (bounds,
acyclicity, memoized DAG stats) have been validated. Callers validate client
payload root indices in O(1) via `exports.checkCode`, `exports.checkMessage`,
and `exports.checkRoots`. -/
structure ValidatedEnvelope (Payload : Type) where
  private mk ::
  format : String
  version : Nat
  kind : String
  revision : String
  exports : ValidatedExportTable
  payload : Payload
deriving Repr, BEq

namespace Envelope

/-- Deterministic 64-bit FNV-1a hex content hash over `(kind, exports, payload)`
for populating `Envelope.revision`. -/
def computeRevision [ToJson Payload] (kind : String) (exports : ExportTable) (payload : Payload) : String :=
  let canonical := Json.compress <| Json.mkObj [
    ("format", .str formatName),
    ("version", Lean.toJson formatVersion),
    ("kind", .str kind),
    ("exports", ExportTable.toJson exports),
    ("payload", Lean.toJson payload)
  ]
  let h : UInt64 := canonical.foldl (fun acc c => (acc ^^^ c.toNat.toUInt64) * 1099511628211) 14695981039346656037
  String.ofList (Nat.toDigits 16 h.toNat)

/-- Construct an `Envelope` with an automatically computed canonical `revision`. -/
def mkWithRevision [ToJson Payload] (kind : String) (exports : ExportTable) (payload : Payload) :
    Envelope Payload :=
  { kind, revision := computeRevision kind exports payload, exports, payload }

def toJson [ToJson Payload] (env : Envelope Payload) : Json :=
  Json.mkObj [
    ("format", .str env.format),
    ("version", Lean.toJson env.version),
    ("kind", .str env.kind),
    ("revision", .str env.revision),
    ("exports", ExportTable.toJson env.exports),
    ("payload", Lean.toJson env.payload)
  ]

/-- Decode an `Envelope` header, `exports`, and client `payload`.
Prefer `fromJsonValidated?` or `parseAndValidate` whenever you need a
`ValidatedEnvelope`. -/
def fromJson? [FromJson Payload] (json : Json) : Except String (Envelope Payload) := do
  let format ← json.getObjValAs? String "format"
  if format != formatName then
    throw s!"unsupported envelope format: {format} (expected {formatName})"
  let version ← json.getObjValAs? Nat "version"
  if version != formatVersion then
    throw s!"unsupported envelope version: {version} (expected {formatVersion})"
  let kind ← json.getObjValAs? String "kind"
  let revision ← json.getObjValAs? String "revision"
  let exports ← json.getObjValAs? ExportTable "exports"
  let payload ← json.getObjValAs? Payload "payload"
  return { format, version, kind, revision, exports, payload }

instance [ToJson Payload] : ToJson (Envelope Payload) := ⟨Envelope.toJson⟩
instance [FromJson Payload] : FromJson (Envelope Payload) := ⟨Envelope.fromJson?⟩

/-- Validate the envelope header and `ExportTable` in O(V+E), then run an
optional client payload validator (using `ValidatedExportTable.checkCode` /
`checkMessage` / `checkRoots`). Returns a `ValidatedEnvelope`. -/
def validate (env : Envelope Payload)
    (limits : WalkLimits := {})
    (validatePayload : ValidatedExportTable → Payload → Except String Unit := fun _ _ => pure ()) :
    Except String (ValidatedEnvelope Payload) := do
  if env.format != formatName then
    throw s!"unsupported envelope format: {env.format} (expected {formatName})"
  if env.version != formatVersion then
    throw s!"unsupported envelope version: {env.version} (expected {formatVersion})"
  let exports ← env.exports.validate limits
  validatePayload exports env.payload
  return {
    format := env.format
    version := env.version
    kind := env.kind
    revision := env.revision
    exports
    payload := env.payload
  }

/-- Decode and validate an `Envelope` JSON value in one step. -/
def fromJsonValidated? [FromJson Payload] (json : Json)
    (limits : WalkLimits := {})
    (validatePayload : ValidatedExportTable → Payload → Except String Unit := fun _ _ => pure ()) :
    Except String (ValidatedEnvelope Payload) := do
  let env ← fromJson? json
  env.validate limits validatePayload

/-- Parse and validate a `verso-cast-ir` v1 JSON string end-to-end. -/
def parseAndValidate [FromJson Payload] (raw : String)
    (limits : WalkLimits := {})
    (validatePayload : ValidatedExportTable → Payload → Except String Unit := fun _ _ => pure ()) :
    Except String (ValidatedEnvelope Payload) := do
  let json ← Json.parse raw
  fromJsonValidated? json limits validatePayload

end Envelope

namespace ValidatedEnvelope

def toEnvelope (v : ValidatedEnvelope Payload) : Envelope Payload :=
  { format := v.format, version := v.version, kind := v.kind,
    revision := v.revision, exports := v.exports.table, payload := v.payload }

end ValidatedEnvelope

end VersoCast.DocIR
