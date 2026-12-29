#+build !js
package webgpu_renderer

import "core:fmt"
import "core:math"
import "core:testing"
import alicorn "../../runtime"
import cpu_renderer "../cpu"
import "vendor:wgpu"

// WebGPU mirror of native/sdl_gpu/image_validation.odin: sampled QOI images
// over transparent SDR and linear/sRGB targets at four scales, clipped and
// unclipped, with source-over alpha. Every pixel is compared with the same
// independent CPU sRGB and straight-alpha oracle as the SDL_GPU suite.

IMAGE_VALIDATION_SIZE :: 64
IMAGE_VALIDATION_BACKGROUND :: [4]f32{0.10, 0.20, 0.30, 0.40}

@(rodata)
IMAGE_VALIDATION_QOI := [27]u8{
	'q','o','i','f', 0,0,0,1, 0,0,0,1, 4,0,
	0xFF, 0xFF, 0xFF, 0xFF, 0x80,
	0,0,0,0,0,0,0,1,
}

image_validation_decode_srgb :: proc(value: f32) -> f32 {
	if value <= 0.04045 { return value/12.92 }
	return math.pow((value+0.055)/1.055, f32(2.4))
}

image_validation_encode_srgb :: proc(value: f32) -> f32 {
	if value <= 0.0031308 { return value*12.92 }
	return 1.055*math.pow(value, f32(1.0/2.4))-0.055
}

image_validation_check_pixels :: proc(
	t: ^testing.T,
	pixels: []u8,
	stride: int,
	scale: f32,
	source_rgba: [4]u8,
	target_srgb: bool,
	draw: alicorn.Paint_Command,
) -> bool {
	bounds := draw.bounds
	bounds.x += draw.translation[0]; bounds.y += draw.translation[1]
	left, top, right, bottom := cpu_renderer.Logical_To_Pixel_Bounds(
		alicorn.rect_intersection(bounds, draw.clip), scale, scale,
	)
	blend_alpha := (f32(source_rgba[3])/255)*draw.opacity
	background := IMAGE_VALIDATION_BACKGROUND
	for y in 0..<IMAGE_VALIDATION_SIZE {
		for x in 0..<IMAGE_VALIDATION_SIZE {
			inside := x >= left && x < right && y >= top && y < bottom
			alpha := f32(0)
			if inside { alpha = blend_alpha }
			offset := y*stride+x*4
			for channel in 0..<4 {
				expected := alpha+background[channel]*(1-alpha)
				if channel < 3 {
					source := f32(source_rgba[channel])/255
					if target_srgb { source = image_validation_decode_srgb(source) }
					expected = source*alpha+background[channel]*(1-alpha)
					if target_srgb { expected = image_validation_encode_srgb(expected) }
				}
				want := int(math.round(expected*255))
				if abs(int(pixels[offset+channel])-want) > 2 {
					fmt.println("image_readback_mismatch", "backend", "webgpu", "scale", scale,
						"target_srgb", target_srgb, "pixel", x, y, "channel", channel,
						"actual", pixels[offset+channel], "expected", want)
					testing.expect(t, false, "image readback pixel must match the CPU oracle")
					return false
				}
			}
		}
	}
	return true
}

