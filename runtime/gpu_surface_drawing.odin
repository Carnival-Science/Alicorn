package alicorn

import "base:runtime"
import "core:fmt"
import "core:slice"

// Described drawing (#164, experimental). An application describes a drawing in
// the same turn as its controls. The runtime copies the commands, commits them
// with the description, and builds geometry from them after layout, so a canvas
// is right at its first size and at every later one without another description.
//
// Commands are normalized to the canvas: 0..1 on both axes. An inset adds margins
// in logical units, which only layout can resolve, so a recorded position keeps
// both parts. Thickness and radius are logical and not scaled by transforms.

// Continuous fills one column for each physical pixel, or draws the samples
// themselves where there is room for them. Bars leaves gaps between thicker
// columns, for small pictures of a sound.
GPU_Surface_Waveform_Style :: enum u32 { Continuous, Bars }

@(private)
GPU_Surface_Drawing_Command_Kind :: enum u32 { Rectangle, Line, Polyline, Circle, Ring, Arc, Waveform, Glow }

// GPU_Surface_Drawing_Position is at*size + logical.
@(private)
GPU_Surface_Drawing_Position :: struct { at, logical: GPU_Surface_Point }

// Commands have no padding, so equal ones are equal bytes; see drawing_equal.
@(private)
GPU_Surface_Drawing_Command :: struct {
	kind:        GPU_Surface_Drawing_Command_Kind,
	clip:        i32, // 1-based index into the drawing's clips, or 0
	// Opposite corners, ends, or center. A ring or arc has its radius in b.logical.x.
	a, b:        GPU_Surface_Drawing_Position,
	size:        f32, // thickness, or the radius of a circle or glow
	range_start: f32, // of a waveform, or the angles of an arc
	range_span:  f32,
	count:       i32, // of a waveform's peaks, or a polyline's points
	color:       Color,
	style:       GPU_Surface_Waveform_Style,
	gradient:    i32, // as clip, into the drawing's gradients
	parts:       [2]i32, // that a and b belong to: 1-based indices, or 0
}

#assert(size_of(GPU_Surface_Drawing_Command) == 88)

// A clip cuts what its outer clip already cut. Insets make the intersection
// depend on the size, so it is taken after layout.
@(private)
GPU_Surface_Drawing_Clip :: struct {
	outer: int, // as GPU_Surface_Drawing_Command.clip
	a, b:  GPU_Surface_Drawing_Position,
}

GPU_SURFACE_DRAWING_GRADIENT_STOPS :: 4

// A gradient multiplies the color of what is drawn under it. Its stops are evenly
// spaced from a to b and hold beyond them.
@(private)
GPU_Surface_Drawing_Gradient :: struct {
	outer: int, // as GPU_Surface_Drawing_Command.gradient
	a, b:  GPU_Surface_Drawing_Position,
	count: int,
	stops: [GPU_SURFACE_DRAWING_GRADIENT_STOPS]Color,
	parts: [2]i32,
}

// GPU_Surface_Drawing is what one canvas retains: what was described, and the
// triangles built from it.
@(private)
GPU_Surface_Drawing :: struct {
	commands:      [dynamic]GPU_Surface_Drawing_Command,
	clips:         [dynamic]GPU_Surface_Drawing_Clip,
	gradients:     [dynamic]GPU_Surface_Drawing_Gradient,
	peaks:         [dynamic][2]i16,
	points:        [dynamic]GPU_Surface_Drawing_Position, // of polylines
	vertices:      [dynamic]GPU_Surface_Drawing_Vertex,
	width, height, scale: f32, // what the geometry was built for
	// What the budget left out, or zero dropped primitives.
	requested_vertices, dropped, first_dropped: int,
	resolved:      bool,
	// See canvas_motion.odin.
	parts:         [dynamic]Drawing_Part,
	part_index:    map[Canvas_Part_ID]i32,
	motion:        Drawing_Motion,
	// Of each vertex, the offset and speed of its part. Empty where none is on its way.
	shifts:        [dynamic][4]f32,
	// Something spans two parts, so its shape changes as they move. Such a drawing is
	// built anew for each frame of that. It should be a small one over the others.
	linked:        bool,
}

@(private)
GPU_Surface_Pending_Drawing :: struct {
	node: Node_ID,
	first_command, command_count: int,
	first_clip, clip_count: int,
	first_gradient, gradient_count: int,
	first_peak, peak_count: int,
	first_point, point_count: int,
	first_part, part_count: int,
	parts_with: Node_ID,
	cut: bool,
	// Every waveform so far has the peaks this canvas retains, so none was copied.
	peaks_retained: bool,
	targets: Canvas_Pending_Targets,
}

