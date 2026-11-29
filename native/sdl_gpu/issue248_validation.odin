package alicorn_sdl_gpu

// Native pixel-equivalence fixture for the private issue #248 retained surface
// effect sidecar. This intentionally uses owned textures and never creates a
// window or swapchain.

import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "core:time"
import alicorn "../../runtime"
import cpu_renderer "../../renderer/cpu"
import "vendor:sdl3"

ISSUE248_GPU_LOGICAL_WIDTH :: 256
ISSUE248_GPU_LOGICAL_HEIGHT :: 128
ISSUE248_GPU_MAX_WIDTH :: ISSUE248_GPU_LOGICAL_WIDTH*2
ISSUE248_GPU_MAX_HEIGHT :: ISSUE248_GPU_LOGICAL_HEIGHT*2
ISSUE248_GPU_CASES :: [6]Issue248_GPU_Case{
	{"initial", 12, 104, 2},
	{"move-owner", 24, 104, 2},
	{"resize-owner", 24, 112, 2},
	{"remove-one-layer", 24, 112, 1},
	{"remove-all-layers", 24, 112, 0},
	{"reinsert-layers", 12, 104, 2},
}
ISSUE248_GPU_SCALES :: [4]f32{1, 1.25, 1.5, 2}
ISSUE248_GRADIENT_GPU_CASES :: [4]Issue248_Gradient_GPU_Case{
	{"horizontal-3-stop-rectangle", .Horizontal, 3, {7, 7, 7, 7}, false, false},
	{"vertical-8-stop-per-corner", .Vertical, 8, {15, 4, 11, 2}, false, false},
	{"narrow-stop-interval", .Horizontal, 4, {}, true, false},
	{"radial-off-center-4-stop-per-corner", .None, 4, {13, 4, 9, 2}, false, true},
}
ISSUE248_RADIAL_GPU_CASES :: [7]Issue248_Radial_GPU_Case{
	{"centered-contained-ellipse-rectangle", {0.5, 0.5}, {0.2, 0.25}, false},
	{"highlight-near-top-left", {0.14, 0.18}, {0.12, 0.15}, false},
	{"highlight-near-top-right", {0.86, 0.18}, {0.12, 0.15}, false},
	{"highlight-near-bottom-left", {0.14, 0.82}, {0.12, 0.15}, false},
	{"highlight-near-bottom-right", {0.86, 0.82}, {0.12, 0.15}, false},
	{"same-field-rectangle", {0.5, 0.5}, {0.22, 0.28}, false},
	{"same-field-rounded", {0.5, 0.5}, {0.22, 0.28}, true},
}

Issue248_Gradient_GPU_Case :: struct {
	name: string,
	axis: alicorn.Surface_Gradient_Axis,
	stop_count: u8,
	corners: alicorn.Surface_Corner_Radii,
	narrow_interval: bool,
	radial: bool,
}

Issue248_Radial_GPU_Case :: struct {
	name: string,
	center: [2]f32,
	radii: [2]f32,
	rounded: bool,
}

Issue248_GPU_Case :: struct {
	name: string,
	panel_x: f32,
	owner_width: f32,
	layer_count: u8,
}

issue248_gpu_stack :: proc(count: u8, negative_control := false) -> alicorn.Issue248_Surface_Effect_Stack {
	stroke_fill := alicorn.Color{0.22, 0.34, 0.47, 1}
	if negative_control { stroke_fill = alicorn.Color{0.86, 0.08, 0.64, 1} }
	stack := alicorn.Issue248_Surface_Effect_Stack{count=count}
	if count > 0 {
		stack.layers[0] = alicorn.Issue248_Surface_Effect_Layer{
			kind=.Inset_Fill,
			inset=1.5,
			color=alicorn.Color{0.22, 0.34, 0.47, 1},
		}
	}
	if count > 1 {
		stack.layers[1] = alicorn.Issue248_Surface_Effect_Layer{
			kind=.Stroke,
			inset=4,
			color=alicorn.Color{0.22, 0.34, 0.47, 1},
			stroke_fill=stroke_fill,
			stroke=alicorn.Paint_Stroke{color=alicorn.Color{0.92, 0.69, 0.38, 1}, width=1.5},
			stroke_placement=.Inside,
		}
	}
	return stack
}

issue248_gradient_gpu_describe :: proc(
	rt: ^alicorn.Runtime,
	scenario: Issue248_Gradient_GPU_Case,
	negative_control := false,
) -> (owner: alicorn.Node_ID, ok: bool) {
	if rt == nil || scenario.stop_count < 2 || scenario.stop_count > alicorn.ISSUE248_GRADIENT_MAX_STOPS { return }
	alicorn.invalidate_root(rt, "issue 248 multi-stop gradient GPU fixture")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	clip_shape := alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{13, 5, 10, 3})
	if scenario.narrow_interval {
		clip_shape = alicorn.Surface_Shape{kind=.Rectangle}
	}
	alicorn.container_begin(
		&ui,
		.Root,
		label="issue248-gradient-gpu-root",
		key=alicorn.key_string("issue248-gradient-gpu-root"),
		style=alicorn.layout_style(.Column, width=ISSUE248_GPU_LOGICAL_WIDTH, height=ISSUE248_GPU_LOGICAL_HEIGHT,
			clip=true, align=.Start),
		color=alicorn.Color{0.035, 0.045, 0.065, 1},
	)
	clip := alicorn.surface_begin(
		&ui,
		alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-gradient-gpu-clip"),
		style=alicorn.layout_style(.Column, width=184, height=84, clip=true, align=.Start),
		shape=clip_shape,
		fill=alicorn.Color{0.065, 0.08, 0.11, 1},
		label="gradient clipping surface",
	)
	if clip == 0 { return }
	gradient := alicorn.Issue248_Linear_Gradient{axis=scenario.axis, count=scenario.stop_count}
	for index in 0..<int(scenario.stop_count) {
		if scenario.narrow_interval {
			positions := [4]f32{0, 0.49999975, 0.50000025, 1}
			color := alicorn.Color{0, 0, 0, 1}
			if index >= 2 { color = {1, 1, 1, 1} }
			gradient.stops[index] = {positions[index], color}
			continue
		}
		position := f32(index)/f32(scenario.stop_count-1)
		if index > 0 && index < int(scenario.stop_count)-1 {
			if index == 1 { position = 0.13 }
			if index == int(scenario.stop_count)-2 && index != 1 { position = 0.81 }
		}
		color := alicorn.Color{
			0.12 + 0.78*position,
			0.18 + 0.52*(1-position),
			0.88 - 0.64*position,
			0.88,
		}
		if index == 1 {
			if scenario.radial {
				// Keep the pixel-nearest-center probe stable at fractional scales;
				// the separate t=0.47 sample checks a changing radial interval.
				color = gradient.stops[0].color
			} else {
				color = {0.95, 0.32, 0.12, 0.88}
				if negative_control { color = {0.18, 0.92, 0.96, 0.88} }
			}
		}
		gradient.stops[index] = {position, color}
	}
	owner_shape := alicorn.surface_shape_rounded_corners(scenario.corners)
	if alicorn.surface_corner_radii_is_zero(scenario.corners) {
		// A zero-radius per-corner shape is semantically rectangular, but the
		// SDL shader path intentionally accepts only Rectangle or genuinely
		// rounded shapes. Use the canonical rectangle for this edge-case fixture.
		owner_shape = alicorn.Surface_Shape{kind=.Rectangle}
	}
	owner = alicorn.surface_begin(
		&ui,
		alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-gradient-gpu-owner"),
		style=alicorn.layout_style(.Column, width=1 if scenario.narrow_interval else 228,
			height=68, clip=true, align=.Start),
		shape=owner_shape,
		fill=gradient.stops[0].color,
		label="uneven multi-stop gradient",
	)
	gradient_declared := false
	if scenario.radial {
		radial := alicorn.issue248_radial_gradient{
			center={0.31, 0.28}, radii={0.66, 0.82},
			count=gradient.count, stops=gradient.stops,
		}
		gradient_declared = alicorn.issue248_surface_radial_gradient_set(rt, owner, radial)
	} else {
		gradient_declared = alicorn.issue248_surface_gradient_set(rt, owner, gradient)
	}
	if owner == 0 || !gradient_declared { return owner, false }
	if scenario.narrow_interval && !alicorn.position_child(&ui, owner, alicorn.positioned(0, 0, clip=true)) {
		return owner, false
	}
	alicorn.surface_end(&ui)
	overlay := alicorn.surface_begin(
		&ui,
		alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-gradient-gpu-transparent-overlap"),
		style=alicorn.layout_style(.Column, width=74, height=36, clip=true),
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{6, 2, 8, 4}),
		fill=alicorn.Color{0.12, 0.76, 0.7, 0.42},
		label="transparent gradient overlap",
	)
	if overlay == 0 || !alicorn.position_child(&ui, overlay, alicorn.positioned(122, 26, clip=true)) {
		return owner, false
	}
	alicorn.surface_end(&ui)
	alicorn.surface_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return owner, true
}

