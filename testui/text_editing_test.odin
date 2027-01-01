package testui

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import clipboard "alicorn:host/clipboard"

// Text_Field editing through the host-neutral key path, with the value owned by
// the application and a clipboard whose answers the test controls.

Edit_App :: struct {
	value: string, // application-owned, heap allocated
	other_value: string, // empty until the second field is edited
	reject: bool,
	changes: int,
	other_focus: bool,
	hide_other, own_menu, suppress: bool,
	field, other: alicorn.Node_ID,
}

edit_render :: proc(app: ^Edit_App, ui: ^alicorn.UI) {
	if alicorn.container_begin(ui, .Container, key=alicorn.key_string("edit-root"),
		style=alicorn.layout_style(.Column, height=alicorn.LAYOUT_SIZE_FIT_CONTENT)) == 0 { return }
	app.field = alicorn.text_field(ui, app.value, key=alicorn.key_string("edit-field"),
		style=alicorn.layout_style(width=400, height=30))
	if app.suppress { _ = alicorn.text_field_context_menu_suppress(ui, app.field) }
	app.other = 0
	if !app.hide_other {
		app.other = alicorn.text_field(ui, app.other_value, key=alicorn.key_string("edit-other"),
			style=alicorn.layout_style(width=400, height=30))
	}
	alicorn.container_end(ui)
}

edit_change :: proc(state: rawptr, rt: ^alicorn.Runtime, change: alicorn.Text_Change) {
	app := cast(^Edit_App)state
	app.changes += 1
	if app.reject { return }
	if change.node == app.field {
		delete(app.value)
		app.value = strings.clone(change.text)
	} else if change.node == app.other {
		delete(app.other_value)
		app.other_value = strings.clone(change.text)
	}
}

Fake_Clipboard :: struct {
	contents: string,
	// result answers every request. With defer_replies the test replies later.
	result: clipboard.Clipboard_Result,
	defer_replies: bool,
	writes, reads: int,
	request: clipboard.Clipboard_Request_ID,
	data: rawptr,
	completion: clipboard.Clipboard_Completion_Proc,
}

fake_read :: proc(data: rawptr, id: clipboard.Clipboard_Request_ID, completion_data: rawptr, completion: clipboard.Clipboard_Completion_Proc) -> bool {
	fake := cast(^Fake_Clipboard)data
	fake.reads += 1
	fake.request, fake.data, fake.completion = id, completion_data, completion
	if !fake.defer_replies { completion(completion_data, id, fake.result, fake.contents) }
	return true
}

fake_write :: proc(data: rawptr, id: clipboard.Clipboard_Request_ID, text: string, completion_data: rawptr, completion: clipboard.Clipboard_Completion_Proc) -> bool {
	fake := cast(^Fake_Clipboard)data
	fake.writes += 1
	if fake.result == .Success {
		delete(fake.contents)
		fake.contents = strings.clone(text)
	}
	fake.request, fake.data, fake.completion = id, completion_data, completion
	if !fake.defer_replies { completion(completion_data, id, fake.result, "") }
	return true
}

fake_reply :: proc(fake: ^Fake_Clipboard) {
	fake.completion(fake.data, fake.request, fake.result, fake.contents)
}

fake_sink :: proc(data: rawptr, rt: ^alicorn.Runtime, change: alicorn.Text_Change) {
	alicorn.application_dispatch_text_change(rt, data, edit_change, change)
}


edit_open :: proc(t: ^testing.T, app: ^Edit_App, fake: ^Fake_Clipboard, value: string) -> (handle: Test_Handle(Edit_App), ok: bool) {
	app.value = strings.clone(value)
	fake.contents = strings.clone("")
	status: Status
	handle, status = open_host(app, edit_render, on_text_change=edit_change)
	if !testing.expect(t, status == .Ok) { return {}, false }
	alicorn.text_field_clipboard_bind(handle.runtime,
		clipboard.Clipboard_Service{data=fake, read_text=fake_read, write_text=fake_write}, rawptr(app), fake_sink)
	testing.expect(t, alicorn.focus(handle.runtime, app.field))
	return handle, true
}


