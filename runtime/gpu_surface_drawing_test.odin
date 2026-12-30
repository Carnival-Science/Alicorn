#+build !js
package alicorn

import "core:slice"
import "core:strings"
import "core:testing"

@(private="file")
Mutation :: enum { None, Bar_Height, Peak, Color, Clip, Transform, Order, Added_Command, Hidden, Plain_Surface, Waveform_Style, Gradient, Gradient_Outside, Glow }

@(private="file")
Scene :: struct {
	mutation: Mutation,
	region:   bool,
	node:     Node_ID,
	builds:   int,
}

@(private="file")
WHITE :: Color{1, 1, 1, 1}

@(private="file")
describe_scene :: proc(data: rawptr, rt: ^Runtime) {
	s := cast(^Scene)data
	ctx, build := begin_frame(rt)
	if !build { return }
	s.builds += 1
	container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
	if s.region {
		start := len(rt.pending)
		id, reused := region_begin(&ctx, "reused", 1)
		if !reused { draw_scene(s, &ctx) }
		region_end(&ctx, id, reused, start)
	} else {
		draw_scene(s, &ctx)
	}
	container_end(&ctx)
	end_frame(&ctx)
}

@(private="file")
draw_scene :: proc(s: ^Scene, ctx: ^UI) {
	m := s.mutation
	if m == .Hidden { return }
	if m == .Plain_Surface {
		s.node = gpu_geometry_surface(ctx, "canvas", layout_style(height=50))
		return
	}
	s.node = gpu_surface_drawing(ctx, "canvas", layout_style(height=50))
	if !gpu_surface_drawing_begin(ctx, s.node) { return }
	peaks := [4][2]i16{{-100, 100}, {-20000, 20000}, {-300, 300}, {-9000, 9000}}
	if m == .Peak { peaks[2] = {-301, 300} }
	gpu_surface_drawing_gradient_push(ctx, {0, 0}, {0, 1}, {WHITE, m == .Gradient_Outside ? {0.3, 0.3, 0.3, 1} : {0.4, 0.4, 0.4, 1}})
	gpu_surface_drawing_gradient_push(ctx, {0, 0}, {m == .Gradient ? 0.9 : 1, 0}, {WHITE, {1, 1, 1, 0}})
	gpu_surface_drawing_waveform(ctx, peaks[:], 0, 1, WHITE, 1, m == .Waveform_Style ? .Bars : .Continuous)
	gpu_surface_drawing_gradient_pop(ctx)
	gpu_surface_drawing_gradient_pop(ctx)
	gpu_surface_drawing_glow(ctx, {0.5, 0.5}, m == .Glow ? 21 : 20, {1, 0.5, 0, 0.3})
	gpu_surface_drawing_line(ctx, {0.5, 0}, {0.5, m == .Bar_Height ? 0.9 : 0.2}, 2, m == .Color ? {1, 0, 0, 1} : WHITE)
	gpu_surface_drawing_clip_push(ctx, m == .Clip ? {0, 0, 0.4, 1} : {0, 0, 0.5, 1})
	gpu_surface_drawing_transform_push(ctx, m == .Transform ? {0.2, 0} : {0.1, 0}, {0.5, 0.5})
	if m == .Order {
		gpu_surface_drawing_circle(ctx, {0.5, 0.5}, 4, WHITE)
		gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE)
	} else {
		gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE)
		gpu_surface_drawing_circle(ctx, {0.5, 0.5}, 4, WHITE)
	}
	gpu_surface_drawing_transform_pop(ctx)
	gpu_surface_drawing_clip_pop(ctx)
	if m == .Added_Command { gpu_surface_drawing_line(ctx, {0, 0}, {1, 1}, 1, WHITE) }
	gpu_surface_drawing_end(ctx)
}

@(private="file")
settle :: proc(rt: ^Runtime, s: ^Scene) {
	for _ in 0..<8 {
		if rt.invalidated { describe_scene(s, rt) }
		if rt.presentation_pending {
			if ctx, ready := begin_presentation_frame(rt); ready { end_presentation_frame(&ctx) }
		}
		gpu_surface_frame_consumed(rt)
		presentation_frame_consumed(rt)
		if !rt.invalidated && !rt.presentation_pending && !rt.layout_pending { return }
	}
}

