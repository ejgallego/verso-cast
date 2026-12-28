/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual.Preview.Client
public import VersoCast.Manual.Preview.Timing
public import VersoCast.Debug
import Vir.UI.React
import VersoCast.Manual.Preview.Panel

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
  hasErrors : Bool
  props : Js.Object

/-- Only this generation holds the RPC session and signal. -/
private structure Selection where
  source : Js.Any
  session : Infoview.RpcSession
  signal : Browser.AbortSignal
  uri : Js.String
  request : Request

/-- The memoized selection snapshot doubles as the request identity. -/
private abbrev Attempt := JSL (Option Selection)

private structure State where
  attempt : Attempt
  latest : Option Loaded := none
  previous : Option Loaded := none
  error : Option String := none
  update : Option (JSL Update) := none

private def State.accept (old : State) (attempt : Attempt) (page : Loaded)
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

private def readTrigger (cause : Js.Any) : RuntimeM Trigger := do
  if ← Js.strictEqual cause (← js#"resume") then return .resume
  if ← Js.strictEqual cause (← js#"retry") then return .retry
  return .progress

/-- Read one snapshot per attempt. Standalone Preview callers can also
supply a selection directly, without an editor owner. -/
private def Selection.read (source : Js.Any) : RuntimeM (Option Selection) := do
  if ← missing source then return none
  let signal : Browser.AbortSignal := JsHandleView.unsafeCast (← Js.Object.get source (← js#"signal"))
  if ← Browser.DomM.toRuntime (Browser.AbortSignal.aborted signal) then return none
  let some uri ← Js.cast? (target := Js.String) (← Js.Object.get source (← js#"uri")) | return none
  let document ← Js.Object.get source (← js#"document")
  let facts := if ← missing document then source else document
  let expected ← Js.Object.get facts (← js#"expectedVersion")
  let expectedVersion? ← natField? expected
  if expectedVersion?.isNone && !(← missing expected) then return none
  let trigger ← readTrigger (← Js.Object.get source (← js#"cause"))
  let pendingEdit ← Js.strictEqual (← Js.Object.get facts (← js#"pendingEdit")) (← JsValue.ofBool true)
  return some {
    source, uri, request := { expectedVersion?, trigger, pendingEdit }
    session := JsHandleView.unsafeCast (← Js.Object.get source (← js#"session"))
    signal }

/-- A display commit can raise the floor without changing the selection.
Read it live, including during render when the attempt has yet to commit. -/
private def Selection.eligible (s : Selection) (version : Nat) : RuntimeM Bool := do
  let raw ← Js.Object.get s.source (← js#"minVersion")
  let minimum ← natField? raw
  if minimum.isNone && !(← missing raw) then return false
  if ← Browser.DomM.toRuntime (Browser.AbortSignal.aborted s.signal) then return false
  return s.request.accepts minimum version

/-- A decoded response is only a candidate. React may process it during
a later render, after the host has retired the selection or raised its floor. -/
private structure Candidate where
  attempt : Attempt
  valid : RuntimeM Bool
  result : Except String Loaded
  update : JSL Update

private def State.applyCandidate (old : State) (candidate : Candidate) : State :=
  match candidate.result with
  | .ok page => old.accept candidate.attempt page candidate.update
  | .error message =>
    { old with attempt := candidate.attempt, error := some message, update := some candidate.update }

private abbrev Publish := ReducerDispatch (JSL State) (JSL Candidate)

private def publish (dispatch : Publish) (attempt : Attempt) (valid : RuntimeM Bool)
    (result : Except String Loaded) (measurement : Update) : RuntimeM Unit := do
  unless ← valid do return
  let candidate : Candidate := { attempt, valid, result, update := ← LeanRef.toJSL measurement }
  Js.Function.callVoid dispatch (← LeanRef.toJSL candidate)

private def failure (dispatch : Publish) (attempt : Attempt)
    (current : RuntimeM Bool) (kind message : String) : RuntimeM Unit :=
  publish dispatch attempt current (.error message) (.failure kind)

private def startRequest (decode : Decoder) (method : Js.String) (attempt : Attempt)
    (notified? : Option Nat) (clock : Clock) (dispatch : Publish) (selected : Selection)
    (signal : Browser.AbortSignal) (isCurrent : Browser.DomM Bool) : Browser.DomM Unit := do
  let current := isCurrent.toRuntime
  unless ← isCurrent do return
  let requested? ← readClock clock
  let params ← Js.Object.empty
  if let some expected := selected.request.expectedVersion? then
    Js.Object.set params (← js#"expectedVersion") (← JsValue.ofFloat expected.toFloat)
  let fail := failure dispatch attempt current
  let receive (reply : Js.Object) : RuntimeM Unit := do
    unless ← current do return
    let received? ← readClock clock
    let result ← decode selected.session selected.signal reply fun file version => do
      return (← Js.strictEqual selected.uri file) && (← selected.eligible version) && (← current)
    let decoded? ← readClock clock
    unless ← current do return
    match result with
    | .error message => fail "invalid" s!"Invalid manual preview: {message}"
    | .ok snapshot =>
      -- The selection's minimum can advance while decoding. Use the version
      -- from the validated snapshot, never read a foreign getter twice.
      let page := snapshot.page
      unless ← selected.eligible page.version do return
      let timing : Timing := {
        version := page.version, server := ← serverPhases reply
        notified?, requested?, received?, decoded? }
      let props ← js%{ "value" := (← LeanRef.toJSL snapshot), "selection" := selected.source,
        "version" := (← JsValue.ofFloat page.version.toFloat), "hasErrors" := (← JsValue.ofBool page.hasErrors) }
      let loaded : Loaded := ⟨page.uri, page.version, page.hasErrors, props⟩
      let valid := do return (← selected.eligible page.version) && (← current)
      publish dispatch attempt valid (.ok loaded) (.success timing)
  runRequest method selected.session signal (Js.erase params) receive
    (fun error => do if ← current then fail "failed" (← rejection error))
    (fail "failed" "Could not process the preview response.")

/-- Always mounted, including while Debug is off. Recording a commit rerenders
only this component. React can replay layout effects on reveal. -/
private def createTiming : RuntimeM (FunctionComponent Props) := do
  let panel ← Debug.Panel
  let init ← Js.Function.ofLean0 (LeanRef.toJSL ({} : Debug.Report))
  FunctionComponent.ofLean fun props => do
    js#let (report, setReport) ← Hooks.useState init
    let last ← Hooks.useRef (← Js.Nullable.null (α := JSL Update))
    let raw ← Js.Object.get props (← js#"update")
    UI.React.useBrowserLayoutEffect (deps := ← deps#[raw]) do
      if (← missing raw) || (← Js.strictEqual raw (← Ref.get last)) then return none
      let clock : Clock := JsHandleView.unsafeCast (← Js.Object.get props (← js#"clock"))
      let committed? ← readClock clock
      let update : JSL Update := JsHandleView.unsafeCast raw
      Ref.set last (Js.Nullable.ofJs update)
      let previous : Debug.Report ← LeanRef.fromJSL report
      let next := match ← LeanRef.fromJSL update with
        | .success timing => timing.record committed? previous
        | .failure kind => recordFailure previous kind
      Js.Function.callVoid setReport (SetStateAction.ofValue (← LeanRef.toJSL next))
      return none
    let visible : Js Bool := JsHandleView.unsafeCast (← Js.Object.get props (← js#"visible"))
    unless ← JsValue.toBool visible do return ← Node.text (← js#"")
    let node ← Node.functionComponent panel (← Props.WithData.make report) (← Js.Array.empty)
    jsx%{<div data-cast-debug="true">{pure node}</div>}

private def Status.toObject : Status → RuntimeM Js.Object
  | .idle => do js%{ "kind" := (← js#"idle") }
  | .loading => do js%{ "kind" := (← js#"loading") }
  | .ready => do js%{ "kind" := (← js#"ready") }
  | .error message => do js%{ "kind" := (← js#"error"), "message" := (← message.toJs) }

/-- A hidden page may receive a reply. Acknowledge its validated version only
when React commits the visible page, independently of the custom panel. -/
private def usePageCommit (owner : Js.Any) (selection : Option Selection)
    (version? : Option Nat) (status : Status) : ReactM Unit := do
  let source ← Js.Nullable.ofOption (selection.map (·.source))
  let version ← Js.Nullable.ofOption (← version?.mapM fun v => JsValue.ofFloat v.toFloat)
  let retry := selection.any (·.request.retryOnIdle status)
  UI.React.useBrowserLayoutEffect (deps := ← deps#[owner, source, version, (← JsValue.ofBool retry)]) do
    if ← missing owner then return none
    if version?.isSome then
      discard <| Js.Object.callMethod owner (← js#"commit") (← js#[Js.erase source, Js.erase version])
    else if retry then
      discard <| Js.Object.callMethod owner (← js#"retryOnIdle") (← js#[Js.erase source])
    return none

/-- One component type per bridge. Replacing the runtime unmounts the old
component, so its Lean refs can never be read by the new runtime. -/
def createPage (decode : Decoder) (view : FunctionComponent (Props.WithData Snapshot)) :
    RuntimeM (FunctionComponent Props) := do
  let method ← documentMethod
  let timing ← createTiming
  let panel ← Panel.create
  let initial ← LeanRef.toJSL ({ attempt := ← LeanRef.toJSL (none : Option Selection) } : State)
  FunctionComponent.ofLean fun props => do
    let source ← Js.Object.get props (← js#"selection")
    let clock : Clock := JsHandleView.unsafeCast (← Js.Object.get props (← js#"clock"))
    -- Returning to the same selection after a gap still starts a fresh request.
    let make ← Js.Function.ofLean0 do
      LeanRef.toJSL (← Selection.read source)
    let attempt : Attempt ← Hooks.useMemo make (← deps#[source])
    let selection ← LeanRef.fromJSL attempt
    -- A state updater can run eagerly on dispatch, before a synchronous edit
    -- overtakes the reply. Reconcile against the attempt of this render.
    let reduce ← Js.Function.ofLean2 fun (previous : JSL State) (raw : JSL Candidate) => do
      let action : Candidate ← LeanRef.fromJSL raw
      unless ← Js.strictEqual action.attempt attempt do return previous
      unless ← action.valid do return previous
      LeanRef.toJSL (State.applyCandidate (← LeanRef.fromJSL previous) action)
    js#let (saved, dispatch) ← Hooks.useReducer reduce initial
    let state : State ← LeanRef.fromJSL saved
    UI.React.useCommittedEffect (deps := ← deps#[attempt]) (signal := selection.map (·.signal))
      (onSetupError := some fun _ => do
        if let some selected := selection then
          let current : RuntimeM Bool := do
            return !(← Browser.DomM.toRuntime (Browser.AbortSignal.aborted selected.signal))
          failure dispatch attempt current "failed" "Could not start the preview request")
      fun signal isCurrent => do
        if let some selected := selection then
          -- Activity can restart the effect on the same selection after
          -- commit has consumed the edit. Read once per setup, never per render.
          let read : Js.Function1 Js.Any Js.Any :=
            JsHandleView.unsafeCast (← Js.Object.get props (← js#"readNotified"))
          let notified? ← natField? (← Js.Function.call read selected.source)
          startRequest decode method attempt notified? clock dispatch selected signal isCurrent
    let same ← Js.strictEqual attempt state.attempt
    let status : Status := match selection, same, state.error with
      | none, _, _ => .idle
      | _, false, _ => .loading
      | _, true, some message => .error message
      | _, true, none => .ready
    let current ← match status, selection, state.latest with
      | .ready, some selected, some page => selected.eligible page.version
      | _, _, _ => pure false
    usePageCommit (← Js.Object.get props (← js#"owner")) selection
      (if current then state.latest.map (·.version) else none) status
    let update := if current || status matches .error _ then state.update else none
    let info : Panel.Info := { status, current, hasErrors := current && state.latest.any (·.hasErrors) }
    let result ← js%{ "panel" := panel, "panelData" := (← LeanRef.toJSL info),
      "view" := view, "lastGood" := (← Js.Nullable.ofOption (state.latest.map (·.props))),
      "previousGood" := (← Js.Nullable.ofOption (state.previous.map (·.props))),
      "status" := (← status.toObject), "matchesSelection" := (← JsValue.ofBool current),
      "timing" := timing, "update" := (← Js.Nullable.ofOption update) }
    let render : Js.Function1 Js.Object Node :=
      JsHandleView.unsafeCast (← Js.Object.get props (← js#"renderPanel"))
    Js.Function.call render result

end VersoCast.Manual.Preview