edit_close :: proc(handle: ^Test_Handle(Edit_App), app: ^Edit_App, fake: ^Fake_Clipboard) {
	close(handle)
	delete(app.value)
	delete(app.other_value)
	delete(fake.contents)
}


press :: proc(t: ^testing.T, handle: ^Test_Handle(Edit_App), key: Key, shift := false) {
	status := step(handle, Input{kind=.Key, key=key, modifiers={shift=shift}})
	testing.expectf(t, status == .Ok, "key %v: %v", key, status)
}


retained :: proc(handle: ^Test_Handle(Edit_App), app: ^Edit_App) -> string {
	value, _ := alicorn.text_field_value(handle.runtime, app.field)
	return value
}


select_bytes :: proc(handle: ^Test_Handle(Edit_App), app: ^Edit_App, anchor, focus: int) {
	_ = alicorn.set_text_selection(handle.runtime, app.field, anchor, focus)
}

@(test)
test_text_editing_line_delete_and_select_all :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "one two three")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	select_bytes(&handle, &app, 7, 7)
	press(t, &handle, .Delete_Line_Backward)
	testing.expect_value(t, app.value, " three")
	testing.expect_value(t, app.changes, 1)
	press(t, &handle, .Delete_Line_Forward)
	testing.expect_value(t, app.value, "")

	// A selection is removed rather than extended to the line edge.
	press(t, &handle, .Select_All)
	_ = step(&handle, Input{kind=.Text_Commit, text="alpha beta"})
	select_bytes(&handle, &app, 5, 0)
	press(t, &handle, .Delete_Line_Backward)
	testing.expect_value(t, app.value, " beta")

	press(t, &handle, .Select_All)
	_ = step(&handle, Input{kind=.Text_Commit, text="replaced"})
	testing.expect_value(t, app.value, "replaced")
	testing.expect(t, app.field == alicorn.focused_node(handle.runtime), "editing keeps identity and focus")
}

@(test)
test_text_editing_line_commands_stop_at_line_breaks :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "first\nsecond")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	select_bytes(&handle, &app, 9, 9)
	press(t, &handle, .Line_Start, shift=true)
	node := handle.runtime.nodes[app.field]
	testing.expect(t, node.selection_anchor.byte == 9 && node.selection_focus.byte == 6, "Shift extends to the line start")
	select_bytes(&handle, &app, 9, 9)
	press(t, &handle, .Delete_Line_Backward)
	testing.expect_value(t, app.value, "first\nond")
	press(t, &handle, .Delete_Line_Backward)
	testing.expect_value(t, app.value, "firstond")
}

@(test)
test_text_editing_deletes_whole_graphemes :: proc(t: ^testing.T) {
	// A family emoji and a combining accent are each one grapheme.
	family :: "👨‍👩‍👧"
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "a " + family + " é")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	select_bytes(&handle, &app, len(app.value), len(app.value))
	press(t, &handle, .Backspace)
	testing.expect_value(t, app.value, "a " + family + " ")
	press(t, &handle, .Delete_Word_Backward)
	testing.expect_value(t, app.value, "a ")

	press(t, &handle, .Select_All)
	fake.result = .Success
	delete(fake.contents)
	fake.contents = strings.clone("x" + family + "y")
	press(t, &handle, .Paste)
	testing.expect_value(t, app.value, "x" + family + "y")
	// An offset inside the cluster is widened to the whole cluster.
	select_bytes(&handle, &app, 1, 3)
	press(t, &handle, .Cut)
	testing.expect_value(t, fake.contents, family)
	testing.expect_value(t, app.value, "xy")
}

@(test)
test_text_clipboard_copy_cut_paste_deliver_once :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "hello world")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	press(t, &handle, .Copy)
	testing.expect_value(t, fake.writes, 0)

	select_bytes(&handle, &app, 11, 6) // backwards selection
	press(t, &handle, .Copy)
	testing.expect_value(t, fake.contents, "world")
	testing.expect_value(t, app.changes, 0)

	press(t, &handle, .Cut)
	testing.expect_value(t, app.value, "hello ")
	testing.expect_value(t, app.changes, 1)

	select_bytes(&handle, &app, 0, 0)
	press(t, &handle, .Paste)
	testing.expect_value(t, app.value, "worldhello ")
	testing.expect_value(t, app.changes, 2)
	testing.expect_value(t, retained(&handle, &app), app.value)
	_, build := alicorn.begin_frame(handle.runtime)
	testing.expect(t, !build, "a finished edit leaves the runtime idle")
}

