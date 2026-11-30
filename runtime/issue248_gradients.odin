package alicorn

import "core:math"

// Issue #248's multi-stop gradient is a research-only paint capability. Its
// immutable stop definitions are interned in a sparse Runtime sidecar; flat
// surfaces do not carry stop payloads in Node, Pending_Item, or Paint_Command.
ISSUE248_GRADIENT_MAX_STOPS :: 8
ISSUE248_GRADIENT_MAX_GPU_RECORDS :: 16384
ISSUE248_GRADIENT_GPU_RECORD_BYTES :: 176
// The reciprocal of this radius bounds in-owner field components to 1e18;
// squaring two components remains finite in f32 through the shader's length().
ISSUE248_RADIAL_MIN_RADIUS :: 1e-18
ISSUE248_RADIAL_FIELD_COMPONENT_LIMIT :: 1e18

Issue248_Gradient_Stop :: struct {
	position: f32,
	color: Color,
}

Issue248_Gradient_Field_Kind :: enum { Linear, Radial }

// A resolved field references an immutable stop definition and carries only
// per-owner spatial parameters. The compatibility name remains useful for
// the linear declaration helper; renderer code consumes this full descriptor.
Issue248_Gradient_Field :: struct {
	kind: Issue248_Gradient_Field_Kind,
	axis: Surface_Gradient_Axis,
	center: [2]f32,
	radii: [2]f32,
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
	definition_id: u64,
}

Issue248_Linear_Gradient :: Issue248_Gradient_Field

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
	definitions: map[u64]Issue248_Gradient_Definition,
	reference_counts: map[u64]u32,
	owners: map[Node_ID]Issue248_Gradient_Owner,
}

Issue248_Gradient_Definition :: struct {
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
}

Issue248_Gradient_Owner :: struct {
	definition_id: u64,
	kind: Issue248_Gradient_Field_Kind,
	axis: Surface_Gradient_Axis,
	center: [2]f32,
	radii: [2]f32,
}

issue248_gradient_state :: proc(rt: ^Runtime, create := false) -> ^Issue248_Gradient_State {
	if rt == nil { return nil }
	if rt.issue248_gradients != nil { return rt.issue248_gradients }
	if !create { return nil }
	state := new(Issue248_Gradient_State, allocator=rt.persistent_allocator)
	state.definitions = make(map[u64]Issue248_Gradient_Definition, allocator=rt.persistent_allocator)
	state.reference_counts = make(map[u64]u32, allocator=rt.persistent_allocator)
	state.owners = make(map[Node_ID]Issue248_Gradient_Owner, allocator=rt.persistent_allocator)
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
	if gradient.count == 0 { return gradient.kind == .Linear && gradient.axis == .None }
	if gradient.kind != .Linear || (gradient.axis != .Horizontal && gradient.axis != .Vertical) { return false }
	return issue248_gradient_stops_are_valid(gradient.count, gradient.stops)
}

issue248_radial_gradient_is_valid :: proc(gradient: issue248_radial_gradient) -> bool {
	if gradient.count == 0 { return gradient == issue248_radial_gradient_disabled }
	if !issue248_gradient_stops_are_valid(gradient.count, gradient.stops) { return false }
	for axis in 0..<2 {
		if !number_is_finite(gradient.center[axis]) || gradient.center[axis] < 0 ||
		   gradient.center[axis] > 1 || !number_is_finite(gradient.radii[axis]) ||
		   gradient.radii[axis] < ISSUE248_RADIAL_MIN_RADIUS {
			return false
		}
	}
	return true
}

issue248_gradient_definition_equal :: proc(a, b: Issue248_Gradient_Definition) -> bool {
	if a.count != b.count { return false }
	for index in 0..<int(a.count) {
		if a.stops[index] != b.stops[index] { return false }
	}
	return true
}

issue248_gradient_definition_hash :: proc(
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
) -> u64 {
	h := u64(1469598103934665603)
	h = hash_mix(h, u64(count))
	for index in 0..<int(count) {
		stop := stops[index]
		h = hash_mix(h, u64(transmute(u32)stop.position))
		h = hash_mix(h, u64(transmute(u32)stop.color.r))
		h = hash_mix(h, u64(transmute(u32)stop.color.g))
		h = hash_mix(h, u64(transmute(u32)stop.color.b))
		h = hash_mix(h, u64(transmute(u32)stop.color.a))
	}
	return h
}

// Geometry is deliberately excluded: linear and radial fields with identical
// stops share one immutable renderer definition.
issue248_gradient_hash :: proc(gradient: Issue248_Linear_Gradient) -> u64 {
	return issue248_gradient_definition_hash(gradient.count, gradient.stops)
}

issue248_gradient_intern_definition :: proc(
	state: ^Issue248_Gradient_State,
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
) -> u64 {
	definition := Issue248_Gradient_Definition{count=count, stops=stops}
	new_id := issue248_gradient_definition_hash(count, stops)
	if existing, found := state.definitions[new_id]; found && !issue248_gradient_definition_equal(existing, definition) {
		for salt := u64(1); ; salt += 1 {
			candidate := hash_mix(new_id, salt)
			if value, occupied := state.definitions[candidate]; !occupied || issue248_gradient_definition_equal(value, definition) {
				new_id = candidate
				break
			}
		}
	}
	state.definitions[new_id] = definition
	return new_id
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
	return issue248_surface_gradient_declare(rt, owner, Issue248_Gradient_Owner{
		kind=.Linear, axis=gradient.axis,
	}, gradient.count, gradient.stops)
}