@(private)
GPU_Surface_Drawing_Transform :: struct { offset, scale: GPU_Surface_Drawing_Position }

@(private)
GPU_Surface_Drawing_Recorder :: struct {
	open:       bool,
	pending:    [dynamic]GPU_Surface_Pending_Drawing,
	commands:   [dynamic]GPU_Surface_Drawing_Command,
	peaks:      [dynamic][2]i16,
	points:     [dynamic]GPU_Surface_Drawing_Position,
	clips:      [dynamic]GPU_Surface_Drawing_Clip,
	open_clips: [dynamic]int,
	gradients:  [dynamic]GPU_Surface_Drawing_Gradient,
	// Indices as in a command. A level that does not shade repeats the one around it.
	open_gradients: [dynamic]int,
	transforms: [dynamic]GPU_Surface_Drawing_Transform,
	parts:      [dynamic]Drawing_Part,
	part_index: map[Canvas_Part_ID]i32, // of the open canvas
	open_parts: [dynamic][2]i32,
	// Scratch for building strokes and waveforms, in physical pixels.
	outline, path: [dynamic][2]f32,
	targets: [dynamic]Drawing_Target,
	target_names: [dynamic]u8,
}

@(private)
gpu_surface_drawing_init :: proc(rt: ^Runtime) {
	rt.gpu_surface_drawings = make(map[Node_ID]^GPU_Surface_Drawing, allocator=rt.persistent_allocator)
	rt.canvas_targets = make(map[Node_ID]^Canvas_Targets, allocator=rt.persistent_allocator)
	rt.canvas_requests = make([dynamic]Canvas_Request, 0, allocator=rt.persistent_allocator)
	rt.canvas_followers = make(map[Node_ID]Canvas_Follower, allocator=rt.persistent_allocator)
	r := &rt.drawing_recorder
	r.parts = make([dynamic]Drawing_Part, 0, allocator=rt.persistent_allocator)
	r.part_index = make(map[Canvas_Part_ID]i32, allocator=rt.persistent_allocator)
	r.open_parts = make([dynamic][2]i32, 0, allocator=rt.persistent_allocator)
	r.targets = make([dynamic]Drawing_Target, 0, allocator=rt.persistent_allocator)
	r.target_names = make([dynamic]u8, 0, allocator=rt.persistent_allocator)
	r.pending = make([dynamic]GPU_Surface_Pending_Drawing, 0, allocator=rt.persistent_allocator)
	r.commands = make([dynamic]GPU_Surface_Drawing_Command, 0, allocator=rt.persistent_allocator)
	r.peaks = make([dynamic][2]i16, 0, allocator=rt.persistent_allocator)
	r.points = make([dynamic]GPU_Surface_Drawing_Position, 0, allocator=rt.persistent_allocator)
	r.outline = make([dynamic][2]f32, 0, allocator=rt.persistent_allocator)
	r.path = make([dynamic][2]f32, 0, allocator=rt.persistent_allocator)
	r.clips = make([dynamic]GPU_Surface_Drawing_Clip, 0, allocator=rt.persistent_allocator)
	r.open_clips = make([dynamic]int, 0, allocator=rt.persistent_allocator)
	r.gradients = make([dynamic]GPU_Surface_Drawing_Gradient, 0, allocator=rt.persistent_allocator)
	r.open_gradients = make([dynamic]int, 0, allocator=rt.persistent_allocator)
	r.transforms = make([dynamic]GPU_Surface_Drawing_Transform, 0, allocator=rt.persistent_allocator)
}

@(private="file")
drawing_free :: proc(rt: ^Runtime, drawing: ^GPU_Surface_Drawing) {
	delete(drawing.commands)
	delete(drawing.clips)
	delete(drawing.gradients)
	delete(drawing.peaks)
	delete(drawing.points)
	delete(drawing.vertices)
	delete(drawing.parts)
	delete(drawing.part_index)
	delete(drawing.shifts)
	free(drawing, rt.persistent_allocator)
}

@(private)
gpu_surface_drawing_shutdown :: proc(rt: ^Runtime) {
	for _, drawing in rt.gpu_surface_drawings { drawing_free(rt, drawing) }
	delete(rt.gpu_surface_drawings)
	canvas_targets_shutdown(rt)
	delete(rt.canvas_followers)
	r := &rt.drawing_recorder
	delete(r.parts)
	delete(r.part_index)
	delete(r.open_parts)
	delete(r.targets)
	delete(r.target_names)
	delete(r.pending)
	delete(r.commands)
	delete(r.peaks)
	delete(r.points)
	delete(r.outline)
	delete(r.path)
	delete(r.clips)
	delete(r.open_clips)
	delete(r.gradients)
	delete(r.open_gradients)
	delete(r.transforms)
}

