// Package canvas_quality measures how faithfully a canvas is drawn. It describes
// shapes through ui.canvas, rasterizes the vertices a GPU would get by the GPU's
// own rules, and compares every pixel with the area of it that the shape covers.
package canvas_quality

import "base:intrinsics"
import "core:math"
import alicorn "alicorn:runtime"
import cpu "alicorn:renderer/cpu"
import "alicorn:testui"
import ui "alicorn:ui"

Point :: ui.Canvas_Point
Kind :: enum { Stroke, Disc, Ring, Arc, Rectangle, Glow }

// A shape in logical units from the corner of the canvas.
Shape :: struct {
	kind:      Kind,
	points:    []Point, // a stroke's, a center, or two corners
	size:      f32,     // thickness, or radius of a disc or glow
	radius:    f32,     // of a ring or arc
	start, sweep: f32,
	color:     ui.Color,
	fade:      []ui.Color, // along a stroke, from its first point to its last
}

Wave :: struct {
	peaks: [][2]i16,
	start, span: f32,
	bounds: ui.Rect,
	style: ui.Canvas_Waveform_Style,
	thickness: f32,
}

Scene :: struct {
	size:   Point,
	shapes: []Shape,
	waves:  []Wave,
	origin: Point, // of the canvas in the window
	clip:   ui.Rect, // or none
}

WHITE :: ui.Color{1, 1, 1, 1}

describe :: proc(s: ^Scene, c: ^ui.Canvas) {
	ui.canvas_transform_push(c, {0, 0}, {1/s.size.x, 1/s.size.y})
	if s.clip != {} { ui.canvas_clip_push(c, s.clip) }
	for w in s.waves {
		ui.canvas_transform_push(c, {w.bounds.x, w.bounds.y}, {w.bounds.w, w.bounds.h})
		ui.canvas_waveform(c, w.peaks, w.start, w.span, WHITE, w.thickness, w.style)
		ui.canvas_transform_pop(c)
	}
	for shape in s.shapes {
		p := shape.points
		if len(shape.fade) > 0 { ui.canvas_gradient_push(c, p[0], p[len(p)-1], shape.fade) }
		switch shape.kind {
		case .Stroke:
			if len(p) == 2 { ui.line(c, p[0], p[1], shape.color, shape.size) } else { ui.polyline(c, p, shape.color, shape.size) }
		case .Disc: ui.circle(c, p[0], shape.size, shape.color)
		case .Ring: ui.ring(c, p[0], shape.radius, shape.color, shape.size)
		case .Arc:  ui.arc(c, p[0], shape.radius, shape.start, shape.sweep, shape.color, shape.size)
		case .Rectangle: ui.rectangle(c, {p[0].x, p[0].y, p[1].x-p[0].x, p[1].y-p[0].y}, shape.color)
		case .Glow: ui.glow(c, p[0], shape.size, shape.color)
		}
		if len(shape.fade) > 0 { ui.canvas_gradient_pop(c) }
	}
	if s.clip != {} { ui.canvas_clip_pop(c) }
	ui.canvas_transform_pop(c)
}

render :: proc(s: ^Scene, ctx: ^ui.UI) {
	if ui.column(ctx, padding=0, gap=0) {
		c := ui.canvas(ctx, "scene", width=s.size.x, height=s.size.y)
		if s.origin != {} { _ = alicorn.position_child(ctx, c.node, alicorn.positioned(s.origin.x, s.origin.y)) }
		if c.open { describe(s, &c) }
	}
}

// Image is linear light, with the alpha that reached each pixel in w.
Image :: struct { width, height: int, pixels: [][4]f32 }

pixel :: proc(img: Image, x, y: int) -> [4]f32 {
	if x < 0 || y < 0 || x >= img.width || y >= img.height { return {} }
	return img.pixels[y*img.width+x]
}

blend :: proc(under: ^[4]f32, over: [4]f32) {
	a := over.a
	under^ = {over.r*a+under.r*(1-a), over.g*a+under.g*(1-a), over.b*a+under.b*(1-a), a+under.a*(1-a)}
}

