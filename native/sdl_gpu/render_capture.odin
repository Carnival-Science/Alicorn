package alicorn_sdl_gpu

import "core:fmt"
import "core:os"
import "core:strings"
import alicorn "../../runtime"
import "vendor:sdl3"

// PPM is always RGB, while desktop swapchains may store BGRA. Reject pixel
// formats requiring a different transfer-buffer size or color conversion.
native_capture_rgb_offsets :: proc(format: sdl3.GPUTextureFormat) -> (offsets: [3]int, ok: bool) {
	#partial switch format {
	case .R8G8B8A8_UNORM, .R8G8B8A8_UNORM_SRGB: return {0, 1, 2}, true
	case .B8G8R8A8_UNORM, .B8G8R8A8_UNORM_SRGB: return {2, 1, 0}, true
	case: return {}, false
	}
}

// Draws a frame to a texture of its own and returns the pixels in the target's
// channel order, rows packed. nil means the frame could not be drawn or read.
native_capture_display :: proc(
	device: ^sdl3.GPUDevice,
	text_renderer: ^Native_Text_Renderer,
	surface_renderer: ^Native_Surface_Renderer,
	solid_renderer: ^Native_Solid_Renderer,
	display: []alicorn.Paint_Command,
	width, height: sdl3.Uint32,
	scale_x, scale_y: f32,
	debug_bounds := false,
	inspector: ^Native_Inspector_Overlay = nil,
	content_inset_top: f32 = 0,
	native_menu: ^Native_Menu_Runtime = nil,
	scratch_allocator := context.temp_allocator,
	allocator := context.allocator,
) -> []u8 {
	if width == 0 || height == 0 { return nil }
	if _, supported := native_capture_rgb_offsets(text_renderer.swapchain_format); !supported { return nil }
	if !sdl3.GPUTextureSupportsFormat(device, text_renderer.swapchain_format, .D2, sdl3.GPUTextureUsageFlags{.COLOR_TARGET}) {
		return nil
	}
	texture := sdl3.CreateGPUTexture(device, sdl3.GPUTextureCreateInfo{
		type=.D2, format=text_renderer.swapchain_format, usage=sdl3.GPUTextureUsageFlags{.COLOR_TARGET},
		width=width, height=height, layer_count_or_depth=1, num_levels=1, sample_count=._1,
	})
	if texture == nil { return nil }
	defer sdl3.ReleaseGPUTexture(device, texture)
	download := sdl3.CreateGPUTransferBuffer(device, sdl3.GPUTransferBufferCreateInfo{usage=.DOWNLOAD, size=width * height * 4})
	if download == nil { return nil }
	defer sdl3.ReleaseGPUTransferBuffer(device, download)
	// The capture draws the frame itself, so it needs its own effect storage to
	// show the backdrop blur and lighting the window shows.
	effects := native_retained_effects_make(device, composite_format=text_renderer.swapchain_format)
	defer native_retained_effects_destroy(&effects)
	command := sdl3.AcquireGPUCommandBuffer(device)
	if command == nil { return nil }
	if !draw_display_list(command, texture, width, height, text_renderer, surface_renderer, solid_renderer, display, scale_x, scale_y,
		debug_bounds=debug_bounds, content_inset_top=content_inset_top, native_menu=native_menu,
		scratch_allocator=scratch_allocator, retained_effects=&effects) {
		_ = sdl3.CancelGPUCommandBuffer(command)
		return nil
	}
	if !native_inspector_render(inspector, surface_renderer, command, texture, width, height, scale_x, scale_y,
		content_inset_top=content_inset_top, scratch_allocator=scratch_allocator) {
		_ = sdl3.CancelGPUCommandBuffer(command)
		return nil
	}
	copy_pass := sdl3.BeginGPUCopyPass(command)
	if copy_pass == nil {
		_ = sdl3.CancelGPUCommandBuffer(command)
		return nil
	}
	source := sdl3.GPUTextureRegion{texture=texture, mip_level=0, layer=0, x=0, y=0, z=0, w=width, h=height, d=1}
	destination := sdl3.GPUTextureTransferInfo{transfer_buffer=download, offset=0, pixels_per_row=width, rows_per_layer=height}
	sdl3.DownloadFromGPUTexture(copy_pass, source, destination)
	sdl3.EndGPUCopyPass(copy_pass)
	fence := sdl3.SubmitGPUCommandBufferAndAcquireFence(command)
	if fence == nil { return nil }
	defer sdl3.ReleaseGPUFence(device, fence)
	fences := [1]^sdl3.GPUFence{fence}
	if !sdl3.WaitForGPUFences(device, true, &fences[0], 1) { return nil }
	mapped := sdl3.MapGPUTransferBuffer(device, download, false)
	if mapped == nil { return nil }
	defer sdl3.UnmapGPUTransferBuffer(device, download)
	pixels, pixels_error := make([]u8, int(width)*int(height)*4, allocator)
	if pixels_error != nil { return nil }
	copy(pixels, (cast([^]u8)mapped)[:len(pixels)])
	native_text_commit_submission(text_renderer)
	native_surface_commit_submission(surface_renderer)
	native_solid_commit_submission(solid_renderer)
	if native_inspector_visible(inspector) {
		native_text_commit_submission(&inspector.text_renderer)
		native_solid_commit_submission(&inspector.solid_renderer)
	}
	return pixels
}

// Write a dependency-free screenshot artifact for diagnostics captures. PPM
// is intentionally used instead of pulling an image encoder into the host;
// it is trivial for humans, scripts, and agents to inspect or convert.
native_capture_display_ppm :: proc(
	device: ^sdl3.GPUDevice,
	text_renderer: ^Native_Text_Renderer,
	surface_renderer: ^Native_Surface_Renderer,
	solid_renderer: ^Native_Solid_Renderer,
	display: []alicorn.Paint_Command,
	width, height: sdl3.Uint32,
	scale_x, scale_y: f32,
	path: string,
	debug_bounds := false,
	inspector: ^Native_Inspector_Overlay = nil,
	content_inset_top: f32 = 0,
	native_menu: ^Native_Menu_Runtime = nil,
	scratch_allocator := context.temp_allocator,
) -> bool {
	pixels := native_capture_display(device, text_renderer, surface_renderer, solid_renderer, display, width, height,
		scale_x, scale_y, debug_bounds, inspector, content_inset_top, native_menu, scratch_allocator)
	if pixels == nil { return false }
	defer delete(pixels)
	rgb_offsets, _ := native_capture_rgb_offsets(text_renderer.swapchain_format)
	builder, builder_err := strings.builder_make_len_cap(0, int(width*height*3)+64)
	if builder_err != nil { return false }
	defer strings.builder_destroy(&builder)
	fmt.sbprintf(&builder, "P6\n%d %d\n255\n", width, height)
	for at := 0; at < len(pixels); at += 4 {
		for offset in rgb_offsets { strings.write_byte(&builder, pixels[at+offset]) }
	}
	return os.write_entire_file(path, strings.to_string(builder)) == nil
}
