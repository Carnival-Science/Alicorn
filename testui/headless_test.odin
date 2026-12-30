package testui

// An application meets the platform here as it does in a window: menus, file
// dialogs, close requests, timers, a second window and a held drag. Everything
// goes through the public API and an ordinary ui.Program.

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file") EDIT_PASTE :: alicorn.Action_ID(701)
@(private="file") EDIT_CLEAR :: alicorn.Action_ID(702)
@(private="file") FILE_SAVE :: alicorn.Action_ID(703)

// Desk is a one-document editor with a searchable list and a tool window.
@(private="file")
Desk :: struct {
	text, query: ui.Text_Buffer,
	main: ui.Application_Waker,
	dirty, closing: bool,
	pastes, clears, stops, wakes: int,
	saved_path, dialog_error, dropped: string,
	searches: int,
	search_pending: bool,
	menu_items: [3]alicorn.Menu_Item,
	menus: [1]alicorn.Menu,
	palette: Desk_Palette,
}

@(private="file")
Desk_Palette :: struct {
	desk: ^Desk,
	open, failed: bool,
	note: ui.Text_Buffer,
	stops, closes: int,
	keep_open: bool,
}

@(private="file")
desk_destroy :: proc(desk: ^Desk) {
	ui.text_buffer_destroy(&desk.text)
	ui.text_buffer_destroy(&desk.query)
	ui.text_buffer_destroy(&desk.palette.note)
	delete(desk.saved_path)
	delete(desk.dialog_error)
	delete(desk.dropped)
}

@(private="file")
replace_text :: proc(target: ^string, value: string) {
	copy := strings.clone(value)
	delete(target^)
	target^ = copy
}

@(private="file")
desk_program :: proc(desk: ^Desk) -> ui.Program(Desk) {
	desk.menu_items = {
		{kind=.Command, command=EDIT_PASTE, label="Paste", state={enabled=true}, shortcut={'V', {.Primary}}},
		{kind=.Command, command=EDIT_CLEAR, label="Clear", state={enabled=false}, shortcut={'K', {.Primary}}},
		{kind=.Command, command=FILE_SAVE, label="Save As", state={enabled=true}, shortcut={'S', {.Primary, .Shift}}},
	}
	desk.menus = {{label="Edit", items=desk.menu_items[:]}}
	desk.palette.desk = desk
	desk.text, _ = ui.text_buffer("")
	desk.query, _ = ui.text_buffer("")
	desk.palette.note, _ = ui.text_buffer("")
	return {
		render=desk_render,
		on_start=proc(desk: ^Desk, window: ui.Application_Context) { desk.main = ui.waker(window) },
		menus=desk.menus[:],
		on_menu_command=desk_command,
		on_dialog=proc(desk: ^Desk, window: ui.Application_Context, result: ^alicorn.File_Dialog_Result) {
			switch result.status {
			case .Accepted:
				replace_text(&desk.saved_path, result.paths[0])
				desk.dirty = false
				if desk.closing { ui.quit(window) }
			case .Cancelled: desk.closing = false
			case .Error:
				desk.closing = false
				replace_text(&desk.dialog_error, result.error)
			}
		},
		on_close_requested=proc(desk: ^Desk, window: ui.Application_Context) -> alicorn.Hosted_Close_Result {
			if !desk.dirty { return .Allow }
			desk.closing = true
			return .Defer
		},
		on_scheduled_wake=proc(desk: ^Desk, window: ui.Application_Context, class: ui.Scheduled_Wake_Class) {
			desk.searches += 1
			desk.search_pending = false
		},
		on_file_drop=proc(desk: ^Desk, window: ui.Application_Context, path: string) { replace_text(&desk.dropped, path) },
		on_wake=proc(desk: ^Desk, window: ui.Application_Context) { desk.wakes += 1 },
		on_stop=proc(desk: ^Desk) { desk.stops += 1 },
	}
}

@(private="file")
desk_command :: proc(desk: ^Desk, window: ui.Application_Context, command: alicorn.Action_ID) {
	switch command {
	case EDIT_PASTE:
		desk.pastes += 1
		text, ok := ui.clipboard_get(window)
		defer delete(text)
		if ok {
			joined := strings.concatenate({desk.text.text, text})
			defer delete(joined)
			_ = ui.text_buffer_set(&desk.text, joined)
			desk.dirty = true
		}
	case EDIT_CLEAR: desk.clears += 1
	case FILE_SAVE:
		_ = ui.open_file_dialog(window, {kind=.Save_File, title="Save As", initial_location="untitled.txt"})
	}
}

