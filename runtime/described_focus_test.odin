#+build !js

package alicorn

import "core:testing"

Described_Focus_App :: struct {
	descriptions: int,
	hide_field, focused: bool,
	field: Node_ID,
}

described_focus_test_render :: proc(data: rawptr, ui: ^UI, width, height: int, dpi: f32) {
	app := cast(^Described_Focus_App)data
	app.descriptions += 1
	if container_begin(ui, .Root, label="root", key="root", style=layout_style(.Column, grow=1)) == 0 { return }
	app.focused = app.field != 0 && focused_node(ui.runtime) == app.field
	text(ui, "focused" if app.focused else "not focused", key="status")
	if !app.hide_field { app.field = text_field(ui, "", key="field", style=layout_style(height=30)) }
	button(ui, "Other", key="other")
	container_end(ui)
}

// Hosted windows share the rule: focus that the Runtime moves is described.
@(test)
test_hosted_description_follows_a_removed_focus_owner :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Described_Focus_App
	status := hosted_runtime_init(&host, {
		state=rawptr(&app), logical_width=240, logical_height=240, pixel_width=240, pixel_height=240, dpi_scale=1,
		post_wake=proc(data: rawptr) -> bool { return true },
		on_initialize=hosted_test_init, render=described_focus_test_render,
	})
	if !testing.expect_value(t, status, Hosted_Runtime_Status.Ok) { return }
	defer hosted_runtime_destroy(&host)
	_ = hosted_runtime_step(&host, 1)
	rt := &host.state.runtime
	testing.expect(t, focus(rt, app.field))
	_ = hosted_runtime_step(&host, 2)
	testing.expect(t, app.focused)
	before := app.descriptions
	app.hide_field = true
	invalidate_root(rt, "field hidden")
	_ = hosted_runtime_step(&host, 3)
	testing.expect(t, !app.focused, "the last description saw where focus went")
	testing.expect_value(t, app.descriptions-before, 2)
	_ = hosted_runtime_step(&host, 4)
	testing.expect_value(t, app.descriptions-before, 2)
}