issue248_gpu_describe :: proc(
	rt: ^alicorn.Runtime,
	scenario: Issue248_GPU_Case,
	integrated: bool,
	negative_control := false,
) -> (owner: alicorn.Node_ID, ok: bool) {
	if rt == nil { return }
	alicorn.invalidate_root(rt, "issue 248 offscreen render fixture")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(
		&ui, .Root,
		label="issue248-gpu-root",
		key=alicorn.key_string("issue248-gpu-root"),
		style=alicorn.layout_style(.Column, width=ISSUE248_GPU_LOGICAL_WIDTH, height=ISSUE248_GPU_LOGICAL_HEIGHT),
		color=alicorn.Color{0.035, 0.045, 0.065, 1},
	)
	panel := alicorn.surface_begin(
		&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-gpu-clipped-panel"),
		style=alicorn.layout_style(.Column, width=128, height=88, padding=8, align=.Start, clip=true),
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{14, 5, 10, 3}),
		fill=alicorn.Color{0.065, 0.085, 0.115, 1},
		label="nested clip parent",
	)
	owner = alicorn.surface_begin(
		&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-gpu-effect-owner"),
		style=alicorn.layout_style(.Column, width=scenario.owner_width, height=54, align=.Start, clip=true),
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{13, 4, 9, 2}),
		fill=alicorn.Color{0.10, 0.13, 0.18, 1},
		stroke=alicorn.Paint_Stroke{color=alicorn.Color{0.25, 0.31, 0.39, 1}, width=1},
		stroke_placement=.Inside,
		label="retained effect owner",
	)
	stack := issue248_gpu_stack(scenario.layer_count, negative_control)
	if integrated {
		if !alicorn.issue248_surface_effect_stack_set(rt, owner, stack) {
			rt.diagnostic = "issue 248 GPU fixture could not declare the owner effect stack"
			return owner, false
		}
	} else {
		for index in 0..<int(stack.count) {
			layer := stack.layers[index]
			fill := layer.color
			if layer.kind == .Stroke { fill = layer.stroke_fill }
			shape := alicorn.issue248_surface_effect_layer_shape(
				alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{13, 4, 9, 2}),
				layer.inset,
			)
			layer_id := alicorn.surface_begin(
				&ui, alicorn.surface_core_color_role(.Surface),
				key=alicorn.key_string(fmt.tprintf("issue248-gpu-direct-layer-%d", index)),
				style=alicorn.layout_style(
					.Column,
					width=scenario.owner_width-2*layer.inset,
					height=54-2*layer.inset,
					clip=true,
				),
				shape=shape,
				fill=fill,
				stroke=layer.stroke,
				stroke_placement=layer.stroke_placement,
				label="directly composed decorative layer",
			)
			if layer_id == 0 || !alicorn.position_child(&ui, layer_id,
				alicorn.positioned(layer.inset, layer.inset, clip=true)) {
				return owner, false
			}
			alicorn.surface_end(&ui)
		}
	}
	overlay := alicorn.surface_begin(
		&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-gpu-transparent-overlap"),
		style=alicorn.layout_style(.Column, width=48, height=20, clip=true),
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{5, 5, 5, 5}),
		fill=alicorn.Color{0.12, 0.70, 0.72, 0.48},
		label="transparent painter-order overlay",
	)
	if overlay == 0 || !alicorn.position_child(&ui, overlay, alicorn.positioned(72, 18, clip=true)) {
		return owner, false
	}
	alicorn.surface_end(&ui)
	alicorn.surface_end(&ui)
	clip_witness := alicorn.surface_begin(
		&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-gpu-parent-clip-witness"),
		style=alicorn.layout_style(.Column, width=36, height=18, clip=true),
		shape=alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{4, 2, 3, 1}),
		fill=alicorn.Color{0.72, 0.24, 0.16, 0.68},
		label="surface clipped by rounded parent bounds",
	)
	if clip_witness == 0 || !alicorn.position_child(&ui, clip_witness, alicorn.positioned(106, 64, clip=true)) {
		return owner, false
	}
	alicorn.surface_end(&ui)
	alicorn.surface_end(&ui)
	if !alicorn.position_child(&ui, panel, alicorn.positioned(scenario.panel_x, 18, clip=true)) {
		return owner, false
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return owner, true
}

// Compare the complete ordered surface paint stream before SDL initializes.
// Owner IDs and the private layer-index tag are runtime-local implementation
// details; resolved payload, placement, clip, opacity, and shape must agree.
issue248_cpu_commands_equal :: proc(
	left_rt, right_rt: ^alicorn.Runtime,
	left, right: []alicorn.Paint_Command,
	case_name: string,
	expected_mismatch := false,
) -> bool {
	if len(left) != len(right) {
		fmt.eprintln("issue248_cpu_command_count_mismatch", "case", case_name,
			"direct", len(left), "retained", len(right))
		return false
	}
	for command, index in left {
		other := right[index]
		if command.bounds != other.bounds || command.clip != other.clip || command.opacity != other.opacity ||
		   command.translation != other.translation || command.stroke_placement != other.stroke_placement ||
		   command.semantic_surface_gradient != other.semantic_surface_gradient {
			fmt.println("issue248_cpu_stream_mismatch", "case", case_name,
				"expected_negative_control", expected_mismatch, "command", index,
				"direct", command, "retained", other)
			return false
		}
		switch payload in command.payload {
		case alicorn.Surface_Paint:
			other_payload, valid := other.payload.(alicorn.Surface_Paint)
			if !valid || payload != other_payload {
				fmt.println("issue248_cpu_stream_mismatch", "case", case_name,
					"expected_negative_control", expected_mismatch, "command", index,
					"direct_payload", payload, "retained_payload", other.payload)
				return false
			}
			shape, shape_ok := alicorn.paint_command_surface_shape_resolve(left_rt, command)
			other_shape, other_shape_ok := alicorn.paint_command_surface_shape_resolve(right_rt, other)
			if !shape_ok || !other_shape_ok || shape != other_shape {
				fmt.println("issue248_cpu_stream_mismatch", "case", case_name,
					"expected_negative_control", expected_mismatch, "command", index,
					"direct", shape, shape_ok, "retained", other_shape, other_shape_ok)
				return false
			}
		case alicorn.Backdrop_Effect_Paint, alicorn.Lighting_Group_Paint, alicorn.Icon_Paint,
		     alicorn.Image_Paint, alicorn.Text_Paint, alicorn.Geometry_Paint:
			fmt.println("issue248_cpu_stream_mismatch", "case", case_name,
				"expected_negative_control", expected_mismatch, "unexpected_payload", index)
			return false
		}
	}
	return true
}

issue248_cpu_display_equal :: proc(
	left_rt, right_rt: ^alicorn.Runtime,
	case_name: string,
	expected_mismatch := false,
) -> bool {
	left, left_ok := alicorn.paint_display_list(left_rt)
	right, right_ok := alicorn.paint_display_list(right_rt)
	return left_ok && right_ok && issue248_cpu_commands_equal(
		left_rt, right_rt, left.commands, right.commands, case_name, expected_mismatch,
	)
}

