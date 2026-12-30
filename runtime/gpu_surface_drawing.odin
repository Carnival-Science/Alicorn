package alicorn

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:slice"

// Described drawing (#164, experimental). An application describes a drawing in
// the same turn as its controls. The runtime copies the commands, commits them
// with the description, and builds geometry from them after layout, so a canvas
// is right at its first size and at every later one without another description.
//
// Commands are normalized to the canvas: 0..1 on both axes. An inset adds margins
// in logical units, which only layout can resolve, so a recorded position keeps
// both parts. Thickness and radius are logical and not scaled by transforms.

GPU_Surface_Drawing_Primitive :: enum u8 { Rectangle, Line, Circle, Triangle }

// GPU_Surface_Drawing_Order names one primitive of a payload. The list keeps the
// author's paint order across primitive types.
GPU_Surface_Drawing_Order :: struct {
	kind:  GPU_Surface_Drawing_Primitive,
	index: int,
}

// Lines and circles that cross a clip edge become triangles, and so does all that
// a gradient shades. The renderer blends between the corners.
GPU_Surface_Filled_Triangle :: struct {
	points: [3]GPU_Surface_Point,
	colors: [3]Color,
}

// Continuous fills one column for each physical pixel, or draws the samples
// themselves where there is room for them. Bars leaves gaps between thicker
// columns, for small pictures of a sound.
GPU_Surface_Waveform_Style :: enum u32 { Continuous, Bars }

@(private)
GPU_Surface_Drawing_Command_Kind :: enum u32 { Rectangle, Line, Circle, Waveform, Glow }

// GPU_Surface_Drawing_Position is at*size + logical.
@(private)
GPU_Surface_Drawing_Position :: struct { at, logical: GPU_Surface_Point }

// Commands have no padding, so equal ones are equal bytes; see drawing_equal.
@(private)
GPU_Surface_Drawing_Command :: struct {
	kind:        GPU_Surface_Drawing_Command_Kind,
	clip:        i32, // 1-based index into the drawing's clips, or 0
	a, b:        GPU_Surface_Drawing_Position, // opposite corners, ends, or center and nothing
	size:        f32,               // thickness or radius
	range_start: f32,
	range_span:  f32,
	peak_count:  i32,
	color:       Color,
	style:       GPU_Surface_Waveform_Style,
	gradient:    i32, // as clip, into the drawing's gradients
}

#assert(size_of(GPU_Surface_Drawing_Command) == 80)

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
}

// GPU_Surface_Drawing is what one canvas retains. Rectangles, lines and circles
// built from it live in the node's ordinary geometry payload.
@(private)
GPU_Surface_Drawing :: struct {
	commands:      [dynamic]GPU_Surface_Drawing_Command,
	clips:         [dynamic]GPU_Surface_Drawing_Clip,
	gradients:     [dynamic]GPU_Surface_Drawing_Gradient,
	peaks:         [dynamic][2]i16,
	order:         [dynamic]GPU_Surface_Drawing_Order,
	triangles:     [dynamic]GPU_Surface_Filled_Triangle,
	width, height, scale: f32, // what the geometry was built for
	// What the budget left out, or zero dropped primitives.
	requested_vertices, dropped, first_dropped: int,
	resolved:      bool,
}

@(private)
GPU_Surface_Pending_Drawing :: struct {
	node: Node_ID,
	first_command, command_count: int,
	first_clip, clip_count: int,
	first_gradient, gradient_count: int,
	first_peak, peak_count: int,
	// Every waveform so far has the peaks this canvas retains, so none was copied.
	peaks_retained: bool,
}

@(private)
GPU_Surface_Drawing_Transform :: struct { offset, scale: GPU_Surface_Drawing_Position }

@(private)
GPU_Surface_Drawing_Recorder :: struct {
	open:       bool,
	pending:    [dynamic]GPU_Surface_Pending_Drawing,
	commands:   [dynamic]GPU_Surface_Drawing_Command,
	peaks:      [dynamic][2]i16,
	clips:      [dynamic]GPU_Surface_Drawing_Clip,
	open_clips: [dynamic]int,
	gradients:  [dynamic]GPU_Surface_Drawing_Gradient,
	// Indices as in a command. A level that does not shade repeats the one around it.
	open_gradients: [dynamic]int,
	transforms: [dynamic]GPU_Surface_Drawing_Transform,
}

