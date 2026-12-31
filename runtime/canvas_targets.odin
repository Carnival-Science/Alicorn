package alicorn

import "core:fmt"
import "core:math"
import "core:slice"

// Canvas targets (#339, experimental) are the parts of a described drawing that a
// person can point at, choose and press. The application says where they are while
// it draws, under its own numbers. Alicorn keeps them with the drawing, finds the
// one that is meant, and says what was done to it. A target is no node: it costs
// 72 bytes and its name.
//
// The application keeps what is selected, moved or open. Alicorn keeps what the
// pointer is over and what it holds, both by number, so that they stay with the
// same thing when the targets are described in another order or in other places.

Canvas_Target_ID :: distinct u64 // 0 is none

CANVAS_TARGET_REACH :: f32(6)
// CANVAS_DRAG_START is how far the pointer goes, in logical units, before a press
// is a drag.
CANVAS_DRAG_START :: f32(4)
// How many targets on each side of the current one assistive technology is told of.
// It is always told how many there are, and which of them these are.
CANVAS_SEMANTIC_NEIGHBOURS :: 8
CANVAS_TARGETS_NAMESPACE :: u64(0x43414E5641535401)

Canvas_Targets_Options :: struct {
	// What the canvas is, and what else to know of it, for assistive technology.
	label, description: string,
	// The application's own selection. The arrow keys go on from it.
	current: Canvas_Target_ID,
	// How far beside a target still counts, in logical units. Zero is a little,
	// for a hand that is not exact. Negative is none.
	reach: f32,
	// Shows the name of a target after a rest on it.
	tooltips: bool,
	disabled: bool,
	// Lets a person select what lies in an area. See canvas_area.odin.
	area: Canvas_Area_Options,
}

Canvas_Area_Options :: struct {
	shape: Canvas_Area_Shape,
	// Only with Shift, or Ctrl or Cmd, held. The ground then drags as before without
	// them, and an area can also begin on a target.
	with_modifier: bool,
	// Says what is inside each time that is something else, with done false.
	live: bool,
	color: Color, // of the outline; zero is that of the keyboard focus
}

Canvas_Event_Kind :: enum {
	None,
	Press,    // of a target, or of the ground: target 0
	Drag,     // a press that moved; each movement
	Release,
	Cancel,   // the press is over and nothing should come of it
	Current,  // a key or assistive technology asks for another current target
	Activate, // Return or Space on the current target
	Context,  // the secondary button
	Area,     // an area was drawn; see canvas_area_targets for what is in it
}

Canvas_Event :: struct {
	kind: Canvas_Event_Kind,
	target: Canvas_Target_ID, // of a drag and release, the one that was pressed
	at, from: [2]f32, // logical, from the canvas's corner; from is where it was pressed
	dragged: bool,
	click_count: u8,
	modifiers: Input_Modifiers,
	// Of an area: what to do with what is inside, and whether it is finished.
	operation: Canvas_Area_Operation,
	done: bool,
}

Canvas_Targets_State :: struct {
	node: Node_ID,
	hovered, held: Canvas_Target_ID,
	// Whether to show that the canvas has the keyboard.
	focused: bool,
}

// Canvas_Target_Shape is a disc about a center, an area between opposite corners, or
// a line between two ends. A radius makes each of them larger.
Canvas_Target_Shape :: enum u16 { Disc, Area, Line }

// As GPU_Surface_Drawing_Command: no padding, so equal ones are equal bytes.
@(private)
Drawing_Target :: struct {
	id: Canvas_Target_ID,
	a, b: GPU_Surface_Drawing_Position,
	shape: Canvas_Target_Shape,
	pointer_only: b16,
	radius: f32,
	clip: i32,
	layer: i32,
	name_first, name_count: i32,
	parts: [2]i32, // as in a command
}
#assert(size_of(Drawing_Target) == 72)

// Canvas_Target_Index finds targets by place. It is made when first asked for
// after they or the size changed.
@(private)
Canvas_Target_Index :: struct {
	width, height, reach, cell: f32,
	columns, rows: int,
	first: [dynamic]i32, // of each cell, in members; one more than there are cells
	members: [dynamic]i32,
	large: [dynamic]i32, // over too many cells to be in each
}

