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

private def Info.message (info : Info) (retry : Bool) : String :=
  if retry then "Lean could not finish checking this file." else
  match info.status with
  | .loading => "Loading page…"
  | .error text => text
  | .idle => "Waiting for a page…"
  | .ready => if info.hasErrors then "Page has Lean errors" else ""

/-- During a refresh the editor's cursor addresses the incoming version.
Adjust state during render so an abandoned render cannot move the old outline. -/
private def useCursor (position : Js.Any) (current : Bool) : ReactM (Js.Nullable Js.Object) := do
  js#let (held, setHeld) ← Hooks.useState (α := Js.Nullable Js.Object) (← Js.Nullable.null (α := Js.Object))
  if !current || (← missing position) then return held
  let lineKey ← js#"line"
  let charKey ← js#"character"
  let line ← Js.Object.get position lineKey
  let character ← Js.Object.get position charKey
  if (← natField? line).isNone || (← natField? character).isNone then return held
  if let some previous := Js.Nullable.toOption held then
    if (← Js.strictEqual (← Js.Object.get previous lineKey) line) &&
       (← Js.strictEqual (← Js.Object.get previous charKey) character) then return held
  let next := Js.Nullable.ofJs (← js%{ "line" := line, "character" := character })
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
  let debugTitle ← js#"Timing of the whole checked page, decoded from the raw document without website traversal"
  let yes ← JsValue.ofBool true
  let no ← JsValue.ofBool false
  FunctionComponent.ofLean fun props => do
    let info : Info ← LeanRef.fromJSL (← Props.WithData.data props)
    let host ← Js.Object.get props (← js#"host")
    let retry ← Js.Object.get host (← js#"retry")
    let canRetry := !(← missing retry)
    js#let (debug, setDebug) ← Hooks.useState (α := Js Bool) no
    js#let (follow, setFollow) ← Hooks.useState (α := Js Bool) yes
    js#let (changes, setChanges) ← Hooks.useState (α := Js Bool) no
    let held ← useCursor (← Js.Object.get host (← js#"position")) info.current
    let cursor ← if ← JsValue.toBool follow then pure held else Js.Nullable.null
    let showDebug ← JsValue.toBool debug
    let label (key fallback : Js.String) : RuntimeM Js.String := do
      return (← Js.cast? (target := Js.String) (← Js.Object.get host key)).getD fallback
    let button ← if canRetry then do
        let text ← label (← js#"retryLabel") (← js#"Retry")
        jsx%{<button type="button" onClick={retry}>{text}</button>}
      else Node.text (← js#"")
    let highlight ← if showDebug then
        toggle toggleStyle (← js#" Highlight changes") changes setChanges (← js#"")
      else Node.text (← js#"")
    let controls ← jsx%{<div style={controlsStyle}>
      {button}
      {toggle toggleStyle (← js#" Debug") debug setDebug debugTitle}
      {toggle toggleStyle (← js#" Follow cursor") follow setFollow (← js#"")}
      {highlight}
    </div>}
    let message ← (info.message canRetry).toJs
    let title ← if info.hasErrors then label (← js#"pageErrorTitle") message else pure message
    let status ← jsx%{<p role="status" title={title} style={statusStyle}>{message}</p>}
    let frame : FunctionComponent Props := JsHandleView.unsafeCast (← Js.Object.get props (← js#"frame"))
    let input ← js%{ "host" := host, "debug" := debug, "cursor" := cursor,
      "highlightChanges" := (if showDebug then changes else no),
      "pageHasErrors" := (← JsValue.ofBool info.hasErrors) }
    Node.functionComponent frame input (← js#[controls, status])

end VersoCast.Manual.Preview.Panel
