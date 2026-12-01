#+build !js

package alicorn

import "core:testing"

// Issue #265: ordinary trees contain no adaptive alternatives, so the per-node
// ancestor walks in adaptive semantics and presentation are skipped while the
// retained count is zero. The count must follow every way an alternative can
// appear, change, or retire.

ordinary_path_plain_describe :: proc(rt: ^Runtime) -> Node_ID {
	rt.viewport = Rect{0, 0, 520, 180}
	invalidate_root(rt, "ordinary path plain tree")
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin(&ui, .Root, key=key_string("adaptive-test-root"), style=layout_style(.Row))
	button, _ := button_begin(&ui, "Outside", key_string("adaptive-test-outside"), style=layout_style(width=100, height=32))
	button_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return button
}

@(test)
test_adaptive_alternative_count_tracks_appearance_switch_and_retirement :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 520, 180})
	defer destroy_runtime(&rt)
	_ = text_engine_load_font(&rt.text_engine, ADAPTIVE_MEASURE_TEST_FONT_A)

	plain := ordinary_path_plain_describe(&rt)
	testing.expect(t, plain != 0 && rt.retained_adaptive_alternative_nodes == 0,
		"an ordinary tree retains no adaptive alternatives")
	testing.expect(t, !adaptive_node_has_alternative_ancestor(&rt, plain) && adaptive_default_presentation(&rt, plain),
		"ordinary nodes take the zero-alternative fast path")

	wide := adaptive_test_describe(&rt, 520)
	testing.expectf(t, rt.retained_adaptive_alternative_nodes == 2,
		"both described alternatives are counted, got %d", rt.retained_adaptive_alternative_nodes)
	testing.expect(t, adaptive_node_has_alternative_ancestor(&rt, wide.widest_button) &&
		adaptive_node_has_alternative_ancestor(&rt, wide.compact_button) &&
		!adaptive_node_has_alternative_ancestor(&rt, wide.other_button),
		"descendants of alternatives keep their ancestor answer once alternatives exist")
	testing.expect(t, rt.nodes[wide.wide].present && !rt.nodes[wide.compact].present,
		"the wide alternative presents at 520 logical units")

	compact := adaptive_test_describe(&rt, 300)
	testing.expect(t, rt.retained_adaptive_alternative_nodes == 2,
		"switching the selected alternative does not change the retained count")
	testing.expect(t, !rt.nodes[compact.wide].present && rt.nodes[compact.compact].present,
		"the compact alternative presents at 300 logical units")

	plain = ordinary_path_plain_describe(&rt)
	testing.expectf(t, rt.retained_adaptive_alternative_nodes == 0,
		"retiring the adaptive owner releases both alternatives, got %d", rt.retained_adaptive_alternative_nodes)
	testing.expect(t, rt.nodes[plain].present, "ordinary nodes remain presented after alternatives retire")

	again := adaptive_test_describe(&rt, 520)
	testing.expect(t, rt.retained_adaptive_alternative_nodes == 2 && rt.nodes[again.wide].present && !rt.nodes[again.compact].present,
		"alternatives described again are counted and presented again")
}
