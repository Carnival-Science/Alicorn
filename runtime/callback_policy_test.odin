#+build !js

package alicorn

// The Wake_Update_Policy also covers on_dialog, on_scheduled_wake and a deferred
// on_close_requested. The callbacks here change what the next description shows
// and invalidate only when `manual` is set.

import "core:fmt"
import "core:testing"

Callback_Policy_App :: struct {
	renders, shown: int,
	manual: bool,
	// rearm_ns schedules the next deadline from inside on_scheduled_wake.
	rearm_ns: u64,
	close_result: Hosted_Close_Result,
	text: Node_ID,
	host: ^Hosted_Runtime,
}

Callback_Policy_Kind :: enum { Dialog, Scheduled_Wake, Close_Deferred }

@(private="file")
callback_policy_render :: proc(data: rawptr, ui: ^UI, width, height: int, dpi: f32) {
	app := (^Callback_Policy_App)(data)
	app.renders += 1
	if container_begin(ui, .Root, label="callback-policy", key="callback-policy", style=layout_style(.Column, grow=1)) == 0 { return }
	app.text = text(ui, fmt.tprintf("Shown: %d", app.shown), key=key_string("callback-policy-text"))
	container_end(ui)
}

@(private="file")
callback_policy_change :: proc(app: ^Callback_Policy_App, rt: ^Runtime) {
	app.shown += 1
	if app.manual { invalidate_root(rt, "application changed it") }
}

@(private="file")
callback_policy_open :: proc(host: ^Hosted_Runtime, app: ^Callback_Policy_App, policy: Wake_Update_Policy) -> bool {
	app.host = host
	return hosted_runtime_init(host, Hosted_Runtime_Config{
		state=rawptr(app), logical_width=240, logical_height=120,
		pixel_width=240, pixel_height=120, dpi_scale=1,
		post_wake_data=rawptr(app), post_wake=proc(data: rawptr) -> bool { return true },
		render=callback_policy_render, wake_update_policy=policy,
		on_dialog=proc(data: rawptr, rt: ^Runtime, result: ^File_Dialog_Result) {
			callback_policy_change((^Callback_Policy_App)(data), rt)
		},
		on_scheduled_wake=proc(data: rawptr, rt: ^Runtime, class: Scheduled_Wake_Class) {
			app := (^Callback_Policy_App)(data)
			callback_policy_change(app, rt)
			if app.rearm_ns != 0 { _ = hosted_runtime_set_deadline(app.host, app.rearm_ns) }
		},
		on_close_requested=proc(data: rawptr, rt: ^Runtime) -> Hosted_Close_Result {
			app := (^Callback_Policy_App)(data)
			callback_policy_change(app, rt)
			return app.close_result
		},
	}) == .Ok
}

// callback_policy_deliver runs one callback through the entry point its host
// uses, then takes the host turn that follows.
@(private="file")
callback_policy_deliver :: proc(t: ^testing.T, host: ^Hosted_Runtime, app: ^Callback_Policy_App, kind: Callback_Policy_Kind, at: u64) {
	switch kind {
	case .Dialog:
		result := File_Dialog_Result{id=Dialog_ID(1), status=.Accepted}
		testing.expect_value(t, hosted_runtime_dialog(host, &result), Hosted_Runtime_Status.Ok)
	case .Scheduled_Wake:
		testing.expect_value(t, hosted_runtime_set_deadline(host, at), Hosted_Runtime_Status.Ok)
	case .Close_Deferred:
		app.close_result = .Defer
		result, status := hosted_runtime_request_close(host)
		testing.expect(t, status == .Ok && result == .Defer)
	}
	_ = wake_policy_settle(host, at)
}

