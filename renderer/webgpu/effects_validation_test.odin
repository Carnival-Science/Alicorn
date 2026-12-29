#+build !js
package webgpu_renderer

import "core:fmt"
import "core:math"
import "core:testing"
import alicorn "../../runtime"
import blend_matrix "../../tests/fixtures/blend_matrix"
import cpu_renderer "../cpu"
import "vendor:wgpu"

// WebGPU mirror of native/sdl_gpu/effects_validation.odin: the nine dense
// Gaussian readback probes (sigma 1/4/8 at 1x/1.5x/2x), independent CPU
// Gaussian oracle, cache reuse and prefix/geometry invalidation, and
// over-budget fallback parity. WebGPU composites the prefix through its own
// opaque capture clear, so the reference starts from the same WebGPU-rendered
// local prefix pixels instead of SDL's transparent isolation clear.

EFFECT_VALIDATION_WIDTH :: 384
EFFECT_VALIDATION_HEIGHT :: 256
EFFECT_VALIDATION_BACKGROUND :: [4]f32{0.08, 0.12, 0.18, 1}
EFFECT_VALIDATION_CLEAR :: [4]f32{0.035, 0.045, 0.065, 1}

effects_validation_build_prefix :: proc(rt: ^alicorn.Runtime) -> (prefix: [dynamic]alicorn.Paint_Command, ok: bool) {
	if !alicorn.text_engine_load_font(&rt.text_engine, alicorn.DEFAULT_UI_FONT_DATA) { return }
	text_handle, text_ok := alicorn.runtime_host_text_run_set(
		rt, 1, "Retained UI: source / palette / selection", 14,
	)
	if !text_ok { return }
	clip := alicorn.Rect{0, 0, EFFECT_VALIDATION_WIDTH, EFFECT_VALIDATION_HEIGHT}
	prefix = make([dynamic]alicorn.Paint_Command, 0, 32)
	append(&prefix, alicorn.paint_surface_command(
		1, clip, clip, alicorn.Color{EFFECT_VALIDATION_BACKGROUND[0],
			EFFECT_VALIDATION_BACKGROUND[1], EFFECT_VALIDATION_BACKGROUND[2], 1},
	))
	for i in 0..<12 {
		color := alicorn.Color{0.12+f32(i%3)*0.15, 0.3, 0.52, 0.7}
		append(&prefix, alicorn.paint_surface_command(
			1, {f32(i*32), 0, 16, EFFECT_VALIDATION_HEIGHT}, clip, color,
		))
	}
	for i in 0..<9 {
		append(&prefix, alicorn.paint_text_command(
			2, {14, f32(18+i*25), 350, 22}, clip, text_handle, {0.95, 0.85, 0.48, 0.8},
		))
	}
	ok = true
	return
}

effects_validation_view :: proc(commands: []alicorn.Paint_Command, revision: ^u64) -> alicorn.Paint_Display_List_View {
	revision^ += 1
	return alicorn.Paint_Display_List_View{commands=commands, revision=revision^}
}

effects_validation_render :: proc(
	gpu: ^Webgpu_Test_GPU,
	compositor: ^WebGPU_Compositor,
	rt: ^alicorn.Runtime,
	commands: []alicorn.Paint_Command,
	revision: ^u64,
	target: ^Validation_Target,
	scale: f32,
	pixels: []u8,
) -> bool {
	view := effects_validation_view(commands, revision)
	return webgpu_validation_render(
		gpu, compositor, rt, view, target, scale, scale, EFFECT_VALIDATION_CLEAR, pixels,
	)
}