issue248_cpu_validation :: proc() -> bool {
	direct := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
	defer alicorn.destroy_runtime(&direct)
	integrated := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
	defer alicorn.destroy_runtime(&integrated)
	previous_direct_owner, previous_integrated_owner := alicorn.Node_ID(0), alicorn.Node_ID(0)
	for scenario in ISSUE248_GPU_CASES {
		owner_direct, direct_ok := issue248_gpu_describe(&direct, scenario, false)
		if !direct_ok { return false }
		owner_integrated, integrated_ok := issue248_gpu_describe(&integrated, scenario, true)
		if !integrated_ok { return false }
		if previous_direct_owner != 0 && owner_direct != previous_direct_owner { return false }
		if previous_integrated_owner != 0 && owner_integrated != previous_integrated_owner { return false }
		previous_direct_owner, previous_integrated_owner = owner_direct, owner_integrated
		if !issue248_cpu_display_equal(&direct, &integrated, scenario.name) { return false }

		fresh := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
		fresh_owner, fresh_ok := issue248_gpu_describe(&fresh, scenario, true)
		fresh_stream_ok := fresh_ok && fresh_owner != 0 &&
			issue248_cpu_display_equal(&integrated, &fresh, fmt.tprintf("%s-fresh", scenario.name))
		alicorn.destroy_runtime(&fresh)
		if !fresh_stream_ok { return false }
	}

	// The changed stroke_fill is a deliberate negative control for the exact
	// mismatch that could otherwise make direct and retained scenes differ.
	scenario := ISSUE248_GPU_CASES[0]
	if _, ok := issue248_gpu_describe(&direct, scenario, false); !ok { return false }
	negative := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
	defer alicorn.destroy_runtime(&negative)
	if _, ok := issue248_gpu_describe(&negative, scenario, true, true); !ok { return false }
	direct_view, direct_view_ok := alicorn.paint_display_list(&direct)
	negative_view, negative_view_ok := alicorn.paint_display_list(&negative)
	if !direct_view_ok || !negative_view_ok { return false }
	if issue248_cpu_commands_equal(
		&direct, &negative, direct_view.commands, negative_view.commands,
		"stroke-fill-negative-control", true,
	) {
		fmt.eprintln("issue248_cpu_negative_control_not_detected")
		return false
	}
	fmt.println("issue248_cpu_validation", "RESULT", "PASS", "cases", len(ISSUE248_GPU_CASES),
		"fresh_runtime_parity", true, "stroke_fill_negative_control_rejected", true)
	return true
}

issue248_gpu_runtime_readback :: proc(
	renderers: ^Blend_Validation_Renderers,
	scenario: Issue248_GPU_Case,
	target: ^sdl3.GPUTexture,
	transfer: ^sdl3.GPUTransferBuffer,
	width, height: u32,
	scale: f32,
	pixels: []u8,
	negative_control := false,
	elapsed_ns: ^i64 = nil,
) -> bool {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
	defer alicorn.destroy_runtime(&rt)
	if _, ok := issue248_gpu_describe(&rt, scenario, true, negative_control); !ok { return false }
	view, view_ok := alicorn.paint_display_list(&rt)
	if !view_ok { return false }
	saved_text_runtime := renderers.text.runtime
	saved_geometry_runtime := renderers.geometry.runtime
	saved_solid_runtime := renderers.solid.runtime
	defer {
		renderers.text.runtime = saved_text_runtime
		renderers.geometry.runtime = saved_geometry_runtime
		renderers.solid.runtime = saved_solid_runtime
	}
	renderers.text.runtime = &rt
	renderers.geometry.runtime = &rt
	renderers.solid.runtime = &rt
	started := time.now()
	readback_ok := issue248_gpu_readback(renderers, &rt, view.commands, target, transfer, width, height, scale, pixels)
	if elapsed_ns != nil { elapsed_ns^ = time.duration_nanoseconds(time.since(started)) }
	return readback_ok
}

issue248_gpu_write_ppm :: proc(path: string, width, height: u32, pixels: []u8) -> bool {
	if len(pixels) != int(width*height*4) { return false }
	builder := strings.builder_make(allocator=context.temp_allocator)
	fmt.sbprintf(&builder, "P6\n%d %d\n255\n", width, height)
	for index in 0..<int(width*height) {
		for channel in 0..<3 { strings.write_byte(&builder, pixels[index*4+channel]) }
	}
	return os.write_entire_file(path, strings.to_string(builder)) == nil
}

issue248_gpu_write_difference_ppm :: proc(path: string, width, height: u32, left, right: []u8) -> bool {
	if len(left) != len(right) || len(left) != int(width*height*4) { return false }
	builder := strings.builder_make(allocator=context.temp_allocator)
	fmt.sbprintf(&builder, "P6\n%d %d\n255\n", width, height)
	for pixel in 0..<int(width*height) {
		for channel in 0..<3 {
			delta := abs(int(left[pixel*4+channel])-int(right[pixel*4+channel]))
			strings.write_byte(&builder, u8(min(255, delta*8)))
		}
	}
	return os.write_entire_file(path, strings.to_string(builder)) == nil
}

issue248_gpu_readback :: proc(
	renderers: ^Blend_Validation_Renderers,
	rt: ^alicorn.Runtime,
	display: []alicorn.Paint_Command,
	target: ^sdl3.GPUTexture,
	transfer: ^sdl3.GPUTransferBuffer,
	width, height: u32,
	scale: f32,
	pixels: []u8,
	force_cpu_gradient_reference := false,
) -> bool {
	device := renderers.solid.device
	command := sdl3.AcquireGPUCommandBuffer(device)
	if command == nil { fmt.println("issue248_gpu_acquire_failed", "SDL_error", sdl3.GetError()); return false }
	submitted := false
	defer if !submitted { _ = sdl3.CancelGPUCommandBuffer(command) }
	clear_info := make_color_target(target, sdl3.FColor{0.035, 0.045, 0.065, 1}, false)
	clear_pass := sdl3.BeginGPURenderPass(command, &clear_info, 1, nil)
	if clear_pass == nil { fmt.println("issue248_gpu_clear_failed", "SDL_error", sdl3.GetError()); return false }
	sdl3.EndGPURenderPass(clear_pass)
	if !draw_display_list(command, target, width, height,
		&renderers.text, &renderers.geometry, &renderers.solid, display, scale, scale,
		enable_issue248_gradient_shader=!force_cpu_gradient_reference,
		clear_background=false) {
		fmt.println("issue248_gpu_draw_failed", "scale", scale, "commands", len(display), "SDL_error", sdl3.GetError())
		return false
	}
	copy_pass := sdl3.BeginGPUCopyPass(command)
	if copy_pass == nil { fmt.println("issue248_gpu_copy_pass_failed", "SDL_error", sdl3.GetError()); return false }
	sdl3.DownloadFromGPUTexture(
		copy_pass,
		{texture=target, w=width, h=height, d=1},
		{transfer_buffer=transfer, pixels_per_row=width, rows_per_layer=height},
	)
	sdl3.EndGPUCopyPass(copy_pass)
	fence := sdl3.SubmitGPUCommandBufferAndAcquireFence(command)
	submitted = true
	if fence == nil { fmt.println("issue248_gpu_submit_failed", "SDL_error", sdl3.GetError()); return false }
	defer sdl3.ReleaseGPUFence(device, fence)
	native_text_commit_submission(&renderers.text)
	native_surface_commit_submission(&renderers.geometry)
	native_solid_commit_submission(&renderers.solid)
	fences := [1]^sdl3.GPUFence{fence}
	if !sdl3.WaitForGPUFences(device, true, &fences[0], 1) {
		fmt.println("issue248_gpu_fence_wait_failed", "SDL_error", sdl3.GetError())
		return false
	}
	mapped := sdl3.MapGPUTransferBuffer(device, transfer, false)
	if mapped == nil { fmt.println("issue248_gpu_map_failed", "SDL_error", sdl3.GetError()); return false }
	copy(pixels, (cast([^]u8)mapped)[:len(pixels)])
	sdl3.UnmapGPUTransferBuffer(device, transfer)
	_ = rt
	return true
}