@(private)
gpu_surface_drawing_destroy :: proc(rt: ^Runtime, id: Node_ID) {
	canvas_targets_destroy(rt, id)
	if drawing, found := rt.gpu_surface_drawings[id]; found {
		drawing_free(rt, drawing)
		delete_key(&rt.gpu_surface_drawings, id)
	}
}

// gpu_surface_drawing_recorder_reset drops what a description recorded. It runs
// when one begins, so a discarded description never reaches the screen.
@(private)
gpu_surface_drawing_recorder_reset :: proc(rt: ^Runtime) {
	r := &rt.drawing_recorder
	r.open = false
	clear(&r.pending)
	clear(&r.commands)
	clear(&r.peaks)
	clear(&r.points)
	clear(&r.targets)
	clear(&r.target_names)
	clear(&r.clips)
	clear(&r.open_clips)
	clear(&r.gradients)
	clear(&r.open_gradients)
	clear(&r.transforms)
	clear(&r.parts)
	clear(&r.open_parts)
	if len(r.part_index) > 0 { clear(&r.part_index) }
}

// gpu_surface_drawing declares a canvas. Draw between _begin and _end in the same
// description. Direct geometry updates to it are rejected: its description is
// the only source of its content.
gpu_surface_drawing :: proc(
	ui: ^UI, surface_key: string, style: Layout_Style, dpi_scale: f32 = 1, loc := #caller_location,
) -> Node_ID {
	return emit_key(
		ui, .Custom_Surface, resolve_source(Source_Site{}, "canvas", loc),
		label=surface_key, key=key_string(surface_key), style=style,
		color=Color{0.08, 0.14, 0.24, 1}, surface_kind=.Drawing, surface_dpi_scale=dpi_scale,
	)
}

gpu_surface_drawing_begin :: proc(ui: ^UI, node: Node_ID) -> bool {
	if ui == nil || ui.runtime == nil || node == 0 || !ui.runtime.frame_open { return false }
	r := &ui.runtime.drawing_recorder
	if r.open {
		append_diagnostic(ui.runtime, "a canvas was opened inside another canvas.\nSuggestion: close the first canvas block before opening the next; overlay canvases as siblings.")
		return false
	}
	r.open = true
	append(&r.pending, GPU_Surface_Pending_Drawing{node=node, first_command=len(r.commands), first_clip=len(r.clips), first_gradient=len(r.gradients), first_peak=len(r.peaks), first_point=len(r.points), first_part=len(r.parts), peaks_retained=true, targets={first=len(r.targets), first_name=len(r.target_names)}})
	append(&r.transforms, GPU_Surface_Drawing_Transform{scale={at={1, 1}}})
	return true
}

gpu_surface_drawing_end :: proc(ui: ^UI) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	if len(r.open_clips) != 0 || len(r.open_gradients) != 0 || len(r.open_parts) != 0 || len(r.transforms) != 1 {
		append_diagnostic(ui.runtime, "a canvas ended with an open clip, gradient, part or transform.\nSuggestion: match every push with a pop in the same canvas block.")
	}
	last := &r.pending[len(r.pending)-1]
	last.command_count = len(r.commands)-last.first_command
	last.clip_count = len(r.clips)-last.first_clip
	last.gradient_count = len(r.gradients)-last.first_gradient
	last.point_count = len(r.points)-last.first_point
	last.part_count = len(r.parts)-last.first_part
	canvas_targets_described(ui, last)
	clear(&r.open_parts)
	if len(r.part_index) > 0 { clear(&r.part_index) }
	clear(&r.open_clips)
	clear(&r.open_gradients)
	clear(&r.transforms)
	r.open = false
}

@(private="file")
drawing_recorder :: proc(ui: ^UI) -> (^GPU_Surface_Drawing_Recorder, bool) {
	if ui == nil || ui.runtime == nil || !ui.runtime.drawing_recorder.open { return nil, false }
	return &ui.runtime.drawing_recorder, true
}

@(private)
drawing_place :: proc(r: ^GPU_Surface_Drawing_Recorder, p: GPU_Surface_Point) -> GPU_Surface_Drawing_Position {
	t := r.transforms[len(r.transforms)-1]
	return {
		at={t.offset.at.x+t.scale.at.x*p.x, t.offset.at.y+t.scale.at.y*p.y},
		logical={t.offset.logical.x+t.scale.logical.x*p.x, t.offset.logical.y+t.scale.logical.y*p.y},
	}
}

@(private)
drawing_open_parts :: proc(r: ^GPU_Surface_Drawing_Recorder) -> [2]i32 {
	return r.open_parts[len(r.open_parts)-1] if len(r.open_parts) > 0 else {}
}