@(private)
Canvas_Targets :: struct {
	targets: [dynamic]Drawing_Target,
	names: [dynamic]u8,
	index: Canvas_Target_Index,
	indexed: bool,
	reach: f32,
	tooltips: bool,
	area: Canvas_Area_Options,
	collection: Semantic_ID,
	realized: Canvas_Realized,
	// The press under way.
	held: Canvas_Target_ID,
	pressed, dragged: bool,
	from: [2]f32,
	// Where the keys go on from within one description.
	current: Canvas_Target_ID,
}

@(private)
Canvas_Pending_Targets :: struct {
	declared: bool,
	options: Canvas_Targets_Options,
	first, count, first_name, name_count: int,
	realized: Canvas_Realized,
}

// Canvas_Realized is which targets assistive technology has, by their index.
@(private)
Canvas_Realized :: struct { targets: [2*CANVAS_SEMANTIC_NEIGHBOURS+1]i32, count: int }

@(private)
Canvas_Request :: struct { node: Node_ID, target: Canvas_Target_ID, activate: bool }

@(private)
Canvas_Hover :: struct { node: Node_ID, target: Canvas_Target_ID }

// canvas_targets_declare makes the open canvas one that can be pointed at and
// reached by the keyboard. Call it before the first target.
canvas_targets_declare :: proc(ui: ^UI, node: Node_ID, options: Canvas_Targets_Options) -> (state: Canvas_Targets_State) {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open { return }
	rt := ui.runtime
	r := &rt.drawing_recorder
	last := &r.pending[len(r.pending)-1]
	if last.node != node || last.targets.declared { return }
	last.targets.declared = true
	last.targets.options = options
	state.node = node
	if options.disabled { return }
	for i := len(rt.pending)-1; i >= 0; i -= 1 {
		item := &rt.pending[i]
		if item.kind != .Description || item.description.id != node { continue }
		item.description.surface_interaction = .Pointer
		item.description.focusable = true
		break
	}
	_ = interaction_scope_register(rt, node, nil, {
		keys={.Left, .Right, .Up, .Down, .Home, .End, .Page_Up, .Page_Down, .Return, .Toggle} +
			({.Escape} if canvas_pressed(rt, node) else {}),
		pointers={.Primary_Down, .Secondary_Down},
	})
	if rt.canvas_hover.node == node { state.hovered = rt.canvas_hover.target }
	if kept, found := rt.canvas_targets[node]; found {
		kept.current = options.current
		if kept.pressed { state.held = kept.held }
	}
	state.focused = rt.focus_visible && focused_node(rt) == node
	return
}

@(private="file")
canvas_pressed :: proc(rt: ^Runtime, node: Node_ID) -> bool {
	kept, found := rt.canvas_targets[node]
	return found && kept.pressed
}

// canvas_target_declare says that something can be pointed at. Its place is under
// the transforms and clip that are open, like that of what is drawn. The nearest
// within reach is meant. Where several lie under the pointer, it is of discs the one
// whose center is nearest, then the one of the highest layer, and then the last one,
// which is painted over the others.
//
// One that is for the pointer only is not offered to the keyboard and to assistive
// technology. What it does must then be possible in another way.
canvas_target_declare :: proc(
	ui: ^UI, id: Canvas_Target_ID, shape: Canvas_Target_Shape, a, b: GPU_Surface_Point, radius: f32, name: string, layer: i32, pointer_only := false,
) -> bool {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open || id == 0 { return false }
	rt := ui.runtime
	r := &rt.drawing_recorder
	last := &r.pending[len(r.pending)-1]
	if !last.targets.declared {
		append_diagnostic(rt, "a canvas target was described in a canvas that takes no input.\nSuggestion: call ui.canvas_targets first in that canvas.")
		return false
	}
	first, second := drawing_place(r, a), drawing_place(r, b)
	if !drawing_position_valid(first) || !drawing_position_valid(second) || !gpu_surface_geometry_scalar_valid(radius) || radius < 0 { return false }
	clip := i32(0)
	if len(r.open_clips) > 0 { clip = i32(r.open_clips[len(r.open_clips)-1]) }
	name_first := len(r.target_names)-last.targets.first_name
	append(&r.target_names, name)
	append(&r.targets, Drawing_Target{
		id=id, a=first, b=second, shape=shape, pointer_only=b16(pointer_only), radius=radius, clip=clip, layer=layer,
		name_first=i32(name_first), name_count=i32(len(name)), parts=drawing_open_parts(r),
	})
	return true
}

