package alicorn

// Presence (#142) lets a node enter and leave visibly without the application
// keeping it. A leaving node is retired in the update that drops it: focus,
// capture, hit testing, actions and accessibility end there. What stays is an
// exit: the commands it last presented, with the shaped text and geometry they
// draw. Retirement was about to free those, so an exit takes them over instead
// of copying them. Nothing in an exit refers to the retired node, whose
// identity may be described again at once.

MOTION_EXIT_MAX_COUNT :: 64
MOTION_EXIT_MAX_NODES :: 1024
MOTION_EXIT_MAX_COMMANDS :: 4096
MOTION_EXIT_MAX_BYTES :: 4*1024*1024
// An exit ends here whatever the theme's response says.
MOTION_EXIT_MAX_NS :: i64(600_000_000)
// Below this an exit cannot be told from the background.
MOTION_EXIT_INVISIBLE :: f64(0.01)

// Owners of exit commands. Retained identities are hashes over the whole
// range; the sequence makes each one unique for the Runtime's lifetime.
MOTION_EXIT_OWNER_BASE :: u64(0xFFFF_E000_0000_0000)

Motion_Presence_Entry :: struct {
	declared: bool,
	// Set when the description that is being committed created the node.
	fresh: bool,
	resume: bool,
	offset: [2]f32,
	delay_ns: u64,
	from_opacity, from_opacity_velocity: f64,
	from, from_velocity: Motion_Vector2,
	source: Source_Site,
}

// Motion_Presence_List remembers where a virtual list was at the last commit,
// to tell rows that come and go with scrolling from rows that were added.
Motion_Presence_List :: struct {
	offset, height: f32,
	stable: bool,
}

Motion_Exit_Resource :: struct {
	exit: ^Motion_Exit,
	generation: u64,
	run: Text_Run,
	spans: [dynamic]Text_Paint_Span,
	revision: GPU_Surface_Update_Revision,
	samples: [dynamic]f32,
	segments: [dynamic]GPU_Surface_Line_Segment,
	circles: [dynamic]GPU_Surface_Filled_Circle,
	rectangles: [dynamic]GPU_Surface_Filled_Rectangle,
	// Index+1 of the innermost rounded clip inside the exit.
	rounded: int,
}

Motion_Exit_Clip :: struct { shape: Rounded_Clip, outer: int }

Motion_Exit :: struct {
	node, parent: Node_ID,
	// The sibling it is painted after; zero paints it below all of them.
	after: Node_ID,
	commands: [dynamic]Paint_Command,
	owners: [dynamic]Node_ID,
	clips: [dynamic]Motion_Exit_Clip,
	// Where the parent's content was presented, so that an exit moves along
	// with a parent that moves.
	origin: [2]f32,
	clip: Rect,
	opacity: Motion_Scalar_Response,
	translation: Motion_Translation_Response,
	presented_opacity: f32,
	presented_translation: [2]f32,
	// The offset its commands are drawn at, composed with the parent's motion.
	drawn: [2]f32,
	// The node's own presentation when it left, which the commands include.
	base_opacity: f32,
	base_translation: [2]f32,
	started: Motion_Time,
	bytes: int,
}

Motion_Exit_Stats :: struct {
	active, commands, resources, bytes: int,
	started, finished, resumed: u64,
	// Left without an exit, or ended early: over a limit, reduced motion, a new
	// viewport, or paint an exit cannot own.
	dropped: u64,
}

Motion_Presence_State :: struct {
	entries: map[Node_ID]Motion_Presence_Entry,
	lists: map[Node_ID]Motion_Presence_List,
	exits: [dynamic]^Motion_Exit,
	resources: map[Node_ID]^Motion_Exit_Resource,
	viewport: Rect,
	sequence: u64,
	stats: Motion_Exit_Stats,
}

