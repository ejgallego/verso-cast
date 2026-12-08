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

/-- One update. No phases means timing was unavailable for it. -/
structure Sample where
  label : String
  phases : Array Phase := #[]
  deriving Lean.ToJson, Lean.FromJson, Inhabited

def Sample.total (sample : Sample) : Nat :=
  sample.phases.foldl (· + ·.nanos) 0

/-- What the panel displays: recent samples, newest first, plus context. -/
structure Report where
  samples : Array Sample := #[]
  /-- Short facts about the latest update, such as its payload size. -/
  details : Array (String × String) := #[]
  /-- Caveats, such as phases not measured by this host. -/
  notes : Array String := #[]
  deriving Lean.ToJson, Lean.FromJson, Inhabited

/-- How many updates the panel keeps. -/
def historyLength : Nat := 6

/-- Record a new update, keeping the most recent `historyLength`. -/
def Report.push (report : Report) (sample : Sample) : Report :=
  { report with samples := (#[sample] ++ report.samples).extract 0 historyLength }

/-- Milliseconds with one decimal, e.g. `12.3 ms`. -/
def formatMs (nanos : Nat) : String :=
  let tenths := (nanos + 50000) / 100000
  s!"{tenths / 10}.{tenths % 10} ms"

/-- Selectable scales, in milliseconds per tick. A fixed scale keeps bars from
different updates comparable: doubling a duration doubles its width. -/
def scales : Array Nat := #[1, 10, 100, 1000]

/-- Width of one tick, in CSS pixels. -/
def tickPixels : Nat := 40

/-- The automatic scale: the finest one on which every displayed update fits in
ten ticks. It changes only when the slowest displayed update crosses a step. -/
def autoScale (samples : Array Sample) : Nat :=
  let slowest := samples.foldl (fun acc sample => max acc sample.total) 0
  (scales.find? fun tick => slowest ≤ tick * 10 * 1000000).getD 1000

/-- A bar width in CSS pixels, with two decimals. -/
def widthCss (tickMs nanos : Nat) : String :=
  let hundredths := nanos * tickPixels * 100 / (tickMs * 1000000)
  let fraction := hundredths % 100
  s!"{hundredths / 100}.{if fraction < 10 then "0" else ""}{fraction}px"

/-- Phase colours, distinguishable in light and dark themes. -/
def palette : Array String := #[
  "light-dark(#0969da, #4493f8)", "light-dark(#bf8700, #d29922)",
  "light-dark(#1a7f37, #3fb950)", "light-dark(#8250df, #a371f7)",
  "light-dark(#cf222e, #f85149)", "light-dark(#57606a, #9198a1)"]

def colorAt (index : Nat) : String :=
  palette.getD (index % palette.size) "light-dark(#57606a, #9198a1)"

end VersoCast.Debug
