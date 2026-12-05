#+build !js
package cpu_renderer

import "core:testing"
import alicorn "../../runtime"

issue248_shadow_cpu_fixture :: proc(rt: ^alicorn.Runtime, stack: alicorn.Issue248_Surface_Effect_Stack) -> alicorn.Node_ID {
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin(&ui, .Root, key=alicorn.key_string("issue248-shadow-cpu-root"),
		style=alicorn.layout_style(.Column, width=160, height=120))
	owner := alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-shadow-cpu-owner"),
		style=alicorn.layout_style(.Column, width=64, height=40),
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{8, 4, 7, 2}),
		fill=alicorn.Color{0.2, 0.25, 0.3, 1})
	_ = alicorn.issue248_surface_effect_stack_set(rt, owner, stack)
	alicorn.surface_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return owner
}

issue248_shadow_gpu_opacity_fixture :: proc(rt: ^alicorn.Runtime) -> alicorn.Node_ID {
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin(&ui, .Root, key=alicorn.key_string("issue248-shadow-opacity-root"),
		style=alicorn.layout_style(.Column, width=100, height=80))
	group := alicorn.container_begin(&ui, .Container,
		key=alicorn.key_string("issue248-shadow-opacity-group"),
		style=alicorn.layout_style(.Column, width=80, height=60))
	owner := alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-shadow-opacity-owner"),
		style=alicorn.layout_style(.Column, width=40, height=32),
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{9, 4, 7, 2}),
		fill=alicorn.Color{0.12, 0.18, 0.25, 0.72})
	stack := alicorn.Issue248_Surface_Effect_Stack{count=1, layers=[4]alicorn.Issue248_Surface_Effect_Layer{
		{kind=.Outer_Shadow, color={0.1, 0.72, 0.94, 0.82}, offset={2, 1}, softness=3, strength=0.78},
		{}, {}, {},
	}}
	if group == 0 || owner == 0 || !alicorn.issue248_surface_effect_stack_set(rt, owner, stack) {
		return 0
	}
	alicorn.surface_end(&ui)
	if !alicorn.position_child(&ui, owner, alicorn.positioned(10, 8, opacity=0.65)) { return 0 }
	alicorn.container_end(&ui)
	if !alicorn.position_child(&ui, group, alicorn.positioned(8, 10)) { return 0 }
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	group_handle, group_status := alicorn.motion_owner_begin(rt, group)
	config := alicorn.Motion_Config{omega=12, position_tolerance=0.001, velocity_tolerance=0.001}
	if group_status != .Ok || alicorn.motion_clock_set_time(rt, alicorn.Motion_Time(0)) != .Ok ||
	   alicorn.motion_target_opacity(rt, group_handle, 0.8, config, .Snap, alicorn.Motion_Time(0)) != .Ok {
		return 0
	}
	presentation, ready := alicorn.begin_presentation_frame(rt)
	if !ready { return 0 }
	alicorn.end_presentation_frame(&presentation)
	return owner
}

@(test)
test_solid_surface_mesh_assembly_is_backend_neutral :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 80, 60})
	defer alicorn.destroy_runtime(&rt)
	vertices := make([dynamic]Vertex, 0, 12, allocator=context.temp_allocator)
	defer delete(vertices)

	draw := alicorn.paint_surface_command(
		1, {2, 3, 10, 8}, {0, 0, 80, 60}, {0.2, 0.4, 0.6, 1},
	)
	count, visible := Solid_Surface_Vertex_Count(&rt, draw, 1, 1, 80, 60)
	mesh := Append_Surface_Mesh(&vertices, &rt, draw, 1, 1, 80, 60)
	testing.expect(t, visible && count == 6 && mesh.first_vertex == 0 && mesh.vertex_count == 6,
		"the shared solid builder should preflight and emit the same six-vertex flat surface")
	testing.expect(t, len(vertices) == 6 && vertices[0].position == [3]f32{2, 3, 0} &&
		vertices[2].position == [3]f32{12, 11, 0} && vertices[0].color == [4]f32{0.2, 0.4, 0.6, 1},
		"surface coordinates and fill data should remain in the backend-neutral vertex product")
	testing.expect(t, !mesh.has_scissor,
		"an ordinary flat surface should keep the existing no-scissor fast path")
}

circle_gradient_test_color_near :: proc(a, b: [4]f32) -> bool {
	for index in 0..<4 {
		if abs(a[index]-b[index]) > 0.00001 { return false }
	}
	return true
}

