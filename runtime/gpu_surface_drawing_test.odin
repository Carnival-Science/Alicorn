#+build !js
package alicorn

import "core:math"
import "core:slice"
import "core:strings"
import "core:testing"

@(private="file")
Mutation :: enum { None, Bar_Height, Peak, Color, Clip, Transform, Order, Added_Command, Hidden, Plain_Surface, Waveform_Style, Gradient, Gradient_Outside, Glow, Corner, Arc }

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
	gpu_surface_drawing_polyline(ctx, {{0.8, 0.1}, {0.9, m == .Corner ? 0.6 : 0.5}, {0.8, 0.9}}, 1, WHITE)
	gpu_surface_drawing_arc(ctx, {0.8, 0.5}, 9, 0, m == .Arc ? 2.1 : 2, WHITE, 1)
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
		for mutation in ([?]Mutation{.Bar_Height, .Peak, .Color, .Clip, .Transform, .Order, .Added_Command, .Waveform_Style, .Gradient, .Gradient_Outside, .Glow, .Corner, .Arc}) {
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

@(private="file")
has_corner :: proc(rt: ^Runtime, id: Node_ID, x, y: f32) -> bool {
	for v in rt.gpu_surface_drawings[id].vertices { if abs(v.position.x-x) < 0.01 && abs(v.position.y-y) < 0.01 { return true } }
	return false
}

// extent is the rectangle around all that a canvas draws.
@(private="file")
extent :: proc(rt: ^Runtime, id: Node_ID) -> Rect {
	low, high := [2]f32{1e9, 1e9}, [2]f32{-1e9, -1e9}
	for v in rt.gpu_surface_drawings[id].vertices {
		low = {min(low.x, v.position.x), min(low.y, v.position.y)}
		high = {max(high.x, v.position.x), max(high.y, v.position.y)}
	}
	return {low.x, low.y, high.x-low.x, high.y-low.y}
}

// weight is how much the triangles cover, less where they fade. Dots, whose
// coverage is in a texture, are left out.
@(private="file")
weight :: proc(vertices: []GPU_Surface_Drawing_Vertex) -> (sum: f32) {
	for i := 0; i < len(vertices); i += 3 {
		a, b, c := vertices[i], vertices[i+1], vertices[i+2]
		if a.uv != {0.5, 0.5} { continue }
		p, q := b.position-a.position, c.position-a.position
		sum += abs(p.x*q.y-q.x*p.y)/2*(a.color.a+b.color.a+c.color.a)/3
	}
	return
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
	testing.expect(t, has_corner(&rt, s.node, 199, 0) && has_corner(&rt, s.node, 201, 0), "the line is not in the middle")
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
	testing.expect(t, has_corner(&rt, s.node, 99, 45), "the line has its old length")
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
	for v in rt.gpu_surface_drawings[id].vertices {
		p := v.position
		testing.expect(t, p.x >= 24.999 && p.x <= 75.001 && p.y >= 24.999 && p.y <= 75.001, "drew outside its clip")
	}
	// A 6-wide diagonal through a 50 square loses a corner at each end. Half of a
	// circle of radius 10, and a quarter of the square.
	want := f32(6*70.7107-18+157.08+625)
	area := weight(rt.gpu_surface_drawings[id].vertices[:])
	testing.expectf(t, abs(area-want) < 2, "clipped area is %v and not %v", area, want)
}

@(test)
test_drawing_overflow_and_invalid_values :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 200})
	defer destroy_runtime(&rt)
	id := one_canvas(&rt, proc(ctx: ^UI) {
		zero: f32
		gpu_surface_drawing_line(ctx, {zero/zero, 0}, {1, 1}, 1, WHITE)
		for i in 0..<GPU_SURFACE_DRAWING_MAX_VERTICES/6+50 {
			gpu_surface_drawing_rect(ctx, {0, 0, 1, f32(i%1999+1)/2000}, WHITE)
		}
	})
	testing.expect_value(t, len(rt.gpu_surface_drawings[id].vertices), GPU_SURFACE_DRAWING_MAX_VERTICES/6*6)
	testing.expect_value(t, rt.stats.surface_geometry_overflow_rejections, 1)
	for part in ([]string{"canvas \"one\"", "gpu_surface_drawing_test.odin:", "needs 262440 vertices", "can hold 262144",
		"Dropped primitives: 50, starting in command 43690: rectangle"}) {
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
		for i in 0..<10_000 { gpu_surface_drawing_circle(ctx, {f32(i)/10_000, 0.5}, 2, WHITE) }
	})
	testing.expect_value(t, len(rt.gpu_surface_drawings[id].vertices), 10_000*6)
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
	testing.expect_value(t, extent(&rt, id), Rect{100, 4, 92, 42})
	runtime_set_viewport(&rt, Rect{0, 0, 400, 100})
	invalidate_root(&rt, "resized")
	_ = describe(&rt)
	testing.expect_value(t, extent(&rt, id), Rect{200, 4, 192, 42})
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

