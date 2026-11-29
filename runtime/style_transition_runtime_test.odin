#+build !js
package alicorn

import "core:testing"
import "core:time"

style_transition_runtime_test_theme :: proc(rt: ^Runtime) -> Style_Theme_ID {
	theme := DEFAULT_STYLE_THEME
	recipe := &theme.button_recipes.recipes[int(Button_Variant.Default)]
	recipe.hovered.surface_role = .Accent_Hover
	recipe.hovered.surface_mix = 1
	recipe.pressed.surface_role = .Accent_Pressed
	recipe.pressed.surface_mix = 1
	recipe.focused.surface_role = .Focus
	recipe.focused.surface_mix = 0.5
	recipe.selected.surface_role = .Accent
	recipe.selected.surface_mix = 0.85
	recipe.disabled.surface_role = .Muted_Text
	recipe.disabled.surface_mix = 0.1
	recipe.disabled.text_mix = 0
	recipe.state_visuals.hovered = Button_State_Visual{
		opacity=0.8, translation=Motion_Vector2{4, -2}, has_opacity=true, has_translation=true,
	}
	recipe.state_visuals.pressed = Button_State_Visual{
		opacity=0.65, translation=Motion_Vector2{-3, 2}, has_opacity=true, has_translation=true,
	}
	recipe.state_visuals.focused = Button_State_Visual{
		opacity=0.9, translation=Motion_Vector2{0, -3}, has_opacity=true, has_translation=true,
	}
	recipe.state_visuals.selected = Button_State_Visual{
		opacity=0.72, translation=Motion_Vector2{6, 0}, has_opacity=true, has_translation=true,
	}
	recipe.state_visuals.disabled = Button_State_Visual{
		opacity=0.4, translation=Motion_Vector2{}, has_opacity=true, has_translation=true,
	}
	recipe.state_transitions.hovered = Button_Property_Transitions{
		surface=Style_Transition{duration=300*time.Millisecond, easing=.Ease},
		opacity=Style_Transition{duration=180*time.Millisecond, easing=.Linear},
		translation=Style_Transition{duration=120*time.Millisecond, easing=.Linear},
	}
	recipe.state_transitions.pressed = Button_Property_Transitions{
		surface=Style_Transition{duration=80*time.Millisecond, easing=.Linear},
		opacity=Style_Transition{duration=100*time.Millisecond, easing=.Ease},
		translation=Style_Transition{duration=90*time.Millisecond, easing=.Linear},
	}
	recipe.state_transitions.focused = Button_Property_Transitions{
		surface=Style_Transition{duration=240*time.Millisecond, easing=.Ease},
		opacity=Style_Transition{duration=220*time.Millisecond, easing=.Linear},
		translation=Style_Transition{duration=200*time.Millisecond, easing=.Ease},
	}
	recipe.state_transitions.selected = Button_Property_Transitions{
		surface=Style_Transition{duration=260*time.Millisecond, easing=.Linear},
		opacity=Style_Transition{duration=230*time.Millisecond, easing=.Ease},
		translation=Style_Transition{duration=210*time.Millisecond, easing=.Linear},
	}
	recipe.state_transitions.disabled = Button_Property_Transitions{
		surface=Style_Transition{duration=70*time.Millisecond, easing=.Linear},
		opacity=Style_Transition{duration=60*time.Millisecond, easing=.Linear},
		translation=Style_Transition{duration=50*time.Millisecond, easing=.Linear},
	}
	return style_theme_register(rt, theme)
}

style_transition_runtime_test_describe :: proc(
	rt: ^Runtime,
	theme: Style_Theme_ID,
	selected := false,
	disabled := false,
	include_button := true,
) -> Node_ID {
	invalidate_root(rt, "visual-state transition runtime fixture")
	ui, ready := begin_frame(rt)
	if !ready { return 0 }
	container_begin(&ui, .Root, key=key_string("visual-transition-root"),
		style=layout_style(.Column, width=320, height=100))
	scope := style_environment_push(&ui, Style_Environment{theme=theme})
	if include_button {
		_ = button(&ui, "Animated state", key=key_string("visual-transition-button"),
			style=layout_style(width=180, height=40), state=Button_State{selected=selected, disabled=disabled})
	}
	style_environment_pop(&ui, scope)
	container_end(&ui)
	end_frame(&ui)
	for id in rt.order {
		if node, found := rt.nodes[id]; found && node != nil && node.kind == .Button && node.label == "Animated state" {
			return id
		}
	}
	return 0
}

