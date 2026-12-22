package alicorn_sdl_gpu

import "core:testing"
import "core:fmt"
import alicorn "../../runtime"
import cpu_renderer "../../renderer/cpu"
import "vendor:sdl3"

@(test)
test_backend_neutral_vertex_keeps_nine_float_layout :: proc(t: ^testing.T) {
	testing.expect(t, size_of(cpu_renderer.Vertex) == 36,
		"the shared CPU vertex must retain the 36-byte position/color/UV layout consumed by the current GPU pipeline")
}

@(test)
test_solid_gradient_cache_allocator_outlives_swapped_runtime :: proc(t: ^testing.T) {
	gradient := alicorn.Issue248_Linear_Gradient{axis=.Horizontal, count=2}
	gradient.stops[0] = {0, alicorn.Color{0.1, 0.2, 0.3, 1}}
	gradient.stops[1] = {1, alicorn.Color{0.8, 0.7, 0.6, 1}}
	first_runtime := alicorn.new_runtime({0, 0, 100, 80})
	renderer := Native_Solid_Renderer{
		runtime=&first_runtime,
		allocator=context.allocator,
		gradient_pipeline=cast(^sdl3.GPUGraphicsPipeline)(uintptr(1)),
	}
	allocations_before := first_runtime.allocation_stats.persistent_alloc_calls
	first_index := native_solid_gradient_index(&renderer, gradient)
	cache_avoids_runtime_allocator :=
		first_runtime.allocation_stats.persistent_alloc_calls == allocations_before
	alicorn.destroy_runtime(&first_runtime)

	second_runtime := alicorn.new_runtime({0, 0, 100, 80})
	renderer.runtime = &second_runtime
	gradient.stops[1].color = {0.9, 0.2, 0.1, 1}
	second_index := native_solid_gradient_index(&renderer, gradient)
	alicorn.destroy_runtime(&second_runtime)

	// The GPU handles are deliberately nil; this test covers the CPU cache
	// lifetime while exercising the same renderer/runtime reassignment as the
	// offscreen validation fixture.
	renderer.gradient_pipeline = nil
	native_solid_destroy(&renderer)
	testing.expect(t, first_index > 0 && second_index > 0 && cache_avoids_runtime_allocator,
		"renderer-owned gradient tables should remain valid across temporary runtime lifetimes")
}

@(test)
test_solid_gradient_cache_reuses_existing_record_at_capacity :: proc(t: ^testing.T) {
	gradient := alicorn.Issue248_Linear_Gradient{axis=.Horizontal, count=2}
	gradient.stops[0] = {0, alicorn.Color{0.1, 0.2, 0.3, 1}}
	gradient.stops[1] = {1, alicorn.Color{0.8, 0.7, 0.6, 1}}
	record := alicorn.issue248_gradient_gpu_record(gradient)
	records := make([dynamic]alicorn.Issue248_Gradient_GPU_Record, 0,
		alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS, allocator=context.temp_allocator)
	defer delete(records)
	for _ in 0..<alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS { append(&records, {}) }
	records[len(records)-1] = record
	keys := make(map[u64]u32, allocator=context.temp_allocator)
	defer delete(keys)
	keys[alicorn.issue248_gradient_hash(gradient)] = u32(alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS)
	renderer := Native_Solid_Renderer{
		gradient_pipeline=cast(^sdl3.GPUGraphicsPipeline)(uintptr(1)),
		gradient_records=records,
		gradient_keys=keys,
	}
	reused := native_solid_gradient_index(&renderer, gradient)
	new_gradient := gradient
	new_gradient.stops[1].color.r = 0.9
	refused := native_solid_gradient_index(&renderer, new_gradient)
	testing.expect(t, reused == alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS &&
		refused == 0 && len(renderer.gradient_records) == alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS,
		"a full GPU table should reuse an existing immutable record but reject a new definition")
}

gradient_test_color_near :: proc(a, b: [4]f32) -> bool {
	for i in 0..<4 {
		if abs(a[i]-b[i]) > 0.00001 { return false }
	}
	return true
}

