/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Vir.React

/-! Delegated keyboard navigation for live highlighted code. -/
public section
namespace VersoCast.Highlighting.Keyboard
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

abbrev ElementRef := Ref (Js.Nullable Browser.Element)

private def tokenAt (code : Browser.Element) (index : Nat) : Browser.DomM (Option Browser.Element) := do
  let selector ← JsValue.ofString s!":scope > [data-verso-token-index=\"{index}\"]"
  return Js.Nullable.toOption (← code.querySelector selector)

/-- Give each live code sample one tab stop. Preserve the current stop across
edits when possible. A surrounding interactive element owns its own keyboard. -/
def useEntry (data : Js.Any) : ReactM ElementRef := do
  let ref ← Hooks.useRef (← Js.Nullable.null (α := Browser.Element))
  let setup ← Js.Function.ofLean0 <| Browser.DomM.toRuntime do
    let done ← Js.UndefinedOr.undefined (α := Js.Function0 Unit)
    let some code := Js.Nullable.toOption (← Ref.get ref) | return done
    let nested := (Js.Nullable.toOption (← code.closest
      (← js#"a[href], button, [contenteditable]:not([contenteditable=false])"))).isSome
    -- Action semantics belong to live samples. Reconcile reused spans on edits.
    let actions ← code.querySelectorAll (← js#":scope > [data-verso-token-action], :scope > [role=button]")
    for token in ← Js.NodeList.toLeanArray actions do
      if !nested && (← token.matchesSelector (← js#"[data-verso-token-action]")) then
        token.setAttribute (← js#"role") (← js#"button")
      else token.removeAttribute (← js#"role")
    let current ← code.querySelector (← js#":scope > [data-verso-token-index][tabindex='0']")
    if nested then
      if let some token := Js.Nullable.toOption current then token.removeAttribute (← js#"tabindex")
      return done
    if (Js.Nullable.toOption current).isNone then
      if let some first ← tokenAt code 0 then
        first.setAttribute (← js#"tabindex") (← js#"0")
    return done
  Hooks.useEffect setup (Js.UndefinedOr.ofJs (← js#[data]))
  return ref

private def flag (event : SyntheticEvent) (key : Js.String) : RuntimeM Bool := do
  let some value ← Js.cast? (target := Js Bool) (← Js.Object.get event key) | return false
  JsValue.toBool value

/-- Ignore events bubbling from another code sample inside a host hover. -/
def ownToken? (event : SyntheticEvent) : Browser.DomM (Option Browser.Element) := do
  let some target ← (← ReactM.run (SyntheticEvent.target event)).asElement | return none
  let some parent := Js.Nullable.toOption (← target.getParentElement) | return none
  unless ← Js.strictEqual parent (← ReactM.run (SyntheticEvent.currentTarget event)) do return none
  unless ← target.matchesSelector (← js#"[tabindex='0']") do return none
  return some target

/-- Pressing on selectable popup text can move focus to an enclosing
dialog or to the page. Keep the popup until the pointer leaves in that
case, but still dismiss it when Tab reaches another control. -/
def leaving (event : SyntheticEvent) : Browser.DomM Bool := do
  let some code ← (← ReactM.run (SyntheticEvent.currentTarget event)).asElement | return true
  if let some next := Js.Nullable.toOption
      (← Browser.Element.fromAnyNullable (← Js.Object.get event (← js#"relatedTarget"))) then
    if ← Browser.DOMNode.contains code next then return false
    unless ← Browser.DOMNode.contains next code do return true
  return (Js.Nullable.toOption (← code.querySelector (← js#":scope > [data-verso-hover-popover]:hover"))).isNone

def hasFocus (ref : ElementRef) (popupOnly := false) : Browser.DomM Bool := do
  let some code := Js.Nullable.toOption (← Ref.get ref) | return false
  if popupOnly then
    return (Js.Nullable.toOption (← code.querySelector (← js#":scope > [data-verso-hover-popover]:focus-within"))).isSome
  code.matchesSelector (← js#":focus-within")

/-- Keep browser shortcuts and keys in embedded controls with their owners. -/
def handle (event : SyntheticEvent) (index count : Nat) (action? : Option (RuntimeM Unit))
    (inspect dismiss : RuntimeM Unit) : Browser.DomM Unit := do
  let some target ← ownToken? event | return
  if (← flag event (← js#"altKey")) || (← flag event (← js#"metaKey")) ||
      (← flag event (← js#"ctrlKey")) || (← flag event (← js#"shiftKey")) then return
  let some raw ← Js.cast? (target := Js.String) (← Js.Object.get event (← js#"key")) | return
  let key ← JsValue.toString raw
  -- The document effect may still be pending immediately after Tab.
  if key == "Escape" then return ← dismiss
  let consume := ReactM.run do
    SyntheticEvent.preventDefault event
    SyntheticEvent.stopPropagation event
  if key == "Enter" || key == " " then
    consume
    unless ← flag event (← js#"repeat") do
      if let some action := action? then action else inspect
    return
  let next ← match key with
    | "ArrowLeft" => pure (index - 1)
    | "ArrowRight" => pure (min (count - 1) (index + 1))
    | "Home" => pure 0
    | "End" => pure (count - 1)
    | _ => return
  consume
  if next == index then return
  let some code := Js.Nullable.toOption (← target.getParentElement) | return
  let some token ← tokenAt code next | return
  let some html ← Browser.HTMLElement.fromElement token | return
  let attr ← js#"tabindex"
  target.removeAttribute attr
  token.setAttribute attr (← js#"0")
  html.focus

/-- Escape also closes a pointer hover while focus remains elsewhere. Only
open hovers need a listener, and the editor still receives its Escape. -/
def useEscape (ref : ElementRef) (active : Bool) (dismiss : RuntimeM Unit) : ReactM Unit := do
  let setup ← Js.Function.ofLean0 <| Browser.DomM.toRuntime do
    unless active do return ← Js.UndefinedOr.undefined
    let doc ← Browser.Document.current
    let name ← js#"keydown"
    let listener ← Browser.EventListener.ofLean fun event => do
      if let some prevented ← Js.cast? (target := Js Bool) (← Js.Object.get event (← js#"defaultPrevented")) then
        if ← JsValue.toBool prevented then return
      let some key := Js.Nullable.toOption (← Browser.KeyboardEvent.fromEventNullable event) | return
      unless (← JsValue.toString (← key.getKey)) == "Escape" do return
      -- Removing a focused host control would send focus back to the page.
      -- Never move focus for a pointer hover over an unrelated editor.
      if let some code := Js.Nullable.toOption (← Ref.get ref) then
        if (← hasFocus ref true) && (← code.matchesSelector (← js#"[data-verso-keyboard]")) then
          -- The roving stop is current even before the description effect runs.
          let origin ← code.querySelector (← js#":scope > [data-verso-token-index][tabindex='0']")
          if let some token := Js.Nullable.toOption origin then
            if let some html ← Browser.HTMLElement.fromElement token then html.focus
      dismiss
    Browser.EventTarget.addEventListener doc.toEventTarget name listener
    let cleanup ← Js.Function.ofLean0Void <| Browser.DomM.toRuntime do
      Browser.EventTarget.removeEventListener doc.toEventTarget name listener
    return Js.UndefinedOr.ofJs cleanup
  Hooks.useEffect setup (Js.UndefinedOr.ofJs (← js#[Js.erase (← JsValue.ofBool active)]))

/-- Link the focused token to its actual rendered description, including
host content. Only the keyboard popup needs an ID. -/
def useDescription (index : Nat) (enabled : Bool) : ReactM ElementRef := do
  let ref ← Hooks.useRef (← Js.Nullable.null (α := Browser.Element))
  let id ← JsValue.ofString ("verso-hover-" ++ (← JsValue.toString (← Hooks.useId)))
  let setup ← Js.Function.ofLean0 <| Browser.DomM.toRuntime do
    let done ← Js.UndefinedOr.undefined (α := Js.Function0 Unit)
    unless enabled do return done
    let some popup := Js.Nullable.toOption (← Ref.get ref) | return done
    let some code := Js.Nullable.toOption (← popup.getParentElement) | return done
    let some token ← tokenAt code index | return done
    unless ← token.matchesSelector (← js#":focus") do return done
    let attr ← js#"aria-describedby"
    popup.setAttribute (← js#"id") id
    token.setAttribute attr id
    let cleanup ← Js.Function.ofLean0Void <| Browser.DomM.toRuntime do
      token.removeAttribute attr
      popup.removeAttribute (← js#"id")
    return Js.UndefinedOr.ofJs cleanup
  Hooks.useEffect setup (Js.UndefinedOr.ofJs (← js#[Js.erase (← JsValue.ofBool enabled)]))
  return ref

end VersoCast.Highlighting.Keyboard
