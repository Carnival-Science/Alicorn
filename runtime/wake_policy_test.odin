#+build !js

package alicorn

// Issue #304: the Wake_Update_Policy contract. An application wake adopts a
// worker result, and the host (not the application) requests the description.
// The fixtures here never call invalidate_root in on_wake unless the case is
// specifically about an explicit invalidation.

import "core:fmt"
import "core:sync"
import "core:testing"
import "core:thread"

Wake_Policy_App :: struct {
	renders, wakes, scheduled, posts: int,
	published, adopted: int,
	region_revision: u64,
	// What on_wake does after adopting.
	mode: Wake_Policy_Mode,
	text: Node_ID,
	field: Node_ID,
	regions_described: int,
	wake_thread: int,
	waker: Hosted_Waker,
	host: ^Hosted_Runtime,
	worker_notifies: int,
}

Wake_Policy_Mode :: enum {
	// Adopt only: the ordinary application this issue is about.
	Adopt_Only,
	// Adopt and invalidate the root, the pre-#304 contract.
	Invalidate_Root,
	// Adopt, bump the revision and invalidate only the changed region.
	Invalidate_Region,
}

wake_policy_render :: proc(data: rawptr, ui: ^UI, width, height: int, dpi: f32) {
	app := (^Wake_Policy_App)(data)
	app.renders += 1
	if container_begin(ui, .Root, label="wake-policy-root", key="wake-policy-root",
		style=layout_style(.Column, grow=1)) == 0 { return }
	app.text = text(ui, fmt.tprintf("Result: %d", app.adopted), key=key_string("wake-policy-result"))
	app.field = text_field(ui, "seed", key="wake-policy-field", style=layout_style(width=180, height=36))
	id, reused := region_begin(ui, "wake-policy-region", app.region_revision)
	if !reused { app.regions_described += 1 }
	region_end(ui, id, reused, 0)
	container_end(ui)
}

wake_policy_post :: proc(data: rawptr) -> bool {
	app := (^Wake_Policy_App)(data)
	app.posts += 1
	return true
}

wake_policy_init :: proc(data: rawptr, rt: ^Runtime) { _ = text_engine_load_default_fonts(rt) }

wake_policy_start :: proc(data: rawptr, waker: Hosted_Waker) {
	app := (^Wake_Policy_App)(data)
	app.waker, _ = hosted_waker_clone(waker)
}

wake_policy_wake :: proc(data: rawptr, rt: ^Runtime) {
	app := (^Wake_Policy_App)(data)
	app.wakes += 1
	app.wake_thread = sync.current_thread_id()
	if app.published == app.adopted { return }
	app.adopted = app.published
	switch app.mode {
	case .Adopt_Only:
	case .Invalidate_Root:
		invalidate_root(rt, "adopted worker result")
	case .Invalidate_Region:
		app.region_revision += 1
		invalidate_region(rt, "wake-policy-region", app.region_revision, "adopted worker result")
	}
}

wake_policy_scheduled :: proc(data: rawptr, rt: ^Runtime, class: Scheduled_Wake_Class) {
	app := (^Wake_Policy_App)(data)
	app.scheduled += 1
}

wake_policy_open :: proc(
	host: ^Hosted_Runtime,
	app: ^Wake_Policy_App,
	policy: Wake_Update_Policy,
	mode := Wake_Policy_Mode.Adopt_Only,
) -> Hosted_Runtime_Status {
	app.host = host
	app.mode = mode
	return hosted_runtime_init(host, Hosted_Runtime_Config{
		state=rawptr(app), logical_width=240, logical_height=240,
		pixel_width=240, pixel_height=240, dpi_scale=1,
		post_wake_data=rawptr(app), post_wake=wake_policy_post, render=wake_policy_render,
		on_initialize=wake_policy_init, on_start=wake_policy_start,
		on_wake=wake_policy_wake, on_scheduled_wake=wake_policy_scheduled,
		wake_update_policy=policy,
	})
}

