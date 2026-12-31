package alicorn

import "core:math"
import "core:time"

// Style_Transition_Response selects one of Alicorn's retained response forms.
// Timed uses an exact duration and easing curve; Spring reuses the existing
// critically damped motion response and Motion_Retained_Owner.
// Timed remains zero for source-compatible default literals. Immediate is an
// explicit policy that masks lower-precedence state policies for a property;
// the zero-value Timed policy remains unspecified when resolving precedence.
Style_Transition_Response :: enum u8 { Timed, Spring, Immediate }
Style_Transition_Property :: enum u8 { None, Surface, Opacity, Translation, Multiple }

Style_Transition_Easing :: enum u8 { Linear, Ease }

// A zero-duration Timed policy snaps when applied, but is unspecified during
// multi-state precedence lookup. Use Immediate to make that snap an explicit
// policy. The default response stays Timed for source-compatible literals.
Style_Transition :: struct {
	duration: time.Duration,
	easing: Style_Transition_Easing,
	response: Style_Transition_Response,
	spring: Motion_Config,
}

STYLE_TRANSITION_MAX_DURATION_NS :: u64(9_000_000_000_000_000_000)

Style_Transition_Segment :: struct {
	start_mix: f64,
	target_mix: f64,
	start_time: Motion_Time,
	duration_ns: u64,
	easing: Style_Transition_Easing,
}

Style_Transition_Sample :: struct {
	mix: f64,
	active: bool,
	ok: bool,
}

Style_Transition_Property_Mode :: enum u8 { None, Immediate, Timed, Motion }

Style_Transition_Color_Track :: struct {
	from: Color,
	to: Color,
	presented: Color,
	adopted_target: Color,
	segment: Style_Transition_Segment,
	initialized: bool,
	active: bool,
}

Style_Transition_Scalar_Track :: struct {
	from: f64,
	to: f64,
	presented: f64,
	adopted_target: f64,
	segment: Style_Transition_Segment,
	initialized: bool,
	active: bool,
}

Style_Transition_Vector_Track :: struct {
	from: Motion_Vector2,
	to: Motion_Vector2,
	presented: Motion_Vector2,
	adopted_target: Motion_Vector2,
	segment: Style_Transition_Segment,
	initialized: bool,
	active: bool,
}

// This optional sidecar is allocated only for retained Button owners whose
// recipes opt into state transitions. It stores resolved state targets and
// timed presentation values; scheduling, lifecycle, and activity are owned
// by the ordinary retained motion map.
Style_Transition_Owner :: struct {
	initialized: bool,
	environment: Style_Environment,
	generations: Style_Generations,
	variant: Button_Variant,
	look: Button_Look_Index,
	visual_state: Button_Visual_State,
	resolved_style: Button_Resolved_Style,
	opacity_target: f64,
	translation_target: Motion_Vector2,
	surface_mode: Style_Transition_Property_Mode,
	opacity_mode: Style_Transition_Property_Mode,
	translation_mode: Style_Transition_Property_Mode,
	surface_motion_owned: bool,
	opacity_motion_owned: bool,
	translation_motion_owned: bool,
	surface: Style_Transition_Color_Track,
	opacity: Style_Transition_Scalar_Track,
	translation: Style_Transition_Vector_Track,
}

style_transition_owner_value :: proc(owner: Motion_Retained_Owner) -> Style_Transition_Owner {
	if owner.style_transition == nil { return {} }
	return owner.style_transition^
}

style_transition_owner_ensure :: proc(rt: ^Runtime, owner: ^Motion_Retained_Owner) -> ^Style_Transition_Owner {
	if rt == nil || owner == nil { return nil }
	if owner.style_transition == nil {
		owner.style_transition = new(Style_Transition_Owner, allocator=rt.persistent_allocator)
	}
	return owner.style_transition
}

style_transition_owner_storage_release :: proc(rt: ^Runtime, owner: Node_ID) {
	if rt == nil || rt.motion_owners == nil { return }
	state, found := rt.motion_owners[owner]
	if !found || state.style_transition == nil { return }
	persistent_free_object(rt, state.style_transition)
	state.style_transition = nil
	rt.motion_owners[owner] = state
}

// Explicit motion and spring-backed styling share one retained response slot
// for a property. When an application retargets that slot, the style stops
// claiming ownership and adopts the neutral style multiplier/offset. The
// explicit response continues from the sampled value without a presentation
// discontinuity; future style changes follow the documented explicit-motion
// precedence rules.
style_transition_explicit_motion_relinquish :: proc(rt: ^Runtime, owner: Node_ID, property: Style_Transition_Property) {
	if rt == nil || rt.motion_owners == nil { return }
	state, found := rt.motion_owners[owner]
	if !found || state.style_transition == nil { return }
	style := state.style_transition^
	switch property {
	case .Surface:
		if style.surface_mode == .Motion && style.surface_motion_owned {
			style.surface = {}
			style.surface_mode = .None
			style.surface_motion_owned = false
		}
	case .Opacity:
		if style.opacity_mode == .Motion && style.opacity_motion_owned {
			style_transition_scalar_track_snap(&style.opacity, 1)
			style.opacity_mode = .Immediate
			style.opacity_motion_owned = false
		}
	case .Translation:
		if style.translation_mode == .Motion && style.translation_motion_owned {
			style_transition_vector_track_snap(&style.translation, {})
			style.translation_mode = .Immediate
			style.translation_motion_owned = false
		}
	case .None, .Multiple:
		return
	}
	state.style_transition^ = style
}

style_transition_state_visual_is_valid :: proc(visual: Button_State_Visual) -> bool {
	return (!visual.has_opacity || number_is_finite(visual.opacity) && visual.opacity >= 0 && visual.opacity <= 1) &&
		(!visual.has_translation || number_is_finite(visual.translation.x) && number_is_finite(visual.translation.y) &&
			abs(visual.translation.x) <= MOTION_TRANSLATION_COMPONENT_MAX &&
			abs(visual.translation.y) <= MOTION_TRANSLATION_COMPONENT_MAX)
}

