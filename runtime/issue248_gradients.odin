package alicorn

import "core:math"

// Issue #248's multi-stop gradient is a research-only paint capability. Its
// immutable stop definitions are interned in a sparse Runtime sidecar; flat
// surfaces do not carry stop payloads in Node, Pending_Item, or Paint_Command.
ISSUE248_GRADIENT_MAX_STOPS :: 8
ISSUE248_GRADIENT_MAX_GPU_RECORDS :: 16384
ISSUE248_GRADIENT_GPU_RECORD_BYTES :: 176

Issue248_Gradient_Stop :: struct {
	position: f32,
	color: Color,
}

Issue248_Linear_Gradient :: struct {
	axis: Surface_Gradient_Axis,
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
}

ISSUE248_GRADIENT_DISABLED :: Issue248_Linear_Gradient{}

// issue248_radial_gradient is the private Phase B geometry prototype. Center
// and radii are fractions of the owner's un-clipped local bounds; radial and
// linear fields deliberately share the same bounded stop representation.
issue248_radial_gradient :: struct {
	center: [2]f32,
	radii: [2]f32,
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
}

issue248_radial_gradient_disabled :: issue248_radial_gradient{}

// The GPU record is deliberately built from 16-byte lanes so its layout is
// identical in Odin, WGSL storage buffers, std430, and the SDL shader inputs.
Issue248_Gradient_GPU_Record :: struct {
	metadata: [4]u32,
	positions: [2][4]f32,
	colors: [ISSUE248_GRADIENT_MAX_STOPS][4]f32,
}

#assert(size_of(Issue248_Gradient_GPU_Record) == ISSUE248_GRADIENT_GPU_RECORD_BYTES)

Issue248_Gradient_State :: struct {
	definitions: map[u64]Issue248_Linear_Gradient,
	reference_counts: map[u64]u32,
	owners: map[Node_ID]u64,
}

issue248_gradient_state :: proc(rt: ^Runtime, create := false) -> ^Issue248_Gradient_State {
	if rt == nil { return nil }
	if rt.issue248_gradients != nil { return rt.issue248_gradients }
	if !create { return nil }
	state := new(Issue248_Gradient_State, allocator=rt.persistent_allocator)
	state.definitions = make(map[u64]Issue248_Linear_Gradient, allocator=rt.persistent_allocator)
	state.reference_counts = make(map[u64]u32, allocator=rt.persistent_allocator)
	state.owners = make(map[Node_ID]u64, allocator=rt.persistent_allocator)
	rt.issue248_gradients = state
	return state
}

issue248_gradient_stops_are_valid :: proc(
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
) -> bool {
	if count < 2 || count > ISSUE248_GRADIENT_MAX_STOPS { return false }
	if stops[0].position != 0 || stops[int(count)-1].position != 1 { return false }
	alpha := stops[0].color.a
	for index in 0..<int(count) {
		stop := stops[index]
		if !number_is_finite(stop.position) || stop.position < 0 || stop.position > 1 ||
		   !semantic_surface_color_is_valid(stop.color) || stop.color.a != alpha {
			return false
		}
		if index > 0 && stop.position <= stops[index-1].position { return false }
	}
	return true
}

issue248_gradient_is_valid :: proc(gradient: Issue248_Linear_Gradient) -> bool {
	if gradient.count == 0 { return gradient.axis == .None }
	if gradient.axis != .Horizontal && gradient.axis != .Vertical { return false }
	return issue248_gradient_stops_are_valid(gradient.count, gradient.stops)
}

issue248_radial_gradient_is_valid :: proc(gradient: issue248_radial_gradient) -> bool {
	if gradient.count == 0 { return gradient == issue248_radial_gradient_disabled }
	if !issue248_gradient_stops_are_valid(gradient.count, gradient.stops) { return false }
	for axis in 0..<2 {
		if !number_is_finite(gradient.center[axis]) || gradient.center[axis] < 0 ||
		   gradient.center[axis] > 1 || !number_is_finite(gradient.radii[axis]) ||
		   gradient.radii[axis] <= 0 {
			return false
		}
	}
	return true
}

