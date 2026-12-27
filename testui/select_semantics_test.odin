package testui

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file")
App :: struct { choice: u64 }

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	fruit := [2]alicorn.Select_Option{{key=1, label="Apple"}, {key=2, label="Pear"}}
	roots := [1]alicorn.Select_Option{{key=3, label="Carrot"}}
	groups := [2]alicorn.Select_Group{{label="Fruit", options=fruit[:]}, {label="Roots", options=roots[:]}}
	result := alicorn.select_control_grouped(ctx, alicorn.key_string("food"), "Food", groups[:], app.choice)
	if result.changed { app.choice = result.selected_key }
}

// popup_semantics counts what the popup published: its list, groups and options.
@(private="file")
popup_semantics :: proc(h: ^Test_Handle(App)) -> (count: int) {
	for _, entity in h.runtime.semantic_entities {
		#partial switch entity.node.role {
		case .List_Box, .List_Box_Option, .Group: count += 1
		}
	}
	return
}

// A closed popup is not on screen, so assistive technology must not find its
// list, or the option that is selected in it.
@(test)
test_closed_select_publishes_only_its_trigger :: proc(t: ^testing.T) {
	app := App{choice=1}
	h, status := open(&app, render, width=300, height=300)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	Close :: enum { Choose, Same_Choice, Escape, Collapse }
	for how in Close {
		// By name alone: the list shares it, so a list left behind is ambiguous.
		if !testing.expect_value(t, click(&h, "Food"), Status.Ok) { return }
		testing.expectf(t, popup_semantics(&h) == 6, "%v: an open Select publishes a list, two groups and three options, got %d", how, popup_semantics(&h))
		switch how {
		case .Choose:
			testing.expect_value(t, press_key(&h, .Down), Status.Ok)
			testing.expect_value(t, press_key(&h, .Return), Status.Ok)
			testing.expect_value(t, app.choice, 2)
		case .Same_Choice:
			testing.expect_value(t, press_key(&h, .Return), Status.Ok)
			testing.expect_value(t, app.choice, 2)
		case .Escape:
			testing.expect_value(t, press_key(&h, .Escape), Status.Ok)
		case .Collapse:
			found := find(&h, Query{role=.Combo_Box, match_role=true})
			defer destroy_find_result(&found)
			testing.expect_value(t, step(&h, Input{kind=.Semantic_Action, semantic_id=found.element.semantic_id, semantic_action=.Collapse}), Status.Ok)
		}
		testing.expectf(t, popup_semantics(&h) == 0, "%v: a closed Select left %d popup nodes behind", how, popup_semantics(&h))
	}
}
