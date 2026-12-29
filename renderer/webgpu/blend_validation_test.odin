#+build !js
package webgpu_renderer

import "core:fmt"
import "core:math"
import "core:testing"
import alicorn "../../runtime"
import blend_matrix "../../tests/fixtures/blend_matrix"
import runa "../../third_party/Runa"
import "vendor:wgpu"

// WebGPU mirror of the SDL_GPU 348-case source-over blend matrix. The case
// definitions, expected formulas, and CPU-owned icon/text coverage sampling
// live in tests/fixtures/blend_matrix; this file only supplies the WebGPU
// offscreen readback and the glyph-mesh sample locator.

Webgpu_Blend_Context :: struct {
	gpu:        ^Webgpu_Test_GPU,
	compositor: ^WebGPU_Compositor,
	rt:         ^alicorn.Runtime,
	target:     ^Validation_Target,
	revision:   u64,
}

webgpu_blend_readback :: proc(
	user: rawptr,
	display: []alicorn.Paint_Command,
	scale: f32,
	background: [4]f32,
	pixels: []u8,
) -> bool {
	ctx := cast(^Webgpu_Blend_Context)user
	ctx.revision += 1
	view := alicorn.Paint_Display_List_View{
		commands=display,
		revision=ctx.revision,
	}
	return webgpu_validation_render(
		ctx.gpu, ctx.compositor, ctx.rt, view, ctx.target,
		scale, scale, background, pixels,
	)
}

webgpu_blend_setup_text :: proc(
	user: rawptr,
	rt: ^alicorn.Runtime,
) -> (handle: alicorn.Text_Run_Handle, ok: bool) {
	_ = user
	// Curved glyph retains antialiased texels even when hinted stems align
	// exactly to the pixel grid at a particular raster scale.
	return alicorn.runtime_host_text_run_set(rt, 1, "O", 24)
}

webgpu_blend_text_samples :: proc(
	user: rawptr,
	scale: f32,
) -> (samples: [2]blend_matrix.Sample, ok: bool) {
	ctx := cast(^Webgpu_Blend_Context)user
	renderer := &ctx.compositor.text
	if len(renderer.draws) != 1 {
		fmt.println("blend_text_fixture_draw_count", len(renderer.draws))
		return
	}
	draw := renderer.draws[0]
	page, valid := runa.atlas_page_view(&ctx.rt.text_engine.atlas, draw.page_index, draw.is_color)
	if !valid || draw.is_color { return }
	first := int(draw.first_vertex)
	if first < 0 || first+6 > len(renderer.vertices) { return }
	quad := renderer.vertices[first:][:6]
	x0 := int(math.round(quad[0].position[0]))
	y0 := int(math.round(quad[0].position[1]))
	width := int(math.round(quad[2].position[0]-quad[0].position[0]))
	height := int(math.round(quad[2].position[1]-quad[0].position[1]))
	if abs(quad[0].position[0]-f32(x0)) > 0.001 || abs(quad[0].position[1]-f32(y0)) > 0.001 {
		fmt.println("blend_text_fixture_fractional_origin", quad[0].position)
		return
	}
	u0 := int(math.round(quad[0].uv[0]*f32(page.Width)))
	v0 := int(math.round(quad[0].uv[1]*f32(page.Height)))
	full, edge := false, false
	for y in 0..<height {
		for x in 0..<width {
			px, py := x0+x, y0+y
			if px < 0 || py < 0 || px >= blend_matrix.SIZE || py >= blend_matrix.SIZE { continue }
			mask := page.Pixels[(v0+y)*int(page.Width)+u0+x]
			if mask == 255 && !full { samples[0] = {px, py, 1}; full = true }
			if mask >= 64 && mask <= 192 && !edge { samples[1] = {px, py, f32(mask)/255}; edge = true }
		}
	}
	if !full || !edge {
		fmt.println("blend_text_fixture_coverage_missing", "full", full, "edge", edge, "size", width, height)
	}
	return samples, full && edge
}

@(test)
test_blend_matrix_webgpu_348_cases :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !testing.expect(t, webgpu_test_gpu_open(&gpu), "blend matrix requires a WebGPU adapter") { return }
	compositor, created := Compositor_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, created, "the blend matrix compositor must initialize") { return }
	defer Compositor_Destroy(&compositor)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 64, 64})
	defer alicorn.destroy_runtime(&rt)
	target, target_ok := validation_target_create(&gpu, .RGBA8Unorm, blend_matrix.SIZE, blend_matrix.SIZE)
	if !testing.expect(t, target_ok, "the blend matrix target must initialize") { return }
	defer validation_target_destroy(&gpu, &target)
	pixels := make([]u8, int(target.bytes))
	defer delete(pixels)
	ctx := Webgpu_Blend_Context{
		gpu=&gpu, compositor=&compositor, rt=&rt, target=&target,
	}
	backend := blend_matrix.Backend{
		user=&ctx,
		readback=webgpu_blend_readback,
		text_samples=webgpu_blend_text_samples,
		setup_text=webgpu_blend_setup_text,
	}
	stats, ok := blend_matrix.run_cases(&backend, &rt, pixels)
	for family in blend_matrix.Family {
		fmt.println("blend_gpu_family", family, "cases", stats.family_cases[family],
			"failed", stats.family_failed[family])
	}
	fmt.println("blend_gpu_validation", "backend", "webgpu", "target", "RGBA8_UNORM",
		"scales", "1,1.25,1.5,2", "destination_alpha", "0,0.4,1", "per_corner_masks", 16,
		"cases", stats.cases, "expected_cases", blend_matrix.EXPECTED_CASES,
		"failed", stats.failed, "rgba_tolerance_bytes", 2)
	testing.expectf(t, stats.cases == blend_matrix.EXPECTED_CASES,
		"blend matrix must run %d cases, ran %d", blend_matrix.EXPECTED_CASES, stats.cases)
	testing.expectf(t, stats.failed == 0 && ok,
		"blend matrix must pass every case: failed=%d ok=%v", stats.failed, ok)
	for family in blend_matrix.Family {
		testing.expectf(t, stats.family_cases[family] == blend_matrix.expected_family_cases(family),
			"family %v cases: got %d expected %d", family, stats.family_cases[family],
			blend_matrix.expected_family_cases(family))
	}
}