// Dense CPU Gaussian oracle using every integer kernel coefficient directly.
// The GPU uses bilinear-paired taps and half-float accumulation.
effects_validation_dense_gaussian :: proc(
	source: []u8,
	width, height: int,
	sigma_pixels: f32,
) -> (filtered: []f32, ok: bool) {
	weights, radius, weights_ok := cpu_renderer.Backdrop_Effect_Gaussian_Weights(sigma_pixels)
	if !weights_ok || len(source) != width*height*4 { return }
	center := cpu_renderer.BACKDROP_EFFECT_MAX_GAUSSIAN_RADIUS_PIXELS
	normalized := make([]f32, len(source))
	ping := make([]f32, len(source))
	filtered = make([]f32, len(source))
	defer delete(normalized)
	defer delete(ping)
	for value, index in source { normalized[index] = f32(value)/255 }
	for axis in 0..<2 {
		input, output := normalized, ping
		if axis == 1 { input, output = ping, filtered }
		for y in 0..<height {
			for x in 0..<width {
				for c in 0..<4 {
					sum := f32(0)
					for offset in -radius..<(radius+1) {
						sx, sy := x, y
						if axis == 0 { sx = clamp(x+offset, 0, width-1) } else { sy = clamp(y+offset, 0, height-1) }
						sum += input[(sy*width+sx)*4+c]*weights[center+offset]
					}
					output[(y*width+x)*4+c] = sum
				}
			}
		}
	}
	ok = true
	return
}

effects_validation_pixel :: proc(pixels: []u8, stride, x, y: int) -> [4]u8 {
	offset := y*stride+x*4
	return {pixels[offset], pixels[offset+1], pixels[offset+2], pixels[offset+3]}
}

effects_validation_compare_case :: proc(
	scale: f32,
	plan: cpu_renderer.Backdrop_Effect_Plan,
	base_pixels: []u8,
	base_stride: int,
	actual_pixels: []u8,
	actual_stride: int,
	filtered: []f32,
	overlay: alicorn.Rect,
) -> (worst: int, failed: bool) {
	width := int(384*scale)
	height := int(256*scale)
	out_x0, out_y0, out_x1, out_y1 := cpu_renderer.Logical_To_Pixel_Bounds(plan.output_clip, scale, scale)
	ox := int(math.round(f64(plan.source_bounds.x)*f64(plan.scale)))
	oy := int(math.round(f64(plan.source_bounds.y)*f64(plan.scale)))
	ov_x0, ov_y0, ov_x1, ov_y1 := cpu_renderer.Logical_To_Pixel_Bounds(overlay, scale, scale)
	w, h := int(plan.width), int(plan.height)
	reported := false
	for y in 0..<height {
		for x in 0..<width {
			base := effects_validation_pixel(base_pixels, base_stride, x, y)
			expected := [4]f32{
				f32(base[0])/255, f32(base[1])/255, f32(base[2])/255, f32(base[3])/255,
			}
			if x >= out_x0 && x < out_x1 && y >= out_y0 && y < out_y1 {
				fx, fy := x-ox, y-oy
				if fx < 0 || fy < 0 || fx >= w || fy >= h {
					if !failed {
						fmt.println("effects_reference_outside_capture", "scale", scale, "pixel", x, y,
							"origin", ox, oy, "size", w, h)
					}
					failed = true
					continue
				}
				index := (fy*w+fx)*4
				a := filtered[index+3]
				for c in 0..<4 { expected[c] = filtered[index+c]+expected[c]*(1-a) }
			}
			if x >= ov_x0 && x < ov_x1 && y >= ov_y0 && y < ov_y1 {
				expected = blend_matrix.over(expected, alicorn.Color{1, 0, 0, 0.5})
			}
			actual := effects_validation_pixel(actual_pixels, actual_stride, x, y)
			for c in 0..<4 {
				want := int(math.round(clamp(expected[c], 0, 1)*255))
				delta := abs(int(actual[c])-want)
				if delta > worst { worst = delta }
				if delta > 3 {
					if !failed {
						fmt.println("effects_reference_mismatch", "scale", scale, "sigma", plan.sigma_pixels,
							"pixel", x, y, "channel", c, "error", delta, "actual", actual[c],
							"expected", want, "expected_float", expected[c])
					}
					failed = true
				}
			}
		}
	}
	return
}

