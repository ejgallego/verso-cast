/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
public import VersoCast.Manual.Preview.Client
public import VersoCast.Manual.Preview.Policy
public import Vir.ProofWidgets.Jsx

/-! Default preview controls. The shell supplies editor actions and handles DOM
scrolling. Presentation state belongs to this mounted page generation. -/
public section
namespace VersoCast.Manual.Preview.Panel
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

structure Info where
  status : Status
  current : Bool
  hasErrors : Bool

/-- During a refresh the editor's cursor addresses the incoming version.
Adjust state during render so an abandoned render cannot move the old outline. -/
private def useCursor (lineKey charKey : Js.String) (position : Js.Any)
    (current : Bool) : ReactM (Js.Nullable Js.Object) := do
  js#let (held, setHeld) ← Hooks.useState (α := Js.Nullable Js.Object) (← Js.Nullable.null (α := Js.Object))
  if !current || (← missing position) then return held
  let line ← Js.Object.get position lineKey
  let character ← Js.Object.get position charKey
  if (← natField? line).isNone || (← natField? character).isNone then return held
  if let some previous := Js.Nullable.toOption held then
    if (← Js.strictEqual (← Js.Object.get previous lineKey) line) &&
       (← Js.strictEqual (← Js.Object.get previous charKey) character) then return held
  let point ← Js.Object.empty
  (Js.Object.Key.ofJs lineKey).set point line
  (Js.Object.Key.ofJs charKey).set point character
  let next := Js.Nullable.ofJs point
  Js.Function.callVoid setHeld (SetStateAction.ofValue next)
  return next

private def toggle (style : Js.Object) (label : Js.String) (checked : Js Bool)
    (set : StateSetter (Js Bool)) (title : Js.String) : ReactM Node := do
  let change ← Js.Function.ofLeanVoid fun (event : SyntheticEvent) => Browser.DomM.toRuntime do
    let target ← ReactM.run (SyntheticEvent.currentTarget event)
    let some input ← target.as? Browser.HTMLInputElement | return
    Js.Function.callVoid set (SetStateAction.ofValue (← JsValue.ofBool (← input.getChecked)))
  jsx%{<label style={style} title={title}>
    <input type="checkbox" checked={checked} onChange={change}/>{label}
  </label>}

/-- A stable React component per runtime. Render the controls even when there
is no snapshot, so retry and the user's preferences survive a failed load. -/
def create : RuntimeM (FunctionComponent (Props.WithData Info)) := do
  let controlsStyle ← js%{ "display" := js#"flex", "flexWrap" := js#"wrap",
    "alignItems" := js#"center", "gap" := js#".25em 1em" }
  let statusStyle ← js%{ "margin" := js#"0", "minWidth" := js#"0", "height" := js#"1.4em",
    "lineHeight" := js#"1.4em", "whiteSpace" := js#"nowrap", "overflow" := js#"hidden",
    "textOverflow" := js#"ellipsis" }
  let toggleStyle ← js%{ "whiteSpace" := js#"nowrap" }
  let empty ← js#""
  let failed ← js#"Lean could not finish checking this file."
  let loading ← js#"Loading page…"
  let waiting ← js#"Waiting for a page…"
  let errors ← js#"Page has Lean errors"
  let statusText (info : Info) (canRetry : Bool) : RuntimeM Js.String := do
    if canRetry then return failed
    match info.status with
    | .loading => return loading
    | .error text => text.toJs
    | .idle => return waiting
    | .ready =>
      if !info.current then return waiting
      return if info.hasErrors then errors else empty
  let retryLabel ← js#"Retry"
  let debugLabel ← js#" Debug"
  let followLabel ← js#" Follow cursor"
  let changesLabel ← js#" Highlight changes"
  let debugTitle ← js#"Timing of the whole checked page, decoded from the raw document without website traversal"
  let hostKey ← js#"host"
  let frameKey ← js#"frame"
  let retryKey ← js#"retry"
  let functionType ← js#"function"
  let retryLabelKey ← js#"retryLabel"
  let errorTitleKey ← js#"pageErrorTitle"
  let positionKey ← js#"position"
  let lineKey ← js#"line"
  let charKey ← js#"character"
  let debugKey ← Js.Object.Key.fromString "debug"
  let cursorKey ← Js.Object.Key.fromString "cursor"
  let changesKey ← Js.Object.Key.fromString "highlightChanges"
  let errorsKey ← Js.Object.Key.fromString "pageHasErrors"
  let yes ← JsValue.ofBool true
  let no ← JsValue.ofBool false
  FunctionComponent.ofLean fun props => do
    let info : Info ← LeanRef.fromJSL (← Props.WithData.data props)
    let host ← Js.Object.get props hostKey
    let retry ← Js.Object.get host retryKey
    -- Conditional React props can pass false when there is no action.
    let canRetry ← Js.String.equal (← Js.typeof retry) functionType
    js#let (debug, setDebug) ← Hooks.useState (α := Js Bool) no
    js#let (follow, setFollow) ← Hooks.useState (α := Js Bool) yes
    js#let (changes, setChanges) ← Hooks.useState (α := Js Bool) no
    let held ← useCursor lineKey charKey (← Js.Object.get host positionKey) info.current
    let cursor ← if ← JsValue.toBool follow then pure held else Js.Nullable.null
    let showDebug ← JsValue.toBool debug
    let label (key fallback : Js.String) : RuntimeM Js.String := do
      return (← Js.cast? (target := Js.String) (← Js.Object.get host key)).getD fallback
    let button ← if canRetry then do
        let text ← label retryLabelKey retryLabel
        jsx%{<button type="button" onClick={retry}>{text}</button>}
      else Node.text empty
    let highlight ← if showDebug then
        toggle toggleStyle changesLabel changes setChanges empty
      else Node.text empty
    let controls ← jsx%{<div style={controlsStyle}>
      {button}
      {toggle toggleStyle debugLabel debug setDebug debugTitle}
      {toggle toggleStyle followLabel follow setFollow empty}
      {highlight}
    </div>}
    let message ← statusText info canRetry
    let title ← if info.hasErrors then label errorTitleKey errors else pure message
    let status ← jsx%{<p role="status" title={title} style={statusStyle}>{message}</p>}
    let frame : FunctionComponent Props := JsHandleView.unsafeCast (← Js.Object.get props frameKey)
    let input ← Js.Object.empty
    (Js.Object.Key.ofJs hostKey).set input host
    debugKey.set input debug
    cursorKey.set input cursor
    changesKey.set input (if showDebug then changes else no)
    errorsKey.set input (if info.hasErrors then yes else no)
    Node.functionComponent frame input (← js#[controls, status])

end VersoCast.Manual.Preview.Panel
