package canvas_quality

import "core:math"
import "core:testing"

one :: proc(size: Point, shapes: ..Shape) -> Scene {
	kept := make([]Shape, len(shapes), context.temp_allocator)
	copy(kept, shapes)
	return {size=size, shapes=kept}
}

// ---- Against the reference

accuracy :: proc(t: ^testing.T, scale: f32) {
	for name in Name {
		defer free_all(context.temp_allocator)
		s := make_scene(name)
		if len(s.waves) > 0 { continue }
		got, _ := draw(&s, scale)
		e := compare(got, reference(&s, scale))
		// Before edges were smooth, rms was 0.08 to 0.29 and the worst pixel of most
		// scenes was 1. Where a stroke folds back almost onto itself, one pixel at the
		// end of the shorter side can still be missed.
		missed := 1 if name == .Joins else 0
		testing.expectf(t, e.rms < 0.035 && e.wrong <= missed && abs(e.total-1) < 0.006,
			"%v at %v: %v wrong, worst %.3f at %v, rms %.3f, light %.3f", name, scale, e.wrong, e.worst, e.place, e.rms, e.total)
	}
}

@(test) test_accuracy_100 :: proc(t: ^testing.T) { accuracy(t, 1) }
@(test) test_accuracy_125 :: proc(t: ^testing.T) { accuracy(t, 1.25) }
@(test) test_accuracy_150 :: proc(t: ^testing.T) { accuracy(t, 1.5) }
@(test) test_accuracy_175 :: proc(t: ^testing.T) { accuracy(t, 1.75) }
@(test) test_accuracy_200 :: proc(t: ^testing.T) { accuracy(t, 2) }
@(test) test_accuracy_300 :: proc(t: ^testing.T) { accuracy(t, 3) }

// ---- Against arithmetic

@(test)
test_lines_are_even_at_every_angle_and_thickness :: proc(t: ^testing.T) {
	for thickness in ([?]f32{0.5, 1, 1.5, 2, 2.75}) {
		for i in 0..<45 {
			defer free_all(context.temp_allocator)
			a := (f32(i)*4+1)*math.PI/180
			from, to := Point{40-34*math.cos(a), 40-34*math.sin(a)}, Point{40+34*math.cos(a), 40+34*math.sin(a)}
			s := one({80, 80}, stroke(thickness, WHITE, from, to))
			img, _ := draw(&s, 1)
			least, most, mean := widths(img, from, to)
			testing.expectf(t, abs(mean/thickness-1) < 0.01 && least > thickness-0.05 && most < thickness+0.05,
				"%v thick at %v degrees: from %.3f to %.3f, %.3f on average", thickness, i*4+1, least, most, mean)
		}
	}
}

// A line of one pixel keeps its light through half a turn, level and upright too.
@(test)
test_a_turning_line_does_not_flicker :: proc(t: ^testing.T) {
	for thickness in ([?]f32{1, 2}) {
		for degree in 0..=180 {
			defer free_all(context.temp_allocator)
			a := f32(degree)*math.PI/180
			s := one({80, 80}, stroke(thickness, WHITE, {40-30*math.cos(a), 40-30*math.sin(a)}, {40+30*math.cos(a), 40+30*math.sin(a)}))
			img, _ := draw(&s, 1)
			testing.expectf(t, abs(light(img)/(60*thickness)-1) < 0.02, "%v thick at %v degrees: %v", thickness, degree, light(img)/(60*thickness))
		}
	}
}

@(test)
test_a_drifting_circle_keeps_its_area :: proc(t: ^testing.T) {
	for radius in ([?]f32{0.5, 1, 1.5, 2.5, 5, 9, 18}) {
		for frame in 0..<48 {
			defer free_all(context.temp_allocator)
			s := one({60, 60}, around(.Disc, {25+f32(frame)*0.125, 28.3+f32(frame)*0.0625}, radius, 0))
			img, _ := draw(&s, 1)
			area := light(img)/(math.PI*radius*radius)
			testing.expectf(t, abs(area-1) < 0.02 || abs(area-1)*math.PI*radius*radius < 0.03, "radius %v in frame %v: %v of its area", radius, frame, area)
		}
	}
}