@(private)
drawing_position_valid :: proc(p: GPU_Surface_Drawing_Position) -> bool {
	return gpu_surface_geometry_scalar_valid(p.at.x) && gpu_surface_geometry_scalar_valid(p.at.y) &&
		gpu_surface_geometry_scalar_valid(p.logical.x) && gpu_surface_geometry_scalar_valid(p.logical.y)
}

gpu_surface_drawing_clip_push :: proc(ui: ^UI, bounds: Rect) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	clip := GPU_Surface_Drawing_Clip{
		a=drawing_place(r, {bounds.x, bounds.y}), b=drawing_place(r, {bounds.x+bounds.w, bounds.y+bounds.h}),
	}
	// An invalid clip hides what it would have cut.
	if !drawing_position_valid(clip.a) || !drawing_position_valid(clip.b) { clip.a, clip.b = {}, {} }
	if len(r.open_clips) > 0 { clip.outer = r.open_clips[len(r.open_clips)-1] }
	append(&r.clips, clip)
	append(&r.open_clips, len(r.clips)-r.pending[len(r.pending)-1].first_clip)
}

gpu_surface_drawing_clip_pop :: proc(ui: ^UI) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	if len(r.open_clips) == 0 { append_diagnostic(ui.runtime, "a canvas clip was popped without a matching push."); return }
	pop(&r.open_clips)
}

// gpu_surface_drawing_gradient_push shades what is drawn until it is popped: the
// color of each point is multiplied by the stops' color there. A gradient inside
// another multiplies with it. It is decoration, so the drawing keeps its own flat
// colors where the person asked for more contrast, or for no transparency and a
// stop has some.
gpu_surface_drawing_gradient_push :: proc(ui: ^UI, from, to: GPU_Surface_Point, stops: []Color) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	level := 0
	if len(r.open_gradients) > 0 { level = r.open_gradients[len(r.open_gradients)-1] }
	g := GPU_Surface_Drawing_Gradient{a=drawing_place(r, from), b=drawing_place(r, to), outer=level, count=len(stops), parts=drawing_open_parts(r)}
	valid := len(stops) >= 2 && len(stops) <= GPU_SURFACE_DRAWING_GRADIENT_STOPS && drawing_position_valid(g.a) && drawing_position_valid(g.b)
	see_through := false
	if valid {
		copy(g.stops[:], stops)
		for stop in stops {
			if !gpu_surface_geometry_color_valid(stop) { valid = false }
			if stop.a < 1 { see_through = true }
		}
	}
	if !valid {
		append_diagnostic(ui.runtime, "a canvas gradient needs two to four valid colors and two valid positions; it was left out.")
	} else if !drawing_is_plain(ui, see_through) {
		append(&r.gradients, g)
		level = len(r.gradients)-r.pending[len(r.pending)-1].first_gradient
	}
	append(&r.open_gradients, level)
}

gpu_surface_drawing_gradient_pop :: proc(ui: ^UI) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	if len(r.open_gradients) == 0 { append_diagnostic(ui.runtime, "a canvas gradient was popped without a matching push."); return }
	pop(&r.open_gradients)
}

// drawing_is_plain is whether decoration should be left out for the person.
@(private="file")
drawing_is_plain :: proc(ui: ^UI, see_through: bool) -> bool {
	accessibility := ui.runtime.style_environment.accessibility
	return accessibility.increased_contrast || see_through && accessibility.reduce_transparency
}

gpu_surface_drawing_transform_push :: proc(ui: ^UI, translation, scale: GPU_Surface_Point) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	outer := r.transforms[len(r.transforms)-1]
	append(&r.transforms, GPU_Surface_Drawing_Transform{offset=drawing_place(r, translation), scale={
		at={outer.scale.at.x*scale.x, outer.scale.at.y*scale.y},
		logical={outer.scale.logical.x*scale.x, outer.scale.logical.y*scale.y},
	}})
}

// gpu_surface_drawing_inset_push maps 0..1 to the current area less a margin on
// each side, in logical units. Close it with gpu_surface_drawing_transform_pop.
gpu_surface_drawing_inset_push :: proc(ui: ^UI, x, y: f32) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	t := r.transforms[len(r.transforms)-1]
	t.offset.logical.x += x
	t.offset.logical.y += y
	t.scale.logical.x -= 2*x
	t.scale.logical.y -= 2*y
	append(&r.transforms, t)
}

gpu_surface_drawing_transform_pop :: proc(ui: ^UI) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	if len(r.transforms) <= 1 { append_diagnostic(ui.runtime, "a canvas transform was popped without a matching push."); return }
	pop(&r.transforms)
}

