package alicorn

// The retained paint of effects around a surface, from issue #248. Surface_Shadow
// is its public face; the stack of layers below it is for research and carries no
// contract.

ISSUE248_SURFACE_EFFECT_MAX_LAYERS :: 4
ISSUE248_SURFACE_SHADOW_SOFTNESS_MIN :: 0.5
ISSUE248_SURFACE_SHADOW_SOFTNESS_MAX :: 16
ISSUE248_SURFACE_SHADOW_OFFSET_MAX :: 64

Issue248_Surface_Effect_Kind :: enum u8 {
	Inset_Fill,
	Stroke,
	Outer_Shadow,
	Inner_Shadow,
}

Issue248_Surface_Effect_Layer :: struct {
	kind: Issue248_Surface_Effect_Kind,
	inset: f32,
	color: Color,
	stroke_fill: Color,
	stroke: Paint_Stroke,
	stroke_placement: Paint_Stroke_Placement,
	offset: [2]f32,
	softness: f32,
	strength: f32,
}

Issue248_Surface_Effect_Stack :: struct {
	count: u8,
	layers: [ISSUE248_SURFACE_EFFECT_MAX_LAYERS]Issue248_Surface_Effect_Layer,
}

Issue248_Surface_Effect_Stats :: struct {
	geometry_lowerings: u64,
	geometry_cache_hits: u64,
	paint_rebuilds: u64,
	unsupported_owners: u64,
	pending_descriptions_examined: u64,
}

Issue248_Surface_Effect_Geometry :: struct {
	bounds: Rect,
	shape: Surface_Shape,
	// Shadow source geometry relative to bounds. For an outer shadow, bounds
	// include the translated three-sigma halo while source_bounds points back
	// to the unexpanded owner surface.
	source_bounds: Rect,
}

Issue248_Surface_Effect_Entry :: struct {
	stack: Issue248_Surface_Effect_Stack,
	layer_geometry: [ISSUE248_SURFACE_EFFECT_MAX_LAYERS]Issue248_Surface_Effect_Geometry,
	geometry_valid: bool,
	geometry_stack: Issue248_Surface_Effect_Stack,
	base_width: f32,
	base_height: f32,
	base_shape: Surface_Shape,
	cleanup_pending: bool,
}

Issue248_Surface_Effect_State :: struct {
	entries: map[Node_ID]Issue248_Surface_Effect_Entry,
	cleanup_owners: [dynamic]Node_ID,
	stats: Issue248_Surface_Effect_Stats,
}

issue248_surface_effect_state :: proc(rt: ^Runtime, create: bool = false) -> ^Issue248_Surface_Effect_State {
	if rt == nil { return nil }
	if rt.issue248_surface_effects != nil { return rt.issue248_surface_effects }
	if !create { return nil }
	state := new(Issue248_Surface_Effect_State, allocator=rt.persistent_allocator)
	state.entries = make(map[Node_ID]Issue248_Surface_Effect_Entry, allocator=rt.persistent_allocator)
	state.cleanup_owners = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.issue248_surface_effects = state
	return state
}

