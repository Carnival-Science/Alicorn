package alicorn

// Selecting an area of a canvas (#345, experimental). A press on the ground that moves
// draws a rectangle or a free outline, and the targets whose middle is inside are meant.
//
// While it is drawn, Alicorn takes the movements and paints the outline over the
// canvas. The application is not described for them, unless it asks to hear what is
// inside. What is selected in the end is the application's.

Canvas_Area_Shape :: enum u8 { None, Rectangle, Outline }

// Canvas_Area_Operation is what the person held down when the press began.
Canvas_Area_Operation :: enum u8 {
	Replace,
	Add,    // Shift
	Remove, // Ctrl, or Cmd
}

@(private)
CANVAS_AREA_OWNER :: Node_ID(0xCA17A5A2EA000001)

// Nearer points of an outline than this, in logical units, are left out.
CANVAS_AREA_STEP :: f32(2)

@(private)
Canvas_Area :: struct {
	node: Node_ID,
	shape: Canvas_Area_Shape,
	operation: Canvas_Area_Operation,
	active, // the press goes on
	drawn,  // it went far enough to be one
	live, changed: bool,
	// A press that went nowhere was a click. It is told once that is known.
	click: Canvas_Event,
	clicked: bool,
	color: Color,
	points: [dynamic][2]f32, // logical, from the corner of the canvas
	inside: u64, // what was inside when last told, live
	drawing: ^GPU_Surface_Drawing,
	revision: GPU_Surface_Update_Revision,
}

@(private)
canvas_area_begin :: proc(rt: ^Runtime, node: Node_ID, options: Canvas_Area_Options, operation: Canvas_Area_Operation, at: [2]f32) {
	a := &rt.canvas_area
	if a.points == nil { a.points = make([dynamic][2]f32, 0, 64, rt.persistent_allocator) }
	a.node, a.shape, a.operation, a.live, a.color = node, options.shape, operation, options.live, options.color
	a.active, a.drawn, a.changed, a.clicked, a.inside = true, false, false, false, 0
	clear(&a.points)
	append(&a.points, at)
}

// canvas_area_end leaves its points, which say what was selected.
@(private)
canvas_area_end :: proc(rt: ^Runtime, forget: bool) {
	a := &rt.canvas_area
	if !a.active && !forget { return }
	if a.active && a.drawn { canvas_area_repaint(rt) }
	a.active, a.changed = false, false
	if forget { a.node, a.drawn = 0, false; clear(&a.points) }
}

@(private="file")
canvas_area_repaint :: proc(rt: ^Runtime) {
	rt.composition_rebuild = true
	presentation_output_mark_node_dirty(rt, rt.canvas_area.node)
	rt.surface_frame_pending = true
	motion_request_presentation(rt, "the outline of a selection was drawn")
}

// canvas_area_moved takes a movement of the pointer, and says whether it is for the area.
@(private)
canvas_area_moved :: proc(rt: ^Runtime, node: Node_ID, x, y: f32) -> bool {
	a := &rt.canvas_area
	if !a.active || a.node != node { return false }
	bounds := layout_node_finalized_geometry(rt, node).bounds
	at := [2]f32{x-bounds.x, y-bounds.y}
	last := a.points[len(a.points)-1]
	from := last-at
	if !a.drawn {
		if from.x*from.x+from.y*from.y < CANVAS_DRAG_START*CANVAS_DRAG_START { return true }
		a.drawn = true
		append(&a.points, at)
	} else if a.shape == .Rectangle {
		a.points[1] = at
	} else {
		if from.x*from.x+from.y*from.y < CANVAS_AREA_STEP*CANVAS_AREA_STEP { return true }
		append(&a.points, at)
	}
	canvas_area_repaint(rt)
	if a.live {
		inside: u64
		kept := rt.canvas_targets[node]
		size := [2]f32{bounds.w, bounds.h}
		drawing := rt.gpu_surface_drawings[node]
		low, high := canvas_area_extent(a)
		for target in kept.targets { if canvas_area_has(rt, a, drawing, target, low, high, size) { inside ~= hash_mix(0x9E3779B97F4A7C15, u64(target.id)) } }
		if inside != a.inside {
			a.inside, a.changed = inside, true
			invalidate_window(rt, "other canvas targets are inside the area")
		}
	}
	return true
}

@(private="file")
canvas_area_extent :: proc(a: ^Canvas_Area) -> (low, high: [2]f32) {
	low, high = a.points[0], a.points[0]
	for p in a.points {
		low = {min(low.x, p.x), min(low.y, p.y)}
		high = {max(high.x, p.x), max(high.y, p.y)}
	}
	return
}