style_transition_state_visuals_are_valid :: proc(visuals: Button_State_Visuals) -> bool {
	return style_transition_state_visual_is_valid(visuals.focused) &&
		style_transition_state_visual_is_valid(visuals.selected) &&
		style_transition_state_visual_is_valid(visuals.hovered) &&
		style_transition_state_visual_is_valid(visuals.pressed) &&
		style_transition_state_visual_is_valid(visuals.disabled)
}

style_transition_property_policies_are_valid :: proc(policies: Button_Property_Transitions) -> bool {
	return style_transition_is_valid(policies.surface) &&
		style_transition_is_valid(policies.opacity) &&
		style_transition_is_valid(policies.translation)
}

style_transition_state_policies_are_valid :: proc(policies: Button_State_Transitions) -> bool {
	return style_transition_property_policies_are_valid(policies.focused) &&
		style_transition_property_policies_are_valid(policies.selected) &&
		style_transition_property_policies_are_valid(policies.hovered) &&
		style_transition_property_policies_are_valid(policies.pressed) &&
		style_transition_property_policies_are_valid(policies.disabled)
}

style_transition_is_valid :: proc(transition: Style_Transition) -> bool {
	if transition.response == .Immediate { return transition.duration == 0 }
	if transition.response == .Spring { return motion_config_valid(transition.spring) }
	if transition.response != .Timed { return false }
	duration_ns := i64(transition.duration)
	return duration_ns >= 0 && u64(duration_ns) <= STYLE_TRANSITION_MAX_DURATION_NS &&
		(transition.easing == .Linear || transition.easing == .Ease)
}

style_transition_has_effect :: proc(transition: Style_Transition) -> bool {
	if !style_transition_is_valid(transition) { return false }
	return transition.response == .Spring ||
		transition.response == .Timed && transition.duration > 0
}

// style_transition_ease_sample evaluates output y for normalized input x.
// Ease is CSS cubic-bezier(0.25, 0.1, 0.25, 1); bounded bisection solves x.
style_transition_ease_sample :: proc(easing: Style_Transition_Easing, progress: f64) -> (value: f64, ok: bool) {
	if !number_is_finite(progress) || progress < 0 || progress > 1 { return 0, false }
	if easing == .Linear { return progress, true }
	if easing != .Ease { return 0, false }
	if progress == 0 || progress == 1 { return progress, true }
	low, high := f64(0), f64(1)
	for _ in 0..<32 {
		parameter := (low+high)*0.5
		x := style_transition_bezier(parameter, 0.25, 0.25)
		if x < progress { low = parameter } else { high = parameter }
	}
	parameter := (low+high)*0.5
	return style_transition_bezier(parameter, 0.1, 1), true
}

style_transition_bezier :: proc(parameter, first_control, second_control: f64) -> f64 {
	one_minus := 1-parameter
	return 3*one_minus*one_minus*parameter*first_control +
		3*one_minus*parameter*parameter*second_control + parameter*parameter*parameter
}

style_transition_segment_sample :: proc(segment: Style_Transition_Segment, at: Motion_Time) -> Style_Transition_Sample {
	if !number_is_finite(segment.start_mix) || !number_is_finite(segment.target_mix) ||
		segment.start_mix < 0 || segment.start_mix > 1 || segment.target_mix < 0 || segment.target_mix > 1 ||
		segment.duration_ns == 0 || segment.duration_ns > STYLE_TRANSITION_MAX_DURATION_NS ||
		(segment.easing != .Linear && segment.easing != .Ease) || i64(at) < i64(segment.start_time) {
		return {}
	}
	elapsed_ns := u64(i64(at))-u64(i64(segment.start_time))
	if elapsed_ns >= segment.duration_ns {
		return Style_Transition_Sample{mix=segment.target_mix, active=false, ok=true}
	}
	eased, ok := style_transition_ease_sample(segment.easing, f64(elapsed_ns)/f64(segment.duration_ns))
	if !ok { return {} }
	mix := segment.start_mix+(segment.target_mix-segment.start_mix)*eased
	if math.is_nan(mix) || math.is_inf(mix) { return {} }
	return Style_Transition_Sample{mix=clamp(mix, f64(0), f64(1)), active=true, ok=true}
}

style_transition_reversal_duration :: proc(full_duration_ns: u64, presented_mix, target_mix: f64) -> (duration_ns: u64, ok: bool) {
	if full_duration_ns == 0 || full_duration_ns > STYLE_TRANSITION_MAX_DURATION_NS ||
		!number_is_finite(presented_mix) || !number_is_finite(target_mix) ||
		presented_mix < 0 || presented_mix > 1 || target_mix < 0 || target_mix > 1 {
		return 0, false
	}
	remaining := abs(target_mix-presented_mix)
	if remaining == 0 { return 0, true }
	scaled := f64(full_duration_ns)*remaining
	if !number_is_finite(scaled) || scaled > f64(STYLE_TRANSITION_MAX_DURATION_NS) { return 0, false }
	duration_ns = u64(scaled)
	if duration_ns == 0 { duration_ns = 1 }
	return duration_ns, true
}

style_transition_color_track_snap :: proc(track: ^Style_Transition_Color_Track, target: Color) {
	if track == nil { return }
	track^ = Style_Transition_Color_Track{
		from=target, to=target, presented=target, adopted_target=target, initialized=true,
	}
}

style_transition_scalar_track_snap :: proc(track: ^Style_Transition_Scalar_Track, target: f64) {
	if track == nil { return }
	track^ = Style_Transition_Scalar_Track{
		from=target, to=target, presented=target, adopted_target=target, initialized=true,
	}
}

style_transition_vector_track_snap :: proc(track: ^Style_Transition_Vector_Track, target: Motion_Vector2) {
	if track == nil { return }
	track^ = Style_Transition_Vector_Track{
		from=target, to=target, presented=target, adopted_target=target, initialized=true,
	}
}

