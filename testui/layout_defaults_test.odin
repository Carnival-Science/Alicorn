package testui

// Issue #349: default layout sizing contract.
//
// A flow container without an explicit main-axis size is flexible: in a Row,
// unsized columns share the inner width left after fixed siblings and gaps.
// Ordinary short labels and buttons stay content-sized, while a long text path
// shrinks so a trailing action remains reachable.

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Layout_Defaults_App :: struct {
	path: string,
	changes: int,
}

layout_defaults_bounds :: proc(
	h: ^Test_Handle(Layout_Defaults_App),
	key: string,
	kind: alicorn.Node_Kind,
) -> alicorn.Rect {
	id, ok := alicorn.node_by_key(h.runtime, alicorn.key_string(key), kind)
	if !ok { return {} }
	info, _ := alicorn.node_info(h.runtime, id)
	return info.bounds
}

layout_defaults_text_lines :: proc(
	h: ^Test_Handle(Layout_Defaults_App),
	key: string,
) -> int {
	id, ok := alicorn.node_by_key(h.runtime, alicorn.key_string(key), .Text)
	if !ok { return 0 }
	return alicorn.text_node_line_count(h.runtime, id)
}

layout_defaults_close :: proc(actual, expected, tolerance: f32) -> bool {
	delta := actual-expected
	if delta < 0 { delta = -delta }
	return delta <= tolerance
}

layout_defaults_columns_render :: proc(app: ^Layout_Defaults_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="pair", width=300, height=160, gap=10) {
		if ui.column(ctx, key="left", height=-1) {
			ui.text(ctx, "Short left", key="left-text")
		}
		if ui.column(ctx, key="right", height=-1) {
			ui.text(ctx, "Right column with a much longer line of text that must wrap inside its share.", key="right-text")
		}
	}
}

@(test)
test_unsized_flexible_columns_share_row_inner_width :: proc(t: ^testing.T) {
	app := Layout_Defaults_App{}
	h, status := open(&app, layout_defaults_columns_render, width=320, height=240)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)

	row := layout_defaults_bounds(&h, "pair", .Container)
	left := layout_defaults_bounds(&h, "left", .Container)
	right := layout_defaults_bounds(&h, "right", .Container)
	testing.expectf(t, layout_defaults_close(row.w, 300, 0.01), "row width should be 300, got %.3f", row.w)
	testing.expectf(t, layout_defaults_close(left.w, 145, 0.01) && layout_defaults_close(right.w, 145, 0.01),
		"two unsized columns in a 300 row with a 10 gap should each receive 145, got left %.3f (x %.3f), right %.3f (x %.3f)",
		left.w, left.x, right.w, right.x)
	testing.expectf(t, layout_defaults_close(left.x-row.x, 0, 0.01) && layout_defaults_close(right.x-row.x, 155, 0.01),
		"columns should be placed start and after the gap: left x %.3f, right x %.3f, row x %.3f", left.x, right.x, row.x)
	testing.expectf(t, layout_defaults_text_lines(&h, "right-text") > 1,
		"the long right text should wrap inside its shared width")
}

layout_defaults_bounds_render :: proc(app: ^Layout_Defaults_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="mixed", width=300, gap=10) {
		_ = ui.box(ctx, key="fixed", width=60, height=40)
		if ui.column(ctx, key="first", height=-1) { ui.text(ctx, "A", key="first-text") }
		if ui.column(ctx, key="second", height=-1) { ui.text(ctx, "B", key="second-text") }
	}
	if ui.row(ctx, key="weighted", width=300) {
		if ui.column(ctx, key="heavy", height=-1, grow=2) { ui.text(ctx, "Heavy", key="heavy-text") }
		if ui.column(ctx, key="light", height=-1) { ui.text(ctx, "Light", key="light-text") }
	}
	if ui.row(ctx, key="bounded", width=300) {
		if ui.layout(ctx, ui.layout_style(.Column, height=-1, max_width=40), key="capped") { ui.text(ctx, "Cap", key="capped-text") }
		if ui.column(ctx, key="rest", height=-1) { ui.text(ctx, "Rest", key="rest-text") }
	}
}

