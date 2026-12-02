#+build !js

package alicorn

import "core:fmt"
import "core:testing"

// Issue #265 Phase 2D: deterministic work-count guards for the remaining rows of
// the Phase 2 acceptance matrix. Each guard drives the same nested composition
// as benchmarks/layout_composition (depth 32, wrapped text field, text scale
// 1.35) or a wide keyed fit-content list, asserts the measured work as a
// conservative ceiling, and compares the retained result with a fresh runtime.
//
// The ceilings freeze today's measured behavior so a regression fails loudly.
// They are not optimization targets: tighten them only after a change is
// measured and kept. Timing belongs in the benchmark, not here.

PHASE2_GUARD_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")
PHASE2_GUARD_INITIAL_TEXT :: "Compact note"
PHASE2_GUARD_EDIT_TEXT :: " This committed edit grows the wrapped note so retained natural height has to propagate through the complete nested composition."
PHASE2_GUARD_PRINT :: #config(ALICORN_PHASE2_GUARD_PRINT, false)

Phase2_Guard_Work :: struct {
	executed, requests, signature_nodes, signature_children, scope_checks: u64,
}

phase2_guard_work :: proc(rt: ^Runtime, before: Frame_Stats) -> Phase2_Guard_Work {
	return Phase2_Guard_Work{
		executed=rt.stats.measure_nodes_executed-before.measure_nodes_executed,
		requests=rt.stats.measure_requests-before.measure_requests,
		signature_nodes=rt.stats.measure_signature_nodes_visited-before.measure_signature_nodes_visited,
		signature_children=rt.stats.measure_signature_children_examined-before.measure_signature_children_examined,
		scope_checks=rt.stats.measure_content_scope_checks-before.measure_content_scope_checks,
	}
}

phase2_guard_report :: proc(label: string, w: Phase2_Guard_Work) {
	when PHASE2_GUARD_PRINT {
		fmt.printf("PHASE2_GUARD %s executed=%d requests=%d signature_nodes=%d signature_children=%d scope_checks=%d\n",
			label, w.executed, w.requests, w.signature_nodes, w.signature_children, w.scope_checks)
	}
}

phase2_guard_within :: proc(t: ^testing.T, label: string, w, ceiling: Phase2_Guard_Work) {
	phase2_guard_report(label, w)
	testing.expectf(t, w.executed <= ceiling.executed && w.requests <= ceiling.requests &&
		w.signature_nodes <= ceiling.signature_nodes &&
		w.signature_children <= ceiling.signature_children && w.scope_checks <= ceiling.scope_checks,
		"%s work exceeded its Phase 2 ceiling: executed %d/%d, requests %d/%d, signature nodes %d/%d, children %d/%d, scope checks %d/%d",
		label, w.executed, ceiling.executed, w.requests, ceiling.requests, w.signature_nodes, ceiling.signature_nodes,
		w.signature_children, ceiling.signature_children, w.scope_checks, ceiling.scope_checks)
}

Phase2_Guard_Mode :: enum { Alternating, Row_Heavy }

phase2_guard_direction :: proc(mode: Phase2_Guard_Mode, depth, level: int) -> Layout_Direction {
	if mode == .Row_Heavy {
		if level == depth-1 { return .Column }
		return .Row
	}
	return .Column if level%2 == 0 else .Row
}