// canvas_targets_described tells assistive technology of the targets when the
// canvas is closed: a list box with all of them counted and the ones around the
// current one present, so that no number of them makes an update large.
@(private)
canvas_targets_described :: proc(ui: ^UI, entry: ^GPU_Surface_Pending_Drawing) {
	rt := ui.runtime
	r := &rt.drawing_recorder
	pending := &entry.targets
	pending.count = len(r.targets)-pending.first
	pending.name_count = len(r.target_names)-pending.first_name
	if !pending.declared || pending.options.disabled { return }
	targets := r.targets[pending.first:]
	at, count := 0, 0
	selected: Semantic_ID
	for target in targets {
		if target.pointer_only { continue }
		if target.id == pending.options.current && selected == {} {
			at, selected = count, canvas_target_semantic_id(entry.node, target.id)
		}
		count += 1
	}
	first := max(0, at-CANVAS_SEMANTIC_NEIGHBOURS)
	last := min(count, at+CANVAS_SEMANTIC_NEIGHBOURS+1)
	id := semantic_visual_id(entry.node)
	collection := semantic_collection_begin(ui, entry.node, id, .List_Box, pending.options.label, u64(count),
		selected_id=selected, current_id=selected, realized_first=u64(first), realized_last=u64(last))
	for i := len(rt.pending)-1; i >= 0; i -= 1 {
		item := &rt.pending[i]
		if item.kind != .Description || item.description.id != entry.node { continue }
		item.semantic.description = described_text(rt, pending.options.description)
		break
	}
	position := -1
	for target, i in targets {
		if target.pointer_only { continue }
		position += 1
		if position < first { continue }
		if position >= last { break }
		pending.realized.targets[pending.realized.count] = i32(i)
		pending.realized.count += 1
		item_id := canvas_target_semantic_id(entry.node, target.id)
		item := Semantic_Node_Description{
			id=item_id, role=.List_Box_Option,
			label=string(r.target_names[pending.first_name+int(target.name_first):][:target.name_count]),
			states={.Selected} if item_id == selected else {},
			actions={.Focus, .Select, .Press},
			tree_order=u64(position),
		}
		// Known from the last layout; corrected after this one.
		if entity, found := rt.semantic_entities[item_id]; found { item.bounds, item.has_bounds = entity.node.bounds, entity.node.has_bounds }
		_ = semantic_collection_virtual_item(ui, collection, u64(position), item)
	}
}

@(private)
canvas_target_semantic_id :: proc(node: Node_ID, target: Canvas_Target_ID) -> Semantic_ID {
	return {namespace=hash_mix(CANVAS_TARGETS_NAMESPACE, u64(node)), value=u64(target)}
}

// canvas_targets_commit keeps what a description said, where it differs. It runs
// after layout and before the accessibility tree is published.
@(private)
canvas_targets_commit :: proc(rt: ^Runtime) {
	for entry in rt.drawing_recorder.pending {
		if node, found := rt.nodes[entry.node]; found && node != nil && node.active { canvas_targets_keep(rt, node, entry) }
	}
}

@(private="file")
canvas_targets_keep :: proc(rt: ^Runtime, node: ^Node, entry: GPU_Surface_Pending_Drawing) {
	kept, exists := rt.canvas_targets[entry.node]
	if !entry.targets.declared || entry.targets.options.disabled {
		if exists { canvas_targets_destroy(rt, entry.node) }
		return
	}
	r := &rt.drawing_recorder
	targets := r.targets[entry.targets.first:][:entry.targets.count]
	names := r.target_names[entry.targets.first_name:][:entry.targets.name_count]
	if !exists {
		kept = new(Canvas_Targets, rt.persistent_allocator)
		kept.targets.allocator = rt.persistent_allocator
		kept.names.allocator = rt.persistent_allocator
		kept.index.first.allocator = rt.persistent_allocator
		kept.index.members.allocator = rt.persistent_allocator
		kept.index.large.allocator = rt.persistent_allocator
		rt.canvas_targets[entry.node] = kept
	}
	options := entry.targets.options
	kept.reach = CANVAS_TARGET_REACH if options.reach == 0 else max(0, options.reach)
	kept.tooltips, kept.area = options.tooltips, options.area
	kept.collection = semantic_visual_id(entry.node)
	kept.realized = entry.targets.realized
	if !slice.equal(kept.targets[:], targets) || !slice.equal(kept.names[:], names) {
		if exists && rt.stale_probe != nil { canvas_targets_note_stale(rt, node, kept, targets, names) }
		clear(&kept.targets)
		append(&kept.targets, ..targets)
		clear(&kept.names)
		append(&kept.names, ..names)
		kept.indexed = false
		// A target that is gone is no longer pointed at. One that moved still is,
		// until the pointer moves: what is drawn for it may be what moved it.
		if hover := rt.canvas_hover; hover.node == entry.node && hover.target != 0 {
			if _, found := canvas_target_find(kept, hover.target); !found { canvas_hover_set(rt, {entry.node, 0}) }
		}
	}
	canvas_targets_sync_bounds(rt, node)
}

