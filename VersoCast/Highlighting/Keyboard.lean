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

/-- The wrapper that owns the token list runs this hook. Opening, closing or
moving a hover only renders its child, so VIR need not revisit every token. -/
def useNavigation : ReactM ElementRef := do
  let ref ← Hooks.useRef (← Js.Nullable.null (α := Browser.Element))
  Hooks.useRovingFocus ref (← js#":scope > [data-verso-token-index]")
  let setup ← Js.Function.ofLean0 <| Browser.DomM.toRuntime do
    let done ← Js.UndefinedOr.undefined (α := Js.Function0 Unit)
    let some code := Js.Nullable.toOption (← Ref.get ref) | return done
    -- VIR marks eligible tokens with tabindex, leaving interactive ancestors alone.
    let actions ← code.querySelectorAll (← js#":scope > [data-verso-token-action], :scope > [role=button]")
    for token in ← Js.NodeList.toLeanArray actions do
      if ← token.matchesSelector (← js#"[data-verso-token-action][tabindex]") then
        token.setAttribute (← js#"role") (← js#"button")
      else token.removeAttribute (← js#"role")
    return done
  Hooks.useEffect setup (← Js.UndefinedOr.undefined)
  return ref

private def flag (event : Browser.Event) (key : Js.String) : RuntimeM Bool := do
  let some value ← Js.cast? (target := Js Bool) (← Js.Object.get event key) | return false
  JsValue.toBool value

/-- Cover a Tab before VIR's passive dismissal listener starts and a blur
to the browser chrome (no focusin). Selecting popup text may instead move
focus to a surrounding dialog or the page. -/
def leaving (event : SyntheticEvent) : Browser.DomM Bool := do
  let some code ← (← ReactM.run (SyntheticEvent.currentTarget event)).asElement | return true
  if let some next := Js.Nullable.toOption
      (← Browser.Element.fromAnyNullable (← Js.Object.get event (← js#"relatedTarget"))) then
    if ← Browser.DOMNode.contains code next then return false
    unless ← Browser.DOMNode.contains next code do return true
  return (Js.Nullable.toOption (← code.querySelector (← js#":scope > [data-verso-hover-popover]:hover"))).isNone

def hasFocus (ref : ElementRef) : Browser.DomM Bool := do
  let some element := Js.Nullable.toOption (← Ref.get ref) | return false
  element.matchesSelector (← js#":focus-within")

/-- Keep browser shortcuts and keys in embedded controls with their owners. -/
def handle (event : SyntheticEvent) (action? : Option (RuntimeM Unit))
    (inspect dismiss : RuntimeM Unit) : Browser.DomM Unit := do
  -- React's synthetic keyboard event does not expose isComposing.
  let native ← ReactM.run (SyntheticEvent.nativeEvent event)
  if (← flag native (← js#"defaultPrevented")) || (← flag native (← js#"isComposing")) then return
  if (← flag native (← js#"altKey")) || (← flag native (← js#"metaKey")) ||
      (← flag native (← js#"ctrlKey")) || (← flag native (← js#"shiftKey")) then return
  let some raw ← Js.cast? (target := Js.String) (← Js.Object.get event (← js#"key")) | return
  let key ← JsValue.toString raw
  -- The document effect may still be pending immediately after Tab.
  if key == "Escape" then return ← dismiss
  unless key == "Enter" || key == " " do return
  ReactM.run do
    SyntheticEvent.preventDefault event
    SyntheticEvent.stopPropagation event
  unless ← flag native (← js#"repeat") do
    if let some action := action? then action else inspect

/-- Link the focused token to its actual rendered description, including
host content. Only the keyboard popup needs an ID. -/
def useDescription (ref : ElementRef) (index : Nat) (enabled : Bool) : ReactM Unit := do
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

end VersoCast.Highlighting.Keyboard
