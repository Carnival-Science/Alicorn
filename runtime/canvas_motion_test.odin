#+build !js
package alicorn

import "core:testing"

@(private="file")
MARKS :: 5000

@(private="file")
Motion_Fixture :: struct {
	rt: Runtime,
	node, over, name: Node_ID,
	projection: int,
	hand: f32,
	by_hand, over_only_now, no_over: bool,
	width: f32,
	builds: int,
	order: bool, // the other way round
}

@(private="file")
mark_place :: proc(projection, i: int) -> GPU_Surface_Point {
	switch projection {
	case 0: return {f32((i*73)%397), f32((i*41)%199)}
	case 1: return {f32((i*59)%389), f32((i*29)%193)}
	}
	return {f32((i*17)%383), f32((i*101)%191)}
}

@(private="file")
motion_describe :: proc(f: ^Motion_Fixture) {
	invalidate_root(&f.rt, "canvas motion test")
	ui, build := begin_frame(&f.rt)
	if !build { return }
	f.builds += 1
	container_begin_simple(&ui, .Root, label="root", key=key_string("root"), style=layout_style(.Column, width=800, height=400))
	width := f.width if f.width != 0 else 400
	f.node = gpu_surface_drawing(&ui, "map", layout_style(width=width, height=200))
	if gpu_surface_drawing_begin(&ui, f.node) {
		_ = canvas_targets_declare(&ui, f.node, {label="Map", reach=2})
		gpu_surface_drawing_transform_push(&ui, {0, 0}, {1/width, 1.0/200})
		for n in 0..<MARKS {
			i := MARKS-1-n if f.order else n
			p := mark_place(f.projection, i)
			p.x += f.hand
			canvas_part_push(&ui, Canvas_Part_ID(i+1), p, moves=!f.by_hand)
			gpu_surface_drawing_circle(&ui, p, 2, {1, 1, 1, 1})
			_ = canvas_target_declare(&ui, Canvas_Target_ID(i+1), .Disc, p, p, 2, "", 0)
			canvas_part_pop(&ui)
		}
		gpu_surface_drawing_transform_pop(&ui)
		gpu_surface_drawing_end(&ui)
	}
	if !f.no_over {
		f.over = gpu_surface_drawing(&ui, "over", layout_style(width=width, height=200))
		if gpu_surface_drawing_begin(&ui, f.over) {
			canvas_parts_with(&ui, f.node)
			gpu_surface_drawing_transform_push(&ui, {0, 0}, {1/width, 1.0/200})
			a, b := mark_place(f.projection, 7), mark_place(f.projection, 8)
			a.x += f.hand
			b.x += f.hand
			_ = canvas_part_declare(&ui, 8, a)
			_ = canvas_part_declare(&ui, 9, b)
			canvas_part_between_push(&ui, 8, 9)
			gpu_surface_drawing_line(&ui, a, b, 2, {1, 1, 1, 1})
			canvas_part_pop(&ui)
			gpu_surface_drawing_transform_pop(&ui)
			gpu_surface_drawing_end(&ui)
		}
		f.name = text(&ui, "name", key=key_string("name"))
		_ = canvas_part_follow_declare(&f.rt, f.name, f.node, 8)
	}
	container_end(&ui)
	end_frame(&ui)
}

@(private="file")
motion_open :: proc(f: ^Motion_Fixture) {
	f.rt = new_runtime(Rect{0, 0, 800, 400})
	_ = motion_clock_set_time(&f.rt, 0)
	motion_describe(f)
	presented(f)
}

@(private="file")
presented :: proc(f: ^Motion_Fixture) {
	if ctx, ready := begin_presentation_frame(&f.rt); ready { end_presentation_frame(&ctx) }
	gpu_surface_frame_consumed(&f.rt)
	presentation_frame_consumed(&f.rt)
}

@(private="file")
motion_to :: proc(f: ^Motion_Fixture, ms: int) {
	_ = motion_tick(&f.rt, Motion_Time(ms*1_000_000))
	presented(f)
}

@(private="file")
seen :: proc(f: ^Motion_Fixture, i: int) -> [2]f32 {
	p := mark_place(f.projection, i)
	offset, _ := canvas_part_offset(&f.rt, f.node, Canvas_Part_ID(i+1))
	return [2]f32{p.x+f.hand, p.y}+offset
}

