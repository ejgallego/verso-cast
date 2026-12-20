/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Debug.Types

public section
namespace VersoCast.Manual.Preview
open Debug

/-- Browser readings share a monotonic clock, converted to nanoseconds once.
They can exceed JavaScript's safe integer range in long-lived webviews.
Server phases are durations on the server's own clock. -/
structure Timing where
  version : Nat
  bytes : Nat
  server : Array Phase
  notified? : Option Nat
  requested? : Option Nat
  received? : Option Nat
  decoded? : Option Nat

private def kilobytes (bytes : Nat) : String :=
  let tenths := (bytes + 50) / 100
  s!"{tenths / 10}.{tenths % 10} kB"

/-- Only a successful, displayed page contributes a sample. A failed refresh
keeps the previous measurement and history. -/
def recordFailure (report : Report) (kind : String) : Report :=
  let details := report.details.filter (·.1 != "last update")
  { report with details := details.push ("last update", kind) }

private def Timing.browserMeasurement? (t : Timing) (committed? : Option Nat)
    (label : String) : Option Measurement := do
  let requested ← t.requested?
  let received ← t.received?
  let decoded ← t.decoded?
  let committed ← committed?
  let edited := t.notified?.isSome
  let start := t.notified?.getD requested
  let serverTotal := t.server.foldl (fun n p => n + p.nanos) 0
  guard (start ≤ requested && requested + serverTotal ≤ received &&
    received ≤ decoded && decoded ≤ committed)
  let before := if edited then #[{ key := "lean", label := "Lean", nanos := requested - start : Phase }] else #[]
  let phases := before ++ t.server ++ #[
    ⟨"transport", "Transfer", received - requested - serverTotal⟩,
    ⟨"decode", "Decode", decoded - received⟩,
    ⟨"render", "Render", committed - decoded⟩]
  return { label, phases, total? := some (committed - start)
           span := if edited then "edit → commit" else "request → commit"
           about := if edited then
             "From the edit notification to the React commit that shows the page. Lean includes checking the file and reporting progress up to the page request. Keystroke-to-notification and paint are excluded."
           else "From the page request to the React commit that shows the page. Earlier elaboration and paint are excluded." }

/-- Fall back to server phases if browser readings are missing or out of order. -/
def Timing.record (t : Timing) (committed? : Option Nat) (report : Report) : Report := Id.run do
  let edited := t.notified?.isSome
  let title := if edited then "Last edit" else if report.measurement?.isNone then "Initial preview" else "Refresh"
  let label := s!"{title} · v{t.version}"
  let browser? := t.browserMeasurement? committed? label
  let measurement := browser?.getD {
    label, phases := t.server, span := "server only"
    about := "Only the phases measured by the server are included." }
  let history := if measurement.phases.isEmpty then report.history else
    let samples := report.history.push { label, total := measurement.total }
    samples.extract (samples.size - 30) samples.size
  return { measurement? := some measurement, history
           details := #[("payload", kilobytes t.bytes)]
           notes := if browser?.isSome then #[] else #["Browser timings were missing or inconsistent. Only server phases are shown."] }

end VersoCast.Manual.Preview
