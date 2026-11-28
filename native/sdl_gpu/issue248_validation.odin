package alicorn_sdl_gpu

// Native pixel-equivalence fixture for the private issue #248 retained surface
// effect sidecar. This intentionally uses owned textures and never creates a
// window or swapchain.

import "core:fmt"
import "core:math"
import alicorn "../../runtime"
import "vendor:sdl3"

ISSUE248_GPU_LOGICAL_WIDTH :: 256
ISSUE248_GPU_LOGICAL_HEIGHT :: 128
ISSUE248_GPU_MAX_WIDTH :: ISSUE248_GPU_LOGICAL_WIDTH*2
ISSUE248_GPU_MAX_HEIGHT :: ISSUE248_GPU_LOGICAL_HEIGHT*2

Issue248_GPU_Case :: struct {
	name: string,
	panel_x: f32,
	owner_width: f32,
	layer_count: u8,
}

issue248_gpu_stack :: proc(count: u8) -> alicorn.Issue248_Surface_Effect_Stack {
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
			stroke=alicorn.Paint_Stroke{color=alicorn.Color{0.92, 0.69, 0.38, 1}, width=1.5},
			stroke_placement=.Inside,
		}
	}
	return stack
}

issue248_gpu_describe :: proc(
	rt: ^alicorn.Runtime,
	scenario: Issue248_GPU_Case,
	integrated: bool,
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
	stack := issue248_gpu_stack(scenario.layer_count)
	if integrated {
		if !alicorn.issue248_surface_effect_stack_set(rt, owner, stack) {
			rt.diagnostic = "issue 248 GPU fixture could not declare the owner effect stack"
			return owner, false
		}
	} else {
		for index in 0..<int(stack.count) {
			layer := stack.layers[index]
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
				fill=layer.color,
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

issue248_gpu_readback :: proc(
	renderers: ^Blend_Validation_Renderers,
	rt: ^alicorn.Runtime,
	display: []alicorn.Paint_Command,
	target: ^sdl3.GPUTexture,
	transfer: ^sdl3.GPUTransferBuffer,
	width, height: u32,
	scale: f32,
	pixels: []u8,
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

issue248_gpu_compare :: proc(name: string, scale: f32, direct, integrated: []u8) -> bool {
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
	fmt.println("issue248_gpu_pixel_parity", "case", name, "scale", scale,
		"visible_pixels", visible_pixels, "different_pixels_gt_1", different_pixels, "max_channel_delta", max_channel_delta,
		"result", "PASS" if pass else "FAIL")
	return pass
}

issue248_gpu_validation :: proc(
	device: ^sdl3.GPUDevice,
	renderers: ^Blend_Validation_Renderers,
) -> bool {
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
	cases := [6]Issue248_GPU_Case{
		{"initial", 12, 104, 2},
		{"move-owner", 24, 104, 2},
		{"resize-owner", 24, 112, 2},
		{"remove-one-layer", 24, 112, 1},
		{"remove-all-layers", 24, 112, 0},
		{"reinsert-layers", 12, 104, 2},
	}
	scales := [4]f32{1, 1.25, 1.5, 2}
	saved_text_runtime := renderers.text.runtime
	saved_geometry_runtime := renderers.geometry.runtime
	saved_solid_runtime := renderers.solid.runtime
	defer {
		renderers.text.runtime = saved_text_runtime
		renderers.geometry.runtime = saved_geometry_runtime
		renderers.solid.runtime = saved_solid_runtime
	}
	for scale in scales {
		width := u32(math.round(f32(ISSUE248_GPU_LOGICAL_WIDTH)*scale))
		height := u32(math.round(f32(ISSUE248_GPU_LOGICAL_HEIGHT)*scale))
		target := sdl3.CreateGPUTexture(device, {type=.D2, format=.R8G8B8A8_UNORM,
			usage={.COLOR_TARGET}, width=width, height=height,
			layer_count_or_depth=1, num_levels=1, sample_count=._1})
		if target == nil { fmt.println("issue248_gpu_target_create_failed", "scale", scale, "SDL_error", sdl3.GetError()); return false }
		for scenario in cases {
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
			renderers.text.runtime = &direct
			renderers.geometry.runtime = &direct
			renderers.solid.runtime = &direct
			if !issue248_gpu_readback(renderers, &direct, direct_view.commands, target, transfer, width, height, scale, direct_pixels) { return false }
			renderers.text.runtime = &integrated
			renderers.geometry.runtime = &integrated
			renderers.solid.runtime = &integrated
			if !issue248_gpu_readback(renderers, &integrated, integrated_view.commands, target, transfer, width, height, scale, integrated_pixels) { return false }
			if !issue248_gpu_compare(scenario.name, scale, direct_pixels, integrated_pixels) { return false }
		}
		sdl3.ReleaseGPUTexture(device, target)
	}
	fmt.println("issue248_gpu_validation", "renderer", "SDL_GPU", "cases", len(cases), "scales", scales,
		"checks", "per-corner,nested-clip,transparent-overlap,painter-order,layer-add-remove,owner-move-resize")
	return true
}
