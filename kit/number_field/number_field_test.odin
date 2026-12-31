#+build !js
package number_field

import "core:math"
import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

Test_App :: struct {
	states: [2]State,
	gain:   f64, // dB
	length: f64, // ms
	options: Options,
	log:    [dynamic]Event,
	other:  int,
}

LENGTH :: Options{minimum=0, maximum=5000, step=10, decimals=0, unit="ms"}
length_units := [?]Unit{{"s", 1000}}

test_render :: proc(app: ^Test_App, ctx: ^ui.UI) {
	if ui.column(ctx, key="root", gap=8, padding=10) {
		if event := number_field(ctx, &app.states[0], "Gain", &app.gain, app.options, key="gain"); event.kind != .None {
			append(&app.log, event)
		}
		options := LENGTH
		options.units = length_units[:]
		_ = number_field(ctx, &app.states[1], "Length", &app.length, options, key="length")
		if ui.button(ctx, "Other", key="other", width=80, height=24) { app.other += 1 }
	}
}

test_open :: proc(app: ^Test_App, t: ^testing.T) -> testui.Test_Handle(Test_App) {
	app.gain, app.length = -12, 250
	if app.options.maximum == 0 { app.options = {minimum=-60, maximum=6, step=0.5, per_unit=0.25, decimals=1, unit="dB"} }
	handle, status := testui.open(app, test_render, width=300, height=200)
	testing.expectf(t, status == .Ok, "opened: %v %s", status, testui.last_turn_diagnostic(&handle))
	return handle
}

test_close :: proc(app: ^Test_App, handle: ^testui.Test_Handle(Test_App)) {
	testui.close(handle)
	for &state in app.states { destroy(&state) }
	delete(app.log)
}

@(private="file")
pointer :: proc(h: ^testui.Test_Handle(Test_App), kind: alicorn.Pointer_Kind, x, y: f32, modifiers := alicorn.Input_Modifiers{}, clicks: u8 = 1) -> testui.Status {
	return testui.step(h, {kind=.Pointer, pointer={kind=kind, x=x, y=y, button=0 if kind == .Move else alicorn.POINTER_BUTTON_PRIMARY, modifiers=modifiers, click_count=clicks}})
}

@(private="file")
center :: proc(h: ^testui.Test_Handle(Test_App), name: string) -> (x, y: f32) {
	found := testui.find(h, {name=name, match_name=true})
	defer testui.destroy_find_result(&found)
	return found.element.bounds.x+found.element.bounds.w/2, found.element.bounds.y+found.element.bounds.h/2
}

@(private="file")
semantic :: proc(h: ^testui.Test_Handle(Test_App), name: string) -> alicorn.Semantic_Node {
	for node in alicorn.semantic_snapshot(h.runtime, context.temp_allocator).nodes { if node.label == name { return node } }
	return {}
}

@(private="file")
ok :: proc(t: ^testing.T, h: ^testui.Test_Handle(Test_App), status: testui.Status, loc := #caller_location) {
	testing.expectf(t, status == .Ok, "%v %s", status, testui.last_turn_diagnostic(h), loc=loc)
}

@(test)
test_an_entry_is_read_the_same_way_always :: proc(t: ^testing.T) {
	units := [?]Unit{{"ms", 1}, {"s", 1000}, {"dB", 1}, {"st", 1}, {"%", 0.01}, {"µs", 0.001}}
	good := []struct { text: string, value: f64 }{
		{"-3 dB", -3}, {"250ms", 250}, {"+3st", 3}, {"1.5 S", 1500}, {"−6", -6}, {"200+50", 250}, {"1s - 250 ms", 750},
		{"2*(3+4)", 14}, {"10/4", 2.5}, {"50%", 0.5}, {" .5 ", 0.5}, {"3-−2", 5}, {"500µs", 0.5}, {"2+3*4", 14}, {"8/2/2", 2},
	}
	for entry in good {
		value, status := parse(entry.text, units[:])
		testing.expectf(t, status == .Ok && abs(value-entry.value) < 1e-9, "%q is %v %v", entry.text, value, status)
	}
	bad := []struct { text: string, status: Parse_Status }{
		{"", .Empty}, {"  ", .Empty}, {"abc", .Syntax}, {"3 kg", .Unknown_Unit}, {"1/0", .Not_Finite}, {"0/0", .Not_Finite},
		{"3 4", .Syntax}, {"(3", .Syntax}, {"3)", .Syntax}, {"3+", .Syntax}, {"1.2.3", .Syntax}, {".", .Syntax}, {"nan", .Syntax}, {"inf", .Syntax},
		{"((((((((((1))))))))))", .Syntax}, {"1e5", .Unknown_Unit},
		{"11111111111111111111111111111111111111111111111111111111111111111111", .Too_Long},
	}
	for entry in bad {
		value, status := parse(entry.text, units[:])
		testing.expectf(t, status == entry.status && value == 0, "%q is %v %v", entry.text, value, status)
	}
}