@(test)
test_text_clipboard_failures_never_mutate :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "keep me")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	failures := [?]clipboard.Clipboard_Result{.Unsupported, .Permission_Denied, .Unavailable, .Too_Large, .Cancelled, .Failed}
	for failure in failures {
		fake.result = failure
		select_bytes(&handle, &app, 0, 4)
		press(t, &handle, .Cut)
		press(t, &handle, .Paste)
		testing.expectf(t, app.value == "keep me" && app.changes == 0 && retained(&handle, &app) == "keep me",
			"%v must leave the text alone", failure)
	}
	// An empty clipboard does not delete the selection.
	fake.result = .Success
	delete(fake.contents)
	fake.contents = strings.clone("")
	press(t, &handle, .Paste)
	testing.expect_value(t, app.value, "keep me")
}

@(test)
test_text_clipboard_drops_stale_completions :: proc(t: ^testing.T) {
	app: Edit_App
	fake := Fake_Clipboard{defer_replies=true}
	handle, ok := edit_open(t, &app, &fake, "abcdef")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	// The selection moved while the browser was deciding.
	select_bytes(&handle, &app, 0, 3)
	press(t, &handle, .Cut)
	select_bytes(&handle, &app, 3, 6)
	fake_reply(&fake)
	testing.expect_value(t, app.value, "abcdef")

	// The value changed.
	select_bytes(&handle, &app, 0, 3)
	press(t, &handle, .Cut)
	_ = step(&handle, Input{kind=.Text_Commit, text="Z"})
	fake_reply(&fake)
	testing.expect_value(t, app.value, "Zdef")

	// Focus left and came back.
	press(t, &handle, .Paste)
	testing.expect(t, alicorn.focus(handle.runtime, app.other))
	testing.expect(t, alicorn.focus(handle.runtime, app.field))
	fake_reply(&fake)
	testing.expect_value(t, app.value, "Zdef")

	// A superseded request's answer is ignored; the newest applies once.
	delete(fake.contents)
	fake.contents = strings.clone("+")
	press(t, &handle, .Paste)
	first_id := fake.request
	press(t, &handle, .Paste)
	changes := app.changes
	fake.completion(fake.data, first_id, .Success, "old")
	fake_reply(&fake)
	fake_reply(&fake)
	testing.expect_value(t, app.changes, changes+1)
	testing.expect(t, strings.contains(app.value, "+") && !strings.contains(app.value, "old"))
}

@(test)
test_text_clipboard_respects_application_rejection_and_ime :: proc(t: ^testing.T) {
	app := Edit_App{reject=true}
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "fixed")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	press(t, &handle, .Select_All)
	press(t, &handle, .Cut)
	testing.expect_value(t, app.changes, 1)
	testing.expect_value(t, app.value, "fixed")
	testing.expect_value(t, retained(&handle, &app), "fixed")

	_ = step(&handle, Input{kind=.Text_Preedit, text="ん", composition_length_char=1})
	writes := fake.writes
	press(t, &handle, .Copy)
	press(t, &handle, .Delete_Line_Backward)
	testing.expect_value(t, fake.writes, writes)
	testing.expect_value(t, app.changes, 1)
}

@(test)
test_text_paste_is_single_line_and_bounded :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	delete(fake.contents)
	fake.contents = strings.clone("a\r\nb\nc\rd\r\n\r\n")
	press(t, &handle, .Paste)
	testing.expect_value(t, app.value, "a b c d")

	delete(fake.contents)
	fake.contents = strings.repeat("x", alicorn.TEXT_FIELD_PASTE_MAX_BYTES+1)
	press(t, &handle, .Paste)
	testing.expect_value(t, app.value, "a b c d")

	delete(fake.contents)
	fake.contents = strings.clone("\xff\xfe")
	press(t, &handle, .Paste)
	testing.expect_value(t, app.value, "a b c d")
}
