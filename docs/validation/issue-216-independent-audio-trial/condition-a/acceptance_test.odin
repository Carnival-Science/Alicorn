package main

// Parent-authored acceptance tests. Keep byte-identical across both conditions.
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"

audio_accept_open :: proc(
	app: ^Audio_App,
	width: int = 720,
	height: int = 480,
) -> (handle: testui.Test_Handle(Audio_App), ok: bool) {
	if !audio_app_init(app) { return {}, false }
	opened, status := testui.open(app, audio_render, width=width, height=height)
	handle = opened
	return handle, status == .Ok
}

audio_accept_close :: proc(app: ^Audio_App, handle: ^testui.Test_Handle(Audio_App)) {
	if handle != nil && handle.runtime != nil { testui.close(handle) }
	if app != nil { audio_app_destroy(app) }
}

audio_accept_find :: proc(
	t: ^testing.T,
	handle: ^testui.Test_Handle(Audio_App),
	role: alicorn.Semantic_Role,
	name: string,
) -> (element: testui.Element, ok: bool) {
	result := testui.find(handle, testui.Query{role=role, name=name, match_role=true, match_name=true})
	if result.match != .Unique {
		_ = testing.expectf(t, false, "expected one %v named %q, found %v", role, name, result.match)
		testui.destroy_find_result(&result)
		return
	}
	element = result.element
	result.element = {}
	return element, true
}

audio_accept_field :: proc(t: ^testing.T, handle: ^testui.Test_Handle(Audio_App)) -> (element: testui.Element, ok: bool) {
	result := testui.find(handle, testui.Query{role=.Text_Field, match_role=true})
	if result.match != .Unique {
		_ = testing.expectf(t, false, "expected one numeric Text_Field, found %v", result.match)
		testui.destroy_find_result(&result)
		return
	}
	element = result.element
	result.element = {}
	clearly_named := strings.contains(element.name, "gain") || strings.contains(element.name, "Gain") ||
		strings.contains(element.name, "decibel") || strings.contains(element.name, "Decibel") ||
		strings.contains(element.name, "output") || strings.contains(element.name, "Output") ||
		strings.contains(element.name, "dB")
	ok = testing.expectf(t, clearly_named, "the text field needs a clear numeric-output name, got %q", element.name)
	return element, ok
}

audio_accept_slider_value :: proc(t: ^testing.T, handle: ^testui.Test_Handle(Audio_App)) -> f64 {
	slider, ok := audio_accept_find(t, handle, .Slider, "Output gain")
	if !ok { return 99999 }
	defer testui.destroy_element(&slider)
	node, found := alicorn.semantic_node_lookup(handle.runtime, slider.semantic_id)
	if !testing.expect(t, found && node.has_numeric_value, "the Slider should publish a numeric value") {
		return 99999
	}
	return node.numeric_value
}

audio_accept_compact_element :: proc(
	t: ^testing.T,
	handle: ^testui.Test_Handle(Audio_App),
	role: alicorn.Semantic_Role,
	name: string,
) {
	element, found := audio_accept_find(t, handle, role, name)
	if !found { return }
	testing.expect(t, element.has_bounds && element.bounds.x >= 0 && element.bounds.y >= 0 &&
		element.bounds.x+element.bounds.w <= 320 && element.bounds.y+element.bounds.h <= 240,
		"the control, entry, and reset should fit the compact viewport")
	if role == .Text_Field && len(element.value) > 0 {
		visible := testui.expect_visible_text(handle, &element, element.value)
		testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
	}
	testui.destroy_element(&element)
}

