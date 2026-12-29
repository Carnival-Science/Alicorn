#+build !js
package alicorn

import "core:testing"

// The hosted safe point must re-evaluate a live drag's drop target after a
// description or layout change moves geometry under a stationary pointer,
// matching native/sdl_gpu's post-description branch.

HOSTED_DRAG_REFRESH_TYPE :: Drag_Type(871)
HOSTED_DRAG_REFRESH_SOURCE :: Semantic_ID{namespace=871, value=1}
HOSTED_DRAG_REFRESH_A :: Semantic_ID{namespace=871, value=2}
HOSTED_DRAG_REFRESH_B :: Semantic_ID{namespace=871, value=3}

Hosted_Drag_Refresh_App :: struct {
	shift:         f32,
	source:        Node_ID,
	started:       int,
	target_changed: int,
	last_kind:     Drag_Event_Kind,
	last_target:   Semantic_ID,
	last_position: Drop_Position,
}

hosted_drag_refresh_post :: proc(_data: rawptr) -> bool { return true }

hosted_drag_refresh_init :: proc(_data: rawptr, rt: ^Runtime) {
	_ = text_engine_load_default_fonts(rt)
}

hosted_drag_refresh_render :: proc(data: rawptr, ui: ^UI, _width, _height: int, _dpi: f32) {
	app := cast(^Hosted_Drag_Refresh_App)data
	root := container_begin(ui, .Root, label="drag-refresh-root", key="drag-refresh-root",
		style=layout_style(.Column, grow=1))
	if root == 0 { return }
	app.source, _ = button_ex(ui, "source", key="drag-refresh-source",
		style=layout_style(width=100, height=40))
	_ = drag_source(ui, HOSTED_DRAG_REFRESH_TYPE, HOSTED_DRAG_REFRESH_SOURCE, .Label)
	row := container_begin_simple(ui, .Container, label="row", key="drag-refresh-row",
		style=layout_style(.Row, width=400, height=40))
	if app.shift > 0 {
		container_begin_simple(ui, .Container, label="shifter", key="drag-refresh-shifter",
			style=layout_style(width=app.shift, height=40))
		container_end(ui)
	}
	_, _ = button_ex(ui, "Target A", key="drag-refresh-target-a",
		style=layout_style(width=120, height=40))
	_ = drop_target(ui, HOSTED_DRAG_REFRESH_TYPE, HOSTED_DRAG_REFRESH_A, .On)
	_, _ = button_ex(ui, "Target B", key="drag-refresh-target-b",
		style=layout_style(width=120, height=40))
	_ = drop_target(ui, HOSTED_DRAG_REFRESH_TYPE, HOSTED_DRAG_REFRESH_B, .On)
	container_end(ui)
	container_end(ui)
	_ = row
}

hosted_drag_refresh_event :: proc(data: rawptr, _rt: ^Runtime, event: Drag_Event) {
	app := cast(^Hosted_Drag_Refresh_App)data
	app.last_kind = event.kind
	app.last_target = event.target
	app.last_position = event.position
	switch event.kind {
	case .Started: app.started += 1
	case .Target_Changed: app.target_changed += 1
	case .Dropped, .Cancelled:
	}
}

@(test)
test_hosted_drag_refresh_retargets_after_layout_moves_under_stationary_pointer :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Hosted_Drag_Refresh_App
	if hosted_runtime_init(&host, Hosted_Runtime_Config{
		state=rawptr(&app),
		logical_width=400, logical_height=120,
		pixel_width=400, pixel_height=120, dpi_scale=1,
		post_wake_data=rawptr(&app), post_wake=hosted_drag_refresh_post,
		render=hosted_drag_refresh_render,
		on_initialize=hosted_drag_refresh_init,
		on_drag=hosted_drag_refresh_event,
	}) != .Ok {
		testing.expect(t, false, "hosted drag refresh fixture should initialize")
		return
	}
	defer hosted_runtime_destroy(&host)
	first := hosted_runtime_step(&host, 1)
	if !testing.expect(t, first.status == .Ok && first.description_built, "fixture should describe") { return }
	rt, status := hosted_runtime_borrow(&host)
	if status != .Ok { testing.expect(t, false, "fixture should borrow runtime"); return }
	source := rt.nodes[app.source]
	row_y := source.bounds.y+source.bounds.h+20
	pointer_x := f32(180)
	_, status = hosted_runtime_pointer(&host, Pointer_Event{
		kind=.Down, x=source.bounds.x+source.bounds.w*0.5, y=source.bounds.y+source.bounds.h*0.5,
		button=POINTER_BUTTON_PRIMARY,
	})
	if !testing.expect(t, status == .Ok, "press should route") { return }
	_, status = hosted_runtime_pointer(&host, Pointer_Event{kind=.Move, x=pointer_x, y=row_y})
	if !testing.expect(t, status == .Ok, "drag move should route") { return }
	second := hosted_runtime_step(&host, 2)
	testing.expect(t, second.status == .Ok && app.started == 1 && rt.drag.target == HOSTED_DRAG_REFRESH_B,
		"the drag should start over target B before the layout changes")

	// Move target A under the stationary pointer by inserting a leading spacer.
	// The pointer does not move again; the host step must refresh the drag target.
	app.shift = 140
	invalidate_root(rt, "drag refresh layout change")
	third := hosted_runtime_step(&host, 3)
	testing.expect(t, third.status == .Ok && app.target_changed >= 1 && app.last_kind == .Target_Changed,
		"the deferred drag event should report the refreshed target")
	testing.expect(t, rt.drag.target == HOSTED_DRAG_REFRESH_A && app.last_target == HOSTED_DRAG_REFRESH_A,
		"the stationary pointer should retarget from B to A after layout moves")
	_ = hosted_runtime_pointer_cancel(&host)
}
