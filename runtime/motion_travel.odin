package alicorn

// Travel (#328) shows that a drawing which appears is the one that was somewhere
// else a moment ago: it starts at the place and size the other had, and goes to its
// own. Nothing is moved from one parent to another. The arriving node has its place,
// input, focus and accessibility from its first description, and all that is kept of
// the old one is where it was.
//
// It is for canvases, which can be drawn at another size. While one travels it is
// painted above everything else, so that no pane or list cuts it off on its way.

MOTION_TRAVEL_MAX :: 16

@(private)
Motion_Travel_Entry :: struct {
	// What it shows, and what it showed when it was last presented.
	identity, before: u64,
	declared, fresh: bool,
}

@(private)
Motion_Travel_Place :: struct {
	rect: Rect,
	node: Node_ID,
	leaves, several: bool,
}

@(private)
Motion_Travel :: struct {
	node: Node_ID,
	from: Rect,
	// The part of the way that is still to go, from 1 to 0.
	left: Motion_Scalar_Response,
	presented: f64,
}

@(private)
Motion_Travel_State :: struct {
	entries: map[Node_ID]Motion_Travel_Entry,
	places: map[u64]Motion_Travel_Place,
	travels: [dynamic]Motion_Travel,
	viewport: Rect,
}

// motion_travel_declare says what a canvas shows, by a number of the application's
// that is the same wherever it is shown. A canvas that appears, or gets another
// number, travels from the one that had this number and in the same description
// leaves, gets another, or is not said to show anything. While that one stays, or several had the number, nothing
// travels. Declare it each time.
motion_travel_declare :: proc(rt: ^Runtime, id: Node_ID, identity: u64, loc := #caller_location) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	status := Motion_Runtime_Status.Ok
	if !rt.frame_open {
		status = .Description_Required
	} else if id == 0 {
		status = .Invalid_Owner
	} else if identity == 0 {
		status = .Invalid_Value
	} else if first, described := rt.seen[id]; !described {
		status = .Owner_Not_Described
	} else if int(first.pending_index) >= len(rt.pending) || rt.pending[first.pending_index].description.kind != .Custom_Surface {
		status = .Unsupported_Property
	}
	if status != .Ok {
		motion_diagnostic_record(rt, .Failure, id, status, Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion travel"},
			trace_current_cause(rt), coalesce=true)
		return status
	}
	state := rt.motion_travel
	if state == nil {
		state = new(Motion_Travel_State, allocator=rt.persistent_allocator)
		state.entries = make(map[Node_ID]Motion_Travel_Entry, allocator=rt.persistent_allocator)
		state.places = make(map[u64]Motion_Travel_Place, allocator=rt.persistent_allocator)
		state.travels = make([dynamic]Motion_Travel, 0, 2, rt.persistent_allocator)
		state.viewport = rt.viewport
		rt.motion_travel = state
	}
	entry := state.entries[id]
	entry.identity, entry.declared = identity, true
	state.entries[id] = entry
	return .Ok
}

// motion_travel_begin runs before reconciliation changes anything, and notes where
// everything that leaves was last seen.
@(private)
motion_travel_begin :: proc(rt: ^Runtime, desired, reused: map[Node_ID]bool, structure_match: bool) {
	state := rt.motion_travel
	if state == nil { return }
	clear(&state.places)
	for id, &entry in state.entries {
		node, found := rt.nodes[id]
		if !found { entry.fresh = true; continue }
		// One that stays and says nothing any more has let go of what it showed.
		_, described := rt.seen[id]
		emptied := described && !entry.declared
		other := entry.declared && entry.before != entry.identity
		entry.fresh = other
		place := Motion_Travel_Place{node=id, leaves=other || emptied || !structure_match && !desired[id] && motion_presence_leaves(rt, id, desired, reused)}
		place.rect = motion_travel_seen(rt, state, node)
		if place.rect.w <= 0 || place.rect.h <= 0 { continue }
		if _, taken := state.places[entry.before]; taken { place.several = true }
		state.places[entry.before] = place
	}
}

// motion_travel_seen is where a node was last painted, or nothing where less than
// half of it could be seen: what comes from behind an edge cannot be followed.
@(private="file")
motion_travel_seen :: proc(rt: ^Runtime, state: ^Motion_Travel_State, node: ^Node) -> Rect {
	for travel in state.travels { if travel.node == node.id { return motion_travel_rect(node, travel) } }
	if node.display_index < 0 || node.display_index >= len(rt.display_target) { return {} }
	command := rt.display_target[node.display_index]
	if command.owner != node.id || command.opacity <= 0 { return {} }
	rect := paint_rect_translate(command.bounds, command.translation)
	shown := rect_intersection(rect, command.clip)
	if shown.w*shown.h*2 < rect.w*rect.h { return {} }
	return rect
}

@(private="file")
motion_travel_rect :: proc(node: ^Node, travel: Motion_Travel) -> Rect {
	to, k := node.bounds, f32(travel.presented)
	return {to.x+(travel.from.x-to.x)*k, to.y+(travel.from.y-to.y)*k, to.w+(travel.from.w-to.w)*k, to.h+(travel.from.h-to.h)*k}
}