@(private="file")
canvas_targets_note_stale :: proc(rt: ^Runtime, node: ^Node, kept: ^Canvas_Targets, targets: []Drawing_Target, names: []u8) {
	describe :: proc(targets: []Drawing_Target, names: []u8, i: int) -> string {
		if i >= len(targets) { return "no target" }
		t := targets[i]
		return fmt.tprintf("target %d %q at (%v%+vpx, %v%+vpx)", u64(t.id), string(names[t.name_first:][:t.name_count]), t.a.at.x, t.a.logical.x, t.a.at.y, t.a.logical.y)
	}
	for i in 0..<max(len(targets), len(kept.targets)) {
		before, after := describe(kept.targets[:], kept.names[:], i), describe(targets, names, i)
		if before == after && i < len(targets) && i < len(kept.targets) && kept.targets[i] == targets[i] { continue }
		stale_probe_note_drawing(rt, node, i, before, after)
		return
	}
}

// canvas_targets_sync_bounds says where the targets are that assistive technology
// knows of. It runs when they or the canvas have moved.
@(private)
canvas_targets_sync_bounds :: proc(rt: ^Runtime, node: ^Node) {
	kept, found := rt.canvas_targets[node.id]
	if !found { return }
	bounds := layout_node_finalized_geometry(rt, node.id).bounds
	for i in kept.realized.targets[:kept.realized.count] {
		target := kept.targets[i]
		id := canvas_target_semantic_id(node.id, target.id)
		entity, known := rt.semantic_entities[id]
		if !known { continue }
		low, high := canvas_target_extent(target, {bounds.w, bounds.h})
		size := high-low
		// A point has no size, and something without size is not shown.
		grow := [2]f32{max(0, 2*kept.reach-size.x), max(0, 2*kept.reach-size.y)}/2
		place := Rect{bounds.x+low.x-grow.x, bounds.y+low.y-grow.y, size.x+2*grow.x, size.y+2*grow.y}
		if entity.node.has_bounds && entity.node.bounds == place { continue }
		entity.node.bounds, entity.node.has_bounds = place, true
		rt.semantic_entities[id] = entity
		rt.semantic_pending_changed[id] = true
	}
}

@(private)
canvas_targets_destroy :: proc(rt: ^Runtime, node: Node_ID) {
	kept, found := rt.canvas_targets[node]
	if !found { return }
	canvas_targets_free(rt, kept)
	delete_key(&rt.canvas_targets, node)
	if rt.canvas_hover.node == node { rt.canvas_hover = {} }
	if rt.canvas_area.node == node { canvas_area_end(rt, forget=true) }
}

@(private="file")
canvas_targets_free :: proc(rt: ^Runtime, kept: ^Canvas_Targets) {
	delete(kept.targets)
	delete(kept.names)
	delete(kept.index.first)
	delete(kept.index.members)
	delete(kept.index.large)
	free(kept, rt.persistent_allocator)
}

@(private)
canvas_targets_shutdown :: proc(rt: ^Runtime) {
	for _, kept in rt.canvas_targets { canvas_targets_free(rt, kept) }
	delete(rt.canvas_targets)
	delete(rt.canvas_requests)
}

@(private)
canvas_target_find :: proc(kept: ^Canvas_Targets, id: Canvas_Target_ID) -> (index: int, found: bool) {
	if id == 0 { return }
	for target, i in kept.targets { if target.id == id { return i, true } }
	return
}

@(private="file")
canvas_length :: proc(v: [2]f32) -> f32 { return math.sqrt(v.x*v.x+v.y*v.y) }

@(private)
target_place :: proc(p: GPU_Surface_Drawing_Position, size: [2]f32) -> [2]f32 {
	return {p.at.x*size.x+p.logical.x, p.at.y*size.y+p.logical.y}
}

