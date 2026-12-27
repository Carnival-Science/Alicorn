package testui

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Every way to write a timer. The first group arms its wake from the description
// and must be reported; the second must not be.

@(private="file")
SECOND :: u64(1_000_000_000)

@(private="file")
Timer :: enum {
	Every_Description, Every_After_Frame, While_Dirty,
	From_Handler, From_Start, From_Callback, Once, No_Callback, Explicit_Updates,
}

@(private="file")
App :: struct {
	timer: Timer,
	open, dirty, armed: bool,
	label: string,
	ticks: int,
}

// armed_at is the line of the call the report must name.
@(private="file", thread_local)
armed_at: runtime.Source_Code_Location

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	#partial switch app.timer {
	case .Every_Description, .No_Callback, .Explicit_Updates:
		if app.open { armed_at = #location(); _ = ui.schedule_after(ctx, .Opportunistic, SECOND) }
	case .Every_After_Frame:
		if app.open {
			ui.after_frame(ctx, app, proc(_: rawptr, rt: ^alicorn.Runtime) { _ = ui.schedule_after(ui.Application_Context(rt), .Frequent, SECOND) })
		}
	case .While_Dirty:
		if app.dirty { _ = ui.schedule_after(ctx, .Frequent, SECOND/4) }
	case .Once:
		if app.open && !app.armed { app.armed = ui.schedule_after(ctx, .Frequent, SECOND) }
	}
	if ui.column(ctx, padding=8, gap=8) {
		if ui.button(ctx, "Toggle", key="toggle") {
			app.open = !app.open
			app.dirty = true
			if app.timer == .From_Handler { _ = ui.schedule_after(ctx, .Frequent, SECOND) }
		}
		_ = ui.button(ctx, "Other", key="other")
		ui.text(ctx, fmt.tprintf("%d ticks", app.ticks))
		if app.label != "" { ui.text(ctx, app.label, key="label") }
	}
}

@(private="file")
start :: proc(app: ^App, window: ui.Application_Context) {
	if app.timer == .From_Start || app.timer == .From_Callback { _ = ui.schedule_after(window, .Frequent, SECOND) }
}

@(private="file")
tick :: proc(app: ^App, window: ui.Application_Context, _: ui.Scheduled_Wake_Class) {
	// Nothing describes after this one, so a count would be old data.
	if app.timer != .Explicit_Updates { app.ticks += 1 }
	app.dirty = false
	if app.timer == .From_Callback { _ = ui.schedule_after(window, .Frequent, SECOND) }
}

@(private="file")
app_open :: proc(t: ^testing.T, app: ^App, check_stale := true) -> Test_Handle(App) {
	program := ui.Program(App){render=render, on_start=start, on_scheduled_wake=tick}
	if app.timer == .No_Callback { program.on_scheduled_wake = nil }
	program.explicit_wake_updates = app.timer == .Explicit_Updates
	h, status := open(app, program, check_stale=check_stale)
	testing.expectf(t, status == .Ok, "%v: %s", app.timer, last_turn_diagnostic(&h))
	return h
}

@(test)
test_only_a_wake_armed_by_describing_is_reported :: proc(t: ^testing.T) {
	for timer in Timer {
		app := App{timer=timer}
		h := app_open(t, &app)
		expected := Status.Repeating_Wake if timer <= .While_Dirty else .Ok
		testing.expectf(t, click(&h, "Toggle") == expected, "%v: %s", timer, last_turn_diagnostic(&h))
		// The click arrived, whatever the check said about it.
		testing.expect(t, app.open)
		if expected == .Ok {
			testing.expectf(t, advance_time(&h, 3*time.Second) == .Ok, "%v: %s", timer, last_turn_diagnostic(&h))
			testing.expect_value(t, stale_text(&h), "")
		}
		close(&h)
	}
}

