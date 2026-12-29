#+build !js
package webgpu_renderer

import "core:fmt"
import "core:math"
import "core:testing"
import alicorn "../../runtime"
import cpu_renderer "../cpu"
import "vendor:wgpu"

// WebGPU mirror of native/sdl_gpu/icon_validation.odin: the same 256x128
// transparent-source-over readbacks at four scales, one and two layers, and two
// tints; every pixel is checked against CPU-owned atlas coverage. The immutable
// WebGPU atlas page must upload once and repeated identical paints must reuse
// the retained icon mesh.

ICON_VALIDATION_WIDTH :: 256
ICON_VALIDATION_HEIGHT :: 128

icon_validation_readback_case :: proc(
	t: ^testing.T,
	gpu: ^Webgpu_Test_GPU,
	compositor: ^WebGPU_Compositor,
	rt: ^alicorn.Runtime,
	target: ^Validation_Target,
	pixels: []u8,
	revision: ^u64,
	scale: f32,
	layers: int,
	tint: alicorn.Color = {1, 0.25, 0.5, 0.8},
) -> bool {
	draw := alicorn.paint_icon_command(
		1, alicorn.Rect{8, 8, 16, 16}, alicorn.Rect{0, 0, ICON_VALIDATION_WIDTH, ICON_VALIDATION_HEIGHT},
		.Search, tint, opacity=0.5,
	)
	display_commands := [2]alicorn.Paint_Command{draw, draw}
	revision^ += 1
	view := alicorn.Paint_Display_List_View{commands=display_commands[:layers], revision=revision^}
	if !testing.expect(t, webgpu_validation_render(
		gpu, compositor, rt, view, target, scale, scale, {0, 0, 0, 0}, pixels,
	), "the icon readback frame must render") { return false }
	x0, y0, x1, y1 := cpu_renderer.Logical_To_Pixel_Bounds(draw.bounds, scale, scale)
	entry, valid := alicorn.icon_atlas_lookup(.Search, x1-x0)
	if !testing.expect(t, valid, "the Search icon must exist at the requested pixel size") { return false }
	page := alicorn.ICON_ATLAS_PAGES[entry.page]
	stride := int(target.stride)
	for y in 0..<int(ICON_VALIDATION_HEIGHT) {
		for x in 0..<int(ICON_VALIDATION_WIDTH) {
			expected_alpha: f32 = 0
			if x >= x0 && x < x1 && y >= y0 && y < y1 {
				coverage := f32(page.pixels[(entry.y+y-y0)*page.width+entry.x+x-x0])/255
				alpha := coverage*tint.a*0.5
				for _ in 0..<layers { expected_alpha = alpha+(1-alpha)*expected_alpha }
			}
			expected := [4]f32{
				expected_alpha*tint.r, expected_alpha*tint.g,
				expected_alpha*tint.b, expected_alpha,
			}
			offset := y*stride+x*4
			for channel in 0..<4 {
				want := int(math.round(expected[channel]*255))
				if abs(int(pixels[offset+channel])-want) > 2 {
					fmt.println("icon_readback_mismatch", "backend", "webgpu", "scale", scale,
						"layers", layers, "tint", tint, "pixel", x, y, "channel", channel,
						"actual", pixels[offset+channel], "expected", want)
					testing.expect(t, false, "icon readback pixel must match CPU atlas coverage")
					return false
				}
			}
		}
	}
	return true
}

@(test)
test_icon_webgpu_atlas_validation :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !testing.expect(t, webgpu_test_gpu_open(&gpu), "icon validation requires a WebGPU adapter") { return }
	compositor, created := Compositor_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, created, "the icon validation compositor must initialize") { return }
	defer Compositor_Destroy(&compositor)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, ICON_VALIDATION_WIDTH, ICON_VALIDATION_HEIGHT})
	defer alicorn.destroy_runtime(&rt)
	target, target_ok := validation_target_create(
		&gpu, .RGBA8Unorm, ICON_VALIDATION_WIDTH, ICON_VALIDATION_HEIGHT,
	)
	if !testing.expect(t, target_ok, "the icon validation target must initialize") { return }
	defer validation_target_destroy(&gpu, &target)
	pixels := make([]u8, int(target.bytes))
	defer delete(pixels)
	revision := u64(0)
	first_rendered := false
	cases := 0
	scales := [4]f32{1, 1.25, 1.5, 2}
	for scale in scales {
		for layers in 1..=2 {
			if !icon_validation_readback_case(
				t, &gpu, &compositor, &rt, &target, pixels, &revision, scale, layers,
			) { return }
			if !first_rendered {
				first_rendered = true
			} else {
				// Every case after the first must reuse the single immutable page.
				testing.expect(t, compositor.icons.atlas_page_upload_count == 1,
					"the immutable icon atlas must upload exactly one page")
			}
			cases += 1
			rebuilds := compositor.icons.mesh_rebuild_count
			cache_hits := compositor.icons.mesh_cache_hits
			uploads := compositor.icons.atlas_page_upload_count
			if !icon_validation_readback_case(
				t, &gpu, &compositor, &rt, &target, pixels, &revision, scale, layers,
			) { return }
			testing.expect(t, compositor.icons.mesh_rebuild_count == rebuilds &&
				compositor.icons.mesh_cache_hits == cache_hits+1 &&
				compositor.icons.atlas_page_upload_count == uploads,
				"an identical icon paint must reuse the retained mesh and atlas page")
			cases += 1
			if !icon_validation_readback_case(
				t, &gpu, &compositor, &rt, &target, pixels, &revision, scale, layers,
				alicorn.Color{0.2, 0.8, 0.35, 0.5},
			) { return }
			cases += 1
		}
	}
	testing.expect(t, compositor.icons.atlas_page_upload_count == 1 &&
		compositor.icons.atlas_upload_bytes > 0,
		"all scales and layers must share the single immutable icon atlas page")
	testing.expect(t, compositor.icons.mesh_cache_hits >= 8,
		"each repeated identical icon paint must increment the mesh cache hit counter")
	fmt.println("icon_gpu_validation", "backend", "webgpu", "cases", cases,
		"atlas_uploads", compositor.icons.atlas_page_upload_count,
		"atlas_bytes", compositor.icons.atlas_upload_bytes,
		"mesh_cache_hits", compositor.icons.mesh_cache_hits,
		"transparent_source_over", true)
}
