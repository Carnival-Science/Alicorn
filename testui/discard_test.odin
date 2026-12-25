package testui

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Discarded descriptions (#324): a description that delivered input is thrown
// away and described again, so a handler may return at any point.

@(private="file")
Request :: enum { None, Focus, Two_Focus, After_Frame, Motion, Scroll }

@(private="file")
App :: struct {
	notes:    ui.Text_Buffer,
	gone:     bool,
	depth:    int, // where the handler returns
	unclosed: bool,

	// A one-shot request, made and cleared by the description that opened the
	// dialog.
	request:  Request,
	pending:  bool,
	open:     bool,
	card:     ui.Node_ID,
	ran:      int,

	// Queued events.
	scope:    ui.Node_ID,
	handled:  [dynamic]f32,
	partial:  int, // laid-out frames that lacked the log
	every:    int,

	// Values delivered once.
	presses, submits, slides: int,
	level:    f32,

	hook_changes, hook_shown: int,
	descriptions: int,
}

@(private="file")
app_open :: proc(t: ^testing.T, app: ^App, render: proc(^App, ^ui.UI), overlays: proc(^App, ^ui.UI) = nil, after_frame: proc(^App, ui.Application_Context) = nil, check_stale := true) -> (h: Test_Handle(App), ok: bool) {
	app.notes, _ = ui.text_buffer("abc")
	status: Status
	h, status = open(app, ui.Program(App){render=render, render_overlays=overlays, on_after_frame=after_frame}, check_stale=check_stale)
	ok = testing.expectf(t, status == .Ok, "open: %v %s", status, hard_error_text(&h))
	return
}

@(private="file")
app_close :: proc(h: ^Test_Handle(App), app: ^App) {
	close(h)
	ui.text_buffer_destroy(&app.notes)
	delete(app.handled)
}

// notes_and_log is everything an early return would skip.
@(private="file")
notes_and_log :: proc(app: ^App, ctx: ^ui.UI) {
	_ = ui.text_field(ctx, "Notes", &app.notes, key="notes")
	if ui.column(ctx, key="log", height=60, overflow=.Scroll_Y) {
		for i in 0..<20 { ui.text(ctx, "line", key=u64(i)) }
	}
}

@(private="file")
log_offset :: proc(h: ^Test_Handle(App)) -> f32 {
	for _, node in h.runtime.nodes { if node.active && node.kind == .Scroll_Region { return node.scroll_offset_y } }
	return -1
}

@(private="file")
notes_node :: proc(h: ^Test_Handle(App)) -> (id: ui.Node_ID, node: ^alicorn.Node) {
	for key, value in h.runtime.nodes { if value.active && value.kind == .Text_Field { return key, value } }
	return 0, nil
}

// app_type_and_scroll leaves focus, an edit, a caret, and a scroll offset to
// lose.
@(private="file")
app_type_and_scroll :: proc(t: ^testing.T, h: ^Test_Handle(App)) {
	testing.expect(t, click(h, "Notes") == .Ok, last_turn_diagnostic(h))
	testing.expect(t, step(h, Input{kind=.Text_Commit, text="Z"}) == .Ok, last_turn_diagnostic(h))
	for _, node in h.runtime.nodes {
		if node.active && node.kind == .Scroll_Region {
			alicorn.process_scroll(h.runtime, {x=node.bounds.x+5, y=node.bounds.y+5, delta_y=-3})
		}
	}
	_ = advance_time(h, 16_000_000)
	testing.expect(t, log_offset(h) > 0, "the log scrolled")
}

// press activates a control without moving the pointer or focus.
@(private="file")
press :: proc(h: ^Test_Handle(App), name: string) -> Status {
	activate(h, name)
	return refresh(h)
}

@(private="file")
activate :: proc(h: ^Test_Handle(App), name: string) {
	found := find(h, Query{name=name, match_name=true})
	defer destroy_find_result(&found)
	h.runtime.activation_sequence += 1
	h.runtime.activation_node = found.element.visual_node
}

@(private="file")
nested :: proc(app: ^App, ctx: ^ui.UI, level: int) -> (stop: bool) {
	if app.unclosed {
		row, _ := ui.row_begin(ctx, key=u64(level))
		if level < app.depth { if nested(app, ctx, level+1) { return true } }
		else if !app.gone && ui.button(ctx, "Delete", key="delete") { app.gone = true; return true }
		ui.row_end(ctx, row)
		return false
	}
	if ui.column(ctx, key=u64(level)) {
		if level < app.depth { return nested(app, ctx, level+1) }
		if !app.gone && ui.button(ctx, "Delete", key="delete") { app.gone = true; return true }
	}
	return false
}

@(private="file")
nested_render :: proc(app: ^App, ctx: ^ui.UI) {
	if nested(app, ctx, 0) { return }
	notes_and_log(app, ctx)
}

@(test)
test_a_handler_may_return_at_any_depth :: proc(t: ^testing.T) {
	for unclosed in ([2]bool{false, true}) {
		for depth in ([4]int{0, 1, 3, 12}) {
			app := App{depth=depth, unclosed=unclosed}
			h, ok := app_open(t, &app, nested_render)
			defer app_close(&h, &app)
			if !ok { continue }
			app_type_and_scroll(t, &h)
			offset := log_offset(&h)
			field, before := notes_node(&h)
			caret, anchor := before.caret, before.selection_anchor

			// The button is pressed without the pointer, so focus stays put.
			discarded := h.runtime.stats.descriptions_discarded
			text := strings.clone(app.notes.text)
			defer delete(text)
			testing.expect(t, press(&h, "Delete") == .Ok, last_turn_diagnostic(&h))

			testing.expect(t, app.gone, "the handler ran")
			testing.expect_value(t, h.runtime.stats.descriptions_discarded-discarded, 1)
			testing.expect_value(t, last_turn(&h).discarded, 1)
			testing.expect_value(t, log_offset(&h), offset)
			after_id, after := notes_node(&h)
			testing.expect(t, after_id == field && after == before, "the field kept its retained identity")
			testing.expect_value(t, alicorn.focused_node(h.runtime), field)
			testing.expect(t, after.caret == caret && after.selection_anchor == anchor, "the caret stayed")
			testing.expect_value(t, app.notes.text, text)
			testing.expect_value(t, hard_error_text(&h), "")
		}
	}
}

@(private="file")
request_ran :: proc(state: rawptr, _: ^alicorn.Runtime) { (cast(^App)state).ran += 1 }

// request_render makes its request in the same description that receives the
// click, then clears the flag: the shape of `if app.focus_search { ...;
// app.focus_search = false }`.
@(private="file")
request_render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.button(ctx, "Go", key="go") { app.open = true; app.pending = true }
	if ui.column(ctx, key="card", width=50, height=20) {
		app.card = ui.current_container(ctx)
		ui.text(ctx, "card")
	}
	if app.request == .Scroll {
		// The bar asks to scroll its new selection into view, once.
		tabs: [30]ui.Tab_Bar_Item
		selected := 25 if app.open else 0
		for &tab, i in tabs { tab = {key=u64(i), label="tab", selected=i == selected} }
		_ = ui.tab_bar(ctx, "tabs", tabs[:], {min_tab_width=120, max_tab_width=120, height=30, gap=2}, ui.layout_style(.Row, width=300, height=30))
	}
	if !app.pending { return }
	#partial switch app.request {
	case .After_Frame: _ = ui.after_frame(ctx, app, request_ran)
	case .Motion: _ = ui.motion(ctx, app.card, ui.Motion_Target{opacity=0.5, has_opacity=true}, .Snap)
	case: return
	}
	app.pending = false
}

