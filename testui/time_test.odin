package testui

import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Time belongs to the test. It moves only through advance_time, and everything
// that waits for it shares one clock.

@(private="file")
MS :: u64(1_000_000)

@(private="file")
App :: struct {
	field: ui.Text_Buffer,
	faded: bool,
	wakes: int,
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=8, gap=8) {
		_ = ui.text_field(ctx, "Notes", &app.field, key="notes")
		if ui.button(ctx, "Later", key="later") { _ = ui.schedule_after(ctx, .Frequent, 700*MS) }
		if ui.button(ctx, "Fade", key="fade") { app.faded = true }
		card := ui.text(ctx, "card", key="card")
		_ = ui.motion(ctx, card, ui.Motion_Target{opacity=0.5 if app.faded else 1, has_opacity=true})
	}
}

@(private="file")
app_open :: proc(t: ^testing.T, app: ^App) -> (h: Test_Handle(App), ok: bool) {
	app.field, _ = ui.text_buffer("abc")
	status: Status
	h, status = open(app, ui.Program(App){
		render=render,
		on_scheduled_wake=proc(app: ^App, _: ui.Application_Context, _: ui.Scheduled_Wake_Class) { app.wakes += 1 },
	})
	return h, testing.expect_value(t, status, Status.Ok)
}

@(test)
test_time_stands_still_until_a_test_moves_it :: proc(t: ^testing.T) {
	app: App
	h, ok := app_open(t, &app)
	defer { close(&h); ui.text_buffer_destroy(&app.field) }
	if !ok { return }
	// Fast enough that a real clock would blink many times below.
	alicorn.text_caret_blink_configure(h.runtime, MS, true)
	testing.expect_value(t, click(&h, "Notes"), Status.Ok)
	testing.expect_value(t, click(&h, "Later"), Status.Ok)
	testing.expect_value(t, click(&h, "Notes"), Status.Ok)
	before, paints := scheduled_work(&h), h.runtime.stats.paint_nodes_visited
	time.sleep(20*time.Millisecond)
	testing.expect_value(t, scheduled_work(&h), before)
	testing.expect_value(t, advance_time(&h, 0), Status.Ok)
	testing.expect_value(t, advance_time(&h, -1*time.Second), Status.Invalid_Time)
	testing.expect_value(t, scheduled_work(&h), before)
	testing.expect_value(t, h.runtime.stats.paint_nodes_visited, paints)
	testing.expect_value(t, app.wakes, 0)
}

@(test)
test_scheduled_work_names_everything_that_waits :: proc(t: ^testing.T) {
	app: App
	h, ok := app_open(t, &app)
	defer { close(&h); ui.text_buffer_destroy(&app.field) }
	if !ok { return }
	testing.expect_value(t, scheduled_work(&h), Scheduled_Work{})

	// A focused field waits to blink, and does nothing else.
	testing.expect_value(t, click(&h, "Notes"), Status.Ok)
	testing.expect_value(t, scheduled_work(&h), Scheduled_Work{{.Caret_Blink}, .Caret_Blink, 530*MS})
	testing.expect_value(t, advance_time(&h, 530*time.Millisecond), Status.Ok)
	testing.expect(t, h.runtime.caret_blink.hidden, "the caret blinked at its time")
	testing.expect_value(t, advance_time(&h, 530*time.Millisecond), Status.Ok)
	testing.expect(t, !h.runtime.caret_blink.hidden)

	// A later timer is not hidden behind the next blink.
	testing.expect_value(t, ui_schedule(&h), true)
	testing.expect_value(t, scheduled_work(&h), Scheduled_Work{{.Caret_Blink, .Scheduled_Wake}, .Caret_Blink, 530*MS})
	testing.expect_value(t, advance_time(&h, 600*MS), Status.Ok)
	testing.expect_value(t, scheduled_work(&h), Scheduled_Work{{.Caret_Blink, .Scheduled_Wake}, .Scheduled_Wake, 100*MS})
	testing.expect_value(t, app.wakes, 0)
	testing.expect_value(t, advance_time(&h, 100*MS), Status.Ok)
	testing.expect_value(t, app.wakes, 1)
	testing.expect_value(t, scheduled_work(&h).kinds, bit_set[alicorn.Hosted_Work]{.Caret_Blink})

	// Motion runs on the same clock, and the window is idle when all is done.
	testing.expect_value(t, click(&h, "Fade"), Status.Ok)
	testing.expect(t, .Motion in scheduled_work(&h).kinds)
	testing.expect_value(t, advance_time(&h, 5000*MS), Status.Ok)
	testing.expect_value(t, scheduled_work(&h), Scheduled_Work{})
}

@(private="file")
ui_schedule :: proc(h: ^Test_Handle(App)) -> bool {
	return ui.schedule_after(ui.Application_Context(h.runtime), .Frequent, 700*MS)
}