@(private="file")
check_scene :: proc(rt: ^Runtime, s: ^Scene) -> Stale_Description_Report {
	report := stale_description_check(rt, describe_scene, s)
	settle(rt, s)
	return report
}

@(test)
test_drawing_stale_check_finds_every_kind_of_change :: proc(t: ^testing.T) {
	for region in ([2]bool{false, true}) {
		for mutation in ([?]Mutation{.Bar_Height, .Peak, .Color, .Clip, .Transform, .Order, .Added_Command, .Waveform_Style, .Gradient, .Gradient_Outside, .Glow}) {
			rt := new_runtime(Rect{0, 0, 200, 100})
			defer destroy_runtime(&rt)
			s := Scene{region=region}
			settle(&rt, &s)

			same := check_scene(&rt, &s)
			testing.expect_value(t, same.status, Stale_Description_Status.Ok)
			testing.expectf(t, len(same.findings) == 0, "%v: identical drawing reported %d findings", mutation, len(same.findings))
			stale_description_report_destroy(&same)

			s.mutation = mutation
			changed := check_scene(&rt, &s)
			testing.expect_value(t, changed.status, Stale_Description_Status.Ok)
			if testing.expectf(t, len(changed.findings) == 1, "%v: %d findings", mutation, len(changed.findings)) {
				finding := changed.findings[0]
				testing.expectf(t, finding.change == .Drawing && !finding.unstable, "%v: %v unstable=%t", mutation, finding.change, finding.unstable)
				testing.expectf(t, (finding.region == "reused") == region, "%v: region %q", mutation, finding.region)
				testing.expect(t, strings.has_suffix(finding.file, "gpu_surface_drawing_test.odin") && finding.line > 0, "finding has no source")
			}
			stale_description_report_destroy(&changed)
			// The check repaired the drawing, so it is reported once.
			again := check_scene(&rt, &s)
			testing.expectf(t, len(again.findings) == 0, "%v: reported again", mutation)
			stale_description_report_destroy(&again)
		}
	}
}

@(test)
test_drawing_stale_report_names_the_command :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	s: Scene
	settle(&rt, &s)
	s.mutation = .Bar_Height
	report := check_scene(&rt, &s)
	defer stale_description_report_destroy(&report)
	if !testing.expect_value(t, len(report.findings), 1) { return }
	testing.expect_value(t, report.findings[0].command_index, 2)
	text := stale_description_format(&report)
	defer delete(text)
	testing.expect(t, strings.contains(text, "canvas") && strings.contains(text, "(0.5, 0.2)") && strings.contains(text, "(0.5, 0.9)"), text)
}

@(test)
test_drawing_unchanged_description_builds_nothing :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	s: Scene
	settle(&rt, &s)
	found, _ := node_by_key(&rt, key_string("canvas"), .Custom_Surface)
	testing.expect(t, found == s.node && found != 0, "a canvas can be found by its key")
	revision := rt.nodes[s.node].surface_payload_revision
	testing.expect_value(t, u64(revision), 1)
	for _ in 0..<5 { invalidate_root(&rt, "again"); settle(&rt, &s) }
	testing.expect_value(t, s.builds, 6)
	testing.expect_value(t, rt.nodes[s.node].surface_payload_revision, revision)
}

@(test)
test_drawing_resizes_in_the_same_frame_without_another_description :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	s: Scene
	settle(&rt, &s)
	builds := s.builds
	runtime_set_viewport(&rt, Rect{0, 0, 400, 100})
	settle(&rt, &s)
	testing.expect_value(t, rt.nodes[s.node].bounds.w, 400)
	// The marked line sits in the middle of whatever width was laid out.
	segments := rt.nodes[s.node].surface_segments
	testing.expect_value(t, segments[len(segments)-1].start.x, 200)
	testing.expectf(t, s.builds-builds <= 1, "resize described %d times", s.builds-builds)
}