@(test)
test_a_repeating_wake_is_explained_and_reported_once :: proc(t: ^testing.T) {
	app := App{timer=.Every_Description}
	h := app_open(t, &app)
	defer close(&h)
	testing.expect_value(t, click(&h, "Toggle"), Status.Repeating_Wake)
	for part in ([]string{"after: pointer input", "ui.schedule_after(.Opportunistic, 1000 ms)", "on_scheduled_wake",
	                      "can keep the window awake", fmt.tprintf("called at %s:%d", armed_at.file_path, armed_at.line)}) {
		testing.expectf(t, strings.contains(stale_text(&h), part), "the report must contain %q:\n%s", part, stale_text(&h))
	}
	testing.expect(t, strings.contains(last_turn_diagnostic(&h), "armed a wake again"))
	testing.expect_value(t, click(&h, "Other"), Status.Ok)
	testing.expect_value(t, check_stale(&h), Status.Ok)
	// It ends and comes back, so it is news again.
	testing.expect_value(t, click(&h, "Toggle"), Status.Ok)
	testing.expect_value(t, click(&h, "Toggle"), Status.Repeating_Wake)
}

@(test)
test_the_wake_check_leaves_time_and_timers_alone :: proc(t: ^testing.T) {
	app := App{timer=.From_Handler}
	h := app_open(t, &app)
	defer close(&h)
	testing.expect_value(t, click(&h, "Toggle"), Status.Ok)
	testing.expect_value(t, advance_time(&h, 400*time.Millisecond), Status.Ok)
	for _ in 0..<3 { testing.expect_value(t, check_stale(&h), Status.Ok) }
	testing.expect_value(t, scheduled_work(&h), Scheduled_Work{{.Scheduled_Wake}, .Scheduled_Wake, 600_000_000})
	testing.expect_value(t, app.ticks, 0)
}

@(test)
test_old_data_is_reported_before_a_repeating_wake :: proc(t: ^testing.T) {
	app := App{timer=.Every_Description}
	h := app_open(t, &app)
	defer close(&h)
	app.open, app.label = true, "new"
	testing.expect_value(t, check_stale(&h), Status.Stale_Description)
	testing.expect_value(t, check_stale(&h), Status.Repeating_Wake)
	testing.expect_value(t, check_stale(&h), Status.Ok)
}

@(test)
test_check_stale_false_turns_the_wake_check_off :: proc(t: ^testing.T) {
	app := App{timer=.Every_Description}
	h := app_open(t, &app, check_stale=false)
	defer close(&h)
	testing.expect_value(t, click(&h, "Toggle"), Status.Ok)
	testing.expect(t, .Scheduled_Wake in scheduled_work(&h).kinds)
}

// Why arming from the description is reported even when it would end by itself:
// a class holds one deadline, and every description moves it.
@(test)
test_input_starves_a_timer_armed_by_describing :: proc(t: ^testing.T) {
	ticks: [2]int
	for timer, index in ([2]Timer{.Every_Description, .From_Callback}) {
		app := App{timer=timer, open=true}
		h, _ := open(&app, ui.Program(App){render=render, on_start=start, on_scheduled_wake=tick}, check_stale=false)
		for _ in 0..<20 {
			_ = press_key(&h, .Tab)
			alicorn.invalidate_root(h.runtime, "the application changed")
			_ = advance_time(&h, 500*time.Millisecond)
		}
		ticks[index] = app.ticks
		close(&h)
	}
	testing.expect_value(t, ticks, [2]int{0, 10})
}

@(private="file")
Child :: struct { note: string }

@(private="file")
Parent :: struct { child: Child }

@(test)
test_a_repeating_wake_names_the_other_window :: proc(t: ^testing.T) {
	app: Parent
	h, status := open(&app, ui.Program(Parent){render=proc(app: ^Parent, ctx: ^ui.UI) {
		if ui.button(ctx, "Float") {
			_ = ui.open_window(ctx, &app.child, ui.Program(Child){
				render=proc(_: ^Child, ctx: ^ui.UI) {
					ui.text(ctx, "child")
					_ = ui.schedule_after(ctx, .Frequent, SECOND)
				},
				on_scheduled_wake=proc(_: ^Child, _: ui.Application_Context, _: ui.Scheduled_Wake_Class) {},
			}, title="Notes")
		}
	}})
	defer close(&h)
	testing.expect_value(t, status, Status.Ok)
	testing.expect_value(t, click(&h, "Float"), Status.Repeating_Wake)
	testing.expect(t, strings.contains(stale_text(&h), `in the window "Notes"`), stale_text(&h))
}
