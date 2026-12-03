package testui

// A copyable custom slider (a rotary knob) built from public ui primitives:
// it receives keyboard input and assistive-technology value actions through
// one interaction scope (#271), and its published value always matches the
// value it applied.

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Adjust_Knob_App :: struct {
	gain: f32,
	keyboard: int,
	semantic: int,
	last_modifiers: alicorn.Input_Modifiers,
}

ADJUST_KNOB_STEP :: f32(0.05)

adjust_knob_render :: proc(app: ^Adjust_Knob_App, ctx: ^ui.UI) {
	owner, _ := alicorn.button_begin(ctx, "Gain", key=alicorn.key_string("adjust-knob"),
		style=ui.layout_style(.Column, width=56, height=56), presentation=.Custom)
	if owner == 0 { return }
	defer alicorn.button_end(ctx)
	_ = ui.interaction_scope(ctx, owner, rawptr(app), ui.Interaction_Scope_Options{
		keys={.Left, .Right}, semantic_actions={.Increment, .Decrement, .Set_Value},
	})
	for {
		event, found := ui.interaction_event_next(ctx, owner)
		if !found { break }
		if event.kind != .Key { continue }
		app.keyboard += 1
		app.last_modifiers = event.modifiers
		if event.key == .Right {
			step := ADJUST_KNOB_STEP
			if event.modifiers.shift { step *= 2 }
			app.gain += step
		}
		if event.key == .Left { app.gain -= ADJUST_KNOB_STEP }
	}
	for {
		request, found := ui.interaction_semantic_action_next(ctx, owner)
		if !found { break }
		app.semantic += 1
		#partial switch request.action {
		case .Increment: app.gain += ADJUST_KNOB_STEP
		case .Decrement: app.gain -= ADJUST_KNOB_STEP
		case .Set_Value: app.gain = f32(request.numeric_value)
		}
	}
	app.gain = clamp(app.gain, 0, 1)
	_ = alicorn.semantic_description(ctx, .Slider, "Gain", value=fmt.tprintf("%.2f", app.gain), actions={.Focus})
	_ = alicorn.semantic_numeric_range(ctx, f64(app.gain), 0, 1, f64(ADJUST_KNOB_STEP))
}

adjust_knob_element :: proc(t: ^testing.T, h: ^Test_Handle(Adjust_Knob_App)) -> (element: Element, ok: bool) {
	found := find(h, Query{role=.Slider, name="Gain", match_role=true, match_name=true})
	if !testing.expect(t, found.match == .Unique, "the knob should publish one Slider named Gain") {
		destroy_find_result(&found)
		return
	}
	return found.element, true
}

@(test)
test_custom_knob_receives_semantic_adjust_actions_through_its_scope :: proc(t: ^testing.T) {
	app := Adjust_Knob_App{gain=0.5}
	h, status := open(&app, adjust_knob_render, width=200, height=120)
	if !testing.expect(t, status == .Ok, "the knob fixture should open") { return }
	defer close(&h)

	knob, ok := adjust_knob_element(t, &h)
	if !ok { return }
	testing.expectf(t, alicorn.semantic_actions_has(knob.actions, .Increment) &&
		alicorn.semantic_actions_has(knob.actions, .Decrement) &&
		alicorn.semantic_actions_has(knob.actions, .Set_Value),
		"the knob should advertise the value actions its scope accepts, got %v", knob.actions)
	id := knob.semantic_id
	destroy_element(&knob)

	testing.expect(t, step(&h, Input{kind=.Semantic_Action, semantic_id=id, semantic_action=.Increment}) == .Ok,
		"Increment should be accepted")
	testing.expectf(t, abs(app.gain-0.55) < 1e-5 && app.semantic == 1, "Increment should step the knob, got %.3f", app.gain)

	testing.expect(t, step(&h, Input{kind=.Semantic_Action, semantic_id=id, semantic_action=.Decrement}) == .Ok,
		"Decrement should be accepted")
	testing.expectf(t, abs(app.gain-0.5) < 1e-5, "Decrement should step back, got %.3f", app.gain)

	testing.expect(t, step(&h, Input{kind=.Semantic_Action, semantic_id=id, semantic_action=.Set_Value,
		semantic_numeric=0.85, semantic_has_numeric=true}) == .Ok, "a numeric Set_Value should be accepted")
	testing.expectf(t, abs(app.gain-0.85) < 1e-5, "Set_Value should apply its number, got %.3f", app.gain)

	// The published value and numeric range describe the applied value.
	knob, ok = adjust_knob_element(t, &h)
	if !ok { return }
	testing.expectf(t, knob.value == "0.85", "the published value should be the applied one, got %q", knob.value)
	destroy_element(&knob)

	// Keyboard input still arrives through the same scope.
	knob, ok = adjust_knob_element(t, &h)
	if ok {
		_ = alicorn.focus(h.runtime, knob.visual_node)
		destroy_element(&knob)
	}
	testing.expect(t, step(&h, Input{kind=.Key, key=.Right}) == .Ok, "Right should be accepted")
	testing.expectf(t, abs(app.gain-0.9) < 1e-5 && app.keyboard == 1, "Right should still step the knob, got %.3f", app.gain)
	testing.expect(t, app.last_modifiers == {}, "an unmodified Right event should have no modifiers")
	testing.expect(t, step(&h, Input{kind=.Key, key=.Right, modifiers={shift=true}}) == .Ok,
		"Shift+Right should be accepted by the same interaction scope")
	testing.expectf(t, app.last_modifiers == alicorn.Input_Modifiers{shift=true} &&
		abs(app.gain-1.0) < 1e-5 && app.keyboard == 2,
		"the scope should distinguish Shift+Right and apply its larger step, gain=%.3f modifiers=%v",
		app.gain, app.last_modifiers)
	physical_cases := [7]alicorn.Input_Modifiers{
		{control=true},
		{alt=true},
		{super=true},
		{shift=true, control=true},
		{control=true, alt=true},
		{super=true, alt=true},
		{shift=true, control=true, alt=true, super=true},
	}
	for expected in physical_cases {
		_ = step(&h, Input{kind=.Key, key=.Right, modifiers=expected})
		testing.expect(t, app.last_modifiers == expected,
			"TestUI should preserve Control, Alt, Command, and combined physical modifier snapshots")
	}

	// Clamped at the maximum; once settled, idle time does no work.
	for _ in 0..<4 { _ = step(&h, Input{kind=.Semantic_Action, semantic_id=id, semantic_action=.Increment}) }
	testing.expectf(t, app.gain == 1, "repeated Increment should clamp at the maximum, got %.3f", app.gain)
	_ = advance_time(&h, 1_000_000_000)
	work := last_turn(&h).work
	testing.expectf(t, work.descriptions_emitted == 0, "a settled knob should not describe again, got %d", work.descriptions_emitted)
}
