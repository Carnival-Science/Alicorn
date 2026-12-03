package main

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

audio_test_open :: proc(app: ^Audio_App) -> (handle: testui.Test_Handle(Audio_App), status: testui.Status) {
	handle, status = testui.open(app, audio_render, width=320, height=240,
		bindings=AUDIO_BINDINGS, on_command=audio_on_command)
	return
}

audio_test_pointer :: proc(handle: ^testui.Test_Handle(Audio_App), kind: alicorn.Pointer_Kind,
	x, y: f32, shift := false) -> testui.Status {
	return testui.step(handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=kind, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY,
		modifiers=alicorn.Input_Modifiers{shift=shift},
	}})
}

audio_test_slider_bounds :: proc(handle: ^testui.Test_Handle(Audio_App)) -> (bounds: alicorn.Rect, ok: bool) {
	if handle.state.slider_node == 0 { return }
	info, found := alicorn.node_info(handle.runtime, handle.state.slider_node)
	if found { return info.bounds, true }
	return
}

@(test)
test_audio_keyboard_and_semantic_value_actions :: proc(t: ^testing.T) {
	app: Audio_App
	if !testing.expect(t, audio_app_init(&app), "the app fixture should initialize") { return }
	defer audio_app_destroy(&app)
	handle, status := audio_test_open(&app)
	if !testing.expect(t, status == .Ok, "the compact app should render in TestUI") { return }
	defer testui.close(&handle)
	if !testing.expectf(t, len(handle.bindings.bindings) == 2, "TestUI should retain both Shift bindings, got %d", len(handle.bindings.bindings)) { return }
	if !testing.expect(t, alicorn.focus(handle.runtime, app.slider_node), "the Output gain Slider should accept focus") { return }

	status = testui.step(&handle, testui.Input{kind=.Key, key=.Right})
	testing.expect(t, status == .Ok && app.gain == 1, "Right should adjust by one dB")
	state: alicorn.Binding_State
	alicorn.binding_state_init(&state, AUDIO_BINDINGS)
	shift_right := alicorn.Key_Event{key=.Right, modifiers={.Shift}}
	binding_result := alicorn.binding_state_resolve(&state, shift_right, 1)
	if !testing.expect(t, binding_result.dispatched && binding_result.command == AUDIO_FINE_INCREMENT,
		"the modifier-aware binding should resolve Shift+Right as a fine increment") { return }
	audio_on_command(&app, handle.runtime, binding_result.command)
	testing.expect(t, abs(app.gain-1.1) < 0.001, "the fine command should adjust by 0.1 dB")
	audio_on_command(&app, handle.runtime, AUDIO_FINE_DECREMENT)
	testing.expect(t, app.gain == 1, "the fine decrement command should reduce by 0.1 dB")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, app.gain == 0, "Home should reset to 0 dB")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Left})
	testing.expect(t, app.gain == -1, "Left should decrease by one dB")

	semantic_id := alicorn.semantic_visual_id(app.slider_node)
	entity, found := handle.runtime.semantic_entities[semantic_id]
	if !testing.expect(t, found && alicorn.semantic_actions_has(entity.node.actions, .Increment) &&
		alicorn.semantic_actions_has(entity.node.actions, .Decrement) && alicorn.semantic_actions_has(entity.node.actions, .Set_Value),
		"the Slider should advertise only its supported value actions") { return }
	status = testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=semantic_id, semantic_action=.Set_Value,
		semantic_numeric=5.9, semantic_has_numeric=true})
	testing.expect(t, status == .Ok && abs(app.gain-5.9) < 0.001, "Set_Value should update the app-owned gain")
	status = testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=semantic_id, semantic_action=.Increment})
	testing.expect(t, status == .Ok && app.gain == 6, "Increment should apply its 0.1 dB step and clamp at +6 dB")
	status = testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=semantic_id, semantic_action=.Decrement})
	testing.expect(t, status == .Ok && abs(app.gain-5.9) < 0.001, "Decrement should apply its 0.1 dB step")
	_ = testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=semantic_id, semantic_action=.Set_Value,
		semantic_numeric=-200, semantic_has_numeric=true})
	testing.expect(t, app.gain == GAIN_MIN, "semantic Set_Value should clamp at the lower bound")
}

