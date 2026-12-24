/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
import VersoCast.Manual.Preview.Policy
meta import VersoCast.Manual.Preview.Policy

open VersoCast.Manual.Preview

private meta def initial : Request := {}
private meta def edit : Request := { expectedVersion? := some 18, pendingEdit := true }
private meta def resume : Request := { edit with trigger := .resume }
private meta def retry : Request := { edit with trigger := .retry }

-- Until a version is known, even zero can be the first valid reply.
#guard initial.accepts none 0
#guard !initial.accepts (some 18) 17
#guard initial.accepts (some 18) 19
#guard resume.accepts (some 18) 18
#guard !resume.accepts none 17
#guard !resume.accepts (some 18) 19
#guard !resume.accepts (some 19) 18

-- A pending edit can outlive its runtime, even without a timestamp.
#guard !edit.retryOnIdle .loading
#guard resume.retryOnIdle .loading
#guard !{ resume with pendingEdit := false }.retryOnIdle .loading
#guard !resume.retryOnIdle .ready
#guard initial.retryOnIdle (.error "stale")
#guard !retry.retryOnIdle (.error "stale")
#guard !retry.retryOnIdle .loading