@(private)
gpu_surface_drawing_init :: proc(rt: ^Runtime) {
	rt.gpu_surface_drawings = make(map[Node_ID]^GPU_Surface_Drawing, allocator=rt.persistent_allocator)
	r := &rt.drawing_recorder
	r.pending = make([dynamic]GPU_Surface_Pending_Drawing, 0, allocator=rt.persistent_allocator)
	r.commands = make([dynamic]GPU_Surface_Drawing_Command, 0, allocator=rt.persistent_allocator)
	r.peaks = make([dynamic][2]i16, 0, allocator=rt.persistent_allocator)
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
	delete(drawing.order)
	delete(drawing.triangles)
	free(drawing, rt.persistent_allocator)
}

@(private)
gpu_surface_drawing_shutdown :: proc(rt: ^Runtime) {
	for _, drawing in rt.gpu_surface_drawings { drawing_free(rt, drawing) }
	delete(rt.gpu_surface_drawings)
	r := &rt.drawing_recorder
	delete(r.pending)
	delete(r.commands)
	delete(r.peaks)
	delete(r.clips)
	delete(r.open_clips)
	delete(r.gradients)
	delete(r.open_gradients)
	delete(r.transforms)
}

@(private)
gpu_surface_drawing_destroy :: proc(rt: ^Runtime, id: Node_ID) {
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
	clear(&r.clips)
	clear(&r.open_clips)
	clear(&r.gradients)
	clear(&r.open_gradients)
	clear(&r.transforms)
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
	append(&r.pending, GPU_Surface_Pending_Drawing{node=node, first_command=len(r.commands), first_clip=len(r.clips), first_gradient=len(r.gradients), first_peak=len(r.peaks), peaks_retained=true})
	append(&r.transforms, GPU_Surface_Drawing_Transform{scale={at={1, 1}}})
	return true
}

