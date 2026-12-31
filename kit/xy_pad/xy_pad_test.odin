#+build !js
package xy_pad

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

Test_App :: struct {
	states:   [2]State,
	value, second: [2]f64,
	disabled: bool,
	last:     Event,
	changes:  int,
}

test_axes := [2]Axis{
	{name="Brightness", low="darker", high="brighter", minimum=-1, maximum=1, step=0.1, decimals=1},
	{name="Length", low="shorter", high="longer", minimum=-1, maximum=1, step=0.1, decimals=1},
}

test_render :: proc(app: ^Test_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="root", gap=10, padding=10) {
		if event := xy_pad(ctx, &app.states[0], "Lean", &app.value, test_axes, key="lean", width=200, height=200, disabled=app.disabled); event.kind != .None {
			app.last = event
			app.changes += 1
		}
		_ = xy_pad(ctx, &app.states[1], "Blend", &app.second, test_axes, key="blend", width=200, height=200)
	}
}

test_open :: proc(app: ^Test_App, t: ^testing.T) -> testui.Test_Handle(Test_App) {
	handle, status := testui.open(app, test_render, width=460, height=280)
	testing.expectf(t, status == .Ok, "opened: %v %s", status, testui.last_turn_diagnostic(&handle))
	return handle
}

test_close :: proc(app: ^Test_App, handle: ^testui.Test_Handle(Test_App)) {
	testui.close(handle)
	for &state in app.states { destroy(&state) }
}

@(private="file")
pointer :: proc(t: ^testing.T, h: ^testui.Test_Handle(Test_App), kind: alicorn.Pointer_Kind, x, y: f32, shift := false, clicks: u8 = 1, loc := #caller_location) {
	status := testui.step(h, {kind=.Pointer, pointer={kind=kind, x=x, y=y, button=0 if kind == .Move else alicorn.POINTER_BUTTON_PRIMARY, modifiers={shift=shift}, click_count=clicks}})
	testing.expectf(t, status == .Ok, "%v %s", status, testui.last_turn_diagnostic(h), loc=loc)
}

@(private="file")
press :: proc(t: ^testing.T, h: ^testui.Test_Handle(Test_App), key: testui.Key, shift := false, loc := #caller_location) {
	status := testui.press_key(h, key, shift=shift)
	testing.expectf(t, status == .Ok, "%v %s", status, testui.last_turn_diagnostic(h), loc=loc)
}

@(private="file")
semantic :: proc(h: ^testui.Test_Handle(Test_App), role: alicorn.Semantic_Role, name: string) -> alicorn.Semantic_Node {
	for node in alicorn.semantic_snapshot(h.runtime, context.temp_allocator).nodes { if node.role == role && node.label == name { return node } }
	return {}
}

@(private="file")
near :: proc(t: ^testing.T, value, wanted: [2]f64, loc := #caller_location) {
	testing.expectf(t, abs(value.x-wanted.x) < 1e-6 && abs(value.y-wanted.y) < 1e-6, "%v is not %v", value, wanted, loc=loc)
}

@(test)
test_a_drag_moves_both_values :: proc(t: ^testing.T) {
	app: Test_App
	h := test_open(&app, t)
	defer test_close(&app, &h)
	b := semantic(&h, .Group, "Lean").bounds
	testing.expect_value(t, b.w, 200)
	// It goes to the pointer at once; up is more.
	pointer(t, &h, .Down, b.x+150, b.y+50)
	near(t, app.value, {0.5, 0.5})
	testing.expect_value(t, app.last.kind, Event_Kind.Changed)
	pointer(t, &h, .Move, b.x+100, b.y+150)
	near(t, app.value, {0, -0.5})
	// Fine: ten times as far for the same.
	pointer(t, &h, .Move, b.x+130, b.y+150, shift=true)
	near(t, app.value, {0.03, -0.5})
	// Past the edge and back by as much.
	pointer(t, &h, .Move, b.x+430, b.y+150)
	near(t, app.value, {1, -0.5})
	pointer(t, &h, .Move, b.x+130, b.y+150)
	near(t, app.value, {0, -0.5})
	pointer(t, &h, .Up, b.x+130, b.y+150)
	testing.expect_value(t, app.last.kind, Event_Kind.Committed)
	near(t, app.last.before, {0, 0})
	// Taken back.
	pointer(t, &h, .Down, b.x+20, b.y+20)
	press(t, &h, .Escape)
	near(t, app.value, {0, -0.5})
	testing.expect_value(t, app.last.kind, Event_Kind.Cancelled)
	pointer(t, &h, .Move, b.x+180, b.y+20)
	pointer(t, &h, .Up, b.x+180, b.y+20)
	near(t, app.value, {0, -0.5})
	// A double press puts it back to rest.
	pointer(t, &h, .Down, b.x+20, b.y+20)
	pointer(t, &h, .Up, b.x+20, b.y+20)
	pointer(t, &h, .Down, b.x+20, b.y+20, clicks=2)
	pointer(t, &h, .Up, b.x+20, b.y+20, clicks=2)
	near(t, app.value, {0, 0})
	near(t, app.second, {0, 0})
}

@(test)
test_the_keyboard_and_a_screen_reader_reach_both_axes :: proc(t: ^testing.T) {
	app: Test_App
	h := test_open(&app, t)
	defer test_close(&app, &h)
	press(t, &h, .Tab)
	press(t, &h, .Right)
	press(t, &h, .Up)
	press(t, &h, .Up)
	near(t, app.value, {0.1, 0.2})
	press(t, &h, .Left, shift=true)
	near(t, app.value, {0.09, 0.2})
	plane := semantic(&h, .Group, "Lean")
	testing.expect_value(t, plane.visual_node, alicorn.focused_node(h.runtime))
	testing.expect_value(t, plane.value, "Brightness 0.1, Length 0.2")
	press(t, &h, .Home)
	near(t, app.value, {0, 0})
	// Each axis is a slider of its own, next with Tab.
	press(t, &h, .Tab)
	testing.expect_value(t, semantic(&h, .Slider, "Brightness").visual_node, alicorn.focused_node(h.runtime))
	press(t, &h, .Up)
	near(t, app.value, {0.1, 0})
	press(t, &h, .Tab)
	length := semantic(&h, .Slider, "Length")
	testing.expect_value(t, length.visual_node, alicorn.focused_node(h.runtime))
	_ = testui.step(&h, {kind=.Semantic_Action, semantic_id=length.id, semantic_action=.Set_Value, semantic_numeric=-0.75, semantic_has_numeric=true})
	near(t, app.value, {0.1, -0.75})
	near(t, app.last.before, {0.1, 0})
	// An exact value is typed.
	press(t, &h, .Return)
	_ = testui.type_text(&h, "1/4")
	press(t, &h, .Return)
	near(t, app.value, {0.1, 0.25})
}

@(test)
test_a_disabled_pad_takes_nothing :: proc(t: ^testing.T) {
	app := Test_App{disabled=true}
	h := test_open(&app, t)
	defer test_close(&app, &h)
	plane := semantic(&h, .Group, "Lean")
	testing.expect(t, .Disabled in plane.states)
	pointer(t, &h, .Down, plane.bounds.x+20, plane.bounds.y+20)
	pointer(t, &h, .Up, plane.bounds.x+20, plane.bounds.y+20)
	near(t, app.value, {0, 0})
	testing.expect_value(t, app.changes, 0)
	testing.expect_value(t, place({-1, 1}, test_axes), [2]f32{0, 0})
	testing.expect_value(t, place({5, -5}, test_axes), [2]f32{1, 1})
}
