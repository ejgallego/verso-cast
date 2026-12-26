/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual.Preview
public import VersoCast.Manual.Codec
public import VersoCast.Debug
public import CastManualPreview.Extensions
public import Vir.Infoview
public import Vir.Infoview.Widget
public meta import Vir.Infoview.Widget
-- Widget elaboration snapshots the imported runtime implementations. Ordinary
-- opaque imports alone do not invalidate that snapshot when bodies change.
meta import all CastManualPreview.Extensions
meta import all VersoCast.Manual
meta import all VersoCast.Manual.Preview
meta import all VersoCast.Manual.Preview.Client
meta import all VersoCast.Manual.Preview.Panel
meta import all VersoCast.Manual.Preview.Policy
meta import all VersoCast.Manual.Preview.State
meta import all VersoCast.Manual.Preview.Timing
meta import all VersoCast.Highlighting
meta import all VersoCast.Renderer
meta import all VersoCast.Renderer.Style
meta import all VersoCast.Renderer.Table
meta import all VersoCast.JsStrings
meta import all VersoCast.Debug
meta import all VersoCast.Debug.Types
meta import Vir.Attributes

public section
namespace CastManualPreview
open Lean.Vir Lean.Vir.React Lean.Vir.Browser
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private def decodeDocument (encoded : String) : Except String (Verso.Doc.Part Verso.Genre.Manual) :=
  Lean.Json.parse encoded >>= Lean.fromJson?

/-- Test-only typed path for live React and SSR, using the retained widget's
renderer without its editor or RPC shell. -/
@[vir_export] def renderPart (document : Verso.Doc.Part Verso.Genre.Manual) : ReactM Node := do
  let styles ← VersoCast.Renderer.Styles.create
  VersoCast.Renderer.render styles document (renderers := (← Extensions.create styles))

local instance : Js.FromJsonSafe (Verso.Doc.Part Verso.Genre.Manual) where
  decode := VersoCast.Manual.Preview.decodeDocument

/-- Exercise the preview's generated document decoder without RPC or editor state. -/
@[vir_export] def renderStructured (reply : @& Js.Any) : ReactM Node := do
  match ← Js.decode? (α := Verso.Doc.Part Verso.Genre.Manual) reply with
  | .error error => jsx%{<p role="alert">{ProofWidgets.Html.text error}</p>}
  | .ok document => renderPart document

/-- Benchmark-only: decode once and hold the page in Lean, so decoding and
rendering are timed by separate calls. Decoding is strict: the result is whole. -/
@[vir_export] def decodeHeld (encoded : String) :
    RuntimeM (JSL (Option (Verso.Doc.Part Verso.Genre.Manual))) :=
  LeanRef.toJSL (decodeDocument encoded).toOption

/-- Decode a parsed RPC field through the Lean-side decoder. Like `decodeHeld`,
this forces the whole page and keeps it in the same runtime for rendering. -/
@[vir_export] def decodeStructuredHeld (value : @& Js.Any) :
    RuntimeM (JSL (Option (Verso.Doc.Part Verso.Genre.Manual))) := do
  LeanRef.toJSL (← Js.decode? (α := Verso.Doc.Part Verso.Genre.Manual) value).toOption

/-- Benchmark-only: hold a page received through VIR's typed `callWith` codec,
for timing that path against `decodeHeld`. -/
@[vir_export] def holdPart (document : Verso.Doc.Part Verso.Genre.Manual) :
    RuntimeM (JSL (Option (Verso.Doc.Part Verso.Genre.Manual))) :=
  LeanRef.toJSL (some document)

/-- Benchmark-only: the recursive JSON shape of VIR's former `RpcJson` ABI.
JavaScript supplies an already-parsed reply through VIR's object codec, so Lean
builds its `Json` tree without parsing text, then runs the ordinary `FromJson`. -/
inductive RpcJson where
  | null
  | bool (value : Bool)
  | number (mantissa : Int) (exponent : Nat)
  | string (value : String)
  | array (items : Array RpcJson)
  -- Parallel arrays: VIR's codec does not take pairs inside this recursion.
  | object (keys : Array String) (values : Array RpcJson)

partial def RpcJson.toJson : RpcJson → Lean.Json
  | .null => .null
  | .bool value => .bool value
  | .number mantissa exponent => .num { mantissa, exponent }
  | .string value => .str value
  | .array items => .arr (items.map toJson)
  | .object keys values => .mkObj ((keys.zip (values.map toJson)).toList)