// draw returns what the canvas looks like and how many vertices that took.
draw :: proc(s: ^Scene, scale: f32, allocator := context.temp_allocator) -> (img: Image, vertices: int) {
	h, status := testui.open(s, alicorn.Program(Scene){render=render}, width=int(math.ceil(s.size.x+s.origin.x)), height=int(math.ceil(s.size.y+s.origin.y)), scale=scale)
	defer testui.close(&h)
	if status != .Ok { return }
	return draw_opened(&h, s, scale, allocator)
}

draw_opened :: proc(h: ^testui.Test_Handle(Scene), s: ^Scene, scale: f32, allocator := context.temp_allocator) -> (img: Image, count: int) {
	img.width, img.height = int(math.ceil((s.size.x+s.origin.x)*scale-0.001)), int(math.ceil((s.size.y+s.origin.y)*scale-0.001))
	img.pixels = make([][4]f32, img.width*img.height, allocator)
	mask := make([]u8, cpu.GPU_SURFACE_MASK_BYTES)
	defer delete(mask)
	_ = cpu.GPU_Surface_Mask_RGBA8(mask)
	display, _ := alicorn.paint_display_list(h.runtime)
	for command in display.commands {
		if !alicorn.paint_command_is_geometry(command) { continue }
		payload, _ := alicorn.gpu_surface_payload_resolve(h.runtime, command.payload.(alicorn.Geometry_Paint).geometry)
		vertices := make([dynamic]cpu.Vertex)
		defer delete(vertices)
		if !cpu.GPU_Surface_Append_Payload(&vertices, command, payload, scale, scale) { continue }
		count += len(vertices)
		rasterize(img, mask, vertices[:])
	}
	return
}

// rasterize follows Direct3D: positions on 1/256 pixel, one sample in the middle
// of a pixel, and shared edges that belong to one triangle.
rasterize :: proc(img: Image, mask: []u8, vertices: []cpu.Vertex) {
	for i := 0; i+2 < len(vertices); i += 3 {
		v := [3]cpu.Vertex{vertices[i], vertices[i+1], vertices[i+2]}
		p: [3][2]i64
		for corner, j in v { p[j] = {i64(math.round(f64(corner.position.x)*256)), i64(math.round(f64(corner.position.y)*256))} }
		area := (p[1].x-p[0].x)*(p[2].y-p[0].y)-(p[2].x-p[0].x)*(p[1].y-p[0].y)
		if area == 0 { continue }
		if area < 0 { p[1], p[2] = p[2], p[1]; v[1], v[2] = v[2], v[1]; area = -area }
		x0 := max(0, int(min(p[0].x, p[1].x, p[2].x)/256)-1)
		x1 := min(img.width-1, int(max(p[0].x, p[1].x, p[2].x)/256)+1)
		y0 := max(0, int(min(p[0].y, p[1].y, p[2].y)/256)-1)
		y1 := min(img.height-1, int(max(p[0].y, p[1].y, p[2].y)/256)+1)
		for y in y0..=y1 {
			for x in x0..=x1 {
				at := [2]i64{i64(x)*256+128, i64(y)*256+128}
				weight: [3]f64
				inside := true
				for j in 0..<3 {
					a, b := p[(j+1)%3], p[(j+2)%3]
					side := (b.x-a.x)*(at.y-a.y)-(b.y-a.y)*(at.x-a.x)
					owned := b.y < a.y || (b.y == a.y && b.x > a.x)
					if side < 0 || (side == 0 && !owned) { inside = false; break }
					weight[j] = f64(side)/f64(area)
				}
				if !inside { continue }
				color: [4]f32
				uv: [2]f32
				for j in 0..<3 {
					color += v[j].color*f32(weight[j])
					uv += v[j].uv*f32(weight[j])
				}
				color.a *= mask_sample(mask, uv)
				blend(&img.pixels[y*img.width+x], color)
			}
		}
	}
}

