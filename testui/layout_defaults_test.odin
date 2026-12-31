package testui

// Issue #349: default layout sizing contract.
//
// A flow container without an explicit main-axis size is flexible: in a Row,
// unsized columns share the inner width left after fixed siblings and gaps.
// Ordinary short labels and buttons stay content-sized, while a long text path
// shrinks so a trailing action remains reachable.

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Layout_Defaults_App :: struct {
	path: string,
	action: string,
	text_scale: f32,
	ellipsis: bool,
	changes: int,
}

layout_defaults_bounds :: proc(
	h: ^Test_Handle($T),
	key: string,
	kind: alicorn.Node_Kind,
) -> alicorn.Rect {
	id, ok := alicorn.node_by_key(h.runtime, alicorn.key_string(key), kind)
	if !ok { return {} }
	info, _ := alicorn.node_info(h.runtime, id)
	return info.bounds
}

layout_defaults_text_lines :: proc(
	h: ^Test_Handle($T),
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
			if app.ellipsis {
				ui.text(ctx, app.path, key="destination", text_style=alicorn.Text_Style{overflow=.Ellipsis})
			} else {
				ui.text(ctx, app.path, key="destination")
			}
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
	expected_path := row.w-8-change.w
	testing.expectf(t, layout_defaults_close(path.w, expected_path, 0.01) && path.w > 0,
		"the path should receive the row inner width minus the gap and action (%.3f), got %.3f", expected_path, path.w)
	testing.expectf(t, layout_defaults_text_lines(&h, "destination") > 1,
		"the long path should wrap inside its remaining width")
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

layout_defaults_scale_initialize :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Layout_Defaults_App)state
	if app.text_scale > 0 {
		rt.root_text_scale = app.text_scale
		rt.root_text_scale_known = true
	}
}

layout_defaults_nested_render :: proc(app: ^Layout_Defaults_App, ctx: ^ui.UI) {
	scope := alicorn.Style_Environment_Scope{}
	if app.text_scale > 0 {
		scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{text_scale=app.text_scale})
	}
	defer if scope.active { alicorn.style_environment_pop(ctx, scope) }
	if ui.panel(ctx, key="export-nested", width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, padding=16, gap=10) {
		ui.text(ctx, "Export settings", key="nested-title")
		if ui.row(ctx, key="nested-destination-row", gap=8, align=.Center) {
			if ui.column(ctx, key="path-column") {
				ui.text(ctx, app.path, key="nested-destination")
				if ui.row(ctx, key="detail-row", gap=6) {
					ui.text(ctx, "Writable", key="detail-status")
					if ui.column(ctx, key="detail-fill") {
						ui.text(ctx, "Available", key="detail-note")
					}
				}
			}
			if ui.button(ctx, app.action, key="nested-change") {
				app.changes += 1
			}
		}
	}
}