@(private="file")
canvas_target_extent :: proc(t: Drawing_Target, size: [2]f32) -> (low, high: [2]f32) {
	a, b := target_place(t.a, size), target_place(t.b, size)
	return {min(a.x, b.x)-t.radius, min(a.y, b.y)-t.radius}, {max(a.x, b.x)+t.radius, max(a.y, b.y)+t.radius}
}

@(private)
canvas_target_center :: proc(t: Drawing_Target, size: [2]f32) -> [2]f32 {
	return (target_place(t.a, size)+target_place(t.b, size))/2
}

CANVAS_INDEX_CELLS_OF_ONE :: 64

@(private="file")
canvas_targets_index :: proc(kept: ^Canvas_Targets, size: [2]f32) {
	x := &kept.index
	if kept.indexed && x.width == size.x && x.height == size.y && x.reach == kept.reach { return }
	x.width, x.height, x.reach, kept.indexed = size.x, size.y, kept.reach, true
	// About two targets to a cell when they are spread evenly.
	x.cell = clamp(math.sqrt(2*size.x*size.y/f32(max(1, len(kept.targets)))), 8, 256)
	x.columns = max(1, int(math.ceil(size.x/x.cell)))
	x.rows = max(1, int(math.ceil(size.y/x.cell)))
	resize(&x.first, x.columns*x.rows+1)
	slice.zero(x.first[:])
	clear(&x.large)
	// Counted, then laid out by the counts.
	for pass in 0..<2 {
		for target, i in kept.targets {
			low, high := canvas_target_extent(target, size)
			// One a little outside can still be in reach.
			if high.x < -x.reach || high.y < -x.reach || low.x > size.x+x.reach || low.y > size.y+x.reach { continue }
			from, to := canvas_cells(x, low, high)
			if (to.x-from.x+1)*(to.y-from.y+1) > CANVAS_INDEX_CELLS_OF_ONE {
				if pass == 0 { append(&x.large, i32(i)) }
				continue
			}
			for row in from.y..=to.y {
				for column in from.x..=to.x {
					cell := row*x.columns+column
					if pass == 0 { x.first[cell+1] += 1 } else {
						x.members[x.first[cell]] = i32(i)
						x.first[cell] += 1
					}
				}
			}
		}
		if pass == 0 {
			for cell in 1..<len(x.first) { x.first[cell] += x.first[cell-1] }
			resize(&x.members, int(x.first[len(x.first)-1]))
		} else {
			// Each start has moved on to the next one's.
			for cell := len(x.first)-1; cell > 0; cell -= 1 { x.first[cell] = x.first[cell-1] }
			x.first[0] = 0
		}
	}
}

@(private="file")
canvas_cells :: proc(x: ^Canvas_Target_Index, low, high: [2]f32) -> (from, to: [2]int) {
	count := [2]int{x.columns, x.rows}
	for axis in 0..<2 {
		from[axis] = clamp(int(max(0, low[axis])/x.cell), 0, count[axis]-1)
		to[axis] = clamp(int(max(0, high[axis])/x.cell), 0, count[axis]-1)
	}
	return
}

// target_shown is a target where the pointer sees it, on its way or not.
@(private)
target_shown :: proc(drawing: ^GPU_Surface_Drawing, target: Drawing_Target) -> Drawing_Target {
	t := target
	if drawing == nil || !drawing.motion.active { return t }
	a, b := drawing_part_shift(drawing, t.parts[0]), drawing_part_shift(drawing, t.parts[1])
	t.a.logical = {t.a.logical.x+a.x, t.a.logical.y+a.y}
	t.b.logical = {t.b.logical.x+b.x, t.b.logical.y+b.y}
	return t
}