@(private="file")
near :: proc(a, b: [2]f32, by: f32 = 0.01) -> bool { return abs(a.x-b.x) <= by && abs(a.y-b.y) <= by }

@(test)
test_canvas_parts_go_to_their_places_without_a_description :: proc(t: ^testing.T) {
	f: Motion_Fixture
	f.no_over = true
	motion_open(&f)
	defer destroy_runtime(&f.rt)
	testing.expect(t, !canvas_moving(&f.rt, f.node), "what appears is where it belongs")
	from := seen(&f, 42)
	f.projection = 1
	motion_describe(&f)
	testing.expectf(t, near(seen(&f, 42), from), "it starts from where it was seen: %v, not %v", seen(&f, 42), from)
	testing.expect(t, canvas_moving(&f.rt, f.node))
	presented(&f)
	builds, revision := f.builds, f.rt.nodes[f.node].surface_payload_revision
	before := seen(&f, 42)
	frames := 0
	for ms := 16; ms < 3000 && canvas_moving(&f.rt, f.node); ms += 16 {
		motion_to(&f, ms)
		frames += 1
		now := seen(&f, 42)
		testing.expect(t, abs(now.x-before.x) < 60 && abs(now.y-before.y) < 60)
		before = now
		testing.expect(t, !f.rt.invalidated, "nothing asks for a description")
	}
	testing.expect(t, frames > 10 && !canvas_moving(&f.rt, f.node))
	p := mark_place(1, 42)
	testing.expect_value(t, seen(&f, 42), [2]f32{p.x, p.y})
	testing.expect_value(t, f.builds, builds)
	testing.expect_value(t, f.rt.nodes[f.node].surface_payload_revision, revision)
	testing.expect_value(t, motion_activity(&f.rt).active_owners, 0)
}

@(test)
test_canvas_parts_go_on_from_where_they_are :: proc(t: ^testing.T) {
	f: Motion_Fixture
	f.no_over = true
	motion_open(&f)
	defer destroy_runtime(&f.rt)
	f.projection = 1
	motion_describe(&f)
	motion_to(&f, 60)
	motion_to(&f, 67)
	a := seen(&f, 42)
	motion_to(&f, 68)
	b := seen(&f, 42)
	// A third projection, and the marks described in another order.
	f.projection, f.order = 2, true
	motion_describe(&f)
	testing.expectf(t, near(seen(&f, 42), b), "%v, not %v", seen(&f, 42), b)
	motion_to(&f, 69)
	c := seen(&f, 42)
	testing.expectf(t, near(c-b, b-a, 0.06), "as fast as it was: %v after %v", c-b, b-a)
	// The same description again changes nothing.
	revision := f.rt.nodes[f.node].surface_payload_revision
	motion_describe(&f)
	testing.expect_value(t, seen(&f, 42), c)
	testing.expect_value(t, f.rt.nodes[f.node].surface_payload_revision, revision)
	// Put elsewhere by hand, it goes with the hand and keeps what it had to go.
	f.hand, f.by_hand = 25, true
	motion_describe(&f)
	testing.expectf(t, near(seen(&f, 42), c+{25, 0}), "%v, not %v", seen(&f, 42), c+{25, 0})
	for ms := 80; ms < 3000; ms += 16 { motion_to(&f, ms) }
	p := mark_place(2, 42)
	testing.expect_value(t, seen(&f, 42), [2]f32{p.x+25, p.y})
	// And it does not move for the hand alone.
	f.hand = 60
	motion_describe(&f)
	testing.expect(t, !canvas_moving(&f.rt, f.node))
}

@(test)
test_canvas_parts_are_pointed_at_where_they_are_seen :: proc(t: ^testing.T) {
	f: Motion_Fixture
	f.no_over = true
	motion_open(&f)
	defer destroy_runtime(&f.rt)
	f.projection = 1
	motion_describe(&f)
	motion_to(&f, 90)
	wrong := 0
	for i := 0; i < MARKS; i += 37 {
		at := seen(&f, i)
		found := canvas_target_at(&f.rt, f.node, at)
		// Another may lie nearer to the same place.
		if found == 0 || !near(seen(&f, int(found)-1), at, 0.02) { wrong += 1 }
		center, _, _ := canvas_target_info(&f.rt, f.node, Canvas_Target_ID(i+1))
		testing.expect(t, near(center, at))
	}
	testing.expect_value(t, wrong, 0)
}