@(test)
test_a_growing_ring_grows_evenly :: proc(t: ^testing.T) {
	for frame in 0..<120 {
		defer free_all(context.temp_allocator)
		radius := 4+f32(frame)*0.125
		s := one({60, 60}, around(.Ring, {30.2, 29.7}, radius, 1.5))
		img, _ := draw(&s, 1)
		area := light(img)/(math.TAU*radius*1.5)
		testing.expectf(t, abs(area-1) < 0.012, "radius %v: %v of its area", radius, area)
	}
}

// The same part of a ring is as bright in every direction.
@(test)
test_rings_are_round :: proc(t: ^testing.T) {
	for c in ([?][2]f32{{6, 1}, {18, 1.5}, {18, 2.5}, {40, 1}}) {
		defer free_all(context.temp_allocator)
		s := one({100, 100}, around(.Ring, {50, 50}, c[0], c[1]))
		img, _ := draw(&s, 1)
		ideal := reference(&s, 1)
		parts, wanted: [8]f32
		for y in 0..<img.height { for x in 0..<img.width {
			turn := math.atan2(f32(y)+0.5-50, f32(x)+0.5-50)/math.TAU
			// Between the axes and the diagonals, where no pixel is on the line.
			turn += 1.0/16
			part := int((turn-math.floor(turn))*8)%8
			parts[part] += pixel(img, x, y).a
			wanted[part] += pixel(ideal, x, y).a
		} }
		for part, i in parts {
			testing.expectf(t, abs(part/wanted[i]-1) < 0.025, "radius %v: eighth %v has %v", c[0], i, part/wanted[i])
		}
	}
}

// Moving into a cluster is smooth: what is drawn grows as the square of the zoom.
@(test)
test_a_zoomed_cluster_grows_evenly :: proc(t: ^testing.T) {
	for frame in 0..<60 {
		defer free_all(context.temp_allocator)
		zoom := 1+f32(frame)*0.03
		dots: [12]Shape
		area: f32
		for &d, i in dots {
			x, y := f32(i%4)*11-16.5, f32(i/4)*11-11
			dots[i] = around(.Disc, {60+x*zoom, 60+y*zoom}, 1.5*zoom, 0)
			area += math.PI*2.25*zoom*zoom
		}
		s := one({120, 120}, ..dots[:])
		img, _ := draw(&s, 1)
		testing.expectf(t, abs(light(img)/area-1) < 0.012, "zoom %v: %v", zoom, light(img)/area)
	}
}

// ---- What is level or upright is sharp

@(test)
test_rules_and_outlines_are_on_whole_pixels :: proc(t: ^testing.T) {
	for scale in SCALES {
		for origin in ([?]Point{{0, 0}, {3.3, 7.7}}) {
			defer free_all(context.temp_allocator)
			s := one({60, 60},
				stroke(1, WHITE, {5.3, 9.4}, {50.1, 9.4}),
				stroke(1.5, WHITE, {7.7, 15.2}, {7.7, 44.4}),
				stroke(2, WHITE, {20.3, 20.3}, {48.7, 20.3}, {48.7, 48.7}, {20.3, 48.7}, {20.3, 20.3}),
				stroke(1, WHITE, {12.3, 50.2}, {12.3, 55.5}, {40.6, 55.5}),
				{kind=.Rectangle, points=points_of({28.4, 28.4}, {35.9, 41.1}), color=WHITE},
				{kind=.Rectangle, points=points_of({40.1, 30}, {40.3, 41.1}), color=WHITE})
			s.origin = origin
			img, _ := draw(&s, scale)
			for p, i in img.pixels {
				if p.a < 0.002 || p.a > 0.998 { continue }
				testing.expectf(t, false, "at %v from %v pixel %v, %v is half drawn: %v", scale, origin, i%img.width, i/img.width, p.a)
				return
			}
			testing.expect(t, light(img) > 100)
		}
	}
}

// Rectangles that share an edge leave nothing between them and never overlap.
@(test)
test_rectangles_meet :: proc(t: ^testing.T) {
	for scale in SCALES {
		defer free_all(context.temp_allocator)
		cells: [16]Shape
		for &c, i in cells {
			x, y := f32(i%4)*12.37, f32(i/4)*12.37
			c = {kind=.Rectangle, points=points_of({x, y}, {f32(i%4+1)*12.37, f32(i/4+1)*12.37}), color={1, 1, 1, 0.5}}
		}
		s := one({60, 60}, ..cells[:])
		img, _ := draw(&s, scale)
		edge := int(49.48*scale)-1
		for y in 0..<edge { for x in 0..<edge { if abs(pixel(img, x, y).a-0.5) > 0.001 {
			testing.expectf(t, false, "at %v pixel %v, %v is %v", scale, x, y, pixel(img, x, y).a)
			return
		} } }
	}
}

