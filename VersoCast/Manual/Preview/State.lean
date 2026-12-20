/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual.Preview.Client
public import VersoCast.Manual.Preview.Timing
public import VersoCast.Debug

public section
namespace VersoCast.Manual.Preview
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private inductive Update where
  | success (timing : Timing)
  | failure (kind : String)

/-- Stable handle to a decoded page and its original selection. Never retain
the raw RPC envelope or put a new session next to a previous snapshot. -/
private structure Loaded where
  uri : String
  version : Nat
  props : Js.Object

private structure State where
  attempt : Js.Object
  latest : Option Loaded := none
  previous : Option Loaded := none
  error : Option String := none
  update : Option (JSL Update) := none

private def State.accept (old : State) (attempt : Js.Object) (page : Loaded)
    (update : JSL Update) : State :=
  let previous := match old.latest with
    | some prior =>
      if prior.uri != page.uri then none
      else if prior.version == page.version then old.previous
      else some prior
    | none => none
  { attempt, latest := some page, previous, update := some update }

private abbrev Clock := Js.Function0 (Js.UndefinedOr (Js Float))

private def readClock (clock : Clock) : RuntimeM (Option Nat) := do
  natField? (Js.erase (← Js.Function.call0 clock))

private def serverPhases (reply : Js.Object) : RuntimeM (Array Debug.Phase) := do
  let raw ← Js.Object.get reply (← js#"timing")
  unless ← Js.Array.isArray raw do return #[]
  let entries : Js.Array Js.Any := JsHandleView.unsafeCast raw
  let mut phases := #[]
  for i in [:(← Js.Array.length entries).toUInt64.toNat] do
    let item ← Js.Array.get entries i.toFloat
    if ← missing item then continue
    let some key ← Js.cast? (target := Js.String) (← Js.Object.get item (← js#"key")) | continue
    let some label ← Js.cast? (target := Js.String) (← Js.Object.get item (← js#"label")) | continue
    let some nanos ← natField? (← Js.Object.get item (← js#"nanos")) | continue
    phases := phases.push ⟨← JsValue.toString key, ← JsValue.toString label, nanos⟩
  return phases

private def rejection (error : Js.Any) : RuntimeM String := do
  unless ← missing error do
    let code ← Js.Object.get error (← js#"code")
    if ← Js.strictEqual code (← JsValue.ofFloat (-32602)) then
      if let some message ← Js.cast? (target := Js.String) (← Js.Object.get error (← js#"message")) then
        let text := (← JsValue.toString message).trimAscii.toString
        unless text.isEmpty do return text
  return "Could not load this page. Showing the last successful preview, if any."

/-- The host supplies a live version check and an insertion-phase commitment
check. Only the former is valid during render. -/
private def eligible (attempt : Js.Object) (version : Js.Any) : RuntimeM Bool := do
  let check : Js.Function1 Js.Any (Js Bool) :=
    JsHandleView.unsafeCast (← Js.Object.get attempt (← js#"eligible"))
  JsValue.toBool (← Js.Function.call check version)

private def prepare (decode : Decoder) (method : Js.String) (attempt : Js.Object)
    (clock : Clock) (setter : StateSetter (JSL State)) : RuntimeM Setup := do
  let selection ← Js.Object.get attempt (← js#"selection")
  if ← missing selection then
    return ← Js.Function.ofLean0 (Js.UndefinedOr.undefined (α := Js.Function0 Unit))
  let session : Infoview.RpcSession := JsHandleView.unsafeCast (← Js.Object.get selection (← js#"session"))
  let signal : Browser.AbortSignal := JsHandleView.unsafeCast (← Js.Object.get selection (← js#"signal"))
  let uri ← Js.Object.get selection (← js#"uri")
  let expected ← Js.Object.get selection (← js#"expectedVersion")
  let params ← Js.Object.empty
  unless ← missing expected do Js.Object.set params (← js#"expectedVersion") expected
  let live : Js.Function0 (Js Bool) := JsHandleView.unsafeCast (← Js.Object.get attempt (← js#"current"))
  let current : RuntimeM Bool := do JsValue.toBool (← Js.Function.call0 live)
  let publish (version : Option Js.Any) (change : State → State) : RuntimeM Unit := do
    let valid : RuntimeM Bool := do
      unless ← current do return false
      if let some v := version then return ← eligible attempt v
      return true
    unless ← valid do return
    -- A replacement can commit while the update is waiting in React.
    let update ← Js.Function.ofLean fun previous => do
      unless ← valid do return previous
      LeanRef.toJSL (change (← LeanRef.fromJSL previous))
    Js.Function.callVoid setter (SetStateAction.ofUpdater update)
  let fail (kind message : String) : RuntimeM Unit := do
    let update ← LeanRef.toJSL (Update.failure kind)
    publish none fun old => { old with attempt, error := some message, update := some update }
  let receive (reply : Js.Object) : RuntimeM Unit := do
    unless ← current do return
    let received? ← readClock clock
    let result ← decode session signal reply fun file version => do
      return (← Js.strictEqual uri file) && (← eligible attempt version) && (← current)
    let decoded? ← readClock clock
    unless ← current do return
    match result with
    | .error message => fail "invalid" s!"Invalid manual preview: {message}"
    | .ok (snapshot, bytes) =>
      -- The selection's minimum can advance while decoding. Use the version
      -- from the validated snapshot, never read a foreign getter twice.
      let page := snapshot.page
      let version := Js.erase (← JsValue.ofFloat page.version.toFloat)
      unless ← eligible attempt version do return
      let timing : Timing := {
        version := page.version, bytes, server := ← serverPhases reply
        notified? := ← natField? (← Js.Object.get attempt (← js#"notified"))
        requested? := ← natField? (← Js.Object.get attempt (← js#"requested"))
        received?, decoded? }
      let update ← LeanRef.toJSL (Update.success timing)
      let props ← js%{ "value" := (← LeanRef.toJSL snapshot), "selection" := selection,
        "version" := version, "hasErrors" := (← JsValue.ofBool page.hasErrors) }
      let loaded : Loaded := ⟨page.uri, page.version, props⟩
      publish (some version) fun old => old.accept attempt loaded update
  let setup ← prepareRequest method session signal (Js.erase params) receive
    (fun error => do if ← current then fail "failed" (← rejection error))
    (some (fail "failed" "Could not process the preview response."))
  let start : Js.Function2 Setup (Js.Function0 Unit) Setup :=
    JsHandleView.unsafeCast (← Js.Object.get attempt (← js#"start"))
  Js.Function.call2 start setup (← Js.Function.ofLean0Void (fail "failed" "Could not start the preview request"))

/-- Always mounted, including while Debug is off. Recording a commit rerenders
only this component. React can replay layout effects on reveal. -/
private def createTiming : RuntimeM (FunctionComponent Props) := do
  let panel ← Debug.Panel
  let init ← Js.Function.ofLean0 (LeanRef.toJSL ({} : Debug.Report))
  FunctionComponent.ofLean fun props => do
    js#let (report, setReport) ← Hooks.useState init
    let last ← Hooks.useRef (← Js.Nullable.null (α := JSL Update))
    let raw ← Js.Object.get props (← js#"update")
    let effect ← Js.Function.ofLean0 do
      let done ← Js.UndefinedOr.undefined (α := Js.Function0 Unit)
      if (← missing raw) || (← Js.strictEqual raw (← Ref.get last)) then return done
      let clock : Clock := JsHandleView.unsafeCast (← Js.Object.get props (← js#"clock"))
      let committed? ← readClock clock
      let update : JSL Update := JsHandleView.unsafeCast raw
      Ref.set last (Js.Nullable.ofJs update)
      let previous : Debug.Report ← LeanRef.fromJSL report
      let next := match ← LeanRef.fromJSL update with
        | .success timing => timing.record committed? previous
        | .failure kind => recordFailure previous kind
      Js.Function.callVoid setReport (SetStateAction.ofValue (← LeanRef.toJSL next))
      return done
    Hooks.useBrowserLayoutEffect effect (Js.UndefinedOr.ofJs (← js#[raw]))
    let visible : Js Bool := JsHandleView.unsafeCast (← Js.Object.get props (← js#"visible"))
    unless ← JsValue.toBool visible do return ← Node.text (← js#"")
    let node ← Node.functionComponent panel (← Props.WithData.make report) (← Js.Array.empty)
    jsx%{<div data-cast-debug="true">{pure node}</div>}

/-- One component type per bridge. Replacing the runtime unmounts the old
component, so its Lean refs can never be read by the new runtime. -/
def createPage (decode : Decoder) (view : FunctionComponent (Props.WithData Snapshot)) :
    RuntimeM (FunctionComponent Props) := do
  let method ← documentMethod
  let timing ← createTiming
  let init ← Js.Function.ofLean0 do LeanRef.toJSL ({ attempt := ← Js.Object.empty } : State)
  FunctionComponent.ofLean fun props => do
    let attempt : Js.Object := JsHandleView.unsafeCast (← Js.Object.get props (← js#"attempt"))
    let clock : Clock := JsHandleView.unsafeCast (← Js.Object.get props (← js#"clock"))
    js#let (saved, setter) ← Hooks.useState init
    let state : State ← LeanRef.fromJSL saved
    let deps ← js#[Js.erase attempt]
    let setup ← Hooks.useMemo (← Js.Function.ofLean0 (prepare decode method attempt clock setter)) deps
    Hooks.useEffect setup (Js.UndefinedOr.ofJs deps)
    let idle ← missing (← Js.Object.get attempt (← js#"selection"))
    let same ← Js.strictEqual attempt state.attempt
    let kind := if idle then "idle" else if !same then "loading" else
      if state.error.isSome then "error" else "ready"
    let mut current := false
    if kind == "ready" then
      if let some page := state.latest then
        current ← eligible attempt (← Js.Object.get page.props (← js#"version"))
    let status ← js%{ "kind" := (← kind.toJs) }
    if kind == "error" then Js.Object.set status (← js#"message") (← (state.error.getD "").toJs)
    let update := if current || kind == "error" then state.update else none
    let result ← js%{ "view" := view, "lastGood" := (← Js.Nullable.ofOption (state.latest.map (·.props))),
      "previousGood" := (← Js.Nullable.ofOption (state.previous.map (·.props))),
      "status" := status, "matchesSelection" := (← JsValue.ofBool current),
      "timing" := timing, "update" := (← Js.Nullable.ofOption update) }
    let display : FunctionComponent Props := JsHandleView.unsafeCast (← Js.Object.get props (← js#"display"))
    let input ← js%{ "host" := (← Js.Object.get props (← js#"host")), "state" := result }
    Node.functionComponent display input (← Js.Array.empty)

end VersoCast.Manual.Preview