// drawing_record drops a command that cannot be drawn. Keeping one with a NaN in
// it would make the drawing differ from itself on every description.
@(private="file")
drawing_record :: proc(ui: ^UI, r: ^GPU_Surface_Drawing_Recorder, command: GPU_Surface_Drawing_Command) -> bool {
	c := command
	c.parts = drawing_open_parts(r)
	if len(r.open_clips) > 0 { c.clip = i32(r.open_clips[len(r.open_clips)-1]) }
	if len(r.open_gradients) > 0 { c.gradient = i32(r.open_gradients[len(r.open_gradients)-1]) }
	if !drawing_position_valid(c.a) || !drawing_position_valid(c.b) || !gpu_surface_geometry_scalar_valid(c.size) ||
	   !gpu_surface_geometry_scalar_valid(c.range_start) || !gpu_surface_geometry_scalar_valid(c.range_span) ||
	   !gpu_surface_geometry_color_valid(c.color) || (c.kind != .Rectangle && c.size <= 0) {
		record_trace_literal(ui.runtime, .Invalidation, r.pending[len(r.pending)-1].node, "canvas command dropped: invalid value")
		return false
	}
	append(&r.commands, c)
	return true
}

gpu_surface_drawing_line :: proc(ui: ^UI, start, end: GPU_Surface_Point, thickness: f32, color: Color) {
	if r, ok := drawing_recorder(ui); ok {
		drawing_record(ui, r, {kind=.Line, a=drawing_place(r, start), b=drawing_place(r, end), size=thickness, color=color})
	}
}

// gpu_surface_drawing_polyline is one stroke through all its points. It closes
// when it ends where it began.
gpu_surface_drawing_polyline :: proc(ui: ^UI, points: []GPU_Surface_Point, thickness: f32, color: Color) {
	r, ok := drawing_recorder(ui)
	if !ok || len(points) < 2 { return }
	if len(points) == 2 { gpu_surface_drawing_line(ui, points[0], points[1], thickness, color); return }
	first := len(r.points)
	c := GPU_Surface_Drawing_Command{kind=.Polyline, size=thickness, color=color, count=i32(len(points))}
	for p in points {
		at := drawing_place(r, p)
		if !drawing_position_valid(at) { c.a = at } // the command is dropped for it
		append(&r.points, at)
	}
	if !drawing_record(ui, r, c) { resize(&r.points, first) }
}

gpu_surface_drawing_rect :: proc(ui: ^UI, bounds: Rect, color: Color) {
	if r, ok := drawing_recorder(ui); ok {
		drawing_record(ui, r, {kind=.Rectangle, a=drawing_place(r, {bounds.x, bounds.y}),
			b=drawing_place(r, {bounds.x+bounds.w, bounds.y+bounds.h}), color=color})
	}
}

gpu_surface_drawing_circle :: proc(ui: ^UI, center: GPU_Surface_Point, radius: f32, color: Color) {
	if r, ok := drawing_recorder(ui); ok {
		drawing_record(ui, r, {kind=.Circle, a=drawing_place(r, center), size=radius, color=color})
	}
}

// gpu_surface_drawing_ring is the outline of a circle, thickness wide with radius
// in its middle.
gpu_surface_drawing_ring :: proc(ui: ^UI, center: GPU_Surface_Point, radius: f32, color: Color, thickness: f32) {
	if r, ok := drawing_recorder(ui); ok && radius > 0 {
		drawing_record(ui, r, {kind=.Ring, a=drawing_place(r, center), b={logical={radius, 0}}, size=thickness, color=color})
	}
}

// gpu_surface_drawing_arc is a part of a ring. Angles are in radians from the
// right, and grow clockwise.
gpu_surface_drawing_arc :: proc(ui: ^UI, center: GPU_Surface_Point, radius, start, sweep: f32, color: Color, thickness: f32) {
	if r, ok := drawing_recorder(ui); ok && radius > 0 && sweep != 0 {
		drawing_record(ui, r, {kind=.Arc, a=drawing_place(r, center), b={logical={radius, 0}},
			range_start=start, range_span=sweep, size=thickness, color=color})
	}
}

// gpu_surface_drawing_glow is a round light that fades to nothing at radius. Like
// a gradient it is left out for more contrast or less transparency.
gpu_surface_drawing_glow :: proc(ui: ^UI, center: GPU_Surface_Point, radius: f32, color: Color) {
	if r, ok := drawing_recorder(ui); ok && !drawing_is_plain(ui, true) {
		drawing_record(ui, r, {kind=.Glow, a=drawing_place(r, center), size=radius, color=color})
	}
}

