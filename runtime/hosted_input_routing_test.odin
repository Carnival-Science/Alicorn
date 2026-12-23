#+build !js

package alicorn

import "core:testing"

// The hosted entry points must keep delegating to the routing shared with
// testui; see input_routing.odin.

@(private="file")
App :: struct {
	query: Text_Field_Buffer,
	scoped_changes: int,
}

@(private="file")
render :: proc(data: rawptr, ui: ^UI, _width, _height: int, _dpi: f32) {
	app := cast(^App)data
	root := container_begin(ui, .Root, label="root", key="root", style=layout_style(.Column, grow=1))
	if root == 0 { return }
	_ = interaction_scope_register(ui.runtime, root, data, {on_text_change=scope_change})
	_ = text_field_controlled(ui, &app.query, key="query")
	_ = select_control(ui, "choice", "Choice", {{key=1, label="Apple"}, {key=2, label="Banana"}}, 1)
	container_end(ui)
}

@(private="file")
scope_change :: proc(data: rawptr, _: ^Runtime, _: Text_Change) -> bool {
	(cast(^App)data).scoped_changes += 1
	return false
}

@(private="file")
post_wake :: proc(_: rawptr) -> bool { return true }

@(private="file")
start :: proc(t: ^testing.T, host: ^Hosted_Runtime, app: ^App) -> bool {
	app.query, _ = text_field_buffer_init("", context.allocator)
	status := hosted_runtime_init(host, Hosted_Runtime_Config{
		state=rawptr(app), logical_width=300, logical_height=300, pixel_width=300, pixel_height=300,
		dpi_scale=1, post_wake_data=app, post_wake=post_wake, render=render,
	})
	if !testing.expect_value(t, status, Hosted_Runtime_Status.Ok) { return false }
	_ = hosted_runtime_step(host, 1)
	return true
}

@(test)
test_hosted_typed_text_reaches_a_scope_text_change :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: App
	if !start(t, &host, &app) { return }
	defer text_field_buffer_destroy(&app.query)
	defer hosted_runtime_destroy(&host)
	rt, _ := hosted_runtime_borrow(&host)
	field, found := node_by_key(rt, "query", .Text_Field)
	testing.expect(t, found && focus(rt, field))
	testing.expect_value(t, hosted_runtime_text_input(&host, 0, .Commit, "a"), Hosted_Runtime_Status.Ok)
	testing.expect_value(t, app.scoped_changes, 1)
}

@(test)
test_hosted_text_command_reaches_a_scope_text_change :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: App
	if !start(t, &host, &app) { return }
	defer text_field_buffer_destroy(&app.query)
	defer hosted_runtime_destroy(&host)
	rt, _ := hosted_runtime_borrow(&host)
	field, found := node_by_key(rt, "query", .Text_Field)
	testing.expect(t, found && focus(rt, field))
	testing.expect_value(t, hosted_runtime_text_input(&host, 0, .Commit, "ab"), Hosted_Runtime_Status.Ok)

	change, status := hosted_runtime_text_command(&host, 0, .Delete_Backward)
	defer text_change_destroy(rt, &change)
	testing.expect(t, status == .Ok && change.changed && change.text == "a", "the caller keeps the change")
	testing.expect_value(t, app.scoped_changes, 2)
}

// The web host has no type-ahead of its own, so it depends on this one.
@(test)
test_hosted_committed_text_drives_select_type_ahead :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: App
	if !start(t, &host, &app) { return }
	defer text_field_buffer_destroy(&app.query)
	defer hosted_runtime_destroy(&host)
	rt, _ := hosted_runtime_borrow(&host)
	trigger, found := node_by_key(rt, "choice", .Button)
	if !testing.expect(t, found && focus(rt, trigger)) { return }
	testing.expect(t, activate_focused(rt, .Space))
	_ = hosted_runtime_step(&host, 2)
	_ = hosted_runtime_step(&host, 3)
	if !testing.expect(t, select_wants_text_input(rt), "the select should be open") { return }

	testing.expect_value(t, hosted_runtime_text_input(&host, 0, .Commit, "b"), Hosted_Runtime_Status.Ok)
	testing.expect_value(t, rt.select.active_index, 1)
}