@(test)
test_circle_two_stop_gradient_colors_fill_fringe_and_keeps_solid_stroke :: proc(t: ^testing.T) {
	segments :: 32
	bounds := alicorn.Rect{10, 20, 40, 40}
	start := alicorn.Color{0.12, 0.24, 0.36, 0.5}
	end := alicorn.Color{0.84, 0.62, 0.28, 0.5}
	opacity := f32(0.4)
	flat := make([dynamic]Vertex, 0, segments*27, allocator=context.temp_allocator)
	defer delete(flat)
	horizontal := make([dynamic]Vertex, 0, segments*27, allocator=context.temp_allocator)
	defer delete(horizontal)
	vertical := make([dynamic]Vertex, 0, segments*27, allocator=context.temp_allocator)
	defer delete(vertical)
	Append_Circle_Surface(&flat, bounds, start, {}, .Centered, opacity, 1, 1, segments)
	Append_Circle_Surface(&horizontal, bounds, start, {}, .Centered, opacity, 1, 1, segments,
		gradient=alicorn.Surface_Gradient{axis=.Horizontal, end=end})
	Append_Circle_Surface(&vertical, bounds, start, {}, .Centered, opacity, 1, 1, segments,
		gradient=alicorn.Surface_Gradient{axis=.Vertical, end=end})

	fill_vertex_count := segments*9
	testing.expect(t, len(flat) == fill_vertex_count && len(horizontal) == len(flat) && len(vertical) == len(flat),
		"circle gradients should preserve the flat circle's fan and antialias-fringe vertex count")
	same_positions := len(horizontal) == len(flat) && len(vertical) == len(flat)
	for index in 0..<min(len(flat), min(len(horizontal), len(vertical))) {
		if flat[index].position != horizontal[index].position || flat[index].position != vertical[index].position {
			same_positions = false
			break
		}
	}
	testing.expect(t, same_positions,
		"adding a gradient should not alter circle tessellation or geometry positions")

	center := [2]f32{bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5}
	horizontal_center := Gradient_Color_At(start, end, .Horizontal, bounds,
		center[0], center[1], opacity, 1/bounds.w)
	vertical_center := Gradient_Color_At(start, end, .Vertical, bounds,
		center[0], center[1], opacity, 1/bounds.h)
	vertical_end_index := (segments/4)*3+1
	horizontal_edge_color, vertical_edge_color: [4]f32
	if len(horizontal) > 1 {
		horizontal_edge := horizontal[1].position
		horizontal_edge_color = Gradient_Color_At(start, end, .Horizontal, bounds,
			horizontal_edge[0], horizontal_edge[1], opacity, 1/bounds.w)
	}
	if len(vertical) > vertical_end_index {
		vertical_edge := vertical[vertical_end_index].position
		vertical_edge_color = Gradient_Color_At(start, end, .Vertical, bounds,
			vertical_edge[0], vertical_edge[1], opacity, 1/bounds.h)
	}
	testing.expect(t, len(horizontal) > 2 && len(vertical) > vertical_end_index &&
		circle_gradient_test_color_near(horizontal[0].color, horizontal_center) &&
		circle_gradient_test_color_near(vertical[0].color, vertical_center) &&
		circle_gradient_test_color_near(horizontal[1].color, horizontal_edge_color) &&
		circle_gradient_test_color_near(vertical[vertical_end_index].color, vertical_edge_color),
		"fan vertices should sample both gradient axes in unclipped surface coordinates")
	if len(horizontal) > fill_vertex_count+2 {
		inner_position := horizontal[fill_vertex_count].position
		outer_color := horizontal[fill_vertex_count+2].color
		inner_expected := Gradient_Color_At(start, end, .Horizontal, bounds,
			inner_position[0], inner_position[1], opacity, 1/bounds.w)
		testing.expect(t, circle_gradient_test_color_near(horizontal[fill_vertex_count].color, inner_expected) &&
			outer_color[3] == 0,
			"the antialias fringe should carry the local gradient to its opaque edge and fade to transparent")
	}

	stroke := alicorn.Paint_Stroke{color={0.92, 0.16, 0.08, 0.8}, width=2}
	stroked := make([dynamic]Vertex, 0, segments*27, allocator=context.temp_allocator)
	defer delete(stroked)
	Append_Circle_Surface(&stroked, bounds, start, stroke, .Centered, opacity, 1, 1, segments,
		gradient=alicorn.Surface_Gradient{axis=.Horizontal, end=end})
	stroke_color := [4]f32{stroke.color.r, stroke.color.g, stroke.color.b, stroke.color.a*opacity}
	testing.expect(t, len(stroked) == fill_vertex_count+segments*18 &&
		len(stroked) > fill_vertex_count && circle_gradient_test_color_near(stroked[fill_vertex_count].color, stroke_color),
		"circle stroke geometry should remain the same size and retain its independently authored solid color")
}

@(test)
test_solid_surface_mesh_leaves_non_surface_commands_empty :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 80, 60})
	defer alicorn.destroy_runtime(&rt)
	vertices := make([dynamic]Vertex, 0, 12, allocator=context.temp_allocator)
	defer delete(vertices)
	display := [2]alicorn.Paint_Command{
		alicorn.paint_text_command(2, {0, 0, 20, 20}, {0, 0, 80, 60}, {}, {1, 1, 1, 1}),
		alicorn.paint_geometry_command(3, {0, 0, 20, 20}, {0, 0, 80, 60}, {}),
	}
	all_empty := true
	for draw in display {
		count, visible := Solid_Surface_Vertex_Count(&rt, draw, 1, 1, 80, 60)
		mesh := Append_Surface_Mesh(&vertices, &rt, draw, 1, 1, 80, 60)
		if count != 0 || visible || mesh.vertex_count != 0 || len(vertices) != 0 { all_empty = false }
	}
	testing.expect(t, all_empty,
		"text and geometry commands should not leak into the surface mesh lane")
}