// wake_policy_settle runs host steps until the surface reports no more work and
// acknowledges every frame, returning the next step's time.
wake_policy_settle :: proc(host: ^Hosted_Runtime, from_ns: u64) -> u64 {
	at := from_ns
	for _ in 0..<12 {
		step := hosted_runtime_step(host, at)
		if step.render_required { _ = hosted_runtime_frame_submission_succeeded(host) }
		at += 1
		if !step.has_more_work && !step.render_required && !step.description_built { break }
	}
	return at
}

wake_policy_visible_text :: proc(rt: ^Runtime, id: Node_ID) -> string {
	node, found := rt.nodes[id]
	if !found || node == nil { return "" }
	return node.text
}

@(test)
test_wake_settle_applies_policy_once_and_never_overrides_explicit_invalidation :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 120, 80})
	defer destroy_runtime(&rt)
	rt.invalidated = false

	testing.expect(t, !application_wake_settle(nil, .Invalidate_Root), "a nil Runtime is a safe no-op")
	testing.expect(t, !application_wake_settle(&rt, .Explicit) && !rt.invalidated &&
		rt.stats.application_wake_callbacks == 1 && rt.stats.wake_root_invalidations == 0,
		"Explicit counts the delivered callback and requests no description")

	testing.expect(t, application_wake_settle(&rt, .Invalidate_Root) && rt.invalidated &&
		rt.stats.wake_root_invalidations == 1 && rt.last_invalidation_reason == "application wake callback returned",
		"Invalidate_Root requests one root description after a callback that invalidated nothing")

	for _ in 0..<50 { _ = application_wake_settle(&rt, .Invalidate_Root) }
	testing.expect(t, rt.stats.application_wake_callbacks == 52 && rt.stats.wake_root_invalidations == 1,
		"a burst delivered before the next description is one root invalidation, not one per wake")

	// An explicit root invalidation made by the callback is kept, with its reason.
	rt.invalidated = false
	invalidate_root(&rt, "the app's own reason")
	before := rt.stats.wake_root_invalidations
	testing.expect(t, !application_wake_settle(&rt, .Invalidate_Root) &&
		rt.stats.wake_root_invalidations == before && rt.last_invalidation_reason == "the app's own reason",
		"an invalidation the callback already made is not repeated or relabelled")
}

@(test)
test_hosted_wake_default_describes_adopted_result_and_explicit_keeps_stale_screen :: proc(t: ^testing.T) {
	ordinary, legacy: Hosted_Runtime
	ordinary_app, legacy_app: Wake_Policy_App
	if wake_policy_open(&ordinary, &ordinary_app, .Invalidate_Root) != .Ok ||
	   wake_policy_open(&legacy, &legacy_app, .Explicit) != .Ok {
		testing.expect(t, false, "open failed"); return
	}
	defer hosted_waker_release(&ordinary_app.waker)
	defer hosted_waker_release(&legacy_app.waker)
	defer hosted_runtime_destroy(&ordinary)
	defer hosted_runtime_destroy(&legacy)
	ordinary_at := wake_policy_settle(&ordinary, 1)
	legacy_at := wake_policy_settle(&legacy, 1)
	ordinary_renders, legacy_renders := ordinary_app.renders, legacy_app.renders

	// A worker publishes a result and wakes the window. Neither app invalidates.
	ordinary_app.published, legacy_app.published = 7, 7
	testing.expect(t, hosted_waker_notify(ordinary_app.waker) && hosted_waker_notify(legacy_app.waker))
	_ = hosted_runtime_deliver_wake(&ordinary)
	_ = hosted_runtime_deliver_wake(&legacy)
	ordinary_step := hosted_runtime_step(&ordinary, ordinary_at)
	legacy_step := hosted_runtime_step(&legacy, legacy_at)
	ordinary_rt, _ := hosted_runtime_borrow(&ordinary)
	legacy_rt, _ := hosted_runtime_borrow(&legacy)

	testing.expect(t, ordinary_app.wakes == 1 && ordinary_step.description_built &&
		ordinary_app.renders == ordinary_renders+1 &&
		wake_policy_visible_text(ordinary_rt, ordinary_app.text) == "Result: 7",
		"the default policy describes the adopted result without an application invalidation")
	// Negative control: this is the stale output #304 describes.
	testing.expect(t, legacy_app.wakes == 1 && !legacy_step.description_built &&
		legacy_app.renders == legacy_renders &&
		wake_policy_visible_text(legacy_rt, legacy_app.text) == "Result: 0" && legacy_app.adopted == 7,
		"Explicit keeps the former behaviour: the result is adopted but the screen stays stale")
	testing.expect(t, ordinary_rt.stats.application_wake_callbacks == 1 && ordinary_rt.stats.wake_root_invalidations == 1 &&
		legacy_rt.stats.application_wake_callbacks == 1 && legacy_rt.stats.wake_root_invalidations == 0,
		"the counters attribute the invalidation to the policy")

	// Adopted once: a second delivery with nothing queued does not call the app again.
	_ = hosted_runtime_deliver_wake(&ordinary)
	testing.expect(t, ordinary_app.wakes == 1, "a delivered wake is consumed exactly once")
}

