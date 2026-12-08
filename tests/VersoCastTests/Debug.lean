/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Debug
meta import Vir.Attributes

public section
namespace VersoCastTests.Debug
open Lean.Vir Lean.Vir.React VersoCast.Debug

private def ms (value : Nat) : Nat := value * 1000000

/-- Newest first: two measured updates and one without timing. -/
def report : Report :=
  let phases (wait check : Nat) : Array Phase := #[
    { key := "snapshot-wait", label := "Elaboration", nanos := ms wait },
    { key := "checked-wait", label := "Kernel check", nanos := ms check },
    { key := "evaluate", label := "Evaluate", nanos := 1200000 },
    { key := "encode", label := "Encode", nanos := 800000 }]
  let notes := #["Browser phases need a monotonic clock in the VIR runtime."]
  let start : Report := { details := #[("payload", "12.0 kB")], notes }
  start |>.push { label := "initial" } |>.push { label := "edit 1", phases := phases 40 3 }
    |>.push { label := "edit 2", phases := phases 120 3 }

/-- The panel with the fixed report, for SSR and Chromium. -/
@[vir_export] def View : RuntimeM (FunctionComponent Props) := do
  let panel ← Panel
  FunctionComponent.ofLean fun _ => do
    Node.functionComponent panel (← Props.WithData.make (← LeanRef.toJSL report)) (← Js.Array.empty)

/-- History keeps the newest `historyLength` updates. -/
@[vir_export] def historyLabels (count : Nat) : Array String :=
  ((List.range count).foldl (fun report index => report.push { label := s!"u{index}" }) ({} : Report)).samples.map (·.label)

@[vir_export] def autoScaleFor (totalsMs : Array Nat) : Nat :=
  autoScale (totalsMs.map fun total => { label := "", phases := #[{ key := "k", label := "", nanos := ms total }] })

@[vir_export] def width (tickMs nanos : Nat) : String := widthCss tickMs nanos
@[vir_export] def format (nanos : Nat) : String := formatMs nanos

end VersoCastTests.Debug
