package testui

// Issue #304: an ordinary application wake callback is followed by one
// conservative root invalidation, so the common worker pattern (store the
// result in on_wake, describe it) works without a manual invalidate_root. These
// tests drive unmodified application render logic through the public package
// API only. The .Explicit negative control shows the output the same
// application produced before the policy existed.

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Wake_App :: struct {
	// pending stands in for a worker's published result; on_wake adopts it.
	pending: int,
	shown: int,
	wakes: int,
}

wake_app_render :: proc(app: ^Wake_App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=16, gap=8) {
		ui.text(ctx, fmt.tprintf("Result: %d", app.shown))
	}
}

wake_app_on_wake :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Wake_App)state
	app.wakes += 1
	app.shown = app.pending
}

// A deterministic callback: every wake publishes the next value.
wake_app_on_wake_counting :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Wake_App)state
	app.wakes += 1
	app.shown = app.wakes
}

// An application that follows the older contract and invalidates for itself.
wake_app_on_wake_manual :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	wake_app_on_wake(state, rt)
	alicorn.invalidate_root(rt, "test manual adoption")
}

@(private="file")
visible :: proc(handle: ^Test_Handle($T), text: string) -> bool {
	return expect_text(handle, text).ok
}

@(test)
test_wake_default_updates_visible_text_without_manual_invalidation :: proc(t: ^testing.T) {
	app := Wake_App{}
	h, status := open_host(&app, wake_app_render, on_wake=wake_app_on_wake)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	testing.expect(t, visible(&h, "Result: 0"), "the initial description shows the first result")
	app.pending = 7
	testing.expect_value(t, wake(&h), Status.Ok)
	testing.expect_value(t, app.wakes, 1)
	testing.expect(t, visible(&h, "Result: 7"), text_diagnostic(&h, "Result: 7", expect_text(&h, "Result: 7")))
	turn := last_turn(&h)
	testing.expect_value(t, turn.input, Input_Kind.Wake)
	testing.expect_value(t, turn.descriptions, 1)
	testing.expect_value(t, turn.cause_kind, alicorn.Cause_Kind.Async_Wake)
	testing.expect(t, turn.stabilized, "the wake turn must stabilize")
}

@(test)
test_wake_explicit_policy_is_the_negative_control :: proc(t: ^testing.T) {
	app := Wake_App{}
	// Stale on purpose: this test shows the missing update.
	h, status := open_host(&app, wake_app_render, on_wake=wake_app_on_wake, wake_update_policy=.Explicit, check_stale=false)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	app.pending = 7
	testing.expect_value(t, wake(&h), Status.Ok)
	testing.expect_value(t, app.shown, 7)
	// The data was adopted but nothing asked for a new description: the former
	// stale output, reproduced deliberately.
	testing.expect_value(t, last_turn(&h).descriptions, 0)
	testing.expect_value(t, visible(&h, "Result: 7"), false)
	testing.expect_value(t, visible(&h, "Result: 0"), true)
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, visible(&h, "Result: 7"), true)
}

@(test)
test_wake_manual_invalidation_is_not_duplicated :: proc(t: ^testing.T) {
	app := Wake_App{}
	h, status := open_host(&app, wake_app_render, on_wake=wake_app_on_wake_manual)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	app.pending = 3
	testing.expect_value(t, wake(&h), Status.Ok)
	testing.expect(t, visible(&h, "Result: 3"), "the manual invalidation still works")
	// The application's own invalidation wins: the policy adds no second one.
	testing.expect_value(t, last_turn(&h).descriptions, 1)
	testing.expect_value(t, h.runtime.stats.wake_root_invalidations, u64(0))
	testing.expect_value(t, h.runtime.stats.application_wake_callbacks, u64(1))
}