// ---- Waveforms

// A sound that is a plain curve looks like that curve, whether it is drawn from its
// samples or from the reach of many of them in each pixel.
@(test)
test_a_curve_is_drawn_as_one :: proc(t: ^testing.T) {
	for scale in SCALES {
		for name in ([?]Name{.Sine, .Samples}) {
			defer free_all(context.temp_allocator)
			s := make_scene(name)
			// The middle is where silence would be sharp, less than a pixel away.
			thick := max(1, math.floor(1.25*scale+0.5))
			middle := (math.floor(40*scale-thick/2+0.5)+thick/2)/scale
			curve := make([]Point, len(s.waves[0].peaks) if name == .Samples else 1201, context.temp_allocator)
			for &p, i in curve {
				share := (f32(i)+0.5)/f32(len(curve))
				peak := s.waves[0].peaks[min(int(share*f32(len(s.waves[0].peaks))), len(s.waves[0].peaks)-1)][0]
				p = {share*240, middle-f32(peak)/32767*36}
			}
			got, _ := draw(&s, scale)
			// An envelope is as thick as a level line, which is on whole pixels.
			want_scene := one(s.size, {kind=.Stroke, points=curve, color=WHITE, size=1.25 if name == .Samples else thick/scale})
			e := compare(got, reference(&want_scene, scale))
			limit := f32(0.035) if name == .Samples else 0.2
			testing.expectf(t, e.rms < limit && abs(e.total-1) < (0.01 if name == .Samples else 0.08), "%v at %v: worst %.3f, rms %.3f, light %.3f", name, scale, e.worst, e.rms, e.total)
		}
	}
}

// Seen through a moving view, a dense sound slides by whole pixels and is otherwise
// the same picture. No peak grows, fades or changes its column on the way.
@(test)
test_a_waveform_slides_without_boiling :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	s := make_scene(.Dense)
	s.waves[0].span = 0.5
	before: Image
	moved := 0
	for frame in 0..<33 {
		s.waves[0].start = 0.1+f32(frame)*0.125*0.5/240
		img, _ := draw(&s, 1)
		if frame > 0 {
			same, next := true, true
			for y in 0..<img.height { for x in 2..<img.width-3 {
				if abs(pixel(img, x, y).a-pixel(before, x, y).a) > 0.004 { same = false }
				if abs(pixel(img, x, y).a-pixel(before, x+1, y).a) > 0.004 { next = false }
			} }
			testing.expectf(t, same || next, "frame %v is another picture", frame)
			if next && !same { moved += 1 }
		}
		before = img
	}
	testing.expectf(t, moved == 4, "four pixels of travel moved it %v times", moved)
}

// The loudest sample is exactly as high as it is loud, however few of them there are.
@(test)
test_a_peak_keeps_its_height :: proc(t: ^testing.T) {
	for scale in SCALES {
		defer free_all(context.temp_allocator)
		s := make_scene(.Dense)
		for &p, i in s.waves[0].peaks { p = {-300, 300} if i != 12_345 else {-24000, 24000} }
		img, _ := draw(&s, scale)
		tallest, columns: f32
		for x in 0..<img.width {
			sum: f32
			for y in 0..<img.height { sum += pixel(img, x, y).a }
			tallest = max(tallest, sum)
			if sum > 10*scale { columns += 1 }
		}
		want := 72*scale*24000/32767
		testing.expectf(t, abs(tallest-want) < 0.1 && columns == 1, "at %v it is %v tall and not %v, in %v columns", scale, tallest, want, columns)
	}
}