@(test)
test_drawing_removed_hidden_and_retyped :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	s: Scene
	settle(&rt, &s)
	testing.expect_value(t, len(rt.gpu_surface_drawings), 1)
	s.mutation = .Hidden
	invalidate_root(&rt, "hide")
	settle(&rt, &s)
	testing.expect_value(t, len(rt.gpu_surface_drawings), 0)
	display, _ := paint_display_list(&rt)
	for command in display.commands { testing.expect(t, !paint_command_is_geometry(command), "removed canvas still paints") }
	// Shown again, it is what the application describes now.
	s.mutation = .Bar_Height
	invalidate_root(&rt, "show")
	settle(&rt, &s)
	segments := rt.nodes[s.node].surface_segments
	testing.expect_value(t, segments[len(segments)-1].end.y, 45)
	// A plain surface under the same key keeps nothing of the drawing.
	s.mutation = .Plain_Surface
	invalidate_root(&rt, "retype")
	settle(&rt, &s)
	testing.expect_value(t, len(rt.gpu_surface_drawings), 0)
	testing.expect_value(t, len(rt.nodes[s.node].surface_segments), 0)
	line := [1]GPU_Surface_Line_Segment{{{0, 0}, {1, 1}, 1, WHITE}}
	testing.expect(t, gpu_surface_update_geometry(&rt, s.node, line[:], nil), "plain surface refused a direct update")
}

@(test)
test_drawing_refuses_direct_updates :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	s: Scene
	settle(&rt, &s)
	line := [1]GPU_Surface_Line_Segment{{{0, 0}, {1, 1}, 1, WHITE}}
	testing.expect(t, !gpu_surface_update_geometry(&rt, s.node, line[:], nil))
	testing.expect(t, !gpu_surface_clear(&rt, s.node))
}

@(private="file")
one_canvas :: proc(rt: ^Runtime, draw: proc(ctx: ^UI)) -> Node_ID {
	invalidate_root(rt, "draw")
	ctx, _ := begin_frame(rt)
	container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
	id := gpu_surface_drawing(&ctx, "one", layout_style(width=100, height=100))
	if gpu_surface_drawing_begin(&ctx, id) {
		draw(&ctx)
		gpu_surface_drawing_end(&ctx)
	}
	container_end(&ctx)
	end_frame(&ctx)
	return id
}

@(test)
test_drawing_clip_cuts_every_primitive :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 200})
	defer destroy_runtime(&rt)
	id := one_canvas(&rt, proc(ctx: ^UI) {
		gpu_surface_drawing_clip_push(ctx, {0.25, 0.25, 0.5, 0.5})
		gpu_surface_drawing_line(ctx, {0, 0}, {1, 1}, 6, WHITE)      // crosses
		gpu_surface_drawing_circle(ctx, {0.25, 0.5}, 10, WHITE)      // half out
		gpu_surface_drawing_rect(ctx, {0, 0, 0.5, 0.5}, WHITE)       // corner
		gpu_surface_drawing_circle(ctx, {0.5, 0.5}, 5, WHITE)        // inside
		gpu_surface_drawing_line(ctx, {0, 0.1}, {1, 0.1}, 2, WHITE)  // outside
		gpu_surface_drawing_clip_pop(ctx)
	})
	node, drawing := rt.nodes[id], rt.gpu_surface_drawings[id]
	testing.expect_value(t, len(node.surface_segments), 0)
	testing.expect_value(t, len(node.surface_circles), 1)
	testing.expect_value(t, node.surface_rectangles[0].bounds, Rect{25, 25, 25, 25})
	testing.expect(t, len(drawing.triangles) > 4)
	area: f32
	for triangle in drawing.triangles {
		p := triangle.points
		area += abs((p[1].x-p[0].x)*(p[2].y-p[0].y)-(p[2].x-p[0].x)*(p[1].y-p[0].y))/2
		for q in p { testing.expect(t, q.x >= 24.999 && q.x <= 75.001 && q.y >= 24.999 && q.y <= 75.001, "drew outside its clip") }
	}
	// A 6-wide diagonal through a 50 square loses a corner at each end; half a
	// 16-sided circle of radius 10 is 153.
	testing.expectf(t, abs(area-(6*70.7107-18+153.07)) < 0.5, "clipped area is %v", area)
}

