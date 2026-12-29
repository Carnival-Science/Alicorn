package alicorn

// Layout continuity (#143) is an opt-in, target-first FLIP. Layout solves the
// new target exactly once; the runtime then compares each direct child of a
// declared scope with where it was in the previous commit and turns the
// difference into a decaying paint translation. Nothing here feeds back into
// measurement, allocation, hit testing or accessibility bounds.
//
// The supported class is deliberately narrow: a child that keeps its retained
// identity, parent and size, and moves because an application description
// committed a new order or membership. Everything else snaps.

// Logical units. Layout quantizes extents, so a size is "unchanged" within half
// a unit while a position must move by more than rounding noise to animate.
MOTION_CONTINUITY_POSITION_EPSILON :: f32(0.01)
MOTION_CONTINUITY_SIZE_EPSILON :: f32(0.5)

// Position is expressed in the scope's content space, so scrolling the scope
// or moving the scope itself never reads as movement of a child.
Motion_Continuity_Anchor :: struct {
	scope: Node_ID,
	position: [2]f32,
	size: [2]f32,
	// Right-to-left scopes anchor to their right edge, where their content
	// starts, so a growing scope does not displace its existing children.
	right_anchored: bool,
}

// Motion_Continuity_Resized is what a child does that changes size while it
// moves. Snap goes to the new place at once. Slide paints the new size, which
// layout has already solved, on its way from the old top left corner.
Motion_Continuity_Resized :: enum u8 { Snap, Slide }

Motion_Continuity_Scope :: struct {
	resized: Motion_Continuity_Resized,
	declared: bool,
	source: Source_Site,
}

Motion_Continuity_State :: struct {
	scopes: map[Node_ID]Motion_Continuity_Scope,
	anchors: map[Node_ID]Motion_Continuity_Anchor,
	viewport: Rect,
}

// motion_continuity_declare opts the direct children of one container into
// layout continuity. Declare it each time the container is described;
// describing the container without it ends the scope. A memoized subtree that
// is not re-described keeps its previous declaration.
motion_continuity_declare :: proc(
	rt: ^Runtime, scope: Node_ID, resized := Motion_Continuity_Resized.Snap, loc := #caller_location,
) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	source := Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion continuity"}
	if !rt.frame_open {
		motion_diagnostic_record(rt, .Failure, scope, .Description_Required, source, trace_current_cause(rt), coalesce=true)
		return .Description_Required
	}
	if scope == 0 {
		motion_diagnostic_record(rt, .Failure, scope, .Invalid_Owner, source, trace_current_cause(rt), coalesce=true)
		return .Invalid_Owner
	}
	if _, described := rt.seen[scope]; !described {
		motion_diagnostic_record(rt, .Failure, scope, .Owner_Not_Described, source, trace_current_cause(rt), coalesce=true)
		return .Owner_Not_Described
	}
	if rt.motion_continuity == nil {
		state := new(Motion_Continuity_State, allocator=rt.persistent_allocator)
		state.scopes = make(map[Node_ID]Motion_Continuity_Scope, allocator=rt.persistent_allocator)
		state.anchors = make(map[Node_ID]Motion_Continuity_Anchor, allocator=rt.persistent_allocator)
		state.viewport = rt.viewport
		rt.motion_continuity = state
	}
	rt.motion_continuity.scopes[scope] = Motion_Continuity_Scope{declared=true, resized=resized, source=source}
	return .Ok
}

@(private)
motion_continuity_destroy :: proc(rt: ^Runtime) {
	if rt == nil || rt.motion_continuity == nil { return }
	delete(rt.motion_continuity.scopes)
	delete(rt.motion_continuity.anchors)
	free(rt.motion_continuity, rt.persistent_allocator)
	rt.motion_continuity = nil
}

@(private)
motion_continuity_retire_node :: proc(rt: ^Runtime, id: Node_ID) {
	if rt == nil || rt.motion_continuity == nil { return }
	delete_key(&rt.motion_continuity.scopes, id)
	delete_key(&rt.motion_continuity.anchors, id)
}

@(private)
motion_continuity_anchor :: proc(scope, child: ^Node, right_anchored: bool) -> Motion_Continuity_Anchor {
	x := child.bounds.x-scope.bounds.x+scope.scroll_offset_x
	if right_anchored {
		// A Row places RTL content from the right and scrolls it that way; a
		// Column scrolls its cross axis from the left in both directions.
		scroll := scope.scroll_offset_x if scope.style.direction == .Row else -scope.scroll_offset_x
		x = (scope.bounds.x+scope.bounds.w)-(child.bounds.x+child.bounds.w)+scroll
	}
	return Motion_Continuity_Anchor{
		scope=scope.id,
		position={x, child.bounds.y-scope.bounds.y+scope.scroll_offset_y},
		size={child.bounds.w, child.bounds.h},
		right_anchored=right_anchored,
	}
}

@(private)
motion_continuity_direct_manipulation :: proc(rt: ^Runtime) -> bool {
	if rt.scrollbar_drag_node != 0 { return true }
	captured, found := rt.nodes[rt.captured_node]
	return found && captured != nil && (captured.kind == .Split_Handle || captured.kind == .Slider)
}

