#+build !js
package alicorn

import "core:testing"

ISSUE248_GRADIENT_TEST_ROOT :: Source_Site{"runtime/issue248_gradients_test.odin", 10, 1, "issue248_gradient_root"}

issue248_gradient_test_value :: proc(color_variant := false) -> Issue248_Linear_Gradient {
	gradient := Issue248_Linear_Gradient{axis=.Horizontal, count=3}
	gradient.stops[0] = {0, Color{0.04, 0.12, 0.24, 0.8}}
	gradient.stops[1] = {0.3, Color{0.28, 0.62, 0.88, 0.8}}
	gradient.stops[2] = {1, Color{0.94, 0.74, 0.26, 0.8}}
	if color_variant { gradient.stops[1].color = {0.8, 0.22, 0.1, 0.8} }
	return gradient
}

issue248_gradient_test_describe :: proc(
	rt: ^Runtime,
	gradient: Issue248_Linear_Gradient = {},
	include_surface := true,
) -> Node_ID {
	invalidate_root(rt, "issue 248 multi-stop gradient test")
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin_ex(&ui, .Root, ISSUE248_GRADIENT_TEST_ROOT,
		key="issue248-gradient-root", explicit_key=true,
		style=layout_style(.Column, width=640, height=480))
	owner := Node_ID(0)
	if include_surface {
		owner = surface_begin(&ui, surface_core_color_role(.Surface), key=key_u64(1),
			style=layout_style(.Column, width=280, height=52, clip=true),
			fill=Color{0.04, 0.12, 0.24, 0.8},
			shape=surface_shape_rounded_corners(Surface_Corner_Radii{8, 12, 5, 3}))
		if gradient.count > 0 && !issue248_surface_gradient_set(rt, owner, gradient) {
			rt.diagnostic = "issue 248 gradient declaration failed"
		}
		surface_end(&ui)
	}
	container_end(&ui)
	end_frame(&ui)
	return owner
}

@(test)
test_issue248_multistop_gradient_contract_and_gpu_record :: proc(t: ^testing.T) {
	gradient := issue248_gradient_test_value()
	valid_max := gradient
	valid_max.count = 8
	valid_max.stops[3] = {0.45, Color{0.4, 0.5, 0.6, 0.8}}
	valid_max.stops[4] = {0.6, Color{0.5, 0.6, 0.7, 0.8}}
	valid_max.stops[5] = {0.7, Color{0.6, 0.7, 0.8, 0.8}}
	valid_max.stops[6] = {0.8, Color{0.7, 0.8, 0.9, 0.8}}
	valid_max.stops[7] = {1, Color{0.94, 0.74, 0.26, 0.8}}
	valid_max.stops[1].position = 0.15
	valid_max.stops[2].position = 0.3
	valid_max.stops[3].position = 0.4
	valid_max.stops[4].position = 0.5
	valid_max.stops[5].position = 0.6
	valid_max.stops[6].position = 0.8
	valid_max.stops[7].position = 1
	testing.expect(t, issue248_gradient_is_valid(gradient) && issue248_gradient_is_valid(valid_max),
		"linear gradients with 2 through 8 ordered, equally opaque stops should be valid")

	bad := gradient
	bad.stops[1].position = 0
	testing.expect(t, !issue248_gradient_is_valid(bad), "duplicate and unordered stop positions must be rejected")
	bad = gradient
	bad.stops[2].color.a = 0.6
	testing.expect(t, !issue248_gradient_is_valid(bad), "varying stop alpha must be rejected until its blend contract is implemented")
	bad = gradient
	bad.stops[2].position = 0.9
	testing.expect(t, !issue248_gradient_is_valid(bad), "the final stop must terminate at normalized position one")
	bad = gradient
	bad.count = ISSUE248_GRADIENT_MAX_STOPS+1
	testing.expect(t, !issue248_gradient_is_valid(bad), "gradient stop storage must remain bounded at eight")

	midpoint := issue248_gradient_color_at(gradient, 0.15)
	boundary := issue248_gradient_color_at(gradient, 0.3)
	testing.expect(t, midpoint == Color{0.16, 0.37, 0.56, 0.8} &&
		boundary == gradient.stops[1].color,
		"the reference evaluator should interpolate linear-sRGB channels and hit uneven stop boundaries")

	close_stops := Issue248_Linear_Gradient{axis=.Horizontal, count=4}
	close_stops.stops[0] = {0, Color{0, 0, 0, 1}}
	close_stops.stops[1] = {0.49999975, Color{0, 0, 0, 1}}
	close_stops.stops[2] = {0.50000025, Color{1, 1, 1, 1}}
	close_stops.stops[3] = {1, Color{1, 1, 1, 1}}
	close_stop_midpoint := issue248_gradient_color_at(close_stops, 0.5)
	testing.expect(t, issue248_gradient_is_valid(close_stops) &&
		close_stop_midpoint == Color{0.5, 0.5, 0.5, 1},
		"a valid sub-micro-unit stop interval should interpolate across its full interval")

	record := issue248_gradient_gpu_record(valid_max)
	testing.expect(t, record.metadata[0] == 8 && record.positions[0][0] == 0 &&
		record.positions[0][1] == 0.15 && record.positions[0][2] == 0.3 &&
		record.positions[1][3] == 1 && record.colors[7] == [4]f32{0.94, 0.74, 0.26, 0.8},
		"GPU records should preserve bounded stop count, positions and linear-alpha colors")
}