mask_sample :: proc(mask: []u8, uv: [2]f32) -> f32 {
	SIZE :: alicorn.GPU_SURFACE_MASK_SIZE
	at := uv*SIZE-0.5
	x, y := math.floor(at.x), math.floor(at.y)
	f := at-{x, y}
	texel :: proc(mask: []u8, x, y: int) -> f32 {
		return f32(mask[(clamp(y, 0, SIZE-1)*SIZE+clamp(x, 0, SIZE-1))*4+3])/255
	}
	i, j := int(x), int(y)
	top := texel(mask, i, j)*(1-f.x)+texel(mask, i+1, j)*f.x
	bottom := texel(mask, i, j+1)*(1-f.x)+texel(mask, i+1, j+1)*f.x
	return top*(1-f.y)+bottom*f.y
}

// reference is the same scene by brute force: 64 tests of the shape's own formula in
// each pixel, which knows nothing of triangles.
SAMPLES :: 8

reference :: proc(s: ^Scene, scale: f32, allocator := context.temp_allocator) -> (img: Image) {
	img.width, img.height = int(math.ceil((s.size.x+s.origin.x)*scale-0.001)), int(math.ceil((s.size.y+s.origin.y)*scale-0.001))
	img.pixels = make([][4]f32, img.width*img.height, allocator)
	hits := make([]u64, len(img.pixels)) // one bit for each test
	defer delete(hits)
	// A canvas starts on a whole pixel, as panels do.
	origin := Point{math.floor(s.origin.x*scale+0.5), math.floor(s.origin.y*scale+0.5)}
	for shape in s.shapes {
		points := make([]Point, len(shape.points))
		defer delete(points)
		for p, i in shape.points { points[i] = {p.x*scale+origin.x, p.y*scale+origin.y} }
		reach := (max(shape.size, shape.radius+shape.size)*1.5+1)*scale
		pieces := max(1, len(points)-1) if shape.kind == .Stroke else 1
		for piece in 0..<pieces {
			low, high := points[piece], points[piece]
			if len(points) > 1 { q := points[piece+1]; low = {min(low.x, q.x), min(low.y, q.y)}; high = {max(high.x, q.x), max(high.y, q.y)} }
			for y in max(0, int(low.y-reach))..=min(img.height-1, int(high.y+reach)) {
				for x in max(0, int(low.x-reach))..=min(img.width-1, int(high.x+reach)) {
					for i in 0..<SAMPLES*SAMPLES {
						at := Point{f32(x)+(f32(i%SAMPLES)+0.5)/SAMPLES, f32(y)+(f32(i/SAMPLES)+0.5)/SAMPLES}
						if covers(shape, points, scale, at, piece) { hits[y*img.width+x] |= u64(1)<<uint(i) }
					}
				}
			}
		}
		for &h, i in hits {
			if h == 0 { continue }
			color := shape.color
			if len(shape.fade) > 0 { color = fade_at(shape, points, {f32(i%img.width)+0.5, f32(i/img.width)+0.5}) }
			blend(&img.pixels[i], {color.r, color.g, color.b, color.a*f32(intrinsics.count_ones(h))/(SAMPLES*SAMPLES)})
			h = 0
		}
	}
	return
}

fade_at :: proc(shape: Shape, points: []Point, at: Point) -> ui.Color {
	a, b := points[0], points[len(points)-1]
	way := Point{b.x-a.x, b.y-a.y}
	t := clamp(((at.x-a.x)*way.x+(at.y-a.y)*way.y)/(way.x*way.x+way.y*way.y), 0, 1)*f32(len(shape.fade)-1)
	i := min(int(t), len(shape.fade)-2)
	p, q := shape.fade[i], shape.fade[i+1]
	f := t-f32(i)
	c := shape.color
	return {c.r*(p.r+(q.r-p.r)*f), c.g*(p.g+(q.g-p.g)*f), c.b*(p.b+(q.b-p.b)*f), c.a*(p.a+(q.a-p.a)*f)}
}