issue248_surface_effect_stack_is_valid :: proc(stack: Issue248_Surface_Effect_Stack) -> bool {
	if stack.count > ISSUE248_SURFACE_EFFECT_MAX_LAYERS { return false }
	for index in 0..<int(stack.count) {
		layer := stack.layers[index]
		if !number_is_finite(layer.inset) || layer.inset < 0 { return false }
		switch layer.kind {
		case .Inset_Fill:
			if !semantic_surface_color_is_valid(layer.color) { return false }
		case .Stroke:
			if !semantic_surface_color_is_valid(layer.stroke_fill) ||
			   !semantic_surface_color_is_valid(layer.stroke.color) ||
			   !number_is_finite(layer.stroke.width) || layer.stroke.width <= 0 || layer.stroke.width > 4096 ||
			   layer.stroke_placement < .Centered || layer.stroke_placement >= .Count {
				return false
			}
		case .Outer_Shadow, .Inner_Shadow:
			if !semantic_surface_color_is_valid(layer.color) ||
			   !number_is_finite(layer.offset[0]) || !number_is_finite(layer.offset[1]) ||
			   abs(layer.offset[0]) > ISSUE248_SURFACE_SHADOW_OFFSET_MAX ||
			   abs(layer.offset[1]) > ISSUE248_SURFACE_SHADOW_OFFSET_MAX ||
			   !number_is_finite(layer.softness) ||
			   layer.softness < ISSUE248_SURFACE_SHADOW_SOFTNESS_MIN ||
			   layer.softness > ISSUE248_SURFACE_SHADOW_SOFTNESS_MAX ||
			   !number_is_finite(layer.strength) || layer.strength < 0 || layer.strength > 1 {
				return false
			}
		}
	}
	return true
}

issue248_surface_effect_stack_equal :: proc(a, b: Issue248_Surface_Effect_Stack) -> bool {
	if a.count != b.count { return false }
	for index in 0..<int(a.count) {
		if a.layers[index] != b.layers[index] { return false }
	}
	return true
}

issue248_surface_effect_owner_is_described :: proc(rt: ^Runtime, owner: Node_ID) -> (described: bool, examined: u64) {
	if rt == nil || owner == 0 { return }
	if node, found := rt.nodes[owner]; found && node != nil && node.active { return true, 0 }
	// New owners must declare effects immediately after their description. This
	// keeps initial construction O(1) per owner and avoids scanning the pending
	// tree for an ID that has not entered the retained-node map yet.
	if len(rt.pending) == 0 { return false, 0 }
	examined = 1
	item := rt.pending[len(rt.pending)-1]
	return item.kind == .Description && item.description.id == owner, examined
}

// issue248_surface_effect_stack_set is an issue-specific runtime research hook
// used by the benchmark and dogfood consumers. It is intentionally absent
// from ui and carries no stable API compatibility promise.
// The owner must be an existing retained node or the most recently described
// item in the currently open frame. A zero-layer stack removes a declaration.
issue248_surface_effect_stack_set :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	stack: Issue248_Surface_Effect_Stack,
) -> bool {
	if rt == nil || owner == 0 || !issue248_surface_effect_stack_is_valid(stack) { return false }
	described, examined := issue248_surface_effect_owner_is_described(rt, owner)
	if !described { return false }
	return issue248_surface_effect_stack_store(rt, owner, stack, examined)
}

issue248_surface_effect_stack_store :: proc(rt: ^Runtime, owner: Node_ID, stack: Issue248_Surface_Effect_Stack, examined: u64 = 0) -> bool {
	state := issue248_surface_effect_state(rt, stack.count > 0)
	if state == nil { return true }
	state.stats.pending_descriptions_examined += examined
	previous, found := state.entries[owner]
	previous_count := previous.stack.count
	if stack.count == 0 {
		if !found || previous.stack.count == 0 { return true }
		previous.stack = {}
		state.entries[owner] = previous
	} else {
		if found && issue248_surface_effect_stack_equal(previous.stack, stack) { return true }
		previous.stack = stack
		state.entries[owner] = previous
	}
	if found && previous_count > stack.count && !previous.cleanup_pending {
		previous.cleanup_pending = true
		state.entries[owner] = previous
		append(&state.cleanup_owners, owner)
	}
	if node, found := rt.nodes[owner]; found && node != nil && node.active {
		dirty_set(&node.dirty, .Paint, true)
		dirty_set(&node.dirty, .Composite, true)
		queue_paint(rt, owner)
		request_presentation_for_node(rt, owner, "issue 248 surface effects changed")
	}
	return true
}

issue248_surface_effect_stats :: proc(rt: ^Runtime) -> Issue248_Surface_Effect_Stats {
	if state := issue248_surface_effect_state(rt); state != nil { return state.stats }
	return {}
}