style_transition_color_track_sample :: proc(track: ^Style_Transition_Color_Track, at: Motion_Time) -> (Color, bool, bool) {
	if track == nil || !track.initialized { return {}, false, false }
	if !track.active { return track.presented, false, true }
	sample := style_transition_segment_sample(track.segment, at)
	if !sample.ok { return {}, false, false }
	if sample.mix == 0 { return track.from, sample.active, true }
	if sample.mix == 1 { return track.to, sample.active, true }
	return color_mix(track.from, track.to, f32(sample.mix)), sample.active, true
}

style_transition_scalar_track_sample :: proc(track: ^Style_Transition_Scalar_Track, at: Motion_Time) -> (f64, bool, bool) {
	if track == nil || !track.initialized { return 0, false, false }
	if !track.active { return track.presented, false, true }
	sample := style_transition_segment_sample(track.segment, at)
	if !sample.ok { return 0, false, false }
	return track.from+(track.to-track.from)*sample.mix, sample.active, true
}

style_transition_vector_track_sample :: proc(track: ^Style_Transition_Vector_Track, at: Motion_Time) -> (Motion_Vector2, bool, bool) {
	if track == nil || !track.initialized { return {}, false, false }
	if !track.active { return track.presented, false, true }
	sample := style_transition_segment_sample(track.segment, at)
	if !sample.ok { return {}, false, false }
	return Motion_Vector2{
		track.from.x+(track.to.x-track.from.x)*sample.mix,
		track.from.y+(track.to.y-track.from.y)*sample.mix,
	}, sample.active, true
}

style_transition_track_duration :: proc(policy: Style_Transition) -> (u64, bool) {
	if !style_transition_is_valid(policy) || policy.response != .Timed || policy.duration <= 0 { return 0, false }
	duration := i64(policy.duration)
	if duration <= 0 { return 0, false }
	return u64(duration), true
}

style_transition_track_segment :: proc(
	track_start_mix, target_mix: f64,
	policy: Style_Transition,
	at: Motion_Time,
	full_duration_ns: u64,
	shorten: bool,
) -> (Style_Transition_Segment, bool) {
	duration := full_duration_ns
	if shorten {
		reversed_duration, ok := style_transition_reversal_duration(full_duration_ns, track_start_mix, target_mix)
		if !ok { return {}, false }
		duration = reversed_duration
	}
	if duration == 0 { return {}, false }
	return Style_Transition_Segment{
		start_mix=track_start_mix,
		target_mix=target_mix,
		start_time=at,
		duration_ns=duration,
		easing=policy.easing,
	}, true
}

style_transition_color_track_target :: proc(
	track: ^Style_Transition_Color_Track,
	target: Color,
	policy: Style_Transition,
	at: Motion_Time,
	snap := false,
) -> bool {
	if track == nil { return false }
	if snap || !style_transition_has_effect(policy) || policy.response != .Timed {
		changed := !track.initialized || track.presented != target || track.active
		style_transition_color_track_snap(track, target)
		return changed
	}
	duration, valid := style_transition_track_duration(policy)
	if !valid { return false }
	if !track.initialized {
		style_transition_color_track_snap(track, target)
		return false
	}
	if target == track.adopted_target {
		presented, active, ok := style_transition_color_track_sample(track, at)
		if ok { track.presented, track.active = presented, active }
		return false
	}
	presented, _, ok := style_transition_color_track_sample(track, at)
	if !ok { return false }
	start_mix, goal_mix := f64(0), f64(1)
	shorten := false
	if target == track.from {
		goal_mix, shorten = 0, true
	} else if target == track.to {
		goal_mix, shorten = 1, true
	} else {
		track.from, track.to = presented, target
	}
	if !shorten { start_mix = 0 } else if track.active {
		sample := style_transition_segment_sample(track.segment, at)
		if !sample.ok { return false }
		start_mix = sample.mix
	} else if goal_mix == 0 { start_mix = 1 } else { start_mix = 0 }
	segment, segment_ok := style_transition_track_segment(start_mix, goal_mix, policy, at, duration, shorten)
	if !segment_ok {
		style_transition_color_track_snap(track, target)
		return true
	}
	track.segment = segment
	track.adopted_target = target
	track.presented = presented
	track.active = true
	return true
}

style_transition_scalar_track_target :: proc(
	track: ^Style_Transition_Scalar_Track,
	target: f64,
	policy: Style_Transition,
	at: Motion_Time,
	snap := false,
) -> bool {
	if track == nil { return false }
	if snap || !style_transition_has_effect(policy) || policy.response != .Timed {
		changed := !track.initialized || track.presented != target || track.active
		style_transition_scalar_track_snap(track, target)
		return changed
	}
	duration, valid := style_transition_track_duration(policy)
	if !valid || !number_is_finite(target) { return false }
	if !track.initialized { style_transition_scalar_track_snap(track, target); return false }
	if target == track.adopted_target {
		presented, active, ok := style_transition_scalar_track_sample(track, at)
		if ok { track.presented, track.active = presented, active }
		return false
	}
	presented, _, ok := style_transition_scalar_track_sample(track, at)
	if !ok { return false }
	start_mix, goal_mix := f64(0), f64(1)
	shorten := false
	if target == track.from { goal_mix, shorten = 0, true
	} else if target == track.to { goal_mix, shorten = 1, true
	} else { track.from, track.to = presented, target }
	if !shorten { start_mix = 0
	} else if track.active { sample := style_transition_segment_sample(track.segment, at); if !sample.ok { return false }; start_mix = sample.mix
	} else if goal_mix == 0 { start_mix = 1 }
	segment, segment_ok := style_transition_track_segment(start_mix, goal_mix, policy, at, duration, shorten)
	if !segment_ok { style_transition_scalar_track_snap(track, target); return true }
	track.segment, track.adopted_target, track.presented, track.active = segment, target, presented, true
	return true
}

