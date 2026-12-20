/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
import VersoCast.Manual.Preview.Timing
meta import VersoCast.Manual.Preview.Timing

open VersoCast.Manual.Preview

private meta def sample : Timing :=
  { version := 18, bytes := 1250, server := #[⟨"snapshot", "Snapshot", 3⟩]
    notified? := some 1, requested := 11, received := 16, decoded := 20 }
private meta def measured := sample.record 26 {}
#guard (measured.measurement?.map (·.phases.map (·.nanos))) == some #[10, 3, 2, 4, 6]
#guard measured.history.map (·.total) == #[25]
#guard measured.details == #[("payload", "1.3 kB")]
#guard (recordFailure (recordFailure measured "invalid") "failed").details ==
  #[("payload", "1.3 kB"), ("last update", "failed")]
#guard (sample.record 19 measured).notes.size == 1
#guard (({ sample with requested := 15 } : Timing).record 26 {}).history.map (·.total) == #[3]
#guard (({ sample with server := #[] } : Timing).record 19 measured).history.size == 1
#guard (({ sample with notified? := none } : Timing).record 26 {}).history.map (·.label) == #["Initial preview · v18"]
#guard (({ sample with notified? := none } : Timing).record 26 measured).history.back?.map (·.label) == some "Refresh · v18"
#guard (List.range 35 |>.foldl (fun r i => ({ sample with version := i } : Timing).record 26 r) {}).history.size == 30