@(test)
test_issue248_multistop_gradient_sidecar_shares_and_retires_definitions :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	ui, build := begin_frame(&rt)
	if !build {
		testing.expect(t, false, "gradient sharing fixture should begin its frame")
		return
	}
	container_begin_ex(&ui, .Root, ISSUE248_GRADIENT_TEST_ROOT,
		key="issue248-gradient-root", explicit_key=true,
		style=layout_style(.Column, width=640, height=480))
	gradient := issue248_gradient_test_value()
	first := surface_begin(&ui, surface_core_color_role(.Surface), key=key_u64(1),
		style=layout_style(.Column, width=280, height=52), fill=gradient.stops[0].color)
	first_set := issue248_surface_gradient_set(&rt, first, gradient)
	surface_end(&ui)
	second := surface_begin(&ui, surface_core_color_role(.Surface), key=key_u64(2),
		style=layout_style(.Column, width=280, height=52), fill=gradient.stops[0].color)
	second_set := issue248_surface_gradient_set(&rt, second, gradient)
	surface_end(&ui)
	container_end(&ui)
	end_frame(&ui)

	state := issue248_gradient_state(&rt)
	shared_id := state.owners[first]
	count, has_count := state.reference_counts[shared_id]
	testing.expect(t, first_set && second_set && state != nil &&
		len(state.definitions) == 1 && len(state.owners) == 2 && has_count && count == 2,
		"identical immutable definitions should share one sparse record across retained surface owners")
	if state == nil { return }

	changed := issue248_gradient_test_value(color_variant=true)
	updated := issue248_surface_gradient_set(&rt, first, changed)
	updated_id := state.owners[first]
	old_count, old_present := state.reference_counts[shared_id]
	testing.expect(t, updated && updated_id != shared_id && old_present && old_count == 1 &&
			len(state.definitions) == 2,
		"changing one owner's stops should replace only its retained definition reference")

	removed := issue248_surface_gradient_set(&rt, second, ISSUE248_GRADIENT_DISABLED)
	old_present, old_count = false, 0
	old_count, old_present = state.reference_counts[shared_id]
	testing.expect(t, removed && !old_present && old_count == 0 && len(state.definitions) == 1,
		"removing the final reference should retire the immutable shared definition")

	_ = issue248_gradient_test_describe(&rt, include_surface=false)
	testing.expect(t, len(state.owners) == 0 && len(state.definitions) == 0,
		"retiring retained surfaces should release all sparse gradient descriptors")
}

@(test)
test_issue248_multistop_gradient_respects_accessibility_appearance :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	owner := issue248_gradient_test_describe(&rt, issue248_gradient_test_value())
	state := issue248_gradient_state(&rt)
	testing.expect(t, owner != 0 && state != nil && len(state.owners) == 1,
		"a used gradient should allocate a sparse runtime sidecar")
	if owner == 0 || state == nil { return }

	node := rt.nodes[owner]
	node.style_environment.accessibility.reduce_transparency = true
	gradient, declared, enabled := issue248_surface_gradient_resolve(&rt, owner)
	all_opaque := true
	for index in 0..<int(gradient.count) {
		if gradient.stops[index].color.a != 1 { all_opaque = false }
	}
	testing.expect(t, declared && enabled && all_opaque,
		"Reduce Transparency should preserve the gradient while making all stops opaque")

	node.style_environment.accessibility.reduce_transparency = false
	node.style_environment.accessibility.increased_contrast = true
	gradient, declared, enabled = issue248_surface_gradient_resolve(&rt, owner)
	testing.expect(t, declared && !enabled && gradient.count == 3 &&
		gradient.stops[0].color == issue248_gradient_test_value().stops[0].color,
		"Increase Contrast should disable decorative interpolation for the renderer's solid first-stop fallback")

	node.style_environment.accessibility.reduce_transparency = true
	gradient, declared, enabled = issue248_surface_gradient_resolve(&rt, owner)
	testing.expect(t, declared && !enabled && gradient.stops[0].color.a == 1,
		"combined Increase Contrast and Reduce Transparency should keep the solid fallback opaque")
}

