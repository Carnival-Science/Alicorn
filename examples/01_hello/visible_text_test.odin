package main

import "core:testing"
import testui "alicorn:testui"

@(test)
test_count_is_readable_in_a_small_window :: proc(t: ^testing.T) {
    app := App{}
    h, status := testui.open(&app, render, width=430, height=540)
    if !testing.expect_value(t, status, testui.Status.Ok) { return }
    defer testui.close(&h)

    button := testui.find(&h, {role=.Button, match_role=true})
    defer testui.destroy_find_result(&button)
    if !testing.expect_value(t, button.match, testui.Find_Match.Unique) { return }
    if !testing.expect_value(t, testui.click(&h, &button.element), testui.Status.Ok) { return }

    // Query again after input, then check the glyphs, not only the name.
    counted := testui.find(&h, {role=.Button, name="Count: 1", match_role=true, match_name=true})
    defer testui.destroy_find_result(&counted)
    if !testing.expect(t, counted.match == .Unique, "expected one button named Count: 1") { return }
    visible := testui.expect_visible_text(&h, &counted.element, "Count: 1")
    testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
}