@(test)
test_drawing_overflow_and_invalid_values :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 200})
	defer destroy_runtime(&rt)
	id := one_canvas(&rt, proc(ctx: ^UI) {
		zero: f32
		gpu_surface_drawing_line(ctx, {zero/zero, 0}, {1, 1}, 1, WHITE)
		for i in 0..<GPU_SURFACE_DRAWING_MAX_VERTICES/6+50 {
			gpu_surface_drawing_line(ctx, {0, 0}, {1, f32(i)/2000}, 1, WHITE)
		}
	})
	testing.expect_value(t, len(rt.nodes[id].surface_segments), GPU_SURFACE_DRAWING_MAX_VERTICES/6)
	testing.expect_value(t, rt.stats.surface_geometry_overflow_rejections, 1)
	for part in ([]string{"canvas \"one\"", "gpu_surface_drawing_test.odin:", "needs 65832 vertices", "can hold 65536",
		"Dropped primitives: 50, starting in command 10922: line"}) {
		testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, part), rt.diagnostic)
	}
}

// Two waveforms on one canvas: each change must find the right peaks whether or
// not the ones before it were already retained.
@(test)
test_drawing_keeps_peaks_of_every_waveform :: proc(t: ^testing.T) {
	Waves :: struct { a, b: [4][2]i16, count_b: int, node: Node_ID }
	describe :: proc(rt: ^Runtime, w: ^Waves) {
		invalidate_root(rt, "test")
		ctx, _ := begin_frame(rt)
		w.node = gpu_surface_drawing(&ctx, "waves", layout_style(width=100, height=40))
		if gpu_surface_drawing_begin(&ctx, w.node) {
			gpu_surface_drawing_waveform(&ctx, w.a[:], 0, 1, WHITE, 1)
			gpu_surface_drawing_waveform(&ctx, w.b[:w.count_b], 0, 1, WHITE, 1)
			gpu_surface_drawing_end(&ctx)
		}
		end_frame(&ctx)
	}
	rt := new_runtime(Rect{0, 0, 200, 200})
	defer destroy_runtime(&rt)
	w := Waves{count_b=4}
	for i in 0..<4 { w.a[i] = {-1, i16(i)}; w.b[i] = {-2, i16(10+i)} }
	describe(&rt, &w)
	check :: proc(t: ^testing.T, rt: ^Runtime, w: ^Waves, redrawn: bool, loc := #caller_location) {
		before := rt.nodes[w.node].surface_payload_revision
		describe(rt, w)
		testing.expect_value(t, rt.nodes[w.node].surface_payload_revision > before, redrawn, loc=loc)
		kept := rt.gpu_surface_drawings[w.node].peaks[:]
		testing.expect(t, len(kept) == 4+w.count_b && slice.equal(kept[:4], w.a[:]) && slice.equal(kept[4:], w.b[:w.count_b]), "retained peaks", loc=loc)
		testing.expect_value(t, len(rt.drawing_recorder.peaks), 0, loc=loc)
	}
	check(t, &rt, &w, false)
	w.b[2] = {-9, 9}
	check(t, &rt, &w, true)
	w.a[0] = {-7, 7}
	check(t, &rt, &w, true)
	w.count_b = 2
	check(t, &rt, &w, true)
	w.count_b = 4
	check(t, &rt, &w, true)
	check(t, &rt, &w, false)
}

@(test)
test_drawing_past_the_direct_budget_is_whole :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 200})
	defer destroy_runtime(&rt)
	id := one_canvas(&rt, proc(ctx: ^UI) {
		for i in 0..<1000 { gpu_surface_drawing_circle(ctx, {f32(i)/1000, 0.5}, 2, WHITE) }
	})
	testing.expect_value(t, len(rt.nodes[id].surface_circles), 1000)
	testing.expect(t, !rt.hard_error, rt.diagnostic)
}

@(test)
test_drawing_reports_unbalanced_and_nested_scopes :: proc(t: ^testing.T) {
	{
		rt := new_runtime(Rect{0, 0, 200, 200})
		defer destroy_runtime(&rt)
		_ = one_canvas(&rt, proc(ctx: ^UI) { gpu_surface_drawing_clip_push(ctx, {0, 0, 1, 1}) })
		testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "open clip"), rt.diagnostic)
	}
	{
		rt := new_runtime(Rect{0, 0, 200, 200})
		defer destroy_runtime(&rt)
		_ = one_canvas(&rt, proc(ctx: ^UI) { _ = gpu_surface_drawing_begin(ctx, 1) })
		testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "inside another canvas"), rt.diagnostic)
	}
}

