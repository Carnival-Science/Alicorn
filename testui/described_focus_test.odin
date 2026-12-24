package testui

import "core:fmt"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Fixtures for Runtime state that an application reads while describing and
// that the same frame then changes. docs/research/runtime-state-read-while-describing.md

Reads_App :: struct {
	overlay, hide_editor, watch_focus, in_region, hide_menu, disable_submit: bool,
	editor, dialog: alicorn.Node_ID,
	lines, caret_line: int,
	guesses: bool,
	descriptions: int,
	a, b: alicorn.Node_ID,
}

reads_focus_render :: proc(app: ^Reads_App, ctx: ^ui.UI) {
	app.descriptions += 1
	if ui.column(ctx, key="main") {
		if app.in_region {
			if id, reused := alicorn.region_begin(ctx, "status", 1); id != 0 && !reused {
				reads_focus_status(app, ctx)
				alicorn.region_end(ctx, id, false, 0)
			}
		} else if app.watch_focus { reads_focus_status(app, ctx) }
		if !app.hide_editor { app.editor = alicorn.text_field(ctx, "text", key="editor", style=ui.layout_style(height=30)) }
		alicorn.button(ctx, "Other", key="other")
	}
}

reads_focus_status :: proc(app: ^Reads_App, ctx: ^ui.UI) {
	focused := app.editor != 0 && alicorn.focused_node(ctx.runtime) == app.editor
	ui.text(ctx, "Editor focused" if focused else "Editor not focused", key="status")
}

reads_focus_overlays :: proc(app: ^Reads_App, ctx: ^ui.UI) {
	if !app.overlay { return }
	if alicorn.modal_overlay_begin(ctx, "dialog") != 0 {
		app.dialog = alicorn.text_field(ctx, "", key="query", style=ui.layout_style(height=30))
		alicorn.modal_overlay_end(ctx)
	}
}

reads_focus_open :: proc(t: ^testing.T, app: ^Reads_App) -> (h: Test_Handle(Reads_App), ok: bool) {
	status: Status
	h, status = open_host(app, reads_focus_render, render_overlays=reads_focus_overlays, check_stale=true)
	ok = testing.expect_value(t, status, Status.Ok) && testing.expect(t, alicorn.focus(h.runtime, app.editor)) &&
		testing.expect_value(t, refresh(&h), Status.Ok) && testing.expect(t, expect_text(&h, "Editor focused").ok)
	return
}

// Reconciliation moves focus into a dialog after the status was described.
// Modal focus ownership asks for the second description itself.
@(test)
test_focus_read_follows_a_dialog_that_takes_focus :: proc(t: ^testing.T) {
	app := Reads_App{watch_focus=true}
	h, ok := reads_focus_open(t, &app)
	defer close(&h)
	if !ok { return }
	app.overlay = true
	testing.expectf(t, refresh(&h) == .Ok, "%s", stale_text(&h))
	testing.expect_value(t, last_turn(&h).descriptions, 2)
	testing.expect_value(t, alicorn.focused_node(h.runtime), app.dialog)
	testing.expect(t, expect_text(&h, "Editor not focused").ok)
}

// The focused node is no longer described, so focus falls to another control.
@(test)
test_focus_read_follows_a_removed_focus_owner :: proc(t: ^testing.T) {
	app := Reads_App{watch_focus=true}
	h, ok := reads_focus_open(t, &app)
	defer close(&h)
	if !ok { return }
	app.hide_editor = true
	testing.expectf(t, refresh(&h) == .Ok, "%s", stale_text(&h))
	testing.expect_value(t, last_turn(&h).descriptions, 2)
}

