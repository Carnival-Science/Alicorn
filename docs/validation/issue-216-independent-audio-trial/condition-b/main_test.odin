package main

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

audio_test_open :: proc(t: ^testing.T, app: ^Audio_App, width := 320, height := 240) -> (testui.Test_Handle(Audio_App), bool) {
    handle, status := testui.open(app, audio_render, width=width, height=height)
    ok := testing.expect(t, status == .Ok, "TestUI should describe the Output Gain app")
    return handle, ok
}

audio_test_find :: proc(
    t: ^testing.T,
    handle: ^testui.Test_Handle(Audio_App),
    role: alicorn.Semantic_Role,
    name: string,
) -> (alicorn.Node_ID, alicorn.Rect, alicorn.Semantic_ID, bool) {
    found := testui.find(handle, testui.Query{role=role, name=name, match_role=true, match_name=true})
    defer testui.destroy_find_result(&found)
    ok := testing.expect(t, found.match == .Unique && found.element.has_bounds,
        "Expected one semantic control with finalized bounds")
    return found.element.visual_node, found.element.bounds, found.element.semantic_id, ok
}

audio_test_key :: proc(handle: ^testui.Test_Handle(Audio_App), key: testui.Key, modifiers := alicorn.Input_Modifiers{}) -> testui.Status {
    return testui.step(handle, testui.Input{kind=.Key, key=key, modifiers=modifiers})
}

audio_test_pointer :: proc(
    handle: ^testui.Test_Handle(Audio_App),
    kind: alicorn.Pointer_Kind,
    x, y: f32,
    modifiers := alicorn.Input_Modifiers{},
) -> testui.Status {
    return testui.step(handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
        kind=kind, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY, modifiers=modifiers,
    }})
}

audio_test_readout :: proc(t: ^testing.T, handle: ^testui.Test_Handle(Audio_App), expected: string) {
    found := testui.find(handle, testui.Query{key=ui.key_string("gain-readout"), match_key=true})
    defer testui.destroy_find_result(&found)
    if !testing.expectf(t, found.match == .Unique && found.element.value == expected,
        "The readout should publish the current formatted gain: match=%v value=%q expected=%q",
        found.match, found.element.value, expected) { return }
    report := testui.expect_visible_text(handle, &found.element, expected)
    testing.expect(t, report.ok, testui.visible_text_diagnostic(report))
}

@(test)
test_output_gain_keyboard_semantics_range_and_readout :: proc(t: ^testing.T) {
    app: Audio_App
    if !testing.expect(t, audio_app_init(&app), "App state should initialize") { return }
    defer audio_app_destroy(&app)
    handle, ok := audio_test_open(t, &app)
    if !ok { return }
    defer testui.close(&handle)

    slider, _, semantic, found := audio_test_find(t, &handle, .Slider, "Output gain")
    if !found { return }
    testing.expect(t, alicorn.focus(handle.runtime, slider), "The dial should accept keyboard focus")
    testing.expect(t, audio_test_key(&handle, .Right) == .Ok && app.gain == 1,
        "Right should increase by 1 dB")
    audio_test_readout(t, &handle, "+1.0 dB")
    testing.expect(t, audio_test_key(&handle, .Right, alicorn.Input_Modifiers{shift=true}) == .Ok &&
        abs(app.gain-1.1) < 0.001, "Shift+Right should increase by 0.1 dB")
    audio_test_readout(t, &handle, "+1.1 dB")
    testing.expect(t, audio_test_key(&handle, .Left, alicorn.Input_Modifiers{shift=true}) == .Ok &&
        app.gain == 1, "Shift+Left should decrease by 0.1 dB")
    testing.expect(t, audio_test_key(&handle, .Down) == .Ok && app.gain == 0,
        "Down should decrease by 1 dB")
    testing.expect(t, audio_test_key(&handle, .Home) == .Ok && app.gain == 0,
        "Home should reset to 0 dB")

    status := testui.step(&handle, testui.Input{kind=.Semantic_Action,
        semantic_id=semantic, semantic_action=.Set_Value, semantic_numeric=6,
        semantic_has_numeric=true})
    testing.expect(t, status == .Ok && app.gain == 6, "Numeric Set_Value should reach +6 dB")
    testing.expect(t, audio_test_key(&handle, .Right) == .Ok && app.gain == 6,
        "The maximum should clamp at +6 dB")
    status = testui.step(&handle, testui.Input{kind=.Semantic_Action,
        semantic_id=semantic, semantic_action=.Set_Value, semantic_numeric=-60,
        semantic_has_numeric=true})
    testing.expect(t, status == .Ok && app.gain == -60, "Numeric Set_Value should reach −60 dB")
    testing.expect(t, audio_test_key(&handle, .Left) == .Ok && app.gain == -60,
        "The minimum should clamp at −60 dB")
    status = testui.step(&handle, testui.Input{kind=.Semantic_Action,
        semantic_id=semantic, semantic_action=.Increment})
    testing.expect(t, status == .Ok && app.gain == -59.9,
        "Semantic Increment should use the published 0.1 dB step")
    audio_test_readout(t, &handle, "-59.9 dB")
}

