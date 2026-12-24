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

/-- A host component to mount in place of an extension. Registry components
receive portable JSON props. Use `ofLean` for a child in the same VIR runtime. -/
structure HostMount where
  /-- Name for error reporting and, for external components, registry lookup. -/
  name : String
  /-- Registry props. Cast sets `attributes` and drops `key`, `ref`,
  `children` and `__proto__`. -/
  props : Array (String × Lean.Json) := #[]
  /-- Rendered on the server, and while hydrating, instead of the component,
  and built only then. It receives the attributes for its root, as the
  component does. -/
  staticFallback? : Option (Props → ReactM Node) := none
  /-- Pass the extension's rendered children as the component's `children`,
  for a component that wraps Verso content. -/
  children : Bool := false
  /-- What resets the boundary besides identity and name. Registry mounts
  default to the props. `ofLean` supplies an explicit reset key. -/
  resetKey? : Option String := none
  /-- A direct Lean child takes the place of registry lookup and JSON props. -/
  lean? : Option LeanChild := none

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
    name, children, resetKey? := some (resetKey value)
    staticFallback? := staticFallback?.map (· value)
    lean? := some ⟨fun attributes nodes => do
      let data ← Props.WithData.make (← LeanRef.toJSL (value, attributes))
      Node.functionComponent component data (← Js.Array.ofArray nodes)⟩ }

/-- The boundary's property names, created once. -/
structure HostKeys where
  key : Js.String
  resetKey : Js.String
  name : Js.String
  inline : Js.String
  component : Js.String
  json : Js.String
  attributes : Js.String
  staticFallback : Js.String

private structure MountEncoding where
  identity : String
  name : String
  props : Array (String × Lean.Json)
  resetKey? : Option String
  json : Js.String
  resetKey : Js.String
  jsName : Js.String

private def encodingSlots := 16

/-- The host's components and the error boundary they mount in, from
`HostComponents.create`. There is no way to mount a host component outside the
boundary. -/
structure HostComponents where
  private mk ::
  private boundary : FunctionComponent Props
  private components : String → Option ElementType
  private fallback : FunctionComponent (Props.WithData (Props → ReactM Node))
  private keys : HostKeys
  -- Keep the encoder out of programs that never create a host registry.
  private encode : String → HostMount → ReactM MountEncoding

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

-- Cursor changes rebuild the document, including mounts whose JSON has not
-- changed. Each factory keeps a bounded set of encodings, never live props,
-- callbacks or nodes. A hash selects a slot only. Check the full inputs.
private def encodeMount (entries : RuntimeRef (Array (Option MountEncoding)))
    (identity : String) (mount : HostMount) : ReactM MountEncoding := do
  let slot := (hash identity).toNat % encodingSlots
  if let some (some entry) := (← entries.get)[slot]? then
    if entry.identity == identity && entry.name == mount.name &&
        entry.resetKey? == mount.resetKey? && entry.props == mount.props then
      return entry
  let reserved := ["key", "ref", "attributes", "children", "__proto__"]
  let props := Lean.Json.mkObj (mount.props.toList.filter (!reserved.contains ·.1))
  let text := props.compress
  -- Encode fields separately so arbitrary names and reset values cannot alias.
  let resetKey := (Lean.toJson #[identity, mount.name, mount.resetKey?.getD (toString (hash text))]).compress
  let entry : MountEncoding := {
    identity, name := mount.name, props := mount.props, resetKey? := mount.resetKey?
    json := ← text.toJs, resetKey := ← resetKey.toJs, jsName := ← mount.name.toJs }
  -- Never retain values dropped by filtering or duplicate keys. Cap each
  -- entry at 8 KiB of serialized JSON, including the identity and reset key.
  let .obj fields := props | return entry
  if fields.size == mount.props.size && text.utf8ByteSize + resetKey.utf8ByteSize ≤ 8192 then
    entries.modify (·.setIfInBounds slot (some entry))
  return entry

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
    component := ← js#"component", json := ← js#"json"
    attributes := attributesKey, staticFallback := ← js#"staticFallback" }
  let encodings ← RuntimeRef.new (Array.replicate encodingSlots none)
  return { boundary, components, fallback, keys, encode := encodeMount encodings }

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
  mount.lean?.isSome || host.has mount.name

/-- Mount inside the host's boundary with fresh navigation and change markers.
Registry mounts return `none` for a missing component. Lean children use the
boundary's ordinary children path, bypassing the registry and encoder. -/
def HostComponents.mount (host : HostComponents) (key identity : String) (mount : HostMount)
    (attributes : Props) (inline : Bool := false) (children : Array Node := #[]) :
    ReactM (Option Node) := do
  let props ← Js.Object.empty
  let keys := host.keys
  let nodes ← match mount.lean? with
    | some child => do
      -- Lengths delimit arbitrary names and identities. Keep this namespace
      -- disjoint from the registry's JSON array even when names coincide.
      let lengths := s!"{identity.utf8ByteSize}:{mount.name.utf8ByteSize}"
      let reset := s!"lean:{lengths}:{identity}{mount.name}{mount.resetKey?.getD ""}"
      Js.Object.set props keys.resetKey (← reset.toJs)
      Js.Object.set props keys.name (← mount.name.toJs)
      pure #[← child.element attributes children]
    | none => do
      let some component := host.components mount.name | return none
      let encoded ← host.encode identity mount
      Js.Object.set props keys.resetKey encoded.resetKey
      Js.Object.set props keys.name encoded.jsName
      Js.Object.set props keys.component component
      Js.Object.set props keys.json encoded.json
      pure children
  Js.Object.set props keys.key (← key.toJs)
  Js.Object.set props keys.inline (← JsValue.ofBool inline)
  Js.Object.set props keys.attributes attributes
  if let some staticFallback := mount.staticFallback? then
    let data ← Props.WithData.make (← LeanRef.toJSL staticFallback)
    Js.Object.set props keys.staticFallback
      (← Node.functionComponent host.fallback data (← Js.Array.empty (α := Node)))
  some <$> Node.functionComponent host.boundary props (← Js.Array.ofArray nodes)

end VersoCast.Renderer