// A menu takes focus during the description that adds it, and gives it back in
// the one that no longer describes it.
@(test)
test_focus_read_follows_a_context_menu :: proc(t: ^testing.T) {
	app := Reads_App{watch_focus=true}
	h, status := open_host(&app, reads_focus_render, render_overlays=proc(app: ^Reads_App, ctx: ^ui.UI) {
		if app.hide_menu { return }
		if alicorn.context_menu_begin(ctx, "menu") {
			alicorn.context_menu_item(ctx, alicorn.Action_ID(1), "Rename")
			_ = alicorn.context_menu_end(ctx)
		}
	}, check_stale=true)
	defer close(&h)
	testing.expect_value(t, status, Status.Ok)
	alicorn.focus(h.runtime, app.editor)
	testing.expect_value(t, refresh(&h), Status.Ok)
	alicorn.context_menu_open(h.runtime, {10, 10, 1, 1}, app.editor)
	testing.expectf(t, refresh(&h) == .Ok, "%s", stale_text(&h))
	testing.expect_value(t, last_turn(&h).descriptions, 2)
	testing.expect(t, expect_text(&h, "Editor not focused").ok)
	app.hide_menu = true
	testing.expectf(t, refresh(&h) == .Ok, "%s", stale_text(&h))
	testing.expect_value(t, last_turn(&h).descriptions, 2)
	testing.expect(t, expect_text(&h, "Editor focused").ok)
}

// A control that is disabled loses focus to another one. node_info reads focus
// as focused_node does.
reads_disabled_render :: proc(app: ^Reads_App, ctx: ^ui.UI) {
	app.descriptions += 1
	if ui.column(ctx, key="main") {
		focused, _ := alicorn.node_info(ctx.runtime, alicorn.focused_node(ctx.runtime))
		ui.text(ctx, fmt.tprintf("focus on %v", focused.kind), key="status")
		_ = alicorn.checkbox(ctx, "Submit", false, key="submit", disabled=app.disable_submit)
		alicorn.button(ctx, "Other", key="other")
	}
}

@(test)
test_focus_read_follows_a_disabled_focus_owner :: proc(t: ^testing.T) {
	app: Reads_App
	h, status := open(&app, reads_disabled_render, check_stale=true)
	defer close(&h)
	testing.expect_value(t, status, Status.Ok)
	testing.expect_value(t, step(&h, {kind=.Key, key=.Tab}), Status.Ok)
	testing.expect(t, expect_text(&h, "focus on Checkbox").ok)
	app.disable_submit = true
	testing.expectf(t, refresh(&h) == .Ok, "%s", stale_text(&h))
	testing.expect_value(t, last_turn(&h).descriptions, 2)
	testing.expect(t, expect_text(&h, "focus on Button").ok)
}

// A reused region keeps what it described, as it does after focus(). The region
// revision must include everything the region reads.
@(test)
test_focus_read_in_a_region_still_needs_a_revision :: proc(t: ^testing.T) {
	app := Reads_App{in_region=true}
	// Stale on purpose: the test calls the check itself.
	h, status := open(&app, reads_focus_render, check_stale=false)
	defer close(&h)
	testing.expect_value(t, status, Status.Ok)
	alicorn.focus(h.runtime, app.editor)
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, check_stale(&h), Status.Stale_Description)
	testing.expectf(t, strings.contains(stale_text(&h), `region "status" was reused`), "%s", stale_text(&h))
}

// An application that does not read focus pays nothing when focus moves.
@(test)
test_unread_focus_costs_no_description :: proc(t: ^testing.T) {
	app: Reads_App
	h, status := open_host(&app, reads_focus_render, render_overlays=reads_focus_overlays)
	defer close(&h)
	testing.expect_value(t, status, Status.Ok)
	alicorn.focus(h.runtime, app.editor)
	_ = refresh(&h)
	app.hide_editor = true
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, last_turn(&h).descriptions, 1)
	testing.expect_value(t, h.runtime.stats.described_focus_corrections, u64(0))
}

// Each description removes the button that has focus, so focus never rests.
reads_oscillating_render :: proc(app: ^Reads_App, ctx: ^ui.UI) {
	app.descriptions += 1
	focused := alicorn.focused_node(ctx.runtime)
	if ui.column(ctx, key="main") {
		if app.a == 0 || focused != app.a { app.a, _ = alicorn.button_ex(ctx, "A", key="a", explicit_key=true) }
		if app.b == 0 || focused != app.b { app.b, _ = alicorn.button_ex(ctx, "B", key="b", explicit_key=true) }
	}
}