// motion_travel_sync runs after layout.
@(private)
motion_travel_sync :: proc(rt: ^Runtime) {
	state := rt.motion_travel
	if state == nil { return }
	still := state.viewport == rt.viewport && rt.motion_clock_initialized &&
		!style_root_accessibility_observation_get(rt).preferences.reduce_motion && !motion_is_cut(rt, 0)
	state.viewport = rt.viewport
	for index := len(state.travels)-1; index >= 0; index -= 1 {
		if node, found := rt.nodes[state.travels[index].node]; !found || !node.active || !still { motion_travel_end(rt, state, index) }
	}
	ended := make([dynamic]Node_ID, 0, allocator=rt.scratch_allocator)
	defer delete(ended)
	for id, &entry in state.entries {
		node, found := rt.nodes[id]
		_, described := rt.seen[id]
		if !found || described && !entry.declared { append(&ended, id); continue }
		if described { entry.declared = false }
		entry.before = entry.identity
		if !entry.fresh { continue }
		entry.fresh = false
		place, known := state.places[entry.identity]
		if !known || !place.leaves || place.several || !still || len(state.travels) >= MOTION_TRAVEL_MAX { continue }
		if node.style_environment.accessibility.reduce_motion || node.bounds.w <= 0 || node.bounds.h <= 0 { continue }
		policy := style_theme_motion_policy(rt, node.style_environment.theme)
		if !motion_theme_policy_valid(policy) { continue }
		for travel, index in state.travels { if travel.node == id { unordered_remove(&state.travels, index); break } }
		// In parts of the way: a thousandth of it is less than a pixel.
		left, status := motion_scalar_create(1, 0, 0, {omega=policy.translation.omega, position_tolerance=0.001, velocity_tolerance=0.01}, rt.motion_time)
		if status != .Ok { continue }
		append(&state.travels, Motion_Travel{node=id, from=place.rect, left=left, presented=1})
		// Two that arrive with one number: the first has it.
		delete_key(&state.places, entry.identity)
		motion_travel_changed(rt, id)
	}
	for id in ended { delete_key(&state.entries, id) }
	clear(&state.places)
}

@(private="file")
motion_travel_changed :: proc(rt: ^Runtime, id: Node_ID) {
	rt.composition_rebuild = true
	presentation_output_mark_node_dirty(rt, id)
	motion_request_presentation(rt, "a drawing travelled")
}

@(private="file")
motion_travel_end :: proc(rt: ^Runtime, state: ^Motion_Travel_State, index: int) {
	id := state.travels[index].node
	unordered_remove(&state.travels, index)
	motion_travel_changed(rt, id)
}

@(private)
motion_travel_tick :: proc(rt: ^Runtime, at: Motion_Time, result: ^Motion_Tick_Result) {
	state := rt.motion_travel
	if state == nil { return }
	for index := len(state.travels)-1; index >= 0; index -= 1 {
		travel := &state.travels[index]
		sample := motion_scalar_sample(travel.left, at)
		result.changed_owners += 1
		if sample.status != .Ok || !sample.active { motion_travel_end(rt, state, index); continue }
		travel.presented = sample.value
		motion_travel_changed(rt, travel.node)
	}
	result.active_owners += len(state.travels)
	result.active_properties += len(state.travels)
}

@(private)
motion_travel_activity :: proc(rt: ^Runtime, result: ^Motion_Activity) {
	if rt.motion_travel == nil { return }
	result.active_owners += len(rt.motion_travel.travels)
	result.active_properties += len(rt.motion_travel.travels)
}

// motion_travels_active is whether the display list must be composed anew: what
// travels is painted out of its place in it.
@(private)
motion_travels_active :: proc(rt: ^Runtime) -> bool { return rt.motion_travel != nil && len(rt.motion_travel.travels) > 0 }

@(private)
motion_travels_compose :: proc(rt: ^Runtime) {
	if !motion_travels_active(rt) { return }
	for travel in rt.motion_travel.travels {
		node, found := rt.nodes[travel.node]
		if !found || node.display_index < 0 || node.display_index >= len(rt.display_target) || node.bounds.w <= 0 || node.bounds.h <= 0 { continue }
		command := rt.display_target[node.display_index]
		geometry, drawn := command.payload.(Geometry_Paint)
		if !drawn || command.owner != node.id { continue }
		rt.display_target[node.display_index].opacity = 0
		rect := motion_travel_rect(node, travel)
		geometry.stretch = {rect.w/node.bounds.w, rect.h/node.bounds.h}
		command.payload = geometry
		command.opacity = 1
		command.translation = {rect.x-node.bounds.x, rect.y-node.bounds.y}
		command.translating = true
		command.clip = rt.viewport
		append(&rt.display_target, command)
		rt.stats.composition_nodes_visited += 1
	}
}

@(private)
motion_travel_destroy :: proc(rt: ^Runtime) {
	if rt.motion_travel == nil { return }
	delete(rt.motion_travel.entries)
	delete(rt.motion_travel.places)
	delete(rt.motion_travel.travels)
	free(rt.motion_travel, rt.persistent_allocator)
	rt.motion_travel = nil
}