@(test)
test_canvas_parts_move_only_where_that_shows_something :: proc(t: ^testing.T) {
	// Another size of the canvas, a cut, and reduced motion.
	for way in 0..<3 {
		f: Motion_Fixture
		f.no_over = true
		motion_open(&f)
		defer destroy_runtime(&f.rt)
		f.projection = 1
		switch way {
		case 0: f.width = 300
		case 1: _ = begin_cut(&f)
		case 2:
			_ = style_root_accessibility_observation_set(&f.rt, {preferences={reduce_motion=true}})
		}
		if way != 1 { motion_describe(&f) }
		testing.expectf(t, !canvas_moving(&f.rt, f.node), "way %d", way)
	}
}

@(private="file")
begin_cut :: proc(f: ^Motion_Fixture) -> bool {
	// The cut is said in the description it is for.
	invalidate_root(&f.rt, "cut")
	ui, build := begin_frame(&f.rt)
	if !build { return false }
	container_begin_simple(&ui, .Root, label="root", key=key_string("root"), style=layout_style(.Column, width=800, height=400))
	_ = motion_cut_declare(&f.rt)
	node := gpu_surface_drawing(&ui, "map", layout_style(width=400, height=200))
	if gpu_surface_drawing_begin(&ui, node) {
		canvas_part_push(&ui, 43, {0.5, 0.5})
		gpu_surface_drawing_circle(&ui, {0.5, 0.5}, 2, {1, 1, 1, 1})
		canvas_part_pop(&ui)
		gpu_surface_drawing_end(&ui)
	}
	container_end(&ui)
	end_frame(&ui)
	return true
}

@(test)
test_what_belongs_to_a_canvas_part_stays_with_it :: proc(t: ^testing.T) {
	f: Motion_Fixture
	motion_open(&f)
	defer destroy_runtime(&f.rt)
	f.projection = 1
	motion_describe(&f)
	for ms in ([?]int{30, 60, 90, 200}) {
		motion_to(&f, ms)
		offset, moving := canvas_part_offset(&f.rt, f.node, 8)
		testing.expect(t, moving)
		over, _ := canvas_part_offset(&f.rt, f.over, 8)
		testing.expect(t, near(over, offset))
		testing.expect(t, near(motion_composition_values(&f.rt, f.name).translation, offset), "the name is by its mark")
		for command in f.rt.display_target {
			if command.owner != f.name { continue }
			rect := paint_rect_translate(command.bounds, command.translation)
			testing.expectf(t, rect_intersection(rect, command.clip) == rect_intersection(rect, f.rt.viewport), "and whole: %v in %v", rect, command.clip)
		}
		// The line runs from one mark to the other.
		low, high := [2]f32{1e6, 1e6}, [2]f32{-1e6, -1e6}
		for v in f.rt.gpu_surface_drawings[f.over].vertices {
			low = {min(low.x, v.position.x), min(low.y, v.position.y)}
			high = {max(high.x, v.position.x), max(high.y, v.position.y)}
		}
		a, b := seen(&f, 7), seen(&f, 8)
		inside :: proc(v: f32, size: f32) -> f32 { return clamp(v, 0, size) }
		testing.expectf(t, near(low, {inside(min(a.x, b.x), 400), inside(min(a.y, b.y), 200)}, 2) && near(high, {inside(max(a.x, b.x), 400), inside(max(a.y, b.y), 200)}, 2),
			"line %v to %v between %v and %v", low, high, a, b)
	}
	for ms := 216; ms < 3000; ms += 16 { motion_to(&f, ms) }
	testing.expect_value(t, motion_composition_values(&f.rt, f.name).translation, [2]f32{})
	testing.expect_value(t, motion_activity(&f.rt).active_owners, 0)
}

@(private="file")
Show_Fixture :: struct {
	rt: Runtime,
	node, over, name: Node_ID,
	marks: int,
	ring: Canvas_Part_Show,
	nudge: f32,
}

@(private="file")
SHOW :: Canvas_Part_Show{from={0, 0.5, {10, 0}}, to={1, 1, {}}, delay=100, duration=200}

