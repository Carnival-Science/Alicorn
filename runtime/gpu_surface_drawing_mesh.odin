package alicorn

import "core:math"

// How a described drawing becomes triangles. An author gives shapes; this file
// decides how to draw them at the display's resolution.
//
// All of it works in physical pixels. A slanted or round edge fades over one pixel,
// centered on where the edge is, so that a pixel holds about as much color as the
// shape covers of it and a shape weighs the same wherever it lies between pixels.
// An edge that is level or upright is put on a whole pixel instead, where it is
// sharp: rectangles, clips, waveform bars, and lines that run along an axis.
//
// The renderers place a canvas on a whole pixel, so what is on one here is there.

// Color fades with the coverage of the corners. uv is a place in the mask texture,
// which is opaque in its middle.
GPU_Surface_Drawing_Vertex :: struct {
	position: [2]f32, // logical, from the corner of the canvas
	uv:       [2]f32,
	color:    Color,
}

// The mask texture is a grid of cells. The one in the middle is the disc of a point
// marker, and the others are dots of growing radius. A texel of a dot is how much of a pixel
// at that distance from the center the dot covers, so a dot is right wherever it
// lies between pixels and costs one quad.
GPU_SURFACE_MASK_CELL :: 32
GPU_SURFACE_MASK_COLUMNS :: 5
GPU_SURFACE_MASK_MARKER :: 12 // the cell in the middle
GPU_SURFACE_MASK_SIZE :: GPU_SURFACE_MASK_CELL*GPU_SURFACE_MASK_COLUMNS
GPU_SURFACE_MASK_DOTS :: 16
// Beyond its radius no pixel further than this from a dot's center is touched.
GPU_SURFACE_MASK_REACH :: 0.75
GPU_SURFACE_MASK_LEAST :: 0.35
GPU_SURFACE_MASK_GROWTH :: 1.215 // from one dot to the next
GPU_SURFACE_MASK_MOST :: 7.0

// GPU_Surface_Mask_Dot_Radius is the radius of a dot in physical pixels.
GPU_Surface_Mask_Dot_Radius :: proc(dot: int) -> f32 {
	return GPU_SURFACE_MASK_LEAST*math.pow(f32(GPU_SURFACE_MASK_GROWTH), f32(dot))
}

// GPU_Surface_Mask_Dot_Cell is where a dot is, in cells from the corner.
GPU_Surface_Mask_Dot_Cell :: proc(dot: int) -> (column, row: int) {
	cell := dot if dot < GPU_SURFACE_MASK_MARKER else dot+1
	return cell%GPU_SURFACE_MASK_COLUMNS, cell/GPU_SURFACE_MASK_COLUMNS
}

@(private="file")
Corner :: struct {
	at:    [2]f32, // physical pixels from the corner of the canvas
	cover: f32,
	uv:    [2]f32,
}

@(private="file")
SOLID :: [2]f32{0.5, 0.5}

@(private="file")
Drawing_Builder :: struct {
	recorder: ^GPU_Surface_Drawing_Recorder,
	drawing:  ^GPU_Surface_Drawing,
	scale:    f32,
	size:     [2]f32, // physical pixels
	command:  int,    // being built
	color:    Color,
	clip:     [2][2]f32, // corners
	clipped:  bool,      // by more than the canvas
	smooth:   bool,      // the command being built has edges that fade
	// What shades the command being built, laid out.
	shades:      [DRAWING_SHADES_MAX]Drawing_Shade,
	shade_count: int,
	// The primitive being built: where it began, and what it takes so far.
	first, wanted: int,
}

// More gradients than this inside each other leave the outermost out.
@(private="file")
DRAWING_SHADES_MAX :: 4

@(private="file")
Drawing_Shade :: struct {
	from, way: [2]f32, // way is scaled so that its product with an offset is 0..1
	margin:    f32,    // a stop this near the end of a piece does not cut it
	count:     int,
	stops:     [GPU_SURFACE_DRAWING_GRADIENT_STOPS]Color,
}

