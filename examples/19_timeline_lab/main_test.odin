package main

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"

test_scroll_capture :: proc(application: rawptr, rt: ^alicorn.Runtime, event: alicorn.Scroll_Event, target: alicorn.Node_ID) -> bool {
	return scroll_capture(cast(^App)application, rt, event, target)
}

@(test)
test_timeline_lab_scrolls_preserve_fractional_offsets_and_route_nested_axes :: proc(t: ^testing.T) {
	app := app_default()
	app.trace_enabled = true
	handle, status := testui.open(
		&app,
		render_native,
		width=1480,
		height=960,
		on_scroll_capture=test_scroll_capture,
	)
	if !testing.expect(t, status == .Ok, "Timeline Lab should open in TestUI") { return }
	defer testui.close(&handle)

	list := alicorn.scroll_region_state(handle.runtime, app.track_list_id)
	testing.expect(t, list.id != 0 && app.track_control_count > 0,
		"the large virtualized track list and visible nested controls should exist")
	list_x := list.viewport_bounds.x+20
	list_y := list.viewport_bounds.y+12
	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{delta_y=-0.125, x=list_x, y=list_y},
	})
	list_after := alicorn.scroll_region_state(handle.runtime, app.track_list_id)
	if !testing.expect(t, status == .Ok && list_after.offset_y > 0 && list_after.offset_y < 8,
		"a small precise delta should move the virtual list by a fractional logical amount") { return }
	if !testing.expect(t, abs(list_after.offset_y-7.25) < 0.02,
		"the virtual list should apply its raw 0.125 delta without tick quantization") { return }

	timeline := alicorn.scroll_region_state(handle.runtime, app.timeline_id)
	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{delta_x=-0.125, x=timeline.viewport_bounds.x+64, y=timeline.viewport_bounds.y+50},
	})
	timeline_after := alicorn.scroll_region_state(handle.runtime, app.timeline_id)
	if !testing.expect(t, status == .Ok && abs(timeline_after.offset_x-4) < 0.02,
		"the horizontal timeline should apply fractional horizontal input in its own coordinate scale") { return }

	canvas := alicorn.scroll_region_state(handle.runtime, app.canvas_id)
	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{
			delta_x=-0.5,
			delta_y=-0.1,
			x=canvas.viewport_bounds.x+canvas.viewport_bounds.w*0.5,
			y=canvas.viewport_bounds.y+canvas.viewport_bounds.h*0.5,
		},
	})
	canvas_after := alicorn.scroll_region_state(handle.runtime, app.canvas_id)
	if !testing.expect(t, status == .Ok && canvas_after.offset_x > 0 && canvas_after.offset_y == 0,
		"the 2D canvas should auto-lock a horizontal-dominant gesture while the option is enabled") { return }

	nested_id := app.track_control_ids[0]
	nested := alicorn.scroll_region_state(handle.runtime, nested_id)
	list_before_handoff := alicorn.scroll_region_state(handle.runtime, app.track_list_id)
	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{delta_x=-0.25, x=nested.viewport_bounds.x+30, y=nested.viewport_bounds.y+12},
	})
	nested_after := alicorn.scroll_region_state(handle.runtime, nested_id)
	if !testing.expect(t, status == .Ok && nested_after.offset_x > nested.offset_x,
		"a horizontal gesture should be owned by the nested parameter strip while it can scroll") { return }

	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{delta_y=-0.25, x=nested.viewport_bounds.x+30, y=nested.viewport_bounds.y+12},
	})
	list_after_handoff := alicorn.scroll_region_state(handle.runtime, app.track_list_id)
	if !testing.expect(t, status == .Ok && list_after_handoff.offset_y > list_before_handoff.offset_y,
		"a vertical gesture over the horizontal nested region should hand off to the vertical list") { return }
	if !testing.expect(t, app.trace_count >= 4 && app.trace_records[app.trace_count-1].region == .Track_List,
		"the optional trace should identify the actual parent that received handed-off vertical movement") { return }
}

@(test)
test_timeline_lab_pointer_zoom_and_free_diagonal_canvas :: proc(t: ^testing.T) {
	app := app_default()
	app.axis_lock = false
	app.trace_enabled = true
	handle, status := testui.open(
		&app,
		render_native,
		width=1480,
		height=960,
		on_scroll_capture=test_scroll_capture,
	)
	if !testing.expect(t, status == .Ok, "Timeline Lab should open with free 2D canvas axes") { return }
	defer testui.close(&handle)

	timeline := alicorn.scroll_region_state(handle.runtime, app.timeline_id)
	local_x := timeline.viewport_width*0.4
	pointer_x := timeline.viewport_bounds.x+local_x
	pointer_y := timeline.viewport_bounds.y+timeline.viewport_height*0.5
	anchored_seconds := (timeline.offset_x+local_x)/app.described_zoom
	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{
			delta_y=-0.5,
			x=pointer_x,
			y=pointer_y,
			modifiers={control=true},
		},
	})
	if !testing.expect(t, status == .Ok && app.zoom > 4.0 && app.trace_count == 1 &&
		app.trace_records[0].kind == .Zoom,
		"Control-scroll over the ruler should change zoom and record the captured zoom event") { return }
	after_frame(&app, handle.runtime)
	zoomed := alicorn.scroll_region_state(handle.runtime, app.timeline_id)
	zoomed_seconds := (zoomed.offset_x+local_x)/app.zoom
	if !testing.expect(t, abs(zoomed_seconds-anchored_seconds) < 0.02,
		"the timeline time beneath the pointer should remain fixed while zooming") { return }

	canvas := alicorn.scroll_region_state(handle.runtime, app.canvas_id)
	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{
			delta_x=-0.5,
			delta_y=-0.5,
			x=canvas.viewport_bounds.x+canvas.viewport_bounds.w*0.5,
			y=canvas.viewport_bounds.y+canvas.viewport_bounds.h*0.5,
		},
	})
	canvas_after := alicorn.scroll_region_state(handle.runtime, app.canvas_id)
	if !testing.expect(t, status == .Ok && canvas_after.offset_x > 0 && canvas_after.offset_y > 0,
		"disabling axis lock should preserve both axes of diagonal canvas movement") { return }
}