@(test)
test_hosted_wake_burst_is_one_callback_and_one_description :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Policy_App
	if wake_policy_open(&host, &app, .Invalidate_Root) != .Ok { testing.expect(t, false, "open failed"); return }
	defer hosted_waker_release(&app.waker)
	defer hosted_runtime_destroy(&host)
	at := wake_policy_settle(&host, 1)
	renders := app.renders
	app.published = 3
	for _ in 0..<100 { _ = hosted_waker_notify(app.waker) }
	testing.expect(t, app.posts == 1, "the waker coalesces a burst of notifications into one host event")
	_ = hosted_runtime_deliver_wake(&host)
	_ = hosted_runtime_deliver_wake(&host)
	step := hosted_runtime_step(&host, at)
	rt, _ := hosted_runtime_borrow(&host)
	testing.expect(t, app.wakes == 1 && step.description_passes == 1 && app.renders == renders+1 &&
		rt.stats.wake_root_invalidations == 1,
		"a coalesced burst is adopted once and described once")
	_ = wake_policy_settle(&host, at+1)

	// Wakes the host does deliver back to back before one step still share a description.
	app.published = 4
	_ = hosted_waker_notify(app.waker)
	_ = hosted_runtime_deliver_wake(&host)
	_ = hosted_waker_notify(app.waker)
	_ = hosted_runtime_deliver_wake(&host)
	renders = app.renders
	step = hosted_runtime_step(&host, at+100)
	testing.expect(t, app.wakes == 3 && step.description_passes == 1 && app.renders == renders+1 &&
		rt.stats.application_wake_callbacks == 3 && rt.stats.wake_root_invalidations == 2,
		"two wakes before one step cost two callbacks and a single description")
}

@(test)
test_hosted_wake_with_nothing_queued_does_no_work :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Policy_App
	if wake_policy_open(&host, &app, .Invalidate_Root) != .Ok { testing.expect(t, false, "open failed"); return }
	defer hosted_waker_release(&app.waker)
	defer hosted_runtime_destroy(&host)
	at := wake_policy_settle(&host, 1)
	renders := app.renders
	rt, _ := hosted_runtime_borrow(&host)
	before := rt.stats

	// A delivery with no posted wake and no semantic request is not an application
	// wake: the callback does not run, and no description is requested.
	testing.expect(t, hosted_runtime_deliver_wake(&host) == .Ok && hosted_runtime_deliver_semantic_requests(&host) == .Ok)
	step := hosted_runtime_step(&host, at)
	testing.expect(t, app.wakes == 0 && !step.description_built && app.renders == renders &&
		rt.stats.application_wake_callbacks == before.application_wake_callbacks &&
		rt.stats.wake_root_invalidations == before.wake_root_invalidations,
		"an undelivered wake performs no callback, no invalidation and no description")
}

