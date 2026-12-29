#+build !js
package alicorn

import "core:slice"
import "core:strings"
import "core:testing"

@(private="file")
Mutation :: enum { None, Bar_Height, Peak, Color, Clip, Transform, Order, Added_Command, Hidden, Plain_Surface }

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
	gpu_surface_drawing_waveform(ctx, peaks[:], 0, 1, WHITE, 1)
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
		for mutation in ([?]Mutation{.Bar_Height, .Peak, .Color, .Clip, .Transform, .Order, .Added_Command}) {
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
	testing.expect_value(t, report.findings[0].command_index, 1)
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
