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
// accessibility/semantic requests the hosted runtime hands to `on_wake`.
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
// one turn costs one description. This coalesces description work, not wake
// delivery: N wake requests can still be N delivered events and N `on_wake`
// calls (the native host posts one SDL event per request; the hosted waker
// coalesces requests only while one is still queued), and wakes delivered in
// different turns, with a build between them, each get a description. The
// native host and TestUI call this inside the wake's cause scope, so the
// resulting description keeps the Async_Wake attribution; the hosted runtime
// opens no such cause (see the #304 research record).
application_wake_settle :: proc(rt: ^Runtime, policy: Wake_Update_Policy) -> bool {
	if rt == nil { return false }
	rt.stats.application_wake_callbacks += 1
	if policy != .Invalidate_Root || rt.invalidated { return false }
	rt.stats.wake_root_invalidations += 1
	invalidate_root(rt, "application wake callback returned")
	return true
}