@(private)
drawing_build :: proc(rt: ^Runtime, node: ^Node, drawing: ^GPU_Surface_Drawing, w, h: f32) {
	clear(&drawing.vertices)
	clear(&drawing.shifts)
	shifts := drawing.motion.active && !drawing.linked
	drawing.requested_vertices, drawing.dropped = 0, 0
	if w <= 0 || h <= 0 { return }
	scale := max(node.surface_dpi_scale, 0.01)
	b := Drawing_Builder{recorder=&rt.drawing_recorder, drawing=drawing, scale=scale, size={w, h}*scale}
	peak, point := 0, 0
	for c, index in drawing.commands {
		b.command, b.color = index, c.color
		peaks := drawing.peaks[peak:][:drawing_peak_count(c)]
		points := drawing.points[point:][:drawing_point_count(c)]
		peak += len(peaks)
		point += len(points)
		a, z := drawing_resolve(&b, c.a, c.parts[0]), drawing_resolve(&b, c.b, c.parts[1])
		look, place := drawing_look(&b, c)
		if look.opacity <= 0 { continue }
		b.color.a *= look.opacity
		// What is round is built at its size, with edges as sharp as ever. The rest is
		// stretched afterwards.
		round, grown := f32(1), look != CANVAS_LOOK_PLAIN
		if c.kind == .Circle || c.kind == .Glow || c.kind == .Ring || c.kind == .Arc {
			round = look.scale
			look.scale = 1
			a = place+(a-place)*round
		}
		built := len(drawing.vertices)
		defer if grown {
			at := place/scale
			for &v in drawing.vertices[built:] { v.position = at+(v.position-at)*look.scale+look.offset }
		}
		b.clip = {{0, 0}, {math.ceil(b.size.x)+1, math.ceil(b.size.y)+1}}
		// It may be in view now and not where it ends.
		if shifts && c.parts[0] != 0 { b.clip = {b.clip[0]-1e6, b.clip[1]+1e6} }
		defer if shifts {
			s: [4]f32
			if c.parts[0] != 0 { p := &drawing.parts[c.parts[0]-1]; s = {p.offset.x, p.offset.y, p.speed.x, p.speed.y} }
			for len(drawing.shifts) < len(drawing.vertices) { append(&drawing.shifts, s) }
		}
		b.clipped = c.clip != 0
		b.smooth = c.kind != .Rectangle && (c.kind != .Waveform || c.style != .Bars)
		for i := int(c.clip); i != 0; i = drawing.clips[i-1].outer {
			drawing_clip_to(&b, drawing_resolve(&b, drawing.clips[i-1].a), drawing_resolve(&b, drawing.clips[i-1].b))
		}
		if b.clip[1].x <= b.clip[0].x || b.clip[1].y <= b.clip[0].y { continue }
		b.shade_count = 0
		for i := int(c.gradient); i != 0 && b.shade_count < DRAWING_SHADES_MAX; i = drawing.gradients[i-1].outer {
			g := &drawing.gradients[i-1]
			from, to := drawing_resolve(&b, g.a, g.parts[0]), drawing_resolve(&b, g.b, g.parts[1])
			way := to-from
			length := way.x*way.x+way.y*way.y
			// Without a direction it cannot shade. The canvas may just have no room yet.
			if length <= 1e-6 { continue }
			b.shades[b.shade_count] = {from, way/length, min(1.5/math.sqrt(length), 0.1/f32(g.count-1)), g.count, g.stops}
			b.shade_count += 1
		}
		size := c.size*scale
		if c.kind == .Circle || c.kind == .Glow { size *= round }
		switch c.kind {
		case .Rectangle: drawing_build_rectangle(&b, a, z)
		case .Glow:      drawing_build_glow(&b, a, size)
		case .Circle:    drawing_build_circle(&b, a, size)
		case .Ring:      drawing_build_ring(&b, a, c.b.logical.x*scale*round, size, 0, math.TAU)
		case .Arc:       drawing_build_ring(&b, a, c.b.logical.x*scale*round, size, c.range_start, c.range_span)
		case .Waveform:  drawing_build_waveform(&b, peaks, c, a, z)
		case .Line:
			clear(&b.recorder.outline)
			append(&b.recorder.outline, a, z)
			drawing_build_stroke(&b, size, true)
		case .Polyline:
			clear(&b.recorder.outline)
			for p in points { append(&b.recorder.outline, drawing_resolve(&b, p, c.parts[0])) }
			drawing_build_stroke(&b, size, true)
		}
	}
	if drawing.dropped > 0 { rt.stats.surface_geometry_overflow_rejections += 1 }
}

// drawing_look is how the parts of a command are shown. What joins two is as faint as
// the fainter one, and has no place to grow from.
@(private="file")
drawing_look :: proc(b: ^Drawing_Builder, c: GPU_Surface_Drawing_Command) -> (look: Canvas_Part_Look, place: [2]f32) {
	look = CANVAS_LOOK_PLAIN
	if c.parts == {} { return }
	if c.parts[0] == c.parts[1] {
		p := &b.drawing.parts[c.parts[0]-1]
		return p.look, drawing_resolve(b, p.at, c.parts[0])
	}
	for part in c.parts { if part != 0 { look.opacity = min(look.opacity, b.drawing.parts[part-1].look.opacity) } }
	return
}

@(private="file")
drawing_resolve :: proc(b: ^Drawing_Builder, p: GPU_Surface_Drawing_Position, part: i32 = 0) -> [2]f32 {
	at := [2]f32{p.at.x*b.size.x+p.logical.x*b.scale, p.at.y*b.size.y+p.logical.y*b.scale}
	if b.drawing.linked { at += drawing_part_shift(b.drawing, part)*b.scale }
	return at
}

@(private="file")
snap :: proc(v: f32) -> f32 { return math.floor(v+0.5) }

// drawing_snap_far is snap for a right or lower edge. One that reaches the end of
// the canvas goes past it, and the canvas cuts it at the pixel its parent ends on.
@(private="file")
drawing_snap_far :: proc(b: ^Drawing_Builder, v: f32, axis: int) -> f32 {
	return math.ceil(b.size[axis])+1 if v >= b.size[axis]-0.01 else snap(v)
}

@(private="file")
drawing_clip_to :: proc(b: ^Drawing_Builder, a, z: [2]f32) {
	for axis in 0..<2 {
		b.clip[0][axis] = max(b.clip[0][axis], snap(min(a[axis], z[axis])))
		b.clip[1][axis] = min(b.clip[1][axis], drawing_snap_far(b, max(a[axis], z[axis]), axis))
	}
}

// ---- Primitives and the budget

// A primitive is drawn whole or not at all, and drawing stops at the first that
// does not fit, so what is drawn is the beginning of what was described.
@(private="file")
drawing_begin :: proc(b: ^Drawing_Builder) { b.first, b.wanted = len(b.drawing.vertices), 0 }

@(private="file")
drawing_end :: proc(b: ^Drawing_Builder) {
	b.drawing.requested_vertices += b.wanted
	if b.wanted == 0 || b.first+b.wanted <= GPU_SURFACE_DRAWING_MAX_VERTICES && b.drawing.dropped == 0 { return }
	resize(&b.drawing.vertices, b.first)
	if b.drawing.dropped == 0 { b.drawing.first_dropped = b.command }
	b.drawing.dropped += 1
}

