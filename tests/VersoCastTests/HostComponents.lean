/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast
meta import Vir.Attributes

public section
namespace VersoCastTests.HostComponents
open VersoCast Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Extensions of two hosts: a Verso Run placement and a Blueprint graph,
mounted by name from the host's registry, and one no host provides. -/
inductive Block where
  | placement (id source : String)
  | graph (nodes : Array String)
  | widget (name : String)
  | theorem (label : String)

inductive Inline where
  | badge (label : String)

@[expose] def genre : Verso.Doc.Genre where
  Inline := Inline
  Block := Block
  PartMetadata := Empty
  TraverseContext := Unit
  TraverseState := Unit

/-- The names this document mounts, resolved once per factory from the host's
registry object with the checked `Renderer.hostElementType?`. -/
private def names : Array String :=
  #["run-placement", "blueprint-graph", "blueprint-theorem", "badge", "absent", "toString"]

private def mountOf : Block → Option Renderer.HostMount
  | .placement id source => some {
      name := "run-placement"
      props := #[("id", .str id), ("source", .str source)] }
  | .graph nodes => some {
      name := "blueprint-graph"
      props := #[("nodes", .arr (nodes.map .str))]
      staticFallback? := some fun attributes => do
        let caption ← Node.text (← JsValue.ofString s!"Graph of {nodes.size} nodes")
        Js.Object.set attributes (← JsValue.ofString "data-static") (← JsValue.ofString "graph")
        jsx%{<figure @props={attributes}>{pure caption}</figure>} }
  | .widget name => some { name }
  | .theorem label => some { name := "blueprint-theorem", props := #[("label", .str label)], children := true }

/-- Old registry consumers receive the same opaque identity as the typed path. -/
@[vir_export] def lookup (registry : Props) (name : Js.String) : ReactM Js.Object := do
  let typed ← Renderer.hostElementType? registry name
  let legacy ← Renderer.hostComponent? registry name
  js%{ "typed" := (← Js.Nullable.ofOption typed), "legacy" := (← Js.Nullable.ofOption legacy) }

/-- A view of a document mounting host components from `registry`, inside
`boundary`. Its props: `version`, where 2 gives the graph a node its component
rejects and from 3 the placement's source changes, and `focus`, a cursor-only
change. -/
@[vir_export] def create (boundary : FunctionComponent Props) (registry : Props) :
    ReactM (FunctionComponent Props) := do
  let styles ← Renderer.Styles.create
  let host ← Renderer.HostComponents.fromRegistry boundary registry names
  let renderers : Renderer.Renderers genre := {
    host? := some host
    hostBlock? := mountOf
    hostInline? := fun | .badge label => some { name := "badge", props := #[("label", .str label)] }
    blockName := fun
      | .placement .. => "placement" | .graph .. => "graph" | .widget name => name | .theorem .. => "theorem"
    blockIdentity? := fun | .placement id _ => some id | _ => none }
  let versionKey ← JsValue.ofString "version"
  let focusKey ← JsValue.ofString "focus"
  FunctionComponent.ofLean fun (props : Props) => do
    let version ← match ← Js.cast? (target := Js Float) (← Js.Object.get props versionKey) with
      | some value => pure (← JsValue.toFloat value).toUInt64.toNat
      | none => pure 1
    let focus ← match ← Js.cast? (target := Js.String) (← Js.Object.get props focusKey) with
      | some value => JsValue.toString value
      | none => pure ""
    let source := if version ≥ 3 then "#eval 2" else "#eval 1"
    let nodes := if version == 2 then #["a", "bad"] else #["a", "b", "c"]
    let document : Verso.Doc.Part genre := .mk #[] "" none #[
      .para #[.text "Before ", .other (.badge "new") #[], .text " after."],
      .other (.placement "p1" source) #[],
      .other (.graph nodes) #[],
      .other (.theorem "thm-1") #[.para #[.text "Every graph is finite here."]],
      .other (.widget "absent") #[.para #[.text "absent child"]],
      .other (.widget "toString") #[],
      .para #[.text "The end."]] #[]
    Renderer.render styles document { focus := if focus.isEmpty then none else some focus }
      (renderers := renderers)

/-- Exercise a manual mount with fresh attributes and nested JSON, independently
of block identity generation. The test boundary observes the mount protocol. -/
@[vir_export] def probe (boundary : FunctionComponent Props) : ReactM (FunctionComponent Props) := do
  let host ← Renderer.HostComponents.create boundary fun _ => some boundary
  FunctionComponent.ofLean fun (attrs : Props) => do
    let field := fun (key : String) => do
      JsValue.toString (← Js.String.fromAny (← Js.Object.get attrs (← key.toJs)))
    let identity ← field "identity"
    let reset ← field "reset"
    let extra ← field "extra"
    let payload := Lean.Json.mkObj [("text", .str (← field "text"))]
    let mut props := #[("payload", payload)]
    if !extra.isEmpty then props := props.push (extra, .str "extra")
    let mount : Renderer.HostMount := {
      name := ← field "name", props
      resetKey? := if reset.isEmpty then none else some reset }
    let some node ← host.mount "probe" identity mount attrs | return ← Node.text (← js#"missing")
    return node

end VersoCastTests.HostComponents
