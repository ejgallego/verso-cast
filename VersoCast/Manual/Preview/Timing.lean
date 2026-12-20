/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Debug.Types

public section
namespace VersoCast.Manual.Preview
open Debug

/-- Browser readings share a monotonic clock, converted to nanoseconds once.
Server phases are durations on the server's own clock. -/
structure Timing where
  version : Nat
  bytes : Nat
  server : Array Phase
  notified? : Option Nat
  requested : Nat
  received : Nat
  decoded : Nat

private def kilobytes (bytes : Nat) : String :=
  let tenths := (bytes + 50) / 100
  s!"{tenths / 10}.{tenths % 10} kB"

/-- Only a successful, displayed page contributes a sample. A failed refresh
keeps the previous measurement and history. -/
def recordFailure (report : Report) (kind : String) : Report :=
  let details := report.details.filter (·.1 != "last update")
  { report with details := details.push ("last update", kind) }

/-- Partition the span up to React's layout phase. When the readings cannot
agree, keep only the phases for which the server supplied durations. -/
def Timing.record (t : Timing) (committed : Nat) (report : Report) : Report := Id.run do
  let edited := t.notified?.isSome
  let start := t.notified?.getD t.requested
  let title := if edited then "Last edit" else if report.measurement?.isNone then "Initial preview" else "Refresh"
  let label := s!"{title} · v{t.version}"
  let serverTotal := t.server.foldl (fun n p => n + p.nanos) 0
  let ordered := start ≤ t.requested && t.requested + serverTotal ≤ t.received &&
    t.received ≤ t.decoded && t.decoded ≤ committed
  let measurement : Measurement := if ordered then
    let before := if edited then #[{ key := "lean", label := "Lean", nanos := t.requested - start : Phase }] else #[]
    let phases := before ++ t.server ++ #[
      ⟨"transport", "Transfer", t.received - t.requested - serverTotal⟩,
      ⟨"decode", "Decode", t.decoded - t.received⟩,
      ⟨"render", "Render", committed - t.decoded⟩]
    { label, phases, total? := some (committed - start)
      span := if edited then "edit → commit" else "request → commit"
      about := if edited then
        "From the edit notification to the React commit that shows the page. Lean includes checking the file and reporting progress up to the page request. Keystroke-to-notification and paint are excluded."
      else "From the page request to the React commit that shows the page. Earlier elaboration and paint are excluded." }
  else
    { label, phases := t.server, span := "server only"
      about := "Only the phases measured by the server are included. Browser timings were inconsistent." }
  let history := if measurement.phases.isEmpty then report.history else
    let samples := report.history.push { label, total := measurement.total }
    samples.extract (samples.size - 30) samples.size
  return { measurement? := some measurement, history
           details := #[("payload", kilobytes t.bytes)]
           notes := if ordered then #[] else #["Browser timings were inconsistent. Only server phases are shown."] }

end VersoCast.Manual.Preview