issue248_gradient_equal :: proc(a, b: Issue248_Linear_Gradient) -> bool {
	if a.axis != b.axis || a.count != b.count { return false }
	for index in 0..<int(a.count) {
		if a.stops[index] != b.stops[index] { return false }
	}
	return true
}

issue248_gradient_hash :: proc(gradient: Issue248_Linear_Gradient) -> u64 {
	h := u64(1469598103934665603)
	h = hash_mix(h, u64(gradient.axis))
	h = hash_mix(h, u64(gradient.count))
	for index in 0..<int(gradient.count) {
		stop := gradient.stops[index]
		h = hash_mix(h, u64(transmute(u32)stop.position))
		h = hash_mix(h, u64(transmute(u32)stop.color.r))
		h = hash_mix(h, u64(transmute(u32)stop.color.g))
		h = hash_mix(h, u64(transmute(u32)stop.color.b))
		h = hash_mix(h, u64(transmute(u32)stop.color.a))
	}
	return h
}

issue248_gradient_owner_is_described :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	if rt == nil || owner == 0 { return false }
	if node, found := rt.nodes[owner]; found && node != nil && node.active { return true }
	if len(rt.pending) == 0 { return false }
	item := rt.pending[len(rt.pending)-1]
	return item.kind == .Description && item.description.id == owner
}

// issue248_surface_gradient_set declares or removes a private gradient for a
// retained surface. As with the effects experiment, a newly described owner
// declares it immediately after the surface and before its children.
issue248_surface_gradient_set :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	gradient: Issue248_Linear_Gradient,
) -> bool {
	if rt == nil || owner == 0 || !issue248_gradient_is_valid(gradient) ||
	   !issue248_gradient_owner_is_described(rt, owner) {
		return false
	}
	state := issue248_gradient_state(rt, gradient.count > 0)
	if state == nil { return true }
	previous_id, has_previous := state.owners[owner]
	if gradient.count == 0 {
		if !has_previous { return true }
		delete_key(&state.owners, owner)
		issue248_gradient_release_definition(state, previous_id)
	} else {
		if has_previous {
			previous := state.definitions[previous_id]
			if issue248_gradient_equal(previous, gradient) { return true }
		}
		new_id := issue248_gradient_hash(gradient)
		if existing, found := state.definitions[new_id]; found && !issue248_gradient_equal(existing, gradient) {
			// A hash collision must never silently substitute another owner's
			// immutable colors. Salt deterministically until the key is available.
			for salt := u64(1); ; salt += 1 {
				candidate := hash_mix(new_id, salt)
				if value, occupied := state.definitions[candidate]; !occupied || issue248_gradient_equal(value, gradient) {
					new_id = candidate
					break
				}
			}
		}
		if has_previous {
			delete_key(&state.owners, owner)
			issue248_gradient_release_definition(state, previous_id)
		}
		state.definitions[new_id] = gradient
		state.reference_counts[new_id] = state.reference_counts[new_id]+1
		state.owners[owner] = new_id
	}
	if node, found := rt.nodes[owner]; found && node != nil && node.active {
		dirty_set(&node.dirty, .Paint, true)
		dirty_set(&node.dirty, .Composite, true)
		queue_paint(rt, owner)
		request_presentation_for_node(rt, owner, "issue 248 gradient changed")
	}
	return true
}

issue248_gradient_release_definition :: proc(state: ^Issue248_Gradient_State, id: u64) {
	if state == nil { return }
	count, found := state.reference_counts[id]
	if !found || count <= 1 {
		delete_key(&state.reference_counts, id)
		delete_key(&state.definitions, id)
	} else {
		state.reference_counts[id] = count-1
	}
}

issue248_surface_gradient_is_declared :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	state := issue248_gradient_state(rt)
	if state == nil { return false }
	_, found := state.owners[owner]
	return found
}