style_transition_vector_track_target :: proc(
	track: ^Style_Transition_Vector_Track,
	target: Motion_Vector2,
	policy: Style_Transition,
	at: Motion_Time,
	snap := false,
) -> bool {
	if track == nil { return false }
	if snap || !style_transition_has_effect(policy) || policy.response != .Timed {
		changed := !track.initialized || track.presented != target || track.active
		style_transition_vector_track_snap(track, target)
		return changed
	}
	duration, valid := style_transition_track_duration(policy)
	if !valid || !number_is_finite(target.x) || !number_is_finite(target.y) { return false }
	if !track.initialized { style_transition_vector_track_snap(track, target); return false }
	if target == track.adopted_target {
		presented, active, ok := style_transition_vector_track_sample(track, at)
		if ok { track.presented, track.active = presented, active }
		return false
	}
	presented, _, ok := style_transition_vector_track_sample(track, at)
	if !ok { return false }
	start_mix, goal_mix := f64(0), f64(1)
	shorten := false
	if target == track.from { goal_mix, shorten = 0, true
	} else if target == track.to { goal_mix, shorten = 1, true
	} else { track.from, track.to = presented, target }
	if !shorten { start_mix = 0
	} else if track.active { sample := style_transition_segment_sample(track.segment, at); if !sample.ok { return false }; start_mix = sample.mix
	} else if goal_mix == 0 { start_mix = 1 }
	segment, segment_ok := style_transition_track_segment(start_mix, goal_mix, policy, at, duration, shorten)
	if !segment_ok { style_transition_vector_track_snap(track, target); return true }
	track.segment, track.adopted_target, track.presented, track.active = segment, target, presented, true
	return true
}

style_transition_validate_sample :: proc(style: Style_Transition_Owner, at: Motion_Time) -> Motion_Runtime_Status {
	if !style.initialized { return .Ok }
	if style.surface_mode == .Timed && style.surface.active {
		if sample := style_transition_segment_sample(style.surface.segment, at); !sample.ok { return .Invalid_Value }
	}
	if style.opacity_mode == .Timed && style.opacity.active {
		if sample := style_transition_segment_sample(style.opacity.segment, at); !sample.ok { return .Invalid_Value }
	}
	if style.translation_mode == .Timed && style.translation.active {
		if sample := style_transition_segment_sample(style.translation.segment, at); !sample.ok { return .Invalid_Value }
	}
	return .Ok
}

style_transition_sample :: proc(
	style: ^Style_Transition_Owner,
	at: Motion_Time,
) -> (
	changed: bool,
	active_properties: int,
	settled: bool,
	settled_property: Style_Transition_Property,
	diagnostic_mix: f64,
) {
	if style == nil || !style.initialized { return }
	diagnostic_mix = 1
	if style.surface_mode == .Timed && style.surface.active {
		was_active := style.surface.active
		presented, active, ok := style_transition_color_track_sample(&style.surface, at)
		if ok {
			changed = changed || presented != style.surface.presented
			style.surface.presented, style.surface.active = presented, active
			if active { active_properties += 1 }
			if was_active && !active {
				settled_property = .Multiple if settled else .Surface
				settled = true
				if sample := style_transition_segment_sample(style.surface.segment, at); sample.ok {
					diagnostic_mix = sample.mix
				}
			}
		}
	}
	if style.opacity_mode == .Timed && style.opacity.active {
		was_active := style.opacity.active
		presented, active, ok := style_transition_scalar_track_sample(&style.opacity, at)
		if ok {
			changed = changed || presented != style.opacity.presented
			style.opacity.presented, style.opacity.active = presented, active
			if active { active_properties += 1 }
			if was_active && !active {
				settled_property = .Multiple if settled else .Opacity
				settled = true
			}
		}
	}
	if style.translation_mode == .Timed && style.translation.active {
		was_active := style.translation.active
		presented, active, ok := style_transition_vector_track_sample(&style.translation, at)
		if ok {
			// Coming to rest rounds the translation to device pixels.
			changed = changed || presented != style.translation.presented || !active && presented != {}
			style.translation.presented, style.translation.active = presented, active
			if active { active_properties += 1 }
			if was_active && !active {
				settled_property = .Multiple if settled else .Translation
				settled = true
			}
		}
	}
	return
}

style_transition_activity :: proc(style: Style_Transition_Owner) -> int {
	active := 0
	if style.surface_mode == .Timed && style.surface.active { active += 1 }
	if style.opacity_mode == .Timed && style.opacity.active { active += 1 }
	if style.translation_mode == .Timed && style.translation.active { active += 1 }
	return active
}

style_transition_visible_change :: proc(style: Style_Transition_Owner) -> bool {
	return (style.surface_mode == .Timed || style.surface_mode == .Immediate) &&
		style.surface.initialized && style.surface.presented != style.resolved_style.surface ||
		(style.opacity_mode == .Timed || style.opacity_mode == .Immediate) &&
		style.opacity.initialized && style.opacity.presented != 1 ||
		(style.translation_mode == .Timed || style.translation_mode == .Immediate) &&
		style.translation.initialized && style.translation.presented != Motion_Vector2{}
}

style_transition_color_is_eligible :: proc(from, to: Button_Resolved_Style) -> bool {
	return from.surface.a == 1 && to.surface.a == 1 && from.material == MATERIAL_FLAT && to.material == MATERIAL_FLAT && from.text == to.text &&
		from.material == to.material && from.shape == to.shape && from.physical_height == to.physical_height
}

Button_Visual_State_Change :: enum u8 { None, Focused, Selected, Hovered, Pressed, Disabled }

style_transition_state_change :: proc(previous, next: Button_Visual_State) -> Button_Visual_State_Change {
	if previous.disabled != next.disabled { return .Disabled }
	if previous.pressed != next.pressed { return .Pressed }
	if previous.hovered != next.hovered { return .Hovered }
	if previous.selected != next.selected { return .Selected }
	if previous.focused != next.focused { return .Focused }
	return .None
}

