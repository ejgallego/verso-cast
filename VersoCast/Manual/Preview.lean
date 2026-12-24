/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual.Preview.State
public import VersoCast.Manual.Preview.Changes
public meta import VersoCast.Manual.Preview.Server

public section
namespace VersoCast.Manual.Preview
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

/-- Stable extension factories run once. The returned function receives the
displayed page and a derived matchesSelection flag, never a mutable freshness
claim. Stateful extensions remain ordinary React components. -/
structure Config where
  createRenderers : Renderer.Styles →
    RuntimeM (PageInfo → Bool → Renderer.Renderers Verso.Genre.Manual) := fun styles => do
      let handlers ← Manual.createRenderers styles
      pure fun _ _ => handlers

/-- Pass `page` to the preview host. It owns requests, decoding and history.
`PreviewContent` uses the view and snapshots of the same runtime. -/
structure Bridge where
  /-- Stable component for the lifetime of this generation. -/
  page : FunctionComponent Props
  /-- The view accepts an optional previous snapshot for change marking.
  Cursor coordinates must both be non-negative safe integers. -/
  view : FunctionComponent (Props.WithData Snapshot)
  /-- `locate(data, path)`: where the top-level block or heading at a render path
  sits in a decoded snapshot's source, as `{found, range}` with an LSP range,
  for revealing it in the editor. Nested paths resolve to their nearest mapped source ancestor. -/
  locate : Js.Function2 Js.Any Js.Any Js.Object

/-- Change highlighting compares extension names and data. For built-in
highlighted code it ignores token occurrence offsets. -/
private def sameBlock (left right : Verso.Genre.Manual.Block) : Bool :=
  left.name == right.name && sameExtensionData left.name left.data right.data
private def sameInline (left right : Verso.Genre.Manual.Inline) : Bool :=
  left.name == right.name && sameExtensionData left.name left.data right.data

/-- Paths that changed from `previous` to `current`, when both are pages of the
same file in different versions. A page compared with itself has no changes. -/
private def changedPaths (previous current : Snapshot) : Array String :=
  if previous.page.uri == current.page.uri && previous.page.version != current.page.version then
    @Renderer.changedBlockIds Verso.Genre.Manual ⟨sameInline⟩ ⟨sameBlock⟩
      previous.document current.document {}
  else #[]

/-- `PreviewContent` supplies `previous` as another decoded snapshot of this runtime,
like `data`; JavaScript props are untyped, so this restates their type. -/
private def asSnapshotRef (value : Js.Any) : JSL Snapshot :=
  JsHandleView.unsafeCast value

/-- Prepare the request, decoder and renderer once per runtime. The host owns
selection and UI state. Cleanup does not need a healthy interpreter. -/
def create (config : Config := {}) : RuntimeM Bridge := do
  let styles ← Renderer.Styles.create
  let renderers ← config.createRenderers styles
  let decodeSnapshot ← createDecoder
  let matchesSelectionKey ← js#"matchesSelection"
  let debugKey ← js#"debug"
  let cursorLineKey ← js#"cursorLine"
  let cursorCharacterKey ← js#"cursorCharacter"
  let previousKey ← js#"previous"
  let view ← FunctionComponent.ofLean fun props => do
    let data ← Props.WithData.data props
    let snapshot : Snapshot ← LeanRef.fromJSL data
    let boolProp (key : Js.String) : RuntimeM Bool := do
      let raw ← Js.Object.get props key
      match ← Js.cast? (target := Js Bool) raw with
      | some value => JsValue.toBool value
      | none => pure false
    let matchesSelection ← boolProp matchesSelectionKey
    let debug ← boolProp debugKey
    let coord (key : Js.String) := do natField? (← Js.Object.get props key)
    let focus := match (← coord cursorLineKey), (← coord cursorCharacterKey) with
      | some line, some character => snapshot.sourceMap.find? ({ line, character } : Lean.Lsp.Position)
      | _, _ => none
    -- Compare once per pair of pages: cursor moves and toggles reuse the result.
    -- When `previous` is absent or null, compare against `data` itself (empty result).
    let prevRaw ← Js.Object.get props previousKey
    let previous := if ← missing prevRaw then data else asSnapshotRef prevRaw
    let compare ← Js.Function.ofLean0 do
      LeanRef.toJSL (changedPaths (← LeanRef.fromJSL previous) snapshot)
    let changes ← Hooks.useMemo compare (← js#[Js.erase data, Js.erase previous])
    -- Cursor coordinates affect the tree only through the resolved focus.
    -- Keep this memo local to this mounted view and its runtime.
    let render ← Js.Function.ofLean0 do
      let changedIds : Array String ← LeanRef.fromJSL changes
      Renderer.render styles snapshot.document { debug, changedIds, focus }
        (renderers := renderers snapshot.page matchesSelection)
    let focusKey ← match focus with
      | some path => pure (Js.erase (← path.toJs))
      | none => pure (Js.erase (← Js.Nullable.null (α := Js.String)))
    Hooks.useMemo render (← js#[Js.erase data, Js.erase changes, focusKey,
      Js.erase (← JsValue.ofBool debug), Js.erase (← JsValue.ofBool matchesSelection)])
  let locate ← Js.Function.ofLean2 fun (data path : Js.Any) => do
    if ← missing data then
      return ← js%{ "found" := (← JsValue.ofBool false) }
    let some path ← Js.cast? (target := Js.String) path |
      return ← js%{ "found" := (← JsValue.ofBool false) }
    let snapshot : Snapshot ← LeanRef.fromJSL (asSnapshotRef data)
    let path ← JsValue.toString path
    match snapshot.sourceMap.locate? path with
    | none => js%{ "found" := (← JsValue.ofBool false) }
    | some { range, .. } =>
      let position (point : Lean.Lsp.Position) : RuntimeM Js.Object := do
        -- Editor positions are JS numbers; `ofNat` would give BigInts.
        js%{ "line" := (← JsValue.ofFloat point.line.toFloat), "character" := (← JsValue.ofFloat point.character.toFloat) }
      js%{ "found" := (← JsValue.ofBool true),
        "range" := (← js%{ "start" := (← position range.start), "end" := (← position range.end) }) }
  return { page := ← createPage decodeSnapshot view, view, locate }

end VersoCast.Manual.Preview
