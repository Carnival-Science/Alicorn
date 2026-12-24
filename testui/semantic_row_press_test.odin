package testui

// A row is a button that publishes a collection role. Assistive technology
// presses it through that role, and the press has to reach the button.

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file") ROW_ROLES := [?]alicorn.Semantic_Role{.Tree_Item, .List_Box_Option, .List_Item}

@(private="file")
App :: struct {
	presses: [3]int,
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	for role, index in ROW_ROLES {
		row, pressed := alicorn.button_begin(ctx, "Row", key=alicorn.key_pair(0x524F57, u64(index)))
		if row != 0 {
			_ = alicorn.semantic_description(ctx, role, "Row", actions={.Press, .Focus})
			_ = alicorn.semantic_bind(ctx, alicorn.Semantic_ID{namespace=0x524F57, value=u64(index+1)})
			alicorn.button_end(ctx)
		}
		if pressed { app.presses[index] += 1 }
	}
}

@(test)
test_a_semantic_press_activates_a_row_of_any_role :: proc(t: ^testing.T) {
	app: App
	h, status := open(&app, render, width=240, height=240, check_stale=true)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	for role, index in ROW_ROLES {
		id := alicorn.Semantic_ID{namespace=0x524F57, value=u64(index+1)}
		testing.expect_value(t, step(&h, Input{kind=.Semantic_Action, semantic_id=id, semantic_action=.Press}), Status.Ok)
		testing.expectf(t, app.presses[index] == 1, "%v: pressed %d times", role, app.presses[index])
		_, queued := alicorn.semantic_request_pop(h.runtime)
		testing.expectf(t, !queued, "%v: an activated press must not also be queued", role)
	}
}