@(test)
test_flexible_columns_handle_translations_nested_rows_narrow_windows_and_text_scale :: proc(t: ^testing.T) {
	path := "/Users/example/Documents/Alicorn Exports/2026/December/very/deep/archive/with/a/long/destination/folder name/export-session-final-v17.wav"
	actions := [?]string{"Change", "Change destination", "Zielordner wählen"}
	scales := [?]f32{1.0, 1.5, 2.0}
	widths := [?]int{420, 300}
	for action in actions {
		for scale in scales {
			for width in widths {
				app := Layout_Defaults_App{path=path, action=action, text_scale=scale}
				h, status := open(&app, layout_defaults_nested_render, width=width, height=360,
					initialize=layout_defaults_scale_initialize, check_overflow=false)
				label := fmt.tprintf("action %q at %.0f%% text scale in width %d", action, scale*100, width)
				if !testing.expectf(t, status == .Ok, "%s: %s", label, last_turn_diagnostic(&h)) {
					close(&h)
					continue
				}
				panel := layout_defaults_bounds(&h, "export-nested", .Container)
				row := layout_defaults_bounds(&h, "nested-destination-row", .Container)
				column := layout_defaults_bounds(&h, "path-column", .Container)
				path_bounds := layout_defaults_bounds(&h, "nested-destination", .Text)
				change := layout_defaults_bounds(&h, "nested-change", .Button)
				if change.w+8 >= row.w {
					// Issue #348: the action's own minimum cannot fit the Row; no
					// feasible allocation exists to preserve. Keep it clickable.
					testing.expectf(t, change.w > 0 && change.h > 0,
						"%s: action should keep a readable size even when infeasible, got %v", label, change)
					close(&h)
					continue
				}
				expected_column := row.w-8-change.w
				testing.expectf(t, change.w > 0 && change.h > 0,
					"%s: action should keep a readable size, got %v", label, change)
				testing.expectf(t, change.x >= row.x-0.01 && change.x+change.w <= row.x+row.w+0.01,
					"%s: action %v should stay inside row %v", label, change, row)
				testing.expectf(t, layout_defaults_close(column.w, expected_column, 0.01) && column.w > 0,
					"%s: flexible path column should receive %.2f, got %v", label, expected_column, column)
				testing.expectf(t, path_bounds.w <= column.w+0.01 && path_bounds.h > 0,
					"%s: path text %v should fit inside column %v", label, path_bounds, column)
				detail := layout_defaults_bounds(&h, "detail-row", .Container)
				testing.expectf(t, detail.x+detail.w <= column.x+column.w+0.5,
					"%s: nested detail row %v should stay inside its column %v", label, detail, column)
				testing.expectf(t, panel.x+panel.w <= f32(width)+0.01,
					"%s: panel %v should fit its viewport", label, panel)

				found_action := find(&h, Query{role=.Button, name=action, match_role=true, match_name=true})
				visible_action := expect_visible_text(&h, &found_action.element, action)
				testing.expectf(t, found_action.match == .Unique && visible_action.ok,
					"%s: action label should be visible: %s", label, visible_text_diagnostic(visible_action))
				destroy_find_result(&found_action)
				found_path := find_text(&h, path)
				testing.expectf(t, found_path.match == .Unique && found_path.element.value == path,
					"%s: full path should stay the semantic value", label)
				destroy_find_result(&found_path)
				if testing.expectf(t, click(&h, action) == .Ok, "%s: action should be clickable", label) {
					testing.expectf(t, app.changes == 1, "%s: action should run once, got %d", label, app.changes)
				}
				close(&h)
			}
		}
	}
}

@(test)
test_ellipsized_path_keeps_full_semantic_value :: proc(t: ^testing.T) {
	path := "/Users/example/Documents/Alicorn Exports/2026/December/very/deep/archive/with/a/long/destination/folder name/export-session-final-v17.wav"
	app := Layout_Defaults_App{path=path, ellipsis=true}
	h, status := open(&app, layout_defaults_export_render, width=420, height=260)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)

	row := layout_defaults_bounds(&h, "destination-row", .Container)
	path_bounds := layout_defaults_bounds(&h, "destination", .Text)
	change := layout_defaults_bounds(&h, "change", .Button)
	testing.expectf(t, layout_defaults_close(path_bounds.w, row.w-8-change.w, 0.01),
		"ellipsized path should still get the remaining width: row %v path %v change %v", row, path_bounds, change)
	testing.expectf(t, layout_defaults_text_lines(&h, "destination") == 1,
		"an ellipsized path should stay on one line, got %d", layout_defaults_text_lines(&h, "destination"))
	found := find_text(&h, path)
	defer destroy_find_result(&found)
	testing.expectf(t, found.match == .Unique && found.element.value == path,
		"the full path must remain the semantic text value when visually ellipsized")
	testing.expectf(t, change.x+change.w <= row.x+row.w+0.01, "Change should stay inside the row")
}

Layout_Defaults_Field_App :: struct {
	buffer: ui.Text_Buffer,
	changes: int,
}

layout_defaults_field_render :: proc(app: ^Layout_Defaults_Field_App, ctx: ^ui.UI) {
	if ui.panel(ctx, key="export-field", width=420, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, padding=16, gap=12) {
		if ui.row(ctx, key="field-destination-row", gap=8, align=.Center) {
			ui.text_field(ctx, "Destination", &app.buffer, key="destination-field")
			if ui.button(ctx, "Change", key="field-change") {
				app.changes += 1
			}
		}
	}
}

