package testui

// Two windows that show the same application state (#317). Nothing in this
// application tells one window about a change made in the other.

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file")
Pair :: struct {
	count:                  int,
	main, second:           Side,
	show_in_second:         bool,
	second_explicit:        bool,
	second_start_adds:      bool,
	settling:               bool, // each window follows a change with a request of its own
}

@(private="file")
Side :: struct {
	pair:         ^Pair,
	descriptions: int,
	settled:      int,
}

@(private="file")
side_render :: proc(side: ^Side, ctx: ^ui.UI) {
	pair := side.pair
	side.descriptions += 1
	if ui.column(ctx, padding=8, gap=6) {
		if side == &pair.main || pair.show_in_second { ui.text(ctx, fmt.tprintf("Count %d", pair.count)) }
		if ui.button(ctx, "Add") { pair.count += 1 }
		if ui.button(ctx, "Add later") { _ = ui.schedule_after(ctx, .Frequent, 100_000_000) }
		if side == &pair.main && ui.button(ctx, "Open") { _ = ui.open_window(ctx, &pair.second, second_program(pair), title="Second") }
	}
	if pair.settling {
		_ = ui.after_frame(ctx, side, proc(data: rawptr, rt: ^alicorn.Runtime) {
			side := cast(^Side)data
			if side.settled == side.pair.count { return }
			side.settled = side.pair.count
			alicorn.invalidate_root(rt, "measured after the frame")
		})
	}
}

@(private="file")
second_program :: proc(pair: ^Pair) -> ui.Program(Side) {
	return {
		render=side_render,
		explicit_wake_updates=pair.second_explicit,
		on_start=proc(side: ^Side, _: ui.Application_Context) { if side.pair.second_start_adds { side.pair.count += 1 } },
		on_wake=proc(side: ^Side, _: ui.Application_Context) { side.pair.count += 1 },
		on_scheduled_wake=proc(side: ^Side, _: ui.Application_Context, _: ui.Scheduled_Wake_Class) { side.pair.count += 1 },
		on_stop=proc(side: ^Side) { side.pair.count += 10 },
	}
}

// The stale check describes each window again, so a test that counts leaves it off.
@(private="file")
pair_open :: proc(t: ^testing.T, pair: ^Pair, check_stale := false) -> (h: Test_Handle(Pair), second: ^Test_Window, ok: bool) {
	pair.main.pair, pair.second.pair = pair, pair
	status: Status
	h, status = open(pair, ui.Program(Pair){
		render=proc(pair: ^Pair, ctx: ^ui.UI) { side_render(&pair.main, ctx) },
		on_wake=proc(pair: ^Pair, _: ui.Application_Context) { pair.count += 1 },
	}, width=400, height=300, check_stale=check_stale)
	if !testing.expect_value(t, status, Status.Ok) { return }
	testing.expect_value(t, click(&h, "Open"), Status.Ok)
	second = secondary_window(&h)
	ok = testing.expect(t, second != nil)
	pair.main.descriptions, pair.second.descriptions = 0, 0
	return
}

@(test)
test_each_window_shows_what_the_other_changed :: proc(t: ^testing.T) {
	pair := Pair{show_in_second=true}
	h, second, ok := pair_open(t, &pair, check_stale=true)
	defer close(&h)
	if !ok { return }

	testing.expect_value(t, click(&h, "Add"), Status.Ok)
	testing.expect(t, expect_text(second, "Count 1").ok, "a click in the main window")

	testing.expect_value(t, click(second, "Add"), Status.Ok)
	testing.expect(t, expect_text(&h, "Count 2").ok, "a click in the second window")

	testing.expect_value(t, wake(&h), Status.Ok)
	testing.expect(t, expect_text(second, "Count 3").ok, "background work reaching the main window")
	testing.expect_value(t, wake(second), Status.Ok)
	testing.expect(t, expect_text(&h, "Count 4").ok, "background work reaching the second window")

	testing.expect_value(t, click(second, "Add later"), Status.Ok)
	testing.expect_value(t, advance_time(second, 100_000_000), Status.Ok)
	testing.expect(t, expect_text(&h, "Count 5").ok, "a timer in the second window")

	testing.expect_value(t, request_close(second), Status.Ok)
	testing.expect(t, closed(second) && expect_text(&h, "Count 15").ok, "what closing the second window changed")
}

@(test)
test_opening_a_window_shows_what_its_start_changed :: proc(t: ^testing.T) {
	pair := Pair{show_in_second=true, second_start_adds=true}
	h, _, ok := pair_open(t, &pair)
	defer close(&h)
	if !ok { return }
	testing.expect(t, expect_text(&h, "Count 1").ok)
}

@(test)
test_a_window_that_looks_the_same_is_not_drawn :: proc(t: ^testing.T) {
	pair: Pair
	h, second, ok := pair_open(t, &pair)
	defer close(&h)
	if !ok { return }
	revision := second.runtime.presentation_revision
	testing.expect_value(t, click(&h, "Add"), Status.Ok)
	testing.expect_value(t, pair.second.descriptions, 1)
	testing.expect_value(t, second.runtime.presentation_revision, revision)
}

@(test)
test_what_belongs_to_one_window_leaves_the_other_alone :: proc(t: ^testing.T) {
	pair := Pair{show_in_second=true}
	h, _, ok := pair_open(t, &pair)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, press_key(&h, .Tab), Status.Ok)
	pair.main.descriptions, pair.second.descriptions = 0, 0
	testing.expect_value(t, press_key(&h, .Tab), Status.Ok)
	testing.expect_value(t, resize(&h, 420, 320), Status.Ok)
	testing.expect(t, pair.main.descriptions > 0)
	testing.expect_value(t, pair.second.descriptions, 0)
}

@(test)
test_windows_do_not_keep_each_other_awake :: proc(t: ^testing.T) {
	pair := Pair{show_in_second=true, settling=true}
	h, second, ok := pair_open(t, &pair)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, click(&h, "Add"), Status.Ok)
	testing.expect_value(t, click(second, "Add"), Status.Ok)
	testing.expect(t, expect_text(&h, "Count 2").ok && expect_text(second, "Count 2").ok)
	pair.main.descriptions, pair.second.descriptions = 0, 0
	testing.expect_value(t, advance_time(&h, 1_000_000_000), Status.Ok)
	testing.expect_value(t, pair.main.descriptions+pair.second.descriptions, 0)
}