// canvas_target_at is the target that a place on the canvas means. While parts are on
// their way it is the one that is seen there.
canvas_target_at :: proc(rt: ^Runtime, node: Node_ID, at: [2]f32) -> Canvas_Target_ID {
	if rt == nil { return 0 }
	kept, found := rt.canvas_targets[node]
	if !found || len(kept.targets) == 0 { return 0 }
	bounds := layout_node_finalized_geometry(rt, node).bounds
	size := [2]f32{bounds.w, bounds.h}
	if size.x <= 0 || size.y <= 0 { return 0 }
	drawing := rt.gpu_surface_drawings[node]
	moving := drawing != nil && drawing.motion.active
	if !moving { canvas_targets_index(kept, size) }
	x := &kept.index
	Best :: struct { index: int, distance, center: f32 }
	best := Best{-1, kept.reach, 0}
	consider :: proc(rt: ^Runtime, node: Node_ID, drawing: ^GPU_Surface_Drawing, kept: ^Canvas_Targets, best: ^Best, i: int, at, size: [2]f32) {
		t := target_shown(drawing, kept.targets[i])
		low, high := canvas_target_extent(t, size)
		distance, center: f32
		switch t.shape {
		case .Disc:
			center = canvas_length(at-(low+high)/2)
			distance = max(0, center-t.radius)
		case .Area:
			distance = canvas_length({max(low.x-at.x, 0, at.x-high.x), max(low.y-at.y, 0, at.y-high.y)})
		case .Line:
			from, to := target_place(t.a, size), target_place(t.b, size)
			way := to-from
			along := clamp(((at.x-from.x)*way.x+(at.y-from.y)*way.y)/max(way.x*way.x+way.y*way.y, 1e-6), 0, 1)
			distance = max(0, canvas_length(at-from-way*along)-t.radius)
		}
		if distance > best.distance { return }
		if best.index >= 0 && distance == best.distance {
			other := kept.targets[best.index]
			if t.shape == .Disc && other.shape == .Disc && center != best.center {
				if center > best.center { return }
			} else if t.layer < other.layer || t.layer == other.layer && i < best.index { return }
		}
		if t.clip != 0 && !canvas_target_clip_has(rt, node, t.clip, at, size) { return }
		best^ = {i, distance, center}
	}
	if moving {
		// Their places are other ones in the next frame, so none are kept.
		for i in 0..<len(kept.targets) { consider(rt, node, drawing, kept, &best, i, at, size) }
		return 0 if best.index < 0 else kept.targets[best.index].id
	}
	for i in x.large { consider(rt, node, drawing, kept, &best, int(i), at, size) }
	from, to := canvas_cells(x, at-kept.reach, at+kept.reach)
	for row in from.y..=to.y {
		for column in from.x..=to.x {
			cell := row*x.columns+column
			for i in x.members[x.first[cell]:x.first[cell+1]] { consider(rt, node, drawing, kept, &best, int(i), at, size) }
		}
	}
	return 0 if best.index < 0 else kept.targets[best.index].id
}

@(private)
canvas_target_clip_has :: proc(rt: ^Runtime, node: Node_ID, clip: i32, at, size: [2]f32) -> bool {
	drawing, found := rt.gpu_surface_drawings[node]
	if !found { return false }
	for i := int(clip); i != 0 && i <= len(drawing.clips); i = drawing.clips[i-1].outer {
		a, b := target_place(drawing.clips[i-1].a, size), target_place(drawing.clips[i-1].b, size)
		if at.x < min(a.x, b.x) || at.x > max(a.x, b.x) || at.y < min(a.y, b.y) || at.y > max(a.y, b.y) { return false }
	}
	return true
}

// canvas_target_info is where a target is seen on its canvas and what it is called. The
// name lasts until the next description.
canvas_target_info :: proc(rt: ^Runtime, node: Node_ID, id: Canvas_Target_ID) -> (center: [2]f32, name: string, found: bool) {
	if rt == nil { return }
	kept := rt.canvas_targets[node] or_return
	i := canvas_target_find(kept, id) or_return
	bounds := layout_node_finalized_geometry(rt, node).bounds
	t := kept.targets[i]
	return canvas_target_center(target_shown(rt.gpu_surface_drawings[node], t), {bounds.w, bounds.h}), string(kept.names[t.name_first:][:t.name_count]), true
}

// canvas_hovered is the target the pointer is over, on whatever canvas.
canvas_hovered :: proc(rt: ^Runtime) -> (node: Node_ID, target: Canvas_Target_ID) {
	if rt == nil { return }
	return rt.canvas_hover.node, rt.canvas_hover.target
}

// canvas_target_toward is the nearest target in a direction. What lies aside counts
// more than what lies ahead, so that a row of targets is followed.
@(private)
canvas_target_toward :: proc(kept: ^Canvas_Targets, size: [2]f32, id: Canvas_Target_ID, way: [2]f32) -> Canvas_Target_ID {
	index, found := canvas_target_find(kept, id)
	if !found { return canvas_target_in_order(kept, -1, 1) }
	from := canvas_target_center(kept.targets[index], size)
	best, best_score := id, max(f32)
	for target in kept.targets {
		if target.id == id || target.pointer_only { continue }
		d := canvas_target_center(target, size)-from
		ahead := d.x*way.x+d.y*way.y
		if ahead < 0.5 { continue }
		aside := abs(d.x*way.y)+abs(d.y*way.x)
		if score := ahead+2.5*aside; score <= best_score { best, best_score = target.id, score }
	}
	return best
}