// motion_presence_declare opts one node into entering and leaving visibly.
// Declare it each time the node is described. delay_ns holds an entrance back;
// a node that turns back from an exit does not wait.
motion_presence_declare :: proc(rt: ^Runtime, id: Node_ID, offset: [2]f32 = {}, loc := #caller_location, delay_ns: u64 = 0) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	source := Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion presence"}
	status := Motion_Runtime_Status.Ok
	if !rt.frame_open {
		status = .Description_Required
	} else if id == 0 {
		status = .Invalid_Owner
	} else if !number_is_finite(offset[0]) || !number_is_finite(offset[1]) ||
		abs(f64(offset[0])) > MOTION_TRANSLATION_COMPONENT_MAX || abs(f64(offset[1])) > MOTION_TRANSLATION_COMPONENT_MAX {
		status = .Invalid_Value
	} else if _, described := rt.seen[id]; !described {
		status = .Owner_Not_Described
	}
	if status != .Ok {
		motion_diagnostic_record(rt, .Failure, id, status, source, trace_current_cause(rt), coalesce=true)
		return status
	}
	if rt.motion_presence == nil {
		state := new(Motion_Presence_State, allocator=rt.persistent_allocator)
		state.entries = make(map[Node_ID]Motion_Presence_Entry, allocator=rt.persistent_allocator)
		state.lists = make(map[Node_ID]Motion_Presence_List, allocator=rt.persistent_allocator)
		state.resources = make(map[Node_ID]^Motion_Exit_Resource, allocator=rt.persistent_allocator)
		state.exits = make([dynamic]^Motion_Exit, 0, 4, rt.persistent_allocator)
		state.viewport = rt.viewport
		rt.motion_presence = state
	}
	entry := rt.motion_presence.entries[id]
	entry.declared, entry.offset, entry.source = true, offset, source
	entry.delay_ns = min(delay_ns, u64(MOTION_EXIT_MAX_NS))
	rt.motion_presence.entries[id] = entry
	return .Ok
}

// motion_cut_declare makes the description in progress a cut for the children of
// one container, or for the whole window: it shows something else in the same
// place, as another document does, not the next state of what was there. None of
// them enters, leaves or slides because of it, and exits among them end.
motion_cut_declare :: proc(rt: ^Runtime, container: Node_ID = 0, loc := #caller_location) -> Motion_Runtime_Status {
	if rt == nil { return .Invalid_Runtime }
	status := Motion_Runtime_Status.Ok
	if !rt.frame_open {
		status = .Description_Required
	} else if _, described := rt.seen[container]; container != 0 && !described {
		status = .Owner_Not_Described
	}
	if status != .Ok {
		motion_diagnostic_record(rt, .Failure, container, status,
			Source_Site{loc.file_path, int(loc.line), int(loc.column), "motion cut"}, trace_current_cause(rt), coalesce=true)
		return status
	}
	if rt.motion_cuts == nil { rt.motion_cuts = make(map[Node_ID]bool, allocator=rt.persistent_allocator) }
	rt.motion_cuts[container] = true
	return .Ok
}

@(private)
motion_is_cut :: proc(rt: ^Runtime, container: Node_ID) -> bool {
	return len(rt.motion_cuts) > 0 && (rt.motion_cuts[0] || rt.motion_cuts[container])
}

motion_exit_stats :: proc(rt: ^Runtime) -> Motion_Exit_Stats {
	if rt == nil || rt.motion_presence == nil { return {} }
	stats := rt.motion_presence.stats
	stats.active, stats.resources = len(rt.motion_presence.exits), len(rt.motion_presence.resources)
	for exit in rt.motion_presence.exits {
		stats.commands += len(exit.commands)
		stats.bytes += exit.bytes
	}
	return stats
}

@(private)
motion_presence_destroy :: proc(rt: ^Runtime) {
	delete(rt.motion_cuts)
	rt.motion_cuts = nil
	state := rt.motion_presence
	if state == nil { return }
	motion_exits_drop(rt)
	delete(state.entries)
	delete(state.lists)
	delete(state.resources)
	delete(state.exits)
	free(state, rt.persistent_allocator)
	rt.motion_presence = nil
}

@(private)
motion_presence_retire_node :: proc(rt: ^Runtime, id: Node_ID) {
	if rt.motion_presence == nil { return }
	delete_key(&rt.motion_presence.entries, id)
	delete_key(&rt.motion_presence.lists, id)
}

@(private)
motion_exits_active :: proc(rt: ^Runtime) -> bool {
	return rt.motion_presence != nil && len(rt.motion_presence.exits) > 0
}