@(test)
test_hosted_wake_keeps_explicit_region_invalidation_without_root_label :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Policy_App
	if wake_policy_open(&host, &app, .Invalidate_Root, .Invalidate_Region) != .Ok {
		testing.expect(t, false, "open failed"); return
	}
	defer hosted_waker_release(&app.waker)
	defer hosted_runtime_destroy(&host)
	at := wake_policy_settle(&host, 1)
	rt, _ := hosted_runtime_borrow(&host)
	described_before := app.regions_described
	skipped_before := rt.stats.regions_skipped
	app.published = 1
	_ = hosted_waker_notify(app.waker)
	_ = hosted_runtime_deliver_wake(&host)
	testing.expect(t, rt.stats.wake_root_invalidations == 0 && rt.invalidated,
		"a region invalidation made by on_wake is the explicit, narrower request: no root invalidation is added")
	testing.expect(t, len(rt.last_invalidation_reason) > 0 && rt.last_invalidation_reason[:6] == "region",
		"the retained invalidation reason is still the application's region reason")
	step := hosted_runtime_step(&host, at)
	testing.expect(t, step.description_built && app.regions_described == described_before+1,
		"the invalidated region is described again")
	_ = wake_policy_settle(&host, at+1)

	// A no-op wake on the same application costs a root description in which the
	// region is skipped: this is the cost of the default for region applications.
	app.published = app.adopted
	_ = hosted_waker_notify(app.waker)
	_ = hosted_runtime_deliver_wake(&host)
	described_before = app.regions_described
	skipped_before = rt.stats.regions_skipped
	step = hosted_runtime_step(&host, at+200)
	testing.expect(t, step.description_built && app.regions_described == described_before &&
		rt.stats.regions_skipped == skipped_before+1,
		"a no-op wake re-describes the root but the cached region is skipped")
}

Wake_Policy_Worker :: struct {
	app: ^Wake_Policy_App,
	done: bool,
}

wake_policy_worker :: proc(t: ^thread.Thread) {
	worker := cast(^Wake_Policy_Worker)t.data
	app := worker.app
	// The worker publishes through app-owned state and only requests a wake. It
	// may not run application callbacks or touch the Runtime.
	sync.atomic_store(&app.published, 11)
	_ = hosted_waker_notify(app.waker)
	app.worker_notifies += 1
	sync.atomic_store(&worker.done, true)
}

@(test)
test_hosted_wake_callback_runs_on_the_owner_thread_and_late_wakes_are_ignored :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Policy_App
	if wake_policy_open(&host, &app, .Invalidate_Root) != .Ok { testing.expect(t, false, "open failed"); return }
	defer hosted_waker_release(&app.waker)
	defer hosted_runtime_destroy(&host)
	at := wake_policy_settle(&host, 1)
	owner := sync.current_thread_id()

	worker_state := Wake_Policy_Worker{app=&app}
	worker := thread.create(wake_policy_worker)
	if worker == nil { testing.expect(t, false, "worker creation failed"); return }
	defer thread.destroy(worker)
	worker.data = rawptr(&worker_state)
	thread.start(worker)
	thread.join(worker)
	testing.expect(t, app.wakes == 0 && app.posts == 1,
		"the worker requested a host event; no application callback ran on the worker thread")
	_ = hosted_runtime_deliver_wake(&host)
	step := hosted_runtime_step(&host, at)
	rt, _ := hosted_runtime_borrow(&host)
	testing.expect(t, app.wakes == 1 && app.wake_thread == owner && step.description_built &&
		wake_policy_visible_text(rt, app.text) == "Result: 11",
		"on_wake ran once on the owner thread, adopted the result, and the host described it")

	// Shutdown: the wake gate closes before on_stop; a worker that wakes late
	// reaches no callback, requests no description and leaves no state behind.
	late_waker := app.waker
	testing.expect(t, hosted_runtime_destroy(&host) == .Ok)
	callbacks, renders := app.wakes, app.renders
	testing.expect(t, !hosted_waker_notify(late_waker) && hosted_runtime_deliver_wake(&host) == .Closed &&
		app.wakes == callbacks && app.renders == renders,
		"a late worker wake after shutdown is a no-op")
}