// Returns whether a declaration exists separately from whether the gradient
// is enabled by the current appearance policy. Increased contrast uses the
// first stop as a solid fill; reduced transparency makes every stop opaque.
issue248_surface_gradient_resolve :: proc(
	rt: ^Runtime,
	owner: Node_ID,
) -> (gradient: Issue248_Linear_Gradient, declared, enabled: bool) {
	state := issue248_gradient_state(rt)
	if state == nil { return }
	id, found := state.owners[owner]
	if !found { return }
	gradient, found = state.definitions[id]
	if !found { return {}, false, false }
	declared = true
	node, node_found := rt.nodes[owner]
	if node_found && node != nil {
		if node.style_environment.accessibility.reduce_transparency {
			for index in 0..<int(gradient.count) { gradient.stops[index].color.a = 1 }
		}
		if node.style_environment.accessibility.increased_contrast {
			return gradient, true, false
		}
	}
	enabled = true
	return
}

issue248_gradient_forget_owner :: proc(rt: ^Runtime, owner: Node_ID) {
	state := issue248_gradient_state(rt)
	if state == nil { return }
	if id, found := state.owners[owner]; found {
		delete_key(&state.owners, owner)
		issue248_gradient_release_definition(state, id)
	}
}

issue248_gradients_destroy :: proc(rt: ^Runtime) {
	if rt == nil || rt.issue248_gradients == nil { return }
	state := rt.issue248_gradients
	delete(state.definitions)
	delete(state.reference_counts)
	delete(state.owners)
	free(state, allocator=rt.persistent_allocator)
	rt.issue248_gradients = nil
}

issue248_gradient_gpu_record :: proc(gradient: Issue248_Linear_Gradient) -> Issue248_Gradient_GPU_Record {
	record := Issue248_Gradient_GPU_Record{}
	record.metadata[0] = u32(gradient.count)
	for index in 0..<int(gradient.count) {
		stop := gradient.stops[index]
		record.positions[index/4][index%4] = stop.position
		record.colors[index] = [4]f32{stop.color.r, stop.color.g, stop.color.b, stop.color.a}
	}
	return record
}

issue248_gradient_stops_color_at :: proc(
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
	position: f32,
) -> Color {
	if count == 0 || count > ISSUE248_GRADIENT_MAX_STOPS { return {} }
	t := clamp(position, 0, 1)
	for index in 0..<int(count)-1 {
		left, right := stops[index], stops[index+1]
		if t <= right.position {
			amount := clamp((t-left.position)/(right.position-left.position), 0, 1)
			return Color{
				left.color.r+(right.color.r-left.color.r)*amount,
				left.color.g+(right.color.g-left.color.g)*amount,
				left.color.b+(right.color.b-left.color.b)*amount,
				left.color.a+(right.color.a-left.color.a)*amount,
			}
		}
	}
	return stops[int(count)-1].color
}

issue248_gradient_color_at :: proc(gradient: Issue248_Linear_Gradient, position: f32) -> Color {
	return issue248_gradient_stops_color_at(gradient.count, gradient.stops, position)
}

issue248_radial_gradient_coordinate :: proc(
	bounds: Rect,
	gradient: issue248_radial_gradient,
	point: [2]f32,
) -> f32 {
	if !number_is_finite(bounds.w) || !number_is_finite(bounds.h) || bounds.w <= 0 || bounds.h <= 0 ||
	   !number_is_finite(gradient.radii[0]) || !number_is_finite(gradient.radii[1]) ||
	   gradient.radii[0] <= 0 || gradient.radii[1] <= 0 {
		return 0
	}
	x := ((point[0]-bounds.x)/bounds.w-gradient.center[0])/gradient.radii[0]
	y := ((point[1]-bounds.y)/bounds.h-gradient.center[1])/gradient.radii[1]
	return math.sqrt(x*x+y*y)
}

issue248_radial_gradient_color_at :: proc(
	gradient: issue248_radial_gradient,
	position: f32,
) -> Color {
	return issue248_gradient_stops_color_at(gradient.count, gradient.stops, position)
}
