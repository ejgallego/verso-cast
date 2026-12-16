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
    let tokens ← Js.NodeList.toLeanArray actions
    if tokens.isEmpty then return done
    let eligible ← js#"[data-verso-token-action][tabindex]"
    let role ← js#"role"
    let button ← js#"button"
    for token in tokens do
      if ← token.matchesSelector eligible then token.setAttribute role button
      else token.removeAttribute role
    return done
  Hooks.useEffect setup (← Js.UndefinedOr.undefined)
  return ref

/-- Leaving the document produces no focusin for VIR to observe. Selecting
popup text can also blur the token without focusing another element. -/
def lostFocus (event : SyntheticEvent) (popup : ElementRef) : Browser.DomM Bool := do
  let native ← ReactM.run (SyntheticEvent.nativeEvent event)
  if let some focus ← Browser.FocusEvent.fromEvent native then
    if let some target := Js.Nullable.toOption (← focus.getRelatedTarget) then
      if (← target.asElement).isSome then return false
  let some surface := Js.Nullable.toOption (← Ref.get popup) | return true
  return !(← surface.matchesSelector (← js#":active"))

def hasFocus (ref : ElementRef) : Browser.DomM Bool := do
  let some element := Js.Nullable.toOption (← Ref.get ref) | return false
  element.matchesSelector (← js#":focus-within")

/-- Prepare one keyboard handler per highlighter. React normalizes the key,
while composition and modifiers belong to the native event. -/
def createActivation : RuntimeM (SyntheticEvent → Option (RuntimeM Unit) →
    RuntimeM Unit → Browser.DomM Unit) := do
  let key ← js#"key"
  let enter ← js#"Enter"
  let space ← js#" "
  let blocked := #[← js#"defaultPrevented", ← js#"isComposing", ← js#"altKey",
                   ← js#"metaKey", ← js#"ctrlKey", ← js#"shiftKey"]
  let repeating ← js#"repeat"
  let yes ← JsValue.ofBool true
  return fun event action? inspect => do
    let value ← Js.Object.get event key
    unless (← Js.strictEqual value enter) || (← Js.strictEqual value space) do return
    let native ← ReactM.run (SyntheticEvent.nativeEvent event)
    for flag in blocked do
      if ← Js.strictEqual (← Js.Object.get native flag) yes then return
    ReactM.run do
      SyntheticEvent.preventDefault event
      SyntheticEvent.stopPropagation event
    -- Repeats are claimed to prevent scrolling, but never activate twice.
    unless ← Js.strictEqual (← Js.Object.get native repeating) yes do
      if let some action := action? then action else inspect

/-- Standalone activation, for a handler outside a highlighter. Each call
converts the key names again. Call `createActivation` once instead when one
handler serves many events, as a highlighter does. -/
def activate (event : SyntheticEvent) (action? : Option (RuntimeM Unit))
    (inspect : RuntimeM Unit) : Browser.DomM Unit := do
  let handler ← createActivation
  handler event action? inspect

/-- Link the focused token to its actual rendered description, including
host content. Only the keyboard popup needs an ID. -/
def useDescription (anchor ref : ElementRef) (enabled : Bool) : ReactM Unit := do
  let reactId ← Hooks.useId
  let id ← js#!"verso-hover-{reactId}"
  let setup ← Js.Function.ofLean0 <| Browser.DomM.toRuntime do
    let done ← Js.UndefinedOr.undefined (α := Js.Function0 Unit)
    unless enabled do return done
    let some popup := Js.Nullable.toOption (← Ref.get ref) | return done
    let some token := Js.Nullable.toOption (← Ref.get anchor) | return done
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