@(private)
motion_exit_free :: proc(rt: ^Runtime, exit: ^Motion_Exit) {
	state := rt.motion_presence
	for owner in exit.owners {
		delete_key(&rt.semantic_surfaces, owner)
		delete_key(&rt.computed_styles, owner)
		issue248_surface_effect_forget_owner(rt, owner)
		gpu_surface_point_markers_destroy(rt, owner)
		gpu_surface_stroke_path_destroy(rt, owner)
		gpu_surface_drawing_destroy(rt, owner)
		if resource, found := state.resources[owner]; found {
			text_run_destroy(&resource.run)
			delete(resource.spans)
			delete(resource.samples)
			delete(resource.segments)
			delete(resource.circles)
			delete(resource.rectangles)
			free(resource, rt.persistent_allocator)
			delete_key(&state.resources, owner)
		}
	}
	delete(exit.owners)
	delete(exit.commands)
	delete(exit.clips)
	free(exit, rt.persistent_allocator)
}

@(private)
motion_exit_remove :: proc(rt: ^Runtime, index: int) {
	state := rt.motion_presence
	exit := state.exits[index]
	if exit.parent != 0 { presentation_output_mark_node_dirty(rt, exit.parent) } else { presentation_outputs_mark_all_dirty(rt) }
	motion_exit_free(rt, exit)
	ordered_remove(&state.exits, index)
	rt.composition_rebuild = true
}

@(private)
motion_exits_drop :: proc(rt: ^Runtime) {
	for motion_exits_active(rt) {
		motion_exit_remove(rt, len(rt.motion_presence.exits)-1)
		rt.motion_presence.stats.dropped += 1
	}
}

// The scroll region of a virtual list, given the container of its rows.
@(private)
motion_presence_list_of :: proc(rt: ^Runtime, rows: Node_ID) -> ^Node {
	container, found := rt.nodes[rows]
	if !found || container.kind != .Virtual_List { return nil }
	return rt.nodes[container.parent]
}

// motion_presence_begin runs before reconciliation changes anything: the
// retained tree and the display list still describe what was last presented.
@(private)
motion_presence_begin :: proc(rt: ^Runtime, desired, reused: map[Node_ID]bool) {
	state := rt.motion_presence
	if state == nil { return }
	// An exit ends with its parent, and before its node returns.
	for index := len(state.exits)-1; index >= 0; index -= 1 {
		exit := state.exits[index]
		if desired[exit.node] {
			if entry, found := &state.entries[exit.node]; found && entry.declared {
				entry.resume = true
				opacity := motion_scalar_sample(exit.opacity, rt.motion_time)
				moved := motion_translation_sample(exit.translation, rt.motion_time)
				entry.from_opacity = f64(exit.base_opacity)*opacity.value
				entry.from_opacity_velocity = f64(exit.base_opacity)*opacity.velocity
				entry.from = {f64(exit.base_translation[0])+moved.value.x, f64(exit.base_translation[1])+moved.value.y}
				entry.from_velocity = moved.velocity
			}
			state.stats.resumed += 1
			motion_exit_remove(rt, index)
		} else if motion_is_cut(rt, exit.parent) ||
			exit.parent != 0 && motion_presence_leaves(rt, exit.parent, desired, reused) {
			state.stats.dropped += 1
			motion_exit_remove(rt, index)
		}
	}
	for rows, &list in state.lists {
		scroll := motion_presence_list_of(rt, rows)
		list.stable = scroll != nil && scroll.scroll_offset_y == list.offset
		if !list.stable { continue }
		// With no row in common it is another list, which takes its place whole.
		list.stable = false
		for row in rt.nodes[rows].children { if desired[row] { list.stable = true; break } }
	}
	leaving := make([dynamic]Node_ID, 0, allocator=rt.scratch_allocator)
	defer delete(leaving)
	for id, &entry in state.entries {
		node, found := rt.nodes[id]
		if !found {
			parent, parent_found := motion_presence_described_parent(rt, id)
			entry.fresh = parent_found && (parent == 0 && len(rt.nodes) > 0 || rt.nodes[parent] != nil)
			continue
		}
		if desired[id] { continue }
		if node.parent != 0 {
			// Retirement reads only the children of explicitly described parents.
			if !desired[node.parent] || reused[node.parent] { continue }
			if motion_presence_list_of(rt, node.parent) != nil {
				list, listed := state.lists[node.parent]
				if !listed || !list.stable { continue }
			}
		}
		if !motion_is_cut(rt, node.parent) { append(&leaving, id) }
	}
	for id in leaving {
		if !motion_exit_capture(rt, id, state.entries[id].offset, desired) { state.stats.dropped += 1 }
	}
}