@(test)
test_two_stop_gradient_keeps_rect_geometry_and_interpolates_existing_vertex_colors :: proc(t: ^testing.T) {
	vertices := make([dynamic]Native_Text_Vertex, 0, 32, allocator=context.temp_allocator)
	defer delete(vertices)
	start := alicorn.Color{0.2, 0.4, 0.6, 0.5}
	end := alicorn.Color{0.8, 0.2, 0.1, 0.5}
	gradient := alicorn.Surface_Gradient{axis=.Horizontal, end=end}
	cpu_renderer.Append_Material_Surface(
		&vertices, {10, 20, 80, 40}, {10, 20, 80, 40}, start,
		alicorn.STYLE_MATERIAL_FLAT, 0, 0.4, gradient=gradient,
	)
	start_vertex := [4]f32{0.2, 0.4, 0.6, 0.2}
	end_vertex := [4]f32{0.8, 0.2, 0.1, 0.2}
	testing.expect(t, len(vertices) == 6 && cpu_renderer.Material_Vertex_Count(alicorn.STYLE_MATERIAL_FLAT, 0) == 6,
		"a rectangular gradient should reuse the solid surface's six-vertex geometry and draw slot")
	if len(vertices) == 6 {
		testing.expect(t, gradient_test_color_near(vertices[0].color, start_vertex) &&
			gradient_test_color_near(vertices[1].color, end_vertex) &&
			gradient_test_color_near(vertices[2].color, end_vertex) &&
			gradient_test_color_near(vertices[3].color, start_vertex) &&
			gradient_test_color_near(vertices[5].color, start_vertex),
			"horizontal stops should occupy the original left and right bounds and apply command opacity once")
	}
	horizontal_midpoint := cpu_renderer.Gradient_Color_At(start, end, .Horizontal, {10, 20, 80, 40}, 50, 40, 0.4, 1.0/80.0)
	testing.expect(t, gradient_test_color_near(horizontal_midpoint, [4]f32{0.5, 0.3, 0.35, 0.2}),
		"horizontal interpolation should use sRGB-encoded midpoint channels and shared alpha times opacity")

	clear(&vertices)
	vertical := alicorn.Surface_Gradient{axis=.Vertical, end=end}
	cpu_renderer.Append_Gradient_Quad(&vertices, {10, 20, 80, 40}, start, vertical, 0.4)
	testing.expect(t, len(vertices) == 6 && gradient_test_color_near(vertices[0].color, start_vertex) &&
		gradient_test_color_near(vertices[2].color, end_vertex),
		"vertical gradients should place the two stops at the top and bottom edges")
	vertical_midpoint := cpu_renderer.Gradient_Color_At(start, end, .Vertical, {10, 20, 80, 40}, 50, 40, 0.4, 1.0/40.0)
	testing.expect(t, gradient_test_color_near(vertical_midpoint, [4]f32{0.5, 0.3, 0.35, 0.2}),
		"vertical interpolation should share the same sRGB-encoded midpoint contract")
}

@(test)
test_rounded_gradient_preserves_contour_antialias_and_solid_stroke :: proc(t: ^testing.T) {
	vertices := make([dynamic]Native_Text_Vertex, 0, 1024, allocator=context.temp_allocator)
	defer delete(vertices)
	shape := alicorn.surface_shape_rounded_corners({top_left=5, top_right=12, bottom_right=8, bottom_left=3})
	start := alicorn.Color{0.1, 0.2, 0.7, 0.6}
	end := alicorn.Color{0.7, 0.6, 0.1, 0.6}
	stroke := alicorn.Paint_Stroke{color={0.9, 0.3, 0.2, 1}, width=2}
	cpu_renderer.Append_Rounded_Material_Surface(
		&vertices, {10, 20, 80, 40}, {10, 20, 80, 40}, start,
		alicorn.STYLE_MATERIAL_FLAT, 0, 0.5, shape, stroke, .Inside,
		alicorn.Surface_Gradient{axis=.Vertical, end=end},
	)
	fill_vertices := cpu_renderer.ROUNDED_FILL_VERTICES
	expected_total := fill_vertices + cpu_renderer.ROUNDED_RING_VERTICES*3
	testing.expect(t, fill_vertices == 324 && len(vertices) == expected_total &&
		cpu_renderer.Material_Vertex_Count(alicorn.STYLE_MATERIAL_FLAT, 0, shape, stroke) == expected_total,
		"rounded gradients should preserve the per-corner contour, antialias fringe, and independent stroke geometry budget")
	if len(vertices) > fill_vertices {
		stroke_color := [4]f32{0.9, 0.3, 0.2, 0.5}
		testing.expect(t, gradient_test_color_near(vertices[fill_vertices+2].color, stroke_color),
			"a surface stroke should remain a separate solid color instead of inheriting gradient stops")
	}

	clear(&vertices)
	cpu_renderer.Append_Gradient_Quad(&vertices, {0, 0, 0, 20}, start,
		alicorn.Surface_Gradient{axis=.Horizontal, end=end}, 1)
	testing.expect(t, len(vertices) == 0, "zero-area gradients should not emit vertices")
}

