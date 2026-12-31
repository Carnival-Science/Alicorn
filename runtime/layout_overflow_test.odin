#+build !js
package alicorn

import "core:testing"

layout_overflow_test_describe :: proc(rt: ^Runtime) {
	invalidate_root(rt, "layout overflow diagnostic fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("overflow-root"), style=layout_style(.Row, width=100, height=40))
	container_begin(&ui, .Container, key=key_string("overflow-wide"), style=layout_style(.Column, width=200, height=20))
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
}

@(test)
test_layout_overflow_diagnostic_gate_and_zero_traversal_when_disabled :: proc(t: ^testing.T) {
	testing.expect_value(t, layout_overflow_diagnostics_enabled(), LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED)
	rt := new_runtime(Rect{0, 0, 100, 40})
	defer destroy_runtime(&rt)
	layout_overflow_test_describe(&rt)
	stats := layout_overflow_stats(&rt)
	report := layout_overflow_report(&rt)
	defer layout_overflow_report_destroy(&report)
	when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED {
		testing.expect(t, stats.enabled, "the development/test build should enable the audit")
		testing.expectf(t, stats.audit_passes == 1 && stats.nodes_audited >= 2,
			"one settle should audit the retained nodes once: %v", stats)
		testing.expectf(t, len(report.findings) == 1 && layout_overflow_count(&report) == 1,
			"the 200-unit child in a 100-unit row should produce one finding: %v", report.findings)
		if len(report.findings) == 1 {
			finding := report.findings[0]
			testing.expect_value(t, finding.child_key, "overflow-wide")
			testing.expect_value(t, finding.parent_key, "overflow-root")
			testing.expect_value(t, finding.axis, Layout_Overflow_Axis.Horizontal)
			testing.expect_value(t, finding.available, f32(100))
			testing.expect_value(t, finding.required, f32(200))
		}
		text := layout_overflow_format(&report)
		defer delete(text)
		testing.expectf(t, len(text) > 0 && stats.total_audit_ns >= stats.last_audit_ns,
			"enabled diagnostics should time the audit and format a report")
	} else {
		testing.expect(t, !stats.enabled, "a release/disabled build must report the audit unavailable")
		testing.expectf(t, stats.audit_passes == 0 && stats.nodes_audited == 0 && stats.total_audit_ns == 0,
			"the disabled audit must execute zero traversal: %v", stats)
		testing.expect_value(t, len(report.findings), 0)
	}
}