@(test)
test_solid_surface_mesh_fingerprint_ignores_unrelated_paint_revision :: proc(t: ^testing.T) {
	surface := alicorn.paint_surface_command(
		1, {2, 3, 10, 8}, {0, 0, 80, 60}, {0.2, 0.4, 0.6, 1},
	)
	text := alicorn.paint_text_command(
		2, {4, 16, 20, 12}, {0, 0, 80, 60}, {}, {1, 1, 1, 1},
	)
	display := [2]alicorn.Paint_Command{surface, text}
	initial := Solid_Surface_Mesh_Fingerprint(nil, display[:], 1, 1, 80, 60)

	display[1].bounds.x += 3
	changed_text, _ := display[1].payload.(alicorn.Text_Paint)
	changed_text.color = {0.8, 0.2, 0.1, 1}
	display[1].payload = changed_text
	unchanged_solid := Solid_Surface_Mesh_Fingerprint(nil, display[:], 1, 1, 80, 60)
	testing.expect(t, initial == unchanged_solid,
		"text-only changes should preserve the solid surface mesh fingerprint")

	moved_surface := display[0]
	moved_surface.translation = {7, -3}
	moved_surface.clip = {10, 10, 2, 2}
	display[0] = moved_surface
	moved_surface_fingerprint := Solid_Surface_Mesh_Fingerprint(nil, display[:], 1, 1, 1024, 768)
	testing.expect(t, initial == moved_surface_fingerprint,
		"surface translation, clip, and target resize should not invalidate static geometry")

	changed_surface, _ := display[0].payload.(alicorn.Surface_Paint)
	changed_surface.fill = {0.9, 0.2, 0.1, 1}
	display[0].payload = changed_surface
	changed_solid := Solid_Surface_Mesh_Fingerprint(nil, display[:], 1, 1, 80, 60)
	testing.expect(t, changed_solid != initial,
		"surface paint changes must invalidate the solid mesh fingerprint")

	shifted := [3]alicorn.Paint_Command{text, surface, display[1]}
	testing.expect(t,
		Solid_Surface_Mesh_Fingerprint(nil, shifted[:], 1, 1, 80, 60) != initial,
		"a changed paint index must invalidate draw-command mapping")
}

@(test)
test_issue248_shadow_distance_field_and_bounded_support :: proc(t: ^testing.T) {
	shape := alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{10, 6, 8, 4})
	bounds := alicorn.Rect{20, 30, 80, 40}
	center_distance := Issue248_Shadow_Signed_Distance({60, 50}, bounds, shape)
	edge_distance := Issue248_Shadow_Signed_Distance({20, 50}, bounds, shape)
	corner_distance := Issue248_Shadow_Signed_Distance({20, 30}, bounds, shape)
	layer := alicorn.Issue248_Surface_Effect_Layer{
		kind=.Outer_Shadow, color=alicorn.Color{0, 0, 0, 0.5}, offset={0, 0}, softness=4, strength=0.8,
	}
	geometry := alicorn.Issue248_Surface_Effect_Geometry{
		bounds={-12, -12, 104, 64}, shape=shape, source_bounds={12, 12, 80, 40},
	}
	edge_alpha := Issue248_Shadow_Alpha(layer, geometry, shape, {-12, -12, 104, 64}, {}, {0, 20})
	far_alpha := Issue248_Shadow_Alpha(layer, geometry, shape, {-12, -12, 104, 64}, {}, {0, -20})
	testing.expect(t, center_distance < 0 && edge_distance == 0 && corner_distance > 0 &&
		edge_alpha == layer.strength && far_alpha == 0,
		"the rounded signed-distance reference should keep inside, edge, corner, and three-sigma behavior distinct")
}

@(test)
test_issue248_shadow_edge_classification_is_stable_within_subpixel_epsilon :: proc(t: ^testing.T) {
	shape := alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{9, 9, 9, 9})
	command_bounds := alicorn.Rect{62, 82, 204, 48}
	geometry := alicorn.Issue248_Surface_Effect_Geometry{
		bounds=command_bounds, shape=shape, source_bounds={0, 0, 204, 48},
	}
	layer := alicorn.Issue248_Surface_Effect_Layer{
		kind=.Inner_Shadow, color={0.006, 0.01, 0.016, 0.68},
		offset={-2, -1}, softness=5, strength=0.68,
	}
	boundary_inside := Issue248_Shadow_Alpha(layer, geometry, shape, command_bounds, {}, {266-0.00005, 100})
	boundary_outside := Issue248_Shadow_Alpha(layer, geometry, shape, command_bounds, {}, {266+0.00005, 100})
	beyond_epsilon := Issue248_Shadow_Alpha(layer, geometry, shape, command_bounds, {}, {266+4*issue248_shadow_boundary_epsilon, 100})
	testing.expect(t, boundary_inside == layer.strength && boundary_outside == layer.strength && beyond_epsilon == 0,
		"inner-shadow edge classification should absorb only subpixel f32 noise while excluding real outside points")
}

@(test)
test_issue248_shadow_mesh_preflight_and_paint_cache_inputs :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 160, 120})
	defer alicorn.destroy_runtime(&rt)
	stack := alicorn.Issue248_Surface_Effect_Stack{count=1, layers=[4]alicorn.Issue248_Surface_Effect_Layer{
		{kind=.Outer_Shadow, color=alicorn.Color{0.01, 0.02, 0.04, 0.6}, offset={3, 4}, softness=3, strength=0.7},
		{}, {}, {},
	}}
	owner := issue248_shadow_cpu_fixture(&rt, stack)
	view, view_ok := alicorn.paint_display_list(&rt)
	if !view_ok || owner == 0 { testing.expect(t, false, "shadow fixture should produce retained paint"); return }
	shadow_command := alicorn.Paint_Command{}
	shadow_found := false
	for command in view.commands {
		if command.owner == owner && command.issue248_effect_layer_index == 1 {
			shadow_command, shadow_found = command, true
			break
		}
	}
	if !shadow_found { testing.expect(t, false, "outer shadow should have a tagged paint product"); return }
	vertices := make([dynamic]Vertex, 0, 4096, allocator=context.temp_allocator)
	defer delete(vertices)
	preflight, visible := Solid_Surface_Vertex_Count(&rt, shadow_command, 1.5, 1.25, 240, 150)
	mesh := Append_Surface_Mesh(&vertices, &rt, shadow_command, 1.5, 1.25, 240, 150)
	initial_fingerprint := Solid_Surface_Mesh_Fingerprint(&rt, view.commands, 1.5, 1.25, 240, 150)
	old_count := len(vertices)
	stack.layers[0].strength = 0.4
	_ = alicorn.issue248_surface_effect_stack_set(&rt, owner, stack)
	alicorn.update_paint(&rt)
	updated_view, updated_ok := alicorn.paint_display_list(&rt)
	updated_fingerprint := u64(0)
	if updated_ok { updated_fingerprint = Solid_Surface_Mesh_Fingerprint(&rt, updated_view.commands, 1.5, 1.25, 240, 150) }
	testing.expect(t, visible && preflight == mesh.vertex_count && preflight == old_count && preflight > 0 &&
		mesh.has_scissor && updated_ok && updated_fingerprint != initial_fingerprint,
		"shadow mesh preflight should match emitted pixels, and softness/strength inputs must invalidate generated paint")
	color_has_alpha := false
	for vertex in vertices {
		if vertex.color[3] > 0 { color_has_alpha = true; break }
	}
	testing.expect(t, color_has_alpha,
		"the CPU mesh should carry the analytic shadow's bounded alpha into the existing GPU vertex stream")
}