@(private="file")
request_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if !app.open || app.request != .Focus && app.request != .Two_Focus { return }
	dialog, _ := ui.modal_begin(ctx, "dialog", ui.layout_style(.Column, width=300, height=200))
	_ = ui.button(ctx, "Cancel", key="cancel")
	_ = ui.button(ctx, "Archive", key="archive")
	if app.request == .Two_Focus && !app.pending { _ = ui.initial_focus(ctx) }
	_ = ui.text_field(ctx, "Search", &app.notes, key="search")
	if app.pending { _ = ui.initial_focus(ctx); app.pending = false }
	ui.modal_end(ctx, dialog)
}

@(test)
test_a_request_made_once_survives_its_discarded_description :: proc(t: ^testing.T) {
	for request in ([5]Request{.Focus, .Two_Focus, .After_Frame, .Motion, .Scroll}) {
		app := App{request=request}
		h, ok := app_open(t, &app, request_render, request_overlays)
		defer app_close(&h, &app)
		if !ok { continue }
		status := press(&h, "Go")
		testing.expectf(t, status == .Ok, "%v: %s", request, last_turn_diagnostic(&h))
		testing.expectf(t, last_turn(&h).discarded == 1, "%v: one description delivered the click", request)
		#partial switch request {
		case .Focus: expect_focused(t, &h, "Search")
		// What the repeated description asks for wins over the earlier request.
		case .Two_Focus: expect_focused(t, &h, "Archive")
		case .After_Frame: testing.expect_value(t, app.ran, 1)
		case .Motion: testing.expect_value(t, alicorn.motion_composition_values(h.runtime, app.card).opacity, 0.5)
		case .Scroll: 
			offset: f32
			for _, node in h.runtime.nodes { if node.active && node.kind == .Scroll_Region { offset = node.scroll_offset_x } }
			testing.expectf(t, offset > 2500, "tab 25 is in view (offset %v)", offset)
		}
		// It was one request: nothing repeats it later.
		_ = refresh(&h); _ = refresh(&h)
		if request == .After_Frame { testing.expect_value(t, app.ran, 1) }
	}
}