@(test)
test_text_field_path_shrinks_beside_trailing_action :: proc(t: ^testing.T) {
	path := "/Users/example/Documents/Alicorn Exports/2026/December/very/deep/archive/with/a/long/destination/folder name/export-session-final-v17.wav"
	app := Layout_Defaults_Field_App{}
	var_ok: bool
	app.buffer, var_ok = ui.text_buffer(path)
	if !testing.expect(t, var_ok, "the path buffer should initialize") { return }
	defer ui.text_buffer_destroy(&app.buffer)
	h, status := open(&app, layout_defaults_field_render, width=420, height=240)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)

	row := layout_defaults_bounds(&h, "field-destination-row", .Container)
	field := layout_defaults_bounds(&h, "destination-field", .Text_Field)
	change := layout_defaults_bounds(&h, "field-change", .Button)
	second_field, found_field := alicorn.node_by_key(h.runtime, alicorn.key_string("destination-field"), .Text_Field)
	testing.expect(t, found_field && field.w > 0, "the destination field should have a readable width")
	testing.expectf(t, change.x >= row.x-0.01 && change.x+change.w <= row.x+row.w+0.01,
		"Change %v should stay inside row %v beside a long path", change, row)
	testing.expectf(t, field.x+field.w <= change.x+0.01,
		"the path field %v should stop before Change %v", field, change)
	testing.expectf(t, field.w >= 80,
		"at this width the path field should keep a usable share, got %.2f", field.w)
	value_semantic := find(&h, Query{role=.Text_Field, key=alicorn.key_string("destination-field"), match_role=true, match_key=true})
	defer destroy_find_result(&value_semantic)
	testing.expectf(t, value_semantic.match == .Unique && value_semantic.element.value == path,
		"the text field semantic value should remain the full path")
	testing.expectf(t, second_field != 0, "the text field node should be retained")
	visible_change := testui_visible_button_label(&h, "Change")
	testing.expect(t, visible_change, "the Change action label should remain visible")
	if testing.expect(t, click(&h, "Change") == .Ok, "Change should be clickable beside the long field") {
		testing.expectf(t, app.changes == 1, "clicking Change should run once, got %d", app.changes)
	}
}

testui_visible_button_label :: proc(h: ^Test_Handle(Layout_Defaults_Field_App), label: string) -> bool {
	found := find(h, Query{role=.Button, name=label, match_role=true, match_name=true})
	defer destroy_find_result(&found)
	if found.match != .Unique { return false }
	report := expect_visible_text(h, &found.element, label)
	return report.ok
}

layout_defaults_migration_render :: proc(app: ^Layout_Defaults_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="fixed-pair", width=300, gap=10) {
		if ui.column(ctx, key="fixed-left", width=80, height=-1) { ui.text(ctx, "Fixed", key="fixed-left-text") }
		if ui.column(ctx, key="fixed-right", width=80, height=-1) { ui.text(ctx, "Fixed too", key="fixed-right-text") }
	}
	if ui.row(ctx, key="fit-pair", width=300, gap=10) {
		if ui.column(ctx, key="fit-left", width=alicorn.LAYOUT_SIZE_FIT_CONTENT) { ui.text(ctx, "Short", key="fit-left-text") }
		if ui.column(ctx, key="fit-right", width=alicorn.LAYOUT_SIZE_FIT_CONTENT) { ui.text(ctx, "A longer content label", key="fit-right-text") }
	}
}

@(test)
test_explicit_width_and_fit_content_opt_out_of_equal_share :: proc(t: ^testing.T) {
	app := Layout_Defaults_App{}
	h, status := open(&app, layout_defaults_migration_render, width=320, height=240)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)

	fixed_left := layout_defaults_bounds(&h, "fixed-left", .Container)
	fixed_right := layout_defaults_bounds(&h, "fixed-right", .Container)
	testing.expectf(t, fixed_left.w == 80 && fixed_right.w == 80,
		"explicit width=80 columns should keep 80 each, got %.2f/%.2f", fixed_left.w, fixed_right.w)

	fit_left := layout_defaults_bounds(&h, "fit-left", .Container)
	fit_right := layout_defaults_bounds(&h, "fit-right", .Container)
	fit_left_text := layout_defaults_bounds(&h, "fit-left-text", .Text)
	fit_right_text := layout_defaults_bounds(&h, "fit-right-text", .Text)
	testing.expectf(t, layout_defaults_close(fit_left.w, fit_left_text.w, 0.01) &&
		layout_defaults_close(fit_right.w, fit_right_text.w, 0.01),
		"fit-content columns should hug their content: left %.2f/%.2f right %.2f/%.2f",
		fit_left.w, fit_left_text.w, fit_right.w, fit_right_text.w)
	testing.expectf(t, fit_left.w < fit_right.w && fit_left.w > 0,
		"unequal fit-content content should produce unequal widths: %.2f vs %.2f", fit_left.w, fit_right.w)
}