effects_validation_plan :: proc(scale, sigma: f32) -> (plan: cpu_renderer.Backdrop_Effect_Plan, ok: bool) {
	plan, ok = cpu_renderer.Backdrop_Effect_Plan_Make(cpu_renderer.Backdrop_Effect_Request{
		enabled=true,
		key=9,
		source_generation=1,
		region={16, 16, 128, 96},
		clip={24, 20, 116, 92},
		scale=scale,
		sigma=sigma,
		depth=1,
	})
	return
}

@(test)
test_effects_webgpu_gaussian_reference_matrix :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !testing.expect(t, webgpu_test_gpu_open(&gpu), "effects validation requires a WebGPU adapter") { return }
	compositor, created := Compositor_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, created, "the effects compositor must initialize") { return }
	defer Compositor_Destroy(&compositor)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, EFFECT_VALIDATION_WIDTH, EFFECT_VALIDATION_HEIGHT})
	defer alicorn.destroy_runtime(&rt)
	prefix, prefix_ok := effects_validation_build_prefix(&rt)
	if !testing.expect(t, prefix_ok, "the effects scene must build") { return }
	defer delete(prefix)
	revision := u64(0)
	scales := [3]f32{1, 1.5, 2}
	sigmas := [3]f32{1, 4, 8}
	overlay := alicorn.Rect{40, 36, 20, 16}
	viewport := alicorn.Rect{0, 0, EFFECT_VALIDATION_WIDTH, EFFECT_VALIDATION_HEIGHT}
	region := alicorn.Rect{16, 16, 128, 96}
	clip := alicorn.Rect{24, 20, 116, 92}
	cases, failed_cases, worst_error := 0, 0, 0
	for scale in scales {
		width := u32(384*scale)
		height := u32(256*scale)
		main_target, main_ok := validation_target_create(&gpu, .RGBA8Unorm, width, height)
		if !testing.expect(t, main_ok, "the effects target must initialize") { return }
		base_pixels := make([]u8, int(main_target.bytes))
		actual_pixels := make([]u8, int(main_target.bytes))
		if !testing.expect(t, effects_validation_render(
			&gpu, &compositor, &rt, prefix[:], &revision, &main_target, scale, base_pixels,
		), "the base effects scene must render") {
			delete(base_pixels); delete(actual_pixels)
			validation_target_destroy(&gpu, &main_target)
			return
		}
		for sigma in sigmas {
			plan, plan_ok := effects_validation_plan(scale, sigma)
			if !testing.expect(t, plan_ok && plan.active, "the Gaussian plan must be valid") {
				delete(base_pixels); delete(actual_pixels)
				validation_target_destroy(&gpu, &main_target)
				return
			}
			local := cpu_renderer.Backdrop_Effect_Local_Prefix(prefix[:], plan.source_bounds, context.allocator)
			source_target, source_ok := validation_target_create(&gpu, .RGBA8Unorm, plan.width, plan.height)
			if !testing.expect(t, source_ok, "the effect source target must initialize") {
				delete(local); delete(base_pixels); delete(actual_pixels)
				validation_target_destroy(&gpu, &main_target)
				return
			}
			source_raw := make([]u8, int(source_target.bytes))
			source_stride := int(source_target.stride)
			local_rendered := effects_validation_render(
				&gpu, &compositor, &rt, local, &revision, &source_target, scale, source_raw,
			)
			delete(local)
			validation_target_destroy(&gpu, &source_target)
			if !testing.expect(t, local_rendered, "the isolated effect source must render") {
				delete(source_raw); delete(base_pixels); delete(actual_pixels)
				validation_target_destroy(&gpu, &main_target)
				return
			}
			source_pixels := make([]u8, int(plan.width*plan.height*4))
			for y in 0..<int(plan.height) {
				copy(source_pixels[y*int(plan.width)*4:][:int(plan.width)*4],
					source_raw[y*source_stride:][:int(plan.width)*4])
			}
			delete(source_raw)
			filtered, filter_ok := effects_validation_dense_gaussian(source_pixels, int(plan.width), int(plan.height), plan.sigma_pixels)
			delete(source_pixels)
			if !testing.expect(t, filter_ok, "the dense Gaussian oracle must evaluate") {
				delete(base_pixels); delete(actual_pixels)
				validation_target_destroy(&gpu, &main_target)
				return
			}
			final_commands := make([dynamic]alicorn.Paint_Command, 0, len(prefix)+2)
			append(&final_commands, ..prefix[:])
			append(&final_commands,
				alicorn.paint_backdrop_effect_command(9, region, clip, alicorn.backdrop_blur(sigma)),
				alicorn.paint_surface_command(4, overlay, viewport, alicorn.Color{1, 0, 0, 0.5}),
			)
			final_rendered := effects_validation_render(
				&gpu, &compositor, &rt, final_commands[:], &revision, &main_target, scale, actual_pixels,
			)
			delete(final_commands)
			if !testing.expect(t, final_rendered, "the Gaussian effect frame must render") {
				delete(filtered); delete(base_pixels); delete(actual_pixels)
				validation_target_destroy(&gpu, &main_target)
				return
			}
			worst, mismatch := effects_validation_compare_case(
				scale, plan, base_pixels, int(main_target.stride), actual_pixels, int(main_target.stride),
				filtered, overlay,
			)
			delete(filtered)
			worst_error = max(worst_error, worst)
			cases += 1
			if mismatch { failed_cases += 1 }
			kernel_radius, _ := cpu_renderer.Backdrop_Effect_Gaussian_Radius(plan.sigma_pixels)
			fmt.println("effects_gaussian_readback", "backend", "webgpu", "scale", scale,
				"sigma_pixels", plan.sigma_pixels, "kernel_radius", kernel_radius,
				"paired_taps", plan.filter_tap_count, "worst_rgba8_error", worst, "passed", !mismatch)
		}
		delete(base_pixels)
		delete(actual_pixels)
		validation_target_destroy(&gpu, &main_target)
	}
	testing.expectf(t, cases == 9 && failed_cases == 0,
		"effects Gaussian mirror must pass 9 cases: ran %d failed %d worst %d", cases, failed_cases, worst_error)
}