// motion_continuity_sync runs after every retained layout solve. Only an
// application description (`commit`) may start movement: retained-only layout,
// a viewport change, or an active splitter, slider or scrollbar drag re-anchors the
// children without animating so content never lags behind direct manipulation.
@(private)
motion_continuity_sync :: proc(rt: ^Runtime, commit: bool) {
	if rt == nil || rt.motion_continuity == nil { return }
	state := rt.motion_continuity
	blocked := Motion_Diagnostic_Reason.None
	if !commit {
		blocked = .Continuity_Retained_Layout
	} else if state.viewport != rt.viewport {
		blocked = .Continuity_Viewport_Changed
	} else if motion_continuity_direct_manipulation(rt) {
		blocked = .Continuity_Direct_Manipulation
	}
	state.viewport = rt.viewport
	if len(state.scopes) == 0 { return }

	ended := make([dynamic]Node_ID, allocator=rt.scratch_allocator)
	defer delete(ended)
	for scope_id, &scope in state.scopes {
		node, found := rt.nodes[scope_id]
		if !found || node == nil || !node.active {
			append(&ended, scope_id)
			continue
		}
		if commit {
			_, described := rt.seen[scope_id]
			if described && !scope.declared {
				append(&ended, scope_id)
				continue
			}
			scope.declared = false
		}
		stopped := blocked
		if commit && stopped == .None && motion_is_cut(rt, scope_id) { stopped = .Continuity_Cut }
		motion_continuity_sync_scope(rt, node, scope.source, stopped, scope.resized)
	}
	for scope_id in ended {
		if node, found := rt.nodes[scope_id]; found && node != nil {
			for child_id in node.children {
				motion_continuity_snap(rt, child_id, .Continuity_Scope_Ended, {})
				delete_key(&state.anchors, child_id)
			}
		}
		delete_key(&state.scopes, scope_id)
	}
}

@(private)
motion_continuity_sync_scope :: proc(
	rt: ^Runtime,
	scope: ^Node,
	source: Source_Site,
	blocked: Motion_Diagnostic_Reason,
	resize_policy: Motion_Continuity_Resized,
) {
	state := rt.motion_continuity
	right_anchored := layout_effective_writing_direction(rt, scope) == .Right_To_Left
	for child_id in scope.children {
		child, found := rt.nodes[child_id]
		if !found || child == nil || !child.active || !child.present {
			delete_key(&state.anchors, child_id)
			continue
		}
		next := motion_continuity_anchor(scope, child, right_anchored)
		previous, anchored := state.anchors[child_id]
		state.anchors[child_id] = next
		// A newly realized, reparented or direction-flipped child has no
		// comparable previous position. It appears at its target.
		if !anchored || previous.scope != scope.id || previous.right_anchored != right_anchored {
			motion_continuity_snap(rt, child_id, .Continuity_Reidentified, source)
			continue
		}
		delta := [2]f32{previous.position[0]-next.position[0], previous.position[1]-next.position[1]}
		if right_anchored { delta[0] = -delta[0] }
		moved := abs(delta[0]) > MOTION_CONTINUITY_POSITION_EPSILON || abs(delta[1]) > MOTION_CONTINUITY_POSITION_EPSILON
		resized := abs(previous.size[0]-next.size[0]) > MOTION_CONTINUITY_SIZE_EPSILON ||
			abs(previous.size[1]-next.size[1]) > MOTION_CONTINUITY_SIZE_EPSILON
		// Accessibility and disabled state apply to movement already in flight,
		// not only to the next displacement.
		if child.style_environment.accessibility.reduce_motion {
			motion_continuity_snap(rt, child_id, .Continuity_Reduced_Motion, source, record=moved)
			continue
		}
		if child.disabled {
			motion_continuity_snap(rt, child_id, .Continuity_Disabled, source, record=moved)
			continue
		}
		// A translation cannot truthfully represent changed content: wrapping,
		// elision and surface shape already belong to the new size. Sliding is
		// for scopes that say their children read well at the new size at once.
		if resized && resize_policy == .Snap {
			motion_continuity_snap(rt, child_id, .Continuity_Size_Changed, source, record=moved)
			continue
		}
		if !moved { continue }
		if blocked != .None {
			// Movement already in flight keeps decaying relative to the new
			// target; only the new displacement is dropped.
			motion_diagnostic_record(rt, .Continuity_Snap, child_id, source=source,
				cause=trace_current_cause(rt), reason=blocked, coalesce=true)
			continue
		}
		motion_continuity_displace(rt, child, delta, source)
	}
}