style_transition_runtime_test_present :: proc(rt: ^Runtime) -> bool {
	ui, ready := begin_presentation_frame(rt)
	if ready { end_presentation_frame(&ui) }
	return ready
}

style_transition_runtime_test_fill :: proc(rt: ^Runtime, owner: Node_ID) -> (Color, bool) {
	node, found := rt.nodes[owner]
	if !found || node == nil { return {}, false }
	for command in node.paint {
		if command.bounds != node.bounds { continue }
		if paint, ok := command.payload.(Surface_Paint); ok { return paint.fill, true }
	}
	return {}, false
}

style_transition_runtime_test_display_command :: proc(rt: ^Runtime, owner: Node_ID) -> (Paint_Command, bool) {
	for command in rt.display {
		if command.owner == owner && command.bounds.w > 0 && command.bounds.h > 0 { return command, true }
	}
	return {}, false
}

style_transition_runtime_test_display_fill :: proc(rt: ^Runtime, owner: Node_ID) -> (Color, bool) {
	for command in rt.display {
		if command.owner != owner || command.bounds.w <= 0 || command.bounds.h <= 0 { continue }
		if surface, ok := command.payload.(Surface_Paint); ok { return surface.fill, true }
	}
	return {}, false
}

@(test)
test_explicit_motion_owner_allocates_no_button_style_transition_payload :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)
	ui, ready := begin_frame(&rt)
	if !ready { testing.expect(t, false, "the explicit-motion fixture should describe"); return }
	container_begin(&ui, .Root, key=key_string("sparse-motion-root"),
		style=layout_style(.Column, width=320, height=100))
	button(&ui, "Plain", key=key_string("plain-motion-button"),
		style=layout_style(width=180, height=40))
	container_end(&ui)
	end_frame(&ui)
	owner: Node_ID
	for id in rt.order {
		if node, found := rt.nodes[id]; found && node != nil && node.kind == .Button { owner = id; break }
	}
	handle, status := motion_owner_begin(&rt, owner)
	if !testing.expect(t, owner != 0 && status == .Ok && rt.motion_owners[owner].style_transition == nil,
		"an ordinary motion owner should not allocate optional Button transition state") { return }
	config := Motion_Config{omega=18, position_tolerance=0.001, velocity_tolerance=0.001}
	status = motion_target_opacity(&rt, handle, 0.5, config, .Settle, Motion_Time(1))
	testing.expect(t, status == .Ok && rt.motion_owners[owner].style_transition == nil,
		"explicit opacity motion should keep the Button style sidecar unallocated")
}

