/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module
public import Vir.React

/-! Host registry lookup and the JavaScript boundary's mount protocol. -/
public section
namespace VersoCast.Renderer
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

/-- A typed component and its input, paired by `HostMount.ofLean`. Building
the element leaves its render callback inside the host's error boundary. -/
structure LeanChild where
  private mk ::
  private element : Props → Array Node → ReactM Node

/-- A mount has one source of component data. -/
inductive MountTarget where
  /-- Prepare native props only if the registry contains the component.
  This runs while building the document, including on the server. Keep it
  free of hooks and side effects. Cast supplies the attributes and children. -/
  | registry (prepare : RuntimeM Props)
  /-- A typed child created by `HostMount.ofLean` in this runtime. -/
  | lean (child : LeanChild)

/-- A component mounted in place of a block or inline extension. -/
structure HostMount where
  /-- Name for error reporting and, for external components, registry lookup. -/
  name : String
  /-- Changes cancel work and clear failures. This does not control prop updates. -/
  resetKey : String
  target : MountTarget
  /-- Rendered on the server, and while hydrating, instead of the component,
  and built only then. It receives the attributes for its root, as the
  component does. -/
  staticFallback? : Option (Props → ReactM Node) := none
  /-- Pass the extension's rendered children as the component's `children`,
  for a component that wraps Verso content. -/
  children : Bool := false

/-- Create once per runtime, alongside the renderer. The resulting function
binds a value to a stable React component. Its render callback can use hooks
and receives the value, root attributes and native React children.
Choose a reset key for error recovery and cancellation. Every render receives
the current value even when the reset key stays the same. -/
def HostMount.ofLean {α : Type} (name : String) (resetKey : α → String)
    (render : α → Props → Node → ReactM Node) (children := false)
    (staticFallback? : Option (α → Props → ReactM Node) := none) :
    RuntimeM (α → HostMount) := do
  let component ← FunctionComponent.ofLean fun (props : Props.WithData (α × Props)) => do
    let (value, attributes) ← LeanRef.fromJSL (← Props.WithData.data props)
    render value attributes (← Props.WithData.children props)
  return fun value => {
    name, children, resetKey := resetKey value
    staticFallback? := staticFallback?.map (· value)
    target := .lean ⟨fun attributes nodes => do
      let data ← Props.WithData.make (← LeanRef.toJSL (value, attributes))
      Node.functionComponent component data (← Js.Array.ofArray nodes)⟩ }

/-- The boundary's property names, created once. -/
structure HostKeys where
  key : Js.String
  resetKey : Js.String
  name : Js.String
  inline : Js.String
  component : Js.String
  componentProps : Js.String
  attributes : Js.String
  staticFallback : Js.String

/-- The host's components and the error boundary they mount in, from
`HostComponents.create`. There is no way to mount a host component outside the
boundary. -/
structure HostComponents where
  private mk ::
  private boundary : FunctionComponent Props
  private components : String → Option ElementType
  private fallback : FunctionComponent (Props.WithData (Props → ReactM Node))
  private keys : HostKeys

/-- A host component: an own function-valued property of `registry`, or one of
React's component objects (`memo`, `forwardRef`, `lazy`); `none` for anything
else, including inherited properties such as `toString`. -/
def hostElementType? [JsHandleView α] (registry : α) (name : Js.String) :
    ReactM (Option ElementType) := do
  unless ← Js.Object.hasOwn registry name do return none
  let value ← Js.Object.get registry name
  ElementType.fromComponent? value

/-- Compatibility for callers of the original component registry. Preserve
the native component object even for wrappers. Only pass it to React for
mounting. New code can use `hostElementType?` or `HostComponents.fromRegistry`. -/
def hostComponent? [JsHandleView α] (registry : α) (name : Js.String) :
    RuntimeM (Option (FunctionComponent Props)) := do
  let component ← Browser.DomM.toRuntime (ReactM.run (hostElementType? registry name))
  return component.map JsHandleView.unsafeCast