@(private="file")
expect_focused :: proc(t: ^testing.T, h: ^Test_Handle(App), name: string, loc := #caller_location) {
	found := find(h, Query{name=name, match_name=true})
	defer destroy_find_result(&found)
	testing.expectf(t, found.match == .Unique && alicorn.focused_node(h.runtime) == found.element.visual_node,
		"%q should have focus", name, loc=loc)
}

// Each description reads one event and returns, which is the most an author can
// do to keep a description from ever finishing.
@(private="file")
queue_render :: proc(app: ^App, ctx: ^ui.UI) {
	_ = ui.after_frame(ctx, app, proc(state: rawptr, _: ^alicorn.Runtime) { (cast(^App)state).every += 1 })
	if ui.column(ctx, key="pad", width=20, height=20) {
		app.scope, _ = ui.interaction_scope_current(ctx, app, {pointers={.Primary_Down}})
		if event, found := ui.interaction_event_next(ctx, app.scope); found {
			append(&app.handled, event.pointer.x)
			return
		}
	}
	notes_and_log(app, ctx)
}

@(private="file")
queue_laid_out :: proc(app: ^App, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	app.hook_shown += 1
	for _, node in rt.nodes { if node.active && node.kind == .Scroll_Region { return } }
	app.partial += 1
}

@(private="file")
queue_push :: proc(h: ^Test_Handle(App), app: ^App, count: int) {
	for i in 0..<count {
		record: type_of(h.runtime.interaction_events[0])
		record.owner = app.scope
		record.event.kind = .Pointer
		record.event.pointer = {x=f32(i), kind=.Down}
		append(&h.runtime.interaction_events, record)
	}
}