@(test)
test_button_visual_state_transitions_share_motion_owner_and_retarget_without_layout :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, Motion_Time(0))
	theme := style_transition_runtime_test_theme(&rt)
	owner := style_transition_runtime_test_describe(&rt, theme)
	if !testing.expect(t, theme != 0 && owner != 0, "fixture should retain its themed Button") { return }
	_ = style_transition_runtime_test_present(&rt)
	button_node := rt.nodes[owner]
	logical_bounds, hit_bounds := button_node.bounds, button_node.hit_bounds
	track_owner, owner_found := rt.motion_owners[owner]
	initial_fill, fill_found := style_transition_runtime_test_fill(&rt, owner)
	fill: Color
	if !testing.expect(t, owner_found && track_owner.style_transition.surface.initialized && fill_found,
		"style tracks should live on the ordinary retained motion owner") { return }

	baseline := rt.stats
	_ = process_pointer(&rt, Pointer_Event{kind=.Move,
		x=logical_bounds.x+logical_bounds.w/2, y=logical_bounds.y+logical_bounds.h/2})
	if !testing.expect(t, style_transition_runtime_test_present(&rt), "hover should flush a retained paint frame") { return }
	track_owner = rt.motion_owners[owner]
	style := track_owner.style_transition
	activity := motion_activity(&rt)
	if !testing.expect(t, style.visual_state.hovered && style.surface.active && style.opacity.active && style.translation.active &&
		activity.active_owners == 1 && activity.active_properties == 3,
		"hover should activate independent fill, opacity, and translation properties on one motion owner") { return }
	if !testing.expect(t, style.surface.segment.duration_ns == 300_000_000 &&
		style.opacity.segment.duration_ns == 180_000_000 && style.translation.segment.duration_ns == 120_000_000 &&
		style.surface.segment.easing == .Ease && style.opacity.segment.easing == .Linear,
		"each visual property should keep its own duration and timing curve") { return }
	if !testing.expect(t, rt.stats.descriptions_emitted == baseline.descriptions_emitted &&
		rt.stats.reconcile_nodes_visited == baseline.reconcile_nodes_visited &&
		rt.stats.measure_requests == baseline.measure_requests &&
		rt.stats.layout_nodes_visited == baseline.layout_nodes_visited &&
		rt.stats.text_shape_requests == baseline.text_shape_requests,
		"pointer-only hover should not describe, reconcile, measure, lay out, or reshape text") { return }

	if !testing.expect(t, motion_tick(&rt, Motion_Time(90_000_000)).status == .Ok &&
		style_transition_runtime_test_present(&rt), "injected time should sample all three retained properties") { return }
	track_owner = rt.motion_owners[owner]
	style = track_owner.style_transition
	fill, fill_found = style_transition_runtime_test_fill(&rt, owner)
	command, command_found := style_transition_runtime_test_display_command(&rt, owner)
	color_sample := style_transition_segment_sample(style.surface.segment, Motion_Time(90_000_000))
	if !testing.expect(t, fill_found && fill != initial_fill && style.surface.presented != style.surface.to &&
		color_sample.ok && abs(color_sample.mix-0.5133) < 0.002 &&
		abs(style.opacity.presented-0.9) < 0.0001 &&
		abs(style.translation.presented.x-3) < 0.0001 &&
		abs(style.translation.presented.y+1.5) < 0.0001 && command_found &&
		abs(f64(command.opacity)-0.9) < 0.0001 && abs(f64(command.translation[0])-3) < 0.0001,
		"paint output should show eased fill, linear opacity, and decorative translation at independent samples") { return }
	opacity_diagnostic_found := false
	for offset in 0..<motion_diagnostics_event_count(&rt) {
		event, found := motion_diagnostics_event_recent(&rt, offset)
		if found && event.kind == .Style_Transition_Retarget &&
			event.style_transition_property == .Opacity &&
			event.style_transition_response == .Timed &&
			event.style_transition_visual_state.hovered &&
			event.style_transition_duration_ns == 180_000_000 {
			opacity_diagnostic_found = true
			break
		}
	}
	if !testing.expect(t, opacity_diagnostic_found,
		"retained diagnostics should identify the transitioned property, state, response, and duration") { return }
	if !testing.expect(t, rt.nodes[owner].bounds == logical_bounds && rt.nodes[owner].hit_bounds == hit_bounds,
		"decorative translation must not move layout, accessibility, or hit-test geometry") { return }
	if !testing.expect(t, rt.stats.descriptions_emitted == baseline.descriptions_emitted &&
		rt.stats.reconcile_nodes_visited == baseline.reconcile_nodes_visited &&
		rt.stats.measure_requests == baseline.measure_requests &&
		rt.stats.layout_nodes_visited == baseline.layout_nodes_visited &&
		rt.stats.text_shape_requests == baseline.text_shape_requests,
		"paint-only samples should perform no unrelated description, reconciliation, measurement, layout, or shaping") { return }

	// Leave, re-enter at the same timestamp, then press: every retarget must
	// begin at the exact currently presented values rather than a stale target.
	presented_opacity := track_owner.style_transition.opacity.presented
	presented_translation := track_owner.style_transition.translation.presented
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=310, y=90})
	_ = style_transition_runtime_test_present(&rt)
	track_owner = rt.motion_owners[owner]
	leave_mix := style_transition_segment_sample(track_owner.style_transition.surface.segment, Motion_Time(90_000_000)).mix
	leave_color := track_owner.style_transition.surface.presented
	leave_opacity, leave_translation := track_owner.style_transition.opacity, track_owner.style_transition.translation
	if !testing.expect(t, track_owner.style_transition.surface.active &&
		abs(track_owner.style_transition.surface.segment.start_mix-leave_mix) < 0.0001 &&
		track_owner.style_transition.surface.segment.target_mix == 0 &&
		leave_opacity.active && leave_opacity.presented == presented_opacity &&
		leave_translation.active && leave_translation.presented == presented_translation,
		"hover exit should reverse fill, opacity, and translation from their current presented values") { return }
	_ = process_pointer(&rt, Pointer_Event{kind=.Move,
		x=logical_bounds.x+logical_bounds.w/2, y=logical_bounds.y+logical_bounds.h/2})
	_ = style_transition_runtime_test_present(&rt)
	track_owner = rt.motion_owners[owner]
	if !testing.expect(t, track_owner.style_transition.surface.presented == leave_color &&
		abs(track_owner.style_transition.surface.segment.start_mix-leave_mix) < 0.0001 &&
		track_owner.style_transition.surface.segment.target_mix == 1 &&
		track_owner.style_transition.opacity.presented == leave_opacity.presented &&
		track_owner.style_transition.translation.presented == leave_translation.presented,
		"rapid reversal should preserve every visible property and fixed fill endpoints without a discontinuity") { return }

	_ = motion_tick(&rt, Motion_Time(100_000_000))
	_ = style_transition_runtime_test_present(&rt)
	before_press := rt.motion_owners[owner].style_transition.surface.presented
	_ = process_pointer(&rt, Pointer_Event{kind=.Down,
		x=logical_bounds.x+logical_bounds.w/2, y=logical_bounds.y+logical_bounds.h/2,
		button=POINTER_BUTTON_PRIMARY})
	owner = style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	track_owner = rt.motion_owners[owner]
	style = track_owner.style_transition
	if !testing.expect(t, style.visual_state.pressed && style.surface.active &&
		style.surface.segment.duration_ns == 80_000_000 && style.surface.from == before_press,
		"press should select its own policy and retarget from the in-flight color") { return }

	// Selection and disabled state are application-owned, so rebuilding the
	// description is expected. Subsequent animation samples remain paint-only.
	_ = process_pointer(&rt, Pointer_Event{kind=.Up,
		x=logical_bounds.x+logical_bounds.w/2, y=logical_bounds.y+logical_bounds.h/2,
		button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=310, y=90})
	owner = style_transition_runtime_test_describe(&rt, theme)
	owner = style_transition_runtime_test_describe(&rt, theme, selected=true)
	_ = style_transition_runtime_test_present(&rt)
	style = rt.motion_owners[owner].style_transition
	if !testing.expect(t, style.visual_state.selected && style.surface.active &&
		style.surface.segment.duration_ns == 260_000_000 &&
		style.opacity.segment.duration_ns == 230_000_000,
		"selection should use its own fill and opacity durations") { return }
	owner = style_transition_runtime_test_describe(&rt, theme, selected=true, disabled=true)
	_ = style_transition_runtime_test_present(&rt)
	style = rt.motion_owners[owner].style_transition
	if !testing.expect(t, style.visual_state.disabled && style.surface.active &&
		style.surface.segment.duration_ns == 70_000_000 &&
		style.opacity.segment.duration_ns == 60_000_000,
		"disabled state should use its own fill and opacity durations") { return }

	settle_at := rt.motion_time+Motion_Time(70_000_001)
	_ = motion_tick(&rt, settle_at)
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, motion_activity(&rt).active_owners == 0 && !presentation_needs_frame(&rt),
		"settled state styling should return the runtime to true idle") { return }
	_, idle_description := begin_frame(&rt)
	idle_ui, idle_presentation := begin_presentation_frame(&rt)
	if idle_presentation { end_presentation_frame(&idle_ui) }
	if !testing.expect(t, !idle_description && !idle_presentation,
		"settled style motion should request neither another description nor another presentation") { return }
}

