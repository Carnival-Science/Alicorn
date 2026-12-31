package canvas_quality

import "core:math"
import ui "alicorn:ui"

SCALES :: [?]f32{1, 1.25, 1.5, 1.75, 2, 3}

Name :: enum {
	Angles, Fine, Circles, Rings, Joins, Arcs, Dots, Overlaps, Fades, Constellation, Sine, Kick, Dense, Samples, Bars,
}

points_of :: proc(p: ..Point) -> []Point {
	out := make([]Point, len(p), context.temp_allocator)
	copy(out, p)
	return out
}

// around is a round shape: angles are in radians, clockwise from the right.
around :: proc(kind: Kind, center: Point, radius, size: f32, color := WHITE, start: f32 = 0, sweep: f32 = math.TAU) -> Shape {
	return {kind=kind, points=points_of(center), radius=radius, size=radius if kind == .Disc else size, color=color, start=start, sweep=sweep}
}

stroke :: proc(size: f32, color: ui.Color, p: ..Point) -> Shape {
	return {kind=.Stroke, points=points_of(..p), size=size, color=color}
}

make_scene :: proc(name: Name) -> (s: Scene) {
	context.allocator = context.temp_allocator
	shapes := make([dynamic]Shape)
	waves := make([dynamic]Wave)
	s.size = {160, 160}
	switch name {
	case .Angles: // every direction, away from the axes
		for i in 0..<24 {
			a := (f32(i)+0.37)*math.TAU/24
			append(&shapes, stroke(1.5, WHITE, {80+20*math.cos(a), 80+20*math.sin(a)}, {80+75*math.cos(a), 80+75*math.sin(a)}))
		}
	case .Fine: // from a quarter of a unit to three, nearly level and nearly upright
		for i in 0..<12 {
			t := f32(i+1)*0.25
			append(&shapes, stroke(t, WHITE, {5, 5+f32(i)*6}, {155, 8+f32(i)*6}))
			append(&shapes, stroke(t, WHITE, {5+f32(i)*12, 85}, {12+f32(i)*12, 155}))
		}
	case .Circles:
		for i in 0..<8 {
			append(&shapes, around(.Disc, {80, 80}, 76-f32(i)*10, 0, WHITE if i%2 == 0 else {0, 0, 0, 1}))
		}
	case .Rings:
		for i in 0..<9 { append(&shapes, around(.Ring, {80.3, 79.6}, 8+f32(i)*8, 0.5+f32(i)*0.5)) }
	case .Joins: // from nearly straight to nearly back
		for i in 0..<16 {
			a := math.PI-(f32(i)+0.5)*math.PI/16
			x, y := 20+f32(i%4)*38, 25+f32(i/4)*37
			append(&shapes, stroke(3, WHITE, {x-14, y}, {x+4, y}, {x+4-17*math.cos(math.PI-a), y-17*math.sin(math.PI-a)}))
		}
	case .Arcs:
		for i in 0..<9 {
			append(&shapes, around(.Arc, {28+f32(i%3)*52, 28+f32(i/3)*52}, 18, 1+f32(i)*0.4, WHITE, f32(i)*0.7, 0.6+f32(i)*0.6))
		}
	case .Dots: // the same few sizes between pixels in every way
		for y in 0..<10 { for x in 0..<10 {
			append(&shapes, around(.Disc, {10+f32(x)*15.1, 10+f32(y)*15.1}, 0.5+f32(y)*0.35, 0))
		} }
	case .Overlaps:
		half := ui.Color{1, 1, 1, 0.5}
		append(&shapes, around(.Disc, {60, 60}, 40, 0, half), around(.Disc, {95, 70}, 40, 0, half), around(.Ring, {80, 105}, 40, 6, half))
		append(&shapes, stroke(8, half, {15, 140}, {60, 20}, {90, 130}, {150, 40}))
	case .Fades:
		from_a, middle, to_b := ui.Color{1, 1, 1, 0.55}, ui.Color{0.2, 0.9, 0.4, 1}, ui.Color{1, 0.42, 0.17, 1}
		for i in 0..<7 {
			line := stroke(1.5+f32(i)*0.5, WHITE, {8, 8+f32(i)*10}, {152, 40+f32(i)*18})
			line.fade = make([]ui.Color, 2+i%2)
			line.fade[0], line.fade[len(line.fade)-1] = from_a, to_b
			if i%2 == 1 { line.fade[1] = middle }
			append(&shapes, line)
		}
	case .Constellation:
		green := ui.Color{0.45, 0.85, 0.55, 1}
		for i in 0..<40 {
			x, y := f32((i*73)%151)+4, f32((i*41)%149)+5
			append(&shapes, around(.Disc, {x, y}, 2.5, 0, green))
		}
		a, b := Point{24.4, 38.7}, Point{131.2, 112.3}
		append(&shapes, around(.Ring, a, 18, 2.5), around(.Ring, b, 18, 2.5, {1, 0.42, 0.17, 1}), around(.Ring, {60.5, 120.2}, 18, 1.5, {0.6, 0.6, 0.6, 1}))
		line := stroke(1.5, WHITE, {39.2, 48.9}, {116.4, 102.1})
		line.fade = make([]ui.Color, 2)
		line.fade[0], line.fade[1] = {1, 1, 1, 0.55}, {1, 0.42, 0.17, 1}
		append(&shapes, line)
	case .Sine, .Kick, .Dense, .Samples, .Bars:
		s.size = {240, 80}
		append(&waves, Wave{peaks=make_peaks(name), start=0, span=1, bounds={0, 4, 240, 72}, thickness=1.25,
			style=.Bars if name == .Bars else .Continuous})
		if name == .Bars { waves[0].thickness = 2 }
	}
	s.shapes, s.waves = shapes[:], waves[:]
	return
}

make_peaks :: proc(name: Name) -> [][2]i16 {
	count := 24_000
	#partial switch name { case .Samples: count = 60; case .Bars: count = 40 }
	peaks := make([][2]i16, count, context.temp_allocator)
	seed := u32(7)
	noise :: proc(seed: ^u32) -> f32 { seed^ = seed^*1664525+1013904223; return f32(seed^>>8)/f32(1<<24)*2-1 }
	for &p, i in peaks {
		t := f32(i)/f32(count)
		v: f32
		#partial switch name {
		case .Sine:    v = 0.9*math.sin(t*math.TAU*3)
		case .Samples: v = 0.9*math.sin(t*math.TAU*4)*(1-t*0.5)
		case .Kick:    v = math.exp(-t*4)*math.sin(math.TAU*(40*(1-math.exp(-t*3))))
		case .Dense:   v = noise(&seed)*math.exp(-t*2)
		case .Bars:    v = abs(math.sin(t*9))*(1-t*0.7)
		}
		level := i16(clamp(v, -1, 1)*32767)
		p = {level, level}
		if name == .Bars { p = {-level, level} }
	}
	return peaks
}