issue248_surface_effect_stats_reset :: proc(rt: ^Runtime) {
	if state := issue248_surface_effect_state(rt); state != nil { state.stats = {} }
}

issue248_surface_effect_command_shape :: proc(rt: ^Runtime, owner: Node_ID, layer_index: u8, compact: Surface_Paint_Shape) -> (shape: Surface_Shape, ok: bool) {
	if layer_index == 0 || layer_index > ISSUE248_SURFACE_EFFECT_MAX_LAYERS { return }
	state := issue248_surface_effect_state(rt)
	if state == nil { return }
	entry, found := state.entries[owner]
	index := int(layer_index)-1
	if !found || !entry.geometry_valid || index >= int(entry.stack.count) { return }
	shape = entry.layer_geometry[index].shape
	if shape.kind != compact.kind { return {}, false }
	return shape, true
}

issue248_surface_effect_layer_resolve :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	layer_index: u8,
) -> (layer: Issue248_Surface_Effect_Layer, geometry: Issue248_Surface_Effect_Geometry, ok: bool) {
	if layer_index == 0 || layer_index > ISSUE248_SURFACE_EFFECT_MAX_LAYERS { return }
	state := issue248_surface_effect_state(rt)
	if state == nil { return }
	entry, found := state.entries[owner]
	index := int(layer_index)-1
	if !found || !entry.geometry_valid || index >= int(entry.stack.count) { return }
	return entry.stack.layers[index], entry.layer_geometry[index], true
}

issue248_surface_effect_layer_shape :: proc(shape: Surface_Shape, inset: f32) -> Surface_Shape {
	result := shape
	#partial switch result.kind {
	case .Rounded_Rectangle:
		result.corner_radius = max(0, result.corner_radius-inset)
	case .Rounded_Rectangle_Per_Corner:
		result.corner_radii.top_left = max(0, result.corner_radii.top_left-inset)
		result.corner_radii.top_right = max(0, result.corner_radii.top_right-inset)
		result.corner_radii.bottom_right = max(0, result.corner_radii.bottom_right-inset)
		result.corner_radii.bottom_left = max(0, result.corner_radii.bottom_left-inset)
	}
	return result
}

issue248_surface_effect_owner_clip :: proc(base: Paint_Command) -> Rect {
	left := max(base.clip.x, base.bounds.x)
	top := max(base.clip.y, base.bounds.y)
	right := min(base.clip.x+base.clip.w, base.bounds.x+base.bounds.w)
	bottom := min(base.clip.y+base.clip.h, base.bounds.y+base.bounds.h)
	if right <= left || bottom <= top { return Rect{left, top, 0, 0} }
	return Rect{left, top, right-left, bottom-top}
}

issue248_surface_effect_geometry_matches :: proc(
	entry: Issue248_Surface_Effect_Entry,
	stack: Issue248_Surface_Effect_Stack,
	base: Paint_Command,
	shape: Surface_Shape,
) -> bool {
	if !entry.geometry_valid || entry.base_width != base.bounds.w || entry.base_height != base.bounds.h ||
	   entry.base_shape != shape || entry.geometry_stack.count != stack.count {
		return false
	}
	for index in 0..<int(stack.count) {
		previous := entry.geometry_stack.layers[index]
		current := stack.layers[index]
		if previous.kind != current.kind || previous.inset != current.inset {
			return false
		}
		if (current.kind == .Outer_Shadow || current.kind == .Inner_Shadow) &&
		   (previous.offset != current.offset || previous.softness != current.softness) { return false }
	}
	return true
}