// Whether retirement reaches the node through any ancestor.
@(private)
motion_presence_leaves :: proc(rt: ^Runtime, id: Node_ID, desired, reused: map[Node_ID]bool) -> bool {
	for current := id; current != 0; {
		node, found := rt.nodes[current]
		if !found { return true }
		if !desired[current] && (node.parent == 0 || desired[node.parent] && !reused[node.parent]) { return true }
		if desired[current] { return false }
		current = node.parent
	}
	return false
}

@(private)
motion_presence_described_parent :: proc(rt: ^Runtime, id: Node_ID) -> (parent: Node_ID, found: bool) {
	if first, seen := rt.seen[id]; seen && int(first.pending_index) < len(rt.pending) {
		item := &rt.pending[first.pending_index]
		if item.kind == .Description && item.description.id == id { return item.description.parent, true }
	}
	return
}

@(private)
motion_exit_origin :: proc(parent: ^Node, translation: [2]f32) -> [2]f32 {
	return {parent.bounds.x-parent.scroll_offset_x+translation[0], parent.bounds.y-parent.scroll_offset_y+translation[1]}
}

// motion_exit_capture turns the node's part of the display list into an exit.
// It refuses, and the node then simply disappears, rather than keep part of it.
@(private)
motion_exit_capture :: proc(rt: ^Runtime, id: Node_ID, offset: [2]f32, desired: map[Node_ID]bool) -> bool {
	state := rt.motion_presence
	root := rt.nodes[id]
	if !rt.motion_clock_initialized || state.viewport != rt.viewport ||
		rt.drag.phase == .Dragging || rt.lighting_marker_present || root.style_environment.accessibility.reduce_motion ||
		style_root_accessibility_observation_get(rt).preferences.reduce_motion { return false }
	// The content of a window goes with it, not into another window.
	for output in rt.presentation_outputs { if output.root == id { return false } }
	policy := style_theme_motion_policy(rt, root.style_environment.theme)
	if !motion_theme_policy_valid(policy) || len(state.exits) >= MOTION_EXIT_MAX_COUNT { return false }
	inherited := compose_inherited_presentation(rt, id)
	if !inherited.valid { return false }

	// The subtree in paint order. rounded is the innermost clip around each.
	Member :: struct { id: Node_ID, rounded: int }
	members := make([dynamic]Member, 0, 32, rt.scratch_allocator)
	defer delete(members)
	rounded := make(map[Node_ID]int, allocator=rt.scratch_allocator)
	defer delete(rounded)
	clips := make([dynamic]Motion_Exit_Clip, 0, rt.persistent_allocator)
	taken := false
	defer if !taken { delete(clips) }
	stack := make([dynamic]Member, 0, 32, rt.scratch_allocator)
	defer delete(stack)
	append(&stack, Member{id, 0})
	start := -1
	for len(stack) > 0 {
		member := pop(&stack)
		node, found := rt.nodes[member.id]
		if !found || !node.active { continue }
		if len(members) >= MOTION_EXIT_MAX_NODES { return false }
		append(&members, member)
		rounded[member.id] = member.rounded
		if start < 0 && node.display_index >= 0 { start = node.display_index }
		inside := member.rounded
		if shape, shaped := rounded_clip_for_node(rt, node); shaped {
			append(&clips, Motion_Exit_Clip{shape, inside})
			inside = len(clips)
		}
		#reverse for child in node.children { append(&stack, Member{child, inside}) }
	}
	if start < 0 { return true }

	used, bytes := 0, 0
	for exit in state.exits { used += len(exit.commands); bytes += exit.bytes }
	picked := make([dynamic]int, 0, 64, rt.scratch_allocator)
	defer delete(picked)
	end := start
	for ; end < len(rt.display_target); end += 1 {
		command := &rt.display_target[end]
		// An earlier exit in or beside the subtree. It is not this one's to keep.
		if u64(command.owner) >= MOTION_EXIT_OWNER_BASE && command.owner not_in rounded { continue }
		if _, inside := rounded[command.owner]; !inside { break }
		if desired[command.owner] { continue } // it lives on somewhere else
		node := rt.nodes[command.owner]
		if node.display_index < 0 { return false }
		at := end-node.display_index
		// A focus outline would say that something here still has the focus.
		if at >= node.focus_paint_first && at < node.focus_paint_first+node.focus_paint_count { continue }
		if at >= len(node.paint) && (node.kind == .Button || rt.focused == node.id) { continue }
		if paint_command_is_effects_boundary(command^) { return false }
		#partial switch payload in command.payload {
		case Surface_Paint:
			if payload.material_group != MATERIAL_GROUP_NONE { return false }
			if command.semantic_surface_gradient && issue248_surface_gradient_is_declared(rt, node.id) { return false }
		case Text_Paint:
			if payload.run.generation == 0 { continue }
			if payload.run.source != .Retained || Node_ID(payload.run.resource) != node.id { return false }
		case Geometry_Paint:
			if payload.geometry.resource != node.id { return false }
		}
		shown := rect_intersection(paint_rect_translate(command.bounds, command.translation), command.clip)
		if command.opacity <= 0 || shown.w <= 0 || shown.h <= 0 { continue }
		if used+len(picked) >= MOTION_EXIT_MAX_COMMANDS { return false }
		append(&picked, end)
	}
	if len(picked) == 0 { return true }
	for member in members {
		if !desired[member.id] { bytes += motion_exit_resource_bytes(rt, rt.nodes[member.id]) }
	}
	if bytes+len(picked)*size_of(Paint_Command) > MOTION_EXIT_MAX_BYTES { return false }

	local := motion_composition_values(rt, id)
	opacity, opacity_status := motion_scalar_create(1, 0, 0, policy.opacity, rt.motion_time)
	away := Motion_Vector2{f64(offset[0]-local.translation[0]), f64(offset[1]-local.translation[1])}
	translation, translation_status := motion_translation_create({}, away, {}, policy.translation, rt.motion_time)
	if opacity_status != .Ok || translation_status != .Ok { return false }

	taken = true
	exit := new(Motion_Exit, allocator=rt.persistent_allocator)
	exit^ = Motion_Exit{
		node=id, parent=root.parent, after=motion_exit_previous_sibling(rt, root, desired),
		commands=make([dynamic]Paint_Command, 0, len(picked), rt.persistent_allocator),
		owners=make([dynamic]Node_ID, 0, rt.persistent_allocator),
		clips=clips,
		clip=rect_intersection(inherited.stationary_clip, inherited.translated_clip),
		opacity=opacity, translation=translation, presented_opacity=1,
		base_opacity=local.opacity, base_translation=local.translation, started=rt.motion_time,
	}
	if parent, found := rt.nodes[root.parent]; found {
		exit.origin = motion_exit_origin(parent, {
			inherited.presentation.translation[0]-local.translation[0],
			inherited.presentation.translation[1]-local.translation[1],
		})
	}
	names := make(map[Node_ID]Node_ID, allocator=rt.scratch_allocator)
	defer delete(names)
	for index in picked {
		command := rt.display_target[index]
		owner, named := names[command.owner]
		if !named {
			owner = motion_exit_take(rt, exit, rt.nodes[command.owner], rounded[command.owner])
			names[command.owner] = owner
		}
		command.owner = owner
		#partial switch &payload in command.payload {
		case Text_Paint: payload.run = {.Exit, u64(owner), state.resources[owner].generation}
		case Geometry_Paint: payload.geometry = {owner, state.resources[owner].generation}
		}
		append(&exit.commands, command)
	}
	exit.bytes += len(exit.commands)*size_of(Paint_Command)
	append(&state.exits, exit)
	state.stats.started += 1
	rt.composition_rebuild = true
	motion_diagnostic_record(rt, .Exit_Started, id, source=state.entries[id].source, cause=trace_current_cause(rt),
		detail_value=Motion_Vector2{f64(len(exit.commands)), f64(exit.bytes)})
	motion_request_presentation(rt, "a node left visibly")
	if exit.parent != 0 { presentation_output_mark_node_dirty(rt, exit.parent) }
	return true
}