@(private="file")
show_describe :: proc(f: ^Show_Fixture) {
	invalidate_root(&f.rt, "canvas show test")
	ui, build := begin_frame(&f.rt)
	if !build { return }
	container_begin_simple(&ui, .Root, label="root", key=key_string("root"), style=layout_style(.Column, width=800, height=400))
	f.node = gpu_surface_drawing(&ui, "map", layout_style(width=400, height=200))
	if gpu_surface_drawing_begin(&ui, f.node) {
		gpu_surface_drawing_transform_push(&ui, {0, 0}, {1.0/400, 1.0/200})
		for i in 0..<f.marks {
			p := GPU_Surface_Point{50+f32(i)*20+f.nudge, 60}
			canvas_part_push(&ui, Canvas_Part_ID(i+1), p, show=SHOW)
			gpu_surface_drawing_circle(&ui, p, 6, {1, 1, 1, 1})
			gpu_surface_drawing_line(&ui, {p.x-10, p.y}, {p.x+10, p.y+3}, 2, {1, 1, 1, 1})
			canvas_part_pop(&ui)
		}
		gpu_surface_drawing_transform_pop(&ui)
		gpu_surface_drawing_end(&ui)
	}
	f.over = gpu_surface_drawing(&ui, "over", layout_style(width=400, height=200))
	if gpu_surface_drawing_begin(&ui, f.over) {
		canvas_parts_with(&ui, f.node)
		gpu_surface_drawing_transform_push(&ui, {0, 0}, {1.0/400, 1.0/200})
		canvas_part_push(&ui, 900, {200, 100}, show=f.ring)
		gpu_surface_drawing_ring(&ui, {200, 100}, 80, {1, 1, 1, 1}, 1)
		canvas_part_pop(&ui)
		if f.marks > 0 {
			_ = canvas_part_declare(&ui, 1, {50+f.nudge, 60})
			_ = canvas_part_declare(&ui, 901, {50+f.nudge, 40}, with=1)
		}
		gpu_surface_drawing_transform_pop(&ui)
		gpu_surface_drawing_end(&ui)
	}
	f.name = text(&ui, "name", key=key_string("name"))
	if f.marks > 0 { _ = canvas_part_follow_declare(&f.rt, f.name, f.over, 901) }
	container_end(&ui)
	end_frame(&ui)
}

@(private="file")
show_to :: proc(f: ^Show_Fixture, ms: int) {
	_ = motion_tick(&f.rt, Motion_Time(ms*1_000_000))
	if ctx, ready := begin_presentation_frame(&f.rt); ready { end_presentation_frame(&ctx) }
	gpu_surface_frame_consumed(&f.rt)
	presentation_frame_consumed(&f.rt)
}

@(private="file")
show_open :: proc(f: ^Show_Fixture) {
	f.rt = new_runtime(Rect{0, 0, 800, 400})
	_ = motion_clock_set_time(&f.rt, 0)
	show_describe(f)
	show_to(f, 0)
}

@(private="file")
part_look :: proc(f: ^Show_Fixture, node: Node_ID, id: Canvas_Part_ID) -> Canvas_Part_Look {
	drawing := f.rt.gpu_surface_drawings[node]
	return drawing.parts[drawing.part_index[id]-1].look
}

@(private="file")
reach :: proc(f: ^Show_Fixture, node: Node_ID) -> (low, high, alpha: f32) {
	low = 1e9
	for v in f.rt.gpu_surface_drawings[node].vertices { low = min(low, v.position.x); high = max(high, v.position.x); alpha = max(alpha, v.color.a) }
	return
}