issue248_gpu_gradient_validation :: proc(
	device: ^sdl3.GPUDevice,
	renderers: ^Blend_Validation_Renderers,
) -> bool {
	if device == nil || renderers == nil { return false }
	if !native_shader_supported(sdl3.GetGPUShaderFormats(device), {.MSL}) {
		// DXIL/SPIR-V artifacts are an outstanding cross-backend task. Keep the
		// CPU fallback coverage active on those drivers without claiming shader
		// execution was validated there.
		fmt.println("issue248_gpu_gradient_shader", "RESULT", "UNAVAILABLE", "driver", sdl3.GetGPUDeviceDriver(device),
			"reason", "SDL_GPU shader artifacts are currently generated only for Metal")
		return true
	}
	if err := os.make_directory_all("out/issue248-gradient-gpu"); err != nil && err != .Exist { return false }
	max_width, max_height := u32(ISSUE248_GPU_MAX_WIDTH), u32(ISSUE248_GPU_MAX_HEIGHT)
	transfer := sdl3.CreateGPUTransferBuffer(device, {usage=.DOWNLOAD, size=max_width*max_height*4})
	if transfer == nil { fmt.println("issue248_gpu_gradient_transfer_create_failed", sdl3.GetError()); return false }
	defer sdl3.ReleaseGPUTransferBuffer(device, transfer)
	saved_text_runtime := renderers.text.runtime
	saved_geometry_runtime := renderers.geometry.runtime
	saved_solid_runtime := renderers.solid.runtime
	defer {
		renderers.text.runtime = saved_text_runtime
		renderers.geometry.runtime = saved_geometry_runtime
		renderers.solid.runtime = saved_solid_runtime
	}
	for scenario, scenario_index in ISSUE248_GRADIENT_GPU_CASES {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
		owner, described := issue248_gradient_gpu_describe(&rt, scenario)
		if !described || owner == 0 {
			fmt.eprintln("issue248_gpu_gradient_description_failed", "case", scenario.name, "diagnostic", rt.diagnostic)
			alicorn.destroy_runtime(&rt)
			return false
		}
		view, view_ok := alicorn.paint_display_list(&rt)
		if !view_ok { alicorn.destroy_runtime(&rt); return false }
		renderers.text.runtime = &rt
		renderers.geometry.runtime = &rt
		renderers.solid.runtime = &rt
		for scale, scale_index in ISSUE248_GPU_SCALES {
			width := u32(math.round_f32(f32(ISSUE248_GPU_LOGICAL_WIDTH)*scale))
			height := u32(math.round_f32(f32(ISSUE248_GPU_LOGICAL_HEIGHT)*scale))
			target := sdl3.CreateGPUTexture(device, {type=.D2, format=.R8G8B8A8_UNORM,
				usage={.COLOR_TARGET}, width=width, height=height,
				layer_count_or_depth=1, num_levels=1, sample_count=._1})
			if target == nil { alicorn.destroy_runtime(&rt); return false }
			shader_pixels := make([]u8, int(width*height*4), context.temp_allocator)
			cpu_pixels := make([]u8, int(width*height*4), context.temp_allocator)
			shader_ok := issue248_gpu_readback(renderers, &rt, view.commands, target, transfer,
				width, height, scale, shader_pixels)
			shader_used := renderers.solid.gradient_pipeline != nil && len(renderers.solid.draws) > 0
			if shader_used {
				shader_used = false
				for draw in renderers.solid.draws {
					if draw.gradient_index > 0 { shader_used = true; break }
				}
			}
			cpu_ok := shader_ok && shader_used && issue248_gpu_readback(renderers, &rt, view.commands, target, transfer,
				width, height, scale, cpu_pixels, force_cpu_gradient_reference=true)
			if target != nil { sdl3.ReleaseGPUTexture(device, target) }
			if !shader_ok || !shader_used || !cpu_ok {
				fmt.eprintln("issue248_gpu_gradient_shader_path_missing", "case", scenario.name, "scale", scale,
					"shader_draw", shader_used, "SDL_error", sdl3.GetError())
				for paint_command, command_index in view.commands {
					if paint_command.owner != owner || !paint_command.semantic_surface_gradient { continue }
					gradient, declared, enabled := alicorn.issue248_surface_gradient_resolve(&rt, owner)
					_, _, shape, _, material_valid := cpu_renderer.Solid_Material_For_Command(&rt, paint_command)
					draw: Native_Solid_Draw
					if command_index < len(renderers.solid.draws) { draw = renderers.solid.draws[command_index] }
					fmt.eprintln("issue248_gpu_gradient_shader_draw_detail", "command", command_index,
						"bounds", paint_command.bounds, "shape", shape.kind, "material_valid", material_valid,
						"declared", declared, "enabled", enabled, "stops", gradient.count,
						"vertex_count", draw.vertex_count, "gradient_index", draw.gradient_index)
				}
				alicorn.destroy_runtime(&rt)
				return false
			}
			if scenario.narrow_interval && scale == 1 {
				midpoint := shader_pixels[0:4]
				if abs(int(midpoint[0])-128) > 2 || abs(int(midpoint[1])-128) > 2 ||
				   abs(int(midpoint[2])-128) > 2 || midpoint[3] != 255 {
					fmt.eprintln("issue248_gpu_gradient_narrow_interval_sample_failed", "pixel", midpoint)
					alicorn.destroy_runtime(&rt)
					return false
				}
				fmt.println("issue248_gpu_gradient_narrow_interval_sample", "RESULT", "PASS", "pixel", midpoint)
			}
			if scenario.radial {
				resolved, declared, enabled := alicorn.issue248_surface_gradient_resolve(&rt, owner)
				owner_command := alicorn.Paint_Command{}
				owner_found := false
				for command in view.commands {
					if command.owner == owner && command.semantic_surface_gradient {
						owner_command = command
						owner_found = true
						break
					}
				}
				if !declared || !enabled || resolved.kind != .Radial || !owner_found ||
				   owner_command.bounds.w <= 0 || owner_command.bounds.h <= 0 {
					fmt.eprintln("issue248_gpu_radial_field_unavailable", "case", scenario.name)
					alicorn.destroy_runtime(&rt)
					return false
				}
				radial := alicorn.issue248_radial_gradient{
					center=resolved.center, radii=resolved.radii,
					count=resolved.count, stops=resolved.stops,
				}
				// The shader mesh uses bounds rounded to physical pixel edges.
				// Sample and evaluate against those same bounds at each scale.
				pixel_bounds := cpu_renderer.Solid_Unclipped_Pixel_Bounds(owner_command, scale, scale)
				samples_passed := true
				sample_targets := [2]f32{0, 0.47}
				// The radial surface is painted over the opaque clipping surface.
				// Compare the resolved framebuffer pixel, not the uncomposited stop
				// color returned by the fragment shader.
				backdrop := alicorn.Color{0.065, 0.08, 0.11, 1}
				for sample_t in sample_targets {
					field_x := resolved.center[0] + resolved.radii[0]*sample_t
					px := int(math.floor(pixel_bounds.x+field_x*pixel_bounds.w))
					py := int(math.floor(pixel_bounds.y+resolved.center[1]*pixel_bounds.h))
					px = clamp(px, 0, int(width)-1)
					py = clamp(py, 0, int(height)-1)
					sample_position := [2]f32{f32(px)+0.5, f32(py)+0.5}
					actual_t := alicorn.issue248_radial_gradient_coordinate(pixel_bounds, radial, sample_position)
					source := alicorn.issue248_gradient_stops_color_at(resolved.count, resolved.stops, actual_t)
					expected := alicorn.Color{
						source.r*source.a + backdrop.r*(1-source.a),
						source.g*source.a + backdrop.g*(1-source.a),
						source.b*source.a + backdrop.b*(1-source.a),
						1,
					}
					pixel_offset := (py*int(width)+px)*4
					actual := shader_pixels[pixel_offset:pixel_offset+4]
					expected_channels := [4]f32{expected.r, expected.g, expected.b, expected.a}
					expected_pixel: [4]u8
					for channel in 0..<4 {
						expected_byte := int(math.round_f32(clamp(expected_channels[channel], 0, 1)*255))
						expected_pixel[channel] = u8(expected_byte)
						if abs(int(actual[channel])-expected_byte) > 2 { samples_passed = false }
					}
					fmt.println("issue248_gpu_radial_sample", "case", scenario.name, "scale", scale,
						"requested_t", sample_t, "sample_t", actual_t, "expected", expected_pixel, "pixel", actual)
				}
				if !samples_passed {
					fmt.eprintln("issue248_gpu_radial_sample", "RESULT", "FAIL", "case", scenario.name, "scale", scale)
					alicorn.destroy_runtime(&rt)
					return false
				}
				fmt.println("issue248_gpu_radial_sample", "RESULT", "PASS", "case", scenario.name, "scale", scale)
			}
			shader_path := fmt.tprintf("out/issue248-gradient-gpu/%02d-%s-scale-%d-shader.ppm", scenario_index, scenario.name, scale_index)
			cpu_suffix := "cpu-reference"
			if scenario.narrow_interval { cpu_suffix = "cpu-tessellation-diagnostic" }
			cpu_path := fmt.tprintf("out/issue248-gradient-gpu/%02d-%s-scale-%d-%s.ppm",
				scenario_index, scenario.name, scale_index, cpu_suffix)
			if !issue248_gpu_write_ppm(shader_path, width, height, shader_pixels) ||
			   !issue248_gpu_write_ppm(cpu_path, width, height, cpu_pixels) {
				alicorn.destroy_runtime(&rt)
				return false
			}
			if scenario.narrow_interval {
				diff_path := fmt.tprintf("out/issue248-gradient-gpu/%02d-%s-scale-%d-diagnostic-diff.ppm",
					scenario_index, scenario.name, scale_index)
				if !issue248_gpu_write_difference_ppm(diff_path, width, height, shader_pixels, cpu_pixels) {
					alicorn.destroy_runtime(&rt)
					return false
				}
				// The two interior stops are only 5e-7 apart across a one-logical-
				// unit owner. Their tessellated CPU band is below raster coverage
				// precision, while the fragment shader still evaluates the pixel
				// center exactly. The dedicated midpoint assertion above validates
				// the shader's unclamped interpolation; this image is diagnostic,
				// not a meaningful pixel-parity comparison.
				fmt.println("issue248_gpu_gradient_pixel_parity", "RESULT", "SKIP", "case", scenario.name,
					"scale", scale, "reason", "subpixel stop band is below CPU tessellation raster resolution")
				continue
			}
			if scenario.radial {
				// The CPU path currently provides a tessellated visual fallback; the
				// shader acceptance samples the exact shared field at GPU pixel centers.
				fmt.println("issue248_gpu_gradient_pixel_parity", "RESULT", "SKIP", "case", scenario.name,
					"scale", scale, "reason", "radial CPU fallback is a tessellated approximation; exact field samples are checked above")
				continue
			}
			if !issue248_gpu_compare(fmt.tprintf("gradient-%s", scenario.name), scale, shader_pixels, cpu_pixels) {
				diff_path := fmt.tprintf("out/issue248-gradient-gpu/%02d-%s-scale-%d-diff.ppm", scenario_index, scenario.name, scale_index)
				_ = issue248_gpu_write_difference_ppm(diff_path, width, height, shader_pixels, cpu_pixels)
				alicorn.destroy_runtime(&rt)
				return false
			}
			fmt.println("issue248_gpu_gradient_pixel_parity", "RESULT", "PASS", "case", scenario.name,
				"scale", scale, "path", "SDL_GPU-MSL", "reference", "CPU-tessellation")
		}
		alicorn.destroy_runtime(&rt)
	}
	negative_rt := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
	negative_scenario := ISSUE248_GRADIENT_GPU_CASES[0]
	negative_owner, negative_described := issue248_gradient_gpu_describe(&negative_rt, negative_scenario, true)
	if !negative_described || negative_owner == 0 { alicorn.destroy_runtime(&negative_rt); return false }
	negative_view, negative_view_ok := alicorn.paint_display_list(&negative_rt)
	width := u32(math.round(f32(ISSUE248_GPU_LOGICAL_WIDTH)*1.5))
	height := u32(math.round(f32(ISSUE248_GPU_LOGICAL_HEIGHT)*1.5))
	negative_target := sdl3.CreateGPUTexture(device, {type=.D2, format=.R8G8B8A8_UNORM,
		usage={.COLOR_TARGET}, width=width, height=height, layer_count_or_depth=1, num_levels=1, sample_count=._1})
	if !negative_view_ok || negative_target == nil { alicorn.destroy_runtime(&negative_rt); return false }
	renderers.text.runtime = &negative_rt
	renderers.geometry.runtime = &negative_rt
	renderers.solid.runtime = &negative_rt
	negative_pixels := make([]u8, int(width*height*4), context.temp_allocator)
	negative_ok := issue248_gpu_readback(renderers, &negative_rt, negative_view.commands, negative_target, transfer,
		width, height, 1.5, negative_pixels)
	sdl3.ReleaseGPUTexture(device, negative_target)
	alicorn.destroy_runtime(&negative_rt)
	if !negative_ok { return false }
	baseline_rt := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
	baseline_owner, baseline_described := issue248_gradient_gpu_describe(&baseline_rt, negative_scenario)
	if !baseline_described || baseline_owner == 0 { alicorn.destroy_runtime(&baseline_rt); return false }
	baseline_view, baseline_view_ok := alicorn.paint_display_list(&baseline_rt)
	baseline_target := sdl3.CreateGPUTexture(device, {type=.D2, format=.R8G8B8A8_UNORM,
		usage={.COLOR_TARGET}, width=width, height=height, layer_count_or_depth=1, num_levels=1, sample_count=._1})
	if !baseline_view_ok || baseline_target == nil { alicorn.destroy_runtime(&baseline_rt); return false }
	renderers.text.runtime = &baseline_rt
	renderers.geometry.runtime = &baseline_rt
	renderers.solid.runtime = &baseline_rt
	baseline_pixels := make([]u8, int(width*height*4), context.temp_allocator)
	baseline_ok := issue248_gpu_readback(renderers, &baseline_rt, baseline_view.commands, baseline_target, transfer,
		width, height, 1.5, baseline_pixels)
	sdl3.ReleaseGPUTexture(device, baseline_target)
	alicorn.destroy_runtime(&baseline_rt)
	if !baseline_ok || !issue248_gpu_compare("gradient-stop-negative-control", 1.5,
		baseline_pixels, negative_pixels, true) { return false }
	fmt.println("issue248_gpu_gradient_validation", "RESULT", "PASS", "cases", len(ISSUE248_GRADIENT_GPU_CASES),
		"scales", ISSUE248_GPU_SCALES, "shader", "SDL_GPU-MSL", "reference", "CPU-tessellation",
		"negative_control", "middle-stop-color")
	return true
}