style_transition_state_was_changed :: proc(
	previous, next: Button_Visual_State,
	change: Button_Visual_State_Change,
) -> bool {
	switch change {
	case .Disabled: return previous.disabled != next.disabled
	case .Pressed: return previous.pressed != next.pressed
	case .Hovered: return previous.hovered != next.hovered
	case .Selected: return previous.selected != next.selected
	case .Focused: return previous.focused != next.focused
	case .None: return false
	}
	return false
}

style_transition_policies_for_change :: proc(
	recipe: Button_Recipe,
	change: Button_Visual_State_Change,
) -> Button_Property_Transitions {
	switch change {
	case .Focused: return recipe.state_transitions.focused
	case .Selected: return recipe.state_transitions.selected
	case .Hovered:
		policies := recipe.state_transitions.hovered
		if policies.surface.response != .Immediate &&
			!style_transition_has_effect(policies.surface) &&
			style_transition_has_effect(recipe.hover_fill_transition) {
			policies.surface = recipe.hover_fill_transition
		}
		return policies
	case .Pressed: return recipe.state_transitions.pressed
	case .Disabled: return recipe.state_transitions.disabled
	case .None: return {}
	}
	return {}
}

style_transition_policy_for_property :: proc(
	recipe: Button_Recipe,
	previous, next: Button_Visual_State,
	property: Style_Transition_Property,
) -> Style_Transition {
	// When several states change together, each property takes the highest-
	// precedence changed state with an effective animation or an explicit
	// Immediate policy. The zero-value Timed policy is unspecified, so ordinary
	// unconfigured properties do not mask a lower changed state's policy.
	precedence := [5]Button_Visual_State_Change{.Disabled, .Pressed, .Hovered, .Selected, .Focused}
	for change in precedence {
		if !style_transition_state_was_changed(previous, next, change) { continue }
		policies := style_transition_policies_for_change(recipe, change)
		policy: Style_Transition
		switch property {
		case .Surface: policy = policies.surface
		case .Opacity: policy = policies.opacity
		case .Translation: policy = policies.translation
		case .None, .Multiple: continue
		}
		if policy.response == .Immediate || style_transition_has_effect(policy) { return policy }
	}
	return {}
}

style_transition_visual_targets :: proc(recipe: Button_Recipe, state: Button_Visual_State) -> (
	opacity: f64,
	translation: Motion_Vector2,
	has_opacity: bool,
	has_translation: bool,
) {
	opacity, translation = 1, {}
	visuals := recipe.state_visuals
	if visuals.focused.has_opacity || visuals.focused.has_translation {
		if state.focused {
			if visuals.focused.has_opacity { opacity, has_opacity = visuals.focused.opacity, true }
			if visuals.focused.has_translation { translation, has_translation = visuals.focused.translation, true }
		}
	}
	if state.selected {
		if visuals.selected.has_opacity { opacity, has_opacity = visuals.selected.opacity, true }
		if visuals.selected.has_translation { translation, has_translation = visuals.selected.translation, true }
	}
	if state.hovered {
		if visuals.hovered.has_opacity { opacity, has_opacity = visuals.hovered.opacity, true }
		if visuals.hovered.has_translation { translation, has_translation = visuals.hovered.translation, true }
	}
	if state.pressed {
		if visuals.pressed.has_opacity { opacity, has_opacity = visuals.pressed.opacity, true }
		if visuals.pressed.has_translation { translation, has_translation = visuals.pressed.translation, true }
	}
	if state.disabled {
		if visuals.disabled.has_opacity { opacity, has_opacity = visuals.disabled.opacity, true }
		if visuals.disabled.has_translation { translation, has_translation = visuals.disabled.translation, true }
	}
	has_opacity = style_transition_visual_property_exists(recipe, true)
	has_translation = style_transition_visual_property_exists(recipe, false)
	return opacity, translation, has_opacity, has_translation
}

style_transition_visual_property_exists :: proc(recipe: Button_Recipe, opacity: bool) -> bool {
	visuals := recipe.state_visuals
	if opacity {
		return visuals.focused.has_opacity || visuals.selected.has_opacity || visuals.hovered.has_opacity ||
			visuals.pressed.has_opacity || visuals.disabled.has_opacity
	}
	return visuals.focused.has_translation || visuals.selected.has_translation || visuals.hovered.has_translation ||
		visuals.pressed.has_translation || visuals.disabled.has_translation
}

style_transition_surface_requested :: proc(recipe: Button_Recipe) -> bool {
	return style_transition_has_effect(recipe.hover_fill_transition) ||
		style_transition_has_effect(recipe.state_transitions.focused.surface) ||
		style_transition_has_effect(recipe.state_transitions.selected.surface) ||
		style_transition_has_effect(recipe.state_transitions.hovered.surface) ||
		style_transition_has_effect(recipe.state_transitions.pressed.surface) ||
		style_transition_has_effect(recipe.state_transitions.disabled.surface)
}

style_transition_button_needs_owner :: proc(recipe: Button_Recipe) -> bool {
	return style_transition_surface_requested(recipe) ||
		style_transition_visual_property_exists(recipe, true) ||
		style_transition_visual_property_exists(recipe, false)
}