@(test)
test_issue248_shadow_gpu_quad_record_includes_nested_opacity :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 100, 80})
	defer alicorn.destroy_runtime(&rt)
	owner := issue248_shadow_gpu_opacity_fixture(&rt)
	view, view_ok := alicorn.paint_display_list(&rt)
	command := alicorn.Paint_Command{}
	found := false
	for draw in view.commands {
		if draw.owner == owner && draw.issue248_effect_layer_index == 1 {
			command, found = draw, true
			break
		}
	}
	record, record_ok := Issue248_Shadow_GPU_Record_Build(&rt, command, 1, 1)
	quad_count := Issue248_Shadow_GPU_Quad_Vertex_Count(&rt, command, 1, 1)
	vertices := make([dynamic]Vertex, 0, 6, allocator=context.temp_allocator)
	defer delete(vertices)
	quad_emitted := Issue248_Shadow_GPU_Append_Quad(&vertices, &rt, command, 1, 1, 1)
	expected_alpha := f32(0.82*0.65*0.8)
	alpha_matches := record_ok && abs(record.color[3]-expected_alpha) < 0.001
	testing.expectf(t, view_ok && owner != 0 && found && abs(command.opacity-0.52) < 0.001 && alpha_matches,
		"nested opacity: view=%v owner=%v found=%v command_opacity=%.4f record_ok=%v record_alpha=%.4f expected=%.4f",
		view_ok, owner != 0, found, command.opacity, record_ok, record.color[3], expected_alpha)
	testing.expect(t, quad_count == 6 && quad_emitted == 6 && len(vertices) == 6 &&
		vertices[0].uv[1] == 1 && vertices[5].uv[1] == 1,
		"the shader shadow path should emit one bounded six-vertex quad with a stable one-based record index")
}

@(test)
test_issue248_shader_shadow_parameters_do_not_invalidate_mesh :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 160, 120})
	defer alicorn.destroy_runtime(&rt)
	stack := alicorn.Issue248_Surface_Effect_Stack{count=1, layers=[4]alicorn.Issue248_Surface_Effect_Layer{
		{kind=.Outer_Shadow, color={0.01, 0.02, 0.03, 0.7}, offset={3, 4}, softness=5, strength=0.8},
		{}, {}, {},
	}}
	owner := issue248_shadow_cpu_fixture(&rt, stack)
	view, view_ok := alicorn.paint_display_list(&rt)
	initial := Solid_Surface_Mesh_Fingerprint(
		&rt, view.commands, 1, 1, 160, 120, shader_shadow_enabled=true,
	)
	shadow_command := alicorn.Paint_Command{}
	found := false
	for command in view.commands {
		if command.owner == owner && command.issue248_effect_layer_index == 1 {
			shadow_command, found = command, true
			break
		}
	}
	initial_record, initial_record_ok := Issue248_Shadow_GPU_Record_Build(&rt, shadow_command, 1, 1)
	stack.layers[0].color = {0.12, 0.48, 0.76, 0.3}
	stack.layers[0].strength = 0.4
	set_ok := alicorn.issue248_surface_effect_stack_set(&rt, owner, stack)
	alicorn.update_paint(&rt)
	updated_view, updated_view_ok := alicorn.paint_display_list(&rt)
	updated := Solid_Surface_Mesh_Fingerprint(
		&rt, updated_view.commands, 1, 1, 160, 120, shader_shadow_enabled=true,
	)
	updated_command := alicorn.Paint_Command{}
	for command in updated_view.commands {
		if command.owner == owner && command.issue248_effect_layer_index == 1 {
			updated_command = command
			break
		}
	}
	updated_record, updated_record_ok := Issue248_Shadow_GPU_Record_Build(&rt, updated_command, 1, 1)
	parameter_changed := initial_record_ok && updated_record_ok &&
		(initial_record.color != updated_record.color || initial_record.effect != updated_record.effect)
	geometry_stack := stack
	geometry_stack.layers[0].softness += 2
	geometry_set_ok := alicorn.issue248_surface_effect_stack_set(&rt, owner, geometry_stack)
	alicorn.update_paint(&rt)
	geometry_view, geometry_view_ok := alicorn.paint_display_list(&rt)
	geometry_changed := Solid_Surface_Mesh_Fingerprint(
		&rt, geometry_view.commands, 1, 1, 160, 120, shader_shadow_enabled=true,
	) != updated
	zero_stack := geometry_stack
	zero_stack.layers[0].strength = 0
	zero_set_ok := alicorn.issue248_surface_effect_stack_set(&rt, owner, zero_stack)
	alicorn.update_paint(&rt)
	zero_view, zero_view_ok := alicorn.paint_display_list(&rt)
	zero_command := alicorn.Paint_Command{}
	for command in zero_view.commands {
		if command.owner == owner && command.issue248_effect_layer_index == 1 {
			zero_command = command
			break
		}
	}
	zero_record, zero_record_ok := Issue248_Shadow_GPU_Record_Build(&rt, zero_command, 1, 1)
	zero_geometry := Solid_Surface_Mesh_Fingerprint(
		&rt, zero_view.commands, 1, 1, 160, 120, shader_shadow_enabled=true,
	) == Solid_Surface_Mesh_Fingerprint(
		&rt, geometry_view.commands, 1, 1, 160, 120, shader_shadow_enabled=true,
	)
	testing.expectf(t, view_ok && found && set_ok && updated_view_ok,
		"shadow setup: view=%v found=%v set=%v updated_view=%v", view_ok, found, set_ok, updated_view_ok)
	testing.expectf(t, initial == updated,
		"shader shadow parameter edit changed mesh fingerprint: before=%d after=%d", initial, updated)
	testing.expectf(t, parameter_changed,
		"shader shadow GPU record did not change: initial_ok=%v updated_ok=%v initial=%v updated=%v",
		initial_record_ok, updated_record_ok, initial_record, updated_record)
	testing.expect(t, geometry_set_ok && geometry_view_ok && geometry_changed,
		"shader shadow softness that changes its bounded geometry must invalidate the mesh")
	testing.expect(t, zero_set_ok && zero_view_ok && zero_record_ok && zero_record.effect[3] == 0 && zero_geometry,
		"zero-strength shader shadows keep a stable no-op record and bounded mesh")
}

