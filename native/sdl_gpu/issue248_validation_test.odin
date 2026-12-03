package alicorn_sdl_gpu

import "core:testing"
import alicorn "../../runtime"

@(test)
test_issue248_shadow_fixture_root_matches_reference_background :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_SHADOW_WIDTH, ISSUE248_SHADOW_HEIGHT})
	defer alicorn.destroy_runtime(&rt)
	owner, described := issue248_shadow_gpu_describe(&rt, .Floating_Menu)
	view, view_ok := alicorn.paint_display_list(&rt)
	root := alicorn.Node_ID(0)
	for id, node in rt.nodes {
		if node != nil && node.kind == .Root { root = id; break }
	}
	root_fill_found := false
	root_fill := alicorn.Color{}
	for command in view.commands {
		if command.owner != root { continue }
		if surface, is_surface := command.payload.(alicorn.Surface_Paint); is_surface {
			root_fill = surface.fill
			root_fill_found = true
			break
		}
	}
	expected := ISSUE248_VALIDATION_BACKGROUND
	testing.expect(t, described && owner != 0 && view_ok && root != 0 && root_fill_found && root_fill == expected,
		"the shadow fixture must paint the same dark root color used by the pixel reference instead of Root's default fill")
}

@(test)
test_issue248_nested_translucent_opacity_group_contains_positioned_owner :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_SHADOW_WIDTH, ISSUE248_SHADOW_HEIGHT})
	defer alicorn.destroy_runtime(&rt)
	owner, described := issue248_shadow_gpu_describe(&rt, .Nested_Translucent_Hardware_Control)
	owner_node, owner_found := rt.nodes[owner]
	group_found := false
	group_fills_fixture := false
	if owner_found && owner_node != nil {
		if group_node, found := rt.nodes[owner_node.parent]; found && group_node != nil {
			group_found = true
			group_fills_fixture = group_node.bounds.w >= f32(ISSUE248_SHADOW_WIDTH) &&
				group_node.bounds.h >= f32(ISSUE248_SHADOW_HEIGHT)
		}
	}
	testing.expect(t, described && owner_found && group_found && group_fills_fixture,
		"the nested opacity group must contain the fixture-global positioned owner instead of clipping it at the origin")
}

@(test)
test_issue248_shadow_reference_masks_descendants_but_not_sibling_surfaces :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 160, 100})
	defer alicorn.destroy_runtime(&rt)
	ui, build := alicorn.begin_frame(&rt)
	if !build {
		testing.expect(t, false, "shadow oracle hierarchy fixture should build")
		return
	}
	alicorn.container_begin(&ui, .Root, label="shadow-oracle-root",
		key=alicorn.key_string("shadow-oracle-root"),
		style=alicorn.layout_style(.Column, width=160, height=100))
	owner := alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("shadow-oracle-owner"),
		style=alicorn.layout_style(.Column, width=80, height=60),
		label="shadow oracle owner")
	descendant := alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("shadow-oracle-descendant"),
		style=alicorn.layout_style(.Column, width=20, height=12),
		label="descendant surface")
	alicorn.surface_end(&ui)
	alicorn.surface_end(&ui)
	sibling := alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("shadow-oracle-sibling"),
		style=alicorn.layout_style(.Column, width=20, height=12),
		label="unrelated sibling surface")
	alicorn.surface_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)

	descendant_command := alicorn.paint_surface_command(
		descendant, alicorn.Rect{0, 0, 20, 12}, alicorn.Rect{0, 0, 160, 100},
		alicorn.Color{0.2, 0.3, 0.4, 1},
	)
	sibling_command := alicorn.paint_surface_command(
		sibling, alicorn.Rect{0, 0, 20, 12}, alicorn.Rect{0, 0, 160, 100},
		alicorn.Color{0.2, 0.3, 0.4, 1},
	)
	owner_command := alicorn.paint_surface_command(
		owner, alicorn.Rect{0, 0, 80, 60}, alicorn.Rect{0, 0, 160, 100},
		alicorn.Color{0.2, 0.3, 0.4, 1},
	)
	text_command := alicorn.paint_text_command(
		sibling, alicorn.Rect{0, 0, 20, 12}, alicorn.Rect{0, 0, 160, 100},
		alicorn.Text_Run_Handle{}, alicorn.Color{1, 1, 1, 1},
	)
	testing.expect(t, issue248_shadow_reference_is_descendant_surface(&rt, descendant_command, owner),
		"descendant surfaces should be omitted from the unoccluded owner-shadow reference")
	testing.expect(t, !issue248_shadow_reference_is_descendant_surface(&rt, sibling_command, owner),
		"unrelated sibling surfaces must not mask owner-shadow reference pixels")
	testing.expect(t, !issue248_shadow_reference_is_descendant_surface(&rt, owner_command, owner) &&
		!issue248_shadow_reference_is_descendant_surface(&rt, text_command, owner),
		"the owner itself and non-surface paint must not count as descendant occlusion")
}