@(test)
test_hosted_presentation_only_deadlines_and_scheduled_wakes_describe_nothing :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Policy_App
	if wake_policy_open(&host, &app, .Invalidate_Root) != .Ok { testing.expect(t, false, "open failed"); return }
	defer hosted_waker_release(&app.waker)
	defer hosted_runtime_destroy(&host)
	at := wake_policy_settle(&host, 1)
	rt, _ := hosted_runtime_borrow(&host)

	// A focused text field arms the caret blink deadline: a presentation-only
	// internal deadline that must never reach application code.
	testing.expect(t, focus(rt, app.field), "the fixture's text field should take focus")
	_ = hosted_runtime_focus_changed(&host, true)
	at = wake_policy_settle(&host, at)
	renders := app.renders
	wakes := rt.stats.application_wake_callbacks
	described := rt.stats.descriptions_emitted
	now := at
	testing.expect(t, caret_blink_next_deadline(rt, now) != 0, "the focused field must have armed a caret deadline")
	presented := 0
	for _ in 0..<12 {
		step := hosted_runtime_step(&host, now)
		if step.render_required { _ = hosted_runtime_frame_submission_succeeded(&host); presented += 1 }
		testing.expect(t, !step.description_built, "a caret blink deadline presents without a description")
		if step.next_wake_ns == 0 { break }
		now = max(step.next_wake_ns, now+1)
	}
	testing.expect(t, presented > 0, "the caret deadline must actually have driven presentation work")
	testing.expect(t, app.renders == renders && app.wakes == 0 &&
		rt.stats.application_wake_callbacks == wakes && rt.stats.descriptions_emitted == described,
		"presentation-only deadlines emit zero application descriptions and zero wake callbacks")

	// on_scheduled_wake is not an application wake for the policy: the callback
	// runs, and the application keeps the explicit invalidation contract.
	_ = hosted_runtime_set_deadline(&host, now+1_000)
	step := hosted_runtime_step(&host, now+2_000)
	testing.expect(t, app.scheduled == 1 && !step.description_built && app.renders == renders &&
		rt.stats.application_wake_callbacks == wakes && rt.stats.wake_root_invalidations == 0,
		"a scheduled wake that does not invalidate leaves the description alone under the wake policy")

	// A settled window performs no work.
	settled := hosted_runtime_step(&host, now+3_000)
	testing.expect(t, !settled.description_built && !settled.has_more_work && app.renders == renders,
		"a settled window has no work and no description")
}

// wake_policy_queue_request queues one application-owned semantic request the
// way a platform adapter drain does: into the Runtime, without calling on_wake.
wake_policy_queue_request :: proc(rt: ^Runtime, app: ^Wake_Policy_App) -> bool {
	node, found := rt.nodes[app.field]
	if !found || node == nil { return false }
	return semantic_action_request(rt, node.semantic_id, .Set_Value, text_value="assistive value")
}