// A piece starts as a triangle or quad. A clip edge adds at most one corner, and so
// does each stop of a gradient.
@(private="file")
PIECE_CORNERS :: 4+4+DRAWING_SHADES_MAX*GPU_SURFACE_DRAWING_GRADIENT_STOPS

@(private="file")
Piece :: struct {
	corners: [PIECE_CORNERS]Corner,
	count:   int,
}

@(private="file")
corner :: proc(at: [2]f32, cover: f32 = 1) -> Corner { return {at, cover, SOLID} }

// drawing_emit draws a convex piece: cut to the clip, cut where a gradient turns,
// and with the color of every corner.
@(private="file")
drawing_emit :: proc(b: ^Drawing_Builder, corners: ..Corner) {
	low, high := corners[0].at, corners[0].at
	for c in corners[1:] {
		low = {min(low.x, c.at.x), min(low.y, c.at.y)}
		high = {max(high.x, c.at.x), max(high.y, c.at.y)}
	}
	if low.x >= b.clip[1].x || high.x <= b.clip[0].x || low.y >= b.clip[1].y || high.y <= b.clip[0].y { return }
	inside := !b.clipped || low.x >= b.clip[0].x && high.x <= b.clip[1].x && low.y >= b.clip[0].y && high.y <= b.clip[1].y
	if inside && b.shade_count == 0 { drawing_fan(b, corners); return }
	piece: Piece = ---
	piece.count = copy(piece.corners[:], corners)
	if !inside {
		for edge in 0..<4 {
			axis := edge%2
			away: [PIECE_CORNERS]f32 = ---
			for c, i in piece.corners[:piece.count] {
				away[i] = c.at[axis]-b.clip[0][axis] if edge < 2 else b.clip[1][axis]-c.at[axis]
			}
			kept, rest: Piece = ---, ---
			drawing_split(&piece, &away, &kept, &rest)
			piece = kept
			if piece.count < 3 { return }
		}
	}
	drawing_shade(b, &piece, 0)
}

// drawing_split divides a convex piece where away is zero.
@(private="file")
drawing_split :: proc(piece: ^Piece, away: ^[PIECE_CORNERS]f32, over, under: ^Piece) {
	over.count, under.count = 0, 0
	for p, i in piece.corners[:piece.count] {
		j := (i+1)%piece.count
		if away[i] >= 0 { over.corners[over.count] = p; over.count += 1 }
		if away[i] <= 0 { under.corners[under.count] = p; under.count += 1 }
		if away[i] > 0 && away[j] < 0 || away[i] < 0 && away[j] > 0 {
			t, q := away[i]/(away[i]-away[j]), piece.corners[j]
			cut := Corner{p.at+(q.at-p.at)*t, p.cover+(q.cover-p.cover)*t, p.uv+(q.uv-p.uv)*t}
			over.corners[over.count], under.corners[under.count] = cut, cut
			over.count += 1
			under.count += 1
		}
	}
}

// An edge that fades while its color does is not even across a triangle. Cut into this
// many along the gradient, it is close. What is solid is cut in the same places, or
// pixels could fall between the two.
@(private="file")
DRAWING_SHADE_PIECES :: 8

// drawing_shade cuts a piece at the stops, so that color changes evenly in each.
@(private="file")
drawing_shade :: proc(b: ^Drawing_Builder, piece: ^Piece, first: int) {
	for level in first..<b.shade_count {
		s := &b.shades[level]
		along: [PIECE_CORNERS]f32 = ---
		low, high := max(f32), min(f32)
		for c, i in piece.corners[:piece.count] {
			along[i] = drawing_shade_at(s, c.at)
			low, high = min(low, along[i]), max(high, along[i])
		}
		cuts := s.count-1
		if b.smooth { cuts *= (DRAWING_SHADE_PIECES+cuts-1)/cuts }
		for stop in 0..=cuts {
			limit := f32(stop)/f32(cuts)
			if limit <= low+s.margin || limit >= high-s.margin { continue }
			for i in 0..<piece.count { along[i] -= limit }
			over, under: Piece = ---, ---
			drawing_split(piece, &along, &over, &under)
			if under.count >= 3 { drawing_shade(b, &under, level+1) }
			piece^ = over
			if piece.count < 3 { return }
			for c, i in piece.corners[:piece.count] { along[i] = drawing_shade_at(s, c.at) }
		}
	}
	drawing_fan(b, piece.corners[:piece.count])
}

@(private="file")
drawing_shade_at :: proc(s: ^Drawing_Shade, p: [2]f32) -> f32 {
	return (p.x-s.from.x)*s.way.x+(p.y-s.from.y)*s.way.y
}

@(private="file")
drawing_fan :: proc(b: ^Drawing_Builder, corners: []Corner) {
	count := (len(corners)-2)*3
	b.wanted += count
	if b.drawing.dropped > 0 || b.first+b.wanted > GPU_SURFACE_DRAWING_MAX_VERTICES { return }
	from := drawing_vertex(b, corners[0])
	last := drawing_vertex(b, corners[1])
	for c in corners[2:] {
		next := drawing_vertex(b, c)
		append(&b.drawing.vertices, from, last, next)
		last = next
	}
}

@(private="file")
drawing_vertex :: proc(b: ^Drawing_Builder, c: Corner) -> GPU_Surface_Drawing_Vertex {
	color := b.color
	for &s in b.shades[:b.shade_count] {
		at := clamp(drawing_shade_at(&s, c.at), 0, 1)*f32(s.count-1)
		stop := min(int(at), s.count-2)
		shade := color_mix(s.stops[stop], s.stops[stop+1], at-f32(stop))
		color = {color.r*shade.r, color.g*shade.g, color.b*shade.b, color.a*shade.a}
	}
	color.a *= c.cover
	return {c.at/b.scale, c.uv, color}
}