issue248_surface_effect_geometry_build :: proc(
	entry: ^Issue248_Surface_Effect_Entry,
	stack: Issue248_Surface_Effect_Stack,
	base: Paint_Command,
	base_shape: Surface_Shape,
) -> bool {
	if entry == nil || stack.count > ISSUE248_SURFACE_EFFECT_MAX_LAYERS ||
	   (base_shape.kind != .Rectangle && base_shape.kind != .Rounded_Rectangle &&
	    base_shape.kind != .Rounded_Rectangle_Per_Corner) {
		return false
	}
	for index in 0..<int(stack.count) {
		layer := stack.layers[index]
		switch layer.kind {
		case .Outer_Shadow:
			halo := layer.softness*3
			left := layer.offset[0]-halo
			top := layer.offset[1]-halo
			entry.layer_geometry[index] = Issue248_Surface_Effect_Geometry{
				bounds=Rect{left, top, base.bounds.w+2*halo, base.bounds.h+2*halo},
				shape=base_shape,
				source_bounds=Rect{-left, -top, base.bounds.w, base.bounds.h},
			}
		case .Inner_Shadow:
			entry.layer_geometry[index] = Issue248_Surface_Effect_Geometry{
				bounds=Rect{0, 0, base.bounds.w, base.bounds.h},
				shape=base_shape,
				source_bounds=Rect{0, 0, base.bounds.w, base.bounds.h},
			}
		case .Inset_Fill, .Stroke:
			if base.bounds.w <= layer.inset*2 || base.bounds.h <= layer.inset*2 { return false }
			shape := issue248_surface_effect_layer_shape(base_shape, layer.inset)
			if !surface_shape_is_valid(shape) { return false }
			entry.layer_geometry[index] = Issue248_Surface_Effect_Geometry{
				bounds=Rect{layer.inset, layer.inset, base.bounds.w-2*layer.inset, base.bounds.h-2*layer.inset},
				shape=shape,
				source_bounds=Rect{layer.inset, layer.inset, base.bounds.w-2*layer.inset, base.bounds.h-2*layer.inset},
			}
		}
	}
	entry.base_width = base.bounds.w
	entry.base_height = base.bounds.h
	entry.base_shape = base_shape
	entry.geometry_stack = stack
	entry.stack = stack
	entry.geometry_valid = true
	return true
}

// A visible exit keeps the shadow of what it draws under an owner of its own.
issue248_surface_effect_rekey :: proc(rt: ^Runtime, from, to: Node_ID) {
	state := issue248_surface_effect_state(rt)
	if state == nil { return }
	if entry, found := state.entries[from]; found {
		state.entries[to] = entry
		delete_key(&state.entries, from)
	}
}

issue248_surface_effect_forget_owner :: proc(rt: ^Runtime, owner: Node_ID) {
	state := issue248_surface_effect_state(rt)
	if state == nil { return }
	delete_key(&state.entries, owner)
}

issue248_surface_effects_destroy :: proc(rt: ^Runtime) {
	if rt == nil || rt.issue248_surface_effects == nil { return }
	state := rt.issue248_surface_effects
	delete(state.entries)
	delete(state.cleanup_owners)
	persistent_free_object(rt, state)
	rt.issue248_surface_effects = nil
}