@(test)
test_issue248_flat_surface_allocates_no_gradient_sidecar :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	_ = issue248_gradient_test_describe(&rt)
	testing.expect(t, rt.issue248_gradients == nil,
		"ordinary flat surfaces should not allocate optional gradient storage")
}

@(test)
test_issue248_radial_gradient_field_uses_owner_relative_elliptical_coordinates :: proc(t: ^testing.T) {
	gradient := issue248_radial_gradient{center={0.35, 0.3}, radii={0.6, 0.5}, count=3}
	gradient.stops[0] = {0, Color{0, 0, 0, 1}}
	gradient.stops[1] = {0.5, Color{0.8, 0.6, 0.3, 1}}
	gradient.stops[2] = {1, Color{1, 1, 1, 1}}
	bounds := Rect{10, 20, 200, 100}
	center := [2]f32{bounds.x+bounds.w*gradient.center[0], bounds.y+bounds.h*gradient.center[1]}
	half_radius_x := [2]f32{center[0]+bounds.w*gradient.radii[0]*0.5, center[1]}
	radius_x := [2]f32{center[0]+bounds.w*gradient.radii[0], center[1]}
	radius_y := [2]f32{center[0], center[1]+bounds.h*gradient.radii[1]}
	center_color := issue248_radial_gradient_color_at(
		gradient, issue248_radial_gradient_coordinate(bounds, gradient, center),
	)
	half_radius_color := issue248_radial_gradient_color_at(
		gradient, issue248_radial_gradient_coordinate(bounds, gradient, half_radius_x),
	)
	x_edge := issue248_radial_gradient_coordinate(bounds, gradient, radius_x)
	y_edge := issue248_radial_gradient_coordinate(bounds, gradient, radius_y)
	testing.expect(t, issue248_radial_gradient_is_valid(gradient) && center_color == gradient.stops[0].color &&
		abs(half_radius_color.r-gradient.stops[1].color.r) < 0.00001 &&
		abs(half_radius_color.g-gradient.stops[1].color.g) < 0.00001 &&
		abs(half_radius_color.b-gradient.stops[1].color.b) < 0.00001 &&
		abs(x_edge-1) < 0.00001 &&
		abs(y_edge-1) < 0.00001,
		"an off-center radial field should reach the shared stop evaluator at its elliptical owner-relative radii")
	testing.expect(t, issue248_radial_gradient_coordinate(Rect{0, 0, 0, 100}, gradient, center) == 0,
		"degenerate owner bounds should resolve to the first stop without division by zero")
	bad_radii := gradient
	bad_radii.radii[0] = 0
	testing.expect(t, issue248_radial_gradient_coordinate(bounds, bad_radii, center) == 0,
		"invalid elliptical radii should not propagate NaN into the field evaluator")
}

@(test)
test_issue248_radial_gradient_validation_is_bounded_and_reuses_stop_contract :: proc(t: ^testing.T) {
	gradient := issue248_radial_gradient{center={0.25, 0.6}, radii={0.4, 0.7}, count=2}
	gradient.stops[0] = {0, Color{0.1, 0.2, 0.3, 0.75}}
	gradient.stops[1] = {1, Color{0.9, 0.8, 0.7, 0.75}}
	linear := Issue248_Linear_Gradient{axis=.Horizontal, count=gradient.count, stops=gradient.stops}
	shared_midpoint := issue248_gradient_color_at(linear, 0.5)
	radial_midpoint := issue248_radial_gradient_color_at(gradient, 0.5)
	testing.expect(t, issue248_radial_gradient_is_valid(gradient) &&
		shared_midpoint == radial_midpoint && abs(shared_midpoint.r-0.5) < 0.00001 &&
		abs(shared_midpoint.g-0.5) < 0.00001 && abs(shared_midpoint.b-0.5) < 0.00001 &&
		shared_midpoint.a == 0.75,
		"radial evaluation should use the same bounded, equal-alpha stop interpolation as linear gradients")

	bad := gradient
	bad.center[0] = 1.01
	testing.expect(t, !issue248_radial_gradient_is_valid(bad), "owner-relative centers outside the normalized bounds should be rejected")
	bad = gradient
	bad.radii[1] = 0
	testing.expect(t, !issue248_radial_gradient_is_valid(bad), "elliptical radii must be finite and strictly positive")
	bad = gradient
	bad.count = ISSUE248_GRADIENT_MAX_STOPS+1
	testing.expect(t, !issue248_radial_gradient_is_valid(bad), "radial gradients must keep the shared stop-count bound")
	bad = gradient
	bad.stops[1].color.a = 0.5
	testing.expect(t, !issue248_radial_gradient_is_valid(bad), "radial gradients must preserve the current equal-alpha stop contract")
	testing.expect(t, issue248_radial_gradient_is_valid(issue248_radial_gradient_disabled),
		"the zero-value radial descriptor should represent the disabled state")
}