@(test)
test_solid_surface_unbounded_mesh_keeps_full_local_geometry :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 80, 60})
	defer alicorn.destroy_runtime(&rt)
	vertices := make([dynamic]Vertex, 0, 12, allocator=context.temp_allocator)
	defer delete(vertices)

	draw := alicorn.paint_surface_command(
		1, {2, 3, 10, 8}, {4, 4, 2, 2}, {0.2, 0.4, 0.6, 1},
	)
	bounded_count, bounded_visible := Solid_Surface_Vertex_Count(&rt, draw, 1, 1, 8, 8)
	local_draw := draw
	local_draw.translation = {}
	unbounded_count, unbounded_visible := Solid_Surface_Vertex_Count(
		&rt, local_draw, 1, 1, 8, 8, unbounded=true,
	)
	bounded := Append_Surface_Mesh(&vertices, &rt, draw, 1, 1, 8, 8)
	clear(&vertices)
	unbounded := Append_Surface_Mesh(&vertices, &rt, local_draw, 1, 1, 8, 8, unbounded=true)
	testing.expect(t, bounded_visible && unbounded_visible && bounded_count == unbounded_count &&
		bounded.vertex_count == unbounded.vertex_count && unbounded.vertex_count == 6 &&
		vertices[0].position == [3]f32{2, 3, 0} && vertices[2].position == [3]f32{12, 11, 0},
		"the retained local mesh should preserve full surface geometry independently of clip and target bounds")
}

@(test)
test_issue248_multistop_cpu_reference_splits_at_uneven_stops :: proc(t: ^testing.T) {
	gradient := alicorn.Issue248_Linear_Gradient{axis=.Horizontal, count=4}
	gradient.stops[0] = {0, {0.02, 0.08, 0.18, 0.75}}
	gradient.stops[1] = {0.2, {0.12, 0.56, 0.88, 0.75}}
	gradient.stops[2] = {0.65, {0.82, 0.48, 0.16, 0.75}}
	gradient.stops[3] = {1, {0.96, 0.88, 0.72, 0.75}}
	bounds := alicorn.Rect{10, 12, 120, 40}
	vertices := make([dynamic]Vertex, 0, 128, allocator=context.temp_allocator)
	defer delete(vertices)
	Append_Issue248_Gradient_Quad(&vertices, bounds, gradient, 0.8)

	contains_stop_boundary := [2]bool{}
	within_bounds := true
	for vertex in vertices {
		position := [2]f32{vertex.position[0], vertex.position[1]}
		if position[0] < bounds.x-0.001 || position[0] > bounds.x+bounds.w+0.001 ||
		   position[1] < bounds.y-0.001 || position[1] > bounds.y+bounds.h+0.001 {
			within_bounds = false
		}
		for stop_index in 1..<3 {
			boundary_x := bounds.x+bounds.w*gradient.stops[stop_index].position
			if abs(position[0]-boundary_x) < 0.001 {
				contains_stop_boundary[stop_index-1] = true
				stop_color := gradient.stops[stop_index].color
				if abs(vertex.color[0]-stop_color.r) > 0.00001 ||
				   abs(vertex.color[1]-stop_color.g) > 0.00001 ||
				   abs(vertex.color[2]-stop_color.b) > 0.00001 ||
				   abs(vertex.color[3]-stop_color.a*0.8) > 0.00001 {
					within_bounds = false
				}
			}
		}
	}
	triangles_stay_inside_a_stop_band := len(vertices) > 6 && len(vertices)%3 == 0
	for start := 0; start < len(vertices); start += 3 {
		minimum_t, maximum_t := f32(1), f32(0)
		for index in start..<start+3 {
			t := (vertices[index].position[0]-bounds.x)/bounds.w
			minimum_t = min(minimum_t, t)
			maximum_t = max(maximum_t, t)
		}
		for stop_index in 1..<3 {
			boundary := gradient.stops[stop_index].position
			if minimum_t < boundary-0.0001 && maximum_t > boundary+0.0001 {
				triangles_stay_inside_a_stop_band = false
			}
		}
	}
	testing.expect(t, len(vertices) > 6 && within_bounds && contains_stop_boundary == [2]bool{true, true} &&
		triangles_stay_inside_a_stop_band,
		"the CPU reference should split at uneven stop boundaries without crossing color bands or escaping the owner")
	testing.expect(t, Issue248_Gradient_Quad_Vertex_Count(bounds, gradient) == len(vertices),
		"the rectangular CPU mesh preflight should exactly count the emitted stop-split vertices")
}

