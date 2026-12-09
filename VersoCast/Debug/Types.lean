/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean.Data.Json

/-!
# Debug timing data types

Pure, VIR-free data types and scaling helpers for `VersoCast.Debug.Panel`,
so native server modules (such as `VersoCast.Manual.Preview.Server`) can
produce timing phases without importing browser or React bindings.
-/

public section

namespace VersoCast.Debug

/-- One measured phase of an update. `key` is stable and machine-readable. -/
structure Phase where
  key : String
  label : String
  nanos : Nat
  deriving Lean.ToJson, Lean.FromJson, Inhabited

/-- One completed update, from where the host started timing it (an edit
notification, or a request) to where it stopped (typically the React commit). -/
structure Measurement where
  /-- What was measured, e.g. `Last edit · v14`. -/
  label : String
  /-- The span the total covers, e.g. `Edit → content committed`. -/
  span : String := ""
  /-- Consecutive phases. No phases means timing was unavailable. -/
  phases : Array Phase := #[]
  /-- The span measured on its own clock; the phases' sum when absent. -/
  total? : Option Nat := none
  /-- What the span covers and leaves out, shown on hover. -/
  about : String := ""
  deriving Lean.ToJson, Lean.FromJson, Inhabited

def Measurement.total (measurement : Measurement) : Nat :=
  measurement.total?.getD (measurement.phases.foldl (· + ·.nanos) 0)

/-- An earlier update's total, for the trend strip. -/
structure Sample where
  /-- What was measured, e.g. `Last edit · v14`. -/
  label : String
  total : Nat
  deriving Lean.ToJson, Lean.FromJson, Inhabited

/-- What the panel displays: the last completed update, plus context. -/
structure Report where
  measurement? : Option Measurement := none
  /-- Short facts, such as the update's payload size: values beside the total,
  keys on hover. -/
  details : Array (String × String) := #[]
  /-- Warnings about the measurement, always shown. Explanations belong in
  `Measurement.about`. -/
  notes : Array String := #[]
  /-- Recent updates, oldest first, including the last one. -/
  history : Array Sample := #[]
  deriving Lean.ToJson, Lean.FromJson, Inhabited

/-- The median, minimum and maximum totals, when there are any. -/
def trendStats (history : Array Sample) : Option (Nat × Nat × Nat) := do
  let sorted := (history.map (·.total)).qsort (· < ·)
  let lowest ← sorted[0]?
  let highest ← sorted.back?
  let median ← sorted[sorted.size / 2]?
  return (median, lowest, highest)

/-- Milliseconds with one decimal, e.g. `12.3 ms`; seconds with two from 1 s. -/
def formatMs (nanos : Nat) : String :=
  if nanos ≥ 1000000000 then
    let hundredths := (nanos + 5000000) / 10000000
    let fraction := hundredths % 100
    s!"{hundredths / 100}.{if fraction < 10 then "0" else ""}{fraction} s"
  else
    let tenths := (nanos + 50000) / 100000
    s!"{tenths / 10}.{tenths % 10} ms"

/-- Fixed scales, in milliseconds per tick. A fixed scale keeps successive
updates comparable: doubling a duration doubles its width. -/
def scales : Array Nat := #[1, 10, 100, 1000]

/-- Width of one tick on a fixed scale, in CSS pixels. -/
def tickPixels : Nat := 40

/-- The automatic range: the smallest 1–2–5 step at least `total`, from 0.1 ms.
Ten ticks span it, and the bar fills 40–100% of the width. -/
def autoRange (total : Nat) : Nat := Id.run do
  let mut unit := 100000
  for _ in [:20] do
    for factor in #[1, 2, 5] do
      if total ≤ factor * unit then return factor * unit
    unit := unit * 10
  return max total unit

/-- A share of `range` as a CSS percentage, with two decimals. -/
def percentCss (range nanos : Nat) : String :=
  let hundredths := if range == 0 then 0 else nanos * 10000 / range
  let fraction := hundredths % 100
  s!"{hundredths / 100}.{if fraction < 10 then "0" else ""}{fraction}%"

/-- A width on a fixed scale in CSS pixels, with two decimals. -/
def widthCss (tickMs nanos : Nat) : String :=
  let hundredths := nanos * tickPixels * 100 / (tickMs * 1000000)
  let fraction := hundredths % 100
  s!"{hundredths / 100}.{if fraction < 10 then "0" else ""}{fraction}px"

/-- Phase colours, distinguishable in light and dark themes. -/
def palette : Array String := #[
  "light-dark(#0969da, #4493f8)", "light-dark(#bf8700, #d29922)",
  "light-dark(#1a7f37, #3fb950)", "light-dark(#8250df, #a371f7)",
  "light-dark(#cf222e, #f85149)", "light-dark(#57606a, #9198a1)",
  "light-dark(#1b7c83, #39c5cf)", "light-dark(#bc4c00, #f0883e)", "light-dark(#bf3989, #db61a2)"]

def colorAt (index : Nat) : String :=
  palette.getD (index % palette.size) "light-dark(#57606a, #9198a1)"

end VersoCast.Debug
