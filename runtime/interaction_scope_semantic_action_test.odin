#+build !js
package alicorn

import "core:testing"

// A custom slider built from public primitives: a Custom-presentation Button
// owner publishes Slider semantics and opts its interaction scope into
// assistive-technology value actions (#271).
Semantic_Scope_Knob :: struct {
	value: f64,
	owner: Node_ID,
	scope_before_semantics: bool,
	register_scope: bool,
	accepted: Semantic_Actions,
	received: int,
}

SEMANTIC_SCOPE_KNOB_STEP :: 0.1

semantic_scope_knob_describe :: proc(rt: ^Runtime, knob: ^Semantic_Scope_Knob) {
	ui, should_build := begin_frame(rt)
	if !should_build { return }
	container_begin_simple(&ui, .Root, label="semantic-scope-root", key="semantic-scope-root", style=layout_style(.Column))
	owner, _ := button_begin(&ui, "Gain", key=key_string("semantic-scope-knob"),
		style=layout_style(.Column, width=48, height=48), presentation=.Custom)
	knob.owner = owner
	if owner != 0 {
		publish :: proc(ui: ^UI, knob: ^Semantic_Scope_Knob) {
			_ = semantic_description(ui, .Slider, "Gain", actions={.Focus})
			_ = semantic_numeric_range(ui, knob.value, 0, 1, SEMANTIC_SCOPE_KNOB_STEP)
		}
		if !knob.scope_before_semantics { publish(&ui, knob) }
		if knob.register_scope {
			_ = interaction_scope_register(rt, owner, knob, Interaction_Scope_Options{
				keys={.Left, .Right}, semantic_actions=knob.accepted,
			})
		}
		for knob.register_scope {
			request, found := interaction_semantic_action_next(rt, owner)
			if !found { break }
			knob.received += 1
			switch request.action {
			case .Increment: knob.value += SEMANTIC_SCOPE_KNOB_STEP
			case .Decrement: knob.value -= SEMANTIC_SCOPE_KNOB_STEP
			case .Set_Value: if request.has_numeric_value { knob.value = request.numeric_value }
			case .None, .Press, .Focus, .Set_Text_Selection, .Replace_Selected_Text, .Select,
				.Expand, .Collapse, .Scroll_Into_View, .Scroll_Forward, .Scroll_Backward, .Dismiss:
			}
			knob.value = clamp(knob.value, 0, 1)
		}
		// Published after input, so the announced value is the applied one.
		if knob.scope_before_semantics { publish(&ui, knob) }
		button_end(&ui)
	}
	container_end(&ui)
	end_frame(&ui)
}

semantic_scope_knob_entity :: proc(rt: ^Runtime, owner: Node_ID) -> (node: Semantic_Node, found: bool) {
	entity, ok := rt.semantic_entities[semantic_visual_id(owner)]
	if !ok { return }
	return entity.node, true
}

@(test)
test_interaction_scope_publishes_and_receives_semantic_value_actions :: proc(t: ^testing.T) {
	for scope_first in ([2]bool{true, false}) {
		rt := new_runtime(Rect{0, 0, 200, 100})
		defer destroy_runtime(&rt)
		knob := Semantic_Scope_Knob{
			value=0.5, register_scope=true, scope_before_semantics=scope_first,
			accepted={.Increment, .Decrement, .Set_Value, .Press},
		}
		semantic_scope_knob_describe(&rt, &knob)
		entity, found := semantic_scope_knob_entity(&rt, knob.owner)
		if !testing.expectf(t, found, "scope_first=%v: the knob should publish a semantic entity", scope_first) { return }
		testing.expectf(t, entity.actions == Semantic_Actions{.Focus, .Increment, .Decrement, .Set_Value},
			"scope_first=%v: the knob should advertise Focus plus the value actions its scope accepts (Press is not a scope action), got %v",
			scope_first, entity.actions)
		id := semantic_visual_id(knob.owner)

		testing.expect(t, semantic_action_request(&rt, id, .Increment), "Increment should be accepted")
		testing.expect(t, rt.invalidated, "a routed value action should request a description")
		semantic_scope_knob_describe(&rt, &knob)
		testing.expectf(t, abs(knob.value-0.6) < 1e-9 && knob.received == 1,
			"scope_first=%v: Increment should reach the scope once and move by the component's step, got %.3f", scope_first, knob.value)

		testing.expect(t, semantic_action_request(&rt, id, .Decrement), "Decrement should be accepted")
		testing.expect(t, semantic_action_request(&rt, id, .Decrement), "a second Decrement should queue behind the first")
		semantic_scope_knob_describe(&rt, &knob)
		testing.expectf(t, abs(knob.value-0.4) < 1e-9 && knob.received == 3,
			"both queued Decrements should be delivered in one description, got %.3f", knob.value)

		testing.expect(t, semantic_action_request(&rt, id, .Set_Value, numeric_value=0.9, has_numeric_value=true),
			"a numeric Set_Value should be accepted")
		semantic_scope_knob_describe(&rt, &knob)
		testing.expectf(t, abs(knob.value-0.9) < 1e-9, "Set_Value should deliver its number, got %.3f", knob.value)
		if scope_first {
			entity, _ = semantic_scope_knob_entity(&rt, knob.owner)
			testing.expectf(t, abs(entity.numeric_value-0.9) < 1e-9,
				"semantics published after input should announce the applied value, got %.3f", entity.numeric_value)
		}

		// A text-only Set_Value has no number for the scope; it keeps the
		// application-queue route instead of being dropped.
		testing.expect(t, semantic_action_request(&rt, id, .Set_Value, text_value="0.2"), "a text Set_Value should still be accepted")
		semantic_scope_knob_describe(&rt, &knob)
		testing.expect(t, abs(knob.value-0.9) < 1e-9, "a text-only Set_Value should not reach the scope")
		event, popped := semantic_request_pop(&rt)
		testing.expect(t, popped && event.action == .Set_Value && event.text_value == "0.2",
			"a text-only Set_Value should reach the application queue")
		semantic_request_event_destroy(&rt, &event)
		_ = semantic_scope_knob_describe
	}
}

