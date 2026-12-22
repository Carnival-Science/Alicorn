package alicorn_sdl_gpu

// SDL_GPU rendering consumes Alicorn's generic retained paint stream through
// contiguous surface batches and text/geometry ordering barriers.

import "core:time"
import alicorn "../../runtime"
import cpu_renderer "../../renderer/cpu"
import "core:c"
import "vendor:sdl3"

#assert(offset_of(Native_Text_Vertex, position) == 0)
#assert(offset_of(Native_Text_Vertex, color) == size_of([3]f32))
#assert(offset_of(Native_Text_Vertex, uv) == size_of([3]f32) + size_of([4]f32))
#assert(size_of(Native_Text_Vertex) == size_of([9]f32))
#assert(size_of(Native_Text_Uniforms) == size_of([32]f32))

Native_In_Flight :: struct {
	fence: ^sdl3.GPUFence,
	serial: u64,
}

Native_UI_Nodes :: struct {
	field:   alicorn.Node_ID,
	surface: alicorn.Node_ID,
}

render_native_ui :: proc(rt: ^alicorn.Runtime, value := NATIVE_TEXT_BASE) -> Native_UI_Nodes {
	alicorn.invalidate_root(rt, "native frame")
	ui, build := alicorn.begin_frame(rt)
	if !build { return Native_UI_Nodes{} }
	alicorn.container_begin(
		&ui,
		.Root,
		label="native-root",
		style=alicorn.layout_style(.Column, -1, -1, 0, -1, 0, -1, 0, 12, 8, .Stretch, true),
		color=alicorn.Color{0.04, 0.05, 0.08, 1},
	)
	field := alicorn.text_field(&ui, value, style=alicorn.layout_style(.Column, -1, 32, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	alicorn.button(&ui, "GPU frame", style=alicorn.layout_style(.Column, 180, 32, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	surface := alicorn.custom_surface(&ui, "animated-surface", alicorn.Rect{0, 0, 280, 120}, 560, 240, 2)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return Native_UI_Nodes{field, surface}
}

make_color_target :: proc(texture: ^sdl3.GPUTexture, color: sdl3.FColor, cycle: bool) -> sdl3.GPUColorTargetInfo {
	return sdl3.GPUColorTargetInfo{
		texture = texture,
		clear_color = color,
		load_op = .CLEAR,
		store_op = .STORE,
		cycle = cycle,
	}
}

// Native_Frame_Pass is the render pass shared by consecutive display-list runs.
// Ending a pass stores the whole target and the next one loads it again, which
// on tile-based GPUs costs far more than the draws in a UI frame (#171). A run
// breaks the pass only when it must record copy passes or passes of its own.
Native_Frame_Pass :: struct {
	command: ^sdl3.GPUCommandBuffer,
	target: ^sdl3.GPUTexture,
	pass: ^sdl3.GPURenderPass,
	clear_pending: bool,
}

native_frame_pass_open :: proc(frame: ^Native_Frame_Pass) -> ^sdl3.GPURenderPass {
	if frame.pass != nil { return frame.pass }
	info := sdl3.GPUColorTargetInfo{texture=frame.target, load_op=.LOAD, store_op=.STORE}
	if frame.clear_pending {
		info = make_color_target(frame.target, sdl3.FColor{0.035, 0.045, 0.065, 1}, false)
	}
	frame.pass = sdl3.BeginGPURenderPass(frame.command, &info, 1, nil)
	if frame.pass != nil { frame.clear_pending = false }
	return frame.pass
}

native_frame_pass_close :: proc(frame: ^Native_Frame_Pass) {
	if frame.pass == nil { return }
	sdl3.EndGPURenderPass(frame.pass)
	frame.pass = nil
}

// native_frame_pass_break ends the shared pass before work that cannot be
// recorded inside one, after any pending background clear has been recorded.
native_frame_pass_break :: proc(frame: ^Native_Frame_Pass) -> bool {
	if frame.clear_pending && native_frame_pass_open(frame) == nil { return false }
	native_frame_pass_close(frame)
	return true
}

draw_display_list :: proc(
	command: ^sdl3.GPUCommandBuffer,
	swapchain: ^sdl3.GPUTexture,
	swap_w, swap_h: sdl3.Uint32,
	text_renderer: ^Native_Text_Renderer,
	surface_renderer: ^Native_Surface_Renderer,
	solid_renderer: ^Native_Solid_Renderer,
	display: []alicorn.Paint_Command,
	logical_to_pixel_x, logical_to_pixel_y: f32,
	debug_bounds := false,
	clear_background := true,
	reserve_solid_vertices := 0,
	content_inset_top: f32 = 0,
	native_menu: ^Native_Menu_Runtime = nil,
	scratch_allocator := context.temp_allocator,
	retained_effects: ^Native_Retained_Effects = nil,
	validation_fail_after_background_clear := false,
	enable_issue248_gradient_shader := true,
	enable_issue248_shadow_shader := true,
) -> bool {
	render_display := display
	chrome: []alicorn.Paint_Command
	when ODIN_OS == .Windows {
		if native_menu != nil {
			chrome = native_menu_overlay_commands(
				native_menu,
				f32(swap_w)/logical_to_pixel_x,
				f32(swap_h)/logical_to_pixel_y,
				scratch_allocator,
			)
		}
	}
	if content_inset_top > 0 || len(chrome) > 0 {
		owned := make([dynamic]alicorn.Paint_Command, 0, len(display)+len(chrome), allocator=scratch_allocator)
		if owned == nil && len(display)+len(chrome) > 0 { return false }
		for original in display {
			draw := native_paint_command_apply_content_inset(original, content_inset_top)
			append(&owned, draw)
		}
		for overlay in chrome { append(&owned, overlay) }
		render_display = owned[:]
	}
	if retained_effects != nil && !native_effects_prepare_display_prefix(
		command, swap_w, swap_h, text_renderer, surface_renderer, solid_renderer,
		render_display, logical_to_pixel_x, logical_to_pixel_y, retained_effects,
		scratch_allocator,
	) { return false }
	if !native_text_rebuild_mesh(text_renderer, render_display, logical_to_pixel_x, logical_to_pixel_y, scratch_allocator) { return false }
	if !native_text_sync_atlas(text_renderer, command, scratch_allocator) { return false }
	if !native_text_upload_vertices(text_renderer, command) { return false }
	if !native_icon_build(&solid_renderer.icons, render_display, logical_to_pixel_x, logical_to_pixel_y, swap_w, swap_h) { return false }
	if !native_vertex_buffer_upload(
		solid_renderer.icons.device, solid_renderer.icons.vertex_buffer,
		solid_renderer.icons.vertex_transfer, solid_renderer.icons.vertices[:],
		solid_renderer.icons.vertex_capacity, solid_renderer.icons.upload_pending,
		&solid_renderer.icons.vertices_uploaded, command,
		&solid_renderer.icons.vertex_upload_bytes,
	) { return false }
	if !native_image_sync(&solid_renderer.images, command, render_display) { return false }
	if !native_image_build(&solid_renderer.images, render_display, logical_to_pixel_x, logical_to_pixel_y, swap_w, swap_h) { return false }
	if !native_image_upload_vertices(&solid_renderer.images, command) { return false }
	if !native_solid_build(solid_renderer, render_display, logical_to_pixel_x, logical_to_pixel_y,
		swap_w, swap_h, enable_issue248_gradient_shader, enable_issue248_shadow_shader) { return false }
	if !native_solid_gradient_upload(solid_renderer, command) { return false }
	if !native_solid_shadow_upload(solid_renderer, command) { return false }
	debug_draw_start := len(solid_renderer.draws)
	if debug_bounds {
		native_solid_append_debug_bounds(solid_renderer, render_display, logical_to_pixel_x, logical_to_pixel_y, swap_w, swap_h)
	}
	// Optional host overlays (currently the DevTools HUD) append to this mesh
	// after app draws are recorded. Reserve their bounded space now, before any
	// current-command draw can retain the existing GPU buffer.
	if reserve_solid_vertices > 0 {
		_ = native_vertex_buffer_ensure_capacity(
			solid_renderer.device, &solid_renderer.vertex_buffer, &solid_renderer.vertex_transfer,
			&solid_renderer.vertex_capacity, len(solid_renderer.vertices)+reserve_solid_vertices,
			&solid_renderer.capacity,
		)
	}
	if len(solid_renderer.vertices) > 0 {
		if !native_white_texture_initialize(solid_renderer.device, solid_renderer.white_texture, &solid_renderer.white_initialized, command) { return false }
		if !native_vertex_buffer_upload(
			solid_renderer.device, solid_renderer.vertex_buffer, solid_renderer.vertex_transfer,
			solid_renderer.vertices[:], solid_renderer.vertex_capacity, solid_renderer.upload_pending,
			&solid_renderer.vertices_uploaded, command,
			&solid_renderer.vertex_upload_bytes,
		) { return false }
	}
	// Retained geometry stays in application-content logical units. Apply the
	// native inset once here, then convert the result to physical swapchain pixels.
	frame := Native_Frame_Pass{command=command, target=swapchain, clear_pending=clear_background}
	defer native_frame_pass_close(&frame)
	// Keep a deterministic failure seam for the presenter boundary validation.
	// It runs after work has been encoded to the caller's target, letting the
	// test prove that canceling the command buffer leaves the prior target intact.
	if validation_fail_after_background_clear {
		_ = native_frame_pass_break(&frame)
		return false
	}

	display_index := 0
	text_command_index := 0
	for display_index < len(render_display) {
		run_kind, run_end := native_paint_run(render_display, display_index)
		bands := cpu_renderer.Rounded_Clip_Bands_Init(
			text_renderer.runtime, render_display[display_index], logical_to_pixel_x, logical_to_pixel_y,
			int(swap_w), int(swap_h), content_inset_top,
		)
		if !bands.valid { return false }
		// A shaped command owns its scissors. Keep adjacent rectangular
		// commands batched up to the next shaped command.
		if bands.count > 0 {
			run_end = display_index+1
		} else {
			for index := display_index+1; index < run_end; index += 1 {
				next := cpu_renderer.Rounded_Clip_Bands_Init(
					text_renderer.runtime, render_display[index], logical_to_pixel_x, logical_to_pixel_y,
					int(swap_w), int(swap_h), content_inset_top,
				)
				if !next.valid { return false }
				if next.count > 0 { run_end = index; break }
			}
		}
		first_band := true
		for {
			draw := render_display[display_index]
			local_clip: sdl3.Rect
			override: ^sdl3.Rect
			if bands.count > 0 {
				band, found := cpu_renderer.Rounded_Clip_Bands_Next(&bands)
				if !found { break }
				draw.clip = cpu_renderer.Pixel_Rect_Logical(band, logical_to_pixel_x, logical_to_pixel_y)
				local_clip = {c.int(band.x), c.int(band.y), c.int(band.w), c.int(band.h)}
				override = &local_clip
			} else if !first_band { break }
			first_band = false
			if run_kind == .Geometry {
				if !native_frame_pass_break(&frame) { return false }
				if !native_surface_render_command(surface_renderer, command, draw, swapchain, swap_w, swap_h, logical_to_pixel_x, logical_to_pixel_y) { return false }
				continue
			}
			if run_kind == .Backdrop_Effect || run_kind == .Lighting_Group {
				if retained_effects != nil {
					if !native_frame_pass_break(&frame) { return false }
					if !native_retained_effects_composite_at(retained_effects, draw.owner, command, swapchain, swap_w, swap_h, override) { return false }
				}
				continue
			}
			pass := native_frame_pass_open(&frame)
			if pass == nil { return false }
			#partial switch run_kind {
			case .Text:
				native_text_encode_command(text_renderer, command, pass, draw, text_command_index, swap_w, swap_h, logical_to_pixel_x, logical_to_pixel_y)
			case .Icon:
				native_icon_encode_batch(&solid_renderer.icons, command, pass, swap_w, swap_h, solid_renderer.icons.draws[display_index:run_end], override)
			case .Image:
				native_image_encode_batch(&solid_renderer.images, command, pass, swap_w, swap_h, solid_renderer.images.draws[display_index:run_end], override)
			case:
				if override != nil {
					prepared := solid_renderer.draws[display_index]
					r := prepared.scissor if prepared.has_scissor else sdl3.Rect{0, 0, c.int(swap_w), c.int(swap_h)}
					x, y := max(int(r.x), int(local_clip.x)), max(int(r.y), int(local_clip.y))
					right := min(int(r.x+r.w), int(local_clip.x+local_clip.w))
					bottom := min(int(r.y+r.h), int(local_clip.y+local_clip.h))
					if right > x && bottom > y {
						prepared.scissor = {c.int(x), c.int(y), c.int(right-x), c.int(bottom-y)}
						prepared.has_scissor = true
						if !native_solid_encode_batch(solid_renderer, command, pass, swap_w, swap_h, []Native_Solid_Draw{prepared}) { return false }
					}
				} else if !native_solid_encode_batch(solid_renderer, command, pass, swap_w, swap_h, solid_renderer.draws[display_index:run_end]) { return false }
			}
		}
		if run_kind == .Text { text_command_index += 1 }
		display_index = run_end
	}
	if debug_bounds && len(solid_renderer.draws) > debug_draw_start {
		pass := native_frame_pass_open(&frame)
		if pass == nil { return false }
		if !native_solid_encode_batch(solid_renderer, command, pass, swap_w, swap_h, solid_renderer.draws[debug_draw_start:]) {
			return false
		}
	}
	// A frame with nothing to draw still clears.
	return native_frame_pass_break(&frame)
}

// Display-list geometry and pointer coordinates both use application-content
// logical units. Apply native chrome only at the compositor boundary, before
// ordinary logical-to-pixel scaling is applied.
native_paint_command_apply_content_inset :: proc(command: alicorn.Paint_Command, inset_top: f32) -> alicorn.Paint_Command {
	result := command
	if inset_top > 0 {
		result.bounds.y += inset_top
		result.clip.y += inset_top
	}
	return result
}

Native_Paint_Run_Kind :: enum { Surface, Text, Geometry, Icon, Image, Backdrop_Effect, Lighting_Group }

// Adjacent surfaces, icons, and images may batch within their own pipeline.
// Text and custom geometry remain barriers; no run crosses a different kind.
native_paint_run :: proc(display: []alicorn.Paint_Command, start: int) -> (kind: Native_Paint_Run_Kind, end: int) {
    if start < 0 || start >= len(display) { return .Surface, len(display) }
	if alicorn.paint_command_is_backdrop_effect(display[start]) { return .Backdrop_Effect, start+1 }
	if alicorn.paint_command_is_lighting_group(display[start]) { return .Lighting_Group, start+1 }
    if alicorn.paint_command_is_text(display[start]) { return .Text, start+1 }
    if alicorn.paint_command_is_geometry(display[start]) { return .Geometry, start+1 }
	if alicorn.paint_command_is_image(display[start]) {
		end = start+1
		for end < len(display) && alicorn.paint_command_is_image(display[end]) { end += 1 }
		return .Image, end
	}
	kind = .Icon if alicorn.paint_command_is_icon(display[start]) else .Surface
    end = start+1
    for end < len(display) {
		if alicorn.paint_command_is_text(display[end]) || alicorn.paint_command_is_geometry(display[end]) || alicorn.paint_command_is_image(display[end]) || alicorn.paint_command_is_effects_boundary(display[end]) { break }
        next_kind := Native_Paint_Run_Kind.Icon if alicorn.paint_command_is_icon(display[end]) else .Surface
        if next_kind != kind { break }
        end += 1
    }
    return
}

wait_and_retire_oldest :: proc(
	device: ^sdl3.GPUDevice,
	in_flight: ^[dynamic; 3]Native_In_Flight,
	query_before_wait_true, query_after_wait_true, wait_count: ^int,
	timing: ^Native_Host_Timing = nil,
	completed_serial: ^u64 = nil,
) -> bool {
	if len(in_flight) == 0 { return true }
	old := in_flight[0]
	if sdl3.QueryGPUFence(device, old.fence) {
		query_before_wait_true^ += 1
	}
	fences := [1]^sdl3.GPUFence{old.fence}
	wait_start := time.now()
	if !sdl3.WaitForGPUFences(device, true, &fences[0], 1) {
		if timing != nil {
			native_timing_accumulate(&timing.fence_wait_ns, &timing.fence_wait_max_ns, u64(time.duration_nanoseconds(time.since(wait_start))) )
		}
		return false
	}
	if timing != nil {
		native_timing_accumulate(&timing.fence_wait_ns, &timing.fence_wait_max_ns, u64(time.duration_nanoseconds(time.since(wait_start))) )
		timing.fence_waits += 1
	}
	wait_count^ += 1
	if sdl3.QueryGPUFence(device, old.fence) {
		query_after_wait_true^ += 1
	}
	if completed_serial != nil { completed_serial^ = max(completed_serial^, old.serial) }
	// The blocking wait is the authoritative completion point for this known
	// oldest submission. Query behavior is recorded but not required for safe
	// retirement, including SDL backend implementations with unusual query
	// semantics for completed work.
	sdl3.ReleaseGPUFence(device, old.fence)
	for i := 1; i < len(in_flight); i += 1 {
		in_flight[i-1] = in_flight[i]
	}
	pop(in_flight)
	return true
}

// Retire only the completed prefix of the submission queue. This is used by
// the one-shot retained-effect retry path; ordinary idle frames do not poll
// GPU fences. Queue ordering makes the completed prefix safe to acknowledge.
native_poll_completed_fences :: proc(
	device: ^sdl3.GPUDevice,
	in_flight: ^[dynamic; 3]Native_In_Flight,
	completed_serial: ^u64,
) -> int {
	retired := 0
	for len(in_flight) > 0 {
		old := in_flight[0]
		if !sdl3.QueryGPUFence(device, old.fence) { break }
		if completed_serial != nil { completed_serial^ = max(completed_serial^, old.serial) }
		sdl3.ReleaseGPUFence(device, old.fence)
		for i := 1; i < len(in_flight); i += 1 { in_flight[i-1] = in_flight[i] }
		pop(in_flight)
		retired += 1
	}
	return retired
}
