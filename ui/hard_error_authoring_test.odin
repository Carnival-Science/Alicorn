#+build !js
package ui

import "core:fmt"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"

// Issue #301: the ordinary identity mistakes are hard errors through the public
// ui layer, the documented repairs are valid, and identity follows the key
// rather than position or label.

Hard_Authoring_Item :: struct {
	id: u64,
	name: string,
	enabled: bool,
}

Hard_Authoring_App :: struct {
	items: [3]Hard_Authoring_Item,
	mode: int,
	// label is shown by the unkeyed button in mode 10 to prove that a label
	// change does not change identity.
	label: string,
}

HARD_MODE_VALID_KEYED :: 0
HARD_MODE_UNKEYED_LOOP :: 1
HARD_MODE_HELPER_TWICE :: 2
HARD_MODE_DUPLICATE_KEY :: 3
HARD_MODE_HELPER_SCOPED :: 4
HARD_MODE_NESTED_SCOPES :: 5
HARD_MODE_LABEL_CHANGE :: 10

hard_authoring_labeled_toggle :: proc(ctx: ^UI, label: string, value: ^bool) -> bool {
	return checkbox(ctx, label, value)
}

hard_authoring_keyed_button :: proc(ctx: ^UI, label: string) -> bool {
	return button(ctx, label, key="same")
}

hard_authoring_record :: proc(ctx: ^UI, item: ^Hard_Authoring_Item) {
	if key_scope(ctx, item.id) {
		_ = text(ctx, item.name)
		_ = checkbox(ctx, "Enabled", &item.enabled)
		_ = button(ctx, "Details")
	}
}

hard_authoring_render :: proc(app: ^Hard_Authoring_App, ctx: ^UI) {
	if column(ctx, gap=4) {
		switch app.mode {
		case HARD_MODE_VALID_KEYED:
			for &item in app.items { _ = button(ctx, item.name, key=item.id) }
		case HARD_MODE_UNKEYED_LOOP:
			for &item in app.items { _ = button(ctx, item.name) }
		case HARD_MODE_HELPER_TWICE:
			_ = hard_authoring_labeled_toggle(ctx, "Autosave", &app.items[0].enabled)
			_ = hard_authoring_labeled_toggle(ctx, "Spellcheck", &app.items[1].enabled)
		case HARD_MODE_DUPLICATE_KEY:
			_ = hard_authoring_keyed_button(ctx, "First")
			_ = hard_authoring_keyed_button(ctx, "Second")
		case HARD_MODE_HELPER_SCOPED:
			if key_scope(ctx, "autosave") { _ = hard_authoring_labeled_toggle(ctx, "Autosave", &app.items[0].enabled) }
			if key_scope(ctx, "spellcheck") { _ = hard_authoring_labeled_toggle(ctx, "Spellcheck", &app.items[1].enabled) }
		case HARD_MODE_NESTED_SCOPES:
			if key_scope(ctx, "records") {
				for &item in app.items { hard_authoring_record(ctx, &item) }
			}
		case HARD_MODE_LABEL_CHANGE:
			_ = button(ctx, app.label)
		}
	}
}

hard_authoring_frame :: proc(rt: ^alicorn.Runtime, app: ^Hard_Authoring_App, mode: int) {
	app.mode = mode
	alicorn.invalidate_root(rt, "hard authoring frame")
	ctx, build := alicorn.begin_frame(rt)
	if !build { return }
	root := alicorn.container_begin(&ctx, .Root, key="hard-authoring-root",
		style=alicorn.layout_style(.Column, width=360, height=280))
	if root != 0 { hard_authoring_render(app, &ctx) }
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
}

hard_authoring_count :: proc(rt: ^alicorn.Runtime, kind: alicorn.Node_Kind) -> (count: int) {
	for id in rt.order {
		if node, found := rt.nodes[id]; found && node.kind == kind { count += 1 }
	}
	return
}

hard_authoring_find_button :: proc(rt: ^alicorn.Runtime, label: string) -> alicorn.Node_ID {
	for id in rt.order {
		if node, found := rt.nodes[id]; found && node.kind == .Button && node.label == label { return id }
	}
	return 0
}

hard_authoring_app :: proc() -> Hard_Authoring_App {
	return Hard_Authoring_App{items = {{id=11, name="Alpha"}, {id=22, name="Beta"}, {id=33, name="Gamma"}}, label="Save"}
}

@(test)
test_unkeyed_loop_drops_later_widgets_and_reports_the_repair :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	app := hard_authoring_app()
	hard_authoring_frame(&rt, &app, HARD_MODE_UNKEYED_LOOP)
	testing.expect_value(t, hard_authoring_count(&rt, .Button), 1)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "Repeated widget identity") &&
		strings.contains(rt.diagnostic, "key=item.id") && strings.contains(rt.diagnostic, "hard_error_authoring_test.odin:"),
		"the loop is a located, actionable hard error")
	hard_authoring_frame(&rt, &app, HARD_MODE_VALID_KEYED)
	testing.expect_value(t, hard_authoring_count(&rt, .Button), 3)
	testing.expect(t, !rt.hard_error, "keying the loop repairs it")
}