gpu_surface_drawing_end :: proc(ui: ^UI) {
	r, ok := drawing_recorder(ui)
	if !ok { return }
	if len(r.open_clips) != 0 || len(r.open_gradients) != 0 || len(r.transforms) != 1 {
		append_diagnostic(ui.runtime, "a canvas ended with an open clip, gradient or transform.\nSuggestion: match every push with a pop in the same canvas block.")
	}
	last := &r.pending[len(r.pending)-1]
	last.command_count = len(r.commands)-last.first_command
	last.clip_count = len(r.clips)-last.first_clip
	last.gradient_count = len(r.gradients)-last.first_gradient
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

@(private="file")
drawing_place :: proc(r: ^GPU_Surface_Drawing_Recorder, p: GPU_Surface_Point) -> GPU_Surface_Drawing_Position {
	t := r.transforms[len(r.transforms)-1]
	return {
		at={t.offset.at.x+t.scale.at.x*p.x, t.offset.at.y+t.scale.at.y*p.y},
		logical={t.offset.logical.x+t.scale.logical.x*p.x, t.offset.logical.y+t.scale.logical.y*p.y},
	}
}

@(private="file")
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
	g := GPU_Surface_Drawing_Gradient{a=drawing_place(r, from), b=drawing_place(r, to), outer=level, count=len(stops)}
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
		range_start=range_start, range_span=range_span, peak_count=i32(len(peaks)), style=style,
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
		drawing, exists := rt.gpu_surface_drawings[entry.node]
		peaks: [][2]i16
		if !entry.peaks_retained {
			peaks = r.peaks[entry.first_peak:][:entry.peak_count]
		} else if entry.peak_count > 0 {
			// Two canvases with one identity, already reported, can leave neither.
			if !exists || entry.peak_count > len(drawing.peaks) { continue }
			peaks = drawing.peaks[:entry.peak_count]
		}
		if exists && drawing_equal(drawing.commands[:], commands) && slice.equal(drawing.clips[:], clips) && slice.equal(drawing.gradients[:], gradients) &&
		   len(drawing.peaks) == len(peaks) && (entry.peaks_retained || slice.equal(drawing.peaks[:], peaks)) { continue }
		if exists && rt.stale_probe != nil { drawing_note_stale(rt, node, drawing, commands, clips, gradients, peaks) }
		if !exists {
			drawing = new(GPU_Surface_Drawing, rt.persistent_allocator)
			drawing.commands = make([dynamic]GPU_Surface_Drawing_Command, 0, len(commands), allocator=rt.persistent_allocator)
			drawing.clips = make([dynamic]GPU_Surface_Drawing_Clip, 0, len(clips), allocator=rt.persistent_allocator)
			drawing.gradients = make([dynamic]GPU_Surface_Drawing_Gradient, 0, len(gradients), allocator=rt.persistent_allocator)
			drawing.peaks = make([dynamic][2]i16, 0, len(peaks), allocator=rt.persistent_allocator)
			drawing.order = make([dynamic]GPU_Surface_Drawing_Order, 0, allocator=rt.persistent_allocator)
			drawing.triangles = make([dynamic]GPU_Surface_Filled_Triangle, 0, allocator=rt.persistent_allocator)
			rt.gpu_surface_drawings[entry.node] = drawing
		}
		clear(&drawing.commands)
		append(&drawing.commands, ..commands)
		clear(&drawing.clips)
		append(&drawing.clips, ..clips)
		clear(&drawing.gradients)
		append(&drawing.gradients, ..gradients)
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
	gradients: []GPU_Surface_Drawing_Gradient, peaks: [][2]i16,
) {
	shared := min(len(drawing.commands), len(commands))
	old_peak, new_peak := 0, 0
	for i in 0..<shared {
		before, after := drawing.commands[i], commands[i]
		old_peaks := drawing.peaks[old_peak:][:before.peak_count]
		new_peaks := peaks[new_peak:][:after.peak_count]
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
		old_peak += int(before.peak_count)
		new_peak += int(after.peak_count)
	}
	// Only a clip or gradient over nothing differs.
	if len(drawing.commands) == len(commands) { return }
	before, after := "nothing", "nothing"
	if shared < len(drawing.commands) { before = drawing_describe(drawing.commands[shared], drawing.clips[:], drawing.gradients[:]) }
	if shared < len(commands) { after = drawing_describe(commands[shared], clips, gradients) }
	stale_probe_note_drawing(rt, node, shared, before, after)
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
	at :: proc(p: GPU_Surface_Drawing_Position) -> string {
		if p.logical == {} { return fmt.tprintf("(%v, %v)", p.at.x, p.at.y) }
		return fmt.tprintf("(%v%+vpx, %v%+vpx)", p.at.x, p.logical.x, p.at.y, p.logical.y)
	}
	text: string
	switch c.kind {
	case .Line:      text = fmt.tprintf("line %s to %s thickness %v", at(c.a), at(c.b), c.size)
	case .Rectangle: text = fmt.tprintf("rectangle %s to %s", at(c.a), at(c.b))
	case .Circle:    text = fmt.tprintf("circle %s radius %v", at(c.a), c.size)
	case .Glow:      text = fmt.tprintf("glow %s radius %v", at(c.a), c.size)
	case .Waveform:  text = fmt.tprintf("%v waveform of %d peaks, range %v+%v, %s to %s thickness %v",
		c.style, c.peak_count, c.range_start, c.range_span, at(c.a), at(c.b), c.size)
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

@(private="file")
Drawing_Builder :: struct {
	node:     ^Node,
	drawing:  ^GPU_Surface_Drawing,
	vertices: int, // kept
	command:  int, // being built
	// What shades the command being built, laid out.
	shades:      [DRAWING_SHADES_MAX]Drawing_Shade,
	shade_count: int,
}

// More gradients than this inside each other leave the outermost out.
@(private="file")
DRAWING_SHADES_MAX :: 4

@(private="file")
Drawing_Shade :: struct {
	from, way: GPU_Surface_Point, // way is scaled so that its product with an offset is 0..1
	count:     int,
	stops:     [GPU_SURFACE_DRAWING_GRADIENT_STOPS]Color,
}

@(private="file")
drawing_build :: proc(rt: ^Runtime, node: ^Node, drawing: ^GPU_Surface_Drawing, w, h: f32) {
	clear(&node.surface_segments)
	clear(&node.surface_circles)
	clear(&node.surface_rectangles)
	clear(&drawing.order)
	clear(&drawing.triangles)
	if w <= 0 || h <= 0 { return }
	b := Drawing_Builder{node=node, drawing=drawing}
	peak := 0
	drawing.requested_vertices, drawing.dropped = 0, 0
	for c, index in drawing.commands {
		b.command = index
		a, z := drawing_resolve(c.a, w, h), drawing_resolve(c.b, w, h)
		clipped := c.clip != 0
		clip := Rect{0, 0, w, h}
		for i := int(c.clip); i != 0; i = drawing.clips[i-1].outer {
			clip = rect_intersection(clip, drawing_corners(
				drawing_resolve(drawing.clips[i-1].a, w, h), drawing_resolve(drawing.clips[i-1].b, w, h)))
		}
		b.shade_count = 0
		for i := int(c.gradient); i != 0 && b.shade_count < DRAWING_SHADES_MAX; i = drawing.gradients[i-1].outer {
			g := &drawing.gradients[i-1]
			from, to := drawing_resolve(g.a, w, h), drawing_resolve(g.b, w, h)
			way := GPU_Surface_Point{to.x-from.x, to.y-from.y}
			length := way.x*way.x+way.y*way.y
			// Without a direction it cannot shade. The canvas may just have no room yet.
			if length <= 1e-6 { continue }
			b.shades[b.shade_count] = {from, {way.x/length, way.y/length}, g.count, g.stops}
			b.shade_count += 1
		}
		switch c.kind {
		case .Rectangle:
			bounds := drawing_corners(a, z)
			if clipped { bounds = rect_intersection(bounds, clip) }
			drawing_build_rectangle(&b, bounds, c.color)
		case .Glow:
			drawing_build_glow(&b, a, c.size, c.color, clip)
		case .Line:
			drawing_build_line(&b, a, z, c.size, c.color, clip, clipped)
		case .Circle:
			drawing_build_circle(&b, a, c.size, c.color, clip, clipped)
		case .Waveform:
			drawing_build_waveform(&b, drawing.peaks[peak:][:c.peak_count], c, a, z, clip)
			peak += int(c.peak_count)
		}
	}
	if drawing.dropped > 0 { rt.stats.surface_geometry_overflow_rejections += 1 }
}

@(private="file")
drawing_resolve :: proc(p: GPU_Surface_Drawing_Position, w, h: f32) -> GPU_Surface_Point {
	return {p.at.x*w+p.logical.x, p.at.y*h+p.logical.y}
}

@(private="file")
drawing_corners :: proc(a, b: GPU_Surface_Point) -> Rect {
	return {min(a.x, b.x), min(a.y, b.y), abs(b.x-a.x), abs(b.y-a.y)}
}

// drawing_reserve stops at the first primitive that does not fit, so what is
// drawn is a prefix of what was described.
@(private="file")
drawing_reserve :: proc(b: ^Drawing_Builder, count: int) -> bool {
	b.drawing.requested_vertices += count
	if b.drawing.dropped > 0 || b.vertices+count > GPU_SURFACE_DRAWING_MAX_VERTICES {
		if b.drawing.dropped == 0 { b.drawing.first_dropped = b.command }
		b.drawing.dropped += 1
		return false
	}
	b.vertices += count
	return true
}

@(private="file")
drawing_build_rectangle :: proc(b: ^Drawing_Builder, bounds: Rect, color: Color) {
	if bounds.w <= 0 || bounds.h <= 0 { return }
	if b.shade_count > 0 {
		if drawing_build_shaded_cells(b, bounds, color) { return }
		x, y := bounds.x+bounds.w, bounds.y+bounds.h
		corners := [4]GPU_Surface_Point{{bounds.x, bounds.y}, {x, bounds.y}, {x, y}, {bounds.x, y}}
		drawing_build_shaded(b, corners[:], color)
		return
	}
	if !drawing_reserve(b, GPU_SURFACE_RECTANGLE_VERTICES) { return }
	append(&b.node.surface_rectangles, GPU_Surface_Filled_Rectangle{bounds, color})
	append(&b.drawing.order, GPU_Surface_Drawing_Order{.Rectangle, len(b.node.surface_rectangles)-1})
}

// drawing_build_shaded_cells is drawing_build_shaded for a rectangle under
// gradients that run along its sides, which is what a waveform is made of.
@(private="file")
drawing_build_shaded_cells :: proc(b: ^Drawing_Builder, bounds: Rect, color: Color) -> bool {
	CUTS :: 2+DRAWING_SHADES_MAX*GPU_SURFACE_DRAWING_GRADIENT_STOPS
	Cuts :: struct { at: [CUTS]f32, count: int }
	add :: proc(cuts: ^Cuts, at: f32) {
		place := cuts.count
		for place > 0 && cuts.at[place-1] > at { place -= 1 }
		if place == 0 || place == cuts.count || cuts.at[place-1] == at { return } // outside, or there already
		copy(cuts.at[place+1:cuts.count+1], cuts.at[place:cuts.count])
		cuts.at[place] = at
		cuts.count += 1
	}
	xs, ys: Cuts
	xs.at[0], xs.at[1], xs.count = bounds.x, bounds.x+bounds.w, 2
	ys.at[0], ys.at[1], ys.count = bounds.y, bounds.y+bounds.h, 2
	for &s in b.shades[:b.shade_count] {
		if s.way.x != 0 && s.way.y != 0 { return false }
		for stop in 0..<s.count {
			at := f32(stop)/f32(s.count-1)
			if s.way.y == 0 { add(&xs, s.from.x+at/s.way.x) } else { add(&ys, s.from.y+at/s.way.y) }
		}
	}
	if !drawing_reserve(b, (xs.count-1)*(ys.count-1)*6) { return true }
	for row in 0..<ys.count-1 {
		top, bottom := ys.at[row], ys.at[row+1]
		p, q := GPU_Surface_Point{xs.at[0], top}, GPU_Surface_Point{xs.at[0], bottom}
		cp, cq := drawing_shaded_color(b, p, color), drawing_shaded_color(b, q, color)
		for x in xs.at[1:xs.count] {
			r, s := GPU_Surface_Point{x, top}, GPU_Surface_Point{x, bottom}
			cr, cs := drawing_shaded_color(b, r, color), drawing_shaded_color(b, s, color)
			first := len(b.drawing.triangles)
			append(&b.drawing.triangles, GPU_Surface_Filled_Triangle{{p, r, s}, {cp, cr, cs}}, GPU_Surface_Filled_Triangle{{p, s, q}, {cp, cs, cq}})
			append(&b.drawing.order, GPU_Surface_Drawing_Order{.Triangle, first}, GPU_Surface_Drawing_Order{.Triangle, first+1})
			p, q, cp, cq = r, s, cr, cs
		}
	}
	return true
}

@(private="file")
drawing_shade_at :: proc(s: ^Drawing_Shade, p: GPU_Surface_Point) -> f32 {
	return (p.x-s.from.x)*s.way.x+(p.y-s.from.y)*s.way.y
}

@(private="file")
drawing_shaded_color :: proc(b: ^Drawing_Builder, p: GPU_Surface_Point, color: Color) -> Color {
	result := color
	for &s in b.shades[:b.shade_count] {
		at := clamp(drawing_shade_at(&s, p), 0, 1)*f32(s.count-1)
		stop := min(int(at), s.count-2)
		shade := color_mix(s.stops[stop], s.stops[stop+1], at-f32(stop))
		result = {result.r*shade.r, result.g*shade.g, result.b*shade.b, result.a*shade.a}
	}
	return result
}

// Each cut adds at most one corner, and there is one cut for each stop.
@(private="file")
DRAWING_OUTLINE_MAX :: GPU_SURFACE_CIRCLE_SEGMENTS+4+DRAWING_SHADES_MAX*GPU_SURFACE_DRAWING_GRADIENT_STOPS

// drawing_build_shaded cuts a convex outline at the stops, so that color changes
// evenly inside each piece, and gives every corner its color.
@(private="file")
drawing_build_shaded :: proc(b: ^Drawing_Builder, outline: []GPU_Surface_Point, color: Color, shade := 0) {
	if shade < b.shade_count {
		s := &b.shades[shade]
		rest: [DRAWING_OUTLINE_MAX]GPU_Surface_Point
		count := copy(rest[:], outline)
		for stop in 0..<s.count {
			before, after: [DRAWING_OUTLINE_MAX]GPU_Surface_Point
			low, high := 0, 0
			limit := f32(stop)/f32(s.count-1)
			for i in 0..<count {
				p, q := rest[i], rest[(i+1)%count]
				dp, dq := drawing_shade_at(s, p)-limit, drawing_shade_at(s, q)-limit
				if dp <= 0 { before[low] = p; low += 1 }
				if dp >= 0 { after[high] = p; high += 1 }
				if dp < 0 && dq > 0 || dp > 0 && dq < 0 {
					t := dp/(dp-dq)
					cut := GPU_Surface_Point{p.x+(q.x-p.x)*t, p.y+(q.y-p.y)*t}
					before[low], after[high] = cut, cut
					low, high = low+1, high+1
				}
			}
			// What only touches the line has no area on this side of it.
			if low >= 3 && high >= 3 {
				drawing_build_shaded(b, before[:low], color, shade+1)
				rest, count = after, high
			} else if high < 3 {
				break
			}
		}
		drawing_build_shaded(b, rest[:count], color, shade+1)
		return
	}
	if len(outline) < 3 || !drawing_reserve(b, (len(outline)-2)*3) { return }
	first := drawing_shaded_color(b, outline[0], color)
	last := drawing_shaded_color(b, outline[1], color)
	for i in 1..<len(outline)-1 {
		next := drawing_shaded_color(b, outline[i+1], color)
		append(&b.drawing.triangles, GPU_Surface_Filled_Triangle{{outline[0], outline[i], outline[i+1]}, {first, last, next}})
		append(&b.drawing.order, GPU_Surface_Drawing_Order{.Triangle, len(b.drawing.triangles)-1})
		last = next
	}
}

// drawing_build_glow is rings around a center, each corner with the light there.
// The light falls off quickly at first and reaches nothing without an edge.
@(private="file")
drawing_build_glow :: proc(b: ^Drawing_Builder, center: GPU_Surface_Point, radius: f32, color: Color, clip: Rect) {
	SEGMENTS :: 32
	RINGS :: 5
	if center.x+radius <= clip.x || center.x-radius >= clip.x+clip.w || center.y+radius <= clip.y || center.y-radius >= clip.y+clip.h { return }
	light :: proc(color: Color, ring: int) -> Color {
		t := 1-f32(ring)/RINGS
		return {color.r, color.g, color.b, color.a*t*t*(3-2*t)}
	}
	at :: proc(center: GPU_Surface_Point, radius: f32, segment: int) -> GPU_Surface_Point {
		angle := f32(segment%SEGMENTS)*(math.TAU/SEGMENTS)
		return {center.x+math.cos(angle)*radius, center.y+math.sin(angle)*radius}
	}
	for ring in 0..<RINGS {
		near, far := radius*f32(ring)/RINGS, radius*f32(ring+1)/RINGS
		inside, outside := light(color, ring), light(color, ring+1)
		for segment in 0..<SEGMENTS {
			outline := [4]GPU_Surface_Point{at(center, near, segment), at(center, far, segment), at(center, far, segment+1), at(center, near, segment+1)}
			colors := [4]Color{inside, outside, outside, inside}
			for corners in ([2][3]int{{0, 1, 2}, {0, 2, 3}}) {
				if ring == 0 && corners[2] == 3 { continue } // the center is one point
				drawing_build_lit(b, {outline[corners[0]], outline[corners[1]], outline[corners[2]]},
					{colors[corners[0]], colors[corners[1]], colors[corners[2]]}, clip)
			}
		}
	}
}

// drawing_build_lit adds a triangle whose corners have their colors, cut to clip.
@(private="file")
drawing_build_lit :: proc(b: ^Drawing_Builder, points: [3]GPU_Surface_Point, colors: [3]Color, clip: Rect) {
	Corner :: struct { at: GPU_Surface_Point, color: Color }
	buffers: [2][3+4]Corner
	for p, i in points { buffers[0][i] = {p, colors[i]} }
	count, source := 3, 0
	for edge in 0..<4 {
		from, to := &buffers[source], &buffers[1-source]
		kept := 0
		for i in 0..<count {
			p, q := from[i], from[(i+1)%count]
			dp, dq := drawing_edge_distance(p.at, clip, edge), drawing_edge_distance(q.at, clip, edge)
			if dp >= 0 { to[kept] = p; kept += 1 }
			if (dp >= 0) != (dq >= 0) {
				t := dp/(dp-dq)
				to[kept] = {{p.at.x+(q.at.x-p.at.x)*t, p.at.y+(q.at.y-p.at.y)*t}, color_mix(p.color, q.color, t)}
				kept += 1
			}
		}
		count, source = kept, 1-source
		if count < 3 { return }
	}
	if !drawing_reserve(b, (count-2)*3) { return }
	corners := buffers[source][:count]
	for &corner in corners { corner.color = drawing_shaded_color(b, corner.at, corner.color) }
	for i in 1..<count-1 {
		append(&b.drawing.triangles, GPU_Surface_Filled_Triangle{
			{corners[0].at, corners[i].at, corners[i+1].at}, {corners[0].color, corners[i].color, corners[i+1].color},
		})
		append(&b.drawing.order, GPU_Surface_Drawing_Order{.Triangle, len(b.drawing.triangles)-1})
	}
}

@(private="file")
drawing_build_line :: proc(b: ^Drawing_Builder, a, z: GPU_Surface_Point, thickness: f32, color: Color, clip: Rect, clipped: bool) {
	dx, dy := z.x-a.x, z.y-a.y
	length := math.sqrt(dx*dx+dy*dy)
	// The mesh builder emits nothing for a shorter line.
	if length <= 0.001 { return }
	if clipped || b.shade_count > 0 {
		nx, ny := -dy/length*thickness/2, dx/length*thickness/2
		corners := [4]GPU_Surface_Point{{a.x-nx, a.y-ny}, {z.x-nx, z.y-ny}, {z.x+nx, z.y+ny}, {a.x+nx, a.y+ny}}
		if clipped && !drawing_inside(corners[:], clip) { drawing_build_clipped(b, corners[:], color, clip); return }
		if b.shade_count > 0 { drawing_build_shaded(b, corners[:], color); return }
	}
	if !drawing_reserve(b, 6) { return }
	append(&b.node.surface_segments, GPU_Surface_Line_Segment{a, z, thickness, color})
	append(&b.drawing.order, GPU_Surface_Drawing_Order{.Line, len(b.node.surface_segments)-1})
}

@(private="file")
drawing_build_circle :: proc(b: ^Drawing_Builder, center: GPU_Surface_Point, radius: f32, color: Color, clip: Rect, clipped: bool) {
	if clipped || b.shade_count > 0 {
		outline: [GPU_SURFACE_CIRCLE_SEGMENTS]GPU_Surface_Point
		for &p, i in outline {
			angle := f32(i)*6.283185307179586/f32(GPU_SURFACE_CIRCLE_SEGMENTS)
			p = {center.x+math.cos(angle)*radius, center.y+math.sin(angle)*radius}
		}
		if clipped && !drawing_inside(outline[:], clip) { drawing_build_clipped(b, outline[:], color, clip); return }
		if b.shade_count > 0 { drawing_build_shaded(b, outline[:], color); return }
	}
	if !drawing_reserve(b, GPU_SURFACE_CIRCLE_SEGMENTS*3) { return }
	append(&b.node.surface_circles, GPU_Surface_Filled_Circle{center, radius, color})
	append(&b.drawing.order, GPU_Surface_Drawing_Order{.Circle, len(b.node.surface_circles)-1})
}

@(private="file")
drawing_inside :: proc(points: []GPU_Surface_Point, clip: Rect) -> bool {
	for p in points {
		if p.x < clip.x || p.x > clip.x+clip.w || p.y < clip.y || p.y > clip.y+clip.h { return false }
	}
	return true
}

// drawing_build_clipped cuts a convex outline to clip and fans the rest.
@(private="file")
drawing_build_clipped :: proc(b: ^Drawing_Builder, outline: []GPU_Surface_Point, color: Color, clip: Rect) {
	if clip.w <= 0 || clip.h <= 0 { return }
	// Each edge of the clip adds at most one corner.
	buffers: [2][GPU_SURFACE_CIRCLE_SEGMENTS+4]GPU_Surface_Point
	count := copy(buffers[0][:], outline)
	source := 0
	for edge in 0..<4 {
		from, to := &buffers[source], &buffers[1-source]
		kept := 0
		for i in 0..<count {
			p, q := from[i], from[(i+1)%count]
			dp, dq := drawing_edge_distance(p, clip, edge), drawing_edge_distance(q, clip, edge)
			if dp >= 0 { to[kept] = p; kept += 1 }
			if (dp >= 0) != (dq >= 0) {
				t := dp/(dp-dq)
				to[kept] = {p.x+(q.x-p.x)*t, p.y+(q.y-p.y)*t}
				kept += 1
			}
		}
		count = kept
		source = 1-source
		if count < 3 { return }
	}
	drawing_build_shaded(b, buffers[source][:count], color)
}

// drawing_edge_distance is positive inside the clip.
@(private="file")
drawing_edge_distance :: proc(p: GPU_Surface_Point, clip: Rect, edge: int) -> f32 {
	switch edge {
	case 0: return p.x-clip.x
	case 1: return clip.x+clip.w-p.x
	case 2: return p.y-clip.y
	}
	return clip.y+clip.h-p.y
}

// One canvas can hold this many columns and still have room for more.
GPU_SURFACE_DRAWING_WAVEFORM_COLUMNS :: 8192

@(private="file")
drawing_build_waveform :: proc(
	b: ^Drawing_Builder, peaks: [][2]i16, c: GPU_Surface_Drawing_Command, a, z: GPU_Surface_Point, clip: Rect,
) {
	total := len(peaks)
	start := clamp(c.range_start, 0, 1)
	end := clamp(c.range_start+c.range_span, start, 1)
	from, span := f64(start)*f64(total), f64(end-start)*f64(total)
	first := min(total-1, int(from))
	last := clamp(int(math.ceil(from+span)), first+1, total)
	width := z.x-a.x
	middle, half := (a.y+z.y)/2, (z.y-a.y)/2
	scale := max(b.node.surface_dpi_scale, 0.01)
	level :: proc(value: i16, middle, half: f32) -> f32 { return middle-max(f32(value)/32767, -1)*half }

	pitch := max(1.5, 1.5*c.size)
	if c.style == .Continuous { pitch = 1/scale }
	most := GPU_SURFACE_DRAWING_WAVEFORM_COLUMNS
	// A gradient that turns in the middle cuts every column in two.
	if b.shade_count > 0 { most /= 2 }
	columns := clamp(int(abs(width)/pitch+0.01), 1, most)

	if c.style == .Continuous && last-first < columns && drawing_waveform_is_samples(peaks[first:last]) {
		// Every pair is one sample, so what lies between two is a line. The samples
		// just outside the range keep it going to the edges.
		area := rect_intersection(clip, {min(a.x, z.x), min(a.y, z.y)-c.size, abs(width), abs(z.y-a.y)+2*c.size})
		place := [2]f32{a.x-f32((from-0.5)/span)*width, f32(1/span)*width}
		if span <= 0 { return }
		if total == 1 { y := level(peaks[0][0], middle, half); drawing_build_line(b, {a.x, y}, {z.x, y}, c.size, c.color, area, true); return }
		for i in max(1, first)..<min(total, last+1) {
			p := GPU_Surface_Point{place[0]+f32(i-1)*place[1], level(peaks[i-1][0], middle, half)}
			q := GPU_Surface_Point{place[0]+f32(i)*place[1], level(peaks[i][0], middle, half)}
			drawing_build_line(b, p, q, c.size, c.color, area, true)
		}
		return
	}

	if c.style == .Bars { columns = min(columns, last-first) }
	least := c.size if c.style == .Bars else max(c.size, 1/scale)
	before_low, before_high := max(i16), min(i16)
	next := first
	for column in 0..<columns {
		lo_index := min(next, last-1)
		next = last if column == columns-1 else clamp(int(from+span*f64(column+1)/f64(columns)), next, last)
		low, high := max(i16), min(i16)
		for peak in peaks[lo_index:max(next, lo_index+1)] {
			low = min(low, peak[0], peak[1])
			high = max(high, peak[0], peak[1])
		}
		if c.style == .Bars {
			x := a.x+(f32(column)+0.5)*width/f32(columns)
			top, bottom := level(high, middle, half), level(low, middle, half)
			// Silence is still a line, and a solid one: every quiet column starts on
			// the same row instead of straddling two.
			if abs(bottom-top) < 1 { bottom = top+1 }
			drawing_build_line(b, {x, top}, {x, bottom}, c.size, c.color, clip, c.clip != 0)
			continue
		}
		// A steep signal can leave one column where the next has not begun. The sound
		// passed through what is between them.
		reach_low, reach_high := low, high
		if column > 0 { reach_low, reach_high = min(low, before_high), max(high, before_low) }
		before_low, before_high = low, high
		top, bottom := level(reach_high, middle, half), level(reach_low, middle, half)
		if short := least-abs(bottom-top); short > 0 {
			way := f32(1) if bottom >= top else -1
			top -= way*short/2
			bottom += way*short/2
		}
		// Neighbours share an edge, so there is no gap at any scale.
		left, right := a.x+f32(column)*width/f32(columns), a.x+f32(column+1)*width/f32(columns)
		bounds := drawing_corners({left, top}, {right, bottom})
		if c.clip != 0 { bounds = rect_intersection(bounds, clip) }
		drawing_build_rectangle(b, bounds, c.color)
	}
}

// A pair with two different ends stands for many samples. What happened between
// its neighbours is not known, so only pairs without any are joined by a line.
@(private="file")
drawing_waveform_is_samples :: proc(peaks: [][2]i16) -> bool {
	for peak in peaks { if peak[0] != peak[1] { return false } }
	return true
}