@(test)
test_queued_input_is_delivered_once_and_never_lays_out_a_partial_tree :: proc(t: ^testing.T) {
	for count in ([7]int{1, 3, 7, 8, 9, 20, 70}) {
		app: App
		h, ok := app_open(t, &app, queue_render, after_frame=queue_laid_out, check_stale=false)
		defer app_close(&h, &app)
		if !ok { continue }
		app_type_and_scroll(t, &h)
		offset := log_offset(&h)
		app.partial, app.every, app.hook_shown = 0, 0, 0
		queue_push(&h, &app, count)
		status := refresh(&h)
		turns := 1
		// One turn stays short however much is queued, so the window can draw.
		testing.expect(t, last_turn(&h).discarded <= MAX_DESCRIPTIONS_PER_TURN*alicorn.DESCRIPTION_DISCARD_LIMIT, "discards are bounded")
		for h.runtime.invalidated && turns < 5 { status = advance_time(&h, 16_000_000); turns += 1 }
		testing.expectf(t, status == .Ok, "%d events: %s", count, last_turn_diagnostic(&h))
		testing.expect_value(t, len(app.handled), count)
		for x, i in app.handled { testing.expect_value(t, x, f32(i)) }
		testing.expect_value(t, app.partial, 0)
		testing.expect_value(t, log_offset(&h), offset)
		// ui.after_frame registered by every description runs once per frame.
		testing.expect_value(t, app.every, app.hook_shown)
		if count <= 20 { testing.expect_value(t, turns, 1) }
	}
}

// Events come first, so every other kind of input waits behind them.
@(private="file")
waiting_render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, key="pad", width=20, height=20) {
		app.scope, _ = ui.interaction_scope_current(ctx, app, {pointers={.Primary_Down}})
		if event, found := ui.interaction_event_next(ctx, app.scope); found { append(&app.handled, event.pointer.x); return }
	}
	if ui.button(ctx, "Press", key="press") { app.presses += 1; return }
	field := ui.text_field(ctx, "Notes", &app.notes, key="notes")
	if field.submitted { app.submits += 1; return }
	if field.changed { app.slides += 100; return }
	if ui.slider_f32(ctx, "Level", &app.level, 0, 10, 1, key="level", width=200) { app.slides += 1; return }
	if ui.column(ctx, key="log", height=60, overflow=.Scroll_Y) { for i in 0..<20 { ui.text(ctx, "line", key=u64(i)) } }
}

@(test)
test_input_that_waits_for_a_complete_description_is_not_lost :: proc(t: ^testing.T) {
	for count in ([4]int{0, 6, 8, 12}) {
		app: App
		h, ok := app_open(t, &app, waiting_render, after_frame=queue_laid_out, check_stale=false)
		defer app_close(&h, &app)
		if !ok { continue }
		app_type_and_scroll(t, &h)
		app.partial, app.slides = 0, 0
		offset := log_offset(&h)
		queue_push(&h, &app, count)
		// An edit, a submit, a slider value and a press, all before the host
		// describes again.
		field, _ := notes_node(&h)
		change := alicorn.process_text_edit(h.runtime, field, {.Insert, "Y"})
		alicorn.text_change_destroy(h.runtime, &change)
		testing.expect(t, alicorn.text_field_request_submit(h.runtime, field), "submit queued")
		for _, node in h.runtime.nodes {
			if node.active && node.kind == .Slider { node.control_pending = true; node.control_pending_value = 4 }
		}
		status := press(&h, "Press")
		testing.expectf(t, status == .Ok, "%d events: %s", count, last_turn_diagnostic(&h))
		testing.expect_value(t, len(app.handled), count)
		testing.expect_value(t, app.presses, 1)
		testing.expect_value(t, app.submits, 1)
		testing.expect_value(t, app.level, 4)
		testing.expectf(t, strings.contains(app.notes.text, "Y") && strings.count(app.notes.text, "Y") == 1, "the edit arrived once: %q", app.notes.text)
		testing.expect_value(t, app.partial, 0)
		testing.expect_value(t, log_offset(&h), offset)
	}
}

// Work after layout may change the model without asking for an update. The
// description that used to show such a change is the one now discarded.
@(private="file")
hook_change :: proc(state: rawptr, _: ^alicorn.Runtime) {
	app := cast(^App)state
	if app.pending { app.pending = false; app.hook_changes += 1 }
}

@(private="file")
hook_after_frame :: proc(app: ^App, _: ui.Application_Context) {
	if app.request == .None { hook_change(app, nil) }
}