@(private="file")
drawing_emit_box :: proc(b: ^Drawing_Builder, low, high: [2]f32, cover: f32 = 1) {
	drawing_emit(b, corner(low, cover), corner({high.x, low.y}, cover), corner(high, cover), corner({low.x, high.y}, cover))
}

// ---- Rectangles

// Edges are put on whole pixels one by one, so rectangles that share an edge still
// do and nothing shows between them. None is thinner than a pixel.
@(private="file")
drawing_build_rectangle :: proc(b: ^Drawing_Builder, a, z: [2]f32) {
	low, high: [2]f32
	for axis in 0..<2 {
		from, to := min(a[axis], z[axis]), max(a[axis], z[axis])
		if to <= from { return }
		low[axis], high[axis] = snap(from), drawing_snap_far(b, to, axis)
		if high[axis] <= low[axis] {
			low[axis] = math.floor((from+to)/2)
			high[axis] = low[axis]+1
		}
	}
	drawing_begin(b)
	drawing_emit_box(b, low, high)
	drawing_end(b)
}

// ---- Circles

// A curve is as many straight pieces as keep it within a tenth of a pixel.
@(private="file")
drawing_curve_pieces :: proc(radius: f32) -> int {
	return clamp(int(math.ceil(7.03*math.sqrt(max(radius, 0))/4))*4, 12, 1024)
}

// A polygon inside a circle is smaller than it. This much further out it has the
// same area.
@(private="file")
drawing_curve_growth :: proc(pieces: int) -> f32 {
	return math.sqrt(math.TAU/(f32(pieces)*math.sin(math.TAU/f32(pieces))))
}

@(private="file")
drawing_build_circle :: proc(b: ^Drawing_Builder, center: [2]f32, radius: f32) {
	drawing_begin(b)
	defer drawing_end(b)
	if radius <= GPU_SURFACE_MASK_MOST { drawing_emit_dot(b, center, radius); return }
	pieces := drawing_curve_pieces(radius)
	// The edge of a disc curves away from the pixels it crosses. Moved in by this
	// much, what it fades to has the area of the disc.
	edge := math.sqrt(radius*radius-1.0/12)
	near, far := (edge-0.5)*drawing_curve_growth(pieces), (edge+0.5)*drawing_curve_growth(pieces)
	from := [2]f32{1, 0}
	for i in 1..=pieces {
		angle := f32(i%pieces)*(math.TAU/f32(pieces))
		to := [2]f32{math.cos(angle), math.sin(angle)}
		drawing_emit(b, corner(center), corner(center+from*near), corner(center+to*near))
		drawing_emit(b, corner(center+from*near), corner(center+from*far, 0), corner(center+to*far, 0), corner(center+to*near))
		from = to
	}
}

@(private="file")
drawing_emit_dot :: proc(b: ^Drawing_Builder, center: [2]f32, radius: f32) {
	size, cover := radius, f32(1)
	dot := 0
	if radius < GPU_SURFACE_MASK_LEAST {
		size = GPU_SURFACE_MASK_LEAST
		cover = (radius/size)*(radius/size)
	} else {
		dot = clamp(int(math.ln(radius/GPU_SURFACE_MASK_LEAST)/math.ln(f32(GPU_SURFACE_MASK_GROWTH))+0.5), 0, GPU_SURFACE_MASK_DOTS-1)
	}
	drawn := GPU_Surface_Mask_Dot_Radius(dot)
	half := (drawn+GPU_SURFACE_MASK_REACH)*size/drawn
	column, row := GPU_Surface_Mask_Dot_Cell(dot)
	// A border of one texel stays clear of the cells beside it.
	low := [2]f32{f32(column), f32(row)}*GPU_SURFACE_MASK_CELL+1
	high := low+(GPU_SURFACE_MASK_CELL-2)
	low, high = low/GPU_SURFACE_MASK_SIZE, high/GPU_SURFACE_MASK_SIZE
	drawing_emit(b,
		Corner{center+{-half, -half}, cover, low}, Corner{center+{half, -half}, cover, {high.x, low.y}},
		Corner{center+{half, half}, cover, high}, Corner{center+{-half, half}, cover, {low.x, high.y}})
}

// drawing_build_ring is a stroke around a center. All of the way round it is a ring.
@(private="file")
drawing_build_ring :: proc(b: ^Drawing_Builder, center: [2]f32, radius, thickness, start, sweep: f32) {
	whole := abs(sweep) >= math.TAU-1e-4
	if whole && radius <= thickness/2 { drawing_build_circle(b, center, radius+thickness/2); return }
	pieces := drawing_curve_pieces(radius+thickness/2+0.5)
	reach := radius*drawing_curve_growth(pieces)
	if !whole { pieces = max(1, int(math.ceil(f32(pieces)*abs(sweep)/math.TAU))) }
	outline := &b.recorder.outline
	clear(outline)
	for i in 0..=pieces {
		angle := start+sweep*f32(i)/f32(pieces)
		append(outline, center+{math.cos(angle), math.sin(angle)}*reach)
	}
	if whole { outline[pieces] = outline[0] }
	drawing_build_stroke(b, thickness, false)
}