private def HostComponents.ofTypes (boundary : FunctionComponent Props)
    (components : String → Option ElementType) : RuntimeM HostComponents := do
  let attributesKey ← js#"attributes"
  let fallback ← FunctionComponent.ofLean fun (props : Props.WithData (Props → ReactM Node)) => do
    let render : Props → ReactM Node ← LeanRef.fromJSL (← Props.WithData.data props)
    let given ← Js.Object.get (Props.WithData.asProps props) attributesKey
    let attributes ← if (← JsValue.toString (← Js.typeof given)) == "object" &&
        !Js.Nullable.isNull (Js.Nullable.ofJs given) then
      pure (JsHandleView.unsafeCast given : Props)
    else Js.Object.empty
    render attributes
  let keys : HostKeys := {
    key := ← js#"key", resetKey := ← js#"resetKey"
    name := ← js#"name", inline := ← js#"inline"
    component := ← js#"component", componentProps := ← js#"componentProps"
    attributes := attributesKey, staticFallback := ← js#"staticFallback" }
  return { boundary, components, fallback, keys }

/-- Mount components supplied through a Lean lookup function. -/
def HostComponents.create (boundary : FunctionComponent Props)
    (components : String → Option (FunctionComponent Props)) : RuntimeM HostComponents :=
  ofTypes boundary fun name => (components name).map FunctionComponent.asElementType

/-- Resolve the requested own properties of a JavaScript registry once in
the component factory. Keep React wrappers as element types throughout. -/
def HostComponents.fromRegistry [JsHandleView α] (boundary : FunctionComponent Props)
    (registry : α) (names : Array String) : ReactM HostComponents := do
  let mut found : Std.HashMap String ElementType := {}
  for name in names do
    if let some component ← hostElementType? registry (← name.toJs) then
      found := found.insert name component
  ofTypes boundary fun name => found[name]?

/-- Whether the host has a component of this name. -/
def HostComponents.has (host : HostComponents) (name : String) : Bool :=
  (host.components name).isSome

/-- Check availability before forcing an extension's lazy children. -/
def HostComponents.canMount (host : HostComponents) (mount : HostMount) : Bool :=
  match mount.target with
  | .lean _ => true
  | .registry _ => host.has mount.name

/-- Mount inside the host's boundary with fresh navigation and change markers.
Registry mounts return `none` for a missing component. Lean children use the
boundary's ordinary children path, bypassing the registry. -/
def HostComponents.mount (host : HostComponents) (key identity : String) (mount : HostMount)
    (attributes : Props) (inline : Bool := false) (children : Array Node := #[]) :
    ReactM (Option Node) := do
  let props ← Js.Object.empty
  let keys := host.keys
  let (kind, nodes) ← match mount.target with
    | .lean child => do
      pure ("lean", #[← child.element attributes children])
    | .registry prepare => do
      let some component := host.components mount.name | return none
      Js.Object.set props keys.component component
      Js.Object.set props keys.componentProps (← prepare)
      pure ("registry", children)
  -- The two byte lengths delimit arbitrary identity and name strings.
  -- Changing target kinds must clear a failure even for identical names.
  let lengths := s!"{identity.utf8ByteSize}:{mount.name.utf8ByteSize}"
  let reset := s!"{kind}:{lengths}:{identity}{mount.name}{mount.resetKey}"
  Js.Object.set props keys.resetKey (← reset.toJs)
  Js.Object.set props keys.name (← mount.name.toJs)
  Js.Object.set props keys.key (← key.toJs)
  Js.Object.set props keys.inline (← JsValue.ofBool inline)
  Js.Object.set props keys.attributes attributes
  if let some staticFallback := mount.staticFallback? then
    let data ← Props.WithData.make (← LeanRef.toJSL staticFallback)
    Js.Object.set props keys.staticFallback
      (← Node.functionComponent host.fallback data (← Js.Array.empty (α := Node)))
  some <$> Node.functionComponent host.boundary props (← Js.Array.ofArray nodes)

end VersoCast.Renderer