@(private="file")
desk_render :: proc(desk: ^Desk, ctx: ^ui.UI) {
	if ui.column(ctx, padding=8, gap=6) {
		if ui.text_field(ctx, "Document", &desk.text, key="document").changed { desk.dirty = true }
		if ui.text_field(ctx, "Search", &desk.query, key="search").changed {
			desk.search_pending = true
			_ = ui.schedule_after(ctx, .Frequent, 150_000_000)
		}
		if ui.button(ctx, "Float") {
			_ = ui.open_window(ctx, &desk.palette, palette_program(), title="Notes", width=300, height=200, always_on_top=true)
		}
		if desk.palette.note.text != "" { ui.text(ctx, desk.palette.note.text) }
		if desk.closing {
			ui.text(ctx, "Unsaved changes")
			if ui.button(ctx, "Save") {
				_ = ui.open_file_dialog(ctx, {kind=.Save_File, title="Save As"})
			}
			if ui.button(ctx, "Discard") { ui.quit(ctx) }
		}
	}
}

@(private="file")
palette_program :: proc() -> ui.Program(Desk_Palette) {
	return {
		render=proc(palette: ^Desk_Palette, ctx: ^ui.UI) {
			if ui.column(ctx, padding=8, gap=6) {
				// The main window shows this note too.
				_ = ui.text_field(ctx, "Note", &palette.note, key="note")
				if ui.button(ctx, "Dock") { ui.close_window(ctx) }
			}
		},
		on_start=proc(palette: ^Desk_Palette, window: ui.Application_Context) { palette.open = true },
		on_stop=proc(palette: ^Desk_Palette) { palette.open = false; palette.stops += 1 },
		on_open_failed=proc(palette: ^Desk_Palette) { palette.failed = true },
		on_close_requested=proc(palette: ^Desk_Palette, window: ui.Application_Context) -> alicorn.Hosted_Close_Result {
			palette.closes += 1
			return .Defer if palette.keep_open else .Allow
		},
	}
}

@(private="file")
desk_open :: proc(t: ^testing.T, desk: ^Desk, check_stale := CHECK_STALE_DEFAULT) -> (Test_Handle(Desk), bool) {
	h, status := open(desk, desk_program(desk), width=400, height=400, check_stale=check_stale)
	return h, testing.expect(t, status == .Ok, last_turn_diagnostic(&h))
}

@(test)
test_menu_shortcut_pastes_once :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk)
	defer close(&h)
	if !ok { return }
	set_clipboard_text(&h, "pasted")
	// The focused field has its own Paste. The menu item must be the only one.
	testing.expect_value(t, click(&h, "Document"), Status.Ok)
	testing.expect_value(t, press_key(&h, .V, primary=true), Status.Ok)
	testing.expect_value(t, desk.pastes, 1)
	testing.expect_value(t, desk.text.text, "pasted")
	// A held shortcut is consumed and does not run again.
	held := Input{kind=.Key, key=.V, repeat=true}
	when ODIN_OS == .Darwin { held.modifiers.super = true } else { held.modifiers.control = true }
	testing.expect_value(t, step(&h, held), Status.Ok)
	testing.expect_value(t, desk.pastes, 1)
	testing.expect_value(t, desk.text.text, "pasted")
}

@(test)
test_disabled_menu_command_does_not_run :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, choose_menu(&h, EDIT_CLEAR), Status.Command_Disabled)
	testing.expect_value(t, press_key(&h, .K, primary=true), Status.Ok)
	testing.expect_value(t, desk.clears, 0)
	desk.menu_items[1].state.enabled = true
	testing.expect_value(t, choose_menu(&h, EDIT_CLEAR), Status.Ok)
	testing.expect_value(t, press_key(&h, .K, primary=true), Status.Ok)
	testing.expect_value(t, desk.clears, 2)
}

@(test)
test_save_as_accepts_cancels_and_fails :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, accept_dialog(&h, "/tmp/early.txt"), Status.No_Dialog)

	testing.expect_value(t, press_key(&h, .S, primary=true, shift=true), Status.Ok)
	request, waiting := pending_dialog(&h)
	testing.expect(t, waiting)
	testing.expect_value(t, request.kind, alicorn.File_Dialog_Kind.Save_File)
	testing.expect_value(t, request.initial_location, "untitled.txt")
	testing.expect_value(t, accept_dialog(&h, "/a.txt", "/b.txt"), Status.No_Dialog)
	testing.expect_value(t, cancel_dialog(&h), Status.Ok)
	testing.expect_value(t, desk.saved_path, "")
	_, waiting = pending_dialog(&h)
	testing.expect(t, !waiting)

	testing.expect_value(t, choose_menu(&h, FILE_SAVE), Status.Ok)
	testing.expect_value(t, fail_dialog(&h, "no panel"), Status.Ok)
	testing.expect_value(t, desk.dialog_error, "no panel")

	testing.expect_value(t, choose_menu(&h, FILE_SAVE), Status.Ok)
	testing.expect_value(t, accept_dialog(&h, "/notes/plan.txt"), Status.Ok)
	testing.expect_value(t, desk.saved_path, "/notes/plan.txt")
}