// covers is whether a shape holds a place. Of a stroke it is one piece, with the
// corner at its end.
covers :: proc(shape: Shape, points: []Point, scale: f32, at: Point, piece: int) -> bool {
	half := shape.size*scale/2
	switch shape.kind {
	case .Disc:
		return length(at, points[0]) <= shape.size*scale
	case .Ring:
		return abs(length(at, points[0])-shape.radius*scale) <= half
	case .Arc:
		if abs(length(at, points[0])-shape.radius*scale) > half { return false }
		turn := math.atan2(at.y-points[0].y, at.x-points[0].x)-shape.start
		turn -= math.floor(turn/math.TAU)*math.TAU
		return turn <= shape.sweep
	case .Rectangle:
		return at.x >= points[0].x && at.y >= points[0].y && at.x < points[1].x && at.y < points[1].y
	case .Glow:
		return false
	case .Stroke:
		closed := points[0] == points[len(points)-1]
		a, b := points[piece], points[piece+1]
		d, n := direction(a, b)
		along, across := dot(at, a, d), dot(at, a, n)
		if along >= 0 && along <= length(a, b) && abs(across) <= half { return true }
		next := piece+2
		if next == len(points) { if !closed { return false }; next = 1 }
		// The corner between this piece and the next: square up to a right angle, and
		// round where it is sharper.
		e, m := direction(b, points[next])
		if d.x*e.x+d.y*e.y < -0.01 { return length(at, b) <= half }
		return dot(at, b, d) >= 0 && dot(at, b, e) <= 0 && abs(dot(at, b, n)) <= half && abs(dot(at, b, m)) <= half
	}
	return false
}

length :: proc(a, b: Point) -> f32 { return math.sqrt((a.x-b.x)*(a.x-b.x)+(a.y-b.y)*(a.y-b.y)) }
dot :: proc(at, from, way: Point) -> f32 { return (at.x-from.x)*way.x+(at.y-from.y)*way.y }
direction :: proc(a, b: Point) -> (along, across: Point) {
	l := max(length(a, b), 1e-6)
	along = {(b.x-a.x)/l, (b.y-a.y)/l}
	return along, {-along.y, along.x}
}

// Difference between what was drawn and the reference, over the pixels that either
// touches. Total is the drawn light over the true light.
Error :: struct {
	worst, rms, total: f32,
	place: [2]int, // of the worst pixel
	wrong: int,    // pixels off by more than half
}

compare :: proc(got, want: Image) -> (e: Error) {
	count: int
	sum, drawn, true_light: f64
	for p, i in got.pixels {
		q := want.pixels[i]
		if p.a == 0 && q.a == 0 { continue }
		count += 1
		difference: f32
		for c in 0..<4 { difference = max(difference, abs(p[c]-q[c])) }
		if difference > 0.5 { e.wrong += 1 }
		if difference > e.worst { e.worst, e.place = difference, {i%got.width, i/got.width} }
		sum += f64(difference*difference)
		drawn += f64(p.a)
		true_light += f64(q.a)
	}
	e.rms = f32(math.sqrt(sum/f64(max(count, 1))))
	e.total = f32(drawn/max(true_light, 1e-9))
	return
}

light :: proc(img: Image) -> f32 {
	sum: f64
	for p in img.pixels { sum += f64(p.a) }
	return f32(sum)
}

// widths is how thick a stroke is along its way: the light across it, at every
// step of one pixel from a to b in physical pixels.
widths :: proc(img: Image, a, b: Point) -> (least, most, mean: f32) {
	d, _ := direction(a, b)
	flat := abs(d.x) >= abs(d.y)
	from, to := min(a.x, b.x), max(a.x, b.x)
	if !flat { from, to = min(a.y, b.y), max(a.y, b.y) }
	least = 1e9
	count := 0
	for i in int(from)+3..<int(to)-3 {
		sum: f32
		for j in 0..<(img.height if flat else img.width) { sum += pixel(img, i, j).a if flat else pixel(img, j, i).a }
		sum *= abs(d.x) if flat else abs(d.y)
		least, most, mean = min(least, sum), max(most, sum), mean+sum
		count += 1
	}
	mean /= f32(max(count, 1))
	return
}