@(test)
test_flat_material_stays_one_quad :: proc(t: ^testing.T) {
	vertices := make([dynamic]Native_Text_Vertex, 0, 128, allocator=context.temp_allocator)
	defer delete(vertices)
	cpu_renderer.Append_Material_Surface(
		&vertices,
		alicorn.Rect{10, 20, 100, 40},
		alicorn.Rect{10, 20, 100, 40},
		alicorn.Color{0.4, 0.5, 0.6, 1},
		alicorn.STYLE_MATERIAL_FLAT,
		0,
		1,
	)
	testing.expect(t, len(vertices) == 6, "flat materials should emit exactly the existing solid quad")
	testing.expect(t, cpu_renderer.Material_Vertex_Count(alicorn.STYLE_MATERIAL_FLAT, 0) == 6,
		"flat surfaces should reserve no material geometry")
}

@(test)
test_rectangular_surface_stroke_respects_placement :: proc(t: ^testing.T) {
	base := alicorn.Rect{10, 20, 100, 40}
	fill := alicorn.Color{0.4, 0.5, 0.6, 1}
	border := alicorn.Color{0.1, 0.8, 0.9, 1}
	placements := [3]alicorn.Paint_Stroke_Placement{.Centered, .Inside, .Outside}
	for placement in placements {
		vertices := make([dynamic]Native_Text_Vertex, 0, 40, allocator=context.temp_allocator)
		defer delete(vertices)
		stroke := alicorn.Paint_Stroke{color=border, width=2}
		cpu_renderer.Append_Material_Surface(
			&vertices, base, base, fill, alicorn.STYLE_MATERIAL_FLAT, 0, 1, stroke, placement,
		)
		testing.expect(t, len(vertices) == 30 && cpu_renderer.Material_Vertex_Count(alicorn.STYLE_MATERIAL_FLAT, 0, stroke=stroke) == 30,
			"a rectangular border should emit four bounded quads in addition to the surface fill")
		if len(vertices) != 30 { continue }
		expected_left, expected_top, expected_right, expected_bottom := f32(10), f32(20), f32(110), f32(22)
		if placement == .Centered {
			expected_left, expected_top, expected_right, expected_bottom = 9, 19, 111, 21
		} else if placement == .Outside {
			expected_left, expected_top, expected_right, expected_bottom = 8, 18, 112, 20
		}
		testing.expect(t, vertices[6].position[0] == expected_left && vertices[6].position[1] == expected_top &&
			vertices[8].position[0] == expected_right && vertices[8].position[1] == expected_bottom &&
			vertices[6].color == [4]f32{border.r, border.g, border.b, border.a},
			"the outer edge should follow the selected inside, centered, or outside placement")
	}
}

@(test)
test_outside_rectangle_stroke_keeps_paint_visible_when_surface_is_offscreen :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 100, 60})
	defer alicorn.destroy_runtime(&rt)
	stroke := alicorn.Paint_Stroke{color=alicorn.Color{0.9, 0.2, 0.1, 1}, width=2}
	display := [1]alicorn.Paint_Command{
		alicorn.paint_surface_command(1, {-3, 10, 2, 20}, {0, 0, 100, 60}, {0, 0, 0, 0}, stroke=stroke, stroke_placement=.Outside),
	}
	renderer := Native_Solid_Renderer{
		runtime=&rt,
		vertices=make([dynamic]Native_Text_Vertex, 0, 40, allocator=context.temp_allocator),
		draws=make([dynamic]Native_Solid_Draw, 0, 2, allocator=context.temp_allocator),
		vertex_capacity=40,
	}
	defer delete(renderer.vertices)
	defer delete(renderer.draws)
	testing.expect(t, native_solid_build(&renderer, display[:], 1, 1, 100, 60) && len(renderer.draws) == 1 && renderer.draws[0].vertex_count == 30,
		"a border extending into the viewport must still be submitted when its surface bounds are outside")
	if len(renderer.draws) == 1 {
		testing.expect(t, renderer.draws[0].has_scissor,
			"outside placement should be clipped to the command's resolved clip rectangle")
	}
	max_x: f32 = -100
	for vertex in renderer.vertices { max_x = max(max_x, vertex.position[0]) }
	testing.expect(t, max_x == 1,
		"outside border geometry should retain its extent beyond the offscreen surface bounds")
}

@(test)
test_stroke_culling_accounts_for_nonuniform_dpi_scale :: proc(t: ^testing.T) {
	draw := alicorn.Paint_Command{bounds={-2.5, 10, 1, 20}, clip={0, 0, 100, 60}}
	surface := alicorn.Surface_Paint{
		fill={0.3, 0.4, 0.5, 1},
		stroke=alicorn.Paint_Stroke{color={1, 0, 0, 1}, width=1},
	}
	draw.stroke_placement = .Outside
	visible := cpu_renderer.Solid_Visible_Command(draw, surface, alicorn.STYLE_MATERIAL_FLAT, 1, 2)
	_, _, _, _, intersects := cpu_renderer.Solid_Pixel_Bounds(visible, 1, 2, 100, 120)
	testing.expect(t, intersects,
		"a stroke scaled uniformly to the larger pixel scale should not be culled at the lower-scaled axis")
}