@(test)
test_style_inspection_is_passive_during_an_active_transition :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, Motion_Time(0))
	theme := style_transition_runtime_test_theme(&rt)
	owner := style_transition_runtime_test_describe(&rt, theme)
	if !testing.expect(t, theme != 0 && owner != 0, "the themed Button should be retained") { return }
	_ = style_transition_runtime_test_present(&rt)
	button_node := rt.nodes[owner]
	bounds := button_node.bounds
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=bounds.x+bounds.w/2, y=bounds.y+bounds.h/2})
	_ = style_transition_runtime_test_present(&rt)
	_ = motion_tick(&rt, Motion_Time(90_000_000))
	_ = style_transition_runtime_test_present(&rt)

	before_owner := rt.motion_owners[owner]
	before_transition := before_owner.style_transition^
	before_cache := rt.computed_styles[owner]
	before_stats := rt.stats
	before_motion_stats := motion_diagnostics_stats(&rt)
	before_motion := motion_diagnostics_owner_snapshot(&rt, owner)
	before_activity := motion_activity(&rt)
	before_time := rt.motion_time
	before_dirty := button_node.dirty
	before_presentation_pending := rt.presentation_pending

	snapshot := Style_Node_Inspect(&rt, owner)
	formatted := inspect(&rt)
	delete(formatted)

	after_owner := rt.motion_owners[owner]
	after_transition := after_owner.style_transition^
	after_cache := rt.computed_styles[owner]
	after_motion := motion_diagnostics_owner_snapshot(&rt, owner)
	after_activity := motion_activity(&rt)
	target := snapshot.target.payload.(Button_Resolved_Style)

	testing.expect(t, snapshot.has_style && snapshot.cache_state == .Current && snapshot.transition.valid &&
		snapshot.transition.surface_active && snapshot.transition.surface_response == .Timed &&
		snapshot.transition.surface_duration_ns == 300_000_000 && snapshot.transition.surface_easing == .Ease &&
		snapshot.presented.has_surface_fill &&
		snapshot.presented.surface_fill == before_transition.surface.presented &&
		snapshot.transition.surface_presented == before_transition.surface.presented &&
		target.surface == before_transition.resolved_style.surface &&
		snapshot.transition.surface_presented != target.surface,
		"the structured inspector should report the resolved fill target and the distinct active presentation sample")
	testing.expect(t, snapshot.transition.opacity_active && snapshot.transition.opacity_target == 0.8 &&
		abs(snapshot.transition.opacity_presented-0.9) < 0.0001 &&
		snapshot.transition.translation_active &&
		abs(snapshot.transition.translation_presented.x-3) < 0.0001 &&
		abs(snapshot.transition.translation_presented.y+1.5) < 0.0001,
		"the structured inspector should report in-flight opacity and translation samples without advancing time")
	testing.expect(t, rt.stats == before_stats && rt.motion_time == before_time &&
		rt.computed_styles[owner] == before_cache && after_cache == before_cache &&
		after_transition.surface == before_transition.surface &&
		after_transition.opacity == before_transition.opacity &&
		after_transition.translation == before_transition.translation &&
		after_motion.clock_time == before_motion.clock_time &&
		after_motion.surface_color.presented == before_motion.surface_color.presented &&
		after_activity == before_activity && motion_diagnostics_stats(&rt) == before_motion_stats &&
		button_node.dirty == before_dirty && rt.presentation_pending == before_presentation_pending,
		"structured and formatted inspection must not alter caches, counters, motion samples, dirty state, or scheduling")

	_ = motion_tick(&rt, Motion_Time(1_000_000_000))
	_ = style_transition_runtime_test_present(&rt)
	settled := Style_Node_Inspect(&rt, owner)
	settled_target := settled.target.payload.(Button_Resolved_Style)
	settled_stats := rt.stats
	settled_activity := motion_activity(&rt)
	settled_report := inspect(&rt)
	delete(settled_report)
	testing.expect(t, settled.transition.valid && !settled.transition.surface_active &&
		!settled.transition.opacity_active && !settled.transition.translation_active &&
		settled.transition.surface_presented == settled_target.surface &&
		settled_activity.active_owners == 0 && !rt.presentation_pending && rt.stats == settled_stats,
		"settled inspection should show exact target values without waking or changing an idle Runtime")
}