@(test)
test_unsaved_changes_prevent_immediate_closure :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, click(&h, "Document"), Status.Ok)
	testing.expect_value(t, type_text(&h, "draft"), Status.Ok)
	testing.expect_value(t, request_close(&h), Status.Ok)
	testing.expect(t, !closed(&h))
	testing.expect(t, expect_text(&h, "Unsaved changes").ok)
	testing.expect_value(t, click(&h, "Save"), Status.Ok)
	testing.expect_value(t, cancel_dialog(&h), Status.Ok)
	testing.expect(t, !closed(&h) && desk.dirty)

	testing.expect_value(t, request_close(&h), Status.Ok)
	testing.expect_value(t, click(&h, "Save"), Status.Ok)
	testing.expect_value(t, accept_dialog(&h, "/notes/draft.txt"), Status.Ok)
	testing.expect(t, closed(&h))
	testing.expect_value(t, press_key(&h, .Tab), Status.Window_Closed)
	testing.expect_value(t, advance_time(&h, 1), Status.Window_Closed)
	close(&h)
	testing.expect_value(t, desk.stops, 1)
}

@(test)
test_debounced_search_runs_at_its_time :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, click(&h, "Search"), Status.Ok)
	testing.expect_value(t, type_text(&h, "a"), Status.Ok)
	testing.expect_value(t, advance_time(&h, 100_000_000), Status.Ok)
	// Another letter starts the wait again.
	testing.expect_value(t, type_text(&h, "b"), Status.Ok)
	testing.expect_value(t, advance_time(&h, 149_999_999), Status.Ok)
	testing.expect_value(t, desk.searches, 0)
	testing.expect_value(t, advance_time(&h, 1), Status.Ok)
	testing.expect_value(t, desk.searches, 1)
	testing.expect_value(t, advance_time(&h, 5_000_000_000), Status.Ok)
	testing.expect_value(t, desk.searches, 1)
}

@(test)
test_floating_window_opens_and_returns :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk)
	defer close(&h)
	if !ok { return }
	testing.expect(t, secondary_window(&h) == nil)
	testing.expect_value(t, click(&h, "Float"), Status.Ok)
	notes := secondary_window(&h)
	if !testing.expect(t, notes != nil && desk.palette.open) { return }
	testing.expect_value(t, click(notes, "Note"), Status.Ok)
	testing.expect_value(t, type_text(notes, "shared"), Status.Ok)
	testing.expect(t, expect_text(&h, "shared").ok, "the main window did not show the note")

	// The application may refuse the close button and still close it itself.
	desk.palette.keep_open = true
	testing.expect_value(t, request_close(notes), Status.Ok)
	testing.expect(t, !closed(notes) && desk.palette.closes == 1)
	testing.expect_value(t, click(notes, "Dock"), Status.Ok)
	testing.expect(t, closed(notes) && secondary_window(&h) == nil && !closed(&h))
	testing.expect_value(t, press_key(notes, .Tab), Status.Window_Closed)
	testing.expect_value(t, desk.palette.stops, 1)

	// It opens again, and closing the application closes it.
	testing.expect_value(t, click(&h, "Float"), Status.Ok)
	testing.expect(t, secondary_window(&h) != nil && secondary_window(&h) != notes)
	close(&h)
	testing.expect_value(t, desk.palette.stops, 2)
	testing.expect_value(t, desk.stops, 1)
}

@(test)
test_forgotten_update_in_the_other_window_is_reported :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk, check_stale=true)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, click(&h, "Float"), Status.Ok)
	notes := secondary_window(&h)
	if !testing.expect(t, notes != nil) { return }
	// State changed where Alicorn cannot see it, as in on_scroll or on_drag.
	_ = ui.text_buffer_set(&desk.palette.note, "lost")
	testing.expect_value(t, press_key(notes, .Tab), Status.Stale_Description)
	testing.expect(t, strings.contains(stale_text(notes), "the application's main window"), stale_text(notes))
	testing.expect_value(t, click(notes, "Note"), Status.Ok)
	testing.expect_value(t, type_text(notes, "!"), Status.Ok)
}