effects_validation_entry_for :: proc(compositor: ^WebGPU_Compositor, owner: alicorn.Node_ID) -> ^Backdrop_Effect_Entry {
	for &entry in compositor.backdrops {
		if entry.owner == owner { return &entry }
	}
	return nil
}

@(test)
test_effects_webgpu_cache_invalidation_and_budget :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !testing.expect(t, webgpu_test_gpu_open(&gpu), "effects validation requires a WebGPU adapter") { return }
	compositor, created := Compositor_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, created, "the effects compositor must initialize") { return }
	defer Compositor_Destroy(&compositor)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, EFFECT_VALIDATION_WIDTH, EFFECT_VALIDATION_HEIGHT})
	defer alicorn.destroy_runtime(&rt)
	prefix, prefix_ok := effects_validation_build_prefix(&rt)
	if !testing.expect(t, prefix_ok, "the effects scene must build") { return }
	defer delete(prefix)
	revision := u64(0)
	viewport := alicorn.Rect{0, 0, EFFECT_VALIDATION_WIDTH, EFFECT_VALIDATION_HEIGHT}
	region := alicorn.Rect{56, 40, 160, 120}
	clip := alicorn.Rect{64, 48, 144, 104}
	owner := alicorn.Node_ID(2)
	display_commands := make([dynamic]alicorn.Paint_Command, 0, len(prefix)+2)
	append(&display_commands, ..prefix[:])
	append(&display_commands,
		alicorn.paint_backdrop_effect_command(owner, region, clip, alicorn.backdrop_blur(4)),
		alicorn.paint_surface_command(3, region, clip, alicorn.Color{1, 1, 1, 0.12}),
	)
	defer delete(display_commands)
	target, target_ok := validation_target_create(&gpu, .RGBA8Unorm, EFFECT_VALIDATION_WIDTH, EFFECT_VALIDATION_HEIGHT)
	if !testing.expect(t, target_ok, "the effects target must initialize") { return }
	defer validation_target_destroy(&gpu, &target)
	first := make([]u8, int(target.bytes))
	second := make([]u8, int(target.bytes))
	defer delete(first)
	defer delete(second)
	if !testing.expect(t, effects_validation_render(
		&gpu, &compositor, &rt, display_commands[:], &revision, &target, 1, first,
	), "the initial retained-effects frame must render") { return }
	entry := effects_validation_entry_for(&compositor, owner)
	if !testing.expect(t, entry != nil && entry.ready, "the effect marker must prepare") { return }
	entry_renderer := &entry.renderer
	captures := entry_renderer.capture_count
	h_passes := entry_renderer.horizontal_pass_count
	v_passes := entry_renderer.vertical_pass_count
	composites := entry_renderer.composite_count
	mesh_rebuilds := entry_renderer.mesh_rebuild_count
	initial_generation := entry.plan.source_generation
	if !testing.expect(t, captures == 1 && h_passes == 1 && v_passes == 1 &&
		composites == 1 && mesh_rebuilds == 1,
		"the first frame should capture, filter both axes, composite, and build one mesh") { return }

	// Identical prefix and marker reuse the completed output.
	if !testing.expect(t, effects_validation_render(
		&gpu, &compositor, &rt, display_commands[:], &revision, &target, 1, second,
	), "the unchanged retained-effects frame must render") { return }
	entry = effects_validation_entry_for(&compositor, owner)
	entry_renderer = &entry.renderer
	testing.expect(t, entry_renderer.cache_hits == 1 && entry_renderer.capture_count == captures &&
		entry_renderer.horizontal_pass_count == h_passes &&
		entry_renderer.vertical_pass_count == v_passes &&
		entry_renderer.composite_count == composites+1,
		"an unchanged prefix must reuse the completed capture/filter output")
	testing.expect(t, entry.plan.source_generation == initial_generation)
	for value, index in first {
		if value != second[index] {
			testing.expect(t, false, "an unchanged retained effect must reproduce identical pixels")
			break
		}
	}

	// Changing a prefix fill invalidates the effect pixels but reuses the mesh.
	display_commands[2].payload = alicorn.Surface_Paint{
		fill={0, 1, 0, 0.8}, shape=alicorn.Surface_Paint_Shape{kind=.Rectangle},
	}
	if !testing.expect(t, effects_validation_render(
		&gpu, &compositor, &rt, display_commands[:], &revision, &target, 1, second,
	), "the changed prefix frame must render") { return }
	entry = effects_validation_entry_for(&compositor, owner)
	entry_renderer = &entry.renderer
	testing.expect(t, entry.plan.source_generation != initial_generation &&
		entry_renderer.cache_hits == 1 && entry_renderer.capture_count == captures+1 &&
		entry_renderer.horizontal_pass_count == h_passes+1 &&
		entry_renderer.vertical_pass_count == v_passes+1 &&
		entry_renderer.mesh_rebuild_count == mesh_rebuilds,
		"a changed prefix must recapture and filter without rebuilding the Gaussian mesh")
	changed := false
	for value, index in first {
		if value != second[index] { changed = true; break }
	}
	testing.expect(t, changed, "a changed prefix must change the blurred output")

	// Over-budget marker: only the effect marker is skipped and ordinary paint
	// after it matches the same display with the marker omitted.
	huge_region := alicorn.Rect{0, 0, 1600, 1600}
	fallback_generation := cpu_renderer.Backdrop_Effect_Prefix_Generation_For_Runtime(
		&rt, prefix[:], huge_region, viewport, 1, 1, 2,
	)
	huge_plan, huge_ok := cpu_renderer.Backdrop_Effect_Plan_Make(cpu_renderer.Backdrop_Effect_Request{
		enabled=true, key=u64(owner), source_generation=fallback_generation,
		region=huge_region, clip=viewport, scale=1, sigma=2, depth=1,
	})
	huge_bytes := u64(huge_plan.width)*u64(huge_plan.height)*20 + WEBGPU_BACKDROP_EFFECT_VERTEX_BYTES
	if !testing.expect(t, huge_ok && huge_plan.active &&
		huge_bytes > WEBGPU_BACKDROP_EFFECT_RESIDENT_BUDGET_BYTES,
		"the fallback fixture must produce a valid over-budget plan") { return }
	fallback_commands := make([dynamic]alicorn.Paint_Command, 0, len(prefix)+2)
	append(&fallback_commands, ..prefix[:])
	append(&fallback_commands,
		alicorn.paint_backdrop_effect_command(owner, huge_region, viewport, alicorn.backdrop_blur(2)),
		alicorn.paint_surface_command(3, region, clip, alicorn.Color{1, 1, 1, 0.12}),
	)
	defer delete(fallback_commands)
	without_marker := make([dynamic]alicorn.Paint_Command, 0, len(prefix)+1)
	append(&without_marker, ..prefix[:])
	append(&without_marker, alicorn.paint_surface_command(3, region, clip, alicorn.Color{1, 1, 1, 0.12}))
	defer delete(without_marker)
	fallback_pixels := make([]u8, int(target.bytes))
	plain_pixels := make([]u8, int(target.bytes))
	defer delete(fallback_pixels)
	defer delete(plain_pixels)
	if !testing.expect(t, effects_validation_render(
		&gpu, &compositor, &rt, fallback_commands[:], &revision, &target, 1, fallback_pixels,
	), "the over-budget fallback frame must render") { return }
	entry = effects_validation_entry_for(&compositor, owner)
	testing.expect(t, entry == nil || !entry.ready,
		"the over-budget effect marker must not be ready")
	if !testing.expect(t, effects_validation_render(
		&gpu, &compositor, &rt, without_marker[:], &revision, &target, 1, plain_pixels,
	), "the no-marker comparison frame must render") { return }
	for value, index in fallback_pixels {
		if value != plain_pixels[index] {
			testing.expect(t, false, "over-budget fallback must match ordinary paint with the marker omitted")
			break
		}
	}

	// A retained custom geometry surface keeps the same geometry handle while
	// its payload revision changes. The effect key must include the resolved
	// payload, causing a fresh capture/filter and replacement output pixels.
	alicorn.invalidate_root(&rt, "effects geometry payload revision")
	ui, build := alicorn.begin_frame(&rt)
	if !testing.expect(t, build, "the geometry effects scene must build") { return }
	alicorn.container_begin(&ui, .Root, label="effect-payload-root")
	geometry_owner := alicorn.gpu_geometry_surface(&ui, "effect-payload-surface",
		alicorn.layout_style(width=EFFECT_VALIDATION_WIDTH, height=EFFECT_VALIDATION_HEIGHT))
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	geometry_segments := [1]alicorn.GPU_Surface_Line_Segment{{
		start={18, 34}, end={176, 34}, thickness=48, color={0.92, 0.12, 0.16, 1},
	}}
	if !testing.expect(t, alicorn.gpu_surface_update_geometry(
		&rt, geometry_owner, geometry_segments[:], nil,
	), "the geometry surface payload must update") { return }
	geometry_handle := alicorn.paint_geometry_handle_for_node(rt.nodes[geometry_owner])
	geometry_region := alicorn.Rect{12, 10, 180, 90}
	geometry_clip := alicorn.Rect{0, 0, EFFECT_VALIDATION_WIDTH, EFFECT_VALIDATION_HEIGHT}
	geometry_commands := [2]alicorn.Paint_Command{
		alicorn.paint_geometry_command(geometry_owner, geometry_clip, geometry_clip, geometry_handle),
		alicorn.paint_backdrop_effect_command(73, geometry_region, geometry_clip, alicorn.backdrop_blur(4)),
	}
	geometry_pixels := make([]u8, int(target.bytes))
	geometry_repeat := make([]u8, int(target.bytes))
	defer delete(geometry_pixels)
	defer delete(geometry_repeat)
	if !testing.expect(t, effects_validation_render(
		&gpu, &compositor, &rt, geometry_commands[:], &revision, &target, 1, geometry_pixels,
	), "the geometry effects frame must render") { return }
	geometry_entry := effects_validation_entry_for(&compositor, alicorn.Node_ID(73))
	if !testing.expect(t, geometry_entry != nil && geometry_entry.ready,
		"the geometry effect marker must prepare") { return }
	old_payload, old_payload_ok := alicorn.gpu_surface_payload_resolve(&rt, geometry_handle)
	old_generation := geometry_entry.plan.source_generation
	geometry_captures := geometry_entry.renderer.capture_count
	geometry_mesh := geometry_entry.renderer.mesh_rebuild_count
	geometry_segments[0].color = {0.1, 0.28, 0.96, 1}
	if !testing.expect(t, alicorn.gpu_surface_update_geometry(
		&rt, geometry_owner, geometry_segments[:], nil,
	), "the geometry payload replacement must update") { return }
	new_handle := alicorn.paint_geometry_handle_for_node(rt.nodes[geometry_owner])
	new_payload, new_payload_ok := alicorn.gpu_surface_payload_resolve(&rt, new_handle)
	testing.expect(t, new_handle == geometry_handle && old_payload_ok && new_payload_ok &&
		new_payload.revision > old_payload.revision,
		"a geometry payload replacement keeps its handle and advances its revision")
	geometry_commands[0] = alicorn.paint_geometry_command(
		geometry_owner, geometry_clip, geometry_clip, new_handle,
	)
	if !testing.expect(t, effects_validation_render(
		&gpu, &compositor, &rt, geometry_commands[:], &revision, &target, 1, geometry_repeat,
	), "the replacement geometry effects frame must render") { return }
	geometry_entry = effects_validation_entry_for(&compositor, alicorn.Node_ID(73))
	testing.expect(t, geometry_entry != nil && geometry_entry.ready &&
		geometry_entry.plan.source_generation != old_generation &&
		geometry_entry.renderer.capture_count == geometry_captures+1 &&
		geometry_entry.renderer.mesh_rebuild_count == geometry_mesh,
		"a changed geometry payload must recapture and filter without rebuilding the Gaussian mesh")
	geometry_changed := false
	for value, index in geometry_pixels {
		if value != geometry_repeat[index] { geometry_changed = true; break }
	}
	testing.expect(t, geometry_changed, "a changed geometry payload must change the blurred output")
	copy(geometry_pixels, geometry_repeat)
	if !testing.expect(t, effects_validation_render(
		&gpu, &compositor, &rt, geometry_commands[:], &revision, &target, 1, geometry_repeat,
	), "the settled geometry effects frame must render") { return }
	geometry_entry = effects_validation_entry_for(&compositor, alicorn.Node_ID(73))
	testing.expect(t, geometry_entry != nil && geometry_entry.renderer.capture_count == geometry_captures+1,
		"an unchanged geometry payload must reuse the completed capture")
	for value, index in geometry_pixels {
		if value != geometry_repeat[index] {
			testing.expect(t, false, "an unchanged geometry payload must reproduce identical output")
			break
		}
	}
	fmt.println("effects_gpu_validation", "backend", "webgpu", "dense_gaussian_reference_cases", 9,
		"cache_reused", true, "prefix_invalidation", true, "geometry_payload_revision", true,
		"budget_fallback_parity", true,
		"budget_fallback_plan_bytes", huge_bytes, "budget_bytes", WEBGPU_BACKDROP_EFFECT_RESIDENT_BUDGET_BYTES)
}