@(test)
test_image_webgpu_validation :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !testing.expect(t, webgpu_test_gpu_open(&gpu), "image validation requires a WebGPU adapter") { return }
	formats := [2]wgpu.TextureFormat{.RGBA8Unorm, .RGBA8UnormSrgb}
	scales := [4]f32{1, 1.25, 1.5, 2}
	clip_cases := [2]bool{false, true}
	colors := [3][4]u8{{255, 255, 255, 128}, {128, 96, 180, 255}, {35, 120, 193, 128}}
	revision := u64(0)
	cases := 0
	for format in formats {
		compositor, created := Compositor_Create(gpu.device, gpu.queue, format)
		if !testing.expect(t, created, "the image validation compositor must initialize") {
			return
		}
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, IMAGE_VALIDATION_SIZE, IMAGE_VALIDATION_SIZE})
		target, target_ok := validation_target_create(
			&gpu, format, IMAGE_VALIDATION_SIZE, IMAGE_VALIDATION_SIZE,
		)
		if !testing.expect(t, target_ok, "the image validation target must initialize") {
			validation_target_destroy(&gpu, &target)
			alicorn.destroy_runtime(&rt)
			Compositor_Destroy(&compositor)
			return
		}
		pixels := make([]u8, int(target.bytes))
		target_srgb := format == .RGBA8UnormSrgb
		uploads_at_color_start := compositor.images.texture_upload_count
		for color in colors {
			encoded := IMAGE_VALIDATION_QOI
			for channel in 0..<4 { encoded[15+channel] = color[channel] }
			handle, load_error := alicorn.image_load_bytes(&rt, encoded[:])
			if !testing.expect(t, load_error == .None, "the QOI image must load") {
				delete(pixels)
				validation_target_destroy(&gpu, &target)
				alicorn.destroy_runtime(&rt)
				Compositor_Destroy(&compositor)
				return
			}
			uploads_at_color_start = compositor.images.texture_upload_count
			color_uploaded := false
			for scale in scales {
				for clipped in clip_cases {
					clip := alicorn.Rect{0, 0, IMAGE_VALIDATION_SIZE, IMAGE_VALIDATION_SIZE}
					if clipped { clip = alicorn.Rect{5, 5, 5, 5} }
					draw := alicorn.paint_image_command(
						1, alicorn.Rect{2, 2, 8, 8}, clip, handle,
						opacity=1 if color[3] == 255 else 0.5, translation={2, 2},
					)
					display_commands := [1]alicorn.Paint_Command{draw}
					revision += 1
					view := alicorn.Paint_Display_List_View{
						commands=display_commands[:], revision=revision,
					}
					rendered := webgpu_validation_render(
						&gpu, &compositor, &rt, view, &target, scale, scale,
						IMAGE_VALIDATION_BACKGROUND, pixels,
					)
					if !testing.expect(t, rendered, "the image readback frame must render") {
						delete(pixels)
						validation_target_destroy(&gpu, &target)
						alicorn.destroy_runtime(&rt)
						Compositor_Destroy(&compositor)
						return
					}
					if !image_validation_check_pixels(
						t, pixels, int(target.stride), scale, color, target_srgb, draw,
					) {
						delete(pixels)
						validation_target_destroy(&gpu, &target)
						alicorn.destroy_runtime(&rt)
						Compositor_Destroy(&compositor)
						return
					}
					testing.expectf(t, len(compositor.images.resources) == 1 &&
						len(compositor.images.retired) == 0,
						"exactly one active image resource should remain (active=%d retired=%d)",
						len(compositor.images.resources), len(compositor.images.retired))
					if !color_uploaded {
						color_uploaded = true
					} else {
						testing.expect(t, compositor.images.texture_upload_count == uploads_at_color_start+1,
							"scale/clip-only changes must reuse the uploaded image texture")
					}
					cases += 1
				}
			}
			testing.expect(t, compositor.images.texture_upload_count == uploads_at_color_start+1,
				"one image handle uploads exactly one texture across its scale/clip cases")
			_ = alicorn.image_release(&rt, handle)
		}
		delete(pixels)
		validation_target_destroy(&gpu, &target)
		alicorn.destroy_runtime(&rt)
		Compositor_Destroy(&compositor)
	}
	testing.expectf(t, cases == 48, "image validation mirror must run 48 cases, ran %d", cases)
	fmt.println("image_gpu_validation", "backend", "webgpu", "cases", cases,
		"scales", "1,1.25,1.5,2", "targets", "SDR,SDR_LINEAR",
		"midtone_fidelity", true, "clipped_translation", true, "correct_source_over", true)
}