@(test)
test_a_drag_goes_in_steps_and_finer_with_shift :: proc(t: ^testing.T) {
	app: Test_App
	h := test_open(&app, t)
	defer test_close(&app, &h)
	x, y := center(&h, "Gain")
	ok(t, &h, pointer(&h, .Down, x, y))
	ok(t, &h, pointer(&h, .Move, x+2, y))
	testing.expect_value(t, app.gain, -12) // not a drag yet
	ok(t, &h, pointer(&h, .Move, x+4, y))
	testing.expect_value(t, app.gain, -12) // and no jump once it is
	ok(t, &h, pointer(&h, .Move, x+24, y))
	testing.expect_value(t, app.gain, -7)
	ok(t, &h, pointer(&h, .Move, x+44, y, {shift=true}))
	testing.expect_value(t, app.gain, -6.5)
	ok(t, &h, pointer(&h, .Move, x+46, y, {shift=true}))
	testing.expect_value(t, app.gain, -6.45)
	ok(t, &h, pointer(&h, .Up, x+46, y))
	last := app.log[len(app.log)-1]
	testing.expect_value(t, last, Event{.Committed, -6.45, -12})
	for event in app.log[:len(app.log)-1] { testing.expect_value(t, event.kind, Event_Kind.Changed) }
	// Past the end it stays there, and comes back at once.
	clear(&app.log)
	ok(t, &h, pointer(&h, .Down, x, y))
	ok(t, &h, pointer(&h, .Move, x+4, y))
	ok(t, &h, pointer(&h, .Move, x+900, y))
	testing.expect_value(t, app.gain, 6)
	ok(t, &h, pointer(&h, .Move, x+896, y))
	testing.expect_value(t, app.gain, 5)
	// Escape takes all of it back, and what follows of the drag does nothing.
	ok(t, &h, testui.press_key(&h, .Escape))
	testing.expect_value(t, app.gain, -6.45)
	testing.expect_value(t, app.log[len(app.log)-1].kind, Event_Kind.Cancelled)
	ok(t, &h, pointer(&h, .Move, x+300, y))
	ok(t, &h, pointer(&h, .Up, x+300, y))
	testing.expect_value(t, app.gain, -6.45)
}

@(test)
test_a_press_without_a_drag_changes_nothing :: proc(t: ^testing.T) {
	app: Test_App
	h := test_open(&app, t)
	defer test_close(&app, &h)
	ok(t, &h, testui.click(&h, "Gain"))
	testing.expect_value(t, app.gain, -12)
	testing.expect_value(t, len(app.log), 0)
	testing.expect(t, !app.states[0].editing)
}

@(test)
test_keys_and_assistive_technology_step_it :: proc(t: ^testing.T) {
	app: Test_App
	h := test_open(&app, t)
	defer test_close(&app, &h)
	ok(t, &h, testui.press_key(&h, .Tab))
	ok(t, &h, testui.press_key(&h, .Up))
	testing.expect_value(t, app.gain, -11.5)
	ok(t, &h, testui.press_key(&h, .Left, shift=true))
	testing.expect_value(t, app.gain, -11.55)
	ok(t, &h, testui.press_key(&h, .Page_Down))
	testing.expect_value(t, app.gain, -16.5)
	ok(t, &h, testui.press_key(&h, .End))
	testing.expect_value(t, app.gain, 6)
	testing.expect_value(t, app.log[len(app.log)-1], Event{.Committed, 6, -16.5})
	node := semantic(&h, "Gain")
	testing.expect_value(t, node.role, alicorn.Semantic_Role.Slider)
	testing.expect_value(t, node.value, "6.0 dB")
	testing.expect_value(t, node.numeric_value, 6)
	testing.expect(t, node.actions >= {.Focus, .Press, .Increment, .Decrement, .Set_Value})
	ok(t, &h, testui.step(&h, {kind=.Semantic_Action, semantic_id=node.id, semantic_action=.Decrement}))
	testing.expect_value(t, app.gain, 5.5)
}