// At every width and display scale a silent sound is one even line without a gap,
// and a single loud sample in it fills one column to its full height.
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
			line := math.floor(scale+0.5)
			want := (width*scale-1)*line+100*scale
			got := weight(rt.gpu_surface_drawings[node.id].vertices[:])*scale*scale
			testing.expectf(t, abs(got-want) < 0.5, "%v at %v: covers %v pixels and not %v", width, scale, got, want)
			across := extent(&rt, node.id)
			testing.expect(t, across.x == 0 && abs(across.w-width) < 0.01)
			testing.expect(t, !rt.hard_error, rt.diagnostic)
		}
	}
}

@(test)
test_waveform_joins_samples_but_not_an_envelope :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 200})
	defer destroy_runtime(&rt)
	samples: [8][2]i16
	for &s, i in samples { v := i16(i*4000-16000); s = {v, v} }
	node := describe_wave(&rt, {samples[:], 0, 1, 320, 1, .Continuous})
	// One straight stroke, from the middle of the first share to that of the last.
	line := rt.gpu_surface_drawings[node.id].vertices[:]
	long := math.sqrt(f32(280*280)+math.pow(f32(28000)/32767*50, 2))
	testing.expectf(t, abs(weight(line)-long) < 1, "it covers %v and not %v", weight(line), long)
	testing.expect(t, abs(extent(&rt, node.id).x-19.5) < 0.6, "a sample is in the middle of its share")
	// Part of the way through, the line runs on to both edges.
	node = describe_wave(&rt, {samples[:], 0.25, 0.5, 320, 1, .Continuous})
	across := extent(&rt, node.id)
	testing.expectf(t, abs(across.x) < 0.01 && abs(across.x+across.w-321) < 1.01, "it runs from %v to %v", across.x, across.x+across.w)

	samples[3] = {-20000, 20000}
	node = describe_wave(&rt, {samples[:], 0, 1, 320, 1, .Continuous})
	across = extent(&rt, node.id)
	testing.expect(t, across.x == 0 && across.w == 320, "an envelope fills its width")

	node = describe_wave(&rt, {samples[:], 0, 1, 320, 1, .Bars})
	testing.expect_value(t, len(rt.gpu_surface_drawings[node.id].vertices), 7*6) // one of them is silent
}

// Bars are all alike: whole pixels, the same width, and the same gap.
@(test)
test_waveform_bars_are_even :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 200})
	defer destroy_runtime(&rt)
	peaks: [40][2]i16
	for &p, i in peaks { p = {i16(-i*800), i16(i*800)} }
	for scale in ([?]f32{1, 1.25, 1.5, 1.75, 2, 3}) {
		for width in ([?]f32{60, 100, 130, 317}) {
			node := describe_wave(&rt, {peaks[:], 0, 1, width, scale, .Bars})
			bars := rt.gpu_surface_drawings[node.id].vertices[:]
			pitch: f32
			for i := 0; i < len(bars); i += 6 {
				left, right := bars[i].position.x*scale, bars[i+1].position.x*scale
				testing.expectf(t, abs(left-math.round(left)) < 0.01 && abs(right-left-max(1, math.floor(scale+0.5))) < 0.01, "%v at %v: a bar from %v to %v", width, scale, left, right)
				if i == 0 { continue }
				step := left-bars[i-6].position.x*scale
				if pitch == 0 { pitch = step }
				testing.expectf(t, abs(step-pitch) < 0.01, "%v at %v: steps of %v and %v", width, scale, pitch, step)
			}
			testing.expectf(t, width*scale-bars[len(bars)-5].position.x*scale < 2*pitch, "%v at %v: room left over", width, scale)
		}
	}
}

// Silence between two sounds is empty, and the least sound is not.
@(test)
test_waveform_bars_leave_silence_empty :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 200})
	defer destroy_runtime(&rt)
	peaks: [30][2]i16
	for &p, i in peaks { if i < 10 { p = {-9000, 9000} } else if i >= 20 { p = {-1, 0} } }
	node := describe_wave(&rt, {peaks[:], 0, 1, 90, 1, .Bars})
	bars := rt.gpu_surface_drawings[node.id].vertices[:]
	testing.expectf(t, len(bars) == 20*6, "%v bars", len(bars)/6)
	for v in bars { testing.expectf(t, v.position.x <= 31 || v.position.x >= 59, "a bar at %v", v.position.x) }
}

