/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoCast.Renderer.Style
public import VersoCast.Fingerprint

/-! Client extension hooks and per-render configuration. -/
public section
namespace VersoCast.Renderer
open Lean.Vir Lean.Vir.React
open _root_.Verso

/-- A replacement heading receives the level, fresh attributes and title nodes. -/
abbrev HeaderRenderer := Nat → Props → Array Node → ReactM Node

/-- Lazy views of an extension's children, with their original source addresses
and sibling identities. Choose one view; render each selected child at most once.
No child rendering happens while inspecting the shape. -/
structure BlockChildren where
  /-- Ordinary block nodes, including their paragraph/list wrappers. -/
  render : Unit → ReactM (Array Node)
  /-- Decorate the fresh props of each visible child root during construction.
  Concatenations and transparent extensions forward the decorator; ordinary
  wrappers do not push it into descendants. Preserve keys/navigation fields. -/
  renderWith : (decorate : Props → ReactM Unit) → ReactM (Array Node)
  /-- A leading paragraph's attributes/inlines and the remaining block nodes.
  Useful for summaries/captions without creating a discarded paragraph node. -/
  splitParagraph? : Unit → Option
    ((Unit → ReactM (Props × Array Node)) × (Unit → ReactM (Array Node)))
  /-- The cells of a single unordered list, as attributes and block contents.
  Useful for structured layouts without creating discarded ul/li nodes. -/
  listItems? : Unit → Option (Array (Unit → ReactM (Props × Array Node)))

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
  let resetKey := s!"{identity}\n{mount.name}\n{mount.resetKey?.getD (toString (hash text))}"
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
    if (← JsValue.toString (← Js.typeof tag)) == "symbol" then
      return some (JsHandleView.unsafeCast value)
    return none
  | _ => return none

/--
Application-owned genre renderers. Unhandled extensions remain visible together
with their children. Callbacks may return ordinary component nodes, but are not
hook scopes. Children are lazy: call at most once, and return `some` after using
them. Returning `none` delegates to fallback rendering. Inline renderers must
produce phrasing content, so paragraphs remain valid HTML.
-/
structure Renderers (g : Doc.Genre) where
  /-- Optional stable leaf component. It receives source, mode and caller attributes. -/
  mathComponent? : Option (FunctionComponent Props) := none
  /-- Render a link yourself, for example to route an in-app destination. It
  receives the sibling-local React key, the destination and the lazy children;
  `none` keeps the plain `<a href={destination}>`. -/
  renderLink? : (key : String) → (destination : String) →
      (children : Unit → ReactM (Array Node)) → ReactM (Option Node) :=
    fun _ _ _ => pure none
  /-- Replace an inline extension using its sibling-local React key (not a source path),
  or return `none` for the visible fallback. -/
  renderInline? : (key : String) → g.Inline →
      (children : Unit → ReactM (Array Node)) → ReactM (Option Node) :=
    fun _ _ _ => pure none
  /--
  Replace a block extension, or return `none` for the visible fallback.
  `attributes kind style` supplies the existing key, identity, focus and change
  markers. Use one lazy child view; hidden blocks can skip children entirely.
  -/
  renderBlock? : (key : String) → (attributes : String → Props → ReactM Props) →
      g.Block → (children : BlockChildren) →
      ReactM (Option Node) :=
    fun _ _ _ _ => pure none
  /-- Host components for `hostBlock?` and `hostInline?`. -/
  host? : Option HostComponents := none
  /-- Mount a block extension as a host component, inside the host's boundary.
  The boundary resets when the block's identity or props change, not when only
  the cursor moves. Takes precedence over `renderBlock?`; when `host?` is absent
  or lacks the name, the block goes to `renderBlock?` and then the fallback. -/
  hostBlock? : g.Block → Option HostMount := fun _ => none
  /-- Mount an inline extension as a host component, like `hostBlock?`. The
  component must render phrasing content. -/
  hostInline? : g.Inline → Option HostMount := fun _ => none
  /-- Optional opaque semantic identity; any string is accepted, including separators.
  Sibling duplicates are disambiguated by the renderer. -/
  blockIdentity? : g.Block → Option String := fun _ => none
  /-- Optional content identities; basic rendering uses positional keys. -/
  fingerprint : Fingerprint.Value g → Option String := fun _ => none
  /-- Names for unsupported-extension fallbacks: the visible marker of a block or
  childless inline, otherwise `data-verso-extension` (and a debug tooltip). -/
  inlineName : g.Inline → String := fun _ => "unknown"
  blockName : g.Block → String := fun _ => "unknown"
  /-- Customize metadata-bearing parts without copying section traversal.
  The part has its own metadata removed; descendant metadata is preserved.
  `renderDefault none` uses the normal heading. A custom heading receives its
  level, fresh key/focus/change props, and rendered title. It must return an hN
  at that level (clamped to h6). Call the default at most once and return `some`.
  No child or title rendering has happened before this callback. -/
  renderPart? : (key : String) → g.PartMetadata →
      (part : Doc.Part g) →
      (renderDefault : Option HeaderRenderer → ReactM Node) → ReactM (Option Node) :=
    fun _ _ _ _ => pure none

/-- An exact native attribute pair. Cache keys/values in the component factory.
The renderer borrows values and writes only to its own fresh props object. -/
structure Attribute where
  name : Js.String
  value : Js.Any

/-- Build a field while erasing only the value's static view. No value
conversion, native allocation or host call; the small Lean record can be cached. -/
@[inline] def Attribute.of [JsHandleView α] (name : Js.String) (value : α) : Attribute :=
  { name, value := Js.erase value }

/-- Append a native class suffix (including its leading space) to fresh block
props. Cache the suffix once per extension, not once per child. -/
def appendClass (props : Props) (classKey suffix : Js.String) : ReactM Unit := do
  let current ← Js.String.fromAny (← Js.Object.get props classKey)
  Js.Object.set props classKey (← Js.String.concat current suffix)

/-- The root container's look. `.document` is a card (`.vir-verso-document`:
border, padding, surface and text colours). `.bare` (`.vir-verso-bare`) keeps
the block layout but inherits its host's surface and colours, for content
embedded in a popup or panel. -/
inductive Chrome where
  | document
  | bare
deriving Repr, DecidableEq, Inhabited, BEq

/-- Options computed by the stateful component before constructing the Verso VDOM. -/
structure Options (g : Doc.Genre) where
  /-- Opt-in inspection labels/tooltips and document diagnostic summaries.
  React keys, source addresses, focus/change markers and fallbacks are unaffected. -/
  debug : Bool := false
  changedIds : Array String := #[]
  /-- Source-navigation address, separate from React keys. It marks matching
  blocks/headings or list items. Fragments mark their visible child roots;
  a description-item address marks both term and value, whose own addresses
  select them separately. Hidden/missing addresses do not select a substitute.
  No DOM focus or scrolling is performed. -/
  focus : Option String := none
  /-- Container chrome: `.document` (default bordered card) or `.bare` (no card chrome). -/
  chrome : Chrome := .document
  /-- Later attributes override the class default, never mutate their values.
  When debug is enabled, Cast's diagnostic summary attributes are written last. -/
  attributes : Array Attribute := #[]
  /-- Override the adapter identity policy, e.g. with a prepared state key. -/
  fingerprint? : Option (Fingerprint.Value g → Option String) := none

end VersoCast.Renderer