@(test)
test_helper_called_twice_drops_the_second_widget_until_scoped :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	app := hard_authoring_app()
	hard_authoring_frame(&rt, &app, HARD_MODE_HELPER_TWICE)
	testing.expect_value(t, hard_authoring_count(&rt, .Checkbox), 1)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "ui.key_scope(ctx, item.id)"),
		"the diagnostic suggests a key scope for the repeated helper")
	hard_authoring_frame(&rt, &app, HARD_MODE_HELPER_SCOPED)
	testing.expect_value(t, hard_authoring_count(&rt, .Checkbox), 2)
	testing.expect(t, !rt.hard_error, "a key scope per helper instance repairs it")
}

@(test)
test_duplicate_explicit_identity_keeps_only_the_first_widget :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	app := hard_authoring_app()
	hard_authoring_frame(&rt, &app, HARD_MODE_DUPLICATE_KEY)
	testing.expect_value(t, hard_authoring_count(&rt, .Button), 1)
	testing.expect(t, hard_authoring_find_button(&rt, "First") != 0 && hard_authoring_find_button(&rt, "Second") == 0,
		"the first declaration survives and the later one is rejected")
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "same explicit key"), "the explicit key is named")
}

@(test)
test_collision_introduced_after_mount_is_reported_and_repair_preserves_focus :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	sink: Hard_Authoring_Sink
	alicorn.hard_error_set_sink(&rt, &sink, hard_authoring_sink)
	app := hard_authoring_app()
	hard_authoring_frame(&rt, &app, HARD_MODE_VALID_KEYED)
	beta := hard_authoring_find_button(&rt, "Beta")
	testing.expect(t, beta != 0 && alicorn.focus(&rt, beta), "mount three keyed buttons and focus the second")
	alicorn.hard_error_flush(&rt, "test host")
	testing.expect_value(t, sink.reports, 0)

	hard_authoring_frame(&rt, &app, HARD_MODE_UNKEYED_LOOP)
	alicorn.hard_error_flush(&rt, "test host")
	testing.expect_value(t, sink.reports, 1)
	testing.expect(t, rt.hard_error, "the collision introduced after the initial mount latches")

	hard_authoring_frame(&rt, &app, HARD_MODE_VALID_KEYED)
	testing.expect(t, !rt.hard_error && hard_authoring_find_button(&rt, "Beta") == beta,
		"the repair restores the keyed identity the widget had before the collision")
	testing.expect(t, alicorn.focus(&rt, beta) && alicorn.focused_node(&rt) == beta,
		"and the restored widget can be focused again; focus itself was lost with the rejected frame")
}

@(test)
test_keyed_reorder_keeps_focus_with_the_logical_item :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	app := hard_authoring_app()
	hard_authoring_frame(&rt, &app, HARD_MODE_VALID_KEYED)
	gamma := hard_authoring_find_button(&rt, "Gamma")
	testing.expect(t, gamma != 0 && alicorn.focus(&rt, gamma))
	app.items[0], app.items[1], app.items[2] = app.items[2], app.items[0], app.items[1]
	hard_authoring_frame(&rt, &app, HARD_MODE_VALID_KEYED)
	testing.expect(t, !rt.hard_error && hard_authoring_find_button(&rt, "Gamma") == gamma && alicorn.focused_node(&rt) == gamma,
		"reordering moves the keyed widget; focus follows the item, not its former position")
}

@(test)
test_changing_an_unkeyed_label_does_not_change_identity :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	app := hard_authoring_app()
	hard_authoring_frame(&rt, &app, HARD_MODE_LABEL_CHANGE)
	before := hard_authoring_find_button(&rt, "Save")
	app.label = "Saved"
	hard_authoring_frame(&rt, &app, HARD_MODE_LABEL_CHANGE)
	testing.expect(t, before != 0 && hard_authoring_find_button(&rt, "Saved") == before && !rt.hard_error,
		"labels never take part in identity, so a single unkeyed call site needs no key")
}

@(test)
test_nested_key_scopes_isolate_repeated_components :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	app := hard_authoring_app()
	hard_authoring_frame(&rt, &app, HARD_MODE_NESTED_SCOPES)
	testing.expect(t, !rt.hard_error, rt.diagnostic)
	testing.expect_value(t, hard_authoring_count(&rt, .Button), 3)
	testing.expect_value(t, hard_authoring_count(&rt, .Checkbox), 3)
	// Nested scopes isolate instances: the same data key is fine under different
	// parents, but two instances with one key under the same scope are ambiguous.
	app.items[1].id = app.items[0].id
	hard_authoring_frame(&rt, &app, HARD_MODE_NESTED_SCOPES)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "Repeated key scope identity"),
		"two component instances with one key are diagnosed at the scope")
}

Hard_Authoring_Sink :: struct { reports: int }

hard_authoring_sink :: proc(data: rawptr, text: string) {
	sink := cast(^Hard_Authoring_Sink)data
	sink.reports += 1
	_ = fmt.tprint(text)
}