style_transition_surface_apply :: proc(
	owner: ^Motion_Retained_Owner,
	style: ^Style_Transition_Owner,
	target: Color,
	from_style: Button_Resolved_Style,
	to_style: Button_Resolved_Style,
	policy: Style_Transition,
	allow_motion: bool,
	at: Motion_Time,
) -> bool {
	if owner == nil || style == nil { return false }
	current_mode := style.surface_mode
	previously_presented := style.surface.presented
	if !style_transition_surface_requested_from_state(policy) || !allow_motion ||
		!style_transition_color_is_eligible(from_style, to_style) ||
		!style_transition_is_valid(policy) {
		if current_mode == .Motion && style.surface_motion_owned {
			owner.has_surface_color = false
			owner.surface_color_active = false
			style.surface_motion_owned = false
		}
		style_transition_color_track_snap(&style.surface, target)
		style.surface_mode = .Immediate
		return current_mode != .Immediate && current_mode != .None || previously_presented != target
	}
	if policy.response == .Spring {
		base := target
		initialized := owner.has_surface_color
		if current_mode == .Timed || current_mode == .Immediate { base = style.surface.presented; initialized = false }
		if initialized { base = owner.presented_surface_color }
		was_owned := owner.has_surface_color
		next, status := motion_color_response_set_target(
			owner.surface_color, initialized, base, target, policy.spring, .Settle, at,
		)
		if status != .Ok { return false }
		sample := motion_color_response_sample(next, target.a, at)
		if sample.status != .Ok { return false }
		owner.surface_color, owner.has_surface_color = next, true
		owner.presented_surface_color = sample.value
		owner.surface_color_sampled_at = at
		owner.surface_color_active = sample.active
		owner.surface_color_deadline_established = sample.deadline_established
		style.surface = {}
		style.surface_mode = .Motion
		style.surface_motion_owned = style.surface_motion_owned || !was_owned
		return true
	}
	base := style.surface.presented
	if current_mode == .Motion && owner.has_surface_color {
		base = owner.presented_surface_color
		if style.surface_motion_owned { owner.has_surface_color = false; owner.surface_color_active = false }
	}
	if !style.surface.initialized { style_transition_color_track_snap(&style.surface, base) }
	changed := style_transition_color_track_target(&style.surface, target, policy, at)
	style.surface_mode = .Timed
	style.surface_motion_owned = false
	return changed
}

// surface_requested is passed separately because the legacy hover-only field
// remains a valid opt-in even when the selected state has no policy of its own.
style_transition_surface_requested_from_state :: proc(policy: Style_Transition) -> bool {
	return style_transition_has_effect(policy)
}

style_transition_opacity_apply :: proc(
	owner: ^Motion_Retained_Owner,
	style: ^Style_Transition_Owner,
	target: f64,
	policy: Style_Transition,
	allow_motion: bool,
	at: Motion_Time,
) -> bool {
	if owner == nil || style == nil { return false }
	current_mode := style.opacity_mode
	if !allow_motion || !style_transition_is_valid(policy) || !style_transition_has_effect(policy) ||
		(policy.response == .Spring && owner.has_opacity && !style.opacity_motion_owned) {
		if current_mode == .Motion && style.opacity_motion_owned {
			owner.has_opacity = false; owner.opacity_active = false; owner.presented_opacity = 1
			style.opacity_motion_owned = false
		}
		changed := !style.opacity.initialized || style.opacity.presented != target || style.opacity.active
		style_transition_scalar_track_snap(&style.opacity, target)
		style.opacity_mode = .Immediate
		return changed
	}
	if policy.response == .Spring {
		base := f64(1)
		initialized := owner.has_opacity
		if current_mode == .Timed || current_mode == .Immediate { base, initialized = style.opacity.presented, false }
		if initialized { base = f64(owner.presented_opacity) }
		was_owned := owner.has_opacity
		next, status := motion_scalar_set_target(owner.opacity, initialized, base, target, policy.spring, .Settle, at)
		if status != .Ok { return false }
		sample := motion_scalar_sample(next, at)
		if sample.status != .Ok { return false }
		owner.opacity, owner.has_opacity = next, true
		owner.presented_opacity = motion_clamp_opacity(sample.value)
		owner.opacity_sampled_at = at
		owner.opacity_active = sample.active
		owner.opacity_deadline_established = sample.deadline_established
		style.opacity = {}
		style.opacity_mode = .Motion
		style.opacity_motion_owned = style.opacity_motion_owned || !was_owned
		return true
	}
	base := style.opacity.presented
	if current_mode == .Motion && owner.has_opacity {
		base = f64(owner.presented_opacity)
		if style.opacity_motion_owned {
			owner.has_opacity = false; owner.opacity_active = false; owner.presented_opacity = 1
		}
	}
	if !style.opacity.initialized { style_transition_scalar_track_snap(&style.opacity, base) }
	changed := style_transition_scalar_track_target(&style.opacity, target, policy, at)
	style.opacity_mode = .Timed
	style.opacity_motion_owned = false
	return changed
}

style_transition_translation_apply :: proc(
	owner: ^Motion_Retained_Owner,
	style: ^Style_Transition_Owner,
	target: Motion_Vector2,
	policy: Style_Transition,
	allow_motion: bool,
	at: Motion_Time,
) -> bool {
	if owner == nil || style == nil { return false }
	current_mode := style.translation_mode
	if !allow_motion || !style_transition_is_valid(policy) || !style_transition_has_effect(policy) ||
		(policy.response == .Spring && owner.has_translation && !style.translation_motion_owned) {
		if current_mode == .Motion && style.translation_motion_owned {
			owner.has_translation = false; owner.translation_active = false; owner.presented_translation = [2]f32{}
			style.translation_motion_owned = false
		}
		changed := !style.translation.initialized || style.translation.presented != target || style.translation.active
		style_transition_vector_track_snap(&style.translation, target)
		style.translation_mode = .Immediate
		return changed
	}
	if policy.response == .Spring {
		base := Motion_Vector2{}
		initialized := owner.has_translation
		if current_mode == .Timed || current_mode == .Immediate { base, initialized = style.translation.presented, false }
		if initialized { base = Motion_Vector2{f64(owner.presented_translation[0]), f64(owner.presented_translation[1])} }
		was_owned := owner.has_translation
		next, status := motion_translation_set_target(owner.translation, initialized, base, target, policy.spring, .Settle, at)
		if status != .Ok { return false }
		sample := motion_translation_sample(next, at)
		if sample.status != .Ok { return false }
		x, x_ok := motion_value_to_f32(sample.value.x)
		y, y_ok := motion_value_to_f32(sample.value.y)
		if !x_ok || !y_ok { return false }
		owner.translation, owner.has_translation = next, true
		owner.presented_translation = [2]f32{x, y}
		owner.translation_sampled_at = at
		owner.translation_active = sample.active
		owner.translation_deadline_established = sample.deadline_established
		style.translation = {}
		style.translation_mode = .Motion
		style.translation_motion_owned = style.translation_motion_owned || !was_owned
		return true
	}
	base := style.translation.presented
	if current_mode == .Motion && owner.has_translation {
		base = Motion_Vector2{f64(owner.presented_translation[0]), f64(owner.presented_translation[1])}
		if style.translation_motion_owned {
			owner.has_translation = false; owner.translation_active = false; owner.presented_translation = [2]f32{}
		}
	}
	if !style.translation.initialized { style_transition_vector_track_snap(&style.translation, base) }
	changed := style_transition_vector_track_target(&style.translation, target, policy, at)
	style.translation_mode = .Timed
	style.translation_motion_owned = false
	return changed
}

