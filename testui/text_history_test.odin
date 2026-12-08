package testui

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"

// Undo and redo through the same key path hosts use, with the value owned by
// the application.

@(private="file")
type_keys :: proc(handle: ^Test_Handle(Edit_App), text: string) {
	for index in 0..<len(text) {
		_ = step(handle, Input{kind=.Text_Commit, text=text[index:index+1]})
	}
}

@(test)
test_text_history_groups_words_and_restores_selection :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	testing.expect_value(t, alicorn.text_history_bytes(handle.runtime), 0)
	type_keys(&handle, "one two")
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "one")
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "")
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "")
	press(t, &handle, .Redo)
	press(t, &handle, .Redo)
	testing.expect_value(t, app.value, "one two")
	testing.expect_value(t, retained(&handle, &app), "one two")

	// Replacing a selection brings the selection back with the text.
	select_bytes(&handle, &app, 7, 4)
	type_keys(&handle, "x")
	testing.expect_value(t, app.value, "one x")
	press(t, &handle, .Undo)
	node := handle.runtime.nodes[app.field]
	testing.expect_value(t, app.value, "one two")
	testing.expect(t, node.selection_anchor.byte == 7 && node.selection_focus.byte == 4, "selection direction is restored")

	// A new edit ends redo.
	select_bytes(&handle, &app, 7, 7)
	type_keys(&handle, "!")
	press(t, &handle, .Redo)
	testing.expect_value(t, app.value, "one two!")
}

@(test)
test_text_history_blocks_are_single_steps :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "alpha beta")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	select_bytes(&handle, &app, 10, 10)
	press(t, &handle, .Backspace)
	press(t, &handle, .Backspace)
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "alpha beta") // one run

	press(t, &handle, .Delete_Word_Backward)
	press(t, &handle, .Delete_Line_Backward)
	testing.expect_value(t, app.value, "")
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "alpha ")
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "alpha beta")

	delete(fake.contents)
	fake.contents = strings.clone("XY")
	press(t, &handle, .Select_All)
	press(t, &handle, .Cut)
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "alpha beta")
	fake.result = .Success
	delete(fake.contents)
	fake.contents = strings.clone("pasted")
	press(t, &handle, .Select_All)
	press(t, &handle, .Paste)
	type_keys(&handle, "s")
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "pasted")
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "alpha beta")
}

@(test)
test_text_history_survives_focus_changes :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "report")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	select_bytes(&handle, &app, 6, 6)
	type_keys(&handle, ".txt")
	testing.expect(t, alicorn.focus(handle.runtime, app.other))
	_ = step(&handle, Input{kind=.Text_Commit, text="!"})
	testing.expect(t, alicorn.focus(handle.runtime, app.field))
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "report")
	testing.expect(t, alicorn.text_field_can_undo(handle.runtime, app.other), "each field keeps its own history")
}

@(test)
test_text_history_follows_application_ownership :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	type_keys(&handle, "abc")
	// A rejected keystroke does not cost the rest of the history.
	app.reject = true
	type_keys(&handle, "d")
	testing.expect_value(t, retained(&handle, &app), "abc")
	app.reject = false
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "")
	press(t, &handle, .Redo)
	testing.expect_value(t, app.value, "abc")

	// A rejected undo leaves the text, and undo still works afterwards.
	app.reject = true
	press(t, &handle, .Undo)
	testing.expect_value(t, retained(&handle, &app), "abc")
	app.reject = false
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "")
	press(t, &handle, .Redo)

	// A value the application replaced cannot be undone into.
	delete(app.value)
	app.value = strings.clone("server value")
	alicorn.invalidate_root(handle.runtime, "application replaced the value")
	_ = step(&handle, Input{kind=.Key, key=.Left})
	testing.expect(t, !alicorn.text_field_can_undo(handle.runtime, app.field))
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "server value")
}

@(test)
test_text_history_composition_and_graphemes :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "e")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	select_bytes(&handle, &app, 1, 1)
	// A combining mark joins the previous letter into one grapheme.
	_ = step(&handle, Input{kind=.Text_Commit, text="́"})
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "e")
	press(t, &handle, .Redo)

	_ = step(&handle, Input{kind=.Text_Preedit, text="にほ", composition_length_char=2})
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "é")
	_ = step(&handle, Input{kind=.Text_Commit, text="日本"})
	testing.expect_value(t, app.value, "é日本")
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "é")
	_, build := alicorn.begin_frame(handle.runtime)
	testing.expect(t, !build, "undo leaves the runtime idle")
}

@(test)
test_text_history_shares_a_bounded_budget_and_releases_with_nodes :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)
	rt := handle.runtime

	alicorn.text_history_set_budget(rt, 1024)
	for _ in 0..<40 {
		type_keys(&handle, "word ")
		testing.expect(t, alicorn.text_history_bytes(rt) <= 1024)
	}
	testing.expect(t, alicorn.text_field_can_undo(rt, app.field), "recent steps are kept")
	// The older field gives up space to the one being edited.
	testing.expect(t, alicorn.focus(rt, app.other))
	for _ in 0..<40 { _ = step(&handle, Input{kind=.Text_Commit, text="ab"}) }
	testing.expect(t, alicorn.text_history_bytes(rt) <= 1024)
	testing.expect(t, !alicorn.text_field_can_undo(rt, app.field))
	testing.expect(t, alicorn.text_field_can_undo(rt, app.other))

	app.hide_other = true
	alicorn.invalidate_root(rt, "remove the field")
	_ = step(&handle, Input{kind=.Key, key=.Left})
	testing.expect_value(t, alicorn.text_history_bytes(rt), 0)

	alicorn.text_history_set_budget(rt, -1)
	testing.expect(t, alicorn.focus(rt, app.field))
	type_keys(&handle, "off")
	testing.expect_value(t, alicorn.text_history_bytes(rt), 0)
}

// show gives the field an application value and describes a frame, with no edit.
@(private="file")
show :: proc(handle: ^Test_Handle(Edit_App), app: ^Edit_App, value: string) {
	delete(app.value)
	app.value = strings.clone(value)
	alicorn.invalidate_root(handle.runtime, "application replaced the value")
	_ = step(handle, Input{kind=.Time_Advance})
}

@(test)
test_text_history_does_not_return_after_an_external_replacement :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := edit_open(t, &app, &fake, "")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)
	rt := handle.runtime

	// Restoring a string that was once recorded does not restore its history.
	type_keys(&handle, "abc")
	show(&handle, &app, "server value")
	testing.expect_value(t, retained(&handle, &app), "server value")
	show(&handle, &app, "abc")
	testing.expect_value(t, retained(&handle, &app), "abc")
	testing.expect(t, !alicorn.text_field_can_undo(rt, app.field))
	testing.expect(t, !alicorn.text_field_can_redo(rt, app.field))
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "abc")
	testing.expect_value(t, alicorn.text_history_bytes(rt), 0)

	// A replacement that happens to equal a recorded value, such as clearing a
	// field after submitting it, is still a replacement.
	show(&handle, &app, "")
	type_keys(&handle, "message")
	show(&handle, &app, "")
	press(t, &handle, .Redo)
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "")

	// The field need not be focused when it is replaced.
	type_keys(&handle, "draft")
	testing.expect(t, alicorn.focus(rt, app.other))
	show(&handle, &app, "other record")
	show(&handle, &app, "draft")
	testing.expect(t, alicorn.focus(rt, app.field))
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "draft")

	// Editing after a replacement starts a new history.
	type_keys(&handle, "!")
	press(t, &handle, .Undo)
	press(t, &handle, .Undo)
	testing.expect_value(t, app.value, "draft")
}