@(test)
test_rounded_surface_antialias_fringe_participates_in_culling :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 100, 60})
	defer alicorn.destroy_runtime(&rt)
	display := [1]alicorn.Paint_Command{
		alicorn.paint_surface_command(
			1,
			{-0.5, 10, 0.4, 24},
			{0, 0, 100, 60},
			{0.3, 0.4, 0.5, 1},
			shape=alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=4},
		),
	}
	renderer := Native_Solid_Renderer{
		runtime=&rt,
		vertices=make([dynamic]Native_Text_Vertex, 0, 512, allocator=context.temp_allocator),
		draws=make([dynamic]Native_Solid_Draw, 0, 2, allocator=context.temp_allocator),
		vertex_capacity=512,
	}
	defer delete(renderer.vertices)
	defer delete(renderer.draws)
	testing.expect(t, native_solid_build(&renderer, display[:], 1, 1, 100, 60) &&
		len(renderer.draws) == 1 && renderer.draws[0].vertex_count == cpu_renderer.ROUNDED_FILL_VERTICES,
		"a rounded surface just outside the viewport should remain visible when its antialias fringe crosses the clip")
}

@(test)
test_rounded_material_uses_bounded_contours_and_scaled_tangents :: proc(t: ^testing.T) {
	shape := alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=6}
	fill := alicorn.Color{0.7, 0.6, 0.5, 1}
	flat_vertices := make([dynamic]Native_Text_Vertex, 0, 512, allocator=context.temp_allocator)
	defer delete(flat_vertices)
	cpu_renderer.Append_Rounded_Material_Surface(
		&flat_vertices, {10, 20, 60, 32}, {10, 20, 60, 32}, fill,
		alicorn.STYLE_MATERIAL_FLAT, 0, 1, shape,
	)
	testing.expect(t, len(flat_vertices) == cpu_renderer.ROUNDED_FILL_VERTICES && len(flat_vertices) == 324,
		"flat rounded surfaces should use a fixed 36-point contour with all four arc endpoints and a one-pixel antialias fringe")
	if len(flat_vertices) == cpu_renderer.ROUNDED_FILL_VERTICES {
		min_x := flat_vertices[0].position[0]
		max_x := min_x
		for vertex in flat_vertices {
			min_x = min(min_x, vertex.position[0])
			max_x = max(max_x, vertex.position[0])
		}
		testing.expect(t, min_x == 9.25 && max_x == 70.75,
			"the antialias fringe should extend a bounded 0.75 physical pixels around the rounded contour")
	}

	material := alicorn.Style_Material{
		kind=.Analytic_Relief, bevel_width=2, bevel_strength=0.8,
		inner_shadow_strength=0.5, outer_shadow_strength=0.6, outer_shadow_radius=4,
	}
	material_vertices := make([dynamic]Native_Text_Vertex, 0, 2048, allocator=context.temp_allocator)
	defer delete(material_vertices)
	expected := cpu_renderer.Material_Vertex_Count(material, 1, shape)
	cpu_renderer.Append_Rounded_Material_Surface(
		&material_vertices, {10, 20, 60, 32}, {6, 16, 68, 40}, fill,
		material, 1, 1, shape,
	)
	testing.expect(t, expected == 1404 && len(material_vertices) == expected && expected <= 1410,
		"rounded analytic relief should use a deterministic bounded mesh for fill, two shadows, bevel, and inner contour")
	if len(material_vertices) == expected {
		testing.expect(t, material_vertices[expected-1].position[2] == 0,
			"curved relief remains optical paint and never changes compositor depth")
	}
	for scale in ([4]f32{1, 1.25, 1.5, 2}) {
		scaled := shape
		scaled.corner_radius *= scale
		testing.expect(t, cpu_renderer.Material_Vertex_Count(material, 1, scaled) == expected,
			"DPI changes contour coordinates without changing the published vertex bound")
	}
}