@(test)
test_drawing_inset_keeps_its_margin_at_every_size :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	describe :: proc(rt: ^Runtime) -> (id: Node_ID) {
		ctx, _ := begin_frame(rt)
		container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
		id = gpu_surface_drawing(&ctx, "inset", layout_style(height=50))
		if gpu_surface_drawing_begin(&ctx, id) {
			gpu_surface_drawing_inset_push(&ctx, 8, 4)
			gpu_surface_drawing_clip_push(&ctx, {0, 0, 1, 1})
			gpu_surface_drawing_transform_push(&ctx, {0.5, 0}, {0.5, 1})
			gpu_surface_drawing_rect(&ctx, {0, 0, 2, 2}, WHITE)
			gpu_surface_drawing_transform_pop(&ctx)
			gpu_surface_drawing_clip_pop(&ctx)
			gpu_surface_drawing_transform_pop(&ctx)
		}
		gpu_surface_drawing_end(&ctx)
		container_end(&ctx)
		end_frame(&ctx)
		return
	}
	id := describe(&rt)
	testing.expect_value(t, rt.nodes[id].surface_rectangles[0].bounds, Rect{100, 4, 92, 42})
	runtime_set_viewport(&rt, Rect{0, 0, 400, 100})
	invalidate_root(&rt, "resized")
	_ = describe(&rt)
	testing.expect_value(t, rt.nodes[id].surface_rectangles[0].bounds, Rect{200, 4, 192, 42})
	testing.expect(t, !rt.hard_error, rt.diagnostic)
}

@(private="file")
Wave :: struct { peaks: [][2]i16, start, span, width, scale: f32, style: GPU_Surface_Waveform_Style }

@(private="file")
describe_wave :: proc(rt: ^Runtime, w: Wave) -> ^Node {
	invalidate_root(rt, "test")
	ctx, _ := begin_frame(rt)
	container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
	id := gpu_surface_drawing(&ctx, "wave", layout_style(width=w.width, height=100), w.scale)
	if gpu_surface_drawing_begin(&ctx, id) {
		gpu_surface_drawing_waveform(&ctx, w.peaks, w.start, w.span, WHITE, 1, w.style)
		gpu_surface_drawing_end(&ctx)
	}
	container_end(&ctx)
	end_frame(&ctx)
	return rt.nodes[id]
}

// At every width and display scale there is a column for each physical pixel,
// each begins where the last ended, and a single loud sample is in one of them.
@(test)
test_waveform_fills_every_physical_pixel :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 4000, 200})
	defer destroy_runtime(&rt)
	peaks := make([][2]i16, 65_536)
	defer delete(peaks)
	peaks[40_001] = {-32767, 32767}
	for width in ([?]f32{360, 1280, 1920, 3840}) {
		for scale in ([?]f32{1, 1.25, 1.5, 2}) {
			node := describe_wave(&rt, {peaks, 0, 1, width, scale, .Continuous})
			testing.expectf(t, len(node.surface_rectangles) == int(width*scale+0.01), "%v at %v: %d columns", width, scale, len(node.surface_rectangles))
			loud := 0
			for column, i in node.surface_rectangles {
				if i > 0 {
					last := node.surface_rectangles[i-1].bounds
					testing.expectf(t, abs(column.bounds.x-last.x-last.w) < 0.001, "%v at %v: a gap before column %d", width, scale, i)
				}
				if column.bounds.y < 0.01 && column.bounds.h > 99.9 { loud += 1 }
			}
			testing.expectf(t, loud == 1, "%v at %v: %d loud columns", width, scale, loud)
			testing.expect(t, !rt.hard_error, rt.diagnostic)
		}
	}
}