@(test)
test_a_new_canvas_part_appears_once_without_a_description :: proc(t: ^testing.T) {
	f: Show_Fixture
	show_open(&f)
	defer destroy_runtime(&f.rt)
	testing.expect(t, !canvas_moving(&f.rt, f.node))
	f.marks = 1
	show_describe(&f)
	builds := f.rt.stats
	show_to(&f, 50)
	testing.expect_value(t, len(f.rt.gpu_surface_drawings[f.node].vertices), 0)
	testing.expect_value(t, motion_composition_values(&f.rt, f.name).opacity, 0)
	show_to(&f, 200) // halfway: an eighth is left
	look := part_look(&f, f.node, 1)
	testing.expect(t, abs(look.opacity-0.875) < 1e-4 && abs(look.scale-0.9375) < 1e-4 && abs(look.offset.x-1.25) < 1e-4)
	testing.expect_value(t, part_look(&f, f.over, 1), look) // what is over it goes along
	named := motion_composition_values(&f.rt, f.name)
	testing.expect(t, abs(named.opacity-0.875) < 1e-4 && abs(named.translation.x-1.25) < 1e-4)
	low, high, alpha := reach(&f, f.node)
	testing.expectf(t, abs((low+high)/2-51.25) < 0.3 && high-low > 18 && high-low < 21 && abs(alpha-0.875) < 1e-3, "%v %v %v", low, high, alpha)
	// Described again, and moved, it goes on and does not begin anew.
	f.nudge = 5
	show_describe(&f)
	testing.expect_value(t, part_look(&f, f.node, 1), look)
	for ms := 216; ms < 1000 && canvas_moving(&f.rt, f.node); ms += 16 { show_to(&f, ms) }
	testing.expect(t, !canvas_moving(&f.rt, f.node) && !canvas_moving(&f.rt, f.over))
	testing.expect_value(t, part_look(&f, f.node, 1), CANVAS_LOOK_PLAIN)
	testing.expect_value(t, motion_composition_values(&f.rt, f.name).opacity, 1)
	testing.expect_value(t, motion_activity(&f.rt).active_owners, 0)
	low, high, alpha = reach(&f, f.node)
	testing.expect(t, abs((low+high)/2-55) < 0.3 && alpha == 1)
	// Another one appears, and the first stays.
	f.marks = 2
	show_describe(&f)
	testing.expect_value(t, part_look(&f, f.node, 1), CANVAS_LOOK_PLAIN)
	testing.expect_value(t, part_look(&f, f.node, 2).opacity, 0)
	_ = builds
}

@(test)
test_a_canvas_pulse_repeats_and_is_finished :: proc(t: ^testing.T) {
	f: Show_Fixture
	f.ring = {from={0.5, 0.25, {}}, to={0, 1, {}}, duration=400, every=1000, delay=100}
	show_open(&f)
	defer destroy_runtime(&f.rt)
	show_to(&f, 50)
	testing.expect_value(t, len(f.rt.gpu_surface_drawings[f.over].vertices), 0)
	show_to(&f, 300)
	low, high, alpha := reach(&f, f.over)
	testing.expectf(t, abs((high-low)/2-(80*0.90625+1)) < 1 && abs(alpha-0.0625) < 1e-3, "%v %v %v", low, high, alpha)
	show_to(&f, 700)
	testing.expect_value(t, len(f.rt.gpu_surface_drawings[f.over].vertices), 0)
	testing.expect(t, canvas_moving(&f.rt, f.over), "another follows")
	show_to(&f, 1300)
	look := part_look(&f, f.over, 900)
	testing.expect(t, abs(look.opacity-0.0625) < 1e-3)
	f.ring.every = 0
	show_describe(&f)
	testing.expect_value(t, part_look(&f, f.over, 900), look)
	show_to(&f, 1400)
	testing.expect(t, canvas_moving(&f.rt, f.over))
	show_to(&f, 1510)
	testing.expect(t, !canvas_moving(&f.rt, f.over))
	// It can be made to finish sooner, from where it is.
	f.ring.every = 1000
	show_describe(&f)
	show_to(&f, 1810)
	look = part_look(&f, f.over, 900)
	testing.expect(t, abs(look.opacity-0.0625) < 1e-3)
	f.ring.every, f.ring.duration = 0, 100
	show_describe(&f)
	testing.expect(t, abs(part_look(&f, f.over, 900).opacity-look.opacity) < 1e-3)
	show_to(&f, 1855)
	testing.expect(t, canvas_moving(&f.rt, f.over))
	show_to(&f, 1865)
	f.ring.duration = 400
	testing.expect(t, !canvas_moving(&f.rt, f.over))
	testing.expect_value(t, len(f.rt.gpu_surface_drawings[f.over].vertices), 0)
	// And it can begin again.
	f.ring.every = 1000
	show_describe(&f)
	testing.expect(t, canvas_moving(&f.rt, f.over))
	// Reduced motion, turned on during it, ends it.
	_ = style_root_accessibility_observation_set(&f.rt, {preferences={reduce_motion=true}})
	show_to(&f, 2000)
	testing.expect(t, !canvas_moving(&f.rt, f.over))
	f.marks = 1
	show_describe(&f)
	testing.expect_value(t, part_look(&f, f.node, 1), CANVAS_LOOK_PLAIN)
	testing.expect_value(t, len(f.rt.gpu_surface_drawings[f.over].vertices), 0)
}