@(test)
test_per_corner_rounding_uses_each_radius_and_keeps_flat_fast_path :: proc(t: ^testing.T) {
	zero_shape := alicorn.surface_shape_rounded_corners({})
	shape := alicorn.surface_shape_rounded_corners({top_left=3, top_right=8, bottom_right=13, bottom_left=5})
	fill := alicorn.Color{0.7, 0.6, 0.5, 1}
	testing.expect(t, cpu_renderer.Material_Vertex_Count(alicorn.STYLE_MATERIAL_FLAT, 0, zero_shape) == 6 &&
		cpu_renderer.Material_Vertex_Count(alicorn.STYLE_MATERIAL_FLAT, 0, shape) == cpu_renderer.ROUNDED_FILL_VERTICES,
		"zero radii should keep the six-vertex rectangle fast path and any rounded corner should use bounded contour tessellation")
	for mask in 0..<16 {
		radii := alicorn.Surface_Corner_Radii{
			top_left=4 if (mask & 1) != 0 else 0,
			top_right=4 if (mask & 2) != 0 else 0,
			bottom_right=4 if (mask & 4) != 0 else 0,
			bottom_left=4 if (mask & 8) != 0 else 0,
		}
		pattern := alicorn.surface_shape_rounded_corners(radii)
		expected_count := 6 if mask == 0 else cpu_renderer.ROUNDED_FILL_VERTICES
		testing.expect(t, cpu_renderer.Material_Vertex_Count(alicorn.STYLE_MATERIAL_FLAT, 0, pattern) == expected_count,
			"all sixteen zero-or-rounded corner patterns should select a deterministic bounded geometry path")
	}

	vertices := make([dynamic]Native_Text_Vertex, 0, 1024, allocator=context.temp_allocator)
	defer delete(vertices)
	cpu_renderer.Append_Rounded_Material_Surface(
		&vertices, {10, 20, 60, 32}, {10, 20, 60, 32}, alicorn.Color{0.7, 0.6, 0.5, 1},
		alicorn.STYLE_MATERIAL_FLAT, 0, 1, shape,
	)
	point_at := proc(vertices: []Native_Text_Vertex, contour_index: int) -> [2]f32 {
		vertex_index := contour_index*3-1 if contour_index > 0 else 1
		return {vertices[vertex_index].position[0], vertices[vertex_index].position[1]}
	}
	point_matches := proc(actual, expected: [2]f32) -> bool {
		return abs(actual[0]-expected[0]) < 0.001 && abs(actual[1]-expected[1]) < 0.001
	}
	tl_start, tl_end := point_at(vertices[:], 0), point_at(vertices[:], 8)
	tr_start, tr_end := point_at(vertices[:], 9), point_at(vertices[:], 17)
	br_start, br_end := point_at(vertices[:], 18), point_at(vertices[:], 26)
	bl_start, bl_end := point_at(vertices[:], 27), point_at(vertices[:], 35)
	testing.expect(t, len(vertices) == cpu_renderer.ROUNDED_FILL_VERTICES &&
		point_matches(tl_start, [2]f32{10, 23}) && point_matches(tl_end, [2]f32{13, 20}) &&
		point_matches(tr_start, [2]f32{62, 20}) && point_matches(tr_end, [2]f32{70, 28}) &&
		point_matches(br_start, [2]f32{70, 39}) && point_matches(br_end, [2]f32{57, 52}) &&
		point_matches(bl_start, [2]f32{15, 52}) && point_matches(bl_end, [2]f32{10, 47}),
		"the fill contour should place each independently authored radius at its own corner")

	stroke := alicorn.Paint_Stroke{color={0.1, 0.8, 0.9, 1}, width=2}
	material := alicorn.Style_Material{kind=.Analytic_Relief, bevel_width=2, bevel_strength=0.5, inner_shadow_strength=0.3}
	full_vertices := make([dynamic]Native_Text_Vertex, 0, 2048, allocator=context.temp_allocator)
	defer delete(full_vertices)
	expected := cpu_renderer.Material_Vertex_Count(material, 1, shape, stroke)
	cpu_renderer.Append_Rounded_Material_Surface(
		&full_vertices, {10, 20, 60, 32}, {10, 20, 60, 32}, alicorn.Color{0.7, 0.6, 0.5, 1},
		material, 1, 1, shape, stroke, .Outside,
	)
	testing.expect(t, len(full_vertices) == expected,
		"per-corner geometry should preserve the bounded vertex count when relief, AA fringe, and outside stroke are combined")

	rt := alicorn.new_runtime({0, 0, 100, 80})
	defer alicorn.destroy_runtime(&rt)
	rt.semantic_surfaces[1] = alicorn.Semantic_Surface_Style{
		defined=true, role=alicorn.surface_core_color_role(.Surface), shape=shape,
	}
	display := [1]alicorn.Paint_Command{
		alicorn.paint_surface_command(1, {10, 20, 60, 32}, {12, 23, 40, 18}, alicorn.Color{0.7, 0.6, 0.5, 0.7},
			opacity=0.5, shape=shape),
	}
	renderer := Native_Solid_Renderer{
		runtime=&rt,
		vertices=make([dynamic]Native_Text_Vertex, 0, cpu_renderer.ROUNDED_FILL_VERTICES, allocator=context.temp_allocator),
		draws=make([dynamic]Native_Solid_Draw, 0, 1, allocator=context.temp_allocator),
		vertex_capacity=cpu_renderer.ROUNDED_FILL_VERTICES,
	}
	defer delete(renderer.vertices)
	defer delete(renderer.draws)
	for scale in ([4]f32{1, 1.25, 1.5, 2}) {
		target_width := sdl3.Uint32(int(100*scale))
		target_height := sdl3.Uint32(int(80*scale))
		built := native_solid_build(&renderer, display[:], scale, scale, target_width, target_height)
		clip_x0 := cpu_renderer.Pixel_Edge(12, scale)
		clip_y0 := cpu_renderer.Pixel_Edge(23, scale)
		clip_x1 := cpu_renderer.Pixel_Edge(52, scale)
		clip_y1 := cpu_renderer.Pixel_Edge(41, scale)
		expected_base_x := f32(cpu_renderer.Pixel_Edge(10, scale))
		expected_base_y := f32(cpu_renderer.Pixel_Edge(20, scale))
		testing.expect(t, built && len(renderer.draws) == 1 && renderer.draws[0].vertex_count == cpu_renderer.ROUNDED_FILL_VERTICES &&
			abs(renderer.vertices[1].position[0]-expected_base_x) < 0.001 &&
			abs(renderer.vertices[1].position[1]-(expected_base_y+3*scale)) < 0.001 &&
			abs(renderer.vertices[1].color[3]-0.35) < 0.001 &&
			renderer.draws[0].has_scissor && int(renderer.draws[0].scissor.x) == clip_x0 &&
			int(renderer.draws[0].scissor.y) == clip_y0 && int(renderer.draws[0].scissor.w) == clip_x1-clip_x0 &&
			int(renderer.draws[0].scissor.h) == clip_y1-clip_y0,
			fmt.tprintf("the solid renderer should preserve asymmetric radii, translucent fill, and clipping at %.2f DPI", scale))
	}
}