@(test)
test_issue248_multistop_rounded_preflight_matches_cpu_reference :: proc(t: ^testing.T) {
	gradient := alicorn.Issue248_Linear_Gradient{axis=.Vertical, count=4}
	gradient.stops[0] = {0, {0.04, 0.12, 0.24, 0.8}}
	gradient.stops[1] = {0.15, {0.28, 0.62, 0.88, 0.8}}
	gradient.stops[2] = {0.7, {0.74, 0.3, 0.18, 0.8}}
	gradient.stops[3] = {1, {0.94, 0.74, 0.26, 0.8}}
	bounds := alicorn.Rect{10, 20, 90, 48}
	radii := alicorn.Surface_Corner_Radii{14, 6, 11, 3}
	vertices := make([dynamic]Vertex, 0, ROUNDED_FILL_VERTICES, allocator=context.temp_allocator)
	defer delete(vertices)
	Append_Issue248_Rounded_Gradient_Fill(&vertices, bounds, radii, gradient, 1)
	testing.expect(t, Issue248_Rounded_Gradient_Vertex_Count(bounds, radii, gradient) == len(vertices),
		"the rounded CPU preflight should count stop-split fill and antialias geometry exactly")
}

@(test)
test_issue248_rounded_gradient_keeps_endpoint_antialias_fringe :: proc(t: ^testing.T) {
	gradient := alicorn.Issue248_Linear_Gradient{axis=.Vertical, count=2}
	gradient.stops[0] = {0, {0.2, 0.3, 0.4, 0.8}}
	gradient.stops[1] = {1, {0.8, 0.3, 0.2, 0.8}}
	bounds := alicorn.Rect{10, 20, 90, 48}
	radii := alicorn.Surface_Corner_Radii{14, 6, 11, 3}
	vertices := make([dynamic]Vertex, 0, ROUNDED_FILL_VERTICES, allocator=context.temp_allocator)
	defer delete(vertices)
	Append_Issue248_Rounded_Gradient_Fill(&vertices, bounds, radii, gradient, 1)
	outer_fringe_below_owner := false
	for vertex in vertices {
		if vertex.position[1] > bounds.y+bounds.h && vertex.color[3] == 0 {
			outer_fringe_below_owner = true
		}
	}
	testing.expect(t, outer_fringe_below_owner,
		"endpoint stop bands must preserve rounded antialias geometry outside normalized gradient bounds")
}

@(test)
test_issue248_surface_gradient_preflight_matches_shader_and_cpu_meshes :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 120, 80})
	defer alicorn.destroy_runtime(&rt)
	ui, build := alicorn.begin_frame(&rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root,
		alicorn.Source_Site{"renderer/cpu/solid_test.odin", 220, 1, "issue248_gradient_count_root"},
		key="issue248-gradient-count-root", explicit_key=true,
		style=alicorn.layout_style(.Column, width=120, height=80))
	owner := alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface), key=alicorn.key_u64(91),
		style=alicorn.layout_style(.Column, width=72, height=36),
		fill={0.04, 0.12, 0.24, 0.8},
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{9, 3, 7, 2}))
	gradient := alicorn.Issue248_Linear_Gradient{axis=.Horizontal, count=3}
	gradient.stops[0] = {0, {0.04, 0.12, 0.24, 0.8}}
	gradient.stops[1] = {0.3, {0.28, 0.62, 0.88, 0.8}}
	gradient.stops[2] = {1, {0.94, 0.74, 0.26, 0.8}}
	set_ok := alicorn.issue248_surface_gradient_set(&rt, owner, gradient)
	alicorn.surface_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	if !set_ok { return }

	draw := alicorn.paint_surface_command(owner, {10, 12, 72, 36}, {0, 0, 120, 80}, gradient.stops[0].color,
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{9, 3, 7, 2}))
	draw.semantic_surface_gradient = true
	vertices := make([dynamic]Vertex, 0, ROUNDED_FILL_VERTICES, allocator=context.temp_allocator)
	defer delete(vertices)
	cpu_count, cpu_visible := Solid_Surface_Vertex_Count(&rt, draw, 1, 1, 120, 80)
	cpu_mesh := Append_Surface_Mesh(&vertices, &rt, draw, 1, 1, 120, 80)
	cpu_exact := cpu_visible && cpu_count == cpu_mesh.vertex_count && cpu_count == len(vertices)
	clear(&vertices)
	shader_count, shader_visible := Solid_Surface_Vertex_Count(&rt, draw, 1, 1, 120, 80, shader_gradient_index=1)
	shader_mesh := Append_Surface_Mesh(&vertices, &rt, draw, 1, 1, 120, 80, shader_gradient_index=1)
	testing.expect(t, cpu_exact && shader_visible && shader_count == shader_mesh.vertex_count &&
		shader_count == len(vertices) && shader_count == ROUNDED_FILL_VERTICES,
		"preflight should reserve exact CPU fallback geometry and bounded shader geometry")
}