@(test)
test_audio_acceptance_semantics_keyboard_and_accessible_value_actions :: proc(t: ^testing.T) {
	app := Audio_App{gain=0, reduce_motion=false}
	handle, ok := audio_accept_open(&app)
	if !testing.expect(t, ok, "the component should initialize in TestUI") { audio_accept_close(&app, &handle); return }
	defer audio_accept_close(&app, &handle)

	slider, slider_ok := audio_accept_find(t, &handle, .Slider, "Output gain")
	if !slider_ok { return }
	node, found := alicorn.semantic_node_lookup(handle.runtime, slider.semantic_id)
	testing.expectf(t, found && node.has_numeric_value && abs(node.numeric_minimum+60) < 0.0001 &&
		abs(node.numeric_maximum-6) < 0.0001 && abs(node.numeric_step-0.1) < 0.0001 && abs(node.numeric_value) < 0.0001,
		"the Slider must publish the initial value, [−60,+6] range, and 0.1 dB step; got found=%v numeric=%v range=[%.3f,%.3f] step=%.3f value=%.3f",
		found, node.has_numeric_value, node.numeric_minimum, node.numeric_maximum, node.numeric_step, node.numeric_value)
	testing.expect(t, alicorn.semantic_actions_has(slider.actions, .Increment) &&
		alicorn.semantic_actions_has(slider.actions, .Decrement) &&
		alicorn.semantic_actions_has(slider.actions, .Set_Value),
		"the Slider must expose the numeric actions implemented by the control")
	id := slider.semantic_id
	if slider.visual_node != 0 {
		testing.expect(t, alicorn.focus(handle.runtime, slider.visual_node), "the Slider should accept keyboard focus")
	}
	testui.destroy_element(&slider)

	testing.expect(t, testui.step(&handle, testui.Input{kind=.Key, key=.Right}) == .Ok && app.gain == 1,
		"Right should increase gain by 1 dB")
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Key, key=.Right,
		modifiers=alicorn.Input_Modifiers{shift=true}}) == .Ok && abs(app.gain-1.1) < 0.001,
		"Shift+Right should increase gain by 0.1 dB")
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Key, key=.Home}) == .Ok && app.gain == 0,
		"Home should reset gain to 0 dB")
	for _ in 0..<70 { _ = testui.step(&handle, testui.Input{kind=.Key, key=.Left}) }
	testing.expect(t, app.gain == -60, "repeated decrements should clamp at −60 dB")
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=id,
		semantic_action=.Set_Value, semantic_numeric=3.4, semantic_has_numeric=true}) == .Ok &&
		abs(app.gain-3.4) < 0.001 && abs(audio_accept_slider_value(t, &handle)-3.4) < 0.001,
		"numeric Set_Value should update app state and the published value")
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=id,
		semantic_action=.Increment}) == .Ok && abs(app.gain-3.5) < 0.001,
		"semantic Increment should apply the advertised 0.1 dB step")
}

@(test)
test_audio_acceptance_pointer_capture_fine_adjustment_and_cancel_regression :: proc(t: ^testing.T) {
	app := Audio_App{gain=0, reduce_motion=false}
	handle, ok := audio_accept_open(&app)
	if !testing.expect(t, ok, "the component should initialize in TestUI") { audio_accept_close(&app, &handle); return }
	defer audio_accept_close(&app, &handle)

	slider, found := audio_accept_find(t, &handle, .Slider, "Output gain")
	if !found || !slider.has_bounds { return }
	center_x := slider.bounds.x+slider.bounds.w*0.5
	center_y := slider.bounds.y+slider.bounds.h*0.5
	status := testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Down, x=center_x, y=center_y, button=alicorn.POINTER_BUTTON_PRIMARY,
	}})
	testing.expect(t, status == .Ok, "primary press should begin the dial drag")
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Move, x=center_x+slider.bounds.w+40, y=center_y-30,
	}})
	testing.expect(t, status == .Ok && app.gain > 0, "captured movement outside the initial bounds should adjust gain")
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Up, x=center_x+slider.bounds.w+40, y=center_y-30, button=alicorn.POINTER_BUTTON_PRIMARY,
	}})
	testing.expect(t, status == .Ok, "pointer release should finish the drag")
	coarse := app.gain

	app.gain = 0
	_ = testui.step(&handle, testui.Input{kind=.Time_Advance})
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Down, x=center_x, y=center_y, button=alicorn.POINTER_BUTTON_PRIMARY,
		modifiers=alicorn.Input_Modifiers{shift=true},
	}})
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Move, x=center_x+slider.bounds.w+40, y=center_y-30,
		modifiers=alicorn.Input_Modifiers{shift=true},
	}})
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Up, x=center_x+slider.bounds.w+40, y=center_y-30, button=alicorn.POINTER_BUTTON_PRIMARY,
		modifiers=alicorn.Input_Modifiers{shift=true},
	}})
	testing.expect(t, status == .Ok && app.gain > 0 && app.gain < coarse,
		"Shift-drag should change the value by less than an equal coarse drag")

	app.gain = 2
	_ = testui.step(&handle, testui.Input{kind=.Time_Advance})
	start := app.gain
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Down, x=center_x, y=center_y, button=alicorn.POINTER_BUTTON_PRIMARY,
	}})
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Move, x=center_x, y=center_y-35,
	}})
	if status == .Ok && app.gain != start {
		status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{kind=.Cancel}})
	}
	testing.expect(t, status == .Ok && app.gain == start,
		"seeded regression: canceling an active drag must restore the drag-start value")
	testui.destroy_element(&slider)
}

