/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual
public import VersoCast.SourceMap
public import Vir.Browser.Types
public import Vir.Infoview.Client.Types
public meta import VersoCast.Manual.Preview.Server

public section
namespace VersoCast.Manual.Preview
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

/-- Immutable provenance of a rendered page, not permission to execute it.
Keep snapshotRef on the ordinary RPC path and use only its captured session.
The signal belongs to the originating selection, not the preview request. -/
structure PageInfo where
  session : Js Infoview.RpcSession
  signal : Js Browser.AbortSignal
  uri : String
  version : Nat
  snapshotRef : Js.Any
  hasErrors : Bool

/-- Opaque to JavaScript; the native request hook retains this through a LeanRef. -/
structure Snapshot where
  document : Verso.Doc.Part Verso.Genre.Manual
  sourceMap : SourceMap
  page : PageInfo

/-- Stable extension factories run once. The returned function receives the
displayed page and a derived matchesSelection flag, never a mutable freshness
claim. Stateful extensions remain ordinary React components. -/
structure Config where
  createRenderers : Renderer.Styles →
    RuntimeM (PageInfo → Bool → Renderer.Renderers Verso.Genre.Manual) := fun styles => do
      let handlers ← Manual.createRenderers styles
      pure fun _ _ => handlers

/-- Native React composes these with the public usePage/renderPage helpers.
decode returns an explicit parse result; unexpected runtime failures propagate.
view expects the props renderPage supplies: data; previous, an earlier snapshot
of the same runtime to mark changes against (data itself for none);
matchesSelection; debug; and cursorLine and cursorCharacter, an LSP position
to follow (-1 for none). -/
structure Bridge where
  decode : Js.Function3 (Js Infoview.RpcSession) (Js Browser.AbortSignal) Js.Object Js.Object
  view : FunctionComponent (Props.WithData Snapshot)
  /-- `locate(data, path)`: where the top-level block or heading at a render path
  sits in a decoded snapshot's source, as `{found, range}` with an LSP range,
  for revealing it in the editor. Nested paths are not found: try their ancestors. -/
  locate : Js.Function2 Js.Any (Js String) Js.Object

/-- Highlighted code numbers its token occurrences by source offset, so text
inserted above a code block renumbers them without changing what is shown.
One walk over both values, skipping `occurrence` fields in place: no copies.
Relies on `Lean.Json.obj`'s `TreeMap.Raw.toList` being canonically key-sorted. -/
partial def dataEqualIgnoringOccurrences : Lean.Json → Lean.Json → Bool
  | .obj left, .obj right => sameFields left.toList right.toList
  | .arr left, .arr right => left.isEqv right dataEqualIgnoringOccurrences
  | left, right => left == right
where
  sameFields : List (String × Lean.Json) → List (String × Lean.Json) → Bool
    | ("occurrence", _) :: left, right => sameFields left right
    | left, ("occurrence", _) :: right => sameFields left right
    | (key, value) :: left, (key', value') :: right =>
      key == key' && dataEqualIgnoringOccurrences value value' && sameFields left right
    | [], [] => true
    | _, _ => false

/-- Content equality for change highlighting: extension names and data, with
occurrence numbering ignored. Identity and rendering are unaffected. -/
private def sameBlock (left right : Verso.Genre.Manual.Block) : Bool :=
  left.name == right.name && dataEqualIgnoringOccurrences left.data right.data
private def sameInline (left right : Verso.Genre.Manual.Inline) : Bool :=
  left.name == right.name && dataEqualIgnoringOccurrences left.data right.data

/-- Paths that changed from `previous` to `current`, when both are pages of the
same file in different versions. A page compared with itself has no changes. -/
private def changedPaths (previous current : Snapshot) : Array String :=
  if previous.page.uri == current.page.uri && previous.page.version != current.page.version then
    @Renderer.changedBlockIds Verso.Genre.Manual ⟨sameInline⟩ ⟨sameBlock⟩
      previous.document current.document {}
  else #[]

private def native {α : Type} (value : Js.Any) : Js α := by
  unfold Js.Any Lean.Vir.Js at *; exact value

private def missing (value : Js.Any) : RuntimeM Bool := do
  if ← JsValue.toBool (← Js.Nullable.isNull (native value : Js.Nullable Js.Any.Value)) then
    return true
  JsValue.toBool (← Js.UndefinedOr.isUndefined (native value : Js.UndefinedOr Js.Any.Value))

/-- `renderPage` supplies `previous` as another decoded snapshot of this runtime,
like `data`; JavaScript props are untyped, so this restates their type. -/
private def asSnapshotRef (value : Js.Any) : JSL Snapshot := by
  unfold JSL Js.Any Lean.Vir.Js at *; exact value

