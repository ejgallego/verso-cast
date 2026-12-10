/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Debug
meta import Vir.Attributes

public section
namespace VersoCastTests.Debug
open Lean.Vir Lean.Vir.React VersoCast.Debug

private def ms (value : Nat) : Nat := value * 1000000

/-- One edit: 130 ms of phases inside a 131 ms span measured on its own. -/
def report : Report where
  measurement? := some {
    label := "Last edit · v3", span := "edit → commit", total? := some (ms 131),
    about := "Keystroke-to-notification and paint are not measured.",
    phases := #[
      { key := "lean", label := "Lean", nanos := ms 120 },
      { key := "snapshot-wait", label := "Snapshot", nanos := 300000 },
      { key := "checked-wait", label := "Check", nanos := 200000 },
      { key := "evaluate", label := "Evaluate", nanos := 1200000 },
      { key := "encode", label := "Encode", nanos := 800000 },
      { key := "transport", label := "Transfer", nanos := ms 2 },
      { key := "decode", label := "Decode", nanos := ms 3 },
      { key := "render", label := "Render", nanos := 2500000 }] }
  details := #[("payload", "12.0 kB")]
  notes := #["Browser readings were inconsistent."]
  history := #[{ label := "Initial preview · v1", total := ms 50 },
    { label := "Last edit · v2", total := ms 200 }, { label := "Last edit · v3", total := ms 131 }]

private def mount (report : Report) : RuntimeM (FunctionComponent Props) := do
  let panel ← Panel
  FunctionComponent.ofLean fun _ => do
    Node.functionComponent panel (← Props.WithData.make (← LeanRef.toJSL report)) (← Js.Array.empty)

/-- The panel with the fixed report, for SSR and Chromium. -/
@[vir_export] def View : RuntimeM (FunctionComponent Props) := mount report
/-- Before any update completes. -/
@[vir_export] def EmptyView : RuntimeM (FunctionComponent Props) := mount {}
/-- The native props adapter used by JavaScript preview hosts. -/
@[vir_export] def JsonView : RuntimeM (FunctionComponent Props) := PanelFromJson
/-- An update whose timing was unavailable. -/
@[vir_export] def UnavailableView : RuntimeM (FunctionComponent Props) :=
  mount { measurement? := some { label := "Initial preview · v1" } }

@[vir_export] def autoRangeFor (totalNanos : Nat) : Nat := autoRange totalNanos
@[vir_export] def percent (range nanos : Nat) : String := percentCss range nanos
@[vir_export] def width (tickMs nanos : Nat) : String := widthCss tickMs nanos
@[vir_export] def format (nanos : Nat) : String := formatMs nanos

end VersoCastTests.Debug
