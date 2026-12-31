package testui

// Issue #348: settled-layout overflow diagnostics, driven through TestUI.
//
// The Export fixture keeps an impossible explicit minimum so the allocator
// genuinely preserves an overflow. These tests assert the source-located
// finding, the diagnostic's exemptions, dedupe/resize behavior and text scale.

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

overflow_fixture_find :: proc(
	report: ^alicorn.Layout_Overflow_Report,
	child_key: string,
) -> (finding: alicorn.Layout_Overflow_Finding, found: bool) {
	for item in report.findings {
		if item.child_key == child_key { return item, true }
	}
	return {}, false
}

@(test)
test_export_overflow_fixture_reports_source_located_finding :: proc(t: ^testing.T) {
	app := Overflow_Fixture_App{
		path=OVERFLOW_EXPORT_PATH,
		action=OVERFLOW_EXPORT_ACTION,
		path_min_width=OVERFLOW_EXPORT_PATH_MIN_WIDTH,
	}
	h, status := open(&app, overflow_fixture_render, width=420, height=260)
	if !testing.expect(t, status == .Layout_Overflow, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	testing.expectf(t, strings.contains(overflow_text(&h), "Alicorn: layout overflow (1)"),
		"the turn should expose the formatted overflow report: %s", overflow_text(&h))

	report := layout_overflow_report(&h)
	defer alicorn.layout_overflow_report_destroy(&report)
	if !testing.expect_value(t, len(report.findings), 1) {
		testing.expectf(t, false, "report:\n%s", layout_overflow_text(&h, context.temp_allocator))
		return
	}
	finding := report.findings[0]
	testing.expectf(t, finding.child_key == "destination", "child key should name the path, got %q", finding.child_key)
	testing.expectf(t, finding.parent_key == "destination-row", "parent key should name the row, got %q", finding.parent_key)
	testing.expectf(t, strings.contains(finding.child_path, "destination"), "child path: %s", finding.child_path)
	testing.expectf(t, strings.contains(finding.parent_path, "destination-row"), "parent path: %s", finding.parent_path)
	testing.expectf(t, finding.axis == .Horizontal, "path min_width overflows horizontally, got %v", finding.axis)
	testing.expectf(t, strings.contains(finding.file, "overflow_fixture_test.odin"),
		"source location should name the fixture file, got %q:%d", finding.file, finding.line)
	testing.expectf(t, finding.line > 0 && finding.component == "text",
		"source location should point at the ui.text call, got %s:%d component %q", finding.file, finding.line, finding.component)
	testing.expectf(t, finding.available > 300 && finding.required > finding.available+40,
		"available %.2f should be less than required %.2f by the impossible minimum",
		finding.available, finding.required)
	testing.expectf(t, strings.contains(finding.suggestion, "min_width") && strings.contains(finding.suggestion, "<="),
		"suggestion should say how far to lower min_width: %q", finding.suggestion)

	text := layout_overflow_text(&h)
	defer delete(text)
	for part in ([]string{
		"Alicorn: layout overflow (1)",
		"destination-row/destination",
		"overflow_fixture_test.odin",
		"horizontal",
		"min_width",
		"destination-row",
	}) {
		testing.expectf(t, strings.contains(text, part), "report text should contain %q:\n%s", part, text)
	}

	// A second settled description at the same viewport dedupes the same
	// child-and-axis failure instead of appending another finding.
	before := alicorn.layout_overflow_stats(h.runtime)
	testing.expect_value(t, refresh(&h), Status.Layout_Overflow)
	report_again := layout_overflow_report(&h)
	defer alicorn.layout_overflow_report_destroy(&report_again)
	testing.expect_value(t, len(report_again.findings), 1)
	after := alicorn.layout_overflow_stats(h.runtime)
	testing.expectf(t, after.reports_new == before.reports_new,
		"a repeated settle must not report a new failure: %d -> %d", before.reports_new, after.reports_new)
	testing.expectf(t, after.duplicates > before.duplicates,
		"the repeated failure should be recorded as a suppressed duplicate")
}

Overflow_Responsive_App :: struct {
	path:           string,
	path_min_width: f32,
	scale:          f32,
}

overflow_responsive_render :: proc(app: ^Overflow_Responsive_App, ctx: ^ui.UI) {
	scope := alicorn.Style_Environment_Scope{}
	if app.scale > 0 {
		scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{text_scale=app.scale})
	}
	defer if scope.active { alicorn.style_environment_pop(ctx, scope) }
	if ui.panel(ctx, key="export", width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, padding=16, gap=12) {
		ui.text(ctx, "Export settings", key="title")
		if ui.row(ctx, key="destination-row", gap=8, align=.Center) {
			ui.text(ctx, app.path, key="destination",
				style=alicorn.layout_style(min_width=app.path_min_width, compress_weight=1))
			if ui.button(ctx, "Change", key="change") {}
		}
	}
}

