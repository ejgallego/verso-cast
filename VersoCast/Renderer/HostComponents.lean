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

/-- A host component to mount in place of an extension. Props are JSON, so no
Lean closure or runtime handle can reach the component, and server and client
renders receive the same values. -/
structure HostMount where
  /-- The registry name, as in `HostComponents.create`. -/
  name : String
  /-- The component's props. Cast sets `attributes` and drops `key`, `ref`,
  `children` and `__proto__`. -/
  props : Array (String × Lean.Json) := #[]
  /-- Rendered on the server, and while hydrating, instead of the component,
  and built only then. It receives the attributes for its root, as the
  component does. -/
  staticFallback? : Option (Props → ReactM Node) := none
  /-- Pass the extension's rendered children as the component's `children`,
  for a component that wraps Verso content. -/
  children : Bool := false
  /-- What resets the boundary, besides the extension's identity and the
  component's name; by default, the props. -/
  resetKey? : Option String := none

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

-- A document edit can revisit many mounts with unchanged JSON. Each factory
-- keeps only the encodings and their inputs, never callbacks or React nodes.
-- Search the small bounded array so a collision cannot evict a sibling while
-- space remains. An identity match alone does not imply unchanged props.
private def encodeMount (entries : RuntimeRef (Array MountEncoding))
    (identity : String) (mount : HostMount) : ReactM MountEncoding := do
  let cache ← entries.get
  let slot := cache.findIdx? (·.identity == identity)
  if let some entry := slot.bind (cache[·]?) then
    if entry.name == mount.name &&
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
    match slot with
    | some i => entries.set (cache.setIfInBounds i entry)
    | none =>
      if cache.size < encodingSlots then entries.set (cache.push entry)
      else
        -- Use the hash only to choose a victim when the cache is full.
        -- FIFO would miss every time on repeated passes over 17 mounts.
        entries.set (cache.setIfInBounds ((hash identity).toNat % encodingSlots) entry)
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
  let encodings ← RuntimeRef.new #[]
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

/-- Mount a host component inside the host's boundary, keyed by `key`. It gets
`mount.props`, parsed once per text, and `attributes`: fresh props for its root
element, such as navigation and change markers, without a key, which also reach
the fallbacks. The boundary resets when `identity`, the name, or the props (or
`mount.resetKey?`) change. Returns `none` when the host has no component of that
name. Usable at render time, for instance from a hover hook. -/
def HostComponents.mount (host : HostComponents) (key identity : String) (mount : HostMount)
    (attributes : Props) (inline : Bool := false) (children : Array Node := #[]) :
    ReactM (Option Node) := do
  let some component := host.components mount.name | return none
  let encoded ← host.encode identity mount
  let props ← Js.Object.empty
  let keys := host.keys
  Js.Object.set props keys.key (← key.toJs)
  Js.Object.set props keys.resetKey encoded.resetKey
  Js.Object.set props keys.name encoded.jsName
  Js.Object.set props keys.inline (← JsValue.ofBool inline)
  Js.Object.set props keys.component component
  Js.Object.set props keys.json encoded.json
  Js.Object.set props keys.attributes attributes
  if let some staticFallback := mount.staticFallback? then
    let data ← Props.WithData.make (← LeanRef.toJSL staticFallback)
    Js.Object.set props keys.staticFallback
      (← Node.functionComponent host.fallback data (← Js.Array.empty (α := Node)))
  some <$> Node.functionComponent host.boundary props (← Js.Array.ofArray children)

end VersoCast.Renderer