// drawing_build_glow is rings around a center, each corner with the light there.
// The light falls off quickly at first and reaches nothing without an edge.
@(private="file")
drawing_build_glow :: proc(b: ^Drawing_Builder, center: [2]f32, radius: f32) {
	SEGMENTS :: 32
	RINGS :: 5
	light :: proc(ring: int) -> f32 {
		t := 1-f32(ring)/RINGS
		return t*t*(3-2*t)
	}
	at :: proc(center: [2]f32, radius: f32, segment: int) -> [2]f32 {
		angle := f32(segment%SEGMENTS)*(math.TAU/SEGMENTS)
		return center+{math.cos(angle), math.sin(angle)}*radius
	}
	drawing_begin(b)
	for ring in 0..<RINGS {
		near, far := radius*f32(ring)/RINGS, radius*f32(ring+1)/RINGS
		inside, outside := light(ring), light(ring+1)
		for segment in 0..<SEGMENTS {
			c, d := corner(at(center, far, segment), outside), corner(at(center, far, segment+1), outside)
			if ring == 0 { drawing_emit(b, corner(center, inside), c, d); continue }
			drawing_emit(b, corner(at(center, near, segment), inside), c, d, corner(at(center, near, segment+1), inside))
		}
	}
	drawing_end(b)
}

// ---- Strokes

// A stroke is a ribbon of three lanes side by side: a solid one, and one on each side
// that fades over the pixel its edge runs through. A stroke thinner than that is as
// faint as it is thin.
@(private="file")
Stroke :: struct {
	path:   [][2]f32,
	closed: bool,
	half:   f32, // of the thickness
	cover:  f32,
}

// Rib is where the lanes begin or end: four places across the stroke.
@(private="file")
Rib :: struct {
	at:    [4][2]f32,
	cover: f32, // of the solid lane
	solid: bool,
}

// drawing_fringe is how far an edge fades: as far as the rows of pixels it crosses are
// apart. Then what every row adds up to is the thickness, whatever the angle and
// wherever the stroke runs between them.
@(private="file")
drawing_fringe :: proc(along: [2]f32) -> f32 {
	return max(abs(along.x), abs(along.y))
}

@(private="file")
drawing_lanes :: proc(s: ^Stroke, fringe: f32) -> (away: [4]f32, rib: Rib) {
	solid, faint := abs(s.half-fringe/2), s.half+fringe/2
	rib.cover, rib.solid = s.cover*min(1, 2*s.half/fringe), solid > 0.002
	if !rib.solid { solid = 0 } // The faint lanes meet, and leave no hairline between them.
	return {-faint, -solid, solid, faint}, rib
}

// drawing_build_stroke draws one connected stroke through recorder.outline. Corners
// are square up to a right angle and round where they are sharper, so a spike stays
// as high as it is. rules puts a path that only runs along the axes on whole pixels.
@(private="file")
drawing_build_stroke :: proc(b: ^Drawing_Builder, thickness: f32, rules: bool) {
	outline := b.recorder.outline[:]
	thickness, cover := thickness, f32(1)
	if rules && drawing_runs_along_axes(outline) {
		cover = min(1, thickness)
		thickness = max(1, snap(thickness))
		if len(outline) == 2 { drawing_build_rule(b, outline[0], outline[1], thickness, cover); return }
		drawing_snap_path(outline, thickness)
	}
	path := &b.recorder.path
	clear(path)
	for p, i in outline {
		if n := len(path); n > 0 && len(outline) > 2 {
			d := p-path[n-1]
			if d.x*d.x+d.y*d.y < 0.01 { // points in one place have no direction
				if i == len(outline)-1 && n > 1 { path[n-1] = p }
				continue
			}
		}
		append(path, p)
	}
	s := Stroke{}
	if n := len(path); n > 3 {
		d := path[n-1]-path[0]
		if d.x*d.x+d.y*d.y < 0.01 { s.closed = true; pop(path) }
	}
	n := len(path)
	if n < 2 || path[0] == path[n-1] && n == 2 { return }
	s.path = path[:]
	s.half, s.cover = thickness/2, cover
	drawing_begin(b)
	defer drawing_end(b)
	if s.closed {
		_, from := drawing_joint(b, &s, 0, false)
		for i in 0..<n {
			to, next := drawing_joint(b, &s, (i+1)%n, true)
			drawing_emit_ribbon(b, from, to)
			from = next
		}
		return
	}
	along := s.path[1]-s.path[0]
	length := math.sqrt(along.x*along.x+along.y*along.y)
	along /= length
	fade := drawing_fringe(along)/2 // on each side of an end
	inset := min(fade, length/2)
	if n == 2 {
		// Along its way a short line is what a thin one is across.
		inset = length/2-abs(length/2-fade)
		s.cover *= min(1, length/(2*fade))
	}
	from := drawing_rib(&s, s.path[0]+along*inset, along)
	drawing_emit_end(b, from, -along*(inset+fade))
	for i in 1..<n-1 {
		to, next := drawing_joint(b, &s, i, true)
		drawing_emit_ribbon(b, from, to)
		from = next
	}
	along = s.path[n-1]-s.path[n-2]
	length = math.sqrt(along.x*along.x+along.y*along.y)
	along /= length
	if n > 2 { fade = drawing_fringe(along)/2; inset = min(fade, length/2) }
	to := drawing_rib(&s, s.path[n-1]-along*inset, along)
	drawing_emit_ribbon(b, from, to)
	drawing_emit_end(b, to, along*(inset+fade))
}

@(private="file")
drawing_runs_along_axes :: proc(points: [][2]f32) -> bool {
	for p, i in points[1:] {
		d := p-points[i]
		if abs(d.x) > 0.001 && abs(d.y) > 0.001 { return false }
	}
	return true
}