// canvas_target_in_order is the next one after an index that the keyboard gets to.
@(private="file")
canvas_target_in_order :: proc(kept: ^Canvas_Targets, index, step: int) -> Canvas_Target_ID {
	for i := index+step; i >= 0 && i < len(kept.targets); i += step { if !kept.targets[i].pointer_only { return kept.targets[i].id } }
	return 0
}

@(private)
canvas_target_by_key :: proc(kept: ^Canvas_Targets, size: [2]f32, id: Canvas_Target_ID, key: Application_Key) -> Canvas_Target_ID {
	index, found := canvas_target_find(kept, id)
	#partial switch key {
	case .Left: return canvas_target_toward(kept, size, id, {-1, 0})
	case .Right: return canvas_target_toward(kept, size, id, {1, 0})
	case .Up: return canvas_target_toward(kept, size, id, {0, -1})
	case .Down: return canvas_target_toward(kept, size, id, {0, 1})
	case .Home: return canvas_target_in_order(kept, -1, 1)
	case .End: return canvas_target_in_order(kept, len(kept.targets), -1)
	// In the order described, which also gets to those that lie in one place.
	case .Page_Up: next := canvas_target_in_order(kept, index, -1); return next if next != 0 else id
	case .Page_Down: next := canvas_target_in_order(kept, index if found else -1, 1); return next if next != 0 else id
	}
	return id
}

// canvas_event_next is what was done to the canvas since it was last described.
// Read all of it, after canvas_targets and before drawing, so that what it changes
// is drawn.
canvas_event_next :: proc(rt: ^Runtime, node: Node_ID) -> (event: Canvas_Event, found: bool) {
	if rt == nil || node == 0 || !rt.frame_open { return }
	kept := rt.canvas_targets[node] or_return
	for request, i in rt.canvas_requests {
		if request.node != node { continue }
		ordered_remove(&rt.canvas_requests, i)
		if len(rt.canvas_requests) > 0 { invalidate_window(rt, "another assistive action on a canvas") }
		kept.current = request.target
		return {kind=.Activate if request.activate else .Current, target=request.target}, true
	}
	bounds := layout_node_finalized_geometry(rt, node).bounds
	size := [2]f32{bounds.w, bounds.h}
	area := &rt.canvas_area
	if area.active && area.changed && area.node == node {
		area.changed = false
		return {kind=.Area, operation=area.operation, from=kept.from, at=area.points[len(area.points)-1], dragged=true}, true
	}
	if area.clicked && area.node == node {
		area.clicked = false
		return area.click, true
	}
	for {
		input := interaction_event_next(rt, node) or_return
		if input.kind == .Key {
			#partial switch input.key {
			case .Escape:
				if !kept.pressed { continue }
				_ = interaction_pointer_capture_release(rt, node)
				kept.pressed = false
				canvas_area_end(rt, forget=true)
				return {kind=.Cancel, target=kept.held, from=kept.from, at=kept.from, dragged=kept.dragged, modifiers=input.modifiers}, true
			case .Return, .Toggle:
				if kept.current == 0 { continue }
				return {kind=.Activate, target=kept.current, modifiers=input.modifiers}, true
			}
			next := canvas_target_by_key(kept, size, kept.current, input.key)
			if next == kept.current || next == 0 { continue }
			kept.current = next
			return {kind=.Current, target=next, modifiers=input.modifiers}, true
		}
		p := input.pointer
		at := [2]f32{p.x-bounds.x, p.y-bounds.y}
		event = {at=at, from=kept.from, target=kept.held, dragged=kept.dragged, click_count=p.click_count, modifiers=p.modifiers}
		switch p.kind {
		case .Down:
			event.target, event.from, event.dragged = canvas_target_at(rt, node, at), at, false
			if p.button == POINTER_BUTTON_SECONDARY {
				event.kind = .Context
				return event, true
			}
			kept.held, kept.from = event.target, at
			kept.dragged = false
			kept.pressed = interaction_pointer_capture_begin(rt, node)
			options := kept.area
			held := p.modifiers.shift || p.modifiers.control || p.modifiers.super
			if options.shape != .None && kept.pressed && (held if options.with_modifier else kept.held == 0) {
				operation := Canvas_Area_Operation.Replace
				if p.modifiers.shift { operation = .Add } else if held { operation = .Remove }
				canvas_area_begin(rt, node, options, operation, at)
				rt.file_drag.pressed = 0 // it is not a drag of the target
				continue
			}
			event.kind = .Press
			return event, true
		case .Move:
			if !kept.pressed || canvas_area_moved(rt, node, p.x, p.y) { continue }
			moved := at-kept.from
			if !kept.dragged && moved.x*moved.x+moved.y*moved.y < CANVAS_DRAG_START*CANVAS_DRAG_START { continue }
			kept.dragged = true
			event.kind, event.dragged = .Drag, true
			return event, true
		case .Up:
			if !kept.pressed { continue }
			kept.pressed = false
			if area.active && area.node == node {
				_ = canvas_area_moved(rt, node, p.x, p.y)
				canvas_area_end(rt, forget=false)
				if area.drawn {
					event.kind, event.operation, event.done, event.dragged = .Area, area.operation, true, true
					return event, true
				}
				event.kind = .Release
				area.click, area.clicked = event, true
				event.kind = .Press
				return event, true
			}
			event.kind = .Release
			return event, true
		case .Cancel:
			if !kept.pressed { continue }
			kept.pressed = false
			canvas_area_end(rt, forget=true)
			event.kind = .Cancel
			return event, true
		}
	}
}