/-- Prepare the Lean decoder and renderer once per runtime. Request ownership and
UI chrome stay in the native host, so cleanup does not need a healthy interpreter. -/
def create (config : Config := {}) : RuntimeM Bridge := do
  let styles ← Renderer.Styles.create
  let renderers ← config.createRenderers styles
  let decode ← Js.Function.ofLean3 fun (session : Js Infoview.RpcSession)
      (signal : Js Browser.AbortSignal) (reply : Js.Object) => do
    let field name := do JsValue.toString (← Js.String.fromAny (← Js.Object.get reply (← JsValue.ofString name)))
    let encoded ← field "documentJson"
    let encodedMap ← field "sourceMapJson"
    let decoded := do
      let document ← Lean.Json.parse encoded >>= Lean.fromJson?
      let sourceMap ← Lean.Json.parse encodedMap >>= Lean.fromJson?
      return (document, sourceMap)
    match decoded with
    | .error error =>
      js%{ "ok" := (← JsValue.ofBool false), "error" := (← JsValue.ofString error) }
    | .ok (document, sourceMap) =>
      let uri ← JsValue.toString (← Js.String.fromAny (← Js.Object.get reply (← js#"uri")))
      let version ← JsValue.toFloat (← Js.Number.fromAny (← Js.Object.get reply (← js#"version")))
      let hasErrors ← JsValue.toBool (← Js.Boolean.fromAny (← Js.Object.get reply (← js#"hasErrors")))
      let page : PageInfo := {
        session, signal, uri, version := version.toUInt64.toNat
        snapshotRef := ← Js.Object.get reply (← js#"snapshotRef")
        hasErrors }
      let value ← LeanRef.toJSL ({ document, sourceMap, page } : Snapshot)
      js%{ "ok" := (← JsValue.ofBool true), "value" := value }
  let view ← FunctionComponent.ofLean fun props => do
    let data ← Props.WithData.data props
    let snapshot : Snapshot ← LeanRef.fromJSL data
    let boolProp name : RuntimeM Bool := do
      let raw ← Js.Object.get props (← JsValue.ofString name)
      if ← JsValue.toBool (← Js.Boolean.isBoolean raw) then
        JsValue.toBool (← Js.Boolean.fromAny raw)
      else pure false
    let matchesSelection ← boolProp "matchesSelection"
    let debug ← boolProp "debug"
    let coord name : RuntimeM (Option Nat) := do
      let raw ← Js.Object.get props (← JsValue.ofString name)
      if !(← JsValue.toBool (← Js.Number.isNumber raw)) then return none
      let num ← Js.Number.fromAny raw
      if !(← JsValue.toBool (← Js.Number.isInteger num)) then return none
      let value ← JsValue.toFloat num
      if value < 0 || value > 9007199254740991 then return none
      return some value.toUInt64.toNat
    let focus := match (← coord "cursorLine"), (← coord "cursorCharacter") with
      | some line, some character => snapshot.sourceMap.find? ({ line, character } : Lean.Lsp.Position)
      | _, _ => none
    -- Compare once per pair of pages: cursor moves and toggles reuse the result.
    -- When `previous` is absent or null, compare against `data` itself (empty result).
    let prevRaw ← Js.Object.get props (← js#"previous")
    let previous := if ← missing prevRaw then data else asSnapshotRef prevRaw
    let compare ← Js.Function.ofLean0 do
      LeanRef.toJSL (changedPaths (← LeanRef.fromJSL previous) snapshot)
    let changedIds : Array String ← LeanRef.fromJSL
      (← Hooks.useMemo compare (← js#[Js.erase data, Js.erase previous]))
    Renderer.render styles snapshot.document { debug, changedIds, focus }
      (renderers := renderers snapshot.page matchesSelection)
  let locate ← Js.Function.ofLean2 fun (data : Js.Any) (path : Js String) => do
    if (← missing data) || !(← JsValue.toBool (← Js.String.isString (Js.erase path))) then
      return ← js%{ "found" := (← JsValue.ofBool false) }
    let snapshot : Snapshot ← LeanRef.fromJSL (asSnapshotRef data)
    let path ← JsValue.toString path
    match snapshot.sourceMap.entries.find? (·.path == path) with
    | none => js%{ "found" := (← JsValue.ofBool false) }
    | some { range, .. } =>
      let position (point : Lean.Lsp.Position) : RuntimeM Js.Object := do
        -- Editor positions are JS numbers; `ofNat` would give BigInts.
        js%{ "line" := (← JsValue.ofFloat point.line.toFloat), "character" := (← JsValue.ofFloat point.character.toFloat) }
      js%{ "found" := (← JsValue.ofBool true),
        "range" := (← js%{ "start" := (← position range.start), "end" := (← position range.end) }) }
  return { decode, view, locate }

end VersoCast.Manual.Preview