@(test)
test_hosted_callback_policy_describes_each_covered_callback_once :: proc(t: ^testing.T) {
	Case :: struct { policy: Wake_Update_Policy, manual: bool, descriptions: int, text, reason: string }
	cases := [?]Case{
		{.Invalidate_Root, false, 1, "Shown: 1", ""},
		// The callback's own request is the only one, and it keeps its reason.
		{.Invalidate_Root, true, 1, "Shown: 1", "application changed it"},
		// Negative control: without the policy the screen stays stale.
		{.Explicit, false, 0, "Shown: 0", ""},
		{.Explicit, true, 1, "Shown: 1", "application changed it"},
	}
	for kind in Callback_Policy_Kind {
		for test_case in cases {
			host: Hosted_Runtime
			app := Callback_Policy_App{manual=test_case.manual}
			if !testing.expect(t, callback_policy_open(&host, &app, test_case.policy)) { return }
			defer hosted_runtime_destroy(&host)
			at := wake_policy_settle(&host, 1)
			rt, _ := hosted_runtime_borrow(&host)
			renders := app.renders
			callback_policy_deliver(t, &host, &app, kind, at)
			testing.expectf(t, app.shown == 1 && app.renders-renders == test_case.descriptions,
				"%v %v manual=%v: callbacks=%d descriptions=%d", kind, test_case.policy, test_case.manual, app.shown, app.renders-renders)
			testing.expect_value(t, wake_policy_visible_text(rt, app.text), test_case.text)
			if len(test_case.reason) > 0 { testing.expect_value(t, rt.last_invalidation_reason, test_case.reason) }
			// Nothing keeps the host awake afterwards.
			idle := hosted_runtime_step(&host, at+100)
			testing.expectf(t, !idle.description_built && !idle.has_more_work && idle.next_wake_ns == 0,
				"%v %v must leave an idle window idle", kind, test_case.policy)
		}
	}
}

@(test)
test_hosted_callback_policy_does_not_describe_an_allowed_close :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app := Callback_Policy_App{close_result=.Allow}
	if !testing.expect(t, callback_policy_open(&host, &app, .Invalidate_Root)) { return }
	defer hosted_runtime_destroy(&host)
	at := wake_policy_settle(&host, 1)
	rt, _ := hosted_runtime_borrow(&host)
	result, status := hosted_runtime_request_close(&host)
	testing.expect(t, status == .Ok && result == .Allow && app.shown == 1)
	testing.expect(t, !rt.invalidated && !hosted_runtime_step(&host, at).description_built,
		"a window that is closing gets no further description")
}

@(test)
test_hosted_callback_policy_describes_a_repeating_timer_once_per_delivery :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Callback_Policy_App
	if !testing.expect(t, callback_policy_open(&host, &app, .Invalidate_Root)) { return }
	defer hosted_runtime_destroy(&host)
	_ = wake_policy_settle(&host, 1)
	rt, _ := hosted_runtime_borrow(&host)
	renders := app.renders
	PERIOD :: u64(100_000_000)
	_ = hosted_runtime_set_deadline(&host, PERIOD)
	for tick in 1..=u64(5) {
		app.rearm_ns = (tick+1)*PERIOD if tick < 5 else 0
		// Host turns between deadlines do nothing.
		early := hosted_runtime_step(&host, tick*PERIOD-1)
		testing.expect(t, !early.description_built && early.next_wake_ns == tick*PERIOD)
		due := hosted_runtime_step(&host, tick*PERIOD)
		_ = hosted_runtime_frame_submission_succeeded(&host)
		testing.expect(t, due.description_built && due.description_passes == 1 && !due.has_more_work)
		testing.expect(t, app.shown == int(tick) && app.renders-renders == int(tick))
	}
	idle := hosted_runtime_step(&host, 100*PERIOD)
	testing.expect(t, !idle.description_built && idle.next_wake_ns == 0, "an unarmed timer leaves the window idle")

	// Both classes due in one turn share a description.
	state, _ := hosted_runtime_get_state(&host)
	state.scheduled.pending = {true, true}
	state.scheduled.deadlines_ns = {101*PERIOD, 101*PERIOD}
	due := hosted_runtime_step(&host, 101*PERIOD)
	testing.expect(t, app.shown == 7 && due.description_passes == 1)
	testing.expect_value(t, wake_policy_visible_text(rt, app.text), "Shown: 7")
}