@(test)
test_output_gain_pointer_capture_shift_drag_and_cancel_seeded_regression :: proc(t: ^testing.T) {
    app: Audio_App
    if !testing.expect(t, audio_app_init(&app), "App state should initialize") { return }
    defer audio_app_destroy(&app)
    handle, ok := audio_test_open(t, &app)
    if !ok { return }
    defer testui.close(&handle)

    slider, bounds, semantic, found := audio_test_find(t, &handle, .Slider, "Output gain")
    if !found { return }
    center_x, center_y := bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5
    _ = testui.step(&handle, testui.Input{kind=.Semantic_Action,
        semantic_id=semantic, semantic_action=.Set_Value, semantic_numeric=0,
        semantic_has_numeric=true})
    testing.expect(t, audio_test_pointer(&handle, .Down, center_x, center_y) == .Ok,
        "Primary down should begin the dial gesture")
    _ = audio_test_pointer(&handle, .Move, center_x+150, center_y-18,
        modifiers=alicorn.Input_Modifiers{shift=true})
    testing.expect(t, app.gain > 0 && app.gain < 1,
        "Shift-drag outside the dial should be captured and finer than an ordinary drag")
    testing.expect(t, alicorn.pointer_capture_owner(handle.runtime) == slider,
        "The slider should own pointer capture outside its bounds")
    _ = audio_test_pointer(&handle, .Up, center_x+150, center_y-18)
    testing.expect(t, app.drag.active == false && alicorn.pointer_capture_owner(handle.runtime) == 0,
        "Pointer up should end capture")

    start_value := f32(-12.3)
    _ = testui.step(&handle, testui.Input{kind=.Semantic_Action,
        semantic_id=semantic, semantic_action=.Set_Value, semantic_numeric=f64(start_value),
        semantic_has_numeric=true})
    start_value = app.gain
    _ = audio_test_pointer(&handle, .Down, center_x, center_y)
    _ = audio_test_pointer(&handle, .Move, center_x, center_y+40)
    testing.expect(t, app.gain != start_value, "The seeded second drag should change gain")
    _ = audio_test_pointer(&handle, .Cancel, center_x, center_y+40)
    testing.expectf(t, abs(app.gain-start_value) < 0.001 && !app.drag.active,
        "Cancel must restore the drag-start value %.1f dB, got %.1f dB", start_value, app.gain)
}

