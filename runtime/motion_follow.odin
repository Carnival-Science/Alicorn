package alicorn

import "core:math"

// A followed value (#145) is one that is worked out from the time: where a sound
// is that plays, or how far something is that goes at a steady rate. Its clock is
// the application's. It says where the value was and how long ago, and Alicorn
// places the node for each frame, without another description.
//
// It is what is so, not decoration: it goes on with reduced motion.

// Motion_Source is a value and how it goes on. Its unit is the application's.
Motion_Source :: struct {
	position: f64,
	// How long before now it was there, by the clock it runs on.
	age_ns: i64,
	// In units each second.
	rate: f64,
	playing: bool,
	// It stays between these, or goes round from the last to the first. No limits
	// where the last is not after the first.
	first, last: f64,
	loops: bool,
}

// A source is read anew all the time, each time a little off. A difference this
// small, in seconds, is spread over MOTION_FOLLOW_CORRECTION_NS, so that it does
// not show. A larger one is somewhere else to be, and shows at once.
MOTION_FOLLOW_CORRECTION_MAX :: f64(0.05)
MOTION_FOLLOW_CORRECTION_NS :: i64(200_000_000)
// In widths of the node. Farther out it is not in view.
MOTION_FOLLOW_MAX_WIDTHS :: f64(3)

@(private)
Motion_Follow :: struct {
	source: Motion_Source,
	at: Motion_Time,
	from, to: f64,
	inset: f32,
	correction: f64,
	value: f64,
	offset: f32, // logical, on whole device pixels
	active, fresh: bool,
}

@(private)
Motion_Follow_State :: struct {
	follows: map[Node_ID]Motion_Follow,
}

// motion_source_value is where the source is `later_ns` from now. Use it for what
// is described from the same source, such as the time in figures.
motion_source_value :: proc(source: Motion_Source, later_ns: i64 = 0) -> f64 {
	value := source.position
	if source.playing { value += source.rate*(f64(source.age_ns)+f64(later_ns))/1e9 }
	length := source.last-source.first
	if length <= 0 { return value }
	if source.loops && source.playing {
		if source.rate >= 0 && value < source.first { return value } // on its way there
		return source.first+math.mod(math.mod(value-source.first, length)+length, length)
	}
	return clamp(value, source.first, source.last)
}

@(private)
motion_follow_value :: proc(f: Motion_Follow, at: Motion_Time) -> f64 {
	since := i64(at)-i64(f.at)
	value := motion_source_value(f.source, since)
	if f.correction == 0 || since >= MOTION_FOLLOW_CORRECTION_NS { return value }
	value += f.correction*(1-f64(max(0, since))/f64(MOTION_FOLLOW_CORRECTION_NS))
	length := f.source.last-f.source.first
	if length <= 0 { return value }
	if f.source.loops { return f.source.first+math.mod(math.mod(value-f.source.first, length)+length, length) }
	return clamp(value, f.source.first, f.source.last)
}

@(private)
motion_follow_active :: proc(f: Motion_Follow, value: f64) -> bool {
	if !f.source.playing || f.source.rate == 0 { return false }
	if f.source.last <= f.source.first || f.source.loops { return true }
	return value < f.source.last if f.source.rate > 0 else value > f.source.first
}

// motion_follow_declare moves a node to the right by its own width, less an inset
// on each side, while the source goes from `from` to `to`. Declare it each time the
// node is described, also while the source stands still. Only what is painted
// moves; layout, input and accessibility stay.
motion_follow_declare :: proc(
	rt: ^Runtime, id: Node_ID, source: Motion_Source, from, to: f64, inset: f32 = 0, loc := #caller_location,
) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	site := Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion follow"}
	status := Motion_Runtime_Status.Ok
	if !rt.frame_open {
		status = .Description_Required
	} else if id == 0 {
		status = .Invalid_Owner
	} else if _, described := rt.seen[id]; !described {
		status = .Owner_Not_Described
	} else if !motion_follow_numbers_valid(source, from, to, inset) {
		status = .Invalid_Value
	} else if !rt.motion_clock_initialized && source.playing {
		status = .Clock_Unavailable
	}
	state := rt.motion_follow
	if status == .Ok && (state == nil || id not_in state.follows && len(state.follows) >= MOTION_RETAINED_MAX_OWNERS) {
		if state == nil {
			state = new(Motion_Follow_State, allocator=rt.persistent_allocator)
			state.follows = make(map[Node_ID]Motion_Follow, allocator=rt.persistent_allocator)
			rt.motion_follow = state
		} else {
			status = .Owner_Limit
		}
	}
	if status != .Ok {
		motion_diagnostic_record(rt, .Failure, id, status, site, trace_current_cause(rt), coalesce=true)
		return status
	}
	next := Motion_Follow{source=source, at=rt.motion_time, from=from, to=to, inset=inset, fresh=true}
	if before, found := state.follows[id]; found {
		next.fresh, next.offset = before.fresh, before.offset
		if before.source.playing && source.playing && before.source.rate == source.rate && before.source.loops == source.loops &&
			before.source.first == source.first && before.source.last == source.last {
			off := motion_follow_value(before, rt.motion_time)-motion_source_value(source)
			length := source.last-source.first
			if source.loops && length > 0 { off -= math.round(off/length)*length }
			if abs(off) <= abs(source.rate)*MOTION_FOLLOW_CORRECTION_MAX { next.correction = off }
		}
	}
	next.value = motion_follow_value(next, rt.motion_time)
	next.active = motion_follow_active(next, next.value)
	state.follows[id] = next
	return .Ok
}