@(test)
test_button_state_transition_spring_uses_shared_retained_motion_response :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)
	start := Motion_Time(1_000_000_000)
	_ = motion_clock_set_time(&rt, start)
	theme := style_transition_runtime_test_theme(&rt)
	recipe := &rt.style_themes[u64(u32(theme))-1].button_recipes.recipes[int(Button_Variant.Default)]
	recipe.state_transitions.hovered.surface = Style_Transition{
		response=.Spring,
		spring=Motion_Config{omega=16, position_tolerance=0.001, velocity_tolerance=0.001},
	}
	recipe.state_transitions.hovered.opacity = Style_Transition{
		response=.Spring,
		spring=Motion_Config{omega=20, position_tolerance=0.001, velocity_tolerance=0.001},
	}
	owner := style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, owner != 0, "the themed Button should be retained") { return }
	bounds := rt.nodes[owner].bounds
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=bounds.x+bounds.w/2, y=bounds.y+bounds.h/2})
	_ = style_transition_runtime_test_present(&rt)
	retained := rt.motion_owners[owner]
	if !testing.expect(t, retained.style_transition.opacity_mode == .Motion && retained.opacity_active &&
		retained.style_transition.opacity_motion_owned &&
		retained.style_transition.surface_mode == .Motion && retained.surface_color_active &&
		retained.style_transition.surface_motion_owned,
		"spring fill and opacity should share the ordinary retained motion owner") { return }
	if !testing.expect(t, motion_tick(&rt, start+Motion_Time(50_000_000)).status == .Ok &&
		style_transition_runtime_test_present(&rt), "the shared motion tick should sample both response types") { return }
	command, found := style_transition_runtime_test_display_command(&rt, owner)
	retained = rt.motion_owners[owner]
	presented_fill, fill_found := style_transition_runtime_test_display_fill(&rt, owner)
	if !testing.expect(t, found && command.opacity < 1 && command.opacity > 0.8 && retained.opacity_active &&
		fill_found && presented_fill == retained.presented_surface_color &&
		presented_fill != retained.style_transition.resolved_style.surface &&
		motion_activity(&rt).active_owners == 1,
		"the renderer should see intermediate spring fill and opacity while one owner is scheduled") { return }
	if !testing.expect(t, motion_tick(&rt, start+Motion_Time(5_000_000_000)).status == .Ok &&
		style_transition_runtime_test_present(&rt), "a bounded future sample should settle both tracks") { return }
	if !testing.expect(t, motion_activity(&rt).active_owners == 0 && !presentation_needs_frame(&rt),
		"the combined timed and spring tracks should retire to true idle") { return }
}

