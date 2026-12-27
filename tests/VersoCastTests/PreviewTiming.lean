/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
import VersoCast.Manual.Preview.Timing
meta import VersoCast.Manual.Preview.Timing

open VersoCast.Manual.Preview

private meta def sample : Timing :=
  { version := 18, server := #[⟨"snapshot", "Snapshot", 3⟩]
    notified? := some 1, requested? := some 11, received? := some 16, decoded? := some 20 }
private meta def measured := sample.record (some 26) {}
#guard (measured.measurement?.map (·.phases.map (·.nanos))) == some #[10, 3, 2, 4, 6]
#guard measured.history.map (·.total) == #[25]
#guard measured.details.isEmpty
#guard (recordFailure (recordFailure measured "invalid") "failed").details ==
  #[("last update", "failed")]
#guard (sample.record (some 26) (recordFailure measured "failed")).details.isEmpty
#guard (sample.record (some 19) measured).notes.size == 1
private meta def serverOnly (t : Timing) (committed? : Option Nat := some 26) : Bool :=
  let report := t.record committed? measured
  report.measurement?.map (·.span) == some "server only" &&
    report.history.map (·.total) == #[25, 3]
#guard serverOnly { sample with requested? := some 15 }
#guard serverOnly { sample with requested? := none }
#guard serverOnly { sample with received? := none }
#guard serverOnly { sample with decoded? := none }
#guard serverOnly sample none
#guard (({ sample with server := #[] } : Timing).record (some 19) measured).history.size == 1
#guard (({ sample with notified? := none } : Timing).record (some 26) {}).history.map (·.label) == #["Initial preview · v18"]
#guard (({ sample with notified? := none } : Timing).record (some 26) measured).history.back?.map (·.label) == some "Refresh · v18"
#guard (List.range 35 |>.foldl (fun r i => ({ sample with version := i } : Timing).record (some 26) r) {}).history.size == 30