@(test)
test_rounded_surface_clips_by_scissor_without_rounding_the_clip_edge :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 100, 60})
	defer alicorn.destroy_runtime(&rt)
	shape := alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=6}
	display := [1]alicorn.Paint_Command{
		alicorn.paint_surface_command(1, {10, 10, 40, 24}, {0, 0, 20, 40}, {0.5, 0.4, 0.3, 1}, shape=shape),
	}
	renderer := Native_Solid_Renderer{
		runtime=&rt,
		vertices=make([dynamic]Native_Text_Vertex, 0, 512, allocator=context.temp_allocator),
		draws=make([dynamic]Native_Solid_Draw, 0, 2, allocator=context.temp_allocator),
		vertex_capacity=512,
	}
	defer delete(renderer.vertices)
	defer delete(renderer.draws)
	testing.expect(t, native_solid_build(&renderer, display[:], 1, 1, 100, 60),
		"rounded surface expansion should build under a partial parent clip")
	if len(renderer.draws) != 1 { testing.expect(t, false, "the rounded surface should retain one ordered draw slot"); return }
	draw := renderer.draws[0]
	testing.expect(t, draw.has_scissor && draw.scissor.x == 0 && draw.scissor.y == 0 && draw.scissor.w == 20 && draw.scissor.h == 40,
		"the parent clip should become a rectangular GPU scissor independent of the rounded contour")
	max_x := f32(0)
	for vertex in renderer.vertices { max_x = max(max_x, vertex.position[0]) }
	testing.expect(t, max_x > 20 && draw.vertex_count == cpu_renderer.ROUNDED_FILL_VERTICES,
		"the original shape mesh must extend beyond the clip so clipping cannot introduce a false curved edge")

	clear(&renderer.vertices)
	clear(&renderer.draws)
	display[0] = alicorn.paint_surface_command(1, {10, 10, 40, 24}, {0, 0, 100, 60}, {0.5, 0.4, 0.3, 1}, shape=alicorn.Surface_Shape{kind=.Rounded_Rectangle})
	testing.expect(t, native_solid_build(&renderer, display[:], 1, 1, 100, 60) && len(renderer.vertices) == 6,
		"a rounded shape with radius zero should use the exact rectangular fast path")
}