// motion_continuity_displace moves the presented position by `delta` while
// leaving the translation target and current velocity alone, so the child stays
// where it was visible and then converges on its new layout position.
@(private)
motion_continuity_displace :: proc(rt: ^Runtime, child: ^Node, delta: [2]f32, source: Source_Site) {
	cause := trace_current_cause(rt)
	if !rt.motion_clock_initialized {
		motion_diagnostic_record(rt, .Failure, child.id, .Clock_Unavailable, source, cause, coalesce=true)
		return
	}
	policy := style_theme_motion_policy(rt, child.style_environment.theme)
	if !motion_theme_policy_valid(policy) {
		motion_diagnostic_record(rt, .Failure, child.id, .Invalid_Configuration, source, cause, coalesce=true)
		return
	}
	existing, existed := rt.motion_owners[child.id]
	// Owner_Limit records its own diagnostic and leaves the child at its target.
	if _, status := motion_owner_begin(rt, child.id); status != .Ok { return }
	owner := rt.motion_owners[child.id]
	if existed {
		// motion_owner_begin takes the record for a new holder. Moving it again
		// does not change who releases it.
		owner.continuity_owned, owner.presence_owned = existing.continuity_owned, existing.presence_owned
	}
	current := Motion_Translation_Sample{}
	target := Motion_Vector2{}
	if owner.has_translation {
		current = motion_translation_sample(owner.translation, rt.motion_time)
		if current.status != .Ok { return }
		target = Motion_Vector2{owner.translation.x.target, owner.translation.y.target}
	}
	from := Motion_Vector2{current.value.x+f64(delta[0]), current.value.y+f64(delta[1])}
	next, kernel_status := motion_translation_create(from, target, current.velocity, policy.translation, rt.motion_time)
	if kernel_status != .Ok {
		motion_diagnostic_record(rt, .Failure, child.id, motion_runtime_status(kernel_status), source, cause, coalesce=true)
		return
	}
	sample := motion_translation_sample(next, rt.motion_time)
	if sample.status != .Ok { return }
	x, x_ok := motion_value_to_f32(sample.value.x)
	y, y_ok := motion_value_to_f32(sample.value.y)
	if !x_ok || !y_ok { return }
	if !owner.continuity {
		owner.continuity_clip_policy = owner.clip_policy
		// A record created only to carry this movement is released once it
		// settles, so a settled scope holds no motion owners.
		owner.continuity_owned = !existed || existing.continuity_owned
	}
	owner.continuity = true
	// The child's own clip travels with it; ancestor clips stay where layout
	// put them.
	owner.clip_policy = .Follow_Visual
	owner.translation = next
	owner.has_translation = true
	owner.presented_translation = {x, y}
	owner.translation_sampled_at = rt.motion_time
	owner.translation_active = sample.active
	owner.translation_deadline_established = sample.deadline_established
	owner.intent = .Settle
	owner.source = source
	owner.cause = cause
	// A movement already within settle tolerance never becomes active, so no
	// host tick would arrive to release it.
	if !sample.active && motion_continuity_conclude(&owner) {
		delete_key(&rt.motion_owners, child.id)
	} else {
		rt.motion_owners[child.id] = owner
	}
	motion_request_presentation(rt, "layout continuity displaced a moved child", child.id)
	motion_diagnostic_record(rt, .Continuity_Shift, child.id, source=source, cause=cause,
		detail_value=Motion_Vector2{f64(delta[0]), f64(delta[1])})
}

// motion_continuity_conclude ends continuity bookkeeping on an owner whose
// translation has come to rest. The caller stores the state and releases the
// record when `release` is true.
@(private)
motion_continuity_conclude :: proc(state: ^Motion_Retained_Owner) -> (release: bool) {
	if state == nil || !state.continuity { return false }
	state.continuity = false
	if state.clip_policy == .Follow_Visual { state.clip_policy = state.continuity_clip_policy }
	release = state.continuity_owned && !state.has_opacity && !state.has_surface_color &&
		state.style_transition == nil &&
		state.translation.x.target == 0 && state.translation.y.target == 0
	state.continuity_owned = false
	return release
}

// motion_continuity_snap drops movement this feature introduced and presents
// the owner at its translation target. Other motion on the owner is untouched.
@(private)
motion_continuity_snap :: proc(
	rt: ^Runtime,
	id: Node_ID,
	reason: Motion_Diagnostic_Reason,
	source: Source_Site,
	record := false,
) {
	owner, found := rt.motion_owners[id]
	in_flight := found && owner.continuity
	if in_flight {
		target := Motion_Vector2{owner.translation.x.target, owner.translation.y.target}
		next, status := motion_translation_snap(owner.translation, target, rt.motion_time)
		if status != .Ok { return }
		x, x_ok := motion_value_to_f32(target.x)
		y, y_ok := motion_value_to_f32(target.y)
		if !x_ok || !y_ok { return }
		owner.translation = next
		owner.presented_translation = {x, y}
		owner.translation_sampled_at = rt.motion_time
		owner.translation_active = false
		owner.translation_deadline_established = true
	}
	if record || in_flight {
		motion_diagnostic_record(rt, .Continuity_Snap, id, source=source,
			cause=trace_current_cause(rt), reason=reason, coalesce=true)
	}
	if !in_flight { return }
	if motion_continuity_conclude(&owner) {
		delete_key(&rt.motion_owners, id)
	} else {
		rt.motion_owners[id] = owner
	}
	motion_request_presentation(rt, "layout continuity snapped to target", id)
}
