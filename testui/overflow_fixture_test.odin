package testui

// Issue #348: Export settings overflow fixture.
//
// The review's 420-unit Export settings form puts a long destination path beside
// a Change button. Issue #349 makes that common case fit: the path yields to
// the trailing action and wraps. This fixture keeps the genuinely infeasible
// case by giving the path an explicit minimum wider than the space left after
// padding, the row gap and the action. The allocator must preserve the hard
// minimum and expose the overflow; the overflow diagnostics test drives the
// same fixture and expects one finding naming the path leaf and its source.

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

OVERFLOW_EXPORT_PATH :: "/Users/example/Documents/Alicorn Exports/2026/December/very/deep/archive/with/a/long/destination/folder name/export-session-final-v17.wav"
OVERFLOW_EXPORT_PATH_MIN_WIDTH :: f32(360)
OVERFLOW_EXPORT_ACTION :: "Change"

Overflow_Fixture_App :: struct {
	path:           string,
	action:         string,
	path_min_width: f32,
	ellipsis:       bool,
	changes:        int,
}

overflow_fixture_render :: proc(app: ^Overflow_Fixture_App, ctx: ^ui.UI) {
	if ui.panel(ctx, key="export", width=420, height=260, padding=16, gap=12) {
		ui.text(ctx, "Export settings", key="title")
		if ui.row(ctx, key="destination-row", gap=8, align=.Center) {
			text_style := alicorn.Text_Style{overflow=.Ellipsis} if app.ellipsis else alicorn.DEFAULT_TEXT_STYLE
			ui.text(ctx, app.path, key="destination",
				style=alicorn.layout_style(min_width=app.path_min_width, compress_weight=1),
				text_style=text_style)
			if ui.button(ctx, app.action, key="change") {
				app.changes += 1
			}
		}
	}
}

overflow_fixture_bounds :: proc(
	h: ^Test_Handle($T),
	key: string,
	kind: alicorn.Node_Kind,
) -> alicorn.Rect {
	id, ok := alicorn.node_by_key(h.runtime, alicorn.key_string(key), kind)
	if !ok { return {} }
	info, _ := alicorn.node_info(h.runtime, id)
	return info.bounds
}

@(test)
test_export_settings_fixture_overflows_with_impossible_minimum :: proc(t: ^testing.T) {
	app := Overflow_Fixture_App{
		path=OVERFLOW_EXPORT_PATH,
		action=OVERFLOW_EXPORT_ACTION,
		path_min_width=OVERFLOW_EXPORT_PATH_MIN_WIDTH,
	}
	h, status := open(&app, overflow_fixture_render, width=420, height=260, check_overflow=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)

	row := overflow_fixture_bounds(&h, "destination-row", .Container)
	path := overflow_fixture_bounds(&h, "destination", .Text)
	change := overflow_fixture_bounds(&h, "change", .Button)
	testing.expectf(t, row.w > 0 && row.w < 420,
		"the row should be inset by the panel padding, got %v", row)
	testing.expectf(t, path.w == OVERFLOW_EXPORT_PATH_MIN_WIDTH,
		"the hard path minimum must be preserved, got path %v", path)
	required := path.w+8+change.w
	available := row.w-8
	testing.expectf(t, required > available+1,
		"the fixture must genuinely require more than the row gives: required %.2f available %.2f (path %v change %v row %v)",
		required, available, path, change, row)
	testing.expectf(t, change.x >= path.x+path.w && change.x+change.w > row.x+row.w+1,
		"the trailing action must sit beyond the row edge when the path minimum is impossible: path %v change %v row %v",
		path, change, row)
}
