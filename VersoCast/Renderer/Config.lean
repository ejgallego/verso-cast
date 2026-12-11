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
  /-- The registry name, as in `HostComponents.components`. -/
  name : String
  /-- The component's props. Cast sets `attributes` and drops `key` and `children`. -/
  props : Array (String × Lean.Json) := #[]
  /-- Rendered on the server, and while hydrating, instead of the component. -/
  staticFallback? : Option (ReactM Node) := none

/-- The host's components and the error boundary they mount in. Both come from
JavaScript: `boundary` is `createBoundary(React).Boundary` from
`verso-cast/boundary`, and `components` looks up the host's registry, whose
entries `hostComponent?` can check. There is no way to mount a host component
outside the boundary. -/
structure HostComponents where
  boundary : FunctionComponent Props
  components : String → Option (FunctionComponent Props)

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