// gpu_surface_drawing_waveform draws min/max pairs over the whole canvas. It is
// the size-aware primitive: how many columns to draw is chosen after layout.
// range_start and range_span select a part of peaks, from 0 to 1.
gpu_surface_drawing_waveform :: proc(
	ui: ^UI, peaks: [][2]i16, range_start, range_span: f32, color: Color, thickness: f32,
	style := GPU_Surface_Waveform_Style.Continuous,
) {
	r, ok := drawing_recorder(ui)
	if !ok || len(peaks) == 0 { return }
	if drawing_record(ui, r, {
		kind=.Waveform, a=drawing_place(r, {0, 0}), b=drawing_place(r, {1, 1}), size=thickness, color=color,
		range_start=range_start, range_span=range_span, count=i32(len(peaks)), style=style,
	}) { drawing_record_peaks(ui.runtime, r, peaks) }
}

// Peaks can be large and are nearly always the ones already retained. Comparing
// them where they are saves copying them on every description.
@(private="file")
drawing_record_peaks :: proc(rt: ^Runtime, r: ^GPU_Surface_Drawing_Recorder, peaks: [][2]i16) {
	last := &r.pending[len(r.pending)-1]
	from, to := last.peak_count, last.peak_count+len(peaks)
	last.peak_count = to
	if last.peaks_retained {
		drawing, exists := rt.gpu_surface_drawings[last.node]
		if exists && to <= len(drawing.peaks) && slice.equal(drawing.peaks[from:to], peaks) { return }
		last.peaks_retained = false
		if from > 0 { append(&r.peaks, ..drawing.peaks[:from]) }
	}
	append(&r.peaks, ..peaks)
}

// drawing_equal compares bytes first: nearly every description repeats its
// drawings. Different bytes can still be equal values, as 0 and -0 are.
@(private="file")
drawing_equal :: proc(a, b: []GPU_Surface_Drawing_Command) -> bool {
	if len(a) != len(b) { return false }
	return runtime.memory_compare(raw_data(a), raw_data(b), len(a)*size_of(GPU_Surface_Drawing_Command)) == 0 || slice.equal(a, b)
}

// gpu_surface_drawings_commit replaces retained drawings with the ones this
// description recorded, where they differ. Canvases in reused regions recorded
// nothing and keep theirs.
@(private)
gpu_surface_drawings_commit :: proc(rt: ^Runtime) {
	r := &rt.drawing_recorder
	for entry in r.pending {
		node, found := rt.nodes[entry.node]
		if !found || node == nil || !node.active || node.kind != .Custom_Surface || node.surface_kind != .Drawing { continue }
		commands := r.commands[entry.first_command:][:entry.command_count]
		clips := r.clips[entry.first_clip:][:entry.clip_count]
		gradients := r.gradients[entry.first_gradient:][:entry.gradient_count]
		points := r.points[entry.first_point:][:entry.point_count]
		parts := r.parts[entry.first_part:][:entry.part_count]
		drawing, exists := rt.gpu_surface_drawings[entry.node]
		peaks: [][2]i16
		if !entry.peaks_retained {
			peaks = r.peaks[entry.first_peak:][:entry.peak_count]
		} else if entry.peak_count > 0 {
			// Two canvases with one identity, already reported, can leave neither.
			if !exists || entry.peak_count > len(drawing.peaks) { continue }
			peaks = drawing.peaks[:entry.peak_count]
		}
		same_parts := exists && drawing_parts_equal(drawing.parts[:], parts) && !canvas_moving(rt, entry.parts_with)
		if same_parts && drawing_equal(drawing.commands[:], commands) && slice.equal(drawing.clips[:], clips) && slice.equal(drawing.gradients[:], gradients) && slice.equal(drawing.points[:], points) &&
		   len(drawing.peaks) == len(peaks) && (entry.peaks_retained || slice.equal(drawing.peaks[:], peaks)) { continue }
		if exists && rt.stale_probe != nil { drawing_note_stale(rt, node, drawing, commands, clips, gradients, peaks, points) }
		if !exists {
			drawing = new(GPU_Surface_Drawing, rt.persistent_allocator)
			drawing.commands = make([dynamic]GPU_Surface_Drawing_Command, 0, len(commands), allocator=rt.persistent_allocator)
			drawing.clips = make([dynamic]GPU_Surface_Drawing_Clip, 0, len(clips), allocator=rt.persistent_allocator)
			drawing.gradients = make([dynamic]GPU_Surface_Drawing_Gradient, 0, len(gradients), allocator=rt.persistent_allocator)
			drawing.peaks = make([dynamic][2]i16, 0, len(peaks), allocator=rt.persistent_allocator)
			drawing.points = make([dynamic]GPU_Surface_Drawing_Position, 0, len(points), allocator=rt.persistent_allocator)
			drawing.vertices = make([dynamic]GPU_Surface_Drawing_Vertex, 0, allocator=rt.persistent_allocator)
			drawing.parts = make([dynamic]Drawing_Part, 0, len(parts), allocator=rt.persistent_allocator)
			drawing.part_index = make(map[Canvas_Part_ID]i32, allocator=rt.persistent_allocator)
			drawing.shifts = make([dynamic][4]f32, 0, allocator=rt.persistent_allocator)
			rt.gpu_surface_drawings[entry.node] = drawing
		}
		if !same_parts { drawing_parts_commit(rt, node, drawing, parts, entry) }
		drawing.linked = false
		for c in commands { if c.parts[0] != c.parts[1] { drawing.linked = true; break } }
		for g in gradients { if g.parts[0] != g.parts[1] { drawing.linked = true; break } }
		clear(&drawing.commands)
		append(&drawing.commands, ..commands)
		clear(&drawing.clips)
		append(&drawing.clips, ..clips)
		clear(&drawing.gradients)
		append(&drawing.gradients, ..gradients)
		clear(&drawing.points)
		append(&drawing.points, ..points)
		if entry.peaks_retained {
			resize(&drawing.peaks, entry.peak_count)
		} else {
			clear(&drawing.peaks)
			append(&drawing.peaks, ..peaks)
		}
		drawing.resolved = false
	}
	gpu_surface_drawing_recorder_reset(rt)
}

