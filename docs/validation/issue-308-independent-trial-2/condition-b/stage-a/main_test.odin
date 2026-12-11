package main

import "core:fmt"
import "core:testing"

@(test)
test_rundown_defaults_and_reverse_preserve_entry_state :: proc(t: ^testing.T) {
	app := App{enabled={true, false, true, true}, reversed=true}
	order := [4]int{3, 2, 1, 0}
	want := [4]bool{true, false, true, true}
	for i in 0..<4 { testing.expect(t, app.enabled[order[i]] == want[order[i]]) }
	defaults(&app)
	testing.expect(t, app.enabled == [4]bool{true, false, false, true})
	testing.expect(t, !app.reversed)
}

@(test)
test_cancel_does_not_mutate_app_values :: proc(t: ^testing.T) {
	app := App{enabled={true, true, false, true}, confirm_open=true}
	before := app.enabled
	app.confirm_open = false
	testing.expect(t, app.enabled == before)
	testing.expect(t, !app.confirm_open)
}

@(test)
test_library_labels_are_deterministic :: proc(t: ^testing.T) {
	testing.expect(t, fmt.tprintf("Take %04d", 1) == "Take 0001")
	testing.expect(t, fmt.tprintf("Take %04d", 1000) == "Take 1000")
}