// Issue #309 (c): a worker wake and pending semantic requests that meet in one
// host turn share one on_wake call, whichever the host handles first. The three
// orders are the ones the hosts use: SDL3 WebGPU drains platform actions and
// then delivers the wake, the browser delivers an action from its DOM event
// before the scheduled step consumes the wake, and a plugin editor delivers the
// wake message before its step drains actions.
@(test)
test_hosted_worker_wake_and_semantic_requests_share_one_callback :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Policy_App
	if wake_policy_open(&host, &app, .Invalidate_Root) != .Ok { testing.expect(t, false, "open failed"); return }
	defer hosted_waker_release(&app.waker)
	defer hosted_runtime_destroy(&host)
	_ = wake_policy_settle(&host, 1)
	rt, _ := hosted_runtime_borrow(&host)

	// SDL3 WebGPU.
	testing.expect(t, hosted_waker_notify(app.waker) && wake_policy_queue_request(rt, &app))
	_ = hosted_runtime_deliver_wake(&host)
	_ = hosted_runtime_deliver_semantic_requests(&host)
	testing.expect_value(t, app.wakes, 1)

	// Browser: the DOM event's delivery also consumes the queued worker wake.
	testing.expect(t, hosted_waker_notify(app.waker))
	handled, status := hosted_runtime_accessibility_action(&host, rt.nodes[app.field].semantic_id, .Set_Value, text_value="b")
	testing.expect(t, handled && status == .Ok)
	testing.expect_value(t, app.wakes, 2)
	_ = hosted_runtime_deliver_wake(&host)
	testing.expect_value(t, app.wakes, 2)

	// Plugin: an action drained before the wake message is served by it.
	testing.expect(t, wake_policy_queue_request(rt, &app) && hosted_waker_notify(app.waker))
	_ = hosted_runtime_deliver_wake(&host)
	_ = hosted_runtime_deliver_semantic_requests(&host)
	testing.expect_value(t, app.wakes, 3)
	testing.expect_value(t, rt.stats.application_wake_callbacks, u64(3))

	// Consuming the wake early does not lose the next one.
	posts := app.posts
	testing.expect(t, hosted_waker_notify(app.waker) && app.posts == posts+1, "a later request posts a new host event")
	_ = hosted_runtime_deliver_wake(&host)
	testing.expect_value(t, app.wakes, 4)
}

@(test)
test_hosted_semantic_requests_left_queued_do_not_repeat_the_callback :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Policy_App
	if wake_policy_open(&host, &app, .Invalidate_Root) != .Ok { testing.expect(t, false, "open failed"); return }
	defer hosted_waker_release(&app.waker)
	defer hosted_runtime_destroy(&host)
	_ = wake_policy_settle(&host, 1)
	rt, _ := hosted_runtime_borrow(&host)

	// This callback never pops. Repeated host triggers used to call it each time.
	testing.expect(t, wake_policy_queue_request(rt, &app))
	for _ in 0..<5 { _ = hosted_runtime_deliver_semantic_requests(&host) }
	testing.expect_value(t, app.wakes, 1)

	testing.expect(t, wake_policy_queue_request(rt, &app))
	for _ in 0..<5 { _ = hosted_runtime_deliver_semantic_requests(&host) }
	testing.expect_value(t, app.wakes, 2)
	queued := 0
	for {
		event, found := semantic_request_pop(rt)
		if !found { break }
		queued += 1
		semantic_request_event_destroy(rt, &event)
	}
	testing.expect_value(t, queued, 2)
}

// Issue #309 (d): hosted deliveries carry the same cause as native and TestUI.
@(test)
test_hosted_wake_attributes_its_description_to_async_wake :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Policy_App
	if wake_policy_open(&host, &app, .Invalidate_Root) != .Ok { testing.expect(t, false, "open failed"); return }
	defer hosted_waker_release(&app.waker)
	defer hosted_runtime_destroy(&host)
	_ = wake_policy_settle(&host, 1)
	rt, _ := hosted_runtime_borrow(&host)

	_ = hosted_waker_notify(app.waker)
	_ = hosted_runtime_deliver_wake(&host)
	testing.expect_value(t, app.wakes, 1)
	testing.expect_value(t, rt.pending_work_cause.kind, Cause_Kind.Async_Wake)
	testing.expect(t, !rt.pending_work_mixed && rt.active_cause.id == 0,
		"one cause covers the callback and its invalidation, and closes with the delivery")
}
