/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module

/-! Decisions for a single preview request. No React or editor dependencies. -/
public section
namespace VersoCast.Manual.Preview

/-- Why the host issued a fresh selection. -/
inductive Trigger where
  | progress
  | resume
  | retry

/-- Only an edit establishes the exact version. Progress and committed
replies can establish a lower bound. A pending edit need not have a timestamp. -/
structure Request where
  expectedVersion? : Option Nat := none
  trigger : Trigger := .progress
  pendingEdit : Bool := false

/-- The lower bound can advance on a display commit during this selection. -/
def Request.accepts (request : Request) (minimum : Option Nat) (version : Nat) : Bool :=
  request.expectedVersion?.all (· == version) && minimum.all (· ≤ version)

inductive Status where
  | idle
  | loading
  | ready
  | error (message : String)

/-- A reconnect can race the worker finishing an edit. In that case even an
in-flight request may need replacing. A retry never schedules another retry. -/
def Request.retryOnIdle (request : Request) (status : Status) : Bool :=
  match request.trigger, status with
  | .retry, _ => false
  | _, .error _ => true
  | .resume, .loading => request.pendingEdit
  | _, _ => false

end VersoCast.Manual.Preview