style_transition_button_update :: proc(
	rt: ^Runtime,
	node: ^Node,
	resolved: Button_Resolved_Style,
	visual_state: Button_Visual_State,
	drop_target_on := false,
) -> Color {
	if rt == nil || node == nil { return resolved.surface }
	recipe := style_button_recipe(rt, node.style_environment, node.button_variant, node.button_look)
	if !style_transition_button_needs_owner(recipe) {
		style_transition_owner_cancel(rt, node.id)
		return resolved.surface
	}
	state, status := motion_owner_begin(rt, node.id)
	if status != .Ok { return resolved.surface }
	owner := rt.motion_owners[node.id]
	style_storage := style_transition_owner_ensure(rt, &owner)
	if style_storage == nil { return resolved.surface }
	style := style_storage^
	opacity_target, translation_target, has_opacity, has_translation := style_transition_visual_targets(recipe, visual_state)
	key_changed := !style.initialized || style.environment != node.style_environment ||
		style.generations != node.style_generations || style.variant != node.button_variant || style.look != node.button_look
	state_change := .None if key_changed else style_transition_state_change(style.visual_state, visual_state)
	previous_state := style.visual_state
	surface_policy := style_transition_policy_for_property(recipe, previous_state, visual_state, .Surface)
	opacity_policy := style_transition_policy_for_property(recipe, previous_state, visual_state, .Opacity)
	translation_policy := style_transition_policy_for_property(recipe, previous_state, visual_state, .Translation)
	if state_change == .None && !key_changed && style.resolved_style != resolved {
		// Appearance changed without an interaction-state change. Theme/recipe
		// replacement is a new baseline and must not inherit the old trajectory.
		key_changed = true
	}
	allow_motion := rt.motion_clock_initialized && !drop_target_on &&
		!node.style_environment.accessibility.reduce_motion
	style_changed := key_changed
	if !style.initialized || style_changed {
		was_active := style_transition_activity(style) > 0 ||
			style.surface_motion_owned && owner.surface_color_active ||
			style.opacity_motion_owned && owner.opacity_active ||
			style.translation_motion_owned && owner.translation_active
		if style.surface_motion_owned { owner.has_surface_color = false; owner.surface_color_active = false }
		if style.opacity_motion_owned {
			owner.has_opacity = false
			owner.opacity_active = false
			owner.presented_opacity = 1
		}
		if style.translation_motion_owned {
			owner.has_translation = false
			owner.translation_active = false
			owner.presented_translation = [2]f32{}
		}
		style = Style_Transition_Owner{
			initialized=true,
			environment=node.style_environment,
			generations=node.style_generations,
			variant=node.button_variant,
			look=node.button_look,
			visual_state=visual_state,
			resolved_style=resolved,
			opacity_target=opacity_target,
			translation_target=translation_target,
		}
		if style_transition_surface_requested(recipe) {
			style_transition_color_track_snap(&style.surface, resolved.surface)
			style.surface_mode = .Immediate
		}
		if style_transition_visual_property_exists(recipe, true) {
			style_transition_scalar_track_snap(&style.opacity, opacity_target)
			style.opacity_mode = .Immediate
		}
		if style_transition_visual_property_exists(recipe, false) {
			style_transition_vector_track_snap(&style.translation, translation_target)
			style.translation_mode = .Immediate
		}
		style_storage^ = style
		rt.motion_owners[node.id] = owner
		if was_active && node.style_environment.accessibility.reduce_motion {
			style_transition_diagnostic_record(
				rt, node.id, .Style_Transition_Snap, .Style_Transition_Accessibility_Preference,
				0, visual_state, .Multiple, .Timed,
			)
		}
		return resolved.surface
	}

	if state_change != .None {
		force_snap := !allow_motion
		if style_transition_surface_requested(recipe) &&
			(!style.surface.initialized || resolved.surface != style.surface.adopted_target) {
			policy := surface_policy
			changed := style_transition_surface_apply(
				&owner, &style, resolved.surface, style.resolved_style, resolved, policy,
				allow_motion && !force_snap &&
				(!owner.has_surface_color || style.surface_motion_owned) &&
				!node.style_environment.accessibility.increased_contrast &&
					!node.style_environment.accessibility.differentiate_without_color,
				rt.motion_time,
			)
			if changed {
				mix := f64(1)
				active := style.surface_mode == .Timed && style.surface.active ||
					style.surface_mode == .Motion && style.surface_motion_owned && owner.surface_color_active
				duration_ns := u64(i64(policy.duration)) if policy.response == .Timed && policy.duration > 0 else 0
				if style.surface_mode == .Timed && style.surface.active {
					mix = style.surface.segment.start_mix
					duration_ns = style.surface.segment.duration_ns
				}
				if active || style_transition_has_effect(policy) {
					kind := Motion_Diagnostic_Kind.Style_Transition_Snap
					if active { kind = .Style_Transition_Retarget } else { duration_ns = 0 }
					style_transition_diagnostic_record(
						rt, node.id, kind,
						.Style_Transition_Interaction_State, mix, visual_state, .Surface,
						policy.response, duration_ns,
					)
				}
			}
		}
		if has_opacity {
			if !style.opacity.initialized || opacity_target != style.opacity.adopted_target {
				changed := style_transition_opacity_apply(&owner, &style, opacity_target, opacity_policy,
					allow_motion && !force_snap, rt.motion_time)
				if changed && (style.opacity_mode == .Timed && style.opacity.active ||
					style.opacity_mode == .Motion && style.opacity_motion_owned && owner.opacity_active) {
					mix := style.opacity.segment.start_mix if style.opacity_mode == .Timed else 1
					duration_ns := style.opacity.segment.duration_ns if style.opacity_mode == .Timed else 0
					style_transition_diagnostic_record(rt, node.id, .Style_Transition_Retarget,
						.Style_Transition_Interaction_State, mix, visual_state, .Opacity,
						opacity_policy.response, duration_ns)
				}
			}
		} else if style.opacity_mode != .None {
			style.opacity_mode = .None
			style.opacity = {}
		}
		if has_translation {
			if !style.translation.initialized || translation_target != style.translation.adopted_target {
				changed := style_transition_translation_apply(&owner, &style, translation_target, translation_policy,
					allow_motion && !force_snap, rt.motion_time)
				if changed && (style.translation_mode == .Timed && style.translation.active ||
					style.translation_mode == .Motion && style.translation_motion_owned && owner.translation_active) {
					mix := style.translation.segment.start_mix if style.translation_mode == .Timed else 1
					duration_ns := style.translation.segment.duration_ns if style.translation_mode == .Timed else 0
					style_transition_diagnostic_record(rt, node.id, .Style_Transition_Retarget,
						.Style_Transition_Interaction_State, mix, visual_state, .Translation,
						translation_policy.response, duration_ns)
				}
			}
		} else if style.translation_mode != .None {
			style.translation_mode = .None
			style.translation = {}
		}
	} else {
		// Keep a stable style owner from following accidental cache mutations.
		// A genuine theme replacement changes the style generation above.
		if has_opacity && style.opacity_target != opacity_target {
			style_transition_opacity_apply(&owner, &style, opacity_target, {}, false, rt.motion_time)
		}
		if has_translation && style.translation_target != translation_target {
			style_transition_translation_apply(&owner, &style, translation_target, {}, false, rt.motion_time)
		}
	}
	style.visual_state = visual_state
	style.resolved_style = resolved
	style.opacity_target, style.translation_target = opacity_target, translation_target
	style.initialized = true
	style_storage^ = style
	rt.motion_owners[node.id] = owner
	if style.surface_mode == .Timed && style.surface.initialized { return style.surface.presented }
	return resolved.surface
}