@(test)
test_explicit_motion_retargets_active_style_springs_without_losing_owner :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)
	start := Motion_Time(1_000_000_000)
	_ = motion_clock_set_time(&rt, start)
	theme := style_transition_runtime_test_theme(&rt)
	spring := Style_Transition{
		response=.Spring,
		spring=Motion_Config{omega=18, position_tolerance=0.001, velocity_tolerance=0.001},
	}
	recipe := &rt.style_themes[u64(u32(theme))-1].button_recipes.recipes[int(Button_Variant.Default)]
	recipe.state_transitions.hovered.opacity = spring
	recipe.state_transitions.hovered.translation = spring
	owner := style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, owner != 0, "the themed Button should be retained") { return }
	bounds := rt.nodes[owner].bounds
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=bounds.x+bounds.w/2, y=bounds.y+bounds.h/2})
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, motion_tick(&rt, start+Motion_Time(50_000_000)).status == .Ok &&
		style_transition_runtime_test_present(&rt), "the style springs should reach an intermediate sample") { return }
	before := motion_composition_values(&rt, owner)
	handle, handle_status := motion_owner_begin(&rt, owner)
	config := Motion_Config{omega=12, position_tolerance=0.001, velocity_tolerance=0.001}
	opacity_status := motion_target_opacity(&rt, handle, 0.35, config, .Settle, rt.motion_time)
	translation_status := motion_target_translation(&rt, handle, Motion_Vector2{12, 3}, config, .Settle, rt.motion_time)
	after := motion_composition_values(&rt, owner)
	retained := rt.motion_owners[owner]
	style := retained.style_transition^
	if !testing.expect(t, handle_status == .Ok && opacity_status == .Ok && translation_status == .Ok &&
		before.opacity == after.opacity && before.translation == after.translation &&
		style.opacity_mode == .Immediate && !style.opacity_motion_owned && style.opacity.presented == 1 &&
		style.translation_mode == .Immediate && !style.translation_motion_owned &&
		style.translation.presented == Motion_Vector2{} && retained.opacity_active && retained.translation_active,
		"explicit motion should take over active style springs from their sampled output without a visual jump") { return }
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=310, y=90})
	if !testing.expect(t, style_transition_runtime_test_present(&rt),
		"hover exit should reconcile while explicit motion remains active") { return }
	retained = rt.motion_owners[owner]
	style = retained.style_transition^
	if !testing.expect(t, retained.opacity_active && retained.opacity.target == 0.35 &&
		retained.translation_active && retained.translation.x.target == 12 && retained.translation.y.target == 3 &&
		!style.opacity_motion_owned && !style.translation_motion_owned,
		"a later state change must not cancel or steal the explicit motion target") { return }
	_ = motion_tick(&rt, start+Motion_Time(5_000_000_000))
	_ = style_transition_runtime_test_present(&rt)
	testing.expect(t, motion_activity(&rt).active_owners == 0 && !presentation_needs_frame(&rt),
		"the explicit response and its style sidecar should settle back to idle")
}