@(test)
test_issue248_multistop_shader_mesh_preserves_rect_and_per_corner_geometry :: proc(t: ^testing.T) {
	gradient := alicorn.Issue248_Linear_Gradient{axis=.Horizontal, count=3}
	gradient.stops[0] = {0, {0.1, 0.2, 0.3, 1}}
	gradient.stops[1] = {0.35, {0.7, 0.4, 0.2, 1}}
	gradient.stops[2] = {1, {0.9, 0.8, 0.7, 1}}
	rect_vertices := make([dynamic]Vertex, 0, 6, allocator=context.temp_allocator)
	defer delete(rect_vertices)
	Append_Issue248_Gradient_Quad(&rect_vertices, {4, 6, 80, 32}, gradient, 0.6, 11)
	shader_quad_ok := len(rect_vertices) == 6
	for vertex, index in rect_vertices {
		shader_quad_ok = shader_quad_ok && vertex.position[2] == 0 && vertex.color == [4]f32{12, 0, 0, 0.6} &&
			vertex.uv[1] == 0 && (vertex.uv[0] == 0 || vertex.uv[0] == 1)
		if index == 0 { shader_quad_ok = shader_quad_ok && vertex.uv[0] == 0 }
		if index == 1 || index == 2 || index == 4 { shader_quad_ok = shader_quad_ok && vertex.uv[0] == 1 }
	}

	rounded_vertices := make([dynamic]Vertex, 0, ROUNDED_FILL_VERTICES, allocator=context.temp_allocator)
	defer delete(rounded_vertices)
	Append_Issue248_Rounded_Gradient_Fill(
		&rounded_vertices,
		{10, 20, 90, 48},
		alicorn.Surface_Corner_Radii{14, 6, 11, 3},
		gradient,
		1,
		11,
	)
	rounded_shader_ok := len(rounded_vertices) == ROUNDED_FILL_VERTICES
	fringe_vertex_found := false
	for vertex in rounded_vertices {
		rounded_shader_ok = rounded_shader_ok && vertex.position[2] == 0 && vertex.uv[1] == 0 && vertex.color[0] == 12
		if vertex.color[3] == 0 { fringe_vertex_found = true }
	}
	testing.expect(t, shader_quad_ok && rounded_shader_ok && fringe_vertex_found,
		"shader geometry should encode a bounded table index separately and preserve rectangular and per-corner rounded coverage")
}

@(test)
test_issue248_radial_shader_mesh_keeps_field_geometry_out_of_shared_stop_record :: proc(t: ^testing.T) {
	gradient := alicorn.issue248_radial_gradient{
		center={0.3, 0.25}, radii={0.65, 0.8}, count=2,
	}
	gradient.stops[0] = {0, {0.1, 0.2, 0.3, 1}}
	gradient.stops[1] = {1, {0.9, 0.8, 0.7, 1}}
	resolved := alicorn.Issue248_Gradient_Field{
		kind=.Radial, center=gradient.center, radii=gradient.radii,
		count=gradient.count, stops=gradient.stops, definition_id=42,
	}
	vertices := make([dynamic]Vertex, 0, 6, allocator=context.temp_allocator)
	defer delete(vertices)
	Append_Issue248_Gradient_Quad(&vertices, {10, 20, 100, 80}, resolved, 0.75, 9)
	encoded_field := len(vertices) == 6
	for vertex in vertices {
		expected_field := alicorn.issue248_radial_gradient_field_vector(
			{10, 20, 100, 80}, gradient, {vertex.position[0], vertex.position[1]},
		)
		encoded_field = encoded_field && vertex.color == [4]f32{10, 1, 0, 0.75} &&
			abs(vertex.uv[0]-expected_field[0]) < 0.00001 && abs(vertex.uv[1]-expected_field[1]) < 0.00001
	}
	tiny_field := resolved
	tiny_field.radii = {alicorn.ISSUE248_RADIAL_MIN_RADIUS, alicorn.ISSUE248_RADIAL_MIN_RADIUS}
	tiny_vertices := make([dynamic]Vertex, 0, 6, allocator=context.temp_allocator)
	defer delete(tiny_vertices)
	Append_Issue248_Gradient_Quad(&tiny_vertices, {10, 20, 100, 80}, tiny_field, 1, 9)
	tiny_field_finite := len(tiny_vertices) == 6
	tiny_field_has_direction := false
	first_tiny_field := [2]f32{}
	for vertex, index in tiny_vertices {
		tiny_field_finite = tiny_field_finite && alicorn.number_is_finite(vertex.uv[0]) &&
			alicorn.number_is_finite(vertex.uv[1]) &&
			abs(vertex.uv[0]) <= alicorn.ISSUE248_RADIAL_FIELD_COMPONENT_LIMIT &&
			abs(vertex.uv[1]) <= alicorn.ISSUE248_RADIAL_FIELD_COMPONENT_LIMIT
		if index == 0 { first_tiny_field = vertex.uv }
		if vertex.uv != first_tiny_field { tiny_field_has_direction = true }
	}
	cpu_vertices := make([dynamic]Vertex, 0, 6, allocator=context.temp_allocator)
	defer delete(cpu_vertices)
	Append_Issue248_Gradient_Quad(&cpu_vertices, {10, 20, 100, 80}, resolved, 1)
	cpu_highlight_sampled := false
	for vertex in cpu_vertices {
		if vertex.color[0] < 0.2 { cpu_highlight_sampled = true }
	}
	rounded_gradient := resolved
	rounded_gradient.center = {0.5, 0.5}
	rounded_vertices := make([dynamic]Vertex, 0, ROUNDED_FILL_VERTICES, allocator=context.temp_allocator)
	defer delete(rounded_vertices)
	rounded_bounds := alicorn.Rect{10, 20, 100, 80}
	rounded_radii := alicorn.Surface_Corner_Radii{12, 5, 9, 3}
	rounded_count := Issue248_Rounded_Gradient_Vertex_Count(rounded_bounds, rounded_radii, rounded_gradient)
	Append_Issue248_Rounded_Gradient_Fill(&rounded_vertices, rounded_bounds, rounded_radii, rounded_gradient, 1)
	rounded_highlight_sampled := false
	for vertex in rounded_vertices {
		if vertex.color[0] < 0.2 { rounded_highlight_sampled = true }
	}
	record := alicorn.issue248_gradient_gpu_record(resolved)
	key := alicorn.issue248_gradient_hash(resolved)
	linear := alicorn.Issue248_Linear_Gradient{axis=.Horizontal, count=2, stops=gradient.stops}
	linear_record := alicorn.issue248_gradient_gpu_record(linear)
	linear_key := alicorn.issue248_gradient_hash(linear)
	testing.expect(t, encoded_field && tiny_field_finite && tiny_field_has_direction && len(cpu_vertices) == ISSUE248_CPU_RADIAL_GRADIENT_SUBDIVISIONS*
		ISSUE248_CPU_RADIAL_GRADIENT_SUBDIVISIONS*6 && cpu_highlight_sampled &&
		record == linear_record && key == linear_key && len(rounded_vertices) == rounded_count &&
		rounded_count < 3000 && rounded_highlight_sampled,
		"radial shader vertices should encode owner-relative geometry separately, while bounded CPU fallback samples rounded highlights and both fields share stops")
}