@(private)
motion_exit_previous_sibling :: proc(rt: ^Runtime, node: ^Node, desired: map[Node_ID]bool) -> (previous: Node_ID) {
	siblings := rt.top_level[:]
	if parent, found := rt.nodes[node.parent]; found { siblings = parent.children[:] }
	for sibling in siblings {
		if sibling == node.id { return }
		if desired[sibling] { previous = sibling }
	}
	return
}

@(private)
motion_exit_resource_bytes :: proc(rt: ^Runtime, node: ^Node) -> int {
	run := &node.text_run
	bytes := len(run.value)+len(run.source_value)+cap(run.glyphs)*size_of(Text_Glyph)+cap(run.lines)*size_of(Text_Line)+
		cap(node.surface_samples)*size_of(f32)+cap(node.surface_segments)*size_of(GPU_Surface_Line_Segment)+
		cap(node.surface_circles)*size_of(GPU_Surface_Filled_Circle)+cap(node.surface_rectangles)*size_of(GPU_Surface_Filled_Rectangle)
	if drawing, found := rt.gpu_surface_drawings[node.id]; found {
		bytes += cap(drawing.triangles)*size_of(type_of(drawing.triangles[0]))+cap(drawing.order)*size_of(type_of(drawing.order[0]))
	}
	return bytes
}