issue248_surface_radial_gradient_set :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	gradient: issue248_radial_gradient,
) -> bool {
	if rt == nil || owner == 0 || !issue248_radial_gradient_is_valid(gradient) ||
	   !issue248_gradient_owner_is_described(rt, owner) {
		return false
	}
	return issue248_surface_gradient_declare(rt, owner, Issue248_Gradient_Owner{
		kind=.Radial, center=gradient.center, radii=gradient.radii,
	}, gradient.count, gradient.stops)
}

issue248_surface_gradient_declare :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	field: Issue248_Gradient_Owner,
	count: u8,
	stops: [ISSUE248_GRADIENT_MAX_STOPS]Issue248_Gradient_Stop,
) -> bool {
	state := issue248_gradient_state(rt, count > 0)
	if state == nil { return true }
	previous, has_previous := state.owners[owner]
	if count == 0 {
		if !has_previous { return true }
		delete_key(&state.owners, owner)
		issue248_gradient_release_definition(state, previous.definition_id)
	} else {
		new_id := issue248_gradient_intern_definition(state, count, stops)
		next := field
		next.definition_id = new_id
		if has_previous && previous == next { return true }
		if !has_previous || previous.definition_id != new_id {
			state.reference_counts[new_id] = state.reference_counts[new_id]+1
			if has_previous { issue248_gradient_release_definition(state, previous.definition_id) }
		}
		state.owners[owner] = next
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
) -> (gradient: Issue248_Gradient_Field, declared, enabled: bool) {
	state := issue248_gradient_state(rt)
	if state == nil { return }
	field, found := state.owners[owner]
	if !found { return }
	definition, definition_found := state.definitions[field.definition_id]
	if !definition_found { return {}, false, false }
	gradient = Issue248_Gradient_Field{
		kind=field.kind, axis=field.axis, center=field.center, radii=field.radii,
		count=definition.count, stops=definition.stops, definition_id=field.definition_id,
	}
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
	if field, found := state.owners[owner]; found {
		delete_key(&state.owners, owner)
		issue248_gradient_release_definition(state, field.definition_id)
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

issue248_gradient_gpu_record :: proc(gradient: Issue248_Gradient_Field) -> Issue248_Gradient_GPU_Record {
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

issue248_radial_field_component :: proc(point, origin, extent, center, radius: f32) -> f32 {
	limit := f32(ISSUE248_RADIAL_FIELD_COMPONENT_LIMIT)
	delta := point-origin
	if !number_is_finite(delta) { return -limit if point < origin else limit }
	normalized := delta/extent
	if !number_is_finite(normalized) { return -limit if delta < 0 else limit }
	offset := normalized-center
	if !number_is_finite(offset) { return -limit if normalized < center else limit }
	component := offset/radius
	if !number_is_finite(component) { return -limit if offset < 0 else limit }
	return clamp(component, -limit, limit)
}

// GPU radial UVs preserve the signed affine field coordinates at each vertex.
// The fragment shader interpolates those coordinates, computes radial distance,
// and clamps only that distance to the stop range. Radius validation ensures
// in-owner components are bounded to 1e18; wider out-of-owner samples saturate
// per component to keep the mesh finite without collapsing their signs.
issue248_radial_gradient_field_vector :: proc(
	bounds: Rect,
	gradient: issue248_radial_gradient,
	point: [2]f32,
) -> [2]f32 {
	if !number_is_finite(bounds.x) || !number_is_finite(bounds.y) ||
	   !number_is_finite(bounds.w) || !number_is_finite(bounds.h) || bounds.w <= 0 || bounds.h <= 0 ||
	   !number_is_finite(point[0]) || !number_is_finite(point[1]) ||
	   !number_is_finite(gradient.center[0]) || !number_is_finite(gradient.center[1]) ||
	   !number_is_finite(gradient.radii[0]) || !number_is_finite(gradient.radii[1]) ||
	   gradient.radii[0] < ISSUE248_RADIAL_MIN_RADIUS ||
	   gradient.radii[1] < ISSUE248_RADIAL_MIN_RADIUS {
		return {}
	}
	return {
		issue248_radial_field_component(point[0], bounds.x, bounds.w, gradient.center[0], gradient.radii[0]),
		issue248_radial_field_component(point[1], bounds.y, bounds.h, gradient.center[1], gradient.radii[1]),
	}
}

issue248_radial_gradient_coordinate :: proc(
	bounds: Rect,
	gradient: issue248_radial_gradient,
	point: [2]f32,
) -> f32 {
	field := issue248_radial_gradient_field_vector(bounds, gradient, point)
	x, y := field[0], field[1]
	// hypot-style scaling avoids overflowing x*x+y*y for finite coordinates.
	maximum := max(abs(x), abs(y))
	if maximum == 0 { return 0 }
	if maximum >= 1 { return 1 }
	scaled_x, scaled_y := x/maximum, y/maximum
	distance := maximum*math.sqrt(scaled_x*scaled_x+scaled_y*scaled_y)
	if !number_is_finite(distance) || distance >= 1 { return 1 }
	return distance
}

issue248_radial_gradient_color_at :: proc(
	gradient: issue248_radial_gradient,
	position: f32,
) -> Color {
	return issue248_gradient_stops_color_at(gradient.count, gradient.stops, position)
}