@(test)
test_analytic_relief_emits_only_bounded_local_geometry :: proc(t: ^testing.T) {
	material := alicorn.Style_Material{
		kind=.Analytic_Relief,
		bevel_width=2,
		bevel_strength=0.2,
		inner_shadow_strength=0.1,
		outer_shadow_strength=0.2,
		outer_shadow_radius=4,
	}
	vertices := make([dynamic]Native_Text_Vertex, 0, 128, allocator=context.temp_allocator)
	defer delete(vertices)
	cpu_renderer.Append_Material_Surface(
		&vertices,
		alicorn.Rect{20, 30, 80, 40},
		alicorn.Rect{16, 26, 88, 48},
		alicorn.Color{0.7, 0.6, 0.5, 1},
		material,
		1,
		1,
	)
	expected := cpu_renderer.Material_Vertex_Count(material, 1)
	testing.expect(t, len(vertices) == expected && expected == 66,
		"analytic relief should emit one fill, two shadow layers, four bevel edges, and four inner-shadow edges")
	testing.expect(t, vertices[0].position[0] == 16 && vertices[0].position[1] == 26,
		"first shadow layer should use the caller-clipped shadow bounds")
	flat_height_count := cpu_renderer.Material_Vertex_Count(material, 0)
	testing.expect(t, flat_height_count == 6, "zero optical height should use the flat rendering path")
	recessed_vertex_count := cpu_renderer.Material_Vertex_Count(material, -1)
	testing.expect(t, recessed_vertex_count == 54,
		"recessed surfaces should use inner shading and bevel but should not cast an outer shadow")
}

@(test)
test_analytic_relief_has_directional_signed_and_height_scaled_shading :: proc(t: ^testing.T) {
	material := alicorn.Style_Material{kind=.Analytic_Relief, bevel_width=2, bevel_strength=0.8, inner_shadow_strength=0.5}
	fill := alicorn.Color{0.7, 0.6, 0.5, 1}
	vertices := make([dynamic]Native_Text_Vertex, 0, 128, allocator=context.temp_allocator)
	defer delete(vertices)

	cpu_renderer.Append_Material_Surface(&vertices, {10, 20, 80, 40}, {10, 20, 80, 40}, fill, material, 1, 1)
	raised := make([]Native_Text_Vertex, len(vertices), allocator=context.temp_allocator)
	defer delete(raised, context.temp_allocator)
	copy(raised, vertices[:])
	base := raised[0].color[0]
	testing.expect(t, raised[6].color[0] > base && raised[12].color[0] > base,
		"upper and left bevels should face the fixed upper-left light on raised surfaces")
	testing.expect(t, raised[18].color[0] < base && raised[24].color[0] < base,
		"lower and right bevels should fall away from the fixed upper-left light")
	for vertex in raised {
		testing.expect(t, vertex.position[2] == 0,
			"physical height is optical only and must not become compositor Z")
	}

	clear(&vertices)
	cpu_renderer.Append_Material_Surface(&vertices, {10, 20, 80, 40}, {10, 20, 80, 40}, fill, material, -1, 1)
	testing.expect(t, vertices[6].color[0] < base && vertices[18].color[0] > base,
		"negative physical height should reverse the bevel response for a recess")
	for vertex, i in vertices {
		testing.expect(t, vertex.position == raised[i].position,
			"changing optical height must not move or reorder the emitted surface geometry")
	}

	clear(&vertices)
	cpu_renderer.Append_Material_Surface(&vertices, {10, 20, 80, 40}, {10, 20, 80, 40}, fill, material, 0.5, 1)
	half_response := vertices[6].color[0] - base
	full_response := raised[6].color[0] - base
	testing.expect(t, abs(half_response*2-full_response) < 0.0001,
		"bevel response should scale continuously with bounded physical height")
}

@(test)
test_flat_and_zero_height_take_the_direct_quad_path :: proc(t: ^testing.T) {
	material := alicorn.Style_Material{kind=.Analytic_Relief, bevel_width=2, bevel_strength=0.8, inner_shadow_strength=0.5, outer_shadow_strength=0.6, outer_shadow_radius=4}
	for variant in 0..<2 {
		vertices := make([dynamic]Native_Text_Vertex, 0, 16, allocator=context.temp_allocator)
		defer delete(vertices)
		if variant == 0 {
			cpu_renderer.Append_Material_Surface(&vertices, {5, 7, 30, 22}, {1, 2, 38, 30}, {0.3, 0.4, 0.5, 1}, alicorn.STYLE_MATERIAL_FLAT, 0, 1)
		} else {
			cpu_renderer.Append_Material_Surface(&vertices, {5, 7, 30, 22}, {1, 2, 38, 30}, {0.3, 0.4, 0.5, 1}, material, 0, 1)
		}
		expected := make([dynamic]Native_Text_Vertex, 0, 16, allocator=context.temp_allocator)
		defer delete(expected)
		cpu_renderer.Append_Quad(&expected, 5, 7, 35, 29, [4]f32{0.3, 0.4, 0.5, 1})
		testing.expect(t, len(vertices) == 6 && len(expected) == 6,
			"flat and zero-height surfaces must emit exactly one ordinary quad")
		for i := 0; i < 6; i += 1 {
			testing.expect(t, vertices[i].position == expected[i].position && vertices[i].color == expected[i].color,
				"flat and zero-height material output must match ordinary solid geometry exactly")
		}
	}
}