@(test)
test_overflow_reports_clear_after_resize_and_reappear_when_still_failing :: proc(t: ^testing.T) {
	app := Overflow_Responsive_App{path=OVERFLOW_EXPORT_PATH, path_min_width=OVERFLOW_EXPORT_PATH_MIN_WIDTH}
	h, status := open(&app, overflow_responsive_render, width=420, height=260, check_overflow=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	testing.expectf(t, layout_overflow_count(&h) == 1, "narrow layout should report one finding:\n%s", layout_overflow_text(&h, context.temp_allocator))

	// Widen: 500 - 32 padding - 8 gap leaves 460 for path+button; the 360 path
	// minimum fits, so the cleared report stays quiet.
	testing.expect_value(t, resize(&h, 500, 260), Status.Ok)
	testing.expectf(t, layout_overflow_count(&h) == 0, "resize should clear the report:\n%s", layout_overflow_text(&h, context.temp_allocator))
	testing.expectf(t, len(layout_overflow_text(&h, context.temp_allocator)) == 0, "a quiet layout formats an empty report")

	// Narrow again: the viewport change clears once more and the next settle
	// reports the failure again because the minimum is still impossible.
	testing.expect_value(t, resize(&h, 420, 260), Status.Ok)
	testing.expectf(t, layout_overflow_count(&h) == 1, "the still-failing layout should report again after resize:\n%s", layout_overflow_text(&h, context.temp_allocator))
}

overflow_nested_render :: proc(app: ^Overflow_Fixture_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="outer", width=300, height=200) {
		if ui.column(ctx, key="inner", width=200, height=80) {
			ui.text(ctx, app.path, key="nested-leaf",
				style=alicorn.layout_style(min_width=260, compress_weight=1))
		}
	}
}