@(test)
test_unsized_flexible_columns_obey_fixed_weights_and_bounds :: proc(t: ^testing.T) {
	app := Layout_Defaults_App{}
	h, status := open(&app, layout_defaults_bounds_render, width=320, height=360)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)

	fixed := layout_defaults_bounds(&h, "fixed", .Container)
	first := layout_defaults_bounds(&h, "first", .Container)
	second := layout_defaults_bounds(&h, "second", .Container)
	testing.expectf(t, fixed.w == 60, "explicit box width should stay 60, got %.3f", fixed.w)
	testing.expectf(t, layout_defaults_close(first.w, 110, 0.01) && layout_defaults_close(second.w, 110, 0.01),
		"300 minus fixed 60 and two gaps 20 leaves 220 to split as 110/110, got %.3f/%.3f", first.w, second.w)

	heavy := layout_defaults_bounds(&h, "heavy", .Container)
	light := layout_defaults_bounds(&h, "light", .Container)
	testing.expectf(t, layout_defaults_close(heavy.w, 200, 0.01) && layout_defaults_close(light.w, 100, 0.01),
		"grow=2 should override the default equal share to 200/100, got %.3f/%.3f", heavy.w, light.w)

	capped := layout_defaults_bounds(&h, "capped", .Container)
	rest := layout_defaults_bounds(&h, "rest", .Container)
	testing.expectf(t, layout_defaults_close(capped.w, 40, 0.01) && layout_defaults_close(rest.w, 260, 0.01),
		"max_width=40 should clamp one column and redistribute 260 to its sibling, got %.3f/%.3f", capped.w, rest.w)
}

layout_defaults_export_render :: proc(app: ^Layout_Defaults_App, ctx: ^ui.UI) {
	if ui.panel(ctx, key="export", width=420, height=260, padding=16, gap=12) {
		ui.text(ctx, "Export settings", key="title")
		if ui.row(ctx, key="destination-row", gap=8, align=.Center) {
			ui.text(ctx, app.path, key="destination")
			if ui.button(ctx, "Change", key="change") {
				app.changes += 1
			}
		}
	}
}

@(test)
test_trailing_action_stays_reachable_beside_long_path :: proc(t: ^testing.T) {
	app := Layout_Defaults_App{path="/Users/example/Documents/Alicorn Exports/2026/December/very/deep/archive/with/a/long/destination/folder name/export-session-final-v17.wav"}
	h, status := open(&app, layout_defaults_export_render, width=420, height=260)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)

	export := layout_defaults_bounds(&h, "export", .Container)
	row := layout_defaults_bounds(&h, "destination-row", .Container)
	path := layout_defaults_bounds(&h, "destination", .Text)
	change := layout_defaults_bounds(&h, "change", .Button)
	expected_inner := export.w-2*16
	expected_action := change.w
	testing.expectf(t, layout_defaults_close(row.w, expected_inner, 0.01),
		"destination row should fill the panel inner width %.3f, got %.3f", expected_inner, row.w)
	testing.expectf(t, change.x+change.w <= row.x+row.w+0.01,
		"Change should stay inside the row: button %.3f..%.3f, row %.3f..%.3f",
		change.x, change.x+change.w, row.x, row.x+row.w)
	testing.expectf(t, path.x+path.w <= change.x+0.01,
		"the long path should stop before Change: path ends %.3f, Change starts %.3f", path.x+path.w, change.x)
	testing.expectf(t, path.w > 0 && path.w < 200,
		"the path should receive the remaining width and wrap/ellipsize, got %.3f", path.w)
	testing.expectf(t, layout_defaults_close(change.w, expected_action, 0.01) && change.w > 20,
		"the Change action should keep a readable content-sized width, got %.3f", change.w)

	found_path := find_text(&h, app.path)
	defer destroy_find_result(&found_path)
	testing.expectf(t, found_path.match == .Unique && found_path.element.value == app.path,
		"the full path should remain the semantic value even when visually wrapped or ellipsized")

	if testing.expect(t, click(&h, "Change") == .Ok, "the trailing Change action should be clickable") {
		testing.expectf(t, app.changes == 1, "clicking Change should run its callback, got %d", app.changes)
	}
}
