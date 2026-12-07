package main

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"

open_test_app :: proc(t: ^testing.T, app: ^App, width, height: int) -> (testui.Test_Handle(App), bool) {
	handle, status := testui.open(app, width=width, height=height,
		initialize=initialize, build_application=test_build)
	if !testing.expect(t, status == .Ok, "the event filter bar should initialize and describe") {
		if handle.runtime != nil { testui.close(&handle) }
		return {}, false
	}
	return handle, true
}

filter_value :: proc(app: ^App, key: u64) -> ^Filter_Option {
	for filter, index in app.filters { if filter.key == key { return &app.filters[index] } }
	return nil
}

@(test)
test_filter_bar_pointer_keyboard_and_disabled_contract :: proc(t: ^testing.T) {
	app := app_default()
	handle, ok := open_test_app(t, &app, 720, 540)
	if !ok { return }
	defer testui.close(&handle)

	warnings_id := filter_id(1, 22)
	warnings, found := alicorn.semantic_node_lookup(handle.runtime, warnings_id)
	if !testing.expect(t, found && warnings.role == .Checkbox && warnings.label == "Warnings" &&
		alicorn.semantic_actions_has(warnings.actions, .Press),
		"Warnings should publish a named, actionable Checkbox") { return }
	open, open_found := alicorn.semantic_node_lookup(handle.runtime, filter_id(1, 11))
	failures, failures_found := alicorn.semantic_node_lookup(handle.runtime, filter_id(1, 33))
	if open_found && failures_found {
		_ = alicorn.focus(handle.runtime, open.visual_node)
		status := testui.step(&handle, testui.Input{kind=.Key, key=.Tab})
		testing.expect(t, status == .Ok && alicorn.focused_node(handle.runtime) == warnings.visual_node,
			"Tab should advance from Open to Warnings in visible option order")
		status = testui.step(&handle, testui.Input{kind=.Key, key=.Tab})
		testing.expect(t, status == .Ok && alicorn.focused_node(handle.runtime) == failures.visual_node,
			"Tab should advance from Warnings to Failures in visible option order")
	}
	status := testui.click_at(&handle, warnings.bounds.x+warnings.bounds.w*0.5,
		warnings.bounds.y+warnings.bounds.h*0.5)
	if option := filter_value(&app, 22); option != nil {
		testing.expect(t, status == .Ok && option.checked, "pointer activation should check Warnings")
	}

	if open_found {
		_ = alicorn.focus(handle.runtime, open.visual_node)
		status = testui.step(&handle, testui.Input{kind=.Key, key=.Space})
		if option := filter_value(&app, 11); option != nil {
			testing.expect(t, status == .Ok && !option.checked, "Space should uncheck Open through the same app-owned value")
		}
	}

	trace, trace_found := alicorn.semantic_node_lookup(handle.runtime, filter_id(1, 44))
	if trace_found {
		trace_before := trace.states
		status = testui.click_at(&handle, trace.bounds.x+trace.bounds.w*0.5,
			trace.bounds.y+trace.bounds.h*0.5)
		trace_after, _ := alicorn.semantic_node_lookup(handle.runtime, filter_id(1, 44))
		option := filter_value(&app, 44)
		testing.expect(t, status == .Ok && option != nil && !option.checked &&
			alicorn.semantic_states_has(trace_after.states, .Disabled) && trace_after.states == trace_before &&
			!alicorn.semantic_actions_has(trace_after.actions, .Press),
			"disabled Trace should reject pointer activation, expose no Press action, and remain disabled")
	}
}

@(test)
test_filter_bar_stable_key_semantics_survive_reorder :: proc(t: ^testing.T) {
	app := app_default()
	handle, ok := open_test_app(t, &app, 720, 540)
	if !ok { return }
	defer testui.close(&handle)

	id := filter_id(1, 11)
	before, found := alicorn.semantic_node_lookup(handle.runtime, id)
	if !testing.expect(t, found && before.visual_node != 0 &&
		alicorn.semantic_states_has(before.states, .Checked),
		"Open should begin checked with its stable semantic ID") { return }
	app.filters[0], app.filters[3] = app.filters[3], app.filters[0]
	app.filters[1], app.filters[2] = app.filters[2], app.filters[1]
	alicorn.invalidate_root(handle.runtime, "reorder event filters")
	status := testui.step(&handle, testui.Input{kind=.Time_Advance})
	after, found_after := alicorn.semantic_node_lookup(handle.runtime, id)
	testing.expect(t, status == .Ok && found_after && after.label == "Open" &&
		after.visual_node == before.visual_node && alicorn.semantic_states_has(after.states, .Checked),
		"reordering options should retain Open's semantic ID, node identity, and checked state")
	group, group_found := alicorn.semantic_node_lookup(handle.runtime, filter_group_id(1))
	testing.expect(t, group_found && group.role == .Group && group.label == "Event filters" &&
		group.value == "2 filters checked", "the Group should expose a named summary")
}

@(test)
test_filter_bar_compact_text_scale_and_settled_idle :: proc(t: ^testing.T) {
	app := app_default()
	handle, ok := open_test_app(t, &app, 720, 540)
	if !ok { return }
	defer testui.close(&handle)

	app.text_scale = 1.5
	alicorn.invalidate_root(handle.runtime, "increase filter text scale")
	_ = testui.step(&handle, testui.Input{kind=.Time_Advance})
	status := testui.resize(&handle, 320, 360)
	for filter, _ in app.filters {
		entity, found := alicorn.semantic_node_lookup(handle.runtime, filter_id(1, filter.key))
		testing.expect(t, found && entity.has_bounds, "each option should remain realized at compact width and increased text scale")
	}
	group := testui.find(&handle, testui.Query{role=.Group, name="Event filters", match_role=true, match_name=true})
	defer testui.destroy_find_result(&group)
	if group.match == .Unique {
		check := testui.expect_no_overflow(&handle, &group.element)
		testing.expect(t, status == .Ok && check.ok, testui.layout_check_diagnostic(check))
	}
	_ = testui.advance_time(&handle, 1_000_000_000)
	work := testui.last_turn(&handle).work
	testing.expect(t, work.descriptions_emitted == 0 && work.layout_nodes_visited == 0 &&
		work.paint_nodes_visited == 0, "a static filter bar should settle without idle work")
}