@(test)
test_audio_acceptance_text_entry_reset_and_focus_order :: proc(t: ^testing.T) {
	app := Audio_App{gain=0, reduce_motion=false}
	handle, ok := audio_accept_open(&app)
	if !testing.expect(t, ok, "the component should initialize in TestUI") { audio_accept_close(&app, &handle); return }
	defer audio_accept_close(&app, &handle)

	slider, slider_ok := audio_accept_find(t, &handle, .Slider, "Output gain")
	field, field_ok := audio_accept_field(t, &handle)
	reset, reset_ok := audio_accept_find(t, &handle, .Button, "Reset gain")
	if !slider_ok || !field_ok || !reset_ok { return }
	if slider.visual_node != 0 { _ = alicorn.focus(handle.runtime, slider.visual_node) }
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Key, key=.Tab}) == .Ok,
		"Tab should advance from Slider to the numeric text field")
	field_now, field_now_ok := audio_accept_field(t, &handle)
	if field_now_ok {
		testing.expect(t, field_now.focused, "the numeric text field should be the next focus target")
		testui.destroy_element(&field_now)
	}
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Key, key=.Tab}) == .Ok,
		"the next Tab should advance from the text field to Reset")
	reset_now, reset_now_ok := audio_accept_find(t, &handle, .Button, "Reset gain")
	if reset_now_ok {
		testing.expect(t, reset_now.focused, "Reset should follow the text field in focus order")
		testui.destroy_element(&reset_now)
	}

	if field.visual_node != 0 { _ = alicorn.focus(handle.runtime, field.visual_node) }
	for _ in 0..<24 { _ = testui.step(&handle, testui.Input{kind=.Key, key=.Backspace}) }
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Text_Commit, text="-12.5"}) == .Ok,
		"the field should accept committed numeric text")
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Key, key=.Return}) == .Ok && abs(app.gain+12.5) < 0.001,
		"Enter should apply a valid decimal value to the model")

	field_now, field_now_ok = audio_accept_field(t, &handle)
	if field_now_ok && field_now.visual_node != 0 { _ = alicorn.focus(handle.runtime, field_now.visual_node) }
	if field_now_ok { testui.destroy_element(&field_now) }
	for _ in 0..<24 { _ = testui.step(&handle, testui.Input{kind=.Key, key=.Backspace}) }
	_ = testui.step(&handle, testui.Input{kind=.Text_Commit, text="loud"})
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Return})
	field_now, field_now_ok = audio_accept_field(t, &handle)
	if field_now_ok {
		testing.expect(t, app.gain == -12.5 && alicorn.semantic_states_has(field_now.states, .Invalid),
			"invalid text must preserve the model and expose an accessible Invalid state")
		_ = testui.step(&handle, testui.Input{kind=.Key, key=.Escape})
	}
	if field_now_ok { testui.destroy_element(&field_now) }
	field_now, field_now_ok = audio_accept_field(t, &handle)
	if field_now_ok {
		testing.expectf(t, !alicorn.semantic_states_has(field_now.states, .Invalid) &&
			strings.contains(field_now.value, "12.5"),
			"Escape should restore the last applied numeric text and clear Invalid; value=%q states=%v",
			field_now.value, field_now.states)
		visible := testui.expect_visible_text(&handle, &field_now, field_now.value)
		testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
		testui.destroy_element(&field_now)
	}
	testui.destroy_element(&slider)
	testui.destroy_element(&field)
	testui.destroy_element(&reset)

	reset, reset_ok = audio_accept_find(t, &handle, .Button, "Reset gain")
	if reset_ok {
		testing.expect(t, testui.click(&handle, &reset) == .Ok && app.gain == 0,
			"Reset gain should reset the app-owned value")
		testui.destroy_element(&reset)
	}
	field, field_ok = audio_accept_field(t, &handle)
	if field_ok {
		testing.expect(t, !alicorn.semantic_states_has(field.states, .Invalid),
			"Escape should clear invalid state after restoring the last applied value")
		testui.destroy_element(&field)
	}
}