issue248_surface_effect_apply :: proc(rt: ^Runtime, node: ^Node) {
	state := issue248_surface_effect_state(rt)
	if state == nil || node == nil { return }
	entry, found := state.entries[node.id]
	if !found { return }
	if entry.stack.count == 0 { return }
	base_index := -1
	base := Paint_Command{}
	for command, index in node.paint {
		if command.owner != node.id { continue }
		if _, is_surface := command.payload.(Surface_Paint); is_surface {
			base_index = index
			base = command
			break
		}
	}
	if base_index < 0 {
		state.stats.unsupported_owners += 1
		return
	}
	base_surface, base_ok := base.payload.(Surface_Paint)
	base_shape, shape_ok := surface_paint_shape_resolve(rt, node.id, base_surface.shape)
	if !base_ok || !shape_ok {
		state.stats.unsupported_owners += 1
		return
	}
	if !issue248_surface_effect_geometry_matches(entry, entry.stack, base, base_shape) {
		if !issue248_surface_effect_geometry_build(&entry, entry.stack, base, base_shape) {
			state.stats.unsupported_owners += 1
			return
		}
		state.stats.geometry_lowerings += 1
	} else {
		state.stats.geometry_cache_hits += 1
	}
	state.entries[node.id] = entry

	// Shadows are decorative. Higher-contrast modes remove translucent shadow
	// overlays rather than allowing them to reduce the contrast of content or
	// focus indicators. The surface itself and its semantic bounds are unchanged.
	accessibility := Accessibility_Appearance_Preferences{}
	if owner_node, exists := rt.nodes[node.id]; exists && owner_node != nil {
		accessibility = owner_node.style_environment.accessibility
	}
	visible_layers: [ISSUE248_SURFACE_EFFECT_MAX_LAYERS]int
	layer_count := 0
	outer_count := 0
	for index in 0..<int(entry.stack.count) {
		layer := entry.stack.layers[index]
		is_shadow := layer.kind == .Outer_Shadow || layer.kind == .Inner_Shadow
		if is_shadow && (accessibility.increased_contrast || accessibility.reduce_transparency) { continue }
		visible_layers[layer_count] = index
		layer_count += 1
		if layer.kind == .Outer_Shadow { outer_count += 1 }
	}
	if layer_count == 0 { return }
	old_length := len(node.paint)
	for _ in 0..<layer_count { append(&node.paint, Paint_Command{}) }
	for index := old_length-1; index >= base_index; index -= 1 {
		node.paint[index+layer_count] = node.paint[index]
	}
	node.paint[base_index+outer_count] = node.paint[base_index+layer_count]
	after_count := 0
	outer_index := 0
	for visible_offset in 0..<layer_count {
		index := visible_layers[visible_offset]
		layer := entry.stack.layers[index]
		geometry := entry.layer_geometry[index]
		bounds := Rect{base.bounds.x+geometry.bounds.x, base.bounds.y+geometry.bounds.y,
			geometry.bounds.w, geometry.bounds.h}
		command: Paint_Command
		switch layer.kind {
		case .Inset_Fill:
			command = paint_surface_command(
				node.id, bounds, issue248_surface_effect_owner_clip(base), layer.color,
				opacity=base.opacity, translation=base.translation, shape=geometry.shape,
			)
		case .Stroke:
			command = paint_surface_command(
				node.id, bounds, issue248_surface_effect_owner_clip(base), layer.stroke_fill,
				opacity=base.opacity, translation=base.translation, shape=geometry.shape,
				stroke=layer.stroke, stroke_placement=layer.stroke_placement,
			)
		case .Outer_Shadow, .Inner_Shadow:
			command = paint_surface_command(
				node.id, bounds, base.clip, layer.color,
				opacity=base.opacity, translation=base.translation, shape=geometry.shape,
			)
		}
		command.issue248_effect_layer_index = u8(index+1)
		if layer.kind == .Outer_Shadow {
			node.paint[base_index+outer_index] = command
			outer_index += 1
		} else {
			// Existing fills/strokes and inner shadows remain above the surface
			// and below its child content in painter order.
			destination := base_index+outer_count+1+after_count
			node.paint[destination] = command
			after_count += 1
		}
	}
	state.stats.paint_rebuilds += 1
}

// The shrinking descriptor remains pending until the retained range has been
// replaced, so its old layer commands can be removed from the owner's run.
issue248_surface_effect_finalize_paint :: proc(rt: ^Runtime) {
	state := issue248_surface_effect_state(rt)
	if state == nil { return }
	for owner in state.cleanup_owners {
		entry, found := state.entries[owner]
		if !found { continue }
		if entry.stack.count == 0 {
			issue248_surface_effect_forget_owner(rt, owner)
			continue
		}
		for index in int(entry.stack.count)..<ISSUE248_SURFACE_EFFECT_MAX_LAYERS {
			entry.layer_geometry[index] = {}
		}
		entry.cleanup_pending = false
		state.entries[owner] = entry
	}
	clear(&state.cleanup_owners)
}