// motion_exit_take moves what the node's commands draw to a new owner. The
// node keeps nothing of it, so retirement frees nothing twice.
@(private)
motion_exit_take :: proc(rt: ^Runtime, exit: ^Motion_Exit, node: ^Node, rounded: int) -> Node_ID {
	state := rt.motion_presence
	state.sequence += 1
	owner := Node_ID(MOTION_EXIT_OWNER_BASE+state.sequence)
	exit.bytes += motion_exit_resource_bytes(rt, node)
	resource := new(Motion_Exit_Resource, allocator=rt.persistent_allocator)
	resource^ = Motion_Exit_Resource{
		exit=exit, generation=paint_next_resource_generation(rt), rounded=rounded,
		run=node.text_run, spans=node.text_paint_spans, revision=node.surface_payload_revision,
		samples=node.surface_samples, segments=node.surface_segments,
		circles=node.surface_circles, rectangles=node.surface_rectangles,
	}
	node.text_run, node.text_run_valid, node.text_paint_spans = {}, false, nil
	node.surface_samples, node.surface_segments, node.surface_circles, node.surface_rectangles = nil, nil, nil, nil
	motion_exit_rekey(&rt.semantic_surfaces, node.id, owner)
	motion_exit_rekey(&rt.computed_styles, node.id, owner)
	issue248_surface_effect_rekey(rt, node.id, owner)
	motion_exit_rekey(&rt.gpu_surface_point_markers, node.id, owner)
	motion_exit_rekey(&rt.gpu_surface_stroke_paths, node.id, owner)
	motion_exit_rekey(&rt.gpu_surface_drawings, node.id, owner)
	state.resources[owner] = resource
	append(&exit.owners, owner)
	return owner
}

@(private)
motion_exit_rekey :: proc(values: ^map[Node_ID]$V, from, to: Node_ID) {
	if value, found := values[from]; found {
		values[to] = value
		delete_key(values, from)
	}
}

@(private)
motion_exit_resource :: proc(rt: ^Runtime, owner: Node_ID) -> ^Motion_Exit_Resource {
	if rt == nil || rt.motion_presence == nil { return nil }
	return rt.motion_presence.resources[owner]
}

// motion_exit_rounded_clip walks the rounded clips an exit command was drawn
// under. Start with previous=0; it ends with found=false, and parent is then
// the live node whose own clips still apply.
motion_exit_rounded_clip :: proc(rt: ^Runtime, owner: Node_ID, previous: int) -> (shape: Rounded_Clip, next: int, parent: Node_ID, found: bool) {
	resource := motion_exit_resource(rt, owner)
	if resource == nil { return }
	exit := resource.exit
	next = resource.rounded if previous == 0 else exit.clips[previous-1].outer
	if next == 0 { return {}, 0, exit.parent, false }
	shape = exit.clips[next-1].shape
	shape.bounds = paint_rect_translate(shape.bounds, exit.drawn)
	return shape, next, exit.parent, true
}