issue248_gpu_radial_oracle_gradient :: proc(scenario: Issue248_Radial_GPU_Case) -> alicorn.issue248_radial_gradient {
	gradient := alicorn.issue248_radial_gradient{
		center=scenario.center, radii=scenario.radii, count=4,
	}
	gradient.stops[0] = {0, alicorn.Color{0.08, 0.18, 0.78, 1}}
	gradient.stops[1] = {0.23, alicorn.Color{0.92, 0.25, 0.12, 1}}
	gradient.stops[2] = {0.71, alicorn.Color{0.16, 0.82, 0.42, 1}}
	gradient.stops[3] = {1, alicorn.Color{0.94, 0.78, 0.18, 1}}
	return gradient
}

issue248_gpu_radial_oracle_describe :: proc(
	rt: ^alicorn.Runtime,
	scenario: Issue248_Radial_GPU_Case,
) -> (owner: alicorn.Node_ID, ok: bool) {
	if rt == nil { return }
	alicorn.invalidate_root(rt, "issue 248 full-interior radial GPU oracle")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(
		&ui, .Root,
		key=alicorn.key_string("issue248-radial-oracle-root"),
		style=alicorn.layout_style(.Column, width=ISSUE248_GPU_LOGICAL_WIDTH,
			height=ISSUE248_GPU_LOGICAL_HEIGHT, padding=8, align=.Start),
		color=alicorn.Color{0.035, 0.045, 0.065, 1},
	)
	shape := alicorn.Surface_Shape{kind=.Rectangle}
	if scenario.rounded {
		shape = alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{13, 5, 10, 3})
	}
	gradient := issue248_gpu_radial_oracle_gradient(scenario)
	owner = alicorn.surface_begin(
		&ui, alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string("issue248-radial-oracle-owner"),
		style=alicorn.layout_style(.Column, width=228, height=68),
		shape=shape, fill=gradient.stops[0].color,
		label="analytic radial oracle surface",
	)
	ok = owner != 0 && alicorn.issue248_surface_radial_gradient_set(rt, owner, gradient)
	alicorn.surface_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