@(test)
test_button_visual_transition_focus_reduced_motion_and_owner_retirement :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, Motion_Time(0))
	theme := style_transition_runtime_test_theme(&rt)
	owner := style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, owner != 0 && focus(&rt, owner), "the Button should accept semantic focus") { return }
	owner = style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	style := rt.motion_owners[owner].style_transition
	if !testing.expect(t, style.visual_state.focused && style.opacity.active &&
		style.opacity.segment.duration_ns == 220_000_000 &&
		style.translation.segment.duration_ns == 200_000_000,
		"keyboard focus should select its own independent transition policies") { return }

	_ = motion_tick(&rt, Motion_Time(40_000_000))
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, style_transition_activity(rt.motion_owners[owner].style_transition^) > 0,
		"focus tracks should remain active until their independent deadlines") { return }
	if !testing.expect(t, style_root_accessibility_set(&rt, Accessibility_Appearance_Preferences{reduce_motion=true}),
		"Reduced Motion should update the root appearance snapshot") { return }
	owner = style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	style = rt.motion_owners[owner].style_transition
	if !testing.expect(t, style_transition_activity(style^) == 0,
		"Reduced Motion enabled mid-transition should retire the active tracks") { return }
	if !testing.expect(t, !style.opacity.active && !style.translation.active && !style.surface.active &&
		motion_activity(&rt).active_owners == 0,
		"Reduced Motion should snap every property to its newly resolved target") { return }

	_ = style_root_accessibility_set(&rt, Accessibility_Appearance_Preferences{})
	owner = style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	_ = process_pointer(&rt, Pointer_Event{kind=.Move,
		x=rt.nodes[owner].bounds.x+rt.nodes[owner].bounds.w/2,
		y=rt.nodes[owner].bounds.y+rt.nodes[owner].bounds.h/2})
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, style_transition_activity(rt.motion_owners[owner].style_transition^) > 0,
		"hover should start a fresh transition after Reduced Motion is disabled") { return }
	_ = style_transition_runtime_test_describe(&rt, theme, include_button=false)
	_, remains := rt.motion_owners[owner]
	if !testing.expect(t, !remains,
		"removing the retained owner should retire its combined motion and style tracks") { return }
	if !testing.expect(t, motion_activity(&rt).active_owners == 0,
		"retired style owners should no longer contribute scheduled activity") { return }
}

@(test)
test_button_simultaneous_state_transition_uses_resolved_visual_precedence :: proc(t: ^testing.T) {
	previous := Button_Visual_State{}
	next := Button_Visual_State{selected=true, hovered=true}
	if !testing.expect(t, style_transition_state_change(previous, next) == .Hovered,
		"when selection and hover arrive together, the later-resolved hovered state should own the transition policy") { return }
	next = Button_Visual_State{focused=true, selected=true, hovered=true, pressed=true, disabled=true}
	testing.expect(t, style_transition_state_change(previous, next) == .Disabled,
		"disabled appearance should retain the highest precedence when several states change together")
}