@(private="file")
hook_render :: proc(app: ^App, ctx: ^ui.UI) {
	app.descriptions += 1
	if app.request == .After_Frame { _ = ui.after_frame(ctx, app, hook_change) }
	ui.text(ctx, "changes shown" if app.hook_changes > 0 else "no changes")
	if ui.button(ctx, "Go", key="go") { app.pending = true }
}

@(test)
test_changes_made_by_deferred_work_after_input_are_shown :: proc(t: ^testing.T) {
	for deferred in ([2]Request{.None, .After_Frame}) {
		app := App{request=deferred}
		h, ok := app_open(t, &app, hook_render, after_frame=hook_after_frame, check_stale=false)
		defer app_close(&h, &app)
		if !ok { continue }
		testing.expect(t, press(&h, "Go") == .Ok, last_turn_diagnostic(&h))
		testing.expect_value(t, app.hook_changes, 1)
		testing.expectf(t, expect_text(&h, "changes shown").ok, "%v: the change is on screen", deferred)

		// And then nothing more: a settled window describes and presents nothing.
		described, frames := app.descriptions, h.runtime.stats.frames_built
		for _ in 0..<20 { testing.expect(t, advance_time(&h, 16_000_000) == .Ok, last_turn_diagnostic(&h)) }
		testing.expect_value(t, h.runtime.stats.frames_built, frames)
		testing.expect_value(t, app.descriptions, described)
		testing.expect(t, !alicorn.presentation_needs_frame(h.runtime), "nothing left to present")
	}
}

@(private="file")
restless_render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.button(ctx, "Start", key="start") { app.open = true; return }
	if !app.open { return }
	#partial switch app.request {
	case .None: ui.invalidate(ctx, "clock changed")
	case .After_Frame:
		_ = ui.after_frame(ctx, app, proc(_: rawptr, rt: ^alicorn.Runtime) { alicorn.invalidate_root(rt, "measured the panel") })
	}
}

@(private="file")
restless_after_frame :: proc(app: ^App, window: ui.Application_Context) {
	if app.request == .Motion && app.open { ui.invalidate(window, "hook wants more") }
}

@(test)
test_an_app_that_never_settles_is_stopped_and_explained :: proc(t: ^testing.T) {
	for request in ([3]Request{.None, .After_Frame, .Motion}) {
		app := App{request=request}
		h, ok := app_open(t, &app, restless_render, after_frame=restless_after_frame, check_stale=false)
		defer app_close(&h, &app)
		if !ok { continue }
		status := press(&h, "Start")
		testing.expect_value(t, status, Status.Did_Not_Stabilize)
		turn := last_turn(&h)
		testing.expect(t, turn.descriptions-turn.discarded <= MAX_DESCRIPTIONS_PER_TURN, "the turn is bounded")
		message := last_turn_diagnostic(&h)
		expected := []string{
			`Started by: activation of "Start" (`, "discard_test.odin:", "1. discarded, because it delivered input",
			"This window last settled", "Suggestion:",
		}
		for text in expected { testing.expectf(t, strings.contains(message, text), "%v: missing %q in\n%s", request, text, message) }
		who := "another was requested: clock changed"
		#partial switch request {
		case .After_Frame: who = "the ui.after_frame callback scheduled at "
		case .Motion: who = "on_after_frame asked again: hook wants more"
		}
		testing.expectf(t, strings.contains(message, who), "%v: missing %q in\n%s", request, who, message)
		if request == .After_Frame { testing.expect(t, strings.contains(message, "asked again: measured the panel"), message) }
	}
}

// Under .Explicit nothing is described again, so nothing may be discarded.
@(test)
test_an_explicit_host_keeps_the_description_that_delivered_input :: proc(t: ^testing.T) {
	app: App
	h, status := open_host(&app, hook_render, interaction_update_policy=.Explicit, check_stale=false)
	defer close(&h)
	testing.expect_value(t, status, Status.Ok)
	app.descriptions = 0
	_ = click(&h, "Go")
	testing.expect(t, app.pending, "the handler ran")
	testing.expect_value(t, h.runtime.stats.descriptions_discarded, 0)
}