@(test)
test_optical_height_preserves_surface_order_and_depth :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 240, 120})
	defer alicorn.destroy_runtime(&rt)
	material := alicorn.style_material_register(&rt, alicorn.Style_Material{
		kind=.Analytic_Relief, bevel_width=2, bevel_strength=0.4,
		inner_shadow_strength=0.2, outer_shadow_strength=0.2, outer_shadow_radius=3,
	})
	display := [5]alicorn.Paint_Command{
		alicorn.paint_surface_command(1, {10, 10, 30, 22}, {0, 0, 240, 120}, {0.2, 0.3, 0.4, 1}),
		alicorn.paint_text_command(2, {45, 10, 40, 22}, {0, 0, 240, 120}, {}, {1, 1, 1, 1}),
		alicorn.paint_surface_command(3, {90, 10, 30, 22}, {0, 0, 240, 120}, {0.3, 0.4, 0.5, 1}, material=material, physical_height=0.5),
		alicorn.paint_geometry_command(4, {135, 10, 30, 22}, {0, 0, 240, 120}, {}),
		alicorn.paint_surface_command(5, {180, 10, 30, 22}, {0, 0, 240, 120}, {0.4, 0.5, 0.6, 1}, material=material, physical_height=-0.5),
	}
	renderer := Native_Solid_Renderer{
		runtime=&rt,
		vertices=make([dynamic]Native_Text_Vertex, 0, 256, allocator=context.temp_allocator),
		draws=make([dynamic]Native_Solid_Draw, 0, 8, allocator=context.temp_allocator),
		vertex_capacity=256,
	}
	defer delete(renderer.vertices)
	defer delete(renderer.draws)
	testing.expect(t, native_solid_build(&renderer, display[:], 1, 1, 240, 120),
		"CPU material expansion should build without a GPU device")
	testing.expect(t, len(renderer.draws) == len(display) && renderer.draws[0].vertex_count == 6 &&
		renderer.draws[1].vertex_count == 0 && renderer.draws[2].vertex_count == 66 &&
		renderer.draws[3].vertex_count == 0 && renderer.draws[4].vertex_count == 54,
		"surface draw slots should remain aligned with intervening text and geometry commands")
	testing.expect(t, renderer.draws[0].first_vertex == 0 && renderer.draws[2].first_vertex == 6 && renderer.draws[4].first_vertex == 72,
		"raised and recessed expansion should preserve display-list surface order")
	for vertex in renderer.vertices {
		testing.expect(t, vertex.position[2] == 0,
			"surface height must not change emitted vertex depth or compositor order")
	}
}

native_solid_stroked_path_stays_within_bounds :: proc(points: [][2]f32) -> bool {
	if len(points) < 2 { return false }
	vertices := make([dynamic]Native_Text_Vertex, 0, 256, allocator=context.temp_allocator)
	defer delete(vertices)
	stroke := alicorn.Paint_Stroke{color={1, 1, 1, 1}, width=4}
	cpu_renderer.Append_Stroked_Path(&vertices, points, stroke, 1)
	if len(vertices) == 0 { return false }
	min_x, max_x := points[0][0], points[0][0]
	min_y, max_y := points[0][1], points[0][1]
	for point in points {
		min_x, max_x = min(min_x, point[0]), max(max_x, point[0])
		min_y, max_y = min(min_y, point[1]), max(max_y, point[1])
	}
	margin := stroke.width*0.5 + cpu_renderer.VECTOR_ANTIALIAS_FRINGE
	for vertex in vertices {
		if vertex.position[0] < min_x-margin || vertex.position[0] > max_x+margin ||
		   vertex.position[1] < min_y-margin || vertex.position[1] > max_y+margin {
			return false
		}
	}
	return true
}

@(test)
test_stroked_path_end_caps_use_last_populated_vertex :: proc(t: ^testing.T) {
	short_line := [2][2]f32{{100, 40}, {120, 40}}
	shallow_curve := [4][2]f32{{100, 40}, {106, 42}, {113, 44}, {120, 46}}
	testing.expect(t, native_solid_stroked_path_stays_within_bounds(short_line[:]),
		"a short stroked path end cap must use the last populated point, not fixed array capacity")
	testing.expect(t, native_solid_stroked_path_stays_within_bounds(shallow_curve[:]),
		"a short curved path end cap must stay within the curve and antialias fringe bounds")
}