issue248_gpu_radial_analytic_compare :: proc(
	name: string,
	scale: f32,
	width, height: u32,
	pixels: []u8,
	pixel_bounds: alicorn.Rect,
	gradient: alicorn.issue248_radial_gradient,
	margin: int,
) -> bool {
	x0 := max(0, int(pixel_bounds.x)+margin)
	y0 := max(0, int(pixel_bounds.y)+margin)
	x1 := min(int(width), int(pixel_bounds.x+pixel_bounds.w)-margin)
	y1 := min(int(height), int(pixel_bounds.y+pixel_bounds.h)-margin)
	if x1 <= x0 || y1 <= y0 || len(pixels) < int(width*height*4) { return false }
	different_pixels := 0
	max_channel_delta := 0
	first_mismatch := false
	for y in y0..<y1 {
		for x in x0..<x1 {
			position := [2]f32{f32(x)+0.5, f32(y)+0.5}
			t := alicorn.issue248_radial_gradient_coordinate(pixel_bounds, gradient, position)
			color := alicorn.issue248_radial_gradient_color_at(gradient, t)
			expected_f32 := [4]f32{color.r, color.g, color.b, color.a}
			expected: [4]u8
			pixel_bad := false
			actual_offset := (y*int(width)+x)*4
			for channel in 0..<4 {
				expected[channel] = u8(int(math.round_f32(clamp(expected_f32[channel], 0, 1)*255)))
				delta := abs(int(pixels[actual_offset+channel])-int(expected[channel]))
				max_channel_delta = max(max_channel_delta, delta)
				if delta > 1 { pixel_bad = true }
			}
			if pixel_bad {
				different_pixels += 1
				if !first_mismatch {
					fmt.eprintln("issue248_gpu_radial_analytic_mismatch", "case", name, "scale", scale,
						"x", x, "y", y, "t", t, "expected", expected,
						"actual", pixels[actual_offset:actual_offset+4])
					first_mismatch = true
				}
			}
		}
	}
	pass := different_pixels == 0
	fmt.println("issue248_gpu_radial_analytic", "RESULT", "PASS" if pass else "FAIL",
		"case", name, "scale", scale, "samples", (x1-x0)*(y1-y0),
		"different_pixels_gt_1", different_pixels, "max_channel_delta", max_channel_delta)
	return pass
}

issue248_gpu_radial_shape_pair_compare :: proc(
	width, height: u32,
	rectangle_pixels, rounded_pixels: []u8,
	pixel_bounds: alicorn.Rect,
	margin: int,
) -> bool {
	x0 := max(0, int(pixel_bounds.x)+margin)
	y0 := max(0, int(pixel_bounds.y)+margin)
	x1 := min(int(width), int(pixel_bounds.x+pixel_bounds.w)-margin)
	y1 := min(int(height), int(pixel_bounds.y+pixel_bounds.h)-margin)
	if x1 <= x0 || y1 <= y0 { return false }
	different_pixels := 0
	max_channel_delta := 0
	for y in y0..<y1 {
		for x in x0..<x1 {
			pixel_offset := (y*int(width)+x)*4
			pixel_bad := false
			for channel in 0..<4 {
				delta := abs(int(rectangle_pixels[pixel_offset+channel])-int(rounded_pixels[pixel_offset+channel]))
				max_channel_delta = max(max_channel_delta, delta)
				if delta > 1 { pixel_bad = true }
			}
			if pixel_bad { different_pixels += 1 }
		}
	}
	pass := different_pixels == 0
	fmt.println("issue248_gpu_radial_geometry_parity", "RESULT", "PASS" if pass else "FAIL",
		"interior_pixels", (x1-x0)*(y1-y0), "different_pixels_gt_1", different_pixels,
		"max_channel_delta", max_channel_delta)
	return pass
}

issue248_gpu_radial_analytic_validation :: proc(
	device: ^sdl3.GPUDevice,
	renderers: ^Blend_Validation_Renderers,
) -> bool {
	if device == nil || renderers == nil { return false }
	if !native_shader_supported(sdl3.GetGPUShaderFormats(device), {.MSL}) {
		fmt.println("issue248_gpu_radial_analytic", "RESULT", "UNAVAILABLE", "reason", "SDL_GPU MSL artifact unavailable")
		return true
	}
	max_width, max_height := u32(ISSUE248_GPU_MAX_WIDTH), u32(ISSUE248_GPU_MAX_HEIGHT)
	transfer := sdl3.CreateGPUTransferBuffer(device, {usage=.DOWNLOAD, size=max_width*max_height*4})
	if transfer == nil { fmt.eprintln("issue248_gpu_radial_transfer_create_failed", sdl3.GetError()); return false }
	defer sdl3.ReleaseGPUTransferBuffer(device, transfer)
	saved_text_runtime := renderers.text.runtime
	saved_geometry_runtime := renderers.geometry.runtime
	saved_solid_runtime := renderers.solid.runtime
	defer {
		renderers.text.runtime = saved_text_runtime
		renderers.geometry.runtime = saved_geometry_runtime
		renderers.solid.runtime = saved_solid_runtime
	}
	rectangle_reference: [4][]u8
	rectangle_bounds: [4]alicorn.Rect
	all_passed := true
	for scenario in ISSUE248_RADIAL_GPU_CASES {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
		owner, described := issue248_gpu_radial_oracle_describe(&rt, scenario)
		if !described || owner == 0 {
			fmt.eprintln("issue248_gpu_radial_oracle_description_failed", "case", scenario.name,
				"diagnostic", rt.diagnostic)
			alicorn.destroy_runtime(&rt)
			return false
		}
		view, view_ok := alicorn.paint_display_list(&rt)
		if !view_ok { alicorn.destroy_runtime(&rt); return false }
		renderers.text.runtime = &rt
		renderers.geometry.runtime = &rt
		renderers.solid.runtime = &rt
		gradient := issue248_gpu_radial_oracle_gradient(scenario)
		for scale, scale_index in ISSUE248_GPU_SCALES {
			width := u32(math.round_f32(f32(ISSUE248_GPU_LOGICAL_WIDTH)*scale))
			height := u32(math.round_f32(f32(ISSUE248_GPU_LOGICAL_HEIGHT)*scale))
			target := sdl3.CreateGPUTexture(device, {type=.D2, format=.R8G8B8A8_UNORM,
				usage={.COLOR_TARGET}, width=width, height=height,
				layer_count_or_depth=1, num_levels=1, sample_count=._1})
			if target == nil { alicorn.destroy_runtime(&rt); return false }
			pixels := make([]u8, int(width*height*4), context.temp_allocator)
			shader_ok := issue248_gpu_readback(renderers, &rt, view.commands, target, transfer,
				width, height, scale, pixels)
			shader_used := false
			for draw in renderers.solid.draws {
				if draw.gradient_index > 0 { shader_used = true; break }
			}
			sdl3.ReleaseGPUTexture(device, target)
			if !shader_ok || !shader_used {
				fmt.eprintln("issue248_gpu_radial_oracle_shader_missing", "case", scenario.name,
					"scale", scale, "shader_draw", shader_used, "SDL_error", sdl3.GetError())
				alicorn.destroy_runtime(&rt)
				return false
			}
			owner_command := alicorn.Paint_Command{}
			owner_found := false
			for command in view.commands {
				if command.owner == owner && command.semantic_surface_gradient {
					owner_command = command
					owner_found = true
					break
				}
			}
			if !owner_found {
				fmt.eprintln("issue248_gpu_radial_oracle_owner_missing", "case", scenario.name)
				alicorn.destroy_runtime(&rt)
				return false
			}
			pixel_bounds := cpu_renderer.Solid_Unclipped_Pixel_Bounds(owner_command, scale, scale)
			margin := 1
			if scenario.rounded { margin = int(math.ceil(16*scale)) }
			case_passed := issue248_gpu_radial_analytic_compare(scenario.name, scale,
				width, height, pixels, pixel_bounds, gradient, margin)
			all_passed = all_passed && case_passed
			if scenario.name == "same-field-rectangle" {
				reference := make([]u8, len(pixels), context.temp_allocator)
				copy(reference, pixels)
				rectangle_reference[scale_index] = reference
				rectangle_bounds[scale_index] = pixel_bounds
			}
			if scenario.name == "same-field-rounded" {
				reference := rectangle_reference[scale_index]
				pair_passed := len(reference) == len(pixels) &&
					rectangle_bounds[scale_index] == pixel_bounds &&
					issue248_gpu_radial_shape_pair_compare(width, height, reference, pixels, pixel_bounds,
						int(math.ceil(16*scale)))
				all_passed = all_passed && pair_passed
			}
		}
		alicorn.destroy_runtime(&rt)
	}
	fmt.println("issue248_gpu_radial_analytic_validation", "RESULT", "PASS" if all_passed else "FAIL",
		"cases", len(ISSUE248_RADIAL_GPU_CASES), "scales", ISSUE248_GPU_SCALES,
		"oracle", "full-interior-analytic", "shape_pair", "rectangle-vs-rounded")
	return all_passed
}