@(test)
test_waveform_columns_meet_where_the_signal_jumps :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 200})
	defer destroy_runtime(&rt)
	peaks := make([][2]i16, 4000)
	defer delete(peaks)
	for &p, i in peaks { p = {8000, 9000} if (i/40)%2 == 0 else {-9000, -8000} }
	node := describe_wave(&rt, {peaks, 0, 1, 200, 1, .Continuous})
	for i in 1..<len(node.surface_rectangles) {
		a, b := node.surface_rectangles[i-1].bounds, node.surface_rectangles[i].bounds
		testing.expectf(t, a.y <= b.y+b.h+0.01 && b.y <= a.y+a.h+0.01, "columns %d and %d are apart: %v %v", i-1, i, a, b)
	}
	// Positive and negative are kept apart: this one never goes below the middle.
	first := node.surface_rectangles[0].bounds
	testing.expect(t, first.y+first.h < 50, "the first column is above the middle")
}

@(test)
test_waveform_joins_samples_but_not_an_envelope :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 200})
	defer destroy_runtime(&rt)
	samples: [8][2]i16
	for &s, i in samples { v := i16(i*4000-16000); s = {v, v} }
	node := describe_wave(&rt, {samples[:], 0, 1, 320, 1, .Continuous})
	testing.expect_value(t, len(node.surface_rectangles), 0)
	if testing.expect_value(t, len(node.surface_segments), 7) {
		testing.expect(t, abs(node.surface_segments[0].start.x-20) < 0.01, "a sample is in the middle of its share")
	}
	// Part of the way through, the line runs on to both edges.
	node = describe_wave(&rt, {samples[:], 0.25, 0.5, 320, 1, .Continuous})
	from, to := f32(1000), f32(-1000)
	for s in node.surface_segments { from, to = min(from, s.start.x), max(to, s.end.x) }
	for triangle in rt.gpu_surface_drawings[node.id].triangles { for p in triangle.points { from, to = min(from, p.x), max(to, p.x) } }
	testing.expectf(t, abs(from) < 0.01 && abs(to-320) < 0.01, "it runs from %v to %v", from, to)

	samples[3] = {-20000, 20000}
	node = describe_wave(&rt, {samples[:], 0, 1, 320, 1, .Continuous})
	testing.expect_value(t, len(node.surface_segments), 0)
	testing.expect_value(t, len(node.surface_rectangles), 320)

	node = describe_wave(&rt, {samples[:], 0, 1, 320, 1, .Bars})
	testing.expect_value(t, len(node.surface_segments), 8)
}

// Moving a window to a denser display changes nothing but the scale.
@(test)
test_waveform_follows_the_display_scale :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 200})
	defer destroy_runtime(&rt)
	peaks := make([][2]i16, 4000)
	defer delete(peaks)
	testing.expect_value(t, len(describe_wave(&rt, {peaks, 0, 1, 200, 1, .Continuous}).surface_rectangles), 200)
	node := describe_wave(&rt, {peaks, 0, 1, 200, 2, .Continuous})
	testing.expect_value(t, len(node.surface_rectangles), 400)
	before := node.surface_payload_revision
	testing.expect_value(t, describe_wave(&rt, {peaks, 0, 1, 200, 2, .Continuous}).surface_payload_revision, before)
}

// A drawing that never stays the same for long must not hold on to more and more.
@(test)
test_drawing_memory_is_bounded :: proc(t: ^testing.T) {
	stats: Runtime_Allocation_Stats
	rt := new_runtime({0, 0, 100, 100}, config=Runtime_Config{allocation_stats=&stats})
	defer destroy_runtime(&rt)
	peaks: [512][2]i16
	early: i64
	for frame in 0..<6000 {
		invalidate_root(&rt, "drawing memory")
		ctx, build := begin_frame(&rt)
		if !testing.expect(t, build) { return }
		container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
		node := gpu_surface_drawing(&ctx, "canvas", layout_style(height=50))
		if gpu_surface_drawing_begin(&ctx, node) {
			for &p, i in peaks { v := i16((frame*31+i*97)%30000); p = {-v, v} }
			gpu_surface_drawing_clip_push(&ctx, {0, 0, 0.5+f32(frame%50)/100, 1})
			gpu_surface_drawing_waveform(&ctx, peaks[:1+frame%512], 0, 1, WHITE, 1)
			for i in 0..<frame%100 { gpu_surface_drawing_circle(&ctx, {f32(i)/100, 0.5}, 3, WHITE) }
			gpu_surface_drawing_clip_pop(&ctx)
			gpu_surface_drawing_end(&ctx)
		}
		container_end(&ctx)
		end_frame(&ctx)
		free_all(context.temp_allocator)
		if frame == 1000 { early = stats.persistent_requested_bytes_live }
	}
	testing.expectf(t, stats.persistent_requested_bytes_live <= early, "%d bytes after 1000 descriptions, %d after 6000",
		early, stats.persistent_requested_bytes_live)
}