// drawing_build_rule draws a level or upright line: as thick as every other of its
// thickness, and as sharp.
@(private="file")
drawing_build_rule :: proc(b: ^Drawing_Builder, a, z: [2]f32, thickness, cover: f32) {
	way := z-a
	axis := 0 if abs(way.x) >= abs(way.y) else 1
	if abs(way[axis]) <= 0.001 { return }
	low, high: [2]f32
	low[axis], high[axis] = snap(min(a[axis], z[axis])), drawing_snap_far(b, max(a[axis], z[axis]), axis)
	if high[axis] <= low[axis] {
		low[axis] = math.floor((a[axis]+z[axis])/2)
		high[axis] = low[axis]+1
	}
	low[1-axis] = snap(a[1-axis]-thickness/2)
	high[1-axis] = low[1-axis]+thickness
	drawing_begin(b)
	drawing_emit_box(b, low, high, cover)
	drawing_end(b)
}

// drawing_snap_path moves the corners of a path along the axes so that its edges
// lie on whole pixels, and its ends too.
@(private="file")
drawing_snap_path :: proc(points: [][2]f32, thickness: f32) {
	n := len(points)
	first, last := points[1]-points[0], points[n-1]-points[n-2]
	closed := points[0] == points[n-1]
	start, end := points[0], points[n-1]
	for &p in points { p = {snap(p.x-thickness/2)+thickness/2, snap(p.y-thickness/2)+thickness/2} }
	if closed { return }
	axis := 0 if abs(first.x) >= abs(first.y) else 1
	points[0][axis] = snap(start[axis])
	axis = 0 if abs(last.x) >= abs(last.y) else 1
	points[n-1][axis] = snap(end[axis])
}

@(private="file")
drawing_rib :: proc(s: ^Stroke, at, along: [2]f32) -> (rib: Rib) {
	away: [4]f32
	away, rib = drawing_lanes(s, drawing_fringe(along))
	for a, i in away { rib.at[i] = at+[2]f32{-along.y, along.x}*a }
	return
}

@(private="file")
drawing_emit_ribbon :: proc(b: ^Drawing_Builder, from, to: Rib) {
	p, q := from.at, to.at
	drawing_emit(b, corner(p[0], 0), corner(q[0], 0), corner(q[1], to.cover), corner(p[1], from.cover))
	if from.solid || to.solid { drawing_emit(b, corner(p[1], from.cover), corner(q[1], to.cover), corner(q[2], to.cover), corner(p[2], from.cover)) }
	drawing_emit(b, corner(p[2], from.cover), corner(q[2], to.cover), corner(q[3], 0), corner(p[3], 0))
}

// drawing_emit_end fades the last pixel of an open stroke.
@(private="file")
drawing_emit_end :: proc(b: ^Drawing_Builder, rib: Rib, out: [2]f32) {
	p, full := rib.at, rib.cover
	if rib.solid { drawing_emit(b, corner(p[1], full), corner(p[2], full), corner(p[2]+out, 0), corner(p[1]+out, 0)) }
	drawing_emit(b, corner(p[1], full), corner(p[1]+out, 0), corner(p[0], 0))
	drawing_emit(b, corner(p[2], full), corner(p[2]+out, 0), corner(p[3], 0))
}

// drawing_joint is where a stroke turns: the rib its last piece ends on, and the one
// its next piece starts from. Between them, outside of a sharp turn, is a fan.
@(private="file")
drawing_joint :: proc(b: ^Drawing_Builder, s: ^Stroke, index: int, fill: bool) -> (to, from: Rib) {
	n := len(s.path)
	leg :: proc(s: ^Stroke, index: int) -> (along: [2]f32, length: f32) {
		n := len(s.path)
		along = s.path[(index+1)%n]-s.path[index%n]
		length = math.sqrt(along.x*along.x+along.y*along.y)
		return along/length, length
	}
	turn :: proc(p, q: [2]f32) -> f32 { return p.x*q.y-p.y*q.x }
	at := s.path[index]
	d0, l0 := leg(s, index+n-1)
	d1, l1 := leg(s, index)
	n0, n1 := [2]f32{-d0.y, d0.x}, [2]f32{-d1.y, d1.x}
	straight := clamp(d0.x*d1.x+d0.y*d1.y, -1, 1)
	side := f32(1) if turn(d0, d1) >= 0 else -1 // the inside of the turn
	// The lanes of both pieces meet on the line that halves the turn.
	middle: [2]f32
	if straight >= 0 { middle = n0+n1 } else { middle = (d1-d0)*side }
	middle /= math.sqrt(middle.x*middle.x+middle.y*middle.y)
	half_cos, half_sin := math.sqrt((1+straight)/2), math.sqrt((1-straight)/2)
	round := straight < -0.01
	// On the inside they cannot meet further back than the pieces are long. Two turns
	// the same way share the piece between them.
	if s.closed || index > 1 {
		if before, _ := leg(s, index+n-2); turn(before, d0)*side > 0 { l0 /= 2 }
	}
	if s.closed || index < n-2 {
		if after, _ := leg(s, index+1); turn(d1, after)*side > 0 { l1 /= 2 }
	}
	aways: [4]f32
	aways, to = drawing_lanes(s, (drawing_fringe(d0)+drawing_fringe(d1))/2)
	from = to
	for away, i in aways {
		if away*side > 0 || !round {
			reach := abs(away)/max(half_cos, 1e-4)
			if away*side > 0 && half_sin > 1e-4 { reach = min(reach, min(l0, l1)/half_sin) }
			to.at[i] = at+middle*(reach if away > 0 else -reach)
			from.at[i] = to.at[i]
		} else {
			to.at[i], from.at[i] = at+n0*away, at+n1*away
		}
	}
	if !round || !fill { return }
	inner := to.at[2 if side > 0 else 1] // corner of the solid lane
	near, far, full := aways[2], aways[3], to.cover
	angle := math.acos(straight)
	steps := max(1, int(math.ceil(angle/(2*math.acos(clamp(1-0.1/far, -1, 1))))))
	last := n0*-side
	for i in 1..=steps {
		a := angle*side*f32(i)/f32(steps)
		c, d := math.cos(a), math.sin(a)
		next := [2]f32{-n0.x*side*c+n0.y*side*d, -n0.x*side*d-n0.y*side*c}
		// To the last bit, or a pixel could fall between the fan and the next piece.
		if i == steps { next = n1*-side }
		if to.solid {
			drawing_emit(b, corner(inner, full), corner(at+last*near, full), corner(at+next*near, full))
			drawing_emit(b, corner(at+last*near, full), corner(at+last*far, 0), corner(at+next*far, 0), corner(at+next*near, full))
		} else {
			drawing_emit(b, corner(at, full), corner(at+last*far, 0), corner(at+next*far, 0))
		}
		last = next
	}
	return
}