@(test)
test_interaction_scope_without_semantic_actions_neither_advertises_nor_receives :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	knob := Semantic_Scope_Knob{value=0.5, register_scope=true, scope_before_semantics=true}
	semantic_scope_knob_describe(&rt, &knob)
	entity, found := semantic_scope_knob_entity(&rt, knob.owner)
	if !testing.expect(t, found) { return }
	testing.expectf(t, entity.actions == Semantic_Actions{.Focus},
		"a scope that does not opt in must not add value actions, got %v", entity.actions)
	testing.expect(t, !semantic_action_request(&rt, semantic_visual_id(knob.owner), .Increment),
		"an action the owner does not advertise should be rejected")
}

@(test)
test_interaction_scope_drops_semantic_actions_for_a_retired_scope :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	knob := Semantic_Scope_Knob{value=0.5, register_scope=true, scope_before_semantics=true, accepted={.Increment}}
	semantic_scope_knob_describe(&rt, &knob)
	id := semantic_visual_id(knob.owner)
	testing.expect(t, semantic_action_request(&rt, id, .Increment), "the scope should accept Increment")

	// The next description retires the scope before reading its queue.
	knob.register_scope = false
	semantic_scope_knob_describe(&rt, &knob)
	knob.register_scope = true
	semantic_scope_knob_describe(&rt, &knob)
	testing.expectf(t, knob.value == 0.5 && knob.received == 0,
		"a request for a retired scope must not be replayed into a later scope, got %.3f after %d", knob.value, knob.received)
	testing.expect(t, len(rt.interaction_semantic_actions) == 0, "no scoped semantic requests should remain queued")
}

// Built-in sliders keep their documented route: value actions are domain
// operations for the application (test_builtin_control_semantic_roles_values_and_actions).
// A scope on an ancestor must not divert them.
@(test)
test_builtin_slider_value_actions_keep_the_application_route :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 240, 100})
	defer destroy_runtime(&rt)
	slider: Node_ID
	ui, should_build := begin_frame(&rt)
	if should_build {
		container_begin_simple(&ui, .Root, label="slider-route-root", key="slider-route-root", style=layout_style(.Column))
		_ = slider_f32(&ui, "Volume", 0.5, 0, 1, step=0.1, key=key_string("slider-route"), style=layout_style(width=160, height=24))
		slider = rt.pending[len(rt.pending)-1].description.id
		_ = interaction_scope_register(&rt, slider, nil, Interaction_Scope_Options{semantic_actions={.Increment}})
		container_end(&ui)
		end_frame(&ui)
	}
	id := semantic_visual_id(slider)
	testing.expect(t, semantic_action_request(&rt, id, .Increment), "the slider should accept Increment")
	request, found := semantic_request_pop(&rt)
	testing.expect(t, found && request.action == .Increment && request.id == id,
		"a built-in slider's Increment should still reach the application queue")
	semantic_request_event_destroy(&rt, &request)
	testing.expect(t, len(rt.interaction_semantic_actions) == 0, "nothing should be routed to the scope")
}