@(test)
test_focus_read_that_changes_focus_stops :: proc(t: ^testing.T) {
	app: Reads_App
	// Counts descriptions; the check adds one.
	h, status := open(&app, reads_oscillating_render, check_stale=false)
	defer close(&h)
	testing.expect_value(t, status, Status.Ok)
	alicorn.focus(h.runtime, app.a)
	before := app.descriptions
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, app.descriptions-before, 1+alicorn.DESCRIBED_FOCUS_CORRECTION_LIMIT)
	testing.expect_value(t, h.runtime.stats.described_focus_limit_hits, u64(1))
	testing.expect(t, !alicorn.description_requested(h.runtime), "the application is idle")
	// The next real event gets its own allowance.
	before = app.descriptions
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, app.descriptions-before, 1+alicorn.DESCRIBED_FOCUS_CORRECTION_LIMIT)
}

// Moving through a menu changes focus in a retained frame.
@(test)
test_focus_read_during_menu_navigation :: proc(t: ^testing.T) {
	for watch in ([2]bool{false, true}) {
		app := Reads_App{watch_focus=watch}
		// Counts descriptions; the check adds one.
		h, status := open_host(&app, reads_focus_render, render_overlays=proc(app: ^Reads_App, ctx: ^ui.UI) {
			if alicorn.context_menu_begin(ctx, "menu") {
				alicorn.context_menu_item(ctx, alicorn.Action_ID(1), "Rename")
				alicorn.context_menu_item(ctx, alicorn.Action_ID(2), "Remove")
				_ = alicorn.context_menu_end(ctx)
			}
		}, check_stale=false)
		defer close(&h)
		testing.expect_value(t, status, Status.Ok)
		alicorn.focus(h.runtime, app.editor)
		_ = refresh(&h)
		alicorn.context_menu_open(h.runtime, {10, 10, 1, 1}, app.editor)
		testing.expect_value(t, refresh(&h), Status.Ok)
		before := app.descriptions
		testing.expect_value(t, step(&h, {kind=.Key, key=.Down}), Status.Ok)
		// One extra description for each row, only when focus was read.
		testing.expect_value(t, app.descriptions-before, 1 if watch else 0)
		// Each move has its own allowance, however many follow one another.
		for _ in 0..<2*alicorn.DESCRIBED_FOCUS_CORRECTION_LIMIT {
			before = app.descriptions
			testing.expect_value(t, step(&h, {kind=.Key, key=.Down}), Status.Ok)
			testing.expect_value(t, app.descriptions-before, 1 if watch else 0)
		}
		testing.expect_value(t, h.runtime.stats.described_focus_limit_hits, u64(0))
	}
}

// The caret's row is described and asked about in one description. A row that
// is new has not been laid out, so its caret geometry is not valid yet.
reads_caret_render :: proc(app: ^Reads_App, ctx: ^ui.UI) {
	app.descriptions += 1
	if ui.column(ctx, key="main") {
		region := alicorn.scroll_region_begin(ctx, key=alicorn.key_string("lines"), viewport_height=200,
			content_height=2000, style=ui.layout_style(.Column, width=300, height=200), label="lines")
		anchor: alicorn.Node_ID
		for i in 0..<app.lines {
			id := ui.text(ctx, fmt.tprintf("line %d", i), key=alicorn.key_u64(u64(i)), style=ui.layout_style(height=20))
			if i == app.caret_line { anchor = id }
		}
		alicorn.scroll_region_end(ctx)
		caret := alicorn.text_node_caret_geometry(ctx.runtime, anchor, {})
		view := alicorn.scroll_region_state(ctx.runtime, region.id).viewport_bounds
		off_screen := caret.rect.y >= view.y+view.h
		if !caret.valid { off_screen = app.guesses }
		if off_screen { ui.text(ctx, "Caret off screen", key="cue") }
	}
}

// Geometry belongs to the previous layout. An application that turns "not laid
// out yet" into an answer shows that answer until something else describes it.
@(test)
test_caret_geometry_belongs_to_the_previous_layout :: proc(t: ^testing.T) {
	for guesses in ([2]bool{true, false}) {
		app := Reads_App{lines=3, caret_line=2, guesses=guesses}
		// Stale on purpose: the test calls the check itself.
		h, status := open(&app, reads_caret_render, check_stale=false)
		defer close(&h)
		testing.expect_value(t, status, Status.Ok)
		_ = check_stale(&h)
		app.lines, app.caret_line = 4, 3
		testing.expect_value(t, refresh(&h), Status.Ok)
		testing.expect_value(t, last_turn(&h).descriptions, 1)
		testing.expect_value(t, check_stale(&h), Status.Stale_Description if guesses else Status.Ok)
	}
}