// ---- Waveforms

// One canvas can hold this many columns and still have room for more.
GPU_SURFACE_DRAWING_WAVEFORM_COLUMNS :: 8192

@(private="file")
drawing_build_waveform :: proc(b: ^Drawing_Builder, peaks: [][2]i16, c: GPU_Surface_Drawing_Command, a, z: [2]f32) {
	total := len(peaks)
	// In 64 bits, or the range would change its size a little as it moves.
	start := clamp(f64(c.range_start), 0, 1)
	end := clamp(f64(c.range_start)+f64(c.range_span), start, 1)
	from, span := start*f64(total), (end-start)*f64(total)
	first := min(total-1, int(from))
	last := clamp(int(math.ceil(from+span)), first+1, total)
	thickness := max(1, snap(c.size*b.scale))
	w := Wave{
		peaks=peaks, first=first, last=last, from=from, span=span, thickness=thickness,
		left=int(snap(min(a.x, z.x))), right=int(snap(max(a.x, z.x))), backward=z.x < a.x,
		half=(z.y-a.y)/2,
	}
	if w.right <= w.left { w.right = w.left+1 }
	if c.style == .Bars {
		w.middle = snap(a.y+z.y)/2
		drawing_build_bars(b, &w)
		return
	}
	// Silence is a line along the middle, so the middle is where such a line is sharp.
	w.middle = snap((a.y+z.y)/2-thickness/2)+thickness/2
	if last-first < w.right-w.left && drawing_waveform_is_samples(peaks[first:last]) {
		drawing_build_samples(b, &w, c.size*b.scale, a, z)
		return
	}
	drawing_build_envelope(b, &w)
}

@(private="file")
Wave :: struct {
	peaks:        [][2]i16,
	first, last:  int, // of the peaks in range
	from, span:   f64, // the range itself, in peaks
	left, right:  int, // physical pixels
	backward:     bool,
	middle, half: f32,
	thickness:    f32,
}

@(private="file")
wave_level :: proc(w: ^Wave, value: i16) -> f32 { return w.middle-max(f32(value)/32767, -1)*w.half }

// A pair with two different ends stands for many samples. What happened between
// its neighbours is not known, so only pairs without any are joined by a line.
@(private="file")
drawing_waveform_is_samples :: proc(peaks: [][2]i16) -> bool {
	for peak in peaks { if peak[0] != peak[1] { return false } }
	return true
}

// Every pair is one sample, so what lies between two is a line. The samples just
// outside the range keep it going to the edges.
@(private="file")
drawing_build_samples :: proc(b: ^Drawing_Builder, w: ^Wave, thickness: f32, a, z: [2]f32) {
	if w.span <= 0 { return }
	drawing_clip_to(b, {a.x, min(a.y, z.y)-thickness-1}, {z.x, max(a.y, z.y)+thickness+1})
	b.clipped = true
	outline := &b.recorder.outline
	clear(outline)
	width := f64(z.x-a.x)
	place := [2]f64{f64(a.x)-(w.from-0.5)/w.span*width, width/w.span}
	low, high := max(0, w.first-1), min(len(w.peaks)-1, w.last)
	if len(w.peaks) == 1 {
		y := wave_level(w, w.peaks[0][0])
		append(outline, [2]f32{a.x, y}, [2]f32{z.x, y})
	} else {
		for i in low..=high { append(outline, [2]f32{f32(place[0]+f64(i)*place[1]), wave_level(w, w.peaks[i][0])}) }
	}
	drawing_build_stroke(b, thickness, true)
}

@(private="file")
wave_reach :: proc(peaks: [][2]i16) -> (low, high: i16) {
	low, high = max(i16), min(i16)
	for peak in peaks {
		low = min(low, peak[0], peak[1])
		high = max(high, peak[0], peak[1])
	}
	return
}

// Bars and the gaps between them are whole pixels and all alike, with what is left
// over on both sides. Where there are fewer peaks than would fit, each has its bar if
// that nearly fills the width, and otherwise bars are further apart. Silence has no
// bar, which tells it from a quiet sound.
@(private="file")
drawing_build_bars :: proc(b: ^Drawing_Builder, w: ^Wave) {
	width, thick := w.right-w.left, int(w.thickness)
	gap := max(1, (thick+1)/2)
	count := w.last-w.first
	pitch := max(thick+gap, (width-thick)/max(1, count-1))
	bars := clamp((width+pitch-thick)/pitch, 1, count)
	if width-bars*pitch+pitch-thick >= 2*pitch {
		pitch += 1
		bars = clamp((width+pitch-thick)/pitch, 1, count)
	}
	left := w.left+max(0, width-bars*pitch+pitch-thick)/2
	for bar in 0..<bars {
		at := bars-1-bar if w.backward else bar
		low := clamp(int(w.from+w.span*f64(at)/f64(bars)), w.first, w.last-1)
		high := w.last if at == bars-1 else clamp(int(w.from+w.span*f64(at+1)/f64(bars)), low+1, w.last)
		quiet, loud := wave_reach(w.peaks[low:high])
		if quiet == 0 && loud == 0 { continue }
		x := left+bar*pitch
		top, bottom := snap(wave_level(w, loud)), snap(wave_level(w, quiet))
		if top > bottom { top, bottom = bottom, top }
		if bottom-top < 1 { top = snap(w.middle-0.5); bottom = top+1 }
		drawing_begin(b)
		drawing_emit_box(b, {f32(x), top}, {f32(x+thick), bottom})
		drawing_end(b)
	}
}