@(test)
test_output_gain_text_entry_escape_reset_and_focus_order :: proc(t: ^testing.T) {
    app: Audio_App
    if !testing.expect(t, audio_app_init(&app), "App state should initialize") { return }
    defer audio_app_destroy(&app)
    handle, ok := audio_test_open(t, &app)
    if !ok { return }
    defer testui.close(&handle)

    slider, _, _, slider_found := audio_test_find(t, &handle, .Slider, "Output gain")
    field, _, _, field_found := audio_test_find(t, &handle, .Text_Field, "Manual gain in decibels")
    reset, _, _, reset_found := audio_test_find(t, &handle, .Button, "Reset gain")
    if !(slider_found && field_found && reset_found) { return }

    _ = alicorn.focus(handle.runtime, slider)
    _ = audio_test_key(&handle, .Tab)
    testing.expect(t, alicorn.focused_node(handle.runtime) == field,
        "Tab from the Slider should focus the text field")
    _ = audio_test_key(&handle, .Tab)
    testing.expect(t, alicorn.focused_node(handle.runtime) == reset,
        "Tab from the text field should focus Reset gain")
    _ = alicorn.focus(handle.runtime, field)
    for _ in 0..<8 { _ = audio_test_key(&handle, .Backspace) }
    _ = testui.step(&handle, testui.Input{kind=.Text_Commit, text="5.3"})
    _ = audio_test_key(&handle, .Return)
    testing.expectf(t, app.gain == 5.3 && !app.entry_invalid,
        "Enter should apply a valid decimal dB value, entry=%q gain=%.1f invalid=%v", app.entry.text, app.gain, app.entry_invalid)
    audio_test_readout(t, &handle, "+5.3 dB")

    for _ in 0..<12 { _ = audio_test_key(&handle, .Backspace) }
    _ = testui.step(&handle, testui.Input{kind=.Text_Commit, text="-61"})
    _ = audio_test_key(&handle, .Return)
    testing.expect(t, app.gain == 5.3 && app.entry_invalid,
        "Out-of-range text should be rejected without changing the model")
    invalid := testui.find(&handle, testui.Query{role=.Text_Field,
        name="Manual gain in decibels", match_role=true, match_name=true})
    testing.expect(t, invalid.match == .Unique && .Invalid in invalid.element.states,
        "Invalid input should expose the Invalid semantic state")
    testui.destroy_find_result(&invalid)
    _ = audio_test_key(&handle, .Escape)
    testing.expect(t, !app.entry_invalid && app.entry.text == "+5.3",
        "Escape should restore the last applied value in the entry")

    reset_result := testui.find(&handle, testui.Query{role=.Button, name="Reset gain", match_role=true, match_name=true})
    if reset_result.match == .Unique { _ = testui.click(&handle, &reset_result.element) }
    testui.destroy_find_result(&reset_result)
    testing.expect(t, app.gain == 0 && app.entry.text == "0.0",
        "Reset gain should reset the model and editable field")
    audio_test_readout(t, &handle, "0.0 dB")
}

@(test)
test_output_gain_compact_layout_motion_and_reduced_motion :: proc(t: ^testing.T) {
    app: Audio_App
    if !testing.expect(t, audio_app_init(&app), "App state should initialize") { return }
    defer audio_app_destroy(&app)
    app.reduce_motion = true
    handle, ok := audio_test_open(t, &app, 320, 240)
    if !ok { return }
    defer testui.close(&handle)

    for role_name in ([3]struct{role: alicorn.Semantic_Role, name: string}{
        { .Slider, "Output gain" },
        { .Text_Field, "Manual gain in decibels" },
        { .Button, "Reset gain" },
    }) {
        found := testui.find(&handle, testui.Query{role=role_name.role, name=role_name.name,
            match_role=true, match_name=true})
        if testing.expect(t, found.match == .Unique && found.element.has_bounds,
            "Every control should remain visible at 320×240") {
            b := found.element.bounds
            testing.expect(t, b.x >= 0 && b.y >= 0 && b.x+b.w <= 320 && b.y+b.h <= 240,
                "Each compact control should fit inside the logical viewport")
        }
        testui.destroy_find_result(&found)
    }
    slider, _, semantic, found := audio_test_find(t, &handle, .Slider, "Output gain")
    if !found { return }
    _ = testui.step(&handle, testui.Input{kind=.Semantic_Action,
        semantic_id=semantic, semantic_action=.Set_Value, semantic_numeric=3.7,
        semantic_has_numeric=true})
    testing.expect(t, app.gain == 3.7, "The reduced-motion app should apply its model immediately")
    audio_test_readout(t, &handle, "+3.7 dB")
    _ = testui.advance_time(&handle, 2_000_000_000)
    work := testui.last_turn(&handle).work
    testing.expect(t, work.descriptions_emitted == 0,
        "A settled decorative marker should return to idle")
    _ = slider
}