@(test)
test_overflow_reports_nested_constraints_on_the_constraining_parent :: proc(t: ^testing.T) {
	app := Overflow_Fixture_App{path=OVERFLOW_EXPORT_PATH}
	h, status := open(&app, overflow_nested_render, width=360, height=240, check_stale=false, check_overflow=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	report := layout_overflow_report(&h)
	defer alicorn.layout_overflow_report_destroy(&report)
	finding, found := overflow_fixture_find(&report, "nested-leaf")
	if !testing.expect(t, found && len(report.findings) == 1) {
		testing.expectf(t, false, "expected only the nested leaf finding:\n%s", layout_overflow_text(&h, context.temp_allocator))
		return
	}
	testing.expectf(t, finding.parent_key == "inner", "the constraining parent should be inner, got %q", finding.parent_key)
	testing.expectf(t, finding.axis == .Horizontal, "expected horizontal, got %v", finding.axis)
	testing.expectf(t, finding.required-finding.available > 59 && finding.required-finding.available < 61,
		"overflow should be about 60: available %.2f required %.2f", finding.available, finding.required)
}

overflow_axes_render :: proc(app: ^Overflow_Fixture_App, ctx: ^ui.UI) {
	if ui.column(ctx, key="tall-column", width=200, height=80) {
		ui.box(ctx, key="too-tall", width=40, height=120)
	}
	if ui.column(ctx, key="narrow-column", width=200, height=80) {
		ui.box(ctx, key="too-wide", width=260, height=20)
	}
	if ui.row(ctx, key="short-row", width=200, height=40) {
		ui.box(ctx, key="too-short-child", width=40, height=90)
	}
}

@(test)
test_overflow_reports_both_axes :: proc(t: ^testing.T) {
	app := Overflow_Fixture_App{}
	h, status := open(&app, overflow_axes_render, width=320, height=260, check_stale=false, check_overflow=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	report := layout_overflow_report(&h)
	defer alicorn.layout_overflow_report_destroy(&report)
	tall, found_tall := overflow_fixture_find(&report, "too-tall")
	wide, found_wide := overflow_fixture_find(&report, "too-wide")
	short, found_short := overflow_fixture_find(&report, "too-short-child")
	testing.expectf(t, found_tall && tall.parent_key == "tall-column" && tall.axis == .Vertical,
		"column main-axis overflow should be a vertical finding: %v", tall)
	testing.expectf(t, found_wide && wide.parent_key == "narrow-column" && wide.axis == .Horizontal,
		"column cross-axis overflow should be a horizontal finding: %v", wide)
	testing.expectf(t, found_short && short.parent_key == "short-row" && short.axis == .Vertical,
		"row cross-axis overflow should be a vertical finding: %v", short)
}

overflow_exempt_render :: proc(app: ^Overflow_Fixture_App, ctx: ^ui.UI) {
	// Scrolling clips by design.
	if ui.column(ctx, key="scroll-column", width=180, height=80, overflow=.Scroll_Y) {
		ui.box(ctx, key="scroll-child", width=40, height=300)
		ui.box(ctx, key="scroll-wide-child", width=400, height=20)
	}
	// Explicit clipping is an intent marker.
	if ui.panel(ctx, key="clip-panel", width=180, height=80, clip=true, padding=0) {
		ui.box(ctx, key="clipped-child", width=400, height=20)
	}
	// Single-line ellipsis/clip text leaves opt out of content overflow reports.
	if ui.row(ctx, key="ellipsis-row", width=180, height=60) {
		ui.text(ctx, app.path, key="ellipsis-leaf",
			style=alicorn.layout_style(width=260),
			text_style=alicorn.Text_Style{overflow=.Ellipsis})
	}
	if ui.row(ctx, key="clip-text-row", width=180, height=60) {
		ui.text(ctx, app.path, key="clip-leaf",
			style=alicorn.layout_style(width=260),
			text_style=alicorn.Text_Style{overflow=.Clip})
	}
}

@(test)
test_overflow_intentional_scroll_clip_and_ellipsis_stay_quiet :: proc(t: ^testing.T) {
	app := Overflow_Fixture_App{path=OVERFLOW_EXPORT_PATH}
	h, status := open(&app, overflow_exempt_render, width=420, height=360, check_stale=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	testing.expectf(t, layout_overflow_count(&h) == 0, "intentional overflow must stay quiet:\n%s", layout_overflow_text(&h, context.temp_allocator))
}

overflow_motion_render :: proc(app: ^Overflow_Fixture_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="motion-row", width=100, height=60) {
		child := ui.box(ctx, key="motion-child", width=200, height=20)
		_ = ui.motion_presence(ctx, child)
	}
}

@(test)
test_overflow_transient_motion_is_quiet :: proc(t: ^testing.T) {
	app := Overflow_Fixture_App{}
	h, status := open(&app, overflow_motion_render, width=240, height=160, check_stale=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	testing.expectf(t, layout_overflow_count(&h) == 0, "transient motion must stay quiet:\n%s",
		layout_overflow_text(&h, context.temp_allocator))
}

Large_Overflow_Scene_App :: struct {
	rows: int,
}

large_overflow_scene_render :: proc(app: ^Large_Overflow_Scene_App, ctx: ^ui.UI) {
	if ui.column(ctx, key="list", height=-1, grow=1, overflow=.Scroll_Y, padding=8, gap=4) {
		for index in 0..<app.rows {
			if ui.row(ctx, key=u64(index), height=24, gap=4) {
				ui.box(ctx, key="a", width=24, height=16)
				ui.text(ctx, "row label", key="b")
				ui.box(ctx, key="c", width=24, height=16)
			}
		}
	}
}

@(test)
test_overflow_audit_counts_large_valid_testui_scene_and_stays_quiet :: proc(t: ^testing.T) {
	app := Large_Overflow_Scene_App{rows=200}
	h, status := open(&app, large_overflow_scene_render, width=640, height=480, check_stale=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	testing.expectf(t, layout_overflow_count(&h) == 0,
		"a large valid scene must stay quiet:\n%s", layout_overflow_text(&h, context.temp_allocator))
	stats := alicorn.layout_overflow_stats(h.runtime)
	testing.expectf(t, stats.enabled && stats.nodes_audited >= u64(5*app.rows) && stats.total_audit_ns >= stats.last_audit_ns,
		"the audit should visit the large settled scene and time itself: %v", stats)
}

overflow_rounding_render :: proc(app: ^Overflow_Fixture_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="rounding-row", width=300, height=60) {
		ui.box(ctx, key="half-unit-box", width=300.5, height=20)
	}
	if ui.row(ctx, key="real-overflow-row", width=300, height=60) {
		ui.box(ctx, key="one-unit-box", width=301, height=20)
	}
}

@(test)
test_overflow_ignores_half_unit_rounding_but_reports_real_excess :: proc(t: ^testing.T) {
	app := Overflow_Fixture_App{}
	h, status := open(&app, overflow_rounding_render, width=320, height=240, check_stale=false, check_overflow=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	report := layout_overflow_report(&h)
	defer alicorn.layout_overflow_report_destroy(&report)
	_, half_found := overflow_fixture_find(&report, "half-unit-box")
	real, real_found := overflow_fixture_find(&report, "one-unit-box")
	testing.expectf(t, !half_found, "a 0.5-unit rounding overflow must not report:\n%s", layout_overflow_text(&h, context.temp_allocator))
	testing.expectf(t, real_found && real.axis == .Horizontal && real.required-real.available > 0.5,
		"a one-unit overflow should report: %v", real)
	testing.expect_value(t, len(report.findings), 1)
}

@(test)
test_overflow_text_scale_changes_extents_and_stays_quiet_when_valid :: proc(t: ^testing.T) {
	scales := [?]f32{1.0, 1.5, 2.0}
	for scale in scales {
		valid := Overflow_Responsive_App{
			path=OVERFLOW_EXPORT_PATH,
			path_min_width=0,
			scale=scale,
		}
		valid_handle, status := open(&valid, overflow_responsive_render, width=420, height=560, check_stale=false)
		if !testing.expectf(t, status == .Ok, "scale %.1f: %s", scale, last_turn_diagnostic(&valid_handle)) {
			close(&valid_handle)
			continue
		}
		testing.expectf(t, layout_overflow_count(&valid_handle) == 0,
			"valid export at %.0f%% text scale must be quiet:\n%s", scale*100, layout_overflow_text(&valid_handle, context.temp_allocator))
		close(&valid_handle)

		overflowing := Overflow_Responsive_App{
			path=OVERFLOW_EXPORT_PATH,
			path_min_width=OVERFLOW_EXPORT_PATH_MIN_WIDTH,
			scale=scale,
		}
		handle, open_status := open(&overflowing, overflow_responsive_render, width=420, height=560, check_stale=false, check_overflow=false)
		if !testing.expectf(t, open_status == .Ok, "scale %.1f: %s", scale, last_turn_diagnostic(&handle)) {
			close(&handle)
			continue
		}
		report := layout_overflow_report(&handle)
		finding, found := overflow_fixture_find(&report, "destination")
		testing.expectf(t, found && len(report.findings) == 1,
			"overflowing export at %.0f%% should report one path finding:\n%s", scale*100, layout_overflow_text(&handle, context.temp_allocator))
		if found {
			testing.expectf(t, finding.required > finding.available+0.5,
				"scale %.1f: available %.2f required %.2f", scale, finding.available, finding.required)
		}
		alicorn.layout_overflow_report_destroy(&report)
		close(&handle)
	}
}

@(test)
test_overflow_audit_is_enabled_with_counters_in_test_builds :: proc(t: ^testing.T) {
	testing.expect(t, alicorn.layout_overflow_diagnostics_enabled(), "test builds must enable the settled-layout audit")
	app := Overflow_Fixture_App{
		path=OVERFLOW_EXPORT_PATH,
		action=OVERFLOW_EXPORT_ACTION,
		path_min_width=OVERFLOW_EXPORT_PATH_MIN_WIDTH,
	}
	h, status := open(&app, overflow_fixture_render, width=420, height=260, check_stale=false, check_overflow=false)
	if !testing.expect(t, status == .Ok, last_turn_diagnostic(&h)) { return }
	defer close(&h)
	stats := alicorn.layout_overflow_stats(h.runtime)
	testing.expectf(t, stats.enabled && stats.audit_passes > 0 && stats.nodes_audited > 0,
		"the audit should count passes and visited nodes: %v", stats)
	testing.expectf(t, stats.reports_new >= 1 && stats.findings >= 1, "stats: %v", stats)
	testing.expectf(t, stats.total_audit_ns >= stats.last_audit_ns, "timing: %v", stats)
}