@(test)
test_wake_without_adopted_data_costs_one_description_by_default :: proc(t: ^testing.T) {
	app := Wake_App{}
	h, status := open_host(&app, wake_app_render, on_wake=wake_app_on_wake)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	testing.expect_value(t, wake(&h), Status.Ok)
	testing.expect_value(t, last_turn(&h).descriptions, 1)
	testing.expect(t, visible(&h, "Result: 0"), "a no-op wake leaves the output unchanged")

	quiet := Wake_App{}
	q, quiet_status := open_host(&quiet, wake_app_render, on_wake=wake_app_on_wake, wake_update_policy=.Explicit)
	if !testing.expect_value(t, quiet_status, Status.Ok) { return }
	defer close(&q)
	testing.expect_value(t, wake(&q), Status.Ok)
	testing.expect_value(t, quiet.wakes, 1)
	testing.expect_value(t, last_turn(&q).descriptions, 0)
}

@(test)
test_wake_requires_an_application_wake_callback :: proc(t: ^testing.T) {
	app := Wake_App{}
	h, status := open(&app, wake_app_render)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)
	testing.expect_value(t, wake(&h), Status.Unsupported_Input)
}

@(test)
test_wake_replays_deterministically :: proc(t: ^testing.T) {
	first := Wake_App{}
	h, status := open_host(&first, wake_app_render, on_wake=wake_app_on_wake_counting)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	log := replay_log_create()
	defer replay_log_destroy(&log)
	for _ in 0..<3 {
		step_status, log_error := replay_log_step(&log, &h, Input{kind=.Wake})
		testing.expect_value(t, step_status, Status.Ok)
		testing.expect_value(t, log_error, Replay_Log_Error.None)
	}
	testing.expect(t, visible(&h, "Result: 3"), "each recorded wake adopted its own result")

	// The wake input carries no payload; the replay re-delivers it to a fresh
	// application whose callback publishes the same sequence of values.
	second := Wake_App{}
	r, replay_status := open_host(&second, wake_app_render, on_wake=wake_app_on_wake_counting)
	if !testing.expect_value(t, replay_status, Status.Ok) { return }
	defer close(&r)
	replay_error, mismatch := replay_log_play(&log, &r)
	testing.expect_value(t, replay_error, Replay_Log_Error.None)
	testing.expect_value(t, mismatch, -1)
	testing.expect_value(t, second.wakes, 3)
}

WAKE_APP_LEVEL_ID :: alicorn.Semantic_ID{namespace=309, value=1}

// An application-owned control: its custom semantic identity keeps the action
// in the application queue instead of the built-in slider path.
wake_app_render_owned :: proc(app: ^Wake_App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=16, gap=8) {
		ui.text(ctx, fmt.tprintf("Result: %d", app.shown))
		_ = alicorn.text_field(ctx, "level", key="level")
		_ = alicorn.semantic_describe_as(
			ctx, WAKE_APP_LEVEL_ID, .Text_Field, "Level",
			actions=alicorn.semantic_actions_add({}, .Set_Value),
		)
	}
}

wake_app_on_wake_drain :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Wake_App)state
	app.wakes += 1
	for {
		event, found := alicorn.semantic_request_pop(rt)
		if !found { break }
		if event.id == WAKE_APP_LEVEL_ID { app.shown += 1 }
		alicorn.semantic_request_event_destroy(rt, &event)
	}
}

// Issue #309: the harness hands application-owned accessibility actions to
// on_wake in the same turn, as every host does.
@(test)
test_semantic_action_reaches_on_wake_once :: proc(t: ^testing.T) {
	app := Wake_App{}
	h, status := open_host(&app, wake_app_render_owned, on_wake=wake_app_on_wake_drain)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)
	testing.expect_value(t, step(&h, Input{
		kind=.Semantic_Action, semantic_id=WAKE_APP_LEVEL_ID, semantic_action=.Set_Value, semantic_text="3",
	}), Status.Ok)
	testing.expect_value(t, app.wakes, 1)
	testing.expect(t, visible(&h, "Result: 1"), "the adopted action is visible in the same turn")
}
