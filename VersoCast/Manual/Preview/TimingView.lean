/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
public import VersoCast.Manual.Preview.Timing
public import VersoCast.Manual.Preview.Client
import VersoCast.Debug
import Vir.UI.React

/-! Browser timing for the preview. The server and pure timing tests only
need Preview.Timing. The report never holds a page, selection or RPC session. -/

public section
namespace VersoCast.Manual.Preview.TimingView
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

inductive Update where
  | success (timing : Timing)
  | failure (kind : String)

abbrev Clock := Js.Function0 (Js.UndefinedOr (Js Float))

def readClock (clock : Clock) : RuntimeM (Option Nat) := do
  natField? (Js.erase (← Js.Function.call0 clock))

def serverPhases (reply : Js.Object) : RuntimeM (Array Debug.Phase) := do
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

/-- Always mounted, including while Debug is off. Recording a commit rerenders
only this component. React can replay layout effects on reveal. -/
def create : RuntimeM (FunctionComponent Props) := do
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

end VersoCast.Manual.Preview.TimingView
