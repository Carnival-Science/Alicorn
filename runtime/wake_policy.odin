package alicorn

// Wake_Update_Policy decides what a host does after an application-owned
// `on_wake` callback returns. The Runtime cannot observe arbitrary Odin memory,
// so an application that adopts a worker result in `on_wake` has always had to
// call `invalidate_root` itself; forgetting left a stale screen with no
// diagnostic (issue #304, authoring audit finding 6).
//
//   Explicit         the host does nothing. A description happens only when the
//                    callback (or the Runtime) invalidated one. This is the
//                    zero value, so every low-level host (`host.Application`,
//                    `Hosted_Runtime_Config`) keeps its existing contract.
//   Invalidate_Root  after the callback returns, the host invalidates the root
//                    once if nothing invalidated already. `ui.run`,
//                    `ui/webgpu.run` and `testui.open` select this by default.
//
// Only the application wake callback is covered: external waker events, and
// accessibility/semantic requests the host hands to `on_wake`.
// `on_scheduled_wake`, `on_tick`, `on_drag`, `on_scroll`, `on_dialog` and the
// other application callbacks keep their explicit invalidation contract, and
// the presentation-only deadlines (caret blink, tooltip, notice, retained
// motion, drag autoscroll, renderer recovery) never reach application code at
// all. See docs/research/issue-304-wake-invalidation.md for the measurements
// behind that boundary.
Wake_Update_Policy :: enum {
	Explicit,
	Invalidate_Root,
}

// application_wake_settle applies the policy once after a delivered
// application wake callback. It returns true when it requested a description.
//
// It never overrides an invalidation the callback already made: a root or
// region invalidation sets `rt.invalidated`, and one description serves every
// wake delivered before the host's next build, so a burst of wakes delivered in
// one turn costs one description. Delivery itself is bounded separately: the
// native and hosted wakers keep at most one wake queued per window, so requests
// made while one is queued share its `on_wake` call. Wakes delivered in
// different turns, with a build between them, each get a description. Hosts
// reach this through application_wake_deliver, inside the wake's cause scope,
// so the resulting description keeps the Async_Wake attribution.
application_wake_settle :: proc(rt: ^Runtime, policy: Wake_Update_Policy) -> bool {
	if rt == nil { return false }
	rt.stats.application_wake_callbacks += 1
	if policy != .Invalidate_Root || rt.invalidated { return false }
	rt.stats.wake_root_invalidations += 1
	invalidate_root(rt, "application wake callback returned")
	return true
}

// application_wake_deliver is the one way a host runs an application `on_wake`
// callback (issue #309): it opens an Async_Wake cause, marks every semantic
// request queued so far as delivered, calls the application, and applies the
// Wake_Update_Policy before the cause closes. Call it on the owner thread. A
// host that tracks a queued worker wake clears that flag first, so a request
// made while the callback runs posts a new wake instead of being lost.
//
// It returns the cause the callback ran under, for host diagnostics.
application_wake_deliver :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_wake: proc(state: rawptr, rt: ^Runtime),
	policy: Wake_Update_Policy,
) -> Cause_Context {
	if rt == nil || on_wake == nil { return {} }
	scope := cause_begin(rt, .Async_Wake, "application wake event")
	defer cause_end(rt, scope)
	rt.semantic_request_delivered_sequence = rt.semantic_request_sequence
	on_wake(state, rt)
	_ = application_wake_settle(rt, policy)
	return scope.cause
}

// semantic_requests_undelivered reports whether an application-owned semantic
// request was queued since the last on_wake delivery and is still pending. A
// host delivers on_wake when it is true. Requests the callback saw but chose not
// to pop stay queued without causing repeated callbacks.
semantic_requests_undelivered :: proc(rt: ^Runtime) -> bool {
	if rt == nil { return false }
	return len(rt.semantic_requests) > rt.semantic_request_read_index &&
		rt.semantic_request_sequence != rt.semantic_request_delivered_sequence
}