@(test)
test_issue248_radial_geometry_change_invalidates_mesh_without_layout_or_stop_reinterning :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 120, 80})
	defer alicorn.destroy_runtime(&rt)
	ui, build := alicorn.begin_frame(&rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root,
		alicorn.Source_Site{"renderer/cpu/solid_test.odin", 338, 1, "issue248_radial_cache_root"},
		key="issue248-radial-cache-root", explicit_key=true,
		style=alicorn.layout_style(.Column, width=120, height=80))
	owner := alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_u64(338), style=alicorn.layout_style(.Column, width=70, height=48, clip=true),
		fill={0.05, 0.1, 0.2, 1},
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{9, 2, 7, 4}))
	gradient := alicorn.issue248_radial_gradient{center={0.3, 0.35}, radii={0.7, 0.8}, count=2}
	gradient.stops[0] = {0, {0.08, 0.12, 0.2, 1}}
	gradient.stops[1] = {1, {0.9, 0.75, 0.4, 1}}
	declared := alicorn.issue248_surface_radial_gradient_set(&rt, owner, gradient)
	alicorn.surface_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	view, view_ok := alicorn.paint_display_list(&rt)
	if !declared || !view_ok { return }
	before, before_declared, before_enabled := alicorn.issue248_surface_gradient_resolve(&rt, owner)
	before_fingerprint := Solid_Surface_Mesh_Fingerprint(&rt, view.commands, 1, 1, 120, 80)
	layout_visits := rt.stats.layout_nodes_visited
	gradient.center = {0.62, 0.22}
	updated := alicorn.issue248_surface_radial_gradient_set(&rt, owner, gradient)
	after, after_declared, after_enabled := alicorn.issue248_surface_gradient_resolve(&rt, owner)
	after_fingerprint := Solid_Surface_Mesh_Fingerprint(&rt, view.commands, 1, 1, 120, 80)
	testing.expect(t, before_declared && before_enabled && after_declared && after_enabled && updated &&
		before.definition_id == after.definition_id && before.center != after.center &&
		before_fingerprint != after_fingerprint && rt.stats.layout_nodes_visited == layout_visits,
		"changing only radial field geometry should invalidate paint mesh identity without relayout or duplicating shared stops")
}

// Scratchpad's workbench paper opens its top optical edge at the surface's own
// left coordinate. The shared preflight counts the split top edge as two quads;
// the emitter correctly skips the zero-width left piece. GPU renderers must
// treat the count as a reservation and use the emitted vertex count.
@(test)
test_material_vertex_preflight_upper_bounds_a_left_edge_top_gap :: proc(t: ^testing.T) {
	material := alicorn.Style_Material{
		kind=.Analytic_Relief,
		bevel_width=1,
		bevel_strength=0.36,
		inner_shadow_strength=0.18,
	}
	base := alicorn.Rect{330, 32, 886, 727}
	fill := alicorn.Color{0.94, 0.92, 0.86, 1}
	gap := [2]f32{base.x, 510}
	reserved := Material_Vertex_Count(
		material, -0.75, alicorn.Surface_Shape{kind=.Rectangle},
		bounds=base, top_edge_gap=gap, scale_x=1, scale_y=1, fill=fill,
	)
	vertices := make([dynamic]Vertex, 0, reserved, allocator=context.temp_allocator)
	defer delete(vertices)
	Append_Material_Surface(
		&vertices, base, base, fill, material, -0.75, 1,
		top_edge_gap=gap,
	)
	testing.expect(t, reserved == 66 && len(vertices) == 54,
		"a gap beginning at the surface edge should reserve two split quads but emit only the right-hand piece")
	testing.expect(t, len(vertices) < reserved,
		"the material vertex preflight must be treated as an upper bound, not an exact emission contract")
}
