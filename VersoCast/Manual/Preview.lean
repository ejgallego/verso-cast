/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual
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
view expects data, matchesSelection, debug, focus (a render path, or "" for none)
and highlightChanges props supplied by renderPage. -/
structure Bridge where
  decode : Js.Function3 (Js Infoview.RpcSession) (Js Browser.AbortSignal) Js.Object Js.Object
  view : FunctionComponent (Props.WithData Snapshot)

/-- Highlighted code numbers its token occurrences by source offset, so text
inserted above a code block renumbers them without changing what is shown. -/
private partial def withoutOccurrences : Lean.Json → Lean.Json
  | .obj fields => Lean.Json.mkObj <| fields.toList.filterMap fun (key, value) =>
      if key == "occurrence" then none else some (key, withoutOccurrences value)
  | .arr items => .arr (items.map withoutOccurrences)
  | json => json

private def sameData (left right : Lean.Json) : Bool :=
  left == right || withoutOccurrences left == withoutOccurrences right

/-- Content equality for change highlighting: extension names and data, with
occurrence numbering ignored. Identity and rendering are unaffected. -/
private def sameBlock (left right : Verso.Genre.Manual.Block) : Bool :=
  left.name == right.name && sameData left.data right.data
private def sameInline (left right : Verso.Genre.Manual.Inline) : Bool :=
  left.name == right.name && sameData left.data right.data

/-- What the view compared last: the page it displayed and the paths that
changed from the page before it. -/
private structure Comparison where
  uri : String := ""
  version : Nat := 0
  document? : Option (Verso.Doc.Part Verso.Genre.Manual) := none
  changed : Array String := #[]

/-- Changed paths for a newly displayed page: compared with the previously
displayed page of the same file, and only when highlighting is on, since the
comparison visits the whole document. A redraw of the same page reuses them. -/
private def Comparison.next (previous : Comparison) (page : PageInfo)
    (document : Verso.Doc.Part Verso.Genre.Manual) (highlight : Bool) : Comparison :=
  if previous.uri == page.uri && previous.version == page.version && previous.document?.isSome then
    previous
  else
    let changed := match previous.document? with
      | some prior => if highlight && previous.uri == page.uri then
          @Renderer.changedBlockIds Verso.Genre.Manual ⟨sameInline⟩ ⟨sameBlock⟩ prior document {}
        else #[]
      | none => #[]
    { uri := page.uri, version := page.version, document? := some document, changed }

/-- Prepare the Lean decoder and renderer once per runtime. Request ownership and
UI chrome stay in the native host, so cleanup does not need a healthy interpreter. -/
def create (config : Config := {}) : RuntimeM Bridge := do
  let styles ← Renderer.Styles.create
  let renderers ← config.createRenderers styles
  let decode ← Js.Function.ofLean3 fun (session : Js Infoview.RpcSession)
      (signal : Js Browser.AbortSignal) (reply : Js.Object) => do
    let encoded ← JsValue.toString (← Js.String.fromAny (← Js.Object.get reply (← js#"documentJson")))
    match Lean.Json.parse encoded >>= Lean.fromJson? with
    | .error error =>
      js%{ "ok" := (← JsValue.ofBool false), "error" := (← JsValue.ofString error) }
    | .ok document =>
      let uri ← JsValue.toString (← Js.String.fromAny (← Js.Object.get reply (← js#"uri")))
      let version ← JsValue.toFloat (← Js.Number.fromAny (← Js.Object.get reply (← js#"version")))
      let hasErrors ← JsValue.toBool (← Js.Boolean.fromAny (← Js.Object.get reply (← js#"hasErrors")))
      let page : PageInfo := {
        session, signal, uri, version := version.toUInt64.toNat
        snapshotRef := ← Js.Object.get reply (← js#"snapshotRef")
        hasErrors }
      let value ← LeanRef.toJSL ({ document, page } : Snapshot)
      js%{ "ok" := (← JsValue.ofBool true), "value" := value }
  let view ← FunctionComponent.ofLean fun props => do
    let snapshot : Snapshot ← LeanRef.fromJSL (← Props.WithData.data props)
    let matchesSelection ← JsValue.toBool (← Js.Boolean.fromAny
      (← Js.Object.get props (← js#"matchesSelection")))
    let debug ← JsValue.toBool (← Js.Boolean.fromAny (← Js.Object.get props (← js#"debug")))
    let focus ← JsValue.toString (← Js.String.fromAny (← Js.Object.get props (← js#"focus")))
    let highlight ← JsValue.toBool (← Js.Boolean.fromAny (← Js.Object.get props (← js#"highlightChanges")))
    -- The ref holds the last comparison across renders without scheduling one.
    let ref ← Hooks.useRef (α := LeanRef.Handle Comparison) (← LeanRef.toJSL ({} : Comparison))
    let previous : Comparison ← LeanRef.fromJSL (← React.Ref.get ref)
    let comparison := previous.next snapshot.page snapshot.document highlight
    unless comparison.version == previous.version && comparison.uri == previous.uri do
      React.Ref.set ref (← LeanRef.toJSL comparison)
    let changedIds := if highlight then comparison.changed else #[]
    Renderer.render styles snapshot.document
      { debug, changedIds, focus := if focus.isEmpty then none else some focus }
      (renderers := renderers snapshot.page matchesSelection)
  return { decode, view }

end VersoCast.Manual.Preview