@(test)
test_gradient_shades_by_position_and_keeps_the_area :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 200})
	defer destroy_runtime(&rt)
	RED, BLUE :: Color{1, 0, 0, 1}, Color{0, 0, 1, 0.5}
	id := one_canvas(&rt, proc(ctx: ^UI) {
		gpu_surface_drawing_gradient_push(ctx, {0, 0.2}, {0, 0.8}, {RED, WHITE, BLUE})
		gpu_surface_drawing_rect(ctx, {0.1, 0, 0.5, 1}, WHITE)
		gpu_surface_drawing_line(ctx, {0.8, 0}, {0.8, 1}, 4, WHITE)
		gpu_surface_drawing_circle(ctx, {0.5, 0.5}, 40, WHITE)
		gpu_surface_drawing_gradient_pop(ctx)
		gpu_surface_drawing_rect(ctx, {0, 0, 0.1, 0.1}, WHITE)
	})
	node, drawing := rt.nodes[id], rt.gpu_surface_drawings[id]
	// Only what was drawn after the pop is flat.
	testing.expect_value(t, len(node.surface_rectangles), 1)
	testing.expect_value(t, len(node.surface_segments)+len(node.surface_circles), 0)
	area: f32
	for triangle in drawing.triangles {
		p := triangle.points
		area += abs((p[1].x-p[0].x)*(p[2].y-p[0].y)-(p[2].x-p[0].x)*(p[1].y-p[0].y))/2
		for q, i in p {
			at := clamp((q.y-20)/60, 0, 1)*2
			want := color_mix(RED, WHITE, at) if at <= 1 else color_mix(WHITE, BLUE, at-1)
			got := triangle.colors[i]
			testing.expectf(t, abs(got.r-want.r) < 0.001 && abs(got.g-want.g) < 0.001 && abs(got.b-want.b) < 0.001 && abs(got.a-want.a) < 0.001,
				"at %v the color is %v and not %v", q, got, want)
		}
	}
	circle := f32(GPU_SURFACE_CIRCLE_SEGMENTS)*0.5*1600*0.38268343 // a regular 16-gon
	testing.expectf(t, abs(area-(5000+400+circle)) < 1, "shaded area is %v", area)
}

@(test)
test_gradient_and_glow_give_way_to_accessibility :: proc(t: ^testing.T) {
	Case :: struct { preferences: Accessibility_Appearance_Preferences, solid, faded, glow: bool }
	for c in ([?]Case{
		{{}, true, true, true},
		{{reduce_transparency=true}, true, false, false},
		{{increased_contrast=true}, false, false, false},
	}) {
		rt := new_runtime(Rect{0, 0, 200, 200})
		defer destroy_runtime(&rt)
		_ = style_root_accessibility_set(&rt, c.preferences)
		solid := one_canvas(&rt, proc(ctx: ^UI) {
			gpu_surface_drawing_gradient_push(ctx, {0, 0}, {1, 0}, {WHITE, {0.5, 0.5, 0.5, 1}})
			gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE)
			gpu_surface_drawing_gradient_pop(ctx)
		})
		testing.expect_value(t, len(rt.gpu_surface_drawings[solid].triangles) > 0, c.solid)
		testing.expect_value(t, len(rt.nodes[solid].surface_rectangles) == 1, !c.solid)
		faded := one_canvas(&rt, proc(ctx: ^UI) {
			gpu_surface_drawing_gradient_push(ctx, {0, 0}, {1, 0}, {WHITE, {1, 1, 1, 0}})
			gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE)
			gpu_surface_drawing_gradient_pop(ctx)
		})
		testing.expect_value(t, len(rt.gpu_surface_drawings[faded].triangles) > 0, c.faded)
		glow := one_canvas(&rt, proc(ctx: ^UI) { gpu_surface_drawing_glow(ctx, {0.5, 0.5}, 30, WHITE) })
		testing.expect_value(t, len(rt.gpu_surface_drawings[glow].triangles) > 0, c.glow)
	}
}