issue248_gpu_compare :: proc(
	name: string,
	scale: f32,
	direct, integrated: []u8,
	expected_mismatch := false,
) -> bool {
	if len(direct) != len(integrated) { return false }
	different_pixels := 0
	max_channel_delta := 0
	visible_pixels := 0
	background_bytes := [4]int{9, 11, 17, 255}
	for index := 0; index < len(direct); index += 4 {
		pixel_delta := 0
		background_delta := 0
		for channel in 0..<4 {
			delta := abs(int(direct[index+channel])-int(integrated[index+channel]))
			pixel_delta = max(pixel_delta, delta)
			max_channel_delta = max(max_channel_delta, delta)
			background_delta += abs(int(direct[index+channel])-background_bytes[channel])
		}
		if background_delta > 16 { visible_pixels += 1 }
		if pixel_delta > 1 { different_pixels += 1 }
	}
	pass := different_pixels == 0 && visible_pixels > 100
	result := "PASS" if pass else "FAIL"
	if expected_mismatch {
		pass = different_pixels > 0 && visible_pixels > 100
		result = "NEGATIVE_CONTROL_REJECTED" if pass else "NEGATIVE_CONTROL_NOT_REJECTED"
	}
	fmt.println("issue248_gpu_pixel_parity", "RESULT", result, "case", name, "scale", scale,
		"visible_pixels", visible_pixels, "different_pixels_gt_1", different_pixels, "max_channel_delta", max_channel_delta,
	)
	return pass
}

issue248_gpu_write_device_metadata :: proc(path: string, device: ^sdl3.GPUDevice, requested_driver: cstring) -> bool {
	properties := sdl3.GetGPUDeviceProperties(device)
	if properties == 0 { return false }
	name := sdl3.GetStringProperty(properties, sdl3.PROP_GPU_DEVICE_NAME_STRING, "unknown")
	driver_name := sdl3.GetStringProperty(properties, sdl3.PROP_GPU_DEVICE_DRIVER_NAME_STRING, "unknown")
	driver_version := sdl3.GetStringProperty(properties, sdl3.PROP_GPU_DEVICE_DRIVER_VERSION_STRING, "unknown")
	driver_info := sdl3.GetStringProperty(properties, sdl3.PROP_GPU_DEVICE_DRIVER_INFO_STRING, "unknown")
	metadata := strings.builder_make(allocator=context.temp_allocator)
	fmt.sbprintf(&metadata, "requested_driver=%v\nactual_driver=%v\ndevice_name=%v\ndriver_name=%v\ndriver_version=%v\ndriver_info=%v\nsdl_version=%v\n",
		requested_driver, sdl3.GetGPUDeviceDriver(device), name, driver_name, driver_version, driver_info, sdl3.GetVersion())
	fmt.println("issue248_gpu_adapter", "requested_driver", requested_driver,
		"actual_driver", sdl3.GetGPUDeviceDriver(device), "name", name, "driver_name", driver_name,
		"driver_version", driver_version, "driver_info", driver_info, "sdl_version", sdl3.GetVersion())
	return os.write_entire_file(path, strings.to_string(metadata)) == nil
}