// motion_presence_sync runs after layout and layout continuity.
@(private)
motion_presence_sync :: proc(rt: ^Runtime) {
	defer clear(&rt.motion_cuts)
	state := rt.motion_presence
	if state == nil { return }
	resized := state.viewport != rt.viewport
	state.viewport = rt.viewport
	if len(state.exits) > 0 &&
		(resized || style_root_accessibility_observation_get(rt).preferences.reduce_motion) { motion_exits_drop(rt) }
	for index := len(state.exits)-1; index >= 0; index -= 1 {
		parent, found := rt.nodes[state.exits[index].parent]
		// An unchanged structure skips motion_presence_begin, but can be a cut.
		if found && parent.style_environment.accessibility.reduce_motion || motion_is_cut(rt, state.exits[index].parent) {
			state.stats.dropped += 1
			motion_exit_remove(rt, index)
		}
	}
	ended := make([dynamic]Node_ID, 0, allocator=rt.scratch_allocator)
	defer delete(ended)
	for id, &entry in state.entries {
		node, found := rt.nodes[id]
		_, described := rt.seen[id]
		if !found || described && !entry.declared {
			append(&ended, id)
			continue
		}
		if described { entry.declared = false }
		fresh := entry.fresh
		entry.fresh = false
		if fresh && !resized && !motion_is_cut(rt, node.parent) {
			enters := true
			if scroll := motion_presence_list_of(rt, node.parent); scroll != nil {
				list, listed := state.lists[node.parent]
				enters = listed && list.stable && list.height == scroll.scroll_viewport_bounds.h
			}
			if enters || entry.resume { motion_presence_enter(rt, node, entry) }
		}
		entry.resume = false
	}
	for id in ended { delete_key(&state.entries, id) }
	clear(&ended)
	for rows in state.lists { if motion_presence_list_of(rt, rows) == nil { append(&ended, rows) } }
	for rows in ended { delete_key(&state.lists, rows) }
	for id in state.entries {
		rows := rt.nodes[id].parent
		if scroll := motion_presence_list_of(rt, rows); scroll != nil {
			state.lists[rows] = {offset=scroll.scroll_offset_y, height=scroll.scroll_viewport_bounds.h}
		}
	}
}

@(private)
motion_presence_enter :: proc(rt: ^Runtime, node: ^Node, entry: Motion_Presence_Entry) {
	if !rt.motion_clock_initialized || node.style_environment.accessibility.reduce_motion ||
		style_root_accessibility_observation_get(rt).preferences.reduce_motion { return }
	policy := style_theme_motion_policy(rt, node.style_environment.theme)
	if !motion_theme_policy_valid(policy) { return }
	from, from_velocity := Motion_Vector2{f64(entry.offset[0]), f64(entry.offset[1])}, Motion_Vector2{}
	seen, seen_velocity := f64(0), f64(0)
	if entry.resume {
		from, from_velocity = entry.from, entry.from_velocity
		seen, seen_velocity = entry.from_opacity, entry.from_opacity_velocity
	}
	opacity, opacity_status := motion_scalar_create(seen, 1, seen_velocity, policy.opacity, rt.motion_time)
	translation, translation_status := motion_translation_create(from, {}, from_velocity, policy.translation, rt.motion_time)
	if opacity_status != .Ok || translation_status != .Ok { return }
	if !entry.resume {
		opacity.delay_ns, translation.x.delay_ns, translation.y.delay_ns = entry.delay_ns, entry.delay_ns, entry.delay_ns
	}
	_, existed := rt.motion_owners[node.id]
	if _, status := motion_owner_begin(rt, node.id); status != .Ok { return }
	owner := rt.motion_owners[node.id]
	fade := motion_scalar_sample(opacity, rt.motion_time)
	owner.opacity, owner.has_opacity = opacity, true
	owner.presented_opacity = motion_clamp_opacity(fade.value)
	owner.opacity_sampled_at = rt.motion_time
	owner.opacity_active, owner.opacity_deadline_established = fade.active, fade.deadline_established
	if !owner.continuity { owner.continuity_clip_policy = owner.clip_policy }
	move := motion_translation_sample(translation, rt.motion_time)
	owner.translation, owner.has_translation = translation, true
	owner.presented_translation = {f32(move.value.x), f32(move.value.y)}
	owner.translation_sampled_at = rt.motion_time
	owner.translation_active, owner.translation_deadline_established = move.active, move.deadline_established
	owner.continuity, owner.clip_policy = move.active, .Follow_Visual if move.active else owner.clip_policy
	owner.presence, owner.presence_owned = true, !existed
	owner.intent, owner.source, owner.cause = .Settle, entry.source, trace_current_cause(rt)
	rt.motion_owners[node.id] = owner
	motion_request_presentation(rt, "a node entered visibly", node.id)
	motion_diagnostic_record(rt, .Presence_Entered, node.id, source=entry.source, cause=owner.cause)
}