@(test)
test_audio_pointer_capture_shift_drag_and_cancel_restores_start :: proc(t: ^testing.T) {
	app: Audio_App
	if !testing.expect(t, audio_app_init(&app), "the app fixture should initialize") { return }
	defer audio_app_destroy(&app)
	app.gain = -12
	_ = ui.text_buffer_set(&app.edit, audio_edit_text(app.gain))
	handle, status := audio_test_open(&app)
	if !testing.expect(t, status == .Ok, "the compact app should render in TestUI") { return }
	defer testui.close(&handle)
	bounds, bounds_ok := audio_test_slider_bounds(&handle)
	if !testing.expect(t, bounds_ok, "the circular Slider should retain bounds") { return }
	cx, cy := bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5
	start := app.gain

	_ = audio_test_pointer(&handle, .Down, cx, cy)
	_ = audio_test_pointer(&handle, .Move, cx+260, cy-DIAL_DRAG_TRAVEL*0.2)
	testing.expect(t, app.gain > start+10, "a normal captured drag should keep adjusting outside the circle")
	_ = audio_test_pointer(&handle, .Up, cx+260, cy-DIAL_DRAG_TRAVEL*0.2)
	testing.expect(t, !app.drag.active && alicorn.pointer_capture_owner(handle.runtime) == 0, "pointer Up should release capture")

	app.gain = start
	_ = ui.text_buffer_set(&app.edit, audio_edit_text(start))
	_ = audio_test_pointer(&handle, .Down, cx, cy)
	_ = audio_test_pointer(&handle, .Move, cx+260, cy-DIAL_DRAG_TRAVEL*0.2, shift=true)
	testing.expect(t, app.gain > start && app.gain < start+3, "Shift-drag should be finer than ordinary drag")
	_ = audio_test_pointer(&handle, .Up, cx+260, cy-DIAL_DRAG_TRAVEL*0.2)

	// Seeded regression: this assertion must fail if Pointer.Cancel stops restoring
	// the value captured at the beginning of the drag.
	app.gain = start
	_ = ui.text_buffer_set(&app.edit, audio_edit_text(start))
	_ = audio_test_pointer(&handle, .Down, cx, cy)
	_ = audio_test_pointer(&handle, .Move, cx+300, cy-DIAL_DRAG_TRAVEL*0.3)
	if !testing.expect(t, app.gain > start+15, "the cancellation fixture must have moved before cancellation") { return }
	status = audio_test_pointer(&handle, .Cancel, cx+300, cy-DIAL_DRAG_TRAVEL*0.3)
	testing.expect(t, status == .Ok && app.gain == start && !app.drag.active,
		"Pointer.Cancel must restore the drag-start gain and release the gesture")
}

@(test)
test_audio_text_entry_escape_reset_and_focus_order :: proc(t: ^testing.T) {
	app: Audio_App
	if !testing.expect(t, audio_app_init(&app), "the app fixture should initialize") { return }
	defer audio_app_destroy(&app)
	handle, status := audio_test_open(&app)
	if !testing.expect(t, status == .Ok, "the compact app should render in TestUI") { return }
	defer testui.close(&handle)
	field_node, field_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gain-entry"), .Text_Field)
	reset_node, reset_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gain-reset"), .Button)
	if !testing.expect(t, field_found && reset_found, "the editable field and Reset gain button should be retained") { return }

	if !testing.expect(t, alicorn.focus(handle.runtime, app.slider_node), "the Slider should accept focus") { return }
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Tab})
	testing.expect(t, alicorn.focused_node(handle.runtime) == field_node, "Tab should move from Slider to text field")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Tab})
	testing.expect(t, alicorn.focused_node(handle.runtime) == reset_node, "Tab should move from text field to Reset")

	_ = alicorn.focus(handle.runtime, field_node)
	_ = ui.text_buffer_set(&app.edit, "-7.5")
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Return})
	testing.expect(t, status == .Ok && app.gain == -7.5 && !app.edit_invalid, "Enter should apply a valid decimal dB value")

	_ = ui.text_buffer_set(&app.edit, "9.0")
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Return})
	testing.expect(t, status == .Ok && app.gain == -7.5 && app.edit_invalid, "out-of-range input should be rejected and marked invalid")
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Escape})
	testing.expect(t, status == .Ok && !app.edit_invalid && app.edit.text == "-7.5", "Escape should restore the last applied value")

	_ = alicorn.focus(handle.runtime, reset_node)
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Return})
	testing.expect(t, status == .Ok && app.gain == 0 && app.edit.text == "0.0", "Reset gain should reset the same model and readout")
}

@(test)
test_audio_compact_geometry_motion_and_reduced_motion :: proc(t: ^testing.T) {
	app: Audio_App
	if !testing.expect(t, audio_app_init(&app), "the app fixture should initialize") { return }
	defer audio_app_destroy(&app)
	handle, status := audio_test_open(&app)
	if !testing.expect(t, status == .Ok, "the app should render at 320 by 240") { return }
	defer testui.close(&handle)

	bounds, bounds_ok := audio_test_slider_bounds(&handle)
	field_node, field_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gain-entry"), .Text_Field)
	reset_node, reset_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gain-reset"), .Button)
	if !testing.expect(t, bounds_ok && field_found && reset_found, "the Slider, field and Reset should all exist") { return }
	field, field_ok := alicorn.node_info(handle.runtime, field_node)
	reset, reset_ok := alicorn.node_info(handle.runtime, reset_node)
	if !testing.expect(t, field_ok && reset_ok, "all compact controls should have geometry") { return }
	testing.expect(t, bounds.x >= 0 && bounds.x+bounds.w <= 320 && bounds.y >= 0 && bounds.y+bounds.h <= 240,
		"the dial should fit inside the compact viewport")
	testing.expect(t, field.bounds.x >= 0 && field.bounds.x+field.bounds.w <= 320 && reset.bounds.x >= 0 && reset.bounds.x+reset.bounds.w <= 320,
		"the text field and Reset should fit without horizontal overflow")
	testing.expect(t, field.bounds.y+field.bounds.h <= 240 && reset.bounds.y+reset.bounds.h <= 240,
		"the text field and Reset should remain visible vertically")

	_ = alicorn.focus(handle.runtime, app.slider_node)
	app.reduce_motion = true
	app.gain = 5.7
	_ = ui.text_buffer_set(&app.edit, audio_edit_text(app.gain))
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Right})
	testing.expect(t, status == .Ok && app.gain == 6, "reduced motion must not delay the model value")
	_ = testui.advance_time(&handle, 3_000_000_000)
	activity := alicorn.motion_activity(handle.runtime)
	testing.expect(t, activity.active_owners == 0, "the decorative marker should settle to idle")
}