@(test)
test_focus_survives_switching_windows :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, click(&h, "Document"), Status.Ok)
	focus := last_turn(&h).focus
	testing.expect(t, focus != 0)
	// An unfinished composition ends when the window loses the keyboard.
	testing.expect_value(t, step(&h, Input{kind=.Text_Preedit, text="に"}), Status.Ok)
	testing.expect_value(t, deactivate(&h), Status.Ok)
	testing.expect_value(t, desk.text.text, "")
	testing.expect_value(t, activate(&h), Status.Ok)
	testing.expect_value(t, last_turn(&h).focus, focus)
	testing.expect_value(t, type_text(&h, "back"), Status.Ok)
	testing.expect_value(t, desk.text.text, "back")
	// The same holds for a second window.
	testing.expect_value(t, click(&h, "Float"), Status.Ok)
	notes := secondary_window(&h)
	if !testing.expect(t, notes != nil) { return }
	testing.expect_value(t, click(notes, "Note"), Status.Ok)
	testing.expect_value(t, activate(&h), Status.Ok)
	testing.expect_value(t, activate(notes), Status.Ok)
	testing.expect_value(t, type_text(notes, "n"), Status.Ok)
	testing.expect_value(t, desk.palette.note.text, "n")
}

@(test)
test_file_drop_and_wake_reach_the_program :: proc(t: ^testing.T) {
	desk: Desk
	defer desk_destroy(&desk)
	h, ok := desk_open(t, &desk)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, drop_file(&h, "/notes/in.txt"), Status.Ok)
	testing.expect_value(t, desk.dropped, "/notes/in.txt")
	ui.wake(desk.main)
	testing.expect(t, wake_pending(&h))
	testing.expect_value(t, wake(&h), Status.Ok)
	testing.expect_value(t, desk.wakes, 1)
	testing.expect(t, !wake_pending(&h))
}

@(private="file") ROW_COUNT :: 400
@(private="file") ROW_DRAG :: ui.Drag_Type(41)

@(private="file")
Long_List :: struct {
	first: int,
}

@(private="file")
long_list_render :: proc(app: ^Long_List, ctx: ^ui.UI) {
	if list, ok := ui.virtual_list(ctx, ROW_COUNT, 24, key="rows", height=240); ok {
		app.first = list.first
		for index in list.first..<list.last {
			_ = ui.button(ctx, "Row", key=u64(index+1), height=24)
			_ = ui.drag_source(ctx, ROW_DRAG, alicorn.Semantic_ID{namespace=1, value=u64(index+1)})
		}
	}
}

@(test)
test_virtualized_list_scrolls_during_a_held_drag :: proc(t: ^testing.T) {
	app: Long_List
	h, status := open(&app, long_list_render, width=300, height=240)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	pointer :: proc(h: ^Test_Handle(Long_List), kind: alicorn.Pointer_Kind, y: f32) -> Status {
		return step(h, Input{kind=.Pointer, pointer={kind=kind, x=60, y=y, button=alicorn.POINTER_BUTTON_PRIMARY}})
	}
	testing.expect_value(t, pointer(&h, .Down, 36), Status.Ok)
	testing.expect_value(t, pointer(&h, .Move, 120), Status.Ok)
	testing.expect_value(t, advance_time(&h, 500_000_000), Status.Ok)
	testing.expect_value(t, app.first, 0)
	// The pointer rests near the edge; only time passes.
	testing.expect_value(t, pointer(&h, .Move, 236), Status.Ok)
	testing.expect_value(t, advance_time(&h, 1_000_000_000), Status.Ok)
	scrolled := app.first
	testing.expect(t, scrolled > 0)
	testing.expect_value(t, advance_time(&h, 1_000_000_000), Status.Ok)
	testing.expect(t, app.first > scrolled)
	scrolled = app.first
	testing.expect_value(t, pointer(&h, .Up, 236), Status.Ok)
	testing.expect_value(t, advance_time(&h, 1_000_000_000), Status.Ok)
	testing.expect_value(t, app.first, scrolled)
}

@(private="file")
Pinned :: struct { pinned, answered: bool }

@(test)
test_primary_window_is_pinned_only_when_the_host_agrees :: proc(t: ^testing.T) {
	program := ui.Program(Pinned){render=proc(p: ^Pinned, ctx: ^ui.UI) {
		if ui.button(ctx, "Pin") {
			p.answered = ui.set_primary_window_always_on_top(ctx, !p.pinned)
			if p.answered { p.pinned = !p.pinned }
		}
	}}
	p: Pinned
	h, status := open(&p, program, width=200, height=100)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)
	testing.expect_value(t, click(&h, "Pin"), Status.Ok)
	testing.expect(t, p.pinned && always_on_top(&h), "the window is above others")
	refuse_always_on_top(&h)
	testing.expect_value(t, click(&h, "Pin"), Status.Ok)
	testing.expect(t, !p.answered && p.pinned && always_on_top(&h), "a refusal changes nothing")
}
