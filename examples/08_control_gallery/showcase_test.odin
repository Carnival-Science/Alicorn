package main

// Behavioral checks for the showcase's custom controls: the rotary knob, the
// scrubbable playhead, the XY pad, live treatment replacement, and settled work.

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

gallery_showcase_open :: proc(t: ^testing.T, app: ^App, section: Section, width := 1180, height := 756) -> (handle: testui.Test_Handle(App), ok: bool) {
	status: testui.Status
	handle, status = testui.open(app, render, width=width, height=height,
		initialize=gallery_interaction_test_initialize, render_overlays=gallery_render_overlays)
	ok = testing.expect(t, status == .Ok, fmt.tprintf("TestUI should render %v", section))
	return
}

gallery_showcase_element :: proc(t: ^testing.T, handle: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string) -> (node: alicorn.Node_ID, bounds: alicorn.Rect, ok: bool) {
	found := testui.find(handle, testui.Query{role=role, name=name, match_role=true, match_name=true})
	defer testui.destroy_find_result(&found)
	if !testing.expect(t, found.match == .Unique && found.element.has_bounds,
		fmt.tprintf("expected one %v named %q, got %v", role, name, found.match)) { return }
	return found.element.visual_node, found.element.bounds, true
}

gallery_pointer :: proc(handle: ^testui.Test_Handle(App), kind: alicorn.Pointer_Kind, x, y: f32) -> testui.Status {
	return testui.step(handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=kind, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY,
	}})
}

@(test)
test_gallery_knob_keyboard_capture_and_cancel :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Workbench)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Workbench)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	knob, bounds, found := gallery_showcase_element(t, &handle, .Slider, "Gain")
	if !found { return }
	if !testing.expect(t, alicorn.focus(handle.runtime, knob), "the Gain knob should accept keyboard focus") { return }
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Right})
	testing.expectf(t, abs(app.gain-0.76) < 0.001, "Right should add one step, got %.3f", app.gain)
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.End})
	testing.expect(t, app.gain == 1, "End should jump to the maximum")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, app.gain == 0, "Home should jump to the minimum")

	// Drag upward well outside the knob: capture keeps the gesture.
	cx, cy := bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5
	_ = gallery_pointer(&handle, .Down, cx, cy)
	_ = gallery_pointer(&handle, .Move, cx+300, cy-KNOB_DRAG_RANGE*0.5)
	testing.expectf(t, abs(app.gain-0.5) < 0.011, "a captured drag outside the knob should still adjust it, got %.3f", app.gain)
	_ = gallery_pointer(&handle, .Up, cx+300, cy-KNOB_DRAG_RANGE*0.5)
	testing.expect(t, app.knob_drag.active == 0 && alicorn.pointer_capture_owner(handle.runtime) == 0,
		"Up should end the knob's capture")
	gain_after_drag := app.gain

	// A host cancellation restores the value the gesture started from.
	_ = gallery_pointer(&handle, .Down, cx, cy)
	_ = gallery_pointer(&handle, .Move, cx, cy-KNOB_DRAG_RANGE*0.3)
	testing.expect(t, app.gain > gain_after_drag, "the second drag should move the knob")
	_ = gallery_pointer(&handle, .Cancel, cx, cy-KNOB_DRAG_RANGE*0.3)
	testing.expectf(t, app.gain == gain_after_drag && app.knob_drag.active == 0,
		"Cancel should restore %.3f, got %.3f", gain_after_drag, app.gain)
}

@(test)
test_gallery_playhead_scrub_and_keys :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Workbench)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Workbench)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	_, bounds, found := gallery_showcase_element(t, &handle, .Slider, "Playhead")
	if !found { return }
	y := bounds.y+bounds.h*0.5
	_ = gallery_pointer(&handle, .Down, bounds.x+bounds.w*0.25, y)
	testing.expectf(t, abs(app.playhead_ms-GALLERY_WINDOW_MS*0.25) < 0.05, "pressing the plot should place the playhead, got %.2f", app.playhead_ms)
	testing.expect(t, app.scrubbing && !app.playing, "scrubbing should take over from transport")
	_ = gallery_pointer(&handle, .Move, bounds.x+bounds.w+200, y+300)
	testing.expect(t, app.playhead_ms == GALLERY_WINDOW_MS, "a captured scrub past the plot should clamp to its end")
	_ = gallery_pointer(&handle, .Up, bounds.x+bounds.w+200, y+300)
	testing.expect(t, !app.scrubbing, "Up should end the scrub")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, app.playhead_ms == 0, "Home should move the focused playhead to the start")
}

@(test)
test_gallery_xy_pad_capture :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Surfaces)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Surfaces)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	_, bounds, found := gallery_showcase_element(t, &handle, .Group, "Filter pad")
	if !found { return }
	_ = gallery_pointer(&handle, .Down, bounds.x+bounds.w*0.25, bounds.y+bounds.h*0.75)
	testing.expectf(t, abs(app.pad_x-0.25) < 0.01 && abs(app.pad_y-0.75) < 0.01,
		"pressing the pad should place the puck, got %.2f, %.2f", app.pad_x, app.pad_y)
	_ = gallery_pointer(&handle, .Move, bounds.x-400, bounds.y-400)
	testing.expect(t, app.pad_x == 0 && app.pad_y == 0, "a captured drag outside the pad should clamp to its corner")
	_ = gallery_pointer(&handle, .Cancel, bounds.x-400, bounds.y-400)
	testing.expect(t, !app.pad_dragging && app.pad_cancelled == 1, "Cancel should end the pad gesture once")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, app.pad_x == 0.5 && app.pad_y == 0.5, "Home should recenter the focused pad")
}

@(test)
test_gallery_treatment_switch_keeps_identity_and_settles :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Workbench)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Workbench)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	knob, before, found := gallery_showcase_element(t, &handle, .Slider, "Frequency")
	if !found { return }
	_ = alicorn.focus(handle.runtime, knob)
	for choice in ([3]Theme_Choice{.Hardware, .Paper, .Ember}) {
		app.theme_choice = choice
		alicorn.invalidate_root(handle.runtime, "test treatment switch")
		_ = testui.advance_time(&handle, 16_000_000)
		same, after, still := gallery_showcase_element(t, &handle, .Slider, "Frequency")
		if !still { return }
		spec := gallery_spec(&app)
		testing.expectf(t, same == knob && alicorn.focused_node(handle.runtime) == knob,
			"%v should keep the knob's identity and focus", choice)
		testing.expectf(t, after.w == spec.knob_size, "%v should apply its knob metric %.0f, got %.0f", choice, spec.knob_size, after.w)
	}
	_ = before

	// Let motion settle, then a further second of idle time must do no work.
	_ = testui.advance_time(&handle, 3_000_000_000)
	_ = testui.advance_time(&handle, 1_000_000_000)
	work := testui.last_turn(&handle).work
	testing.expectf(t, work.descriptions_emitted == 0 && work.layout_nodes_visited == 0 && work.paint_nodes_visited == 0,
		"a settled Workbench should do no work, got describe %d layout %d paint %d",
		work.descriptions_emitted, work.layout_nodes_visited, work.paint_nodes_visited)
}