style_transition_diagnostic_record :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	kind: Motion_Diagnostic_Kind,
	reason: Motion_Diagnostic_Reason,
	mix: f64,
	visual_state: Button_Visual_State,
	property: Style_Transition_Property,
	response: Style_Transition_Response,
	duration_ns: u64 = 0,
) {
	diagnostics := motion_diagnostics_ensure(rt)
	if diagnostics == nil { return }
	diagnostics.revision += 1
	diagnostics.sequence += 1
	event := Motion_Diagnostic_Event{
		sequence=diagnostics.sequence,
		time=rt.motion_time,
		clock_source=rt.motion_clock_source,
		kind=kind,
		reason=reason,
		owner=motion_diagnostics_owner_snapshot(rt, owner),
		style_transition_sample=true,
		style_transition_property=property,
		style_transition_response=response,
		style_transition_visual_state=visual_state,
		style_transition_mix=mix,
		style_transition_target_hovered=visual_state.hovered,
		style_transition_duration_ns=duration_ns,
		repeat_count=1,
	}
	diagnostics.events[diagnostics.next] = event
	diagnostics.next = (diagnostics.next+1) % MOTION_DIAGNOSTIC_EVENT_CAPACITY
	if diagnostics.count < MOTION_DIAGNOSTIC_EVENT_CAPACITY { diagnostics.count += 1 }
	else { diagnostics.stats.trace_evictions += 1 }
	#partial switch kind {
	case .Style_Transition_Retarget: diagnostics.stats.style_transition_retargets += 1
	case .Style_Transition_Settled: diagnostics.stats.style_transition_settlements += 1
	case .Style_Transition_Snap: diagnostics.stats.style_transition_snaps += 1
	}
}

style_transition_owner_cancel :: proc(rt: ^Runtime, owner: Node_ID) {
	if rt == nil || rt.motion_owners == nil { return }
	state, found := rt.motion_owners[owner]
	if !found || state.style_transition == nil { return }
	style := state.style_transition^
	visible_change := style_transition_visible_change(style)
	if style.surface_motion_owned { state.has_surface_color = false; state.surface_color_active = false }
	if style.opacity_motion_owned { state.has_opacity = false; state.opacity_active = false; state.presented_opacity = 1 }
	if style.translation_motion_owned { state.has_translation = false; state.translation_active = false; state.presented_translation = [2]f32{} }
	rt.motion_owners[owner] = state
	style_transition_owner_storage_release(rt, owner)
	if visible_change { motion_request_presentation(rt, "button style transition owner cancelled", owner) }
}

style_transition_request_owner_paint :: proc(rt: ^Runtime, owner: Node_ID) {
	node, found := rt.nodes[owner]
	if !found || node == nil || !node.active || !node.present { return }
	dirty_set(&node.dirty, .Paint, true)
	dirty_set(&node.dirty, .Composite, true)
	queue_paint(rt, owner)
}
