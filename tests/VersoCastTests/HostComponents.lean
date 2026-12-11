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

inductive Inline where
  | badge (label : String)

@[expose] def genre : Verso.Doc.Genre where
  Inline := Inline
  Block := Block
  PartMetadata := Empty
  TraverseContext := Unit
  TraverseState := Unit

/-- The names this document mounts, resolved once per render from the host's
registry object with the checked `Renderer.hostComponent?`. -/
private def names : Array String := #["run-placement", "blueprint-graph", "badge", "absent"]

private def mountOf : Block → Option Renderer.HostMount
  | .placement id source => some {
      name := "run-placement"
      props := #[("id", .str id), ("source", .str source)] }
  | .graph nodes => some {
      name := "blueprint-graph"
      props := #[("nodes", .arr (nodes.map .str))]
      staticFallback? := some do
        let caption ← Node.text (← JsValue.ofString s!"Graph of {nodes.size} nodes")
        jsx%{<figure className="graph-static">{pure caption}</figure>} }
  | .widget name => some { name }

/-- The document at `version`: version 2 gives the graph a node its component
rejects, and versions from 3 change the placement's source. `focus` is a
cursor-only change. -/
@[vir_export] def render (boundary : FunctionComponent Props) (registry : Props)
    (version : Nat) (focus : String) : ReactM Node := do
  let styles ← Renderer.Styles.create
  let found ← names.filterMapM fun name => do
    return (← Renderer.hostComponent? registry (← JsValue.ofString name)).map (name, ·)
  let host : Renderer.HostComponents :=
    { boundary, components := fun name => (found.find? (·.1 == name)).map (·.2) }
  let renderers : Renderer.Renderers genre := {
    host? := some host
    hostBlock? := mountOf
    hostInline? := fun | .badge label => some { name := "badge", props := #[("label", .str label)] }
    blockName := fun | .placement .. => "placement" | .graph .. => "graph" | .widget name => name
    blockIdentity? := fun | .placement id _ => some id | _ => none }
  let source := if version ≥ 3 then "#eval 2" else "#eval 1"
  let nodes := if version == 2 then #["a", "bad"] else #["a", "b", "c"]
  let document : Verso.Doc.Part genre := .mk #[] "" none #[
    .para #[.text "Before ", .other (.badge "new") #[], .text " after."],
    .other (.placement "p1" source) #[],
    .other (.graph nodes) #[],
    .other (.widget "absent") #[.para #[.text "absent child"]],
    .para #[.text "The end."]] #[]
  Renderer.render styles document { focus := if focus.isEmpty then none else some focus }
    (renderers := renderers)

end VersoCastTests.HostComponents