@(private="file")
drawing_note_stale :: proc(
	rt: ^Runtime, node: ^Node, drawing: ^GPU_Surface_Drawing,
	commands: []GPU_Surface_Drawing_Command, clips: []GPU_Surface_Drawing_Clip,
	gradients: []GPU_Surface_Drawing_Gradient, peaks: [][2]i16, points: []GPU_Surface_Drawing_Position,
) {
	shared := min(len(drawing.commands), len(commands))
	old_peak, new_peak, old_point, new_point := 0, 0, 0, 0
	for i in 0..<shared {
		before, after := drawing.commands[i], commands[i]
		old_peaks := drawing.peaks[old_peak:][:drawing_peak_count(before)]
		new_peaks := peaks[new_peak:][:drawing_peak_count(after)]
		old_points := drawing.points[old_point:][:drawing_point_count(before)]
		new_points := points[new_point:][:drawing_point_count(after)]
		if before != after || !drawing_clips_equal(drawing.clips[:], clips, int(before.clip), int(after.clip)) ||
		   !drawing_gradients_equal(drawing.gradients[:], gradients, int(before.gradient), int(after.gradient)) {
			stale_probe_note_drawing(rt, node, i,
				drawing_describe(before, drawing.clips[:], drawing.gradients[:]), drawing_describe(after, clips, gradients))
			return
		}
		for peak, j in old_peaks {
			if peak == new_peaks[j] { continue }
			stale_probe_note_drawing(rt, node, i,
				fmt.tprintf("waveform peak %d = %v", j, peak), fmt.tprintf("waveform peak %d = %v", j, new_peaks[j]))
			return
		}
		for point, j in old_points {
			if point == new_points[j] { continue }
			stale_probe_note_drawing(rt, node, i,
				fmt.tprintf("polyline point %d = %s", j, drawing_describe_position(point)),
				fmt.tprintf("polyline point %d = %s", j, drawing_describe_position(new_points[j])))
			return
		}
		old_peak += len(old_peaks)
		new_peak += len(new_peaks)
		old_point += len(old_points)
		new_point += len(new_points)
	}
	// Only a clip or gradient over nothing differs.
	if len(drawing.commands) == len(commands) { return }
	before, after := "nothing", "nothing"
	if shared < len(drawing.commands) { before = drawing_describe(drawing.commands[shared], drawing.clips[:], drawing.gradients[:]) }
	if shared < len(commands) { after = drawing_describe(commands[shared], clips, gradients) }
	stale_probe_note_drawing(rt, node, shared, before, after)
}

@(private)
drawing_peak_count :: proc(c: GPU_Surface_Drawing_Command) -> int { return int(c.count) if c.kind == .Waveform else 0 }

@(private)
drawing_point_count :: proc(c: GPU_Surface_Drawing_Command) -> int { return int(c.count) if c.kind == .Polyline else 0 }

@(private="file")
drawing_describe_position :: proc(p: GPU_Surface_Drawing_Position) -> string {
	if p.logical == {} { return fmt.tprintf("(%v, %v)", p.at.x, p.at.y) }
	return fmt.tprintf("(%v%+vpx, %v%+vpx)", p.at.x, p.logical.x, p.at.y, p.logical.y)
}

@(private="file")
drawing_clips_equal :: proc(a, b: []GPU_Surface_Drawing_Clip, first_a, first_b: int) -> bool {
	i, j := first_a, first_b
	for i != 0 && j != 0 {
		if a[i-1].a != b[j-1].a || a[i-1].b != b[j-1].b { return false }
		i, j = a[i-1].outer, b[j-1].outer
	}
	return i == 0 && j == 0
}