@(private)
motion_follow_numbers_valid :: proc(source: Motion_Source, from, to: f64, inset: f32) -> bool {
	for value in ([?]f64{source.position, source.rate, source.first, source.last, from, to, f64(inset)}) {
		if !number_is_finite(value) || abs(value) > 1e12 { return false }
	}
	return from != to && abs(source.age_ns) < 1_000_000_000_000_000
}

// motion_follow_state is where a followed node is shown to be, in the unit of its
// source, how far that is from its place in the layout, and whether it goes on.
motion_follow_state :: proc(rt: ^Runtime, id: Node_ID) -> (value: f64, offset: f32, active, found: bool) {
	if rt == nil || rt.motion_follow == nil { return }
	f := rt.motion_follow.follows[id] or_return
	return f.value, f.offset, f.active, true
}

@(private)
motion_follow_offset :: proc(rt: ^Runtime, node: ^Node, f: Motion_Follow) -> f32 {
	widths := clamp((f.value-f.from)/(f.to-f.from), -MOTION_FOLLOW_MAX_WIDTHS, MOTION_FOLLOW_MAX_WIDTHS)
	x := f32(widths*f64(max(0, node.bounds.w-2*f.inset)))
	return translation_snap({x, 0}, rt.presentation_scale_x, rt.presentation_scale_y)[0]
}

@(private)
motion_follow_place :: proc(rt: ^Runtime, id: Node_ID, f: ^Motion_Follow) -> (changed: bool) {
	node, found := rt.nodes[id]
	if !found || node == nil || !node.active || !node.present { return false }
	offset := motion_follow_offset(rt, node, f^)
	if offset == f.offset && !f.fresh { return false }
	f.offset, f.fresh = offset, false
	motion_queue_composition(rt, id)
	presentation_output_mark_node_dirty(rt, id)
	return true
}

// motion_follow_sync places the nodes for a layout that may have changed. At a
// commit it also forgets those that were declared but never came to be.
@(private)
motion_follow_sync :: proc(rt: ^Runtime, commit: bool) {
	if rt.motion_follow == nil { return }
	gone: [MOTION_RETAINED_MAX_OWNERS]Node_ID
	count := 0
	changed := false
	for id, &f in rt.motion_follow.follows {
		if commit {
			if node, found := rt.nodes[id]; !found || node == nil || !node.active {
				gone[count] = id
				count += 1
				continue
			}
		}
		if motion_follow_place(rt, id, &f) { changed = true }
	}
	for id in gone[:count] { delete_key(&rt.motion_follow.follows, id) }
	if changed { motion_request_presentation(rt, "a followed value was placed") }
}

@(private)
motion_follow_tick :: proc(rt: ^Runtime, at: Motion_Time, result: ^Motion_Tick_Result) {
	if rt.motion_follow == nil { return }
	changed := false
	for id, &f in rt.motion_follow.follows {
		if !f.active { continue }
		f.value = motion_follow_value(f, at)
		f.active = motion_follow_active(f, f.value)
		if motion_follow_place(rt, id, &f) {
			result.changed_owners += 1
			changed = true
		}
		if f.active {
			result.active_owners += 1
			result.active_properties += 1
		}
	}
	if changed { motion_request_presentation(rt, "a followed value was sampled") }
}

@(private)
motion_follow_activity :: proc(rt: ^Runtime, result: ^Motion_Activity) {
	if rt.motion_follow == nil { return }
	for _, f in rt.motion_follow.follows {
		if !f.active { continue }
		result.active_owners += 1
		result.active_properties += 1
	}
}

@(private)
motion_follow_retire_node :: proc(rt: ^Runtime, id: Node_ID) {
	if rt.motion_follow != nil { delete_key(&rt.motion_follow.follows, id) }
}

@(private)
motion_follow_destroy :: proc(rt: ^Runtime) {
	if rt.motion_follow == nil { return }
	delete(rt.motion_follow.follows)
	free(rt.motion_follow, rt.persistent_allocator)
	rt.motion_follow = nil
}