@(test)
test_button_simultaneous_state_changes_choose_transition_policy_per_property :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, Motion_Time(0))
	theme := style_transition_runtime_test_theme(&rt)
	recipe := &rt.style_themes[u64(u32(theme))-1].button_recipes.recipes[int(Button_Variant.Default)]
	// Hover changes the fill while selection changes the translation. The
	// hovered state intentionally has no translation policy or target.
	recipe.state_visuals.hovered.has_translation = false
	recipe.state_transitions.hovered.translation = {}
	owner := style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, owner != 0, "the styled Button should be retained") { return }
	bounds := rt.nodes[owner].bounds
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=bounds.x+bounds.w/2, y=bounds.y+bounds.h/2})
	owner = style_transition_runtime_test_describe(&rt, theme, selected=true)
	_ = style_transition_runtime_test_present(&rt)
	style := rt.motion_owners[owner].style_transition^
	testing.expect(t, style.visual_state.hovered && style.visual_state.selected &&
		style.surface.active && style.surface.segment.duration_ns == 300_000_000 &&
		style.translation.active && style.translation.to == Motion_Vector2{6, 0} &&
		style.translation.segment.duration_ns == 210_000_000,
		"hover fill should use the hover policy while selected translation uses the selection policy")
}

@(test)
test_button_explicit_immediate_policy_overrides_lower_precedence_transition :: proc(t: ^testing.T) {
	testing.expect(t,
		style_transition_is_valid(Style_Transition{response=.Immediate}) &&
		!style_transition_is_valid(Style_Transition{duration=time.Millisecond, response=.Immediate}),
		"an explicit immediate policy should be valid only without a timed duration")
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, Motion_Time(1_000_000_000))
	theme := style_transition_runtime_test_theme(&rt)
	recipe := &rt.style_themes[u64(u32(theme))-1].button_recipes.recipes[int(Button_Variant.Default)]
	recipe.state_visuals.selected = Button_State_Visual{
		translation=Motion_Vector2{6, 0}, has_translation=true,
	}
	recipe.state_visuals.disabled = Button_State_Visual{
		translation=Motion_Vector2{-2, 0}, has_translation=true,
	}
	recipe.state_transitions.selected.surface = {}
	recipe.state_transitions.selected.opacity = {}
	recipe.state_transitions.selected.translation = Style_Transition{duration=210*time.Millisecond}
	recipe.state_transitions.disabled.surface = Style_Transition{response=.Immediate}
	recipe.state_transitions.disabled.opacity = Style_Transition{response=.Immediate}
	recipe.state_transitions.disabled.translation = Style_Transition{response=.Immediate}
	owner := style_transition_runtime_test_describe(&rt, theme)
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, owner != 0, "the styled Button should be retained") { return }
	owner = style_transition_runtime_test_describe(&rt, theme, selected=true)
	_ = style_transition_runtime_test_present(&rt)
	if !testing.expect(t, rt.motion_owners[owner].style_transition.translation.active,
		"the selected state should start its lower-precedence translation transition") { return }
	_ = motion_tick(&rt, Motion_Time(1_050_000_000))
	_ = style_transition_runtime_test_present(&rt)
	owner = style_transition_runtime_test_describe(&rt, theme, selected=true, disabled=true)
	_ = style_transition_runtime_test_present(&rt)
	style := rt.motion_owners[owner].style_transition^
	if !testing.expect(t, style.translation_mode == .Immediate && !style.translation.active &&
		style.translation.presented == Motion_Vector2{-2, 0} &&
		motion_activity(&rt).active_owners == 0,
		"the explicit disabled immediate policy should snap and mask the selected animation") { return }

	legacy_recipe := Button_Recipe{
		hover_fill_transition=Style_Transition{duration=180*time.Millisecond},
	}
	legacy_recipe.state_transitions.hovered.surface = Style_Transition{response=.Immediate}
	policy := style_transition_policy_for_property(
		legacy_recipe, Button_Visual_State{}, Button_Visual_State{hovered=true}, .Surface,
	)
	testing.expect(t, policy.response == .Immediate,
		"an explicit hover immediate policy should also mask the legacy hover-fill fallback")
}