@(test)
test_issue248_shadow_reference_masks_rounded_descendant_antialias_fringe :: proc(t: ^testing.T) {
	row_bounds := alicorn.Rect{78, 62, 172, 9}
	testing.expect(t,
		issue248_shadow_reference_descendant_footprint_contains(row_bounds, {82.5, 61.5}, 1),
		"a rounded row's antialias footprint must be excluded from the unoccluded shadow reference")
	testing.expect(t,
		!issue248_shadow_reference_descendant_footprint_contains(row_bounds, {82.5, 60.5}, 1),
		"pixels beyond the rounded surface fringe must remain eligible for shadow comparison")
	testing.expect(t,
		issue248_shadow_reference_descendant_footprint_contains(row_bounds, {82.25, 61.5}, 2),
		"a rounded row's high-scale antialias footprint must be excluded")
	testing.expect(t,
		!issue248_shadow_reference_descendant_footprint_contains(row_bounds, {82.25, 60.5}, 2),
		"pixels beyond the high-scale antialias footprint must remain eligible for shadow comparison")
}

@(test)
test_issue248_shadow_reference_uses_fractional_scale_raster_edges :: proc(t: ^testing.T) {
	bounds := alicorn.Rect{62, 82, 204, 48}
	shape := alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{9, 9, 9, 9})
	point := [2]f64{265.2, 126.8}
	unsnapped_distance := issue248_shadow_reference_distance(point, bounds, shape)
	raster_bounds := issue248_shadow_reference_raster_bounds(bounds, 1.25)
	raster_distance := issue248_shadow_reference_distance(point, raster_bounds, shape)
	testing.expect(t, unsnapped_distance*1.25 >= 1.25 && raster_distance*1.25 < 1.25,
		"at fractional DPI, reference edge exclusion must follow the same rounded device-pixel edges as the rendered surface")
}


@(test)
test_issue248_native_shadow_shader_absence_does_not_expand_cpu_reference :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_SHADOW_WIDTH, ISSUE248_SHADOW_HEIGHT})
	defer alicorn.destroy_runtime(&rt)
	owner, described := issue248_shadow_gpu_describe(&rt, .Floating_Menu)
	view, view_ok := alicorn.paint_display_list(&rt)
	if !described || owner == 0 || !view_ok {
		testing.expect(t, false, "the default native shadow path fixture should build")
		return
	}
	// A renderer with no GPU device cannot create the shader. The default path
	// must fail before generating the expensive CPU-per-pixel reference mesh;
	// validators select that reference explicitly when comparing pixels.
	renderer := Native_Solid_Renderer{runtime=&rt}
	defer native_solid_destroy(&renderer)
	built := native_solid_build(&renderer, view.commands, 1, 1, ISSUE248_SHADOW_WIDTH, ISSUE248_SHADOW_HEIGHT)
	testing.expect(t, !built && len(renderer.vertices) == 0,
		"an unavailable default shadow shader must fail without silently expanding CPU shadow geometry")
}