// canvas_pointer_moved finds what the pointer is over now. Only another target
// asks for a description, not each movement. While one is held it stays that one.
@(private)
canvas_pointer_moved :: proc(rt: ^Runtime, hit: Node_ID, x, y: f32) {
	if len(rt.canvas_targets) == 0 || rt.scoped_pointer_capture_owner != 0 { return }
	next: Canvas_Hover
	if _, found := rt.canvas_targets[hit]; found && rt.drag.phase != .Dragging {
		bounds := layout_node_finalized_geometry(rt, hit).bounds
		next = {hit, canvas_target_at(rt, hit, {x-bounds.x, y-bounds.y})}
	}
	canvas_hover_set(rt, next)
}

@(private="file")
canvas_hover_set :: proc(rt: ^Runtime, next: Canvas_Hover) {
	before := rt.canvas_hover
	if before == next { return }
	rt.canvas_hover = next
	if before.target != next.target || before.target != 0 && before.node != next.node {
		invalidate_window(rt, "the pointer is over another canvas target")
	}
}

// canvas_semantic_action takes what assistive technology asks of a target.
@(private)
canvas_semantic_action :: proc(rt: ^Runtime, id: Semantic_ID, item: Semantic_Node, action: Semantic_Action) -> bool {
	if !item.is_virtual_item || action != .Focus && action != .Select && action != .Press { return false }
	owner, found := rt.semantic_entities[item.collection_id]
	if !found { return false }
	node := owner.node.visual_node
	if _, known := rt.canvas_targets[node]; !known || canvas_target_semantic_id(node, Canvas_Target_ID(id.value)) != id { return false }
	if !focus_candidate_is_valid(rt, node) || len(rt.canvas_requests) >= SEMANTIC_REQUEST_QUEUE_CAPACITY { return false }
	_ = focus(rt, node)
	append(&rt.canvas_requests, Canvas_Request{node, Canvas_Target_ID(id.value), action == .Press})
	rt.stats.accessibility_action_wakes += 1
	invalidate_window(rt, "assistive action on a canvas target")
	return true
}

// canvas_tooltip is the name of the target under the pointer, where it is shown.
@(private)
canvas_tooltip :: proc(rt: ^Runtime, node: Node_ID) -> (text: string, anchor: Rect, target: Canvas_Target_ID) {
	kept, found := rt.canvas_targets[node]
	if !found || !kept.tooltips || rt.canvas_hover.node != node { return }
	i, known := canvas_target_find(kept, rt.canvas_hover.target)
	if !known || kept.targets[i].name_count == 0 || int(kept.targets[i].name_count) > TOOLTIP_MAX_TEXT_BYTES { return }
	t := kept.targets[i]
	bounds := layout_node_finalized_geometry(rt, node).bounds
	low, high := canvas_target_extent(t, {bounds.w, bounds.h})
	return string(kept.names[t.name_first:][:t.name_count]), {bounds.x+low.x, bounds.y+low.y, high.x-low.x, high.y-low.y}, t.id
}