// Moving a window to a denser display changes nothing but the scale.
@(test)
test_waveform_follows_the_display_scale :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 200})
	defer destroy_runtime(&rt)
	peaks := make([][2]i16, 4000)
	defer delete(peaks)
	node := describe_wave(&rt, {peaks, 0, 1, 200, 1, .Continuous})
	before := node.surface_payload_revision
	node = describe_wave(&rt, {peaks, 0, 1, 200, 2, .Continuous})
	testing.expect(t, node.surface_payload_revision > before)
	before = node.surface_payload_revision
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
	vertices := rt.gpu_surface_drawings[id].vertices[:]
	// Only what was drawn after the pop is flat.
	flat := vertices[len(vertices)-6:]
	for v in flat { testing.expect_value(t, v.color, WHITE) }
	shaded := make([]GPU_Surface_Drawing_Vertex, len(vertices)-6, context.temp_allocator)
	for v, i in vertices[:len(vertices)-6] {
		at := clamp((v.position.y-20)/60, 0, 1)*2
		want := color_mix(RED, WHITE, at) if at <= 1 else color_mix(WHITE, BLUE, at-1)
		got := v.color
		testing.expectf(t, abs(got.r-want.r) < 0.001 && abs(got.g-want.g) < 0.001 && abs(got.b-want.b) < 0.001 &&
			(got.a == 0 || abs(got.a-want.a) < 0.001), "at %v the color is %v and not %v", v.position, got, want)
		shaded[i] = v
		shaded[i].color.a /= want.a
	}
	// What reaches the end of the canvas goes a pixel past it.
	want := f32(50*101+4*101+math.PI*1600)
	testing.expectf(t, abs(weight(shaded)-want) < 3, "shaded area is %v and not %v", weight(shaded), want)
}

@(test)
test_gradient_and_glow_give_way_to_accessibility :: proc(t: ^testing.T) {
	shaded :: proc(rt: ^Runtime, id: Node_ID) -> bool {
		vertices := rt.gpu_surface_drawings[id].vertices[:]
		for v in vertices { if v.color != vertices[0].color { return true } }
		return false
	}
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
		testing.expect_value(t, shaded(&rt, solid), c.solid)
		faded := one_canvas(&rt, proc(ctx: ^UI) {
			gpu_surface_drawing_gradient_push(ctx, {0, 0}, {1, 0}, {WHITE, {1, 1, 1, 0}})
			gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE)
			gpu_surface_drawing_gradient_pop(ctx)
		})
		testing.expect_value(t, shaded(&rt, faded), c.faded)
		glow := one_canvas(&rt, proc(ctx: ^UI) { gpu_surface_drawing_glow(ctx, {0.5, 0.5}, 30, WHITE) })
		testing.expect_value(t, len(rt.gpu_surface_drawings[glow].vertices) > 0, c.glow)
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
	area: f32
	vertices := rt.gpu_surface_drawings[id].vertices[:]
	for &v in vertices {
		testing.expect(t, v.position.x <= 50.001 && v.position.y >= -0.001)
		testing.expect(t, v.color.a >= 0 && v.color.a <= 1)
		v.color.a = 1
	}
	area = weight(vertices)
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
	testing.expect_value(t, len(rt.gpu_surface_drawings[id].vertices), 12)
	testing.expect(t, strings.contains(rt.diagnostic, "gradient"))
	settled := one_canvas(&rt, proc(ctx: ^UI) { gpu_surface_drawing_rect(ctx, {0, 0, 1, 1}, WHITE) })
	testing.expect_value(t, len(rt.gpu_surface_drawings[settled].vertices), 6)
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
			for &p, i in peaks { p = {i16(-20_000-(i*37)%900), i16(20_000+(i*53)%900)} }
			gpu_surface_drawing_waveform(&ctx, peaks, 0, 1, WHITE, 1, .Continuous)
			gpu_surface_drawing_gradient_pop(&ctx)
			gpu_surface_drawing_gradient_pop(&ctx)
			gpu_surface_drawing_end(&ctx)
		}
		container_end(&ctx)
		end_frame(&ctx)
		testing.expectf(t, len(rt.diagnostic) == 0, "%v wide: %s", width, rt.diagnostic)
		// The edge fades in from nothing, and the middle is darker than the tips.
		middle, tip := f32(1), f32(0)
		for v in rt.gpu_surface_drawings[id].vertices {
			if v.position.x == 0 { testing.expect(t, v.color.a < 0.01) }
			if v.position.x > width/2 { middle, tip = min(middle, v.color.r), max(tip, v.color.r) }
		}
		testing.expect(t, middle < 0.52 && tip > 0.7)
	}
}