// motion_presence_conclude ends an entrance that has come to rest, and says
// whether the record existed only for it.
@(private)
motion_presence_conclude :: proc(owner: ^Motion_Retained_Owner) -> (release: bool) {
	if !owner.presence || owner.opacity_active || owner.translation_active { return false }
	owner.presence = false
	release = owner.presence_owned && !owner.has_surface_color && owner.style_transition == nil &&
		owner.opacity.target == 1 && owner.translation.x.target == 0 && owner.translation.y.target == 0
	owner.presence_owned = false
	return
}

@(private)
motion_exits_activity :: proc(rt: ^Runtime, active_owners, active_properties: ^int) {
	if !motion_exits_active(rt) { return }
	active_owners^ += len(rt.motion_presence.exits)
	active_properties^ += 2*len(rt.motion_presence.exits)
}

@(private)
motion_exits_tick :: proc(rt: ^Runtime, at: Motion_Time, result: ^Motion_Tick_Result) {
	if !motion_exits_active(rt) { return }
	state := rt.motion_presence
	result.changed_owners += len(state.exits)
	for index := len(state.exits)-1; index >= 0; index -= 1 {
		exit := state.exits[index]
		fade := motion_scalar_sample(exit.opacity, at)
		move := motion_translation_sample(exit.translation, at)
		if fade.status != .Ok || move.status != .Ok || !fade.active || fade.value <= MOTION_EXIT_INVISIBLE ||
			i64(at)-i64(exit.started) >= MOTION_EXIT_MAX_NS {
			state.stats.finished += 1
			motion_exit_remove(rt, index)
			continue
		}
		exit.presented_opacity = motion_clamp_opacity(fade.value)
		exit.presented_translation = {f32(move.value.x), f32(move.value.y)}
		if exit.parent != 0 { presentation_output_mark_node_dirty(rt, exit.parent) }
	}
	rt.composition_rebuild = true
	motion_exits_activity(rt, &result.active_owners, &result.active_properties)
	motion_request_presentation(rt, "a visible exit was sampled")
}

// motion_exits_compose paints the exits that follow `after` among the children
// of `parent`, or the roots.
@(private)
motion_exits_compose :: proc(rt: ^Runtime, parent: ^Node, after: Node_ID, translation: [2]f32) {
	if !motion_exits_active(rt) { return }
	parent_id := parent.id if parent != nil else 0
	for exit in rt.motion_presence.exits {
		if exit.parent != parent_id { continue }
		position := exit.after
		if position != 0 {
			// Its sibling may have gone or moved to another parent since.
			sibling, found := rt.nodes[position]
			if !found || sibling.parent != parent_id { position = 0 }
		}
		if position != after { continue }
		ride := [2]f32{}
		if parent != nil {
			origin := motion_exit_origin(parent, translation)
			ride = {origin[0]-exit.origin[0], origin[1]-exit.origin[1]}
		}
		exit.drawn = {ride[0]+exit.presented_translation[0], ride[1]+exit.presented_translation[1]}
		around := paint_rect_translate(exit.clip, ride)
		for command in exit.commands {
			drawn := command
			drawn.opacity *= exit.presented_opacity
			drawn.translation[0] += exit.drawn[0]
			drawn.translation[1] += exit.drawn[1]
			drawn.translating = true
			drawn.clip = rect_intersection(paint_rect_translate(command.clip, exit.drawn), around)
			append(&rt.display_target, drawn)
			rt.stats.composition_nodes_visited += 1
		}
	}
}