@(test)
test_a_value_is_typed_with_its_unit :: proc(t: ^testing.T) {
	app: Test_App
	h := test_open(&app, t)
	defer test_close(&app, &h)
	x, y := center(&h, "Length")
	ok(t, &h, pointer(&h, .Down, x, y))
	ok(t, &h, pointer(&h, .Up, x, y))
	ok(t, &h, pointer(&h, .Down, x, y, clicks=2))
	ok(t, &h, pointer(&h, .Up, x, y, clicks=2))
	testing.expect(t, app.states[1].editing, "a double press opens it")
	node := semantic(&h, "Length")
	testing.expect_value(t, node.role, alicorn.Semantic_Role.Text_Field)
	testing.expect_value(t, node.value, "250")
	// What was there is selected, so typing replaces it.
	ok(t, &h, testui.type_text(&h, "1.2 s + 3ms"))
	ok(t, &h, testui.press_key(&h, .Return))
	testing.expect_value(t, app.length, 1203) // exactly, not at a step of 10
	node = semantic(&h, "Length")
	testing.expect_value(t, node.role, alicorn.Semantic_Role.Slider)
	testing.expect_value(t, alicorn.focused_node(h.runtime), node.visual_node)

	// Return opens it again. What makes no sense stays there to be put right.
	ok(t, &h, testui.press_key(&h, .Return))
	ok(t, &h, testui.type_text(&h, "12 kg"))
	ok(t, &h, testui.press_key(&h, .Return))
	testing.expect_value(t, app.length, 1203)
	node = semantic(&h, "Length")
	testing.expect(t, .Invalid in node.states && len(node.description) > 0, "it says why")
	ok(t, &h, testui.press_key(&h, .Escape))
	testing.expect_value(t, app.length, 1203)
	testing.expect(t, !app.states[1].editing)

	// Too much is the most there is.
	ok(t, &h, testui.press_key(&h, .Return))
	ok(t, &h, testui.type_text(&h, "99s"))
	ok(t, &h, testui.press_key(&h, .Return))
	testing.expect_value(t, app.length, 5000)
}

@(test)
test_leaving_an_entry_takes_it :: proc(t: ^testing.T) {
	app: Test_App
	h := test_open(&app, t)
	defer test_close(&app, &h)
	ok(t, &h, testui.press_key(&h, .Tab))
	ok(t, &h, testui.press_key(&h, .Return))
	ok(t, &h, testui.type_text(&h, "-3"))
	ok(t, &h, testui.click(&h, "Other"))
	testing.expect_value(t, app.other, 1)
	testing.expect_value(t, app.gain, -3)
	testing.expect(t, !app.states[0].editing)
	other := semantic(&h, "Other")
	testing.expect_value(t, alicorn.focused_node(h.runtime), other.visual_node)
}

@(test)
test_whole_numbers_and_disabled :: proc(t: ^testing.T) {
	app := Test_App{options={minimum=-12, maximum=12, step=1, integer=true, unit="st"}}
	h := test_open(&app, t)
	defer test_close(&app, &h)
	ok(t, &h, testui.press_key(&h, .Tab))
	ok(t, &h, testui.press_key(&h, .Right, shift=true))
	testing.expect_value(t, app.gain, -11)
	ok(t, &h, testui.press_key(&h, .Return))
	ok(t, &h, testui.type_text(&h, "2.6"))
	ok(t, &h, testui.press_key(&h, .Return))
	testing.expect_value(t, app.gain, 3)
	app.options.disabled = true
	ok(t, &h, testui.refresh(&h))
	node := semantic(&h, "Gain")
	testing.expect(t, .Disabled in node.states && node.actions == {})
	_ = testui.click(&h, "Gain")
	testing.expect_value(t, app.gain, 3)
	testing.expect(t, !options_valid({minimum=1, maximum=1}))
	testing.expect(t, !options_valid({minimum=0, maximum=math.inf_f64(1)}))
	testing.expect_value(t, format_value(-0.04, {maximum=1, decimals=1, unit="dB"}), "0.0 dB")
	testing.expect_value(t, format_value(40, {maximum=100, integer=true, unit="%"}), "40%")
}
