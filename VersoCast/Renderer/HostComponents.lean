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

/-- The host's components and the error boundary they mount in, from
`HostComponents.create`. There is no way to mount a host component outside the
boundary. -/
structure HostComponents where
  private mk ::
  private boundary : FunctionComponent Props
  private components : String → Option (FunctionComponent Props)
  private fallback : FunctionComponent (Props.WithData (Props → ReactM Node))
  private keys : HostKeys

/-- Host components from JavaScript: `boundary` is `createBoundary(React).Boundary`
from `verso-cast/boundary`, and `components` looks up the host's registry,
whose entries `hostComponent?` checks. Create once, in the component factory. -/
def HostComponents.create (boundary : FunctionComponent Props)
    (components : String → Option (FunctionComponent Props)) : RuntimeM HostComponents := do
  let attributesKey ← JsValue.ofString "attributes"
  let fallback ← FunctionComponent.ofLean fun (props : Props.WithData (Props → ReactM Node)) => do
    let render : Props → ReactM Node ← LeanRef.fromJSL (← Props.WithData.data props)
    let given ← Js.Object.get (Props.WithData.asProps props) attributesKey
    let attributes ← if (← JsValue.toString (← Js.typeof given)) == "object" &&
        !Js.Nullable.isNull (Js.Nullable.ofJs given) then
      pure (JsHandleView.unsafeCast given : Props)
    else Js.Object.empty
    render attributes
  let keys : HostKeys := {
    key := ← JsValue.ofString "key", resetKey := ← JsValue.ofString "resetKey"
    name := ← JsValue.ofString "name", inline := ← JsValue.ofString "inline"
    component := ← JsValue.ofString "component", json := ← JsValue.ofString "json"
    attributes := ← JsValue.ofString "attributes", staticFallback := ← JsValue.ofString "staticFallback" }
  return { boundary, components, fallback, keys }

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
  let reserved := ["key", "ref", "attributes", "children", "__proto__"]
  let text := (Lean.Json.mkObj (mount.props.toList.filter (!reserved.contains ·.1))).compress
  -- Encode fields separately so arbitrary names and reset values cannot alias.
  let resetKey := (Lean.toJson #[identity, mount.name, mount.resetKey?.getD (toString (hash text))]).compress
  let props ← Js.Object.empty
  let keys := host.keys
  Js.Object.set props keys.key (← JsValue.ofString key)
  Js.Object.set props keys.resetKey (← JsValue.ofString resetKey)
  Js.Object.set props keys.name (← JsValue.ofString mount.name)
  Js.Object.set props keys.inline (← JsValue.ofBool inline)
  Js.Object.set props keys.component component
  Js.Object.set props keys.json (← JsValue.ofString text)
  Js.Object.set props keys.attributes attributes
  if let some staticFallback := mount.staticFallback? then
    let data ← Props.WithData.make (← LeanRef.toJSL staticFallback)
    Js.Object.set props keys.staticFallback
      (← Node.functionComponent host.fallback data (← Js.Array.empty (α := Node)))
  some <$> Node.functionComponent host.boundary props (← Js.Array.ofArray children)

/-- A host component: an own function-valued property of `registry`, or one of
React's component objects (`memo`, `forwardRef`, `lazy`); `none` for anything
else, including inherited properties such as `toString`. -/
def hostComponent? [JsHandleView α] (registry : α) (name : Js.String) :
    RuntimeM (Option (FunctionComponent Props)) := do
  unless ← Js.Object.hasOwn registry name do return none
  let value ← Js.Object.get registry name
  match ← JsValue.toString (← Js.typeof value) with
  | "function" => return some (JsHandleView.unsafeCast value)
  | "object" =>
    if Js.Nullable.isNull (Js.Nullable.ofJs value) then return none
    let tag ← Js.Object.get value (← JsValue.ofString "$$typeof")
    unless (← JsValue.toString (← Js.typeof tag)) == "symbol" do return none
    -- Symbol.keyFor distinguishes React's global tags from local symbols
    -- with the same description, and elements from component types.
    let symbol ← Js.Object.get tag (← JsValue.ofString "constructor")
    let keyFor : Js.Function1 Js.Any Js.Any :=
      JsHandleView.unsafeCast (← Js.Object.get symbol (← JsValue.ofString "keyFor"))
    let some key ← Js.cast? (target := Js.String) (← Js.Function.call keyFor tag) | return none
    match ← JsValue.toString key with
    | "react.memo" | "react.forward_ref" | "react.lazy" =>
      return some (JsHandleView.unsafeCast value)
    | _ => return none
  | _ => return none

end VersoCast.Renderer