issue248_gpu_validation :: proc(
	device: ^sdl3.GPUDevice,
	renderers: ^Blend_Validation_Renderers,
	requested_driver: cstring,
) -> bool {
	if err := os.make_directory_all("out/issue248-gpu"); err != nil && err != .Exist {
		fmt.eprintln("issue248_gpu_artifact_directory_failed", err)
		return false
	}
	if !issue248_gpu_write_device_metadata("out/issue248-gpu/adapter.txt", device, requested_driver) {
		fmt.eprintln("issue248_gpu_adapter_metadata_write_failed")
		return false
	}
	raw_timings := strings.builder_make(allocator=context.temp_allocator)
	fmt.sbprintf(&raw_timings, "measurement=encode-submit-fence-wait-readback-ns\n")
	integrated := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
	defer alicorn.destroy_runtime(&integrated)
	direct := alicorn.new_runtime(alicorn.Rect{0, 0, ISSUE248_GPU_LOGICAL_WIDTH, ISSUE248_GPU_LOGICAL_HEIGHT})
	defer alicorn.destroy_runtime(&direct)
	max_width := u32(ISSUE248_GPU_MAX_WIDTH)
	max_height := u32(ISSUE248_GPU_MAX_HEIGHT)
	transfer := sdl3.CreateGPUTransferBuffer(device, {usage=.DOWNLOAD, size=max_width*max_height*4})
	if transfer == nil { fmt.println("issue248_gpu_transfer_create_failed", "SDL_error", sdl3.GetError()); return false }
	defer sdl3.ReleaseGPUTransferBuffer(device, transfer)
	previous_integrated_owner, previous_direct_owner := alicorn.Node_ID(0), alicorn.Node_ID(0)
	saved_text_runtime := renderers.text.runtime
	saved_geometry_runtime := renderers.geometry.runtime
	saved_solid_runtime := renderers.solid.runtime
	defer {
		renderers.text.runtime = saved_text_runtime
		renderers.geometry.runtime = saved_geometry_runtime
		renderers.solid.runtime = saved_solid_runtime
	}
	for scale, scale_index in ISSUE248_GPU_SCALES {
		width := u32(math.round(f32(ISSUE248_GPU_LOGICAL_WIDTH)*scale))
		height := u32(math.round(f32(ISSUE248_GPU_LOGICAL_HEIGHT)*scale))
		target := sdl3.CreateGPUTexture(device, {type=.D2, format=.R8G8B8A8_UNORM,
			usage={.COLOR_TARGET}, width=width, height=height,
			layer_count_or_depth=1, num_levels=1, sample_count=._1})
		if target == nil { fmt.println("issue248_gpu_target_create_failed", "scale", scale, "SDL_error", sdl3.GetError()); return false }
		for scenario, scenario_index in ISSUE248_GPU_CASES {
			owner_direct, direct_ok := issue248_gpu_describe(&direct, scenario, false)
			if !direct_ok { fmt.println("issue248_gpu_direct_description_failed", "case", scenario.name, "diagnostic", direct.diagnostic); return false }
			owner_integrated, integrated_ok := issue248_gpu_describe(&integrated, scenario, true)
			if !integrated_ok { fmt.println("issue248_gpu_integrated_description_failed", "case", scenario.name, "diagnostic", integrated.diagnostic); return false }
			if previous_direct_owner != 0 && owner_direct != previous_direct_owner { return false }
			if previous_integrated_owner != 0 && owner_integrated != previous_integrated_owner { return false }
			previous_direct_owner, previous_integrated_owner = owner_direct, owner_integrated
			direct_view, direct_view_ok := alicorn.paint_display_list(&direct)
			integrated_view, integrated_view_ok := alicorn.paint_display_list(&integrated)
			if !direct_view_ok || !integrated_view_ok { return false }
			if len(direct_view.commands) != len(integrated_view.commands) {
				fmt.println("issue248_gpu_command_count_mismatch", "case", scenario.name,
					"direct", len(direct_view.commands), "integrated", len(integrated_view.commands))
				return false
			}
			direct_pixels := make([]u8, int(width*height*4), context.temp_allocator)
			integrated_pixels := make([]u8, int(width*height*4), context.temp_allocator)
			fresh_pixels := make([]u8, int(width*height*4), context.temp_allocator)
			direct_replay_pixels := make([]u8, int(width*height*4), context.temp_allocator)
			renderers.text.runtime = &direct
			renderers.geometry.runtime = &direct
			renderers.solid.runtime = &direct
			started := time.now()
			if !issue248_gpu_readback(renderers, &direct, direct_view.commands, target, transfer, width, height, scale, direct_pixels) { return false }
			direct_ns := time.duration_nanoseconds(time.since(started))
			renderers.text.runtime = &integrated
			renderers.geometry.runtime = &integrated
			renderers.solid.runtime = &integrated
			started = time.now()
			if !issue248_gpu_readback(renderers, &integrated, integrated_view.commands, target, transfer, width, height, scale, integrated_pixels) { return false }
			integrated_ns := time.duration_nanoseconds(time.since(started))
			fresh_ns := i64(0)
			if !issue248_gpu_runtime_readback(
				renderers, scenario, target, transfer, width, height, scale, fresh_pixels,
				elapsed_ns=&fresh_ns,
			) { return false }
			started = time.now()
			renderers.text.runtime = &direct
			renderers.geometry.runtime = &direct
			renderers.solid.runtime = &direct
			if !issue248_gpu_readback(
				renderers, &direct, direct_view.commands, target, transfer, width, height, scale, direct_replay_pixels,
			) { return false }
			direct_replay_ns := time.duration_nanoseconds(time.since(started))

			stem := fmt.tprintf("%02d-%s-scale-%d", scenario_index, scenario.name, scale_index)
			direct_path := fmt.tprintf("out/issue248-gpu/%s-direct.ppm", stem)
			integrated_path := fmt.tprintf("out/issue248-gpu/%s-retained.ppm", stem)
			fresh_path := fmt.tprintf("out/issue248-gpu/%s-fresh.ppm", stem)
			if !issue248_gpu_write_ppm(direct_path, width, height, direct_pixels) ||
			   !issue248_gpu_write_ppm(integrated_path, width, height, integrated_pixels) ||
			   !issue248_gpu_write_ppm(fresh_path, width, height, fresh_pixels) {
				fmt.eprintln("issue248_gpu_readback_artifact_write_failed", "case", scenario.name, "scale", scale)
				return false
			}
			if !issue248_gpu_compare(scenario.name, scale, direct_pixels, integrated_pixels) {
				diff_path := fmt.tprintf("out/issue248-gpu/%s-mismatch.ppm", stem)
				_ = issue248_gpu_write_difference_ppm(diff_path, width, height, direct_pixels, integrated_pixels)
				fmt.eprintln("issue248_gpu_mismatch_artifacts", direct_path, integrated_path, diff_path)
				return false
			}
			if !issue248_gpu_compare(fmt.tprintf("%s-fresh", scenario.name), scale, integrated_pixels, fresh_pixels) {
				diff_path := fmt.tprintf("out/issue248-gpu/%s-fresh-mismatch.ppm", stem)
				_ = issue248_gpu_write_difference_ppm(diff_path, width, height, integrated_pixels, fresh_pixels)
				fmt.eprintln("issue248_gpu_fresh_mismatch_artifacts", integrated_path, fresh_path, diff_path)
				return false
			}
			if !issue248_gpu_compare(fmt.tprintf("%s-cache-replay", scenario.name), scale,
				direct_pixels, direct_replay_pixels) {
				diff_path := fmt.tprintf("out/issue248-gpu/%s-cache-mismatch.ppm", stem)
				_ = issue248_gpu_write_difference_ppm(diff_path, width, height, direct_pixels, direct_replay_pixels)
				fmt.eprintln("issue248_gpu_cache_mismatch_artifacts", direct_path, diff_path)
				return false
			}
			fmt.println("issue248_gpu_readback_timing", "case", scenario.name, "scale", scale,
				"measurement", "encode-submit-fence-wait-readback-ns", "direct", direct_ns,
				"retained", integrated_ns, "fresh", fresh_ns, "direct_cache_replay", direct_replay_ns)
			fmt.sbprintf(&raw_timings,
				"case=%v scale=%v width=%d height=%d direct=%d retained=%d fresh=%d direct_cache_replay=%d\n",
				scenario.name, scale, width, height, direct_ns, integrated_ns, fresh_ns, direct_replay_ns)
			if os.write_entire_file("out/issue248-gpu/readback-timings.txt", strings.to_string(raw_timings)) != nil {
				fmt.eprintln("issue248_gpu_timing_artifact_write_failed", "case", scenario.name, "scale", scale)
				return false
			}

			if scenario_index == 0 {
				negative_pixels := make([]u8, int(width*height*4), context.temp_allocator)
				negative_ns := i64(0)
				if !issue248_gpu_runtime_readback(
					renderers, scenario, target, transfer, width, height, scale, negative_pixels, true,
					&negative_ns,
				) { return false }
				negative_path := fmt.tprintf("out/issue248-gpu/%s-negative-control.ppm", stem)
				diff_path := fmt.tprintf("out/issue248-gpu/%s-negative-control-diff.ppm", stem)
				if !issue248_gpu_write_ppm(negative_path, width, height, negative_pixels) ||
				   !issue248_gpu_write_difference_ppm(diff_path, width, height, direct_pixels, negative_pixels) {
					return false
				}
				if !issue248_gpu_compare("stroke-fill-negative-control", scale,
					direct_pixels, negative_pixels, true) { return false }
				fmt.println("issue248_gpu_negative_control", "scale", scale, "changed_property", "stroke_fill",
					"expected_pixels_rejected", true, "readback_ns", negative_ns, "image", negative_path, "diff", diff_path)
				fmt.sbprintf(&raw_timings, "case=stroke-fill-negative-control scale=%v width=%d height=%d readback=%d\n",
					scale, width, height, negative_ns)
				if os.write_entire_file("out/issue248-gpu/readback-timings.txt", strings.to_string(raw_timings)) != nil {
					fmt.eprintln("issue248_gpu_timing_artifact_write_failed", "case", "stroke-fill-negative-control", "scale", scale)
					return false
				}
			}
		}
		sdl3.ReleaseGPUTexture(device, target)
	}
	if os.write_entire_file("out/issue248-gpu/readback-timings.txt", strings.to_string(raw_timings)) != nil {
		fmt.eprintln("issue248_gpu_timing_artifact_write_failed")
		return false
	}
	fmt.println("issue248_gpu_validation", "RESULT", "PASS", "renderer", "SDL_GPU",
		"cases", len(ISSUE248_GPU_CASES), "scales", ISSUE248_GPU_SCALES,
		"checks", "per-corner,nested-clip,transparent-overlap,painter-order,layer-add-remove,owner-move-resize,fresh-runtime,negative-control,cache-isolation")
	if !issue248_gpu_gradient_validation(device, renderers) { return false }
	return issue248_gpu_radial_analytic_validation(device, renderers)
}