// Where a sound jumps, one column still touches the next.
@(test)
test_an_envelope_has_no_gaps :: proc(t: ^testing.T) {
	for scale in SCALES {
		defer free_all(context.temp_allocator)
		s := make_scene(.Dense)
		for &p, i in s.waves[0].peaks { p = {8000, 9000} if (i/700)%2 == 0 else {-9000, -8000} }
		img, _ := draw(&s, scale)
		low, high := -1, -1
		for x in 0..<img.width {
			top, bottom := -1, -1
			for y in 0..<img.height { if pixel(img, x, y).a > 0.3 { if top < 0 { top = y }; bottom = y } }
			if !testing.expectf(t, top >= 0, "at %v column %v is empty", scale, x) { return }
			if x > 0 { testing.expectf(t, top <= high+1 && bottom >= low-1, "at %v a gap before column %v", scale, x) }
			low, high = top, bottom
		}
	}
}

// A quiet, slow sound is a line of one thickness, wherever it runs between pixels.
@(test)
test_a_slow_wave_is_unbroken :: proc(t: ^testing.T) {
	least := f32(1)
	for scale in SCALES {
		for loud in 0..<24 {
			defer free_all(context.temp_allocator)
			s := make_scene(.Dense)
			count := len(s.waves[0].peaks)
			for &p, i in s.waves[0].peaks { p = i16(math.sin(f32(i)/f32(count)*math.TAU*2)*f32(500+loud*397)) }
			img, _ := draw(&s, scale)
			for x in 0..<img.width {
				sum: f32
				for y in 0..<img.height { sum += pixel(img, x, y).a }
				least = min(least, sum)
			}
		}
	}
	testing.expectf(t, least > 0.9, "a column has only %.3f of a pixel", least)
}

// ---- Composition

// A clip cuts what is smooth on a whole pixel, and the rest is as without it.
@(test)
test_a_clip_changes_nothing_inside_it :: proc(t: ^testing.T) {
	for name in ([?]Name{.Angles, .Rings, .Fades, .Constellation}) {
		defer free_all(context.temp_allocator)
		s := make_scene(name)
		whole, _ := draw(&s, 1.25)
		s.clip = {31.3, 27.1, 90.2, 77.7}
		cut, _ := draw(&s, 1.25)
		x0, y0, x1, y1 := int(math.floor(f32(31.3*1.25)+0.5)), int(math.floor(f32(27.1*1.25)+0.5)), int(math.floor(f32(121.5*1.25)+0.5)), int(math.floor(f32(104.8*1.25)+0.5))
		for y in 0..<cut.height { for x in 0..<cut.width {
			want := pixel(whole, x, y).a if x >= x0 && x < x1 && y >= y0 && y < y1 else 0
			if abs(pixel(cut, x, y).a-want) > 0.03 { // A triangle cut in two blends a gradient a little differently.
				testing.expectf(t, false, "%v at %v, %v is %v and not %v", name, x, y, pixel(cut, x, y).a, want)
				return
			}
		} }
	}
}

// ---- What it costs

@(test)
test_costs_are_bounded :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	Case :: struct { name: string, scale: f32, most: int, scene: Scene }
	markers :: proc(count: int) -> Scene {
		shapes := make([]Shape, count, context.temp_allocator)
		for &s, i in shapes { s = around(.Disc, {f32((i*73)%997)+1, f32((i*41)%599)+1}, 2.5, 0) }
		return {size={1000, 600}, shapes=shapes}
	}
	thumbnail := make_scene(.Bars)
	thumbnail.waves[0].bounds = {0, 0, 120, 24}
	wide := make_scene(.Dense)
	wide.size, wide.waves[0].bounds = {3840, 200}, {0, 0, 3840, 200}
	for c in ([?]Case{
		{"two rings", 1, 1_200, one({100, 100}, around(.Ring, {30, 30}, 18, 2.5), around(.Ring, {70, 70}, 18, 2.5))},
		{"200 markers", 1, 1_200, markers(200)},
		{"1,000 markers", 1, 6_000, markers(1000)},
		{"10,000 markers", 1, 60_000, markers(10_000)},
		{"10,000 markers at 200%", 2, 60_000, markers(10_000)},
		{"a thumbnail", 1, 240, thumbnail},
		{"a waveform 3,840 wide", 1, 3840*18, wide},
	}) {
		scene := c.scene
		_, vertices := draw(&scene, c.scale)
		testing.expectf(t, vertices > 0 && vertices <= c.most, "%v takes %v vertices", c.name, vertices)
	}
}