@(test)
test_audio_acceptance_compact_layout_motion_and_settled_idle :: proc(t: ^testing.T) {
	app := Audio_App{gain=0, reduce_motion=false}
	handle, ok := audio_accept_open(&app, width=320, height=240)
	if !testing.expect(t, ok, "the component should initialize in a compact viewport") { audio_accept_close(&app, &handle); return }
	defer audio_accept_close(&app, &handle)

	audio_accept_compact_element(t, &handle, .Slider, "Output gain")
	field, field_found := audio_accept_field(t, &handle)
	if field_found {
		testing.expect(t, field.has_bounds && field.bounds.x >= 0 && field.bounds.y >= 0 &&
			field.bounds.x+field.bounds.w <= 320 && field.bounds.y+field.bounds.h <= 240,
			"the text field should fit the compact viewport")
		testui.destroy_element(&field)
	}
	audio_accept_compact_element(t, &handle, .Button, "Reset gain")

	slider, found := audio_accept_find(t, &handle, .Slider, "Output gain")
	if !found { return }
	id := slider.semantic_id
	if slider.visual_node != 0 { _ = alicorn.focus(handle.runtime, slider.visual_node) }
	testui.destroy_element(&slider)
	_ = testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=id,
		semantic_action=.Set_Value, semantic_numeric=2, semantic_has_numeric=true})
	activity := alicorn.motion_activity(handle.runtime)
	testing.expect(t, activity.active_owners > 0,
		"the decorative value marker should settle after an ordinary value change")
	_ = testui.advance_time(&handle, 1_000_000_000)
	activity = alicorn.motion_activity(handle.runtime)
	testing.expect(t, activity.active_owners == 0 && activity.unestablished_deadlines == 0,
		"the value decoration should settle to idle")

	app.reduce_motion = true
	alicorn.invalidate_root(handle.runtime, "acceptance reduced motion preference")
	_ = testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=id,
		semantic_action=.Set_Value, semantic_numeric=4, semantic_has_numeric=true})
	activity = alicorn.motion_activity(handle.runtime)
	testing.expect(t, activity.active_owners == 0 && abs(app.gain-4) < 0.001 &&
		abs(audio_accept_slider_value(t, &handle)-4) < 0.001,
		"reduced motion should snap decoration while value and semantics update immediately")
	testing.expect(t, testui.advance_time(&handle, 1_000_000_000) == .Ok &&
		testui.last_turn(&handle).work.descriptions_emitted == 0,
		"the settled component should remain idle")
}