// canvas_area_has goes by the middle of a target, which is what a person draws around.
// One that cannot be seen is not selected, also where the pointer went beyond the edge.
@(private="file")
canvas_area_has :: proc(rt: ^Runtime, a: ^Canvas_Area, drawing: ^GPU_Surface_Drawing, target: Drawing_Target, low, high, size: [2]f32) -> bool {
	at := canvas_target_center(target_shown(drawing, target), size)
	if at.x < low.x || at.y < low.y || at.x > high.x || at.y > high.y { return false }
	if at.x < 0 || at.y < 0 || at.x > size.x || at.y > size.y { return false }
	if a.shape == .Outline {
		inside := false
		before := a.points[len(a.points)-1]
		for p in a.points {
			if (p.y > at.y) != (before.y > at.y) && at.x < (before.x-p.x)*(at.y-p.y)/(before.y-p.y)+p.x { inside = !inside }
			before = p
		}
		if !inside { return false }
	}
	return target.clip == 0 || canvas_target_clip_has(rt, a.node, target.clip, at, size)
}

// canvas_area_targets is what lies in the area last drawn on a canvas, in the order
// described, also what is for the pointer only. It is for the turn that an event of the kind Area comes in.
canvas_area_targets :: proc(rt: ^Runtime, node: Node_ID, allocator := context.temp_allocator) -> []Canvas_Target_ID {
	if rt == nil { return nil }
	a := &rt.canvas_area
	kept, found := rt.canvas_targets[node]
	if !found || a.node != node || !a.drawn || len(a.points) < 2 { return nil }
	bounds := layout_node_finalized_geometry(rt, node).bounds
	ids := make([dynamic]Canvas_Target_ID, 0, allocator)
	low, high := canvas_area_extent(a)
	drawing := rt.gpu_surface_drawings[node]
	for target in kept.targets { if canvas_area_has(rt, a, drawing, target, low, high, {bounds.w, bounds.h}) { append(&ids, target.id) } }
	return ids[:]
}

// canvas_targets_within is what lies within a distance of a target, itself included, by
// where targets end. It needs no pointer.
canvas_targets_within :: proc(rt: ^Runtime, node: Node_ID, id: Canvas_Target_ID, distance: f32, allocator := context.temp_allocator) -> []Canvas_Target_ID {
	if rt == nil { return nil }
	kept, found := rt.canvas_targets[node]
	if !found { return nil }
	index, known := canvas_target_find(kept, id)
	if !known { return nil }
	bounds := layout_node_finalized_geometry(rt, node).bounds
	size := [2]f32{bounds.w, bounds.h}
	middle := canvas_target_center(kept.targets[index], size)
	ids := make([dynamic]Canvas_Target_ID, 0, allocator)
	for target in kept.targets {
		away := canvas_target_center(target, size)-middle
		if away.x*away.x+away.y*away.y <= distance*distance { append(&ids, target.id) }
	}
	return ids[:]
}

// canvas_area_active is the canvas an area is being drawn on, or none.
canvas_area_active :: proc(rt: ^Runtime) -> Node_ID {
	return rt.canvas_area.node if rt != nil && rt.canvas_area.active && rt.canvas_area.drawn else 0
}

// canvas_area_compose paints the outline over everything, cut to the canvas.
@(private)
canvas_area_compose :: proc(rt: ^Runtime) {
	a := &rt.canvas_area
	if !a.active || !a.drawn { return }
	node, found := rt.nodes[a.node]
	if !found || !node.active || node.display_index < 0 || node.display_index >= len(rt.display_target) { return }
	command := rt.display_target[node.display_index]
	if _, drawn := command.payload.(Geometry_Paint); !drawn || command.owner != node.id || command.opacity <= 0 { return }
	if a.drawing == nil { a.drawing = gpu_surface_drawing_new(rt) }
	d := a.drawing
	clear(&d.commands)
	clear(&d.points)
	at :: proc(p: [2]f32) -> GPU_Surface_Drawing_Position { return {logical={p.x, p.y}} }
	line := a.color if a.color != {} else style_environment_color(rt, node.style_environment, .Focus)
	if a.shape == .Rectangle {
		low, high := canvas_area_extent(a)
		fill := line
		fill.a *= 0.12
		append(&d.commands, GPU_Surface_Drawing_Command{kind=.Rectangle, a=at(low), b=at(high), color=fill})
		append(&d.points, at(low), at({high.x, low.y}), at(high), at({low.x, high.y}), at(low))
	} else {
		for p in a.points { append(&d.points, at(p)) }
		append(&d.points, at(a.points[0]))
	}
	append(&d.commands, GPU_Surface_Drawing_Command{kind=.Polyline, size=1.5, count=i32(len(d.points)), color=line})
	drawing_build(rt, node, d, node.bounds.w, node.bounds.h)
	a.revision += 1
	command.payload = Geometry_Paint{geometry={resource=CANVAS_AREA_OWNER, generation=1}}
	append(&rt.display_target, command)
}

@(private)
canvas_area_destroy :: proc(rt: ^Runtime) {
	delete(rt.canvas_area.points)
	if rt.canvas_area.drawing != nil { gpu_surface_drawing_free(rt, rt.canvas_area.drawing) }
	rt.canvas_area = {}
}

// canvas_area_vertices is how much the outline is, for measurements.
canvas_area_vertices :: proc(rt: ^Runtime) -> int {
	return len(rt.canvas_area.drawing.vertices) if rt != nil && rt.canvas_area.drawing != nil else 0
}