@(test)
test_glow_is_cut_by_clips_and_canvas :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 200})
	defer destroy_runtime(&rt)
	id := one_canvas(&rt, proc(ctx: ^UI) {
		gpu_surface_drawing_clip_push(ctx, {0, 0, 0.5, 1})
		gpu_surface_drawing_glow(ctx, {0.5, 0}, 40, WHITE)
		gpu_surface_drawing_clip_pop(ctx)
	})
	drawing := rt.gpu_surface_drawings[id]
	area: f32
	for triangle in drawing.triangles {
		p := triangle.points
		area += abs((p[1].x-p[0].x)*(p[2].y-p[0].y)-(p[2].x-p[0].x)*(p[1].y-p[0].y))/2
		for q, i in p {
			testing.expect(t, q.x <= 50.001 && q.y >= -0.001)
			testing.expect(t, triangle.colors[i].a >= 0 && triangle.colors[i].a <= 1)
		}
	}
	quarter := f32(8*0.5*1600*0.19509032) // of a regular 32-gon
	testing.expectf(t, abs(area-quarter) < 0.5, "glow area is %v and not %v", area, quarter)
}

@(test)
test_gradient_misuse_is_reported_and_draws_flat :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 200})
	defer destroy_runtime(&rt)
	id := one_canvas(&rt, proc(ctx: ^UI) {
		gpu_surface_drawing_gradient_push(ctx, {0, 0}, {1, 0}, {WHITE})
		gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE)
		gpu_surface_drawing_gradient_pop(ctx)
		// No direction: flat, as before a canvas has its size.
		gpu_surface_drawing_gradient_push(ctx, {0.5, 0.5}, {0.5, 0.5}, {WHITE, WHITE})
		gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE)
	})
	testing.expect_value(t, len(rt.nodes[id].surface_rectangles), 2)
	testing.expect(t, strings.contains(rt.diagnostic, "gradient"))
	settled := one_canvas(&rt, proc(ctx: ^UI) { gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE) })
	testing.expect_value(t, len(rt.nodes[settled].surface_rectangles), 1)
}

// The longest waveform fits its budget in a gradient that cuts each column.
@(test)
test_waveform_in_a_gradient_fits_at_every_width :: proc(t: ^testing.T) {
	for width in ([?]f32{300, 3840, 9000}) {
		rt := new_runtime(Rect{0, 0, width, 100})
		defer destroy_runtime(&rt)
		ctx, _ := begin_frame(&rt)
		container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
		id := gpu_surface_drawing(&ctx, "wave", layout_style(width=width, height=100))
		if gpu_surface_drawing_begin(&ctx, id) {
			gpu_surface_drawing_gradient_push(&ctx, {0, 0}, {0, 1}, {WHITE, {0.5, 0.5, 0.5, 1}, WHITE})
			gpu_surface_drawing_gradient_push(&ctx, {0, 0}, {0.02, 0}, {{1, 1, 1, 0}, WHITE})
			peaks := make([][2]i16, 20_000, context.temp_allocator)
			for &p in peaks { p = {-20_000, 20_000} }
			gpu_surface_drawing_waveform(&ctx, peaks, 0, 1, WHITE, 1, .Continuous)
			gpu_surface_drawing_gradient_pop(&ctx)
			gpu_surface_drawing_gradient_pop(&ctx)
			gpu_surface_drawing_end(&ctx)
		}
		container_end(&ctx)
		end_frame(&ctx)
		drawing := rt.gpu_surface_drawings[id]
		testing.expectf(t, len(drawing.triangles) >= 4*min(int(width), 4096), "%v wide: %d triangles", width, len(drawing.triangles))
		testing.expectf(t, len(rt.diagnostic) == 0, "%v wide: %s", width, rt.diagnostic)
		// The edge fades in from nothing, and the middle is darker than the tips.
		testing.expect(t, drawing.triangles[0].colors[0].a < 0.01)
		last := drawing.triangles[len(drawing.triangles)-1]
		testing.expect(t, last.colors[0].r < last.colors[2].r)
	}
}