@(private="file")
drawing_gradients_equal :: proc(a, b: []GPU_Surface_Drawing_Gradient, first_a, first_b: int) -> bool {
	i, j := first_a, first_b
	for i != 0 && j != 0 {
		p, q := a[i-1], b[j-1]
		if p.a != q.a || p.b != q.b || p.count != q.count || p.stops != q.stops { return false }
		i, j = p.outer, q.outer
	}
	return i == 0 && j == 0
}

@(private="file")
drawing_describe :: proc(c: GPU_Surface_Drawing_Command, clips: []GPU_Surface_Drawing_Clip, gradients: []GPU_Surface_Drawing_Gradient) -> string {
	at :: drawing_describe_position
	text: string
	switch c.kind {
	case .Line:      text = fmt.tprintf("line %s to %s thickness %v", at(c.a), at(c.b), c.size)
	case .Rectangle: text = fmt.tprintf("rectangle %s to %s", at(c.a), at(c.b))
	case .Circle:    text = fmt.tprintf("circle %s radius %v", at(c.a), c.size)
	case .Polyline:  text = fmt.tprintf("polyline of %d points thickness %v", c.count, c.size)
	case .Ring:      text = fmt.tprintf("ring %s radius %v thickness %v", at(c.a), c.b.logical.x, c.size)
	case .Arc:       text = fmt.tprintf("arc %s radius %v from %v by %v thickness %v", at(c.a), c.b.logical.x, c.range_start, c.range_span, c.size)
	case .Glow:      text = fmt.tprintf("glow %s radius %v", at(c.a), c.size)
	case .Waveform:  text = fmt.tprintf("%v waveform of %d peaks, range %v+%v, %s to %s thickness %v",
		c.style, c.count, c.range_start, c.range_span, at(c.a), at(c.b), c.size)
	}
	text = fmt.tprintf("%s color (%v, %v, %v, %v)", text, c.color.r, c.color.g, c.color.b, c.color.a)
	for i := int(c.clip); i != 0; i = clips[i-1].outer {
		text = fmt.tprintf("%s clip %s to %s", text, at(clips[i-1].a), at(clips[i-1].b))
	}
	for i := int(c.gradient); i != 0; i = gradients[i-1].outer {
		g := &gradients[i-1]
		text = fmt.tprintf("%s gradient %s to %s of %v", text, at(g.a), at(g.b), g.stops[:g.count])
	}
	return text
}

// gpu_surface_drawings_resolve builds geometry for drawings whose commands or
// laid-out size changed. It runs after layout and before paint, in described and
// in retained-only frames, so no size is ever one frame behind. A description
// reports an incomplete drawing again, as it would any other authoring error.
@(private)
gpu_surface_drawings_resolve :: proc(rt: ^Runtime, described: bool) {
	for id, drawing in rt.gpu_surface_drawings {
		node, found := rt.nodes[id]
		if !found || node == nil || !node.active { continue }
		w, h := node.bounds.w, node.bounds.h
		if drawing.resolved && drawing.width == w && drawing.height == h && drawing.scale == node.surface_dpi_scale {
			if described { drawing_report_dropped(rt, node, drawing) }
			continue
		}
		revision, ok := gpu_surface_next_payload_revision(node.surface_payload_revision)
		if !ok { continue }
		// Somewhere else in a canvas of another size is not a way that was gone.
		if drawing.width != 0 && (drawing.width != w || drawing.height != h) { drawing.motion = {} }
		drawing_build(rt, node, drawing, w, h)
		drawing.width, drawing.height, drawing.scale, drawing.resolved = w, h, node.surface_dpi_scale, true
		gpu_surface_note_payload_commit(rt, id, revision, "described drawing changed", true)
		drawing_report_dropped(rt, node, drawing)
	}
}

@(private="file")
drawing_report_dropped :: proc(rt: ^Runtime, node: ^Node, drawing: ^GPU_Surface_Drawing) {
	if drawing.dropped == 0 { return }
	append_diagnostic(rt, fmt.tprintf(
		"canvas %q at %s:%d is incomplete: it needs %d vertices and one canvas can hold %d.\n" +
		"Dropped primitives: %d, starting in command %d: %s.\n" +
		"Suggestion: draw only what is visible, use one waveform instead of many lines, or split the drawing across sibling canvases.",
		node.label, node.site.file, node.site.line, drawing.requested_vertices, GPU_SURFACE_DRAWING_MAX_VERTICES,
		drawing.dropped, drawing.first_dropped,
		drawing_describe(drawing.commands[drawing.first_dropped], drawing.clips[:], drawing.gradients[:])))
}