/-- Benchmark-only: decode through `RpcJson` and hold the page, as `decodeHeld`. -/
@[vir_export] def decodeRpcJsonHeld (value : RpcJson) :
    RuntimeM (JSL (Option (Verso.Doc.Part Verso.Genre.Manual))) :=
  LeanRef.toJSL (Lean.fromJson? value.toJson).toOption

/-- Benchmark-only: render a page held by `decodeHeld`; `none` if it did not decode. -/
@[vir_export] def renderHeld (held : JSL (Option (Verso.Doc.Part Verso.Genre.Manual))) :
    ReactM (Js.Nullable Node) := do
  match ← LeanRef.fromJSL held with
  | none => Js.Nullable.null
  | some document => return Js.Nullable.ofJs (← renderPart document)

@[vir_export] def renderDocument (encoded : String) : ReactM Node := do
  match decodeDocument encoded with
  | .error error => jsx%{<p role="alert">{ProofWidgets.Html.text error}</p>}
  | .ok document => renderPart document

-- Public component contract exercised without the editor wrapper below.
@[vir_export] def previewFactory :=
  VersoCast.Manual.Preview.create {
    createRenderers := fun styles => do
      let handlers ← Extensions.create styles
      pure fun _ _ => handlers }

/-- Benchmark the production view against rebuilding the same tree with the
changed heading supplied for free. Both receive the same decoded snapshot. -/
@[vir_export] def benchmarkViews : RuntimeM Js.Object := do
  let bridge ← previewFactory
  let decoder ← VersoCast.Manual.Preview.createDecoder
  let decode ← Js.Function.ofLean3 fun session signal reply => do
    match ← decoder session signal reply (fun _ _ => pure true) with
    | .error _ => Js.Nullable.null
    | .ok (snapshot, _) => return Js.Nullable.ofJs (← LeanRef.toJSL snapshot)
  let styles ← VersoCast.Renderer.Styles.create
  let renderers ← Extensions.create styles
  let full ← FunctionComponent.ofLean fun (props : Props.WithData VersoCast.Manual.Preview.Snapshot) => do
    let snapshot ← LeanRef.fromJSL (← Props.WithData.data props)
    let line ← VersoCast.Manual.Preview.natField? (← Js.Object.get props (← js#"cursorLine"))
    let focus := line.bind fun line => snapshot.sourceMap.find? { line, character := 0 }
    let initial ← VersoCast.Manual.Preview.missing (← Js.Object.get props (← js#"previous"))
    let changedIds := if initial then #[] else #["part-root-heading"]
    VersoCast.Renderer.render styles snapshot.document { focus, changedIds } renderers
  js%{ "decode" := decode, "full" := full, "incremental" := bridge.view }

-- Inspect provenance in the Lean snapshot after React commits the page.
private def previewInfo (value : JSL VersoCast.Manual.Preview.Snapshot) : RuntimeM Js.Object := do
  let snapshot : VersoCast.Manual.Preview.Snapshot ← LeanRef.fromJSL value
  let page := snapshot.page
  js%{ "session" := page.session, "signal" := page.signal, "uri" := (← JsValue.ofString page.uri),
    "version" := (← JsValue.ofFloat page.version.toFloat), "snapshotRef" := page.snapshotRef,
    "hasErrors" := (← JsValue.ofBool page.hasErrors) }

@[vir_export]
def View : RuntimeM (FunctionComponent Infoview.PanelWidgetProps) := do
  let bridge ← previewFactory
  let inspect ← Js.Function.ofLean previewInfo
  let pageHostKey ← js#"pageHost"
  let selectionKey ← js#"selection"
  FunctionComponent.ofLean fun props => do
    let pos ← Infoview.PanelWidgetProps.pos props
    -- This extra prop is a native component supplied by our Widget.Module.
    let some host ← VersoCast.Renderer.hostElementType? props pageHostKey |
      jsx%{<p role="alert">{ProofWidgets.Html.text "The preview widget lacks its page component."}</p>}
    let input ← js%{ "position" := pos, "page" := bridge.page,
      "view" := bridge.view, "locate" := bridge.locate,
      "inspect" := inspect,
      "selection" := (← Js.Object.get props selectionKey) }
    Node.createElement host input (← Js.Array.empty)

vir_proof_widget View

@[widget_module] def widget : Lean.Widget.Module where
  javascript := (include_str "Widget.mjs").replace "__VIR_SHELL__"
    ("widget_module:hash," ++ toString Lean.Vir.Infoview.widget.javascriptHash.val)

def preparedWidgetProps : Infoview.WidgetProps :=
  { widgetProps with
    wasmPath := ".vir/runtime.wasm"
    setupHint := "Run node tools/setup-reference-manual.mjs --build from Verso Cast, then restart the Lean server." }

end CastManualPreview
