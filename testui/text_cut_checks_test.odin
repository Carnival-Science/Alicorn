package testui

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Cut_App :: struct {
	button_width: f32,
}

CUT_APP_ACTIONS :: "cut-actions"
CUT_APP_PARAGRAPH :: "A paragraph that is much too long for one line, so it has to wrap onto several. "

cut_app_render :: proc(app: ^Cut_App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=8, gap=8) {
		if ui.layout(ctx, ui.layout_style(.Row), key=CUT_APP_ACTIONS, label="actions") {
			_ = ui.button(ctx, "Open Beside", width=app.button_width)
		}
		ui.text(ctx, CUT_APP_PARAGRAPH)
	}
}

@(test)
test_fitting_label_and_wrapped_text_are_not_cut :: proc(t: ^testing.T) {
	app := Cut_App{button_width=140}
	h, status := open(&app, cut_app_render, width=240, height=400)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }

	report := expect_no_cut_text(&h)
	testing.expect(t, report.ok, cut_text_diagnostic(&h, report))

	paragraph := find_text(&h, CUT_APP_PARAGRAPH)
	defer destroy_find_result(&paragraph)
	view, found := alicorn.node_presentation(h.runtime, paragraph.element.visual_node)
	if !testing.expect(t, found) { return }
	testing.expect(t, view.text_run.height > view.text_run.size*2, "the paragraph should wrap")
	testing.expect_value(t, view.text_cut, alicorn.Text_Cuts{})
}

@(test)
test_ellipsized_button_label_is_cut_although_its_bounds_are_right :: proc(t: ^testing.T) {
	app := Cut_App{button_width=60}
	h, status := open(&app, cut_app_render, width=240, height=400)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }

	button := find(&h, Query{role=.Button, name="Open Beside", match_role=true, match_name=true})
	defer destroy_find_result(&button)
	if !testing.expect_value(t, button.match, Find_Match.Unique) { return }
	testing.expect_value(t, button.element.bounds.w, 60)
	contained := expect_no_overflow(&h, &button.element)
	testing.expect(t, contained.ok, "a bounds check cannot see the truncation")

	report := expect_no_cut_text(&h)
	testing.expect(t, !report.ok)
	testing.expect_value(t, report.failure, Cut_Text_Failure.Cut_Text)
	testing.expect_value(t, report.count, 1)
	testing.expect_value(t, report.node, button.element.visual_node)
	testing.expect_value(t, report.text, "Open Beside")
	testing.expect(t, .Ellipsized in report.cut)
	testing.expect(t, strings.contains(cut_text_diagnostic(&h, report), "\"Open Beside\""))

	// within limits the check to a subtree, and except accepts intended truncation.
	actions, actions_found := alicorn.node_by_key(h.runtime, CUT_APP_ACTIONS, .Container)
	if !testing.expect(t, actions_found) { return }
	testing.expect_value(t, expect_no_cut_text(&h, within=actions).count, 1)
	testing.expect(t, expect_no_cut_text(&h, except={actions}).ok)
	testing.expect_value(t, expect_no_cut_text(&h, within=alicorn.Node_ID(1)).failure, Cut_Text_Failure.Missing_Node)

	// Widening the button clears it.
	app.button_width = 140
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect(t, expect_no_cut_text(&h).ok)
}

Cut_Box_App :: struct {}

cut_box_app_render :: proc(_app: ^Cut_Box_App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=8, gap=8, align=.Start) {
		ui.text(ctx, "Clipped rather than ellipsized", style=ui.layout_style(.Row, width=40, height=24),
			text_style=ui.Text_Style{overflow=.Clip})
		ui.text(ctx, "one two three four five six seven eight", style=ui.layout_style(.Row, width=80, height=20))
		// Line spacing is a little taller than these boxes. Only the label with
		// descenders loses ink in the short one.
		_ = ui.button(ctx, "Save", height=22)
		_ = ui.button(ctx, "Apply", height=22)
		_ = ui.button(ctx, "Reply", height=28)
	}
}

@(test)
test_cut_text_reports_the_clipped_axis :: proc(t: ^testing.T) {
	app: Cut_Box_App
	h, status := open(&app, cut_box_app_render, width=320, height=240)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }

	Case :: struct {
		role: alicorn.Semantic_Role,
		text: string,
		cut: alicorn.Text_Cuts,
	}
	cases := [?]Case{
		{.Static_Text, "Clipped rather than ellipsized", {.Width}},
		{.Static_Text, "one two three four five six seven eight", {.Height}},
		{.Button, "Save", {}},
		{.Button, "Apply", {.Height}},
		{.Button, "Reply", {}},
	}
	for expected in cases {
		found := find(&h, Query{role=expected.role, value=expected.text, match_role=true, match_value=true}) if expected.role == .Static_Text else
			find(&h, Query{role=expected.role, name=expected.text, match_role=true, match_name=true})
		defer destroy_find_result(&found)
		if !testing.expectf(t, found.match == .Unique, "%q should be published once", expected.text) { continue }
		view, _ := alicorn.node_presentation(h.runtime, found.element.visual_node)
		testing.expectf(t, view.text_cut == expected.cut, "%q: expected %v, got %v", expected.text, expected.cut, view.text_cut)
	}
}