// Mirrors layout_bench_describe in benchmarks/layout_composition/main.odin.
phase2_guard_describe :: proc(rt: ^Runtime, buffer: ^Text_Field_Buffer, depth: int, mode: Phase2_Guard_Mode) -> Node_ID {
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin(&ui, .Root, key=key_string("phase2-guard-root"), style=layout_style(.Column, width=-1, height=800))
	container_begin(&ui, .Container, key=key_string("phase2-guard-fit-boundary"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=4, gap=2))
	for level in 0..<depth {
		direction := phase2_guard_direction(mode, depth, level)
		parent_direction := Layout_Direction.Column
		if level > 0 { parent_direction = phase2_guard_direction(mode, depth, level-1) }
		grow: f32 = 0
		if parent_direction == .Row { grow = 1 }
		container_begin(&ui, .Container, key=key_pair(u64(level+1), 0xC0240),
			style=layout_style(direction, width=-1, height=-1, grow=grow, padding=1, gap=1))
	}
	field_grow: f32 = 0
	if phase2_guard_direction(mode, depth, depth-1) == .Row { field_grow = 1 }
	field := text_field_controlled(&ui, buffer, key=key_string("phase2-guard-field"),
		style=layout_style(.Row, grow=field_grow, min_width=32), text_style=Text_Style{overflow=.Wrap})
	for reverse in 0..<depth {
		level := depth-1-reverse
		width := f32(14)
		if phase2_guard_direction(mode, depth, level) == .Column { width = -1 }
		container_begin(&ui, .Container, key=key_pair(u64(level+1), 0x51DE), style=layout_style(.Column, width=width, height=10))
		container_end(&ui)
		container_end(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return field.node
}

phase2_guard_runtime :: proc(t: ^testing.T, width: f32, text: string, buffer: ^Text_Field_Buffer) -> Runtime {
	rt := new_runtime(Rect{0, 0, width, 800})
	rt.root_text_scale = 1.35
	testing.expect(t, text_engine_load_font(&rt.text_engine, PHASE2_GUARD_FONT), "Phase 2 guard font should load")
	ok: bool
	buffer^, ok = text_field_buffer_init(text, rt.persistent_allocator)
	testing.expect(t, ok, "Phase 2 guard text buffer should allocate")
	return rt
}

phase2_guard_edit :: proc(t: ^testing.T, rt: ^Runtime, buffer: ^Text_Field_Buffer, field: Node_ID, depth: int, mode: Phase2_Guard_Mode) {
	testing.expect(t, focus(rt, field) && set_text_caret(rt, field, len(buffer.text)), "Phase 2 guard field should accept a caret")
	change := process_text_edit(rt, field, Text_Edit{.Insert, PHASE2_GUARD_EDIT_TEXT})
	testing.expect(t, change.changed, "Phase 2 guard edit should be accepted")
	text_change_destroy(rt, &change)
	testing.expect(t, phase2_guard_describe(rt, buffer, depth, mode) == field, "the edit must keep retained identity")
}

phase2_guard_resize :: proc(t: ^testing.T, rt: ^Runtime, buffer: ^Text_Field_Buffer, field: Node_ID, depth: int, mode: Phase2_Guard_Mode, width: f32) {
	rt.viewport = Rect{0, 0, width, 800}
	invalidate_root(rt, "Phase 2 guard width change")
	testing.expect(t, phase2_guard_describe(rt, buffer, depth, mode) == field, "the resize must keep retained identity")
}

// phase2_guard_fresh_matches describes the same final state in a fresh runtime
// and compares geometry, finalized geometry and measured sizes.
phase2_guard_fresh_matches :: proc(t: ^testing.T, rt: ^Runtime, buffer: ^Text_Field_Buffer, depth: int, mode: Phase2_Guard_Mode, label: string) {
	fresh_buffer: Text_Field_Buffer
	fresh := phase2_guard_runtime(t, rt.viewport.w, string(buffer.text[:]), &fresh_buffer)
	defer destroy_runtime(&fresh)
	defer text_field_buffer_destroy(&fresh_buffer)
	fresh.root_text_scale = rt.root_text_scale
	fresh.root_text_scale_known = rt.root_text_scale_known
	_ = phase2_guard_describe(&fresh, &fresh_buffer, depth, mode)
	// Corrective passes re-describe the same state until the runtime settles.
	for _ in 0..<8 {
		if phase2_guard_describe(&fresh, &fresh_buffer, depth, mode) == 0 { break }
	}
	geometry := layout_composition_test_geometry_matches(rt, &fresh)
	measured := layout_floor_measured_results_match(rt, &fresh)
	testing.expectf(t, geometry && measured,
		"%s: retained geometry (%v) and measured sizes (%v) must match a fresh runtime", label, geometry, measured)
	when PHASE2_GUARD_PRINT {
		if !geometry || !measured {
			for index in 0..<min(len(rt.order), len(fresh.order)) {
				a, b := rt.nodes[rt.order[index]], fresh.nodes[fresh.order[index]]
				sa, _ := rt.measure_states[rt.order[index]]
				sb, _ := fresh.measure_states[fresh.order[index]]
				ga, _ := rt.finalized_geometry[rt.order[index]]
				gb, _ := fresh.finalized_geometry[fresh.order[index]]
				if a.bounds != b.bounds || ga.bounds != gb.bounds || ga.clip != gb.clip {
					fmt.printf("PHASE2_GUARD_VISIBLE_DIFF %s index=%d kind=%v bounds %v/%v final %v/%v clip %v/%v\n",
						label, index, a.kind, a.bounds, b.bounds, ga.bounds, gb.bounds, ga.clip, gb.clip)
				}
				if a.bounds != b.bounds || sa.result.size != sb.result.size {
					fmt.printf("PHASE2_GUARD_DIFF %s index=%d kind=%v retained_bounds=%v fresh_bounds=%v retained_measure=%v fresh_measure=%v\n",
						label, index, a.kind, a.bounds, b.bounds, sa.result.size, sb.result.size)
				}
			}
		}
	}
}

phase2_guard_settle :: proc(t: ^testing.T, rt: ^Runtime, label: string) {
	before := rt.stats
	_, build := begin_frame(rt)
	testing.expectf(t, !build && rt.stats.measure_nodes_executed == before.measure_nodes_executed &&
		rt.stats.measure_signature_nodes_visited == before.measure_signature_nodes_visited,
		"%s: the settled frame must perform no description, measurement or signature work", label)
}

// Row-heavy depth-32 clamped resize (720 -> 520 after a retained text edit).
// Measured 564 executions, 1,682 requests, 13,090 signature nodes, 26,178 child entries and
// 52,463 scope checks; ceilings carry ~5% headroom. Capacities 2-8 rescue none
// of these executions (Phase 2A replay).
PHASE2_GUARD_CLAMPED_RESIZE :: Phase2_Guard_Work{executed=600, requests=1_770, signature_nodes=13_800, signature_children=27_600, scope_checks=55_200}

@(test)
test_phase2_clamped_row_resize_work_stays_within_measured_ceiling :: proc(t: ^testing.T) {
	buffer: Text_Field_Buffer
	rt := phase2_guard_runtime(t, 720, PHASE2_GUARD_INITIAL_TEXT, &buffer)
	defer destroy_runtime(&rt)
	defer text_field_buffer_destroy(&buffer)
	field := phase2_guard_describe(&rt, &buffer, 32, .Row_Heavy)
	testing.expect(t, field != 0 && rt.diagnostic == "", "the clamped fixture should describe")
	phase2_guard_edit(t, &rt, &buffer, field, 32, .Row_Heavy)
	before := rt.stats
	phase2_guard_resize(t, &rt, &buffer, field, 32, .Row_Heavy, 520)
	work := phase2_guard_work(&rt, before)
	testing.expect(t, work.executed > 0, "the clamped resize must re-measure")
	phase2_guard_within(t, "clamped_resize_d32", work, PHASE2_GUARD_CLAMPED_RESIZE)
	phase2_guard_settle(t, &rt, "clamped resize")
	phase2_guard_fresh_matches(t, &rt, &buffer, 32, .Row_Heavy, "clamped resize")
}

// Threshold oscillation: repeated 520/720 crossings must not accumulate work.
// Every repeat of a width must cost no more than its first crossing.
@(test)
test_phase2_threshold_oscillation_work_does_not_accumulate :: proc(t: ^testing.T) {
	buffer: Text_Field_Buffer
	rt := phase2_guard_runtime(t, 720, PHASE2_GUARD_INITIAL_TEXT, &buffer)
	defer destroy_runtime(&rt)
	defer text_field_buffer_destroy(&buffer)
	field := phase2_guard_describe(&rt, &buffer, 32, .Row_Heavy)
	phase2_guard_edit(t, &rt, &buffer, field, 32, .Row_Heavy)
	widths := [7]f32{520, 720, 520, 720, 520, 720, 520}
	first_narrow, first_wide: Phase2_Guard_Work
	for width, phase in widths {
		before := rt.stats
		phase2_guard_resize(t, &rt, &buffer, field, 32, .Row_Heavy, width)
		work := phase2_guard_work(&rt, before)
		phase2_guard_report(fmt.tprintf("oscillation_phase%d_w%.0f", phase, width), work)
		if phase == 0 { first_narrow = work; continue }
		if phase == 1 { first_wide = work; continue }
		first := first_narrow if width == 520 else first_wide
		testing.expectf(t, work.executed <= first.executed && work.requests <= first.requests &&
			work.signature_nodes <= first.signature_nodes && work.scope_checks <= first.scope_checks,
			"oscillation phase %d (width %.0f) must not exceed its first crossing: executed %d/%d, requests %d/%d, signature nodes %d/%d, scope %d/%d",
			phase, width, work.executed, first.executed, work.requests, first.requests,
			work.signature_nodes, first.signature_nodes, work.scope_checks, first.scope_checks)
	}
	phase2_guard_settle(t, &rt, "oscillation")
	phase2_guard_fresh_matches(t, &rt, &buffer, 32, .Row_Heavy, "oscillation")
}

// Wrapped text edit at depth 32 in the alternating composition. Measured 37
// executions, 126 requests, 1,658 signature nodes, 3,314 child entries, 5,024
// scope checks.
PHASE2_GUARD_ALTERNATING_EDIT :: Phase2_Guard_Work{executed=40, requests=133, signature_nodes=1_750, signature_children=3_500, scope_checks=5_300}

@(test)
test_phase2_wrapped_text_edit_work_stays_within_measured_ceiling :: proc(t: ^testing.T) {
	buffer: Text_Field_Buffer
	rt := phase2_guard_runtime(t, 720, PHASE2_GUARD_INITIAL_TEXT, &buffer)
	defer destroy_runtime(&rt)
	defer text_field_buffer_destroy(&buffer)
	field := phase2_guard_describe(&rt, &buffer, 32, .Alternating)
	testing.expect(t, field != 0 && rt.diagnostic == "", "the alternating fixture should describe")
	before := rt.stats
	phase2_guard_edit(t, &rt, &buffer, field, 32, .Alternating)
	work := phase2_guard_work(&rt, before)
	testing.expect(t, work.executed > 0, "a wrapped text edit must re-measure its field")
	phase2_guard_within(t, "alternating_edit_d32", work, PHASE2_GUARD_ALTERNATING_EDIT)
	phase2_guard_settle(t, &rt, "wrapped edit")
	phase2_guard_fresh_matches(t, &rt, &buffer, 32, .Alternating, "wrapped edit")
}

// Independent text-scale change at fixed width, wide and clamped. Measured 67
// executions, 131 requests, 1,683 / 3,363 / 4,686 signature/child/scope at width
// 720 and 595 / 1,683 / 13,123 / 26,243 / 52,527 at the clamped width 520. The clamped case also guards the stale-placement fix: before
// it, the text field kept its pre-scale height (66 executions, wrong geometry).
PHASE2_GUARD_SCALE_WIDE :: Phase2_Guard_Work{executed=72, requests=138, signature_nodes=1_770, signature_children=3_540, scope_checks=4_950}
PHASE2_GUARD_SCALE_CLAMPED :: Phase2_Guard_Work{executed=630, requests=1_770, signature_nodes=13_800, signature_children=27_600, scope_checks=55_200}

@(test)
test_phase2_text_scale_change_at_fixed_extent_stays_within_measured_ceiling :: proc(t: ^testing.T) {
	cases := [2]struct{ width: f32, ceiling: Phase2_Guard_Work, label: string }{
		{720, PHASE2_GUARD_SCALE_WIDE, "text_scale_w720"},
		{520, PHASE2_GUARD_SCALE_CLAMPED, "text_scale_w520"},
	}
	for c in cases {
		buffer: Text_Field_Buffer
		rt := phase2_guard_runtime(t, c.width, PHASE2_GUARD_INITIAL_TEXT, &buffer)
		field := phase2_guard_describe(&rt, &buffer, 32, .Row_Heavy)
		phase2_guard_edit(t, &rt, &buffer, field, 32, .Row_Heavy)
		before := rt.stats
		testing.expect(t, style_root_accessibility_observation_set(&rt,
			Accessibility_Appearance_Observation{text_scale=1.6, text_scale_known=true}),
			"the text-scale observation should be accepted")
		testing.expect(t, phase2_guard_describe(&rt, &buffer, 32, .Row_Heavy) == field, "text scale must keep retained identity")
		work := phase2_guard_work(&rt, before)
		testing.expect(t, work.executed > 0, "a text-scale change must re-measure text")
		phase2_guard_within(t, c.label, work, c.ceiling)
		phase2_guard_settle(t, &rt, c.label)
		phase2_guard_fresh_matches(t, &rt, &buffer, 32, .Row_Heavy, c.label)
		text_field_buffer_destroy(&buffer)
		destroy_runtime(&rt)
	}
}

// Structural churn in a wide keyed fit-content list: reorder, insert and
// remove must stay local to the list rather than re-measuring every child.
phase2_guard_list_describe :: proc(rt: ^Runtime, keys: []u64) {
	invalidate_root(rt, "Phase 2 guard list churn")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("phase2-list-root"), style=layout_style(.Column, width=320, height=4000))
	container_begin(&ui, .Container, key=key_string("phase2-list-fit"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=1, gap=1))
	for key in keys {
		container_begin(&ui, .Container, key=key_pair(key, 0x2652), style=layout_style(.Column, width=-1, height=8))
		container_end(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
}

// Measured 1-2 executions, 257-258 requests, 2 signature nodes and 512-514
// child entries per step.
PHASE2_GUARD_CHURN :: Phase2_Guard_Work{executed=4, requests=270, signature_nodes=4, signature_children=540, scope_checks=560}

@(test)
test_phase2_structural_churn_work_stays_local :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 4000})
	defer destroy_runtime(&rt)
	keys := make([dynamic]u64, 0, 260)
	defer delete(keys)
	for index in 0..<256 { append(&keys, u64(index+1)) }
	phase2_guard_list_describe(&rt, keys[:])
	steps := [3]string{"reorder", "insert", "remove"}
	for step in steps {
		switch step {
		case "reorder": keys[10], keys[200] = keys[200], keys[10]
		case "insert": inject_at(&keys, 128, u64(9001))
		case "remove": ordered_remove(&keys, 64)
		}
		before := rt.stats
		phase2_guard_list_describe(&rt, keys[:])
		work := phase2_guard_work(&rt, before)
		phase2_guard_within(t, fmt.tprintf("churn_%s", step), work, PHASE2_GUARD_CHURN)
		phase2_guard_settle(t, &rt, step)
		fresh := new_runtime(Rect{0, 0, 320, 4000})
		phase2_guard_list_describe(&fresh, keys[:])
		testing.expectf(t, layout_composition_test_geometry_matches(&rt, &fresh),
			"churn %s: retained list geometry must match a fresh runtime", step)
		destroy_runtime(&fresh)
	}
}