@(private="file")
drawing_build_envelope :: proc(b: ^Drawing_Builder, w: ^Wave) {
	// A column for every pixel, or for every few where there are too many.
	step := (w.right-w.left+GPU_SURFACE_DRAWING_WAVEFORM_COLUMNS-1)/GPU_SURFACE_DRAWING_WAVEFORM_COLUMNS
	columns := (w.right-w.left+step-1)/step
	per := w.span*f64(step)/f64(w.right-w.left)
	// Columns divide the sound in the same places wherever the range starts. A view
	// that moves then moves the picture, and no peak changes its column on the way.
	base := math.round(w.from/per) if per > 0 else 0
	reach := &b.recorder.path // the top and bottom of each column
	clear(reach)
	total := len(w.peaks)
	before_low, before_high := max(i16), min(i16)
	for column in 0..<columns {
		low := clamp(int((base+f64(column))*per+1e-6), 0, total-1)
		high := clamp(int((base+f64(column+1))*per+1e-6), low+1, total)
		if column == 0 { low = min(low, w.first) }
		if column == columns-1 { high = max(high, w.last) }
		quiet, loud := wave_reach(w.peaks[low:high])
		// A steep signal can leave one column where the next has not begun. The sound
		// passed through what is between them.
		reach_low, reach_high := quiet, loud
		if column > 0 { reach_low, reach_high = min(quiet, before_high), max(loud, before_low) }
		before_low, before_high = quiet, loud
		top, bottom := wave_level(w, reach_high), wave_level(w, reach_low)
		append(reach, [2]f32{min(top, bottom), max(top, bottom)})
	}
	slope :: proc(reach: [][2]f32, column, end: int) -> f32 {
		// Only as steep as it is on both sides. A peak or a sudden start has none, so
		// it is exactly as high as it is loud.
		if column == 0 || column == len(reach)-1 { return 0 }
		before, after := reach[column][end]-reach[column-1][end], reach[column+1][end]-reach[column][end]
		if before*after <= 0 { return 0 }
		return before if abs(before) < abs(after) else after
	}
	flat_from, flat := 0, [2]f32{}
	pending := false
	flush :: proc(b: ^Drawing_Builder, w: ^Wave, step, from, to: int, flat: [2]f32) {
		drawing_emit_column(b, w, step, from, to, flat, 0.5, 0.5)
	}
	for column in 0..<columns {
		up, down := slope(reach[:], column, 0), slope(reach[:], column, 1)
		ends := reach[column]
		// A line that rises is as thick across as one that does not.
		least := w.thickness
		if up*down > 0 { s := min(abs(up), abs(down)); least *= math.sqrt(1+s*s) }
		if short := least-(ends[1]-ends[0]); short > 0 { ends += {-short/2, short/2} }
		if up == 0 && down == 0 {
			if pending && flat == ends { continue }
			if pending { flush(b, w, step, flat_from, column, flat) }
			flat_from, flat, pending = column, ends, true
			continue
		}
		if pending { flush(b, w, step, flat_from, column, flat); pending = false }
		drawing_emit_column(b, w, step, column, column+1, ends, math.sqrt(1+up*up)/2, math.sqrt(1+down*down)/2)
	}
	if pending { flush(b, w, step, flat_from, columns, flat) }
}

// drawing_emit_column fills columns from top to bottom. above and below are half of
// how far each end fades: a pixel, or more where the edge crosses it at a slope.
@(private="file")
drawing_emit_column :: proc(b: ^Drawing_Builder, w: ^Wave, step, from, to: int, ends: [2]f32, above, below: f32) {
	left, right := w.left+from*step, min(w.left+to*step, w.right)
	if w.backward { left, right = w.left+w.right-right, w.left+w.right-left }
	x := [2]f32{f32(left), f32(right)}
	levels := [4]f32{ends[0]-above, ends[0]+above, ends[1]-below, ends[1]+below}
	full := f32(1)
	if tall := ends[1]-ends[0]; tall < above+below {
		fade, middle := (above+below)/2, (ends[0]+ends[1])/2
		full = min(1, tall/(2*fade))
		levels = {middle-tall/2-fade, middle-abs(tall/2-fade), middle+abs(tall/2-fade), middle+tall/2+fade}
	}
	// Too thin to draw: the edges meet, or a pixel could fall between them.
	if levels[2]-levels[1] < 0.002 { levels[1] = (levels[1]+levels[2])/2; levels[2] = levels[1] }
	cover := [4]f32{0, full, full, 0}
	drawing_begin(b)
	for i in 0..<3 {
		if levels[i+1] <= levels[i] { continue }
		drawing_emit(b, corner({x[0], levels[i]}, cover[i]), corner({x[1], levels[i]}, cover[i]),
			corner({x[1], levels[i+1]}, cover[i+1]), corner({x[0], levels[i+1]}, cover[i+1]))
	}
	drawing_end(b)
}
