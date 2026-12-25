package alicorn

// Wake_Update_Policy decides what a host does after an application-owned
// `on_wake`, `on_scheduled_wake`, `on_dialog` or deferring `on_close_requested`
// callback returns. The Runtime cannot observe arbitrary Odin memory,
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
// One policy covers the callbacks an application receives outside input: worker
// wakes and the accessibility requests that share `on_wake`, due timers, dialog
// results, and a close request the application deferred. An allowed close is not
// described, because the window is going away. An application whose timer only
// moves a GPU surface or retained motion selects Explicit.
//
// `on_tick`, `on_drag`, `on_scroll` and pointer movement can run on every frame
// or input event, so they keep the explicit invalidation contract. The
// presentation-only deadlines (caret blink, tooltip, notice, retained motion,
// drag autoscroll, renderer recovery) never reach application code at all. See
// docs/research/issue-304-wake-invalidation.md and
// docs/research/correctness-by-default.md.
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
	if policy != .Invalidate_Root { return false }
	if rt.invalidated { application_change_note(rt); return false }
	rt.stats.wake_root_invalidations += 1
	invalidate_root(rt, "application wake callback returned")
	return true
}

// application_callback_settle is application_wake_settle for the other covered
// callbacks: it requests one description unless one is already pending, and
// returns true when it did. Two timers due in one turn, or a dialog result that
// meets a worker wake, therefore share a description.
application_callback_settle :: proc(rt: ^Runtime, policy: Wake_Update_Policy, reason: string) -> bool {
	if rt == nil || policy != .Invalidate_Root { return false }
	if rt.invalidated { application_change_note(rt); return false }
	invalidate_root(rt, reason)
	return true
}

// application_scheduled_wake_deliver runs `on_scheduled_wake` for one due
// deadline in its own cause and applies the policy. The host clears the deadline
// first, so the callback may arm the next one.
application_scheduled_wake_deliver :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_scheduled_wake: Application_Scheduled_Wake_Proc,
	class: Scheduled_Wake_Class,
	policy: Wake_Update_Policy,
) {
	if rt == nil || on_scheduled_wake == nil { return }
	scope := cause_begin(rt, .Scheduled_Wake, class == .Frequent ? "frequent scheduled work" : "opportunistic scheduled work")
	defer cause_end(rt, scope)
	on_scheduled_wake(state, rt, class)
	_ = application_callback_settle(rt, policy, "application scheduled wake callback returned")
}

// application_dialog_deliver runs `on_dialog` for one completed dialog and
// applies the policy. result stays borrowed for the callback.
application_dialog_deliver :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_dialog: Hosted_Dialog_Proc,
	result: ^File_Dialog_Result,
	policy: Wake_Update_Policy,
) {
	if rt == nil || on_dialog == nil { return }
	scope := cause_begin(rt, .Async_Wake, "file dialog completed")
	defer cause_end(rt, scope)
	on_dialog(state, rt, result)
	_ = application_callback_settle(rt, policy, "application dialog callback returned")
}

// application_close_request_deliver asks the application whether its window may
// close. Only Defer applies the policy: that window stays open and usually shows
// a save prompt. Allow, also the answer without a callback, requests nothing, so
// the host closes at once.
application_close_request_deliver :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_close_requested: Hosted_Close_Requested_Proc,
	policy: Wake_Update_Policy,
) -> Hosted_Close_Result {
	if rt == nil || on_close_requested == nil { return .Allow }
	scope := cause_begin(rt, .Host_Event, "window close requested")
	defer cause_end(rt, scope)
	result := on_close_requested(state, rt)
	if result == .Defer { _ = application_callback_settle(rt, policy, "application deferred a close request") }
	return result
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
	when WAKE_LOOP_DIAGNOSTIC_ENABLED { wake_loop_observe(rt, wake_loop_now_ns()) }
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
