package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import alicorn "../runtime"
import paint_reference "./paint_reference"
import runa "../third_party/Runa"

cpu_reference_quantize :: proc(value: f32) -> u8 {
	bounded := value
	if bounded < 0 { bounded = 0 }
	if bounded > 1 { bounded = 1 }
	return u8(bounded*255+0.5)
}

test_paint_surface_matches_color :: proc(command: alicorn.Paint_Command, expected: alicorn.Color) -> bool {
	color, ok := alicorn.paint_surface_color(command)
	return ok && color == expected
}

test_first_surface_color :: proc(node: ^alicorn.Node) -> (color: alicorn.Color, ok: bool) {
	if node == nil { return }
	for command in node.paint {
		if color, ok := alicorn.paint_surface_color(command); ok { return color, true }
	}
	return
}
TEST_UI_FONT_DATA :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")
TEST_UI_ITALIC_FONT_DATA :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Italic-Variable.ttf")
TEST_MONO_FONT_DATA :: #load("../assets/fonts/AtkinsonHyperlegibleMono-Variable.ttf")
TEST_MONO_ITALIC_FONT_DATA :: #load("../assets/fonts/AtkinsonHyperlegibleMono-Italic-Variable.ttf")

S_ROOT :: alicorn.Source_Site{"tests/render.odin", 1, 1, "root"}
S_ROW :: alicorn.Source_Site{"tests/render.odin", 10, 1, "track_row"}
S_BUTTON :: alicorn.Source_Site{"tests/render.odin", 11, 5, "mute_button"}
S_EXTRA :: alicorn.Source_Site{"tests/render.odin", 20, 1, "conditional_sibling"}
S_WRAP :: alicorn.Source_Site{"tests/render.odin", 30, 1, "conditional_wrapper"}
S_REGION :: alicorn.Source_Site{"tests/render.odin", 40, 1, "region"}
S_VLIST :: alicorn.Source_Site{"tests/render.odin", 50, 1, "virtual_list"}
S_VROW :: alicorn.Source_Site{"tests/render.odin", 51, 1, "virtual_row"}
S_LAYOUT_A :: alicorn.Source_Site{"tests/layout.odin", 1, 1, "fixed"}
S_LAYOUT_B :: alicorn.Source_Site{"tests/layout.odin", 2, 1, "grow"}
S_LAYOUT_LIMITED :: alicorn.Source_Site{"tests/layout_constraints.odin", 1, 1, "limited_grow"}
S_LAYOUT_FILL :: alicorn.Source_Site{"tests/layout_constraints.odin", 2, 1, "fill_grow"}
S_LAYOUT_TRAILING :: alicorn.Source_Site{"tests/layout_constraints.odin", 3, 1, "trailing_fixed"}
S_REGION_STRESS :: alicorn.Source_Site{"tests/region_stress.odin", 1, 1, "region"}
S_REGION_STRESS_SCOPE :: alicorn.Source_Site{"tests/region_stress.odin", 2, 1, "scope"}
S_REGION_STRESS_NODE :: alicorn.Source_Site{"tests/region_stress.odin", 3, 1, "node"}
S_REGION_STRESS_SIBLING :: alicorn.Source_Site{"tests/region_stress.odin", 4, 1, "sibling"}
S_REGION_STRESS_NESTED :: alicorn.Source_Site{"tests/region_stress.odin", 5, 1, "nested"}
S_TEXT_A :: alicorn.Source_Site{"tests/text_input.odin", 1, 1, "field_a"}
S_TEXT_B :: alicorn.Source_Site{"tests/text_input.odin", 2, 1, "field_b"}
S_SURFACE :: alicorn.Source_Site{"tests/gpu_surface.odin", 1, 1, "surface"}

virtual_keys: []string

Test_State :: struct {
	failures: int,
}

expect :: proc(state: ^Test_State, condition: bool, message: string) {
	if !condition {
		state.failures += 1
		fmt.println("FAIL:", message)
	}
}

test_cpu_paint_reference :: proc(state: ^Test_State) {
	commands := [2]alicorn.Paint_Command{
		alicorn.paint_surface_command(1, {0, 0, 1, 1}, {0, 0, 1, 1}, {1, 0, 0, 0.5}),
		alicorn.paint_surface_command(2, {0, 0, 1, 1}, {0, 0, 1, 1}, {0, 0, 1, 0.5}),
	}
	pixel: [4]u8
	error := paint_reference.paint_reference_render(commands[:], 1, 1, {}, pixel[:])
	expect(state, error.code == .None, "CPU paint reference must render supported flat surfaces")
	expect(state, pixel == [4]u8{64, 0, 128, 192}, "CPU reference must quantize each source-over result to RGBA8")
	reversed := [2]alicorn.Paint_Command{commands[1], commands[0]}
	error = paint_reference.paint_reference_render(reversed[:], 1, 1, {}, pixel[:])
	expect(state, error.code == .None && pixel == [4]u8{128, 0, 64, 192},
		"source order must remain observable for overlapping translucent surfaces")
	opaque_clear := [1]alicorn.Paint_Command{
		alicorn.paint_surface_command(3, {0, 0, 1, 1}, {0, 0, 1, 1}, {1, 0, 0, 0.5}),
	}
	error = paint_reference.paint_reference_render(opaque_clear[:], 1, 1, [4]u8{16, 32, 64, 255}, pixel[:])
	expect(state, error.code == .None && pixel == [4]u8{136, 16, 32, 255},
		"opaque RGBA8 clear colors must source-over correctly")

	// Bounds move with presentation; the already-resolved clip remains fixed.
	translated := [1]alicorn.Paint_Command{
		alicorn.paint_surface_command(17, {8, 4, 8, 8}, {0, 0, 14, 16}, {1, 0.25, 0, 1}, translation={4, 0}),
	}
	clipped_pixels: [24*16*4]u8
	error = paint_reference.paint_reference_render(translated[:], 24, 16, {}, clipped_pixels[:])
	expect(state, error.code == .None, "CPU reference must accept integer translated bounds with a stationary clip")
	for y in 0..<16 {
		for x in 0..<24 {
			alpha := clipped_pixels[(y*24+x)*4+3]
			inside := x >= 12 && x < 14 && y >= 4 && y < 12
			expect(state, (alpha == 255) == inside, "stationary clipping must intersect translated bounds with half-open edges")
		}
	}

	// Permanent one-command reduction of the GPU clip/translation mutation.
	// Bounds translate but the already-resolved clip remains stationary, so
	// this scene must cover exactly one column by nine rows at x=114.
	stationary_clip_regression := [1]alicorn.Paint_Command{
		paint_reference.paint_reference_stationary_clip_regression(),
	}
	stationary_clip_pixels: [128*128*4]u8
	error = paint_reference.paint_reference_render(stationary_clip_regression[:], 128, 128, {}, stationary_clip_pixels[:])
	expect(state, error.code == .None, "minimized stationary-clip regression scene must render")
	stationary_clip_coverage_matches := true
	for y in 0..<128 {
		for x in 0..<128 {
			alpha := stationary_clip_pixels[(y*128+x)*4+3]
			inside := x == 114 && y >= 101 && y < 110
			if (alpha != 0) != inside { stationary_clip_coverage_matches = false }
		}
	}
	expect(state, stationary_clip_coverage_matches,
		"minimized clip/translation regression must preserve its exact one-by-nine stationary-clip coverage")

	base_commands := [2]alicorn.Paint_Command{
		alicorn.paint_surface_command(1, {4, 4, 12, 8}, {0, 0, 32, 32}, {0.8, 0.2, 0.1, 0.75}),
		alicorn.paint_surface_command(2, {10, 6, 8, 12}, {8, 4, 20, 20}, {0.1, 0.7, 0.3, 0.6}, opacity=0.5),
	}
	transparent_commands := [3]alicorn.Paint_Command{base_commands[0],
		alicorn.paint_surface_command(9, {0, 0, 32, 32}, {0, 0, 32, 32}, {1, 0, 1, 0}),
		base_commands[1],
	}
	base_pixels: [32*32*4]u8
	transparent_pixels: [32*32*4]u8
	error = paint_reference.paint_reference_render(base_commands[:], 32, 32, {}, base_pixels[:])
	expect(state, error.code == .None, "base metamorphic scene must render")
	error = paint_reference.paint_reference_render(transparent_commands[:], 32, 32, {}, transparent_pixels[:])
	expect(state, error.code == .None && base_pixels == transparent_pixels,
		"inserting a fully transparent surface must preserve all pixels")
	clip_only := [1]alicorn.Paint_Command{
		alicorn.paint_surface_command(5, {0, 0, 32, 32}, {8, 4, 20, 20}, {0.5, 0.75, 0.25, 1}),
	}
	clip_pixels: [32*32*4]u8
	error = paint_reference.paint_reference_render(clip_only[:], 32, 32, {}, clip_pixels[:])
	clip_outside_is_clear := true
	for y in 0..<32 {
		for x in 0..<32 {
			alpha := clip_pixels[(y*32+x)*4+3]
			if x < 8 || x >= 28 || y < 4 || y >= 24 {
				if alpha != 0 { clip_outside_is_clear = false }
			}
		}
	}
	expect(state, error.code == .None && clip_outside_is_clear, "clipping must not paint outside the command clip")

	shifted := base_commands
	for i in 0..<len(shifted) {
		shifted[i].bounds.x += 3
		shifted[i].bounds.y += 2
		shifted[i].clip.x += 3
		shifted[i].clip.y += 2
	}
	shifted_pixels: [32*32*4]u8
	error = paint_reference.paint_reference_render(shifted[:], 32, 32, {}, shifted_pixels[:])
	expect(state, error.code == .None, "translated scene and clip must render")
	translation_matches := true
	for y in 0..<28 {
		for x in 0..<29 {
			a := (y*32+x)*4
			b := ((y+2)*32+(x+3))*4
			for channel in 0..<4 {
				if base_pixels[a+channel] != shifted_pixels[b+channel] { translation_matches = false }
			}
		}
	}
	expect(state, translation_matches, "moving bounds, clip, and viewport together must preserve corresponding pixels")

	// Unsupported content rejects the entire list before touching caller storage.
	sentinel: [32]u8
	for i in 0..<len(sentinel) { sentinel[i] = u8(0xA0+i) }
	unsupported := [2]alicorn.Paint_Command{
		alicorn.paint_surface_command(4, {0, 0, 4, 4}, {0, 0, 8, 8}, {1, 0, 0, 1}),
		alicorn.paint_surface_command(99, {0, 0, 4, 4}, {0, 0, 8, 8}, {0, 1, 0, 1},
			shape=alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=2}),
	}
	error = paint_reference.paint_reference_render(unsupported[:], 2, 4, {}, sentinel[:])
	unchanged := true
	for i in 0..<len(sentinel) { if sentinel[i] != u8(0xA0+i) { unchanged = false } }
	expect(state, error.code == .Unsupported_Shape && error.command_index == 1 && error.owner == alicorn.Node_ID(99) && unchanged,
		"unsupported commands must report their source index and owner without partially changing output")
	effect_unsupported := [1]alicorn.Paint_Command{
		alicorn.paint_backdrop_effect_command(100, {0, 0, 2, 4}, {0, 0, 2, 4}, alicorn.backdrop_blur(2)),
	}
	error = paint_reference.paint_reference_render(effect_unsupported[:], 2, 4, {}, sentinel[:])
	unchanged = true
	for i in 0..<len(sentinel) { if sentinel[i] != u8(0xA0+i) { unchanged = false } }
	expect(state, error.code == .Unsupported_Payload && error.command_index == 0 &&
		error.owner == alicorn.Node_ID(100) && unchanged,
		"the flat CPU reference must reject backdrop effects transactionally")

	fractional := [1]alicorn.Paint_Command{
		alicorn.paint_surface_command(7, {0.5, 0, 4, 4}, {0, 0, 8, 8}, {1, 1, 1, 1}),
	}
	error = paint_reference.paint_reference_render(fractional[:], 2, 4, {}, sentinel[:])
	expect(state, error.code == .Non_Pixel_Aligned, "fractional edges must be explicitly outside the initial reference contract")

	seeded_a: [paint_reference.PAINT_REFERENCE_SCENE_RECTANGLES]alicorn.Paint_Command
	seeded_b: [paint_reference.PAINT_REFERENCE_SCENE_RECTANGLES]alicorn.Paint_Command
	seed_pixels_a: [128*128*4]u8
	seed_pixels_b: [128*128*4]u8
	for seed in 1..=32 {
		count_a := paint_reference.paint_reference_generate_scene(u64(seed), 128, 128, seeded_a[:])
		count_b := paint_reference.paint_reference_generate_scene(u64(seed), 128, 128, seeded_b[:])
		expect(state, count_a == paint_reference.PAINT_REFERENCE_SCENE_RECTANGLES && count_a == count_b,
			"seeded paint scenes must be deterministic and bounded")
		error = paint_reference.paint_reference_render(seeded_a[:count_a], 128, 128, {}, seed_pixels_a[:])
		if error.code != .None {
			expect(state, false, "generated scene must be supported by the CPU reference")
			continue
		}
		error = paint_reference.paint_reference_render(seeded_b[:count_b], 128, 128, {}, seed_pixels_b[:])
		expect(state, error.code == .None && seed_pixels_a == seed_pixels_b, "replaying a generated seed must produce identical RGBA8 output")
	}

	// Gradient oracle: sRGB-encoded interpolation at pixel centers, equal stop
	// alpha, and a field measured from translated bounds rather than the clip.
	gradient_start := alicorn.Color{0.1, 0.3, 0.7, 0.8}
	gradient_end := alicorn.Color{0.9, 0.5, 0.2, 0.8}
	gradient_commands := [2]alicorn.Paint_Command{
		alicorn.paint_surface_command(21, {0, 0, 8, 8}, {0, 0, 8, 8}, gradient_start),
		alicorn.paint_surface_command(22, {0, 0, 8, 8}, {0, 0, 8, 8}, gradient_start),
	}
	gradient_commands[0].semantic_surface_gradient = true
	gradient_commands[1].semantic_surface_gradient = true
	gradient_bindings := [2]paint_reference.Paint_Reference_Gradient{
		{owner=21, start=gradient_start, end=gradient_end, axis=.Horizontal},
		{owner=22, start=gradient_start, end=gradient_end, axis=.Vertical},
	}
	gradient_pixels: [8*8*4]u8
	error = paint_reference.paint_reference_render_gradients(gradient_commands[:1], gradient_bindings[:], 8, 8, {}, gradient_pixels[:])
	expect(state, error.code == .None, "the CPU reference must render a bound two-stop gradient")
	for sample in ([3]int{0, 3, 7}) {
		t := (f32(sample)+0.5)/8
		expected_r := cpu_reference_quantize((gradient_start.r+(gradient_end.r-gradient_start.r)*t)*gradient_start.a)
		expected_g := cpu_reference_quantize((gradient_start.g+(gradient_end.g-gradient_start.g)*t)*gradient_start.a)
		expected_b := cpu_reference_quantize((gradient_start.b+(gradient_end.b-gradient_start.b)*t)*gradient_start.a)
		expected_a := cpu_reference_quantize(gradient_start.a)
		base := sample*4
		expect(state, gradient_pixels[base+0] == expected_r && gradient_pixels[base+1] == expected_g &&
			gradient_pixels[base+2] == expected_b && gradient_pixels[base+3] == expected_a,
			"horizontal gradient samples must use sRGB-encoded channel interpolation and the shared stop alpha")
	}
	error = paint_reference.paint_reference_render_gradients(gradient_commands[1:], gradient_bindings[:], 8, 8, {}, gradient_pixels[:])
	expect(state, error.code == .None, "the CPU reference must render a vertical gradient")
	vertical_base := 7*8*4
	expect(state, gradient_pixels[vertical_base+0] == cpu_reference_quantize(
		(gradient_start.r+(gradient_end.r-gradient_start.r)*((7.5)/8))*gradient_start.a),
		"vertical gradient samples must advance from top to bottom")

	translated_gradient := gradient_commands[0]
	translated_gradient.bounds = {0, 0, 8, 8}
	translated_gradient.translation = {4, 0}
	translated_gradient.clip = {6, 0, 2, 8}
	translated_pixels: [8*8*4]u8
	translated_display := [1]alicorn.Paint_Command{translated_gradient}
	error = paint_reference.paint_reference_render_gradients(translated_display[:], gradient_bindings[:], 8, 8, {}, translated_pixels[:])
	expect(state, error.code == .None, "a clipped, translated gradient must be inside the reference contract")
	clipped_t: f32 = f32(6.5-4)/8
	clipped_base := 6*4
	expect(state, translated_pixels[clipped_base+0] == cpu_reference_quantize(
		(gradient_start.r+(gradient_end.r-gradient_start.r)*clipped_t)*gradient_start.a),
		"clipping must not restart the gradient field at the visible edge")
	expect(state, translated_pixels[5*4+3] == 0,
		"gradient pixels outside the resolved clip must remain clear")

	missing_binding: [1]paint_reference.Paint_Reference_Gradient
	error = paint_reference.paint_reference_render_gradients(gradient_commands[:1], missing_binding[:], 8, 8, {}, gradient_pixels[:])
	expect(state, error.code == .Invalid_Gradient && error.owner == alicorn.Node_ID(21),
		"a gradient command without resolved endpoints must be rejected rather than silently painted solid")
	unequal := gradient_bindings
	unequal[0].end.a = 0.4
	error = paint_reference.paint_reference_render_gradients(gradient_commands[:1], unequal[:], 8, 8, {}, gradient_pixels[:])
	expect(state, error.code == .Invalid_Gradient,
		"the reference must reject unequal stop alpha, matching the documented straight-alpha contract")
}

render_keyed :: proc(rt: ^alicorn.Runtime, keys: []string, values: []int, extra, wrapper: bool) -> map[string]alicorn.Node_ID {
	ids := make(map[string]alicorn.Node_ID)
	alicorn.invalidate_root(rt, "test structural render")
	ui, build := alicorn.begin_frame(rt)
	if !build { return ids }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="root", style=alicorn.layout_style(.Column, -1, -1, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	if extra {
		alicorn.text_ex(&ui, "extra", S_EXTRA)
	}
	if wrapper {
		alicorn.transparent_container_begin(&ui, .Container, S_WRAP, label="wrapper")
	}
	for i := 0; i < len(keys); i += 1 {
		if alicorn.key_scope_begin_ex(&ui, keys[i], S_ROW) {
			id, _ := alicorn.button_ex(&ui, keys[i], S_BUTTON, style=alicorn.layout_style(.Column, -1, 24, 0, -1, 0, -1, 0, 0, 0, .Stretch, false), paint_value=u64(values[i] if i < len(values) else 0))
			ids[keys[i]] = id
			alicorn.key_scope_end(&ui)
		}
	}
	if wrapper {
		alicorn.transparent_container_end(&ui)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return ids
}

render_numeric_keyed :: proc(rt: ^alicorn.Runtime, keys: []u64, values: []int) -> map[u64]alicorn.Node_ID {
	ids := make(map[u64]alicorn.Node_ID)
	alicorn.invalidate_root(rt, "test numeric keyed render")
	ui, build := alicorn.begin_frame(rt)
	if !build { return ids }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="numeric-root")
	for key, i in keys {
		if alicorn.key_scope_u64(&ui, key, S_ROW) {
			id, _ := alicorn.button_ex(&ui, fmt.tprintf("n%d", key), S_BUTTON, style=alicorn.layout_style(.Column, -1, 24, 0, -1, 0, -1, 0, 0, 0, .Stretch, false), paint_value=u64(values[i] if i < len(values) else 0))
			ids[key] = id
			alicorn.key_scope_end(&ui)
		}
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return ids
}

render_region :: proc(rt: ^alicorn.Runtime, revision: u64, body_counter: ^int) {
	alicorn.invalidate_root(rt, "test region render")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="root")
	id, reused := alicorn.region_begin(&ui, "static", revision, S_REGION)
	if id != 0 && !reused {
		start := len(rt.pending)
		body_counter^ += 1
		alicorn.text_ex(&ui, "cached body", alicorn.site("tests/render.odin", 41, 1, "cached_body"))
		alicorn.region_end(&ui, id, false, start)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
}

render_stress_region :: proc(rt: ^alicorn.Runtime, revision: u64, include_region: bool, body_counter: ^int) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test retained subtree stress")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="stress-root")
	sibling, _ := alicorn.button_ex(&ui, "fallback", S_REGION_STRESS_SIBLING, style=alicorn.layout_style(.Column, 160, 24, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	if include_region && alicorn.key_scope_begin_ex(&ui, "retained", S_REGION_STRESS_SCOPE) {
		id, reused := alicorn.region_begin(&ui, "body", revision, S_REGION_STRESS)
		if id != 0 && !reused {
			body_counter^ += 1
			start := len(rt.pending)
			if alicorn.key_scope_u64(&ui, 0, S_REGION_STRESS_NODE) {
				alicorn.button_ex(&ui, "focused descendant", S_REGION_STRESS_NODE, style=alicorn.layout_style(.Column, 180, 24, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
				alicorn.key_scope_end(&ui)
			}
			for i := 1; i < 256; i += 1 {
				if alicorn.key_scope_u64(&ui, u64(i), S_REGION_STRESS_NODE) {
					alicorn.text_ex(&ui, "retained descendant", S_REGION_STRESS_NODE)
					alicorn.key_scope_end(&ui)
				}
			}
			alicorn.region_end(&ui, id, false, start)
		}
		alicorn.key_scope_end(&ui)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return sibling
}

render_region_collection :: proc(rt: ^alicorn.Runtime, order: []u64, enabled: []bool, revisions: []u64, nested: bool, body_counter: ^int) -> map[u64]alicorn.Node_ID {
	roots := make(map[u64]alicorn.Node_ID)
	alicorn.invalidate_root(rt, "test region collection")
	ui, build := alicorn.begin_frame(rt)
	if !build { return roots }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="region-collection")
	for key in order {
		if key >= u64(len(enabled)) || !enabled[key] { continue }
		if !alicorn.key_scope_u64(&ui, key, S_REGION_STRESS_SCOPE) { continue }
		id, reused := alicorn.region_begin(&ui, "item", revisions[key], S_REGION_STRESS)
		roots[key] = id
		if id != 0 && !reused {
			body_counter^ += 1
			start := len(rt.pending)
			if alicorn.key_scope_u64(&ui, 0, S_REGION_STRESS_NODE) {
				alicorn.button_ex(&ui, "region-state", S_REGION_STRESS_NODE, style=alicorn.layout_style(.Column, 120, 24, 0, -1, 0, -1, 0, 0, 0, .Stretch, false), paint_value=key)
				alicorn.key_scope_end(&ui)
			}
			if nested && key == 0 {
				nested_id, nested_reused := alicorn.region_begin(&ui, "nested", revisions[key], S_REGION_STRESS_NESTED)
				if nested_id != 0 && !nested_reused {
					nested_start := len(rt.pending)
					alicorn.text_ex(&ui, "nested-state", S_REGION_STRESS_NODE)
					alicorn.region_end(&ui, nested_id, false, nested_start)
				}
			}
			alicorn.region_end(&ui, id, false, start)
		}
		alicorn.key_scope_end(&ui)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return roots
}

virtual_row :: proc(ui: ^alicorn.UI, index: int) {
	alicorn.text_ex(ui, fmt.tprintf("row %d", index), S_VROW)
}

virtual_geometry_row :: proc(ui: ^alicorn.UI, index: int) {
	style := alicorn.layout_style(.Column, -1, 20, 0, -1, 0, -1, 0, 0, 0, .Stretch, true)
	_, _ = alicorn.button_ex(ui, fmt.tprintf("row-%d", index), S_VROW, style=style)
}

virtual_item_key :: proc(index: int) -> string {
	return fmt.tprintf("item-%d", index)
}

virtual_data_key :: proc(index: int) -> string {
	return virtual_keys[index]
}

virtual_data_row :: proc(ui: ^alicorn.UI, index: int) {
	alicorn.text_ex(ui, virtual_keys[index], S_VROW)
}

render_virtual :: proc(rt: ^alicorn.Runtime, scroll: f32) {
	alicorn.invalidate_root(rt, "test virtual scroll")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="root")
	alicorn.virtual_list_ex(&ui, 1_000_000, scroll, 200, 20, S_VLIST, virtual_item_key, virtual_row)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
}

render_virtual_geometry :: proc(rt: ^alicorn.Runtime, scroll: f32) -> map[string]alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test virtual geometry")
	ui, build := alicorn.begin_frame(rt)
	ids := make(map[string]alicorn.Node_ID)
	if !build { return ids }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="virtual-geometry-root")
	alicorn.virtual_list_ex(&ui, 100, scroll, 200, 20, S_VLIST, virtual_item_key, virtual_geometry_row)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok && node.kind == .Button && node.identity_key != "" {
			ids[node.identity_key] = id
		}
	}
	return ids
}

render_virtual_data :: proc(rt: ^alicorn.Runtime, keys: []string, scroll: f32) -> map[string]alicorn.Node_ID {
	virtual_keys = keys
	defer virtual_keys = nil
	alicorn.invalidate_root(rt, "test logical virtual data")
	ui, build := alicorn.begin_frame(rt)
	ids := make(map[string]alicorn.Node_ID)
	if !build { return ids }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="virtual-data-root")
	alicorn.virtual_list_ex(&ui, len(keys), scroll, 200, 20, S_VLIST, virtual_data_key, virtual_data_row)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok && node.kind == .Text && node.identity_key != "" {
			ids[node.identity_key] = id
		}
	}
	return ids
}

render_single_button :: proc(rt: ^alicorn.Runtime) -> (id: alicorn.Node_ID, clicked: bool) {
	alicorn.invalidate_root(rt, "test button frame")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="button-root")
	id, clicked = alicorn.button_ex(&ui, "button", S_BUTTON, style=alicorn.layout_style(.Column, 100, 24, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

render_foundation_controls :: proc(
	rt: ^alicorn.Runtime,
	checked: bool,
	value: f32,
	checkbox_disabled := false,
	slider_disabled := false,
	step: f32 = 0.25,
) -> (checkbox_id, slider_id: alicorn.Node_ID, checkbox_change: alicorn.Control_Change_Bool, slider_change: alicorn.Control_Change_F32) {
	alicorn.invalidate_root(rt, "test controlled widgets")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="controlled-widgets")
	checkbox_change = alicorn.checkbox(&ui, "Enable option", checked, key=alicorn.key_string("enabled"), style=alicorn.layout_style(width=240, height=32), disabled=checkbox_disabled)
	slider_change = alicorn.slider_f32(&ui, "Amount", value, 0, 1, step, key=alicorn.key_string("amount"), style=alicorn.layout_style(width=240, height=48), disabled=slider_disabled)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok {
			if node.kind == .Checkbox { checkbox_id = id }
			if node.kind == .Slider { slider_id = id }
		}
	}
	return
}

render_button_content :: proc(rt: ^alicorn.Runtime, content_style := alicorn.DEFAULT_BUTTON_CONTENT_STYLE) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test button content layout")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="button-content-root")
	id, _ := alicorn.button_ex(
		&ui,
		"Action",
		S_BUTTON,
		style=alicorn.layout_style(.Column, 120, 32, 0, -1, 0, -1, 0, 0, 0, .Stretch, false),
		content_style=content_style,
	)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

render_fixed_label_button :: proc(rt: ^alicorn.Runtime) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "fixed single-line button test")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin(&ui, .Root, label="fixed-button-root")
	id, _ := alicorn.button_ex(
		&ui,
		"← Overview",
		S_BUTTON,
		key="overview",
		style=alicorn.layout_style(.Column, width=104, height=24),
		content_style=alicorn.button_content_style(horizontal=.Start, vertical=.Center, padding_x=8, padding_y=0),
	)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

Button_Label_Geometry :: struct {
	text_value: string,
	bounds: alicorn.Rect,
	clip: alicorn.Rect,
	run_width: f32,
	run_height: f32,
	run_generation: u64,
	line_count: int,
}

capture_button_label_geometry :: proc(rt: ^alicorn.Runtime, id: alicorn.Node_ID) -> (geometry: Button_Label_Geometry, valid: bool) {
	node, ok := rt.nodes[id]
	if !ok || !node.text_run_valid { return {}, false }
	geometry.text_value, _ = strings.clone(node.text_run.value)
	geometry.run_width = node.text_run.width
	geometry.run_height = node.text_run.height
	geometry.run_generation = node.text_run_generation
	geometry.line_count = len(node.text_run.lines)
	for command in node.paint {
		if alicorn.paint_command_is_text(command) {
			geometry.bounds = command.bounds
			geometry.clip = command.clip
			return geometry, true
		}
	}
	delete(geometry.text_value)
	return {}, false
}

button_label_geometry_matches :: proc(rt: ^alicorn.Runtime, id: alicorn.Node_ID, expected: Button_Label_Geometry) -> bool {
	node, ok := rt.nodes[id]
	if !ok || !node.text_run_valid || node.text_run_generation != expected.run_generation { return false }
	if node.text_run.value != expected.text_value || node.text_run.width != expected.run_width ||
		node.text_run.height != expected.run_height || len(node.text_run.lines) != expected.line_count {
		return false
	}
	for command in node.paint {
		if alicorn.paint_command_is_text(command) {
			return command.bounds.x == expected.bounds.x && command.bounds.y == expected.bounds.y &&
				command.bounds.w == expected.bounds.w && command.bounds.h == expected.bounds.h &&
				command.clip.x == expected.clip.x && command.clip.y == expected.clip.y &&
				command.clip.w == expected.clip.w && command.clip.h == expected.clip.h
		}
	}
	return false
}

expect_button_label_geometry_stable :: proc(state: ^Test_State, rt: ^alicorn.Runtime, id: alicorn.Node_ID, expected: Button_Label_Geometry, name: string) {
	matches := button_label_geometry_matches(rt, id, expected)
	expect(state, matches, fmt.tprintf("button label geometry and text product remain stable during %s", name))
}

virtual_focus_row :: proc(ui: ^alicorn.UI, index: int) {
	_, _ = alicorn.button_ex(
		ui,
		fmt.tprintf("row %d", index),
		S_VROW,
		style=alicorn.layout_style(.Column, -1, 20, 0, -1, 0, -1, 0, 0, 0, .Stretch, false),
	)
}

render_virtual_focus :: proc(rt: ^alicorn.Runtime, scroll: f32) -> (open_id, row_zero_id: alicorn.Node_ID) {
	alicorn.invalidate_root(rt, "test virtual focus retirement")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="virtual-focus-root")
	open_id, _ = alicorn.button_ex(
		&ui,
		"Open Trace",
		S_BUTTON,
		style=alicorn.layout_style(.Column, 128, 30, 0, -1, 0, -1, 0, 0, 0, .Stretch, false),
	)
	_, _ = alicorn.virtual_list_ex(&ui, 100, scroll, 60, 20, S_VLIST, virtual_item_key, virtual_focus_row)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok && node.kind == .Button && node.label == "row 0" {
			row_zero_id = id
			break
		}
	}
	return
}

render_text_field :: proc(rt: ^alicorn.Runtime, value: string) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test text field frame")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="text-field-root")
	id := alicorn.text_field_ex(&ui, value, alicorn.site("tests/edit.odin", 2, 1, "query"))
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

render_generic_text_input_target :: proc(rt: ^alicorn.Runtime, include_target: bool) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test generic text-input target frame")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, alicorn.site("tests/text_input_target.odin", 1, 1, "root"))
	id := alicorn.container_begin_ex(
		&ui,
		.Scroll_Region,
		alicorn.site("tests/text_input_target.odin", 2, 1, "editor_viewport"),
		label="editor viewport",
		key="editor-viewport",
		explicit_key=true,
		style=alicorn.layout_style(width=320, height=120),
	)
	if include_target { _ = alicorn.text_input_target(&ui, id) }
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

render_weighted_text :: proc(rt: ^alicorn.Runtime, weight: f32) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test retained font weight")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="weighted-text-root")
	id := alicorn.text(&ui, "Alicorn typography", text_style=alicorn.Text_Style{font_weight=weight})
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

render_interactive_text :: proc(
	rt: ^alicorn.Runtime,
	value: string,
	anchor, focus: alicorn.Text_Position,
	show_caret: bool,
) -> (id: alicorn.Node_ID, accepted: bool) {
	alicorn.invalidate_root(rt, "test retained text interaction")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="text-interaction-root")
	id = alicorn.text_ex(
		&ui,
		value,
		S_EXTRA,
		style=alicorn.layout_style(width=300, height=40),
	)
	accepted = alicorn.text_interaction(&ui, id, anchor, focus, show_caret)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

render_spanned_text :: proc(
	rt: ^alicorn.Runtime,
	spans: []alicorn.Text_Paint_Span,
	value := "Aébc",
	width: f32 = 32,
	overflow := alicorn.Text_Overflow.Clip,
) -> (id: alicorn.Node_ID, accepted: bool) {
	alicorn.invalidate_root(rt, "test text paint spans")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="text-paint-spans-root")
	id = alicorn.text_ex(&ui, value, S_EXTRA, style=alicorn.layout_style(width=width, height=42), text_style=alicorn.Text_Style{overflow=overflow})
	accepted = alicorn.text_paint_spans(&ui, id, spans)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

render_visual_row_background_test :: proc(
	rt: ^alicorn.Runtime,
	position: alicorn.Text_Position,
) -> (row_id, gutter_id, text_id: alicorn.Node_ID, accepted: bool) {
	alicorn.invalidate_root(rt, "test full-width wrapped visual-row background")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="visual-row-root", style=alicorn.layout_style(.Column, grow=1, clip=true))
	row_id = alicorn.container_begin(
		&ui,
		.Container,
		label="visual-row",
		key=alicorn.key_string("visual-row"),
		style=alicorn.layout_style(.Row, width=320, height=100, align=.Start, clip=true),
		color=alicorn.Color{0.04, 0.05, 0.07, 1},
	)
	gutter_id = alicorn.container_begin(
		&ui,
		.Virtual_List,
		label="visual-row-gutter",
		key=alicorn.key_string("visual-row-gutter"),
		style=alicorn.layout_style(.Column, width=42, height=100, clip=true),
		color=alicorn.Color{0.08, 0.09, 0.12, 1},
	)
	_ = alicorn.text(&ui, "17", key=alicorn.key_string("visual-row-number"), font=.Monospace)
	alicorn.container_end(&ui)
	alicorn.container_begin(
		&ui,
		.Virtual_List,
		label="visual-row-source-lane",
		key=alicorn.key_string("visual-row-source-lane"),
		style=alicorn.layout_style(.Column, width=278, height=100, clip=true),
	)
	text_id = alicorn.text_ex(
		&ui,
		"A wrapped editor line has several visual rows, and the caret should light the complete row rather than just its shaped words.",
		S_EXTRA,
		key="visual-row-text",
		explicit_key=true,
		style=alicorn.layout_style(width=278, height=100),
		font=.Monospace,
		text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_REGULAR, overflow=.Wrap},
	)
	accepted = alicorn.visual_row_background(
		&ui,
		row_id,
		text_id,
		position,
		alicorn.Color{0.12, 0.16, 0.22, 1},
	)
	_ = alicorn.visual_row_background(
		&ui,
		gutter_id,
		text_id,
		position,
		alicorn.Color{0.12, 0.16, 0.22, 1},
	)
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

render_spanned_text_region :: proc(rt: ^alicorn.Runtime, spans: []alicorn.Text_Paint_Span, revision: u64) -> (id: alicorn.Node_ID, reused: bool, accepted: bool) {
	alicorn.invalidate_root(rt, "test spanned text region")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="spanned-text-region-root")
	start := len(rt.pending)
	region_id, was_reused := alicorn.region_begin(&ui, "spanned-text", revision, S_REGION)
	reused = was_reused
	if !was_reused {
		id = alicorn.text_ex(&ui, "cached", S_EXTRA, style=alicorn.layout_style(width=160, height=36))
		accepted = alicorn.text_paint_spans(&ui, id, spans)
	}
	alicorn.region_end(&ui, region_id, was_reused, start)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

test_retained_text_paint_spans :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 100})
	defer alicorn.destroy_runtime(&rt)
	expect(state, alicorn.text_engine_load_font(&rt.text_engine, TEST_UI_FONT_DATA), "text paint span test font must load")
	no_spans: []alicorn.Text_Paint_Span
	id, accepted := render_spanned_text(&rt, no_spans)
	node := rt.nodes[id]
	expect(state, accepted && node.text_run_valid, "plain Text must retain its shaped run with no spans")
	if !node.text_run_valid { return }
	baseline_generation := node.text_run_generation
	baseline_width, baseline_height := node.text_run.width, node.text_run.height
	baseline_glyph_count := len(node.text_run.glyphs)
	baseline_paint_commands := len(node.paint)
	probe := alicorn.Text_Position{byte=2, affinity=.Leading}
	baseline_caret := alicorn.text_run_caret_geometry(&node.text_run, probe)
	baseline_hit := alicorn.text_run_hit_test(&node.text_run, baseline_caret.rect.x+node.text_run.size*0.2, baseline_caret.rect.y+baseline_caret.rect.h*0.5)

	red := alicorn.Color{0.9, 0.2, 0.1, 1}
	blue := alicorn.Color{0.1, 0.4, 0.95, 1}
	spans := []alicorn.Text_Paint_Span{
		{start=0, end=5, color=red, color_set=true, background=alicorn.Color{0.12, 0.1, 0.2, 1}, background_set=true},
		{start=2, end=4, color=blue, color_set=true, underline=true, strikethrough=true},
	}
	winning_color := alicorn.text_paint_color_for_cluster(spans, 2, 4, alicorn.Color{1, 1, 1, 1})
	expect(state, winning_color == blue, "overlapping foreground ranges must resolve in input order with the last matching span winning")
	id, accepted = render_spanned_text(&rt, spans)
	node = rt.nodes[id]
	expect(state, accepted && node.text_run_generation == baseline_generation, "span-only updates must retain the same shaped text generation")
	expect(state, node.text_run.width == baseline_width && node.text_run.height == baseline_height && len(node.text_run.glyphs) == baseline_glyph_count, "paint spans must not change text run size or glyph count")
	caret := alicorn.text_run_caret_geometry(&node.text_run, probe)
	hit := alicorn.text_run_hit_test(&node.text_run, baseline_caret.rect.x+node.text_run.size*0.2, baseline_caret.rect.y+baseline_caret.rect.h*0.5)
	expect(state, caret == baseline_caret && hit == baseline_hit, "paint spans must preserve caret and hit-test geometry")
	text_commands, background_commands, underline_commands, strike_commands := 0, 0, 0, 0
	clipped_geometry_seen := false
	text_snapshot: []alicorn.Text_Paint_Span
	for command in node.paint {
		if text_paint, is_text := command.payload.(alicorn.Text_Paint); is_text {
			text_commands += 1
			text_snapshot = text_paint.spans
		}
		if color, is_surface := alicorn.paint_surface_color(command); is_surface {
			if color == spans[0].background { background_commands += 1 }
			if command.bounds.x+command.bounds.w > command.clip.x+command.clip.w { clipped_geometry_seen = true }
			if color == blue && command.bounds.h == 1 {
				line := node.text_run.lines[0]
				if command.bounds.y == node.bounds.y+line.y+line.baseline-node.text_run.size*0.32 { strike_commands += 1 }
				if command.bounds.y == node.bounds.y+line.y+line.baseline+1 { underline_commands += 1 }
			}
			expect(state, command.clip == alicorn.rect_intersection(node.clip, node.bounds), "span backgrounds and decorations must use the clipped text node bounds")
		}
	}
	expect(state, text_commands == 1 && len(text_snapshot) == 2, "display snapshots must retain the ordered span data on the single text command")
	expect(state, background_commands > 0 && underline_commands > 0 && strike_commands > 0, fmt.tprintf("paint spans must emit clipped background, underline, and strike geometry (bg=%d underline=%d strike=%d)", background_commands, underline_commands, strike_commands))
	expect(state, clipped_geometry_seen, "span geometry beyond the constrained text node must remain clipped to its command bounds")

	// Non-color, non-decoration ranges are intentionally a visual no-op.
	disabled_span := []alicorn.Text_Paint_Span{{start=0, end=5}}
	id, _ = render_spanned_text(&rt, disabled_span)
	node = rt.nodes[id]
	decorations := 0
	for command in node.paint { if alicorn.paint_command_is_surface(command) { decorations += 1 } }
	expect(state, decorations == 0 && len(node.paint) == baseline_paint_commands && node.text_run_generation == baseline_generation, "unset span attributes must behave like no spans without reshaping or extra paint commands")

	bidi_value := "ab שלום cd\nwrapped words"
	bidi_background := alicorn.Color{0.8, 0.15, 0.6, 0.35}
	bidi_spans := []alicorn.Text_Paint_Span{{start=1, end=len(bidi_value)-2, background=bidi_background, background_set=true, underline=true}}
	bidi_id, bidi_accepted := render_spanned_text(&rt, bidi_spans, bidi_value, 74, .Wrap)
	bidi_node := rt.nodes[bidi_id]
	expect(state, bidi_accepted && len(bidi_node.text_run.lines) > 1, "span geometry fixture must retain wrapped mixed-direction lines")
	expected_rects := alicorn.text_run_selection_rects(
		&bidi_node.text_run,
		alicorn.Text_Position{bidi_spans[0].start, .Leading},
		alicorn.Text_Position{bidi_spans[0].end, .Trailing},
	)
	actual_background_rects := 0
	for command in bidi_node.paint {
		if !test_paint_surface_matches_color(command, bidi_background) { continue }
		actual_background_rects += 1
		matched := false
		for expected in expected_rects {
			translated := expected.rect
			translated.x += bidi_node.bounds.x
			translated.y += bidi_node.bounds.y
			if command.bounds == translated { matched = true; break }
		}
		expect(state, matched, "cached span geometry must match the existing bidi-aware selection rectangle for every line")
	}
	expect(state, actual_background_rects == len(expected_rects), "cached span geometry must emit one background rectangle per intersecting wrapped line")
	delete(expected_rects)

	cluster_values := []string{"office", "élan", "שלום fi\nabc"}
	for cluster_value in cluster_values {
		cluster_span := []alicorn.Text_Paint_Span{{start=1, end=len(cluster_value)-1, background=bidi_background, background_set=true}}
		cluster_id, cluster_accepted := render_spanned_text(&rt, cluster_span, cluster_value, 62, .Wrap)
		cluster_node := rt.nodes[cluster_id]
		cluster_expected := alicorn.text_run_selection_rects(
			&cluster_node.text_run,
			alicorn.Text_Position{cluster_span[0].start, .Leading},
			alicorn.Text_Position{cluster_span[0].end, .Trailing},
		)
		cluster_actual_count := 0
		cluster_geometry_matches := true
		for command in cluster_node.paint {
			if !test_paint_surface_matches_color(command, bidi_background) { continue }
			cluster_actual_count += 1
			matched := false
			for expected in cluster_expected {
				translated := expected.rect
				translated.x += cluster_node.bounds.x
				translated.y += cluster_node.bounds.y
				if command.bounds == translated { matched = true; break }
			}
			cluster_geometry_matches = cluster_geometry_matches && matched
		}
		expect(state, cluster_accepted && cluster_geometry_matches && cluster_actual_count == len(cluster_expected), "cached span geometry must match selection geometry for ligatures, combining marks, and wrapped RTL lines")
		delete(cluster_expected)
	}

	ligature_value, ligature_value_err := strings.clone("ffi")
	if ligature_value_err == nil {
		ligature_run := alicorn.Text_Run{
			value=ligature_value,
			glyphs=make([dynamic]alicorn.Text_Glyph, 0, 1, context.allocator),
			lines=make([dynamic]alicorn.Text_Line, 0, 1, context.allocator),
			width=30, height=20, size=16, allocator=context.allocator,
		}
		append(&ligature_run.glyphs, alicorn.Text_Glyph{cluster_start=0, cluster_end=3, x_advance=30, line_index=0})
		append(&ligature_run.lines, alicorn.Text_Line{glyph_start=0, glyph_end=1, byte_start=0, byte_end=3, width=30, height=20, baseline=14})
		ligature_paint_color := alicorn.Color{0.25, 0.8, 0.5, 0.4}
		ligature_spans := []alicorn.Text_Paint_Span{{start=1, end=2, background=ligature_paint_color, background_set=true}}
		ligature_node := alicorn.Node{
			text_paint_spans=make([dynamic]alicorn.Text_Paint_Span, 0, 1, context.allocator),
			paint=make([dynamic]alicorn.Paint_Command, 0, 2, context.allocator),
			text_run=ligature_run,
			text_run_valid=true,
			bounds=alicorn.Rect{5, 7, 40, 24},
			clip=alicorn.Rect{5, 7, 40, 24},
			color=alicorn.Color{1, 1, 1, 1},
		}
		append(&ligature_node.text_paint_spans, ligature_spans[0])
		ligature_geometry := alicorn.text_paint_geometry_make(&ligature_node.text_run)
		alicorn.append_text_paint_geometry(&ligature_node, &ligature_geometry, ligature_node.clip, true)
		ligature_expected := alicorn.text_run_selection_rects(&ligature_run, alicorn.Text_Position{1, .Leading}, alicorn.Text_Position{2, .Trailing})
		ligature_match := len(ligature_expected) == 1 && len(ligature_node.paint) == 1
		if ligature_match {
			expected := ligature_expected[0].rect
			expected.x += ligature_node.bounds.x
			expected.y += ligature_node.bounds.y
			ligature_match = ligature_node.paint[0].bounds == expected
		}
		expect(state, ligature_match, "single shaped ligature cluster must expand span geometry to its internal grapheme caret positions")
		delete(ligature_expected)
		alicorn.text_paint_geometry_destroy(&ligature_geometry)
		delete(ligature_node.text_paint_spans)
		delete(ligature_node.paint)
		alicorn.text_run_destroy(&ligature_run)
	} else {
		expect(state, false, "synthetic ligature span fixture string must allocate")
	}

	region_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 100})
	defer alicorn.destroy_runtime(&region_rt)
	expect(state, alicorn.text_engine_load_font(&region_rt.text_engine, TEST_UI_FONT_DATA), "text span region test font must load")
	owned_source_spans := make([dynamic]alicorn.Text_Paint_Span, 1)
	owned_source_spans[0] = alicorn.Text_Paint_Span{start=0, end=6, color=red, color_set=true}
	region_text_id, reused, region_accepted := render_spanned_text_region(&region_rt, owned_source_spans[:], 1)
	expect(state, region_accepted && !reused, "first region description must accept a text span list")
	delete(owned_source_spans)
	region_node := region_rt.nodes[region_text_id]
	expect(state, len(region_node.text_paint_spans) == 1 && region_node.text_paint_spans[0].color == red, "reconcile must own span data after the caller frees its input slice")
	_, reused, _ = render_spanned_text_region(&region_rt, no_spans, 1)
	region_node = region_rt.nodes[region_text_id]
	expect(state, reused && len(region_node.text_paint_spans) == 1 && region_node.text_paint_spans[0].color == red, "region reuse must retain runtime-owned spans without reading the expired description slice")

	dense_stats := alicorn.Runtime_Allocation_Stats{}
	dense_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 100}, alicorn.Runtime_Config{
		persistent_allocator=context.allocator,
		scratch_backing_allocator=context.allocator,
		allocation_stats=&dense_stats,
	})
	defer alicorn.destroy_runtime(&dense_rt)
	expect(state, alicorn.text_engine_load_font(&dense_rt.text_engine, TEST_UI_FONT_DATA), "dense text paint geometry test font must load")
	dense_bytes := make([]u8, 16*1024)
	for i in 0..<len(dense_bytes) { dense_bytes[i] = 'a' }
	dense_value := string(dense_bytes)
	dense_id, _ := render_spanned_text(&dense_rt, no_spans, dense_value, 300, .Clip)
	dense_generation := dense_rt.nodes[dense_id].text_run_generation
	dense_spans := make([dynamic]alicorn.Text_Paint_Span, 0, 1024)
	for i in 0..<1024 {
		start := i*16
		append(&dense_spans, alicorn.Text_Paint_Span{start=start, end=start+8, underline=true})
	}
	allocations_before := dense_stats.scratch_alloc_calls
	dense_id, _ = render_spanned_text(&dense_rt, dense_spans[:], dense_value, 300, .Clip)
	dense_node := dense_rt.nodes[dense_id]
	geometry_scratch_bytes := dense_stats.scratch_requested_bytes_epoch
	geometry_scratch_allocations := dense_stats.scratch_alloc_calls-allocations_before
	expect(state, dense_node.text_run_generation == dense_generation, "dense inline decorations must reuse the retained 16 KiB shaped run")
	expect(state, geometry_scratch_bytes < 8*1024*1024, fmt.tprintf("dense spans must use scratch bounded by the run and span list (requested %d bytes)", geometry_scratch_bytes))
	expect(state, geometry_scratch_allocations < 100, fmt.tprintf("dense span painting must not allocate caret arrays per span (made %d scratch allocations)", geometry_scratch_allocations))
	delete(dense_bytes)
	delete(dense_spans)
}

test_full_width_wrapped_visual_row_background :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	expect(state, alicorn.text_engine_load_font_role(&rt.text_engine, .Monospace, TEST_MONO_FONT_DATA), "visual-row test monospace font must load")
	row_id, gutter_id, text_id, accepted := render_visual_row_background_test(
		&rt,
		alicorn.Text_Position{byte=54, affinity=.Leading},
	)
	if row_id == 0 || gutter_id == 0 || text_id == 0 {
		expect(state, false, "visual-row fixture must retain row, gutter, and source text")
		return
	}
	text_node := rt.nodes[text_id]
	expect(state, accepted && len(text_node.text_run.lines) >= 2, "caret visual-row background should accept a wrapped text row")
	if !accepted || len(text_node.text_run.lines) < 2 { return }
	line_index := alicorn.text_run_line_for_byte(&text_node.text_run, alicorn.Text_Position{byte=54, affinity=.Leading})
	if line_index <= 0 { expect(state, false, "test caret position should land on a later wrapped visual row"); return }
	line := text_node.text_run.lines[line_index]
	row := rt.nodes[row_id]
	gutter := rt.nodes[gutter_id]
	highlight_color := alicorn.Color{0.12, 0.16, 0.22, 1}
	row_highlight_found, gutter_highlight_found := false, false
	row_highlight_index, gutter_highlight_index, gutter_base_index := -1, -1, -1
	for command, index in row.paint {
		if test_paint_surface_matches_color(command, highlight_color) {
			row_highlight_found = true
			row_highlight_index = index
			expect(state, command.bounds.x == row.bounds.x && command.bounds.w == row.bounds.w, "active editor highlight should span the full visual-row width")
			expect(state, command.bounds.y == text_node.bounds.y+line.y && command.bounds.h == line.height, "active editor highlight should use the wrapped visual-row Y and height")
		}
	}
	for command, index in gutter.paint {
		if alicorn.paint_command_is_surface(command) && command.bounds == gutter.bounds && !test_paint_surface_matches_color(command, highlight_color) { gutter_base_index = index }
		if test_paint_surface_matches_color(command, highlight_color) {
			gutter_highlight_found = true
			gutter_highlight_index = index
			expect(state, command.bounds.x == gutter.bounds.x && command.bounds.w == gutter.bounds.w, "active gutter highlight should fill the gutter lane")
			expect(state, command.bounds.y == text_node.bounds.y+line.y && command.bounds.h == line.height, "active gutter highlight should align with the same wrapped visual row")
		}
	}
	expect(state, row_highlight_found && gutter_highlight_found, "both source lane and gutter should paint an active visual-row background")
	expect(state, gutter_base_index >= 0 && gutter_highlight_index > gutter_base_index, "gutter highlight should paint over its base background")
	text_display_index, row_display_index := -1, -1
	for command, index in rt.display {
		if command.owner == row_id && test_paint_surface_matches_color(command, highlight_color) { row_display_index = index }
		if command.owner == text_id && alicorn.paint_command_is_text(command) { text_display_index = index }
	}
	expect(state, row_display_index >= 0 && text_display_index > row_display_index, "active-row background should compose behind source text")
}

render_natural_interactive_text :: proc(
	rt: ^alicorn.Runtime,
	value: string,
	position: alicorn.Text_Position,
) -> (id: alicorn.Node_ID, accepted: bool) {
	alicorn.invalidate_root(rt, "test natural-width interactive text")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(
		&ui,
		.Root,
		S_ROOT,
		label="natural-width-text-interaction-root",
		style=alicorn.layout_style(align=.Start),
	)
	alicorn.container_begin_ex(
		&ui,
		.Container,
		S_ROW,
		label="natural-width-text-interaction-row",
		style=alicorn.layout_style(.Row, height=40, align=.Start),
	)
	id = alicorn.text_ex(
		&ui,
		value,
		S_EXTRA,
		style=alicorn.layout_style(height=40),
		text_style=alicorn.Text_Style{overflow=.Clip},
	)
	accepted = alicorn.text_interaction(&ui, id, position, position, true)
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

render_two_text_fields :: proc(rt: ^alicorn.Runtime) -> (first, second: alicorn.Node_ID) {
	alicorn.invalidate_root(rt, "test two text fields")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="two-text-fields")
	first = alicorn.text_field_ex(&ui, "first", S_TEXT_A)
	second = alicorn.text_field_ex(&ui, "second", S_TEXT_B)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

render_optional_text_field :: proc(rt: ^alicorn.Runtime, include: bool) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test optional composition field")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="optional-text-field")
	id: alicorn.Node_ID
	if include { id = alicorn.text_field_ex(&ui, "retained", S_TEXT_A) }
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

make_geometry_run :: proc() -> alicorn.Text_Run {
	value, err := strings.clone("abcd")
	if err != nil { return alicorn.Text_Run{} }
	run := alicorn.Text_Run{
		value=value,
		glyphs=make([dynamic]alicorn.Text_Glyph, 0, 4),
		lines=make([dynamic]alicorn.Text_Line, 0, 2),
		width=20,
		height=20,
		size=16,
	}
	append(&run.glyphs,
		alicorn.Text_Glyph{glyph_id=0, cluster_start=0, cluster_end=1, x=0, x_advance=10, line_index=0},
		alicorn.Text_Glyph{glyph_id=0, cluster_start=1, cluster_end=2, x=10, x_advance=10, line_index=0},
		alicorn.Text_Glyph{glyph_id=0, cluster_start=2, cluster_end=3, x=0, y=10, x_advance=10, line_index=1},
		alicorn.Text_Glyph{glyph_id=0, cluster_start=3, cluster_end=4, x=10, y=10, x_advance=10, line_index=1},
	)
	append(&run.lines,
		alicorn.Text_Line{glyph_start=0, glyph_end=2, byte_start=0, byte_end=2, x=0, y=0, width=20, height=10, baseline=8},
		alicorn.Text_Line{glyph_start=2, glyph_end=4, byte_start=2, byte_end=4, x=0, y=10, width=20, height=10, baseline=8},
	)
	return run
}

render_focus_ancestor :: proc(rt: ^alicorn.Runtime, include_child: bool) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test focus ancestor")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="focus-root")
	parent := alicorn.container_begin_ex(&ui, .Container, S_WRAP, label="focus-parent", focusable=true, style=alicorn.layout_style(.Column, 120, 60, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	if include_child {
		child, _ := alicorn.button_ex(&ui, "child", S_BUTTON, style=alicorn.layout_style(.Column, 100, 24, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
		parent = child
	}
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return parent
}

render_clipped :: proc(rt: ^alicorn.Runtime) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test clipping")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="clip-root")
	alicorn.container_begin_ex(&ui, .Container, S_WRAP, label="clip-parent", style=alicorn.layout_style(.Column, 50, 50, 0, -1, 0, -1, 0, 0, 0, .Stretch, true))
	child, _ := alicorn.button_ex(&ui, "oversized", S_BUTTON, style=alicorn.layout_style(.Column, 100, 100, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return child
}

ergonomic_row :: proc(ui: ^alicorn.UI, label: string) -> alicorn.Node_ID {
	id, _ := alicorn.button_ex(ui, label, key=label, explicit_key=true, style=alicorn.layout_style(.Column, 100, 24, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	return id
}

render_ergonomic :: proc(rt: ^alicorn.Runtime, keys: []string) -> map[string]alicorn.Node_ID {
	ids := make(map[string]alicorn.Node_ID)
	alicorn.invalidate_root(rt, "test ergonomic API")
	ui, build := alicorn.begin_frame(rt)
	if !build { return ids }
	alicorn.container_begin(&ui, .Root, label="ergonomic-root")
	for key in keys {
		if alicorn.component_begin(&ui, alicorn.key_string(key)) {
			ids[key] = ergonomic_row(&ui, key)
			alicorn.component_end(&ui)
		}
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return ids
}

emit_canonical_key :: proc(ui: ^alicorn.UI, key: alicorn.UI_Key) -> alicorn.Node_ID {
	return alicorn.text(ui, "same structural site", key=key)
}

render_key_variants :: proc(rt: ^alicorn.Runtime, keys: []alicorn.UI_Key) -> []alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test typed key variants")
	ui, build := alicorn.begin_frame(rt)
	ids := make([]alicorn.Node_ID, len(keys))
	if !build { return ids }
	alicorn.container_begin(&ui, .Root, label="typed-key-root")
	for key, i in keys { ids[i] = emit_canonical_key(&ui, key) }
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return ids
}

render_canonical_button :: proc(rt: ^alicorn.Runtime, state := alicorn.Button_State{}) -> (id: alicorn.Node_ID, clicked: bool) {
	alicorn.invalidate_root(rt, "test canonical button")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="canonical-button-root")
	clicked = alicorn.button(&ui, "canonical", state=state)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	for candidate in rt.order {
		if node, ok := rt.nodes[candidate]; ok && node.kind == .Button { id = candidate; break }
	}
	return
}

render_keyboard_focus_order :: proc(rt: ^alicorn.Runtime) -> map[string]alicorn.Node_ID {
	ids := make(map[string]alicorn.Node_ID)
	alicorn.invalidate_root(rt, "test keyboard focus order")
	ui, build := alicorn.begin_frame(rt)
	if !build { return ids }
	alicorn.container_begin(&ui, .Root, label="keyboard-focus-root")
	ids["filter"] = alicorn.text_field(&ui, "", key=alicorn.key_string("filter"))
	alicorn.button(&ui, "Sort CPU", key=alicorn.key_string("sort-cpu"))
	alicorn.button(&ui, "Disabled", key=alicorn.key_string("disabled"), state=alicorn.Button_State{disabled=true})
	alicorn.button(&ui, "Pause", key=alicorn.key_string("pause"))
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok {
			if node.kind == .Button { ids[node.label] = id }
		}
	}
	return ids
}

render_text_growth_pair :: proc(rt: ^alicorn.Runtime, first, second: string) -> (first_id, second_id: alicorn.Node_ID) {
	alicorn.invalidate_root(rt, "test text intrinsic growth")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	row_style := alicorn.layout_style(.Row, -1, 40, 0, -1, 0, -1, 0, 0, 0, .Stretch, false)
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, style=row_style)
	first_id = alicorn.text_ex(&ui, first, S_TEXT_A)
	second_id = alicorn.text_ex(&ui, second, S_TEXT_B)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

test_identity_and_ambiguity :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 500})
	keys := []string{"a", "b", "c", "d"}
	values := []int{1, 2, 3, 4}
	ids := render_keyed(&rt, keys, values, false, false)
	for key, id in ids {
		if node, ok := rt.nodes[id]; ok { node.local_counter = len(key) * 10 }
	}
	keys = []string{"d", "b", "a", "c"}
	ids = render_keyed(&rt, keys, values, true, false)
	for key, id in ids {
		expect(state, rt.nodes[id].local_counter == len(key)*10, fmt.tprintf("retained counter moved for %s", key))
	}
	keys = []string{"d", "a", "c"}
	render_keyed(&rt, keys, values, false, true)
	for key, id in render_keyed(&rt, keys, values, false, true) {
		expect(state, rt.nodes[id].local_counter == len(key)*10, fmt.tprintf("transparent wrapper moved state for %s", key))
	}
	// An unkeyed repeated source is a hard diagnostic, not positional magic.
	alicorn.invalidate_root(&rt, "test ambiguity")
	ui, build := alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT)
		alicorn.button_ex(&ui, "one", S_BUTTON)
		alicorn.button_ex(&ui, "two", S_BUTTON)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
	}
	expect(state, rt.hard_error, "unkeyed repeated siblings must be a hard diagnostic")
	expect(state, strings.contains(rt.diagnostic, "first declaration:") && strings.contains(rt.diagnostic, "duplicate declaration:"), "identity diagnostic names both first and duplicate declarations")
	expect(state, strings.contains(rt.diagnostic, "scope-depth=") && strings.contains(rt.diagnostic, "Suggestion:"), "identity diagnostic includes scope context and an actionable suggestion")
	expect(state, strings.contains(rt.diagnostic, "label=\"one\"") && strings.contains(rt.diagnostic, "label=\"two\""), "identity diagnostic distinguishes the first and duplicate widget descriptions")
	alicorn.destroy_runtime(&rt)
	rt = alicorn.new_runtime(alicorn.Rect{0, 0, 100, 100})
	alicorn.invalidate_root(&rt, "duplicate key test")
	ui, build = alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT)
		if alicorn.key_scope_begin_ex(&ui, "same", S_ROW) { alicorn.text_ex(&ui, "one", S_BUTTON); alicorn.key_scope_end(&ui) }
		if alicorn.key_scope_begin_ex(&ui, "same", S_ROW) { alicorn.text_ex(&ui, "two", S_BUTTON); alicorn.key_scope_end(&ui) }
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
	}
	expect(state, rt.hard_error, "duplicate explicit keys must be a hard diagnostic")
	expect(state, strings.contains(rt.diagnostic, "first declaration:") && strings.contains(rt.diagnostic, "duplicate declaration:"), "duplicate scope diagnostic preserves first and duplicate context")
	alicorn.destroy_runtime(&rt)
	rt = alicorn.new_runtime(alicorn.Rect{0, 0, 800, 500})
	numeric_keys := []u64{11, 22, 33, 44}
	numeric_values := []int{1, 2, 3, 4}
	numeric_ids := render_numeric_keyed(&rt, numeric_keys, numeric_values)
	for key, id in numeric_ids { rt.nodes[id].local_counter = int(key) }
	numeric_keys = []u64{44, 22, 11, 33}
	numeric_ids = render_numeric_keyed(&rt, numeric_keys, numeric_values)
	for key, id in numeric_ids {
		expect(state, rt.nodes[id].local_counter == int(key), fmt.tprintf("typed key retained counter moved for %d", key))
		expect(state, rt.nodes[id].identity_key_numeric && rt.nodes[id].identity_key_u64 == key, fmt.tprintf("typed key retained inspector identity for %d", key))
	}
	alicorn.destroy_runtime(&rt)
	rt = alicorn.new_runtime(alicorn.Rect{0, 0, 100, 100})
	alicorn.invalidate_root(&rt, "duplicate numeric key test")
	ui, build = alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT)
		if alicorn.key_scope_u64(&ui, 7, S_ROW) { alicorn.text_ex(&ui, "one", S_BUTTON); alicorn.key_scope_end(&ui) }
		if alicorn.key_scope_u64(&ui, 7, S_ROW) { alicorn.text_ex(&ui, "two", S_BUTTON); alicorn.key_scope_end(&ui) }
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
	}
	expect(state, rt.hard_error, "duplicate numeric keys must be a hard diagnostic")
	alicorn.destroy_runtime(&rt)
}

test_checkbox_and_slider_controls :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 160})
	checkbox_id, slider_id, check_change, slider_change := render_foundation_controls(&rt, false, 0.5)
	expect(state, checkbox_id != 0 && slider_id != 0, "checkbox and slider emit retained controls")
	if checkbox_id != 0 && slider_id != 0 {
		checkbox_node := rt.nodes[checkbox_id]
		slider_node := rt.nodes[slider_id]
		expect(state, checkbox_node.focusable && slider_node.focusable, "enabled controls participate in keyboard focus")
		expect(state, len(checkbox_node.paint) >= 3, "checkbox paints a distinct indicator and label")
		expect(state, len(slider_node.paint) >= 4, "slider paints label, track, fill and thumb")
		expect(state, !check_change.changed && !slider_change.changed, "initial controlled values are unchanged")

		expect(state, alicorn.focus(&rt, checkbox_id), "checkbox accepts focus")
		expect(state, !alicorn.activate_focused(&rt, .Enter), "Enter does not toggle a focused checkbox")
		_, _, check_change, _ = render_foundation_controls(&rt, false, 0.5)
		expect(state, !check_change.changed && !check_change.value, "checkbox remains unchanged after Enter")
		expect(state, alicorn.activate_focused(&rt, .Space), "focused checkbox accepts Space activation")
		_, _, check_change, _ = render_foundation_controls(&rt, false, 0.5)
		expect(state, check_change.changed && check_change.value, "checkbox returns one app-authoritative checked change")
		expect(state, rt.nodes[checkbox_id].paint_value&1 != 0, "checkbox description reflects the returned checked state immediately")
		_, _, check_change, _ = render_foundation_controls(&rt, check_change.value, 0.5)
		expect(state, !check_change.changed && check_change.value, "checkbox activation is consumed exactly once")
		checkbox_node = rt.nodes[checkbox_id]
		_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=checkbox_node.bounds.x+8, y=checkbox_node.bounds.y+8, button=1})
		_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=checkbox_node.bounds.x+8, y=checkbox_node.bounds.y+8, button=1})
		_, _, check_change, _ = render_foundation_controls(&rt, true, 0.5)
		expect(state, check_change.changed && !check_change.value, "checkbox pointer click returns the updated controlled value")

		slider_node = rt.nodes[slider_id]
		start_x := slider_node.bounds.x+8
		end_x := slider_node.bounds.x+slider_node.bounds.w-8
		y := slider_node.bounds.y+slider_node.bounds.h/2
		_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=start_x, y=y, button=1})
		_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=start_x+(end_x-start_x)*0.75, y=y, button=0})
		_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=start_x+(end_x-start_x)*0.75, y=y, button=1})
		_, _, _, slider_change = render_foundation_controls(&rt, check_change.value, 0.5)
		expect(state, slider_change.changed && slider_change.value == 0.75, "slider pointer drag reports the clamped, stepped value")
		expect(state, rt.nodes[slider_id].control_value == 0.75, "slider paint state reflects the returned app value")

		expect(state, alicorn.focus(&rt, slider_id), "slider accepts focus")
		expect(state, alicorn.adjust_focused_slider(&rt, -1), "focused slider consumes a left-arrow adjustment")
		_, _, _, slider_change = render_foundation_controls(&rt, check_change.value, 0.75)
		expect(state, slider_change.changed && slider_change.value == 0.5, "slider keyboard movement follows the configured step")
		_, _, _, slider_change = render_foundation_controls(&rt, check_change.value, 0.5)
		expect(state, !slider_change.changed, "slider does not manufacture changes after pending input is consumed")
		_, _, _, _ = render_foundation_controls(&rt, check_change.value, 0.5, step=0)
		expect(state, alicorn.adjust_focused_slider(&rt, 1), "continuous slider consumes a right-arrow adjustment")
		_, _, _, slider_change = render_foundation_controls(&rt, check_change.value, 0.5, step=0)
		expect(state, slider_change.changed && slider_change.value > 0.5 && slider_change.value < 0.52, "continuous slider keyboard step is one percent of its range")

		_, slider_id, _, _ = render_foundation_controls(&rt, check_change.value, 0.6, step=0.3)
		expect(state, alicorn.focus(&rt, slider_id), "slider with non-divisible range accepts focus")
		expect(state, alicorn.set_focused_slider_bound(&rt, .Maximum), "End is consumed by a focused slider")
		_, _, _, slider_change = render_foundation_controls(&rt, check_change.value, 0.6, step=0.3)
		expect(state, slider_change.changed && slider_change.value == 1, "End reaches the exact maximum even when it is off the step grid")
		expect(state, alicorn.set_focused_slider_bound(&rt, .Minimum), "Home is consumed by a focused slider")
		_, _, _, slider_change = render_foundation_controls(&rt, check_change.value, 1, step=0.3)
		expect(state, slider_change.changed && slider_change.value == 0, "Home reaches the exact minimum")

		_, _, _, slider_change = render_foundation_controls(&rt, check_change.value, 2)
		expect(state, slider_change.changed && slider_change.value == 1, "slider clamps app-provided values to its maximum")
		_, _, _, slider_change = render_foundation_controls(&rt, check_change.value, -1)
		expect(state, slider_change.changed && slider_change.value == 0, "slider clamps app-provided values to its minimum")
	}

	checkbox_id, slider_id, _, _ = render_foundation_controls(&rt, false, 0.5, true, true)
	if checkbox_id != 0 && slider_id != 0 {
		expect(state, !alicorn.focus(&rt, checkbox_id) && !alicorn.focus(&rt, slider_id), "disabled checkbox and slider cannot receive focus")
		expect(state, !alicorn.adjust_focused_slider(&rt, 1), "disabled slider ignores keyboard adjustments")
		checkbox_node := rt.nodes[checkbox_id]
		_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=checkbox_node.bounds.x+4, y=checkbox_node.bounds.y+4, button=1})
		expect(state, rt.activation_node != checkbox_id, "disabled checkbox ignores pointer activation")
	}
	_, _, _, _ = render_foundation_controls(&rt, false, 0.5, true, true)
	ui, should_build := alicorn.begin_frame(&rt)
	_ = ui
	expect(state, !should_build, "controlled widgets do not schedule background work while idle")
	alicorn.destroy_runtime(&rt)
}

test_region_diagnostics :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 100})
	alicorn.invalidate_region(&rt, "missing", 1)
	expect(state, rt.hard_error && strings.contains(rt.diagnostic, "could not find a live region"), "unknown region invalidation is a hard actionable diagnostic")
	expect(state, strings.contains(rt.diagnostic, "same key used by region_begin"), "unknown region diagnostic explains how to correct the key")
	alicorn.destroy_runtime(&rt)

	rt = alicorn.new_runtime(alicorn.Rect{0, 0, 320, 100})
	body_calls: int = 0
	render_region(&rt, 2, &body_calls)
	region_id: alicorn.Node_ID = 0
	for id, node in rt.nodes { if node.region { region_id = id; break } }
	expect(state, region_id != 0 && rt.nodes[region_id].region_revision == 2, "region retains its current revision")
	alicorn.invalidate_region(&rt, "static", 1)
	expect(state, rt.hard_error && strings.contains(rt.diagnostic, "revision regressed"), "region invalidation rejects a decreasing revision")
	expect(state, !rt.invalidated, "rejected region invalidation does not schedule a misleading rebuild")
	if len(rt.diagnostic) > 0 { expect(state, strings.contains(rt.diagnostic, "retained region:") && strings.contains(rt.diagnostic, "Suggestion:"), "revision diagnostic includes retained source and corrective guidance") }

	alicorn.invalidate_region(&rt, "static", 3)
	expect(state, rt.nodes[region_id].region_revision == 3 && !rt.nodes[region_id].region_cached, "valid region invalidation advances the high-water revision and clears its cache")
	render_region(&rt, 2, &body_calls)
	expect(state, strings.contains(rt.diagnostic, "new description:") && strings.contains(rt.diagnostic, "revision=2"), "stale region description reports both retained and requested revisions")
	expect(state, rt.nodes[region_id].region_revision == 3, "a stale region description cannot lower the retained high-water revision")
	inspection := alicorn.inspect(&rt)
	expect(state, strings.contains(inspection, "region: revision=3"), "inspector exposes region revision and cache state")
	prior_diagnostic := rt.diagnostic
	alicorn.invalidate_region(&rt, "static", 3)
	expect(state, rt.diagnostic == prior_diagnostic && !rt.nodes[region_id].region_cached, "equal region revision is valid and explicitly forces a rebuild")
	render_region(&rt, 3, &body_calls)
	expect(state, rt.nodes[region_id].region_cached && rt.nodes[region_id].region_revision == 3, "valid region rebuild restores its cache at the same high-water revision")
	alicorn.destroy_runtime(&rt)
}

test_typed_key_variants :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	keys := []alicorn.UI_Key{
		alicorn.UI_Unkeyed{},
		alicorn.key_string(""),
		alicorn.key_u64(0),
		alicorn.key_pair(0, 0),
		alicorn.key_string("same"),
		alicorn.key_u64(1),
		alicorn.key_pair(0, 1),
	}
	ids := render_key_variants(&rt, keys)
	for i := 0; i < len(ids); i += 1 {
		expect(state, ids[i] != 0, fmt.tprintf("typed key variant %d must emit a node", i))
		for j := i+1; j < len(ids); j += 1 {
			expect(state, ids[i] != ids[j], fmt.tprintf("typed key variants %d and %d must remain distinct", i, j))
		}
	}
	alicorn.destroy_runtime(&rt)
}

test_property_sequences :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	keys := make([dynamic]string, 0)
	for i := 0; i < 8; i += 1 { append(&keys, fmt.aprintf("k%d", i)) }
	values := make([]int, 8)
	for i := 0; i < len(values); i += 1 { values[i] = i }
	expected := make(map[string]int)
	for key in keys { expected[key] = 100 + len(expected) }
	ids := render_keyed(&rt, keys[:], values, false, false)
	for key, id in ids { rt.nodes[id].local_counter = expected[key] }
	seed: u64 = 0xA11C0DE
	for step := 0; step < 2000; step += 1 {
		seed = seed*6364136223846793005 + 1442695040888963407
		op := int(seed % 5)
		if op == 0 || len(keys) < 2 {
			key := fmt.aprintf("new%d", step)
			at := int(seed % u64(len(keys)+1))
			append(&keys, "")
			for j := len(keys)-1; j > at; j -= 1 { keys[j] = keys[j-1] }
			keys[at] = key
			// New retained nodes begin with a runtime default state. The important
			// invariant is that this default never comes from another logical key.
			expected[key] = 0
		} else if op == 1 && len(keys) > 1 {
			at := int(seed % u64(len(keys)))
			delete_key(&expected, keys[at])
			for j := at; j < len(keys)-1; j += 1 { keys[j] = keys[j+1] }
			pop(&keys)
		} else if op == 2 {
			at := int(seed % u64(len(keys)))
			key := keys[at]
			for j := at; j < len(keys)-1; j += 1 { keys[j] = keys[j+1] }
			pop(&keys)
			to := int((seed >> 8) % u64(len(keys)+1))
			append(&keys, "")
			for j := len(keys)-1; j > to; j -= 1 { keys[j] = keys[j-1] }
			keys[to] = key
		} else if op == 3 {
			for i, j := 0, len(keys)-1; i < j; i, j = i+1, j-1 { keys[i], keys[j] = keys[j], keys[i] }
		} else {
			for i := len(keys)-1; i >= 0; i -= 1 {
				if (seed+u64(i)) % 3 == 0 && len(keys) > 1 {
					delete_key(&expected, keys[i])
					for j := i; j < len(keys)-1; j += 1 { keys[j] = keys[j+1] }
					pop(&keys)
				}
			}
		}
		values = make([]int, len(keys))
		ids = render_keyed(&rt, keys[:], values, step%7 == 0, step%11 == 0)
		for key, id in ids {
			if _, exists := expected[key]; !exists { expected[key] = 2000 + step }
			expect(state, rt.nodes[id].local_counter == expected[key], fmt.tprintf("property state transfer at step %d key %s", step, key))
		}
	}
	expect(state, len(rt.nodes) <= len(keys)+2, "retained nodes should track live keyed structure")
	alicorn.destroy_runtime(&rt)
}

test_regions_and_stages :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	body_calls: int = 0
	rt.invalidated = true
	render_region(&rt, 1, &body_calls)
	render_region(&rt, 1, &body_calls)
	expect(state, body_calls == 1, "unchanged retained region body must be skipped")
	expect(state, rt.stats.regions_skipped >= 1, "inspector counters must record skipped regions")
	render_region(&rt, 2, &body_calls)
	expect(state, body_calls == 2, "changed region revision must reevaluate the region body")
	before_paint := rt.stats.paint_updates
	render_keyed(&rt, []string{"a", "b", "c"}, []int{0, 7, 0}, false, false)
	after_paint := rt.stats.paint_updates
	expect(state, after_paint-before_paint == 3, "first keyed tree creates three paints")
	rt.invalidated = true
	render_keyed(&rt, []string{"a", "b", "c"}, []int{0, 8, 0}, false, false)
	expect(state, rt.stats.paint_updates-after_paint == 1, "one paint input should repaint one keyed node")
	adjacency_before := rt.stats.adjacency_rebuilds
	render_keyed(&rt, []string{"a", "b", "c"}, []int{0, 8, 0}, false, false)
	expect(state, rt.stats.adjacency_rebuilds == adjacency_before, "unchanged structure must reuse retained adjacency")
	report := alicorn.inspect(&rt)
	expect(state, len(report) > 100 && len(alicorn.trace_snapshot(&rt)) > 0, "inspector and bounded trace must expose structural work")
	expect(state, rt.stats.stage_visits[.Description] > 0, "description stage visits must be counted")
	expect(state, rt.stats.stage_visits[.Reconcile] > 0, "reconcile stage visits must be counted")
	expect(state, rt.stats.stage_visits[.Layout] > 0, "layout stage visits must be counted")
	expect(state, rt.stats.stage_visits[.Paint] > 0, "paint stage visits must be counted")
	expect(state, rt.stats.stage_visits[.Composite] > 0, "composite stage visits must be counted")
	alicorn.destroy_runtime(&rt)
}

test_retained_subtree_reuse :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 500})
	body_calls: int = 0
	sibling := render_stress_region(&rt, 1, true, &body_calls)
	expect(state, body_calls == 1, "stress region body executes initially")
	region_nodes := len(rt.nodes)
	child: alicorn.Node_ID = 0
	for id, node in rt.nodes {
		if node.kind == .Button && node.label == "focused descendant" { child = id; break }
	}
	expect(state, child != 0, "stress region retains a focusable descendant")
	if child != 0 {
		rt.nodes[child].local_counter = 4242
		expect(state, alicorn.focus(&rt, child), "stress descendant can own focus")
	}
	before := rt.stats
	render_stress_region(&rt, 1, true, &body_calls)
	expect(state, body_calls == 1, "reused stress region body is not reevaluated")
	expect(state, len(rt.nodes) == region_nodes, "reused stress subtree remains retained")
	expect(state, rt.stats.reconcile_nodes_visited-before.reconcile_nodes_visited <= 3, "subtree reuse does not visit cached descendants")
	expect(state, rt.stats.retained_subtrees_reused-before.retained_subtrees_reused == 1, "reuse marker is observable")
	if child != 0 {
		expect(state, rt.nodes[child].local_counter == 4242, "reused subtree preserves descendant state")
		expect(state, rt.focused == child, "reused subtree preserves focus")
	}
	rt.viewport.w = 900
	before = rt.stats
	render_stress_region(&rt, 1, true, &body_calls)
	expect(state, body_calls == 1, "constraint-only wake does not reevaluate reused description")
	expect(state, rt.stats.reconcile_nodes_visited-before.reconcile_nodes_visited <= 3, "constraint-only wake remains description-local")
	expect(state, rt.stats.layout_nodes_visited-before.layout_nodes_visited > 0, "constraint change can lay out retained descendants")
	before = rt.stats
	new_sibling := render_stress_region(&rt, 1, false, &body_calls)
	expect(state, body_calls == 1, "hidden region does not execute its body")
	expect(state, rt.stats.nodes_retired-before.nodes_retired >= 257, "removing a region retires its full retained subtree")
	expect(state, len(rt.nodes) == 2, "removed region descendants are no longer retained")
	expect(state, new_sibling == sibling && rt.focused == sibling, "focus falls back to surviving sibling deterministically")
	_, child_present := rt.nodes[child]
	expect(state, child == 0 || !child_present, "removed subtree child is unreachable")
	alicorn.destroy_runtime(&rt)
}

test_region_identity_sequences :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 500})
	order := make([dynamic]u64, 0)
	enabled := make([dynamic]bool, 0)
	revisions := make([dynamic]u64, 0)
	for key := 0; key < 6; key += 1 {
		append(&order, u64(key))
		append(&enabled, true)
		append(&revisions, 0)
	}
	nested := true
	body_calls: int = 0
	roots := render_region_collection(&rt, order[:], enabled[:], revisions[:], nested, &body_calls)
	expected := make(map[u64]int)
	for key, id in roots { expected[key] = int(key)+1000; rt.nodes[id].local_counter = expected[key] }
	seed: u64 = 0xA11C0DE
	for step := 0; step < 500; step += 1 {
		seed = seed*6364136223846793005 + 1442695040888963407
		op := int(seed % 6)
		if op == 0 {
			at := int(seed % u64(len(order)))
			to := int((seed >> 8) % u64(len(order)))
			key := order[at]
			for i := at; i < len(order)-1; i += 1 { order[i] = order[i+1] }
			pop(&order)
			append(&order, 0)
			for i := len(order)-1; i > to; i -= 1 { order[i] = order[i-1] }
			order[to] = key
		} else if op == 1 {
			key := u64(seed % u64(len(enabled)))
			enabled[key] = !enabled[key]
			if enabled[key] { expected[key] = 0 } else { delete_key(&expected, key) }
		} else if op == 2 {
			key := u64(seed % u64(len(revisions)))
			revisions[key] += 1
		} else if op == 3 {
			nested = !nested
			revisions[0] += 1
		} else if op == 4 && len(enabled) < 8 {
			key := u64(len(enabled))
			append(&enabled, true)
			append(&revisions, 0)
			append(&order, key)
			expected[key] = 0
		} else {
			key := u64(seed % u64(len(enabled)))
			enabled[key] = true
			if _, exists := expected[key]; !exists { expected[key] = 0 }
		}
		before_body := body_calls
		roots = render_region_collection(&rt, order[:], enabled[:], revisions[:], nested, &body_calls)
		for key, id in roots {
			expect(state, rt.nodes[id].local_counter == expected[key], fmt.tprintf("region state followed key at step %d key %d", step, key))
		}
		expect(state, body_calls >= before_body, "region body count is monotonic")
	}
	for _, id in roots { expect(state, rt.nodes[id].region, "region collection root remains a region") }
	expect(state, len(rt.nodes) < 80, "region collection retains only enabled live structure")
	alicorn.destroy_runtime(&rt)
}

test_focus_and_editing :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	ids := render_keyed(&rt, []string{"a", "b", "c"}, []int{0, 0, 0}, false, false)
	b := rt.nodes[ids["b"]]
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=b.bounds.x+2, y=b.bounds.y+2, button=1})
	render_keyed(&rt, []string{"a", "b", "c"}, []int{0, 0, 0}, false, false)
	expect(state, rt.focused == ids["b"], "pointer focus must target the retained node")
	ids = render_keyed(&rt, []string{"c", "b", "a"}, []int{0, 0, 0}, false, false)
	expect(state, rt.focused == ids["b"], "focus must survive keyed reorder")
	render_keyed(&rt, []string{"a", "c"}, []int{0, 0}, false, false)
	expect(state, rt.focused == ids["a"], "removed focus must fall back to first active focusable")
	alicorn.invalidate_root(&rt, "test text field")
	ui, build := alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT)
		field := alicorn.text_field_ex(&ui, "abc", alicorn.site("tests/edit.odin", 1, 1, "query"))
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
		change := alicorn.process_text_edit(&rt, field, alicorn.Text_Edit{.Backspace, ""})
		expect(state, change.changed && change.text == "ab", "basic retained text editing must produce an explicit app-state change")
	}
	alicorn.destroy_runtime(&rt)
}

test_keyboard_focus_and_activation :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 240})
	ids := render_keyboard_focus_order(&rt)
	expect(state, alicorn.focus_traverse(&rt, .Next) == ids["filter"], "Tab traversal must focus the first focusable node")
	expect(state, alicorn.focus_traverse(&rt, .Next) == ids["Sort CPU"], "Tab traversal must move to the next focusable node")
	expect(state, alicorn.focus_traverse(&rt, .Next) == ids["Pause"], "Tab traversal must skip disabled nodes")
	expect(state, alicorn.focus_traverse(&rt, .Next) == ids["filter"], "Tab traversal must wrap to the first focusable node")
	expect(state, alicorn.focus_traverse(&rt, .Previous) == ids["Pause"], "Shift-Tab traversal must wrap backward")
	expect(state, !alicorn.focus(&rt, ids["Disabled"]), "disabled nodes must not receive keyboard focus")

	rt.focused = 0
	button_id, _ := render_canonical_button(&rt)
	unfocused_color, unfocused_ok := test_first_surface_color(rt.nodes[button_id])
	expect(state, unfocused_ok, "button fill should be a generic surface command")
	expect(state, alicorn.focus(&rt, button_id), "button must accept keyboard focus")
	expect(state, alicorn.activate_focused(&rt, .Enter), "focused button must accept Enter activation")
	_, clicked := render_canonical_button(&rt)
	expect(state, clicked, "focused button activation must reach the public button API")
	_, clicked = render_canonical_button(&rt)
	expect(state, !clicked, "focused button activation must be consumed exactly once")
	expect(state, alicorn.activate_focused(&rt, .Space), "focused button must also accept Space activation")
	_, clicked = render_canonical_button(&rt)
	expect(state, clicked, "Space activation reaches the public button API")
	_, clicked = render_canonical_button(&rt)
	expect(state, !clicked, "Space button activation is consumed exactly once")
	focused_button := rt.nodes[button_id]
	focused_color, focused_ok := test_first_surface_color(focused_button)
	expect(state, focused_ok && focused_color == unfocused_color, "focus must stay independent from the button fill")
	expect(state, len(focused_button.paint) >= 6 && focused_button.paint[1].bounds.h <= 1.5, "focused button must have a separate visible outline")
	alicorn.destroy_runtime(&rt)
}

test_button_states_and_content_layout :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 80})
	expect(state, alicorn.text_engine_load_font(&rt.text_engine, TEST_UI_FONT_DATA), "button content layout test font must load")
	id := render_button_content(&rt)
	node := rt.nodes[id]
	default_measure := rt.measure_states[id]
	default_measure_misses := rt.stats.measure_cache_misses
	expect(state, node.text_run_valid && len(node.paint) == 2, "default button should retain a measured label and background/text commands")
	if node.text_run_valid && len(node.paint) >= 2 {
		label := node.paint[len(node.paint)-1]
		content_width := node.bounds.w - 16
		content_height := node.bounds.h - 8
		expected_x := node.bounds.x + 8 + (content_width-node.text_run.width)/2
		expected_y := node.bounds.y + 4 + (content_height-node.text_run.height)/2
		expect(state, label.bounds.x == expected_x && label.bounds.y == expected_y, "default action button centers its label inside padded content")
		expect(state, label.clip.x >= node.bounds.x+8 && label.clip.x+label.clip.w <= node.bounds.x+node.bounds.w-8, "button label clipping respects horizontal content insets")
	}
	custom := alicorn.button_content_style(horizontal=.Start, vertical=.Center, padding_x=3, padding_y=2)
	custom_id := render_button_content(&rt, custom)
	custom_node := rt.nodes[custom_id]
	if custom_node.text_run_valid && len(custom_node.paint) >= 2 {
		label := custom_node.paint[len(custom_node.paint)-1]
		expected_y := custom_node.bounds.y + 2 + (custom_node.bounds.h-4-custom_node.text_run.height)/2
		expect(state, label.bounds.x == custom_node.bounds.x+3 && label.bounds.y == expected_y, "button content style supports leading alignment and custom insets")
		custom_measure := rt.measure_states[custom_id]
		expect(state, custom_measure.input_revision > default_measure.input_revision &&
			rt.stats.measure_cache_misses > default_measure_misses,
			"button content insets participate in local measurement inputs without changing the layout description hash")
	}
	alicorn.destroy_runtime(&rt)

	state_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 80})
	button_id, _ := render_canonical_button(&state_rt, alicorn.Button_State{selected=true})
	initial_fill, initial_fill_ok := test_first_surface_color(state_rt.nodes[button_id])
	expect(state, initial_fill_ok, "selected button fill should be represented by a surface payload")
	node = state_rt.nodes[button_id]
	alicorn.process_pointer(&state_rt, alicorn.Pointer_Event{kind=.Move, x=node.bounds.x+2, y=node.bounds.y+2, button=0})
	_, _ = render_canonical_button(&state_rt, alicorn.Button_State{selected=true})
	hover_fill, hover_fill_ok := test_first_surface_color(state_rt.nodes[button_id])
	expect(state, hover_fill_ok, "hovered button fill should be represented by a surface payload")
	expect(state, hover_fill != initial_fill, "selected button hover must change its fill")
	node = state_rt.nodes[button_id]
	alicorn.process_pointer(&state_rt, alicorn.Pointer_Event{kind=.Down, x=node.bounds.x+2, y=node.bounds.y+2, button=1})
	_, _ = render_canonical_button(&state_rt, alicorn.Button_State{selected=true})
	pressed_node := state_rt.nodes[button_id]
	pressed_fill, pressed_fill_ok := test_first_surface_color(pressed_node)
	expect(state, pressed_fill_ok, "pressed button fill should be represented by a surface payload")
	expect(state, pressed_fill != hover_fill, "selected button press must remain distinct from selected hover")
	expect(state, len(pressed_node.paint) >= 6 && pressed_node.paint[1].bounds.h <= 1.5, "focused button paints a separate thin outline")
	alicorn.destroy_runtime(&state_rt)
}

test_button_label_geometry_stable_across_states :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 160, 60})
	defer alicorn.destroy_runtime(&rt)
	expect(state, alicorn.text_engine_load_font(&rt.text_engine, TEST_UI_FONT_DATA), "single-line button test font must load")
	id := render_fixed_label_button(&rt)
	node := rt.nodes[id]
	expect(state, node.text_style.overflow == .Ellipsis, "button API defaults labels to single-line ellipsis")
	expect(state, node.text_run_valid && len(node.text_run.lines) == 1, "fixed-height overview label shapes as one line")
	if node.text_run_valid {
		text_command_found := false
		for command in node.paint {
			if alicorn.paint_command_is_text(command) {
				text_command_found = true
				expect(state, command.bounds.y >= command.clip.y && command.bounds.y+node.text_run.height <= command.clip.y+command.clip.h, "single-line label glyphs fit vertically inside their content box")
			}
		}
		expect(state, text_command_found, "fixed-height button retains a visible text draw command")
	}
	baseline, baseline_ok := capture_button_label_geometry(&rt, id)
	expect(state, baseline_ok, "fixed-height button has a retained text paint command")
	if !baseline_ok { return }
	defer delete(baseline.text_value)

	node = rt.nodes[id]
	x, y := node.bounds.x+node.bounds.w/2, node.bounds.y+node.bounds.h/2
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=x, y=y, button=0})
	ui, ready := alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	expect_button_label_geometry_stable(state, &rt, id, baseline, "hover")

	expect(state, alicorn.focus(&rt, id), "fixed-height button accepts focus")
	_ = render_fixed_label_button(&rt)
	expect_button_label_geometry_stable(state, &rt, id, baseline, "focus")

	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=x, y=y, button=1})
	_ = render_fixed_label_button(&rt)
	expect_button_label_geometry_stable(state, &rt, id, baseline, "press")

	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=x, y=y, button=1})
	_ = render_fixed_label_button(&rt)
	expect_button_label_geometry_stable(state, &rt, id, baseline, "release")

	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=150, y=55, button=0})
	ui, ready = alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	expect_button_label_geometry_stable(state, &rt, id, baseline, "return to rest")
}

test_unicode_editing :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	id := render_text_field(&rt, "Aé世😀👨‍👩‍👧")
	change := alicorn.process_text_edit(&rt, id, alicorn.Text_Edit{.Backspace, ""})
	expect(state, change.changed && change.text == "Aé世😀", "backspace must remove one complete family grapheme")
	if len(change.text) > 0 { delete(change.text) }
	render_text_field(&rt, "Aé世😀")
	change = alicorn.process_text_edit(&rt, id, alicorn.Text_Edit{.Backspace, ""})
	expect(state, change.changed && change.text == "Aé世", "backspace must remove one complete emoji grapheme")
	if len(change.text) > 0 { delete(change.text) }
	render_text_field(&rt, "é世😀")
	expect(state, alicorn.set_text_caret(&rt, id, 1), "caret setter must accept a text field")
	change = alicorn.process_text_edit(&rt, id, alicorn.Text_Edit{.Delete, ""})
	expect(state, change.changed && change.text == "世😀", "delete must remove a complete UTF-8 grapheme")
	if len(change.text) > 0 { delete(change.text) }
	render_text_field(&rt, "é世😀")
	expect(state, alicorn.set_text_selection(&rt, id, 5, 1), "selection setter must accept reversed byte offsets")
	expect(state, rt.nodes[id].selection_anchor.byte == 5 && rt.nodes[id].selection_anchor.affinity == .Trailing, "reverse selection must retain its anchor affinity")
	expect(state, rt.nodes[id].selection_focus.byte == 0 && rt.nodes[id].selection_focus.affinity == .Leading, "reverse selection must retain its active-end affinity")
	change = alicorn.process_text_edit(&rt, id, alicorn.Text_Edit{.Backspace, ""})
	expect(state, change.changed && change.text == "😀", "selection deletion must expand to grapheme boundaries")
	if len(change.text) > 0 { delete(change.text) }
	expect(state, rt.nodes[id].caret.byte == 0 && rt.nodes[id].caret.affinity == .Leading, "selection deletion must collapse caret to range start")
	alicorn.destroy_runtime(&rt)
}

test_text_commands :: proc(state: ^Test_State) {
	value := "hello, world 42"
	word_left := alicorn.text_move_word(value, alicorn.Text_Position{len(value), .Trailing}, -1)
	expect(state, word_left.byte == len("hello, world "), "word-left must use Runa boundaries and skip separators")
	word_left = alicorn.text_move_word(value, word_left, -1)
	expect(state, word_left.byte == len("hello, "), "repeated word-left must reach the prior word start")
	word_right := alicorn.text_move_word(value, alicorn.Text_Position{0, .Leading}, 1)
	expect(state, word_right.byte == len("hello, "), "word-right must reach the next word start")
	word_right = alicorn.text_move_word(value, word_right, 1)
	expect(state, word_right.byte == len("hello, world "), "repeated word-right must skip punctuation and whitespace")
	preserved := alicorn.text_move_word("A👨‍👩‍👧", alicorn.Text_Position{2, .Trailing}, 0)
	expect(state, preserved.byte == 1 && preserved.affinity == .Trailing, "word movement must normalize to a grapheme boundary without losing affinity")

	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	runtime_value := "hello, world"
	id := render_text_field(&rt, runtime_value)
	rt.invalidated = false
	expect(state, alicorn.set_text_caret(&rt, id, len(runtime_value)), "caret command target must be editable")
	expect(state, !rt.invalidated, "caret-only changes must not invalidate the application root")
	expect(state, alicorn.process_text_command(&rt, id, .Move_Word_Left).changed == false && rt.nodes[id].caret.byte == len("hello, "), "word-left command must move the retained caret")
	expect(state, alicorn.set_text_caret(&rt, id, len("hello, world")), "caret must move to a word end")
	change := alicorn.process_text_command(&rt, id, .Delete_Word_Backward)
	expect(state, change.changed && change.text == "hello, ", "word-backward deletion must remove one Runa word unit")
	if len(change.text) > 0 { delete(change.text, rt.persistent_allocator) }
	render_text_field(&rt, "hello, ")
	expect(state, alicorn.set_text_caret(&rt, id, len("hello, ")), "caret must remain usable after a mutation")
	change = alicorn.process_text_command(&rt, id, .Delete_Word_Backward)
	expect(state, change.changed && change.text == "", "word-backward deletion must remove the prior word and separators")
	if len(change.text) > 0 { delete(change.text, rt.persistent_allocator) }
	rt.invalidated = false
	expect(state, alicorn.set_text_selection(&rt, id, 0, 0), "selection setter must accept an empty range")
	expect(state, !rt.invalidated, "selection-only changes must not invalidate the application root")
	alicorn.destroy_runtime(&rt)
}

test_text_input_composition :: proc(state: ^Test_State) {
	expect(state, alicorn.utf8_character_index_to_byte_offset("é世😀", 0) == 0, "SDL character index zero maps to byte zero")
	expect(state, alicorn.utf8_character_index_to_byte_offset("é世😀", 1) == 2, "UTF-8 character index maps past a two-byte code point")
	expect(state, alicorn.utf8_character_index_to_byte_offset("é世😀", 2) == 5, "UTF-8 character index maps past a three-byte code point")
	expect(state, alicorn.utf8_character_index_to_byte_offset("é世😀", 3) == 9, "UTF-8 character index maps past a four-byte code point")
	expect(state, alicorn.utf8_character_index_to_byte_offset("é世😀", 99) == 9, "out-of-range SDL character indexes clamp to the string end")

	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	id := render_text_field(&rt, "hello world")
	alicorn.set_text_selection(&rt, id, 11, 6)
	paint_before := rt.stats.paint_updates
	expect(state, alicorn.process_text_editing(&rt, id, "日本", 0, 2), "TEXT_EDITING must be accepted by a focused text field")
	expect(state, rt.nodes[id].text == "hello world", "preedit must not mutate committed application text")
	expect(state, rt.nodes[id].composition.active, "preedit must become retained transient composition state")
	expect(state, rt.nodes[id].composition.replace_anchor.byte == 11 && rt.nodes[id].composition.replace_focus.byte == 6, "composition must retain the original selection direction")
	expect(state, rt.nodes[id].composition.selection_start == 0 && rt.nodes[id].composition.selection_end == 6, "SDL character indexes must convert to composition byte offsets")
	render_text_field(&rt, "hello world")
	expect(state, rt.stats.paint_updates > paint_before, "preedit updates must repaint the focused field")

	expect(state, alicorn.process_text_editing(&rt, id, "にほ", 1, 1), "composition updates must replace the copied preedit")
	expect(state, rt.nodes[id].composition.selection_start == 3 && rt.nodes[id].composition.selection_end == 6, "composition cursor selection must track later UTF-8 updates")
	change := alicorn.process_text_input(&rt, id, "世界")
	expect(state, change.changed && change.text == "hello 世界", "committed TEXT_INPUT must replace the captured selection exactly once")
	expect(state, !rt.nodes[id].composition.active, "committed input must clear transient composition state")
	if len(change.text) > 0 { delete(change.text) }
	render_text_field(&rt, "hello 世界")

	expect(state, alicorn.process_text_editing(&rt, id, "かな", -1, -1), "composition with unset SDL cursor metadata must be accepted")
	expect(state, rt.nodes[id].composition.selection_start == len("かな") && rt.nodes[id].composition.selection_end == len("かな"), "unset SDL cursor metadata must place the preedit cursor at its end")
	expect(state, alicorn.cancel_text_composition(&rt, id, "test explicit composition cancel"), "explicit composition cancellation must clear an active preedit")
	expect(state, !rt.nodes[id].composition.active && rt.nodes[id].text == "hello 世界", "explicit cancellation must not change committed text")
	alicorn.process_text_editing(&rt, id, "かな", 0, 2)
	alicorn.process_text_editing(&rt, id, "", 0, 0)
	expect(state, !rt.nodes[id].composition.active && rt.nodes[id].text == "hello 世界", "empty TEXT_EDITING must cancel without changing committed text")

	first, second := render_two_text_fields(&rt)
	alicorn.process_text_editing(&rt, first, "候", 0, 1)
	expect(state, rt.nodes[first].composition.active, "first field should own its active composition")
	expect(state, alicorn.focus(&rt, second), "focus transfer to another text field must succeed")
	expect(state, !rt.nodes[first].composition.active, "focus loss must cancel the old field composition")

	retained := render_optional_text_field(&rt, true)
	alicorn.process_text_editing(&rt, retained, "消", 0, 1)
	render_optional_text_field(&rt, false)
	expect(state, rt.focused == 0, "retiring a composing field must clear keyboard focus")
	expect(state, len(rt.nodes) == 1, "retiring a composing field must remove its retained node")
	alicorn.destroy_runtime(&rt)
}

test_generic_text_input_target :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	id := render_generic_text_input_target(&rt, true)
	expect(state, alicorn.text_input_target_is_active(&rt, id), "described generic target must be retained as a native text-input owner")
	expect(state, rt.nodes[id].focusable, "generic text-input target must become keyboard focusable")
	target_bounds := rt.nodes[id].bounds
	pointer_x, pointer_y := target_bounds.x+16, target_bounds.y+16
	expect(state, alicorn.hit_test(&rt, pointer_x, pointer_y) == id,
		"a generic text-input owner must participate in pointer hit testing")
	pointer_target := alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=pointer_x, y=pointer_y, button=1})
	expect(state, pointer_target == id && rt.focused == id,
		"pointer-down must focus a generic text-input owner through the normal retained path")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=pointer_x, y=pointer_y, button=1})
	expect(state, alicorn.focus(&rt, id), "generic text-input target must accept keyboard focus")
	area, area_ok := alicorn.text_input_area(&rt, id)
	expect(state, area_ok && area.rect.w > 0 && area.rect.h > 0, "generic text-input target must provide a retained-bounds fallback candidate area")
	expect(state, area.rect.x == rt.nodes[id].bounds.x && area.rect.y == rt.nodes[id].bounds.y, "default candidate area must track the target's retained bounds")

	explicit_area := alicorn.Text_Input_Area{rect=alicorn.Rect{24, 48, 2, 18}, cursor_x=1.5}
	expect(state, alicorn.text_input_target_area_set(&rt, id, explicit_area), "generic target must accept explicit candidate-window geometry")
	area, area_ok = alicorn.text_input_area(&rt, id)
	expect(state, area_ok && area == explicit_area, "native text-input geometry query must return the target's explicit caret anchor")
	expect(state, !alicorn.text_input_target_area_set(&rt, id, alicorn.Text_Input_Area{rect=alicorn.Rect{0, 0, 0, 18}}), "generic target must reject empty candidate-window geometry")
	expect(state, !alicorn.text_input_target_area_set(&rt, id+1, explicit_area), "generic target geometry must reject unknown retained identities")

	_ = render_generic_text_input_target(&rt, false)
	expect(state, !alicorn.text_input_target_is_active(&rt, id), "removing the description marker must release generic text-input ownership")
	expect(state, !rt.nodes[id].text_input_area_set, "removing a generic target must clear its cached candidate geometry")
	expect(state, !alicorn.focus(&rt, id), "a node that no longer owns text input must not remain a focusable target")
	alicorn.destroy_runtime(&rt)
}

test_interaction_paint_invalidation :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	id := render_text_field(&rt, "caret")
	text_commands, surface_commands: i32
	for command in rt.nodes[id].paint {
		if alicorn.paint_command_is_text(command) { text_commands += 1 }
		if alicorn.paint_command_is_surface(command) { surface_commands += 1 }
	}
	expect(state, text_commands == 1 && surface_commands == 5,
		"unfocused text field paints its text, inset surface, and four border edges")
	paint_before_focus := rt.stats.paint_updates
	expect(state, alicorn.focus(&rt, id), "text field must accept focus")
	ui, build := alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT)
		field := alicorn.text_field_ex(&ui, "caret", alicorn.site("tests/edit.odin", 2, 1, "query"))
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
		expect(state, field == id, "focus repaint frame must preserve field identity")
	}
	expect(state, rt.stats.paint_updates > paint_before_focus, "focus change must queue an interaction repaint")
	paint_before_focus = rt.stats.paint_updates
	alicorn.set_text_selection(&rt, id, 5, 1)
	ready: bool
	ui, ready = alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	expect(state, rt.stats.paint_updates > paint_before_focus, "selection change must queue an interaction repaint")
	alicorn.destroy_runtime(&rt)
}

test_invalidation_during_description_survives :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	alicorn.invalidate_root(&rt, "initial application state")
	ui, build := alicorn.begin_frame(&rt)
	expect(state, build, "initial state invalidation should request a description")
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="in-frame-invalidation-root")
		// Model a control callback changing application state during the build.
		alicorn.invalidate_root(&rt, "state changed by control while describing")
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
	}
	expect(state, rt.invalidated, "an invalidation raised during description must survive reconciliation")

	ui, build = alicorn.begin_frame(&rt)
	expect(state, build, "surviving invalidation must request the follow-up description")
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="in-frame-invalidation-root")
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
	}
	expect(state, !rt.invalidated, "consuming the follow-up description should return to idle")
	alicorn.destroy_runtime(&rt)
}

// Two buttons share one 100x100 rectangle. The top button opts into circular
// pointer targeting, so its square corners must fall through to the ordinary
// rectangular button underneath.
render_circular_hit_buttons :: proc(rt: ^alicorn.Runtime) -> (
	circular, rectangular: alicorn.Node_ID,
	activated: bool,
) {
	alicorn.invalidate_root(rt, "circular pointer hit fixture")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="circular-hit-root")
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("circular-hit-stack"),
		style=alicorn.layout_style(.Column, width=100, height=100))
	rectangular, _ = alicorn.button_ex(&ui, "rectangular under", S_BUTTON,
		style=alicorn.layout_style(.Column, width=100, height=100))
	circular, activated = alicorn.button_begin(&ui, "circular target",
		key=alicorn.key_string("circular-hit-target"),
		style=alicorn.layout_style(.Column, width=100, height=100),
		presentation=.Custom,
		pointer_hit_shape=.Circle,
	)
	alicorn.button_end(&ui)
	if circular != 0 {
		_ = alicorn.position_child(&ui, circular, alicorn.positioned(0, 0))
	}
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

test_shape_pointer_and_accessibility_contract :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 240, 160})
	defer alicorn.destroy_runtime(&rt)
	circular, rectangular, _ := render_circular_hit_buttons(&rt)
	expect(state, circular != 0 && rectangular != 0,
		"the circular-hit fixture must describe both buttons")
	if circular == 0 || rectangular == 0 { return }
	node := rt.nodes[circular]
	center_x := node.bounds.x+node.bounds.w*0.5
	center_y := node.bounds.y+node.bounds.h*0.5
	expect(state, alicorn.hit_test(&rt, center_x, center_y) == circular,
		"the center of a circular pointer target must hit the control")
	expect(state, alicorn.hit_test(&rt, center_x+node.bounds.w*0.34, center_y) == circular,
		"an inscribed-circle point away from the center must still hit")
	corner_x, corner_y := node.bounds.x+2, node.bounds.y+2
	expect(state, alicorn.hit_test(&rt, corner_x, corner_y) == rectangular,
		"a square corner outside the circular target must fall through to the ordinary control below")

	pointer_target := alicorn.process_pointer(&rt, alicorn.Pointer_Event{
		kind=.Down, x=corner_x, y=corner_y, button=1,
	})
	expect(state, pointer_target == rectangular && rt.captured_node == rectangular,
		"pointer capture in a circular control's corner must follow the fall-through target")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{
		kind=.Up, x=corner_x, y=corner_y, button=1,
	})

	expect(state, alicorn.focus(&rt, circular),
		"a circular pointer target must remain an ordinary focusable Button")
	expect(state, alicorn.activate_focused(&rt, .Enter),
		"keyboard Enter must activate the circular pointer target")
	_, _, activated := render_circular_hit_buttons(&rt)
	expect(state, activated,
		"keyboard activation must reach the same Button API after a circular-hit description")

	snapshot := alicorn.semantic_snapshot(&rt)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	found := false
	for semantic_node in snapshot.nodes {
		if semantic_node.visual_node != circular { continue }
		found = true
		expect(state, semantic_node.has_bounds &&
			semantic_node.bounds.w == node.bounds.w && semantic_node.bounds.h == node.bounds.h,
			"accessibility bounds must stay the resolved rectangle, not the circular pointer target")
	}
	expect(state, found, "the circular pointer target must retain one accessible semantic node")
}

test_interaction_regressions :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	id, _ := render_single_button(&rt)
	node := rt.nodes[id]
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=node.bounds.x+2, y=node.bounds.y+2, button=0})
	render_single_button(&rt)
	expect(state, rt.nodes[id].hovered, "hover state must survive reconciliation")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=node.bounds.x+2, y=node.bounds.y+2, button=1})
	_, clicked := render_single_button(&rt)
	expect(state, !clicked && rt.nodes[id].pressed, "pointer down must capture and retain pressed state without activating")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=400, y=180, button=0})
	render_single_button(&rt)
	expect(state, rt.nodes[id].pressed, "captured button remains pressed while pointer leaves its bounds")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=400, y=180, button=1})
	_, clicked = render_single_button(&rt)
	expect(state, !clicked && !rt.nodes[id].pressed, "pointer up outside target must cancel activation")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=node.bounds.x+2, y=node.bounds.y+2, button=1})
	render_single_button(&rt)
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=node.bounds.x+2, y=node.bounds.y+2, button=1})
	_, clicked = render_single_button(&rt)
	expect(state, clicked && !rt.nodes[id].pressed, "pointer down/up on target must activate exactly once")
	for _ in 0..<100 {
		_, clicked = render_single_button(&rt)
		expect(state, !clicked, "button activation must be consumed exactly once")
	}

	child := render_focus_ancestor(&rt, true)
	child_node := rt.nodes[child]
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=child_node.bounds.x+2, y=child_node.bounds.y+2, button=1})
	render_focus_ancestor(&rt, true)
	expect(state, rt.focused == child, "child should own focus before removal")
	parent := render_focus_ancestor(&rt, false)
	expect(state, rt.focused == parent, "removed focus must fall back to nearest active focusable ancestor")

	clipped := render_clipped(&rt)
	clipped_node := rt.nodes[clipped]
	expect(state, alicorn.hit_test(&rt, clipped_node.bounds.x+10, clipped_node.bounds.y+10) == clipped, "visible clipped child should hit")
	expect(state, alicorn.hit_test(&rt, clipped_node.bounds.x+75, clipped_node.bounds.y+10) == 0, "clipped child must not hit outside effective clip")
	alicorn.destroy_runtime(&rt)
}

test_disabled_button_semantics :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	id, _ := render_canonical_button(&rt)
	node := rt.nodes[id]
	enabled_color, enabled_color_ok := test_first_surface_color(node)
	expect(state, enabled_color_ok, "enabled button should have a generic surface fill")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=node.bounds.x+2, y=node.bounds.y+2, button=1})
	expect(state, rt.captured_node == id, "enabled button must capture pointer down")
	_, _ = render_canonical_button(&rt, alicorn.Button_State{disabled=true})
	expect(state, rt.captured_node == 0 && !rt.nodes[id].pressed, "disabling a captured button must clear press state")
	disabled_color, disabled_color_ok := test_first_surface_color(rt.nodes[id])
	expect(state, disabled_color_ok && disabled_color != enabled_color, "disabled button must change its paint state")
	expect(state, alicorn.hit_test(&rt, node.bounds.x+2, node.bounds.y+2) == 0, "disabled button must not hit-test")
	expect(state, !alicorn.focus(&rt, id), "disabled button must not receive focus")
	_, clicked := render_canonical_button(&rt, alicorn.Button_State{disabled=true})
	expect(state, !clicked, "disabled button must not activate from keyboard or pointer state")
	alicorn.destroy_runtime(&rt)
}

test_ergonomic_identity :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	first := render_ergonomic(&rt, []string{"a", "b", "c"})
	for key, id in first { rt.nodes[id].local_counter = 700 + len(key) }
	second := render_ergonomic(&rt, []string{"c", "a", "b"})
	for key, id in second {
		expect(state, rt.nodes[id].local_counter == 700+len(key), fmt.tprintf("caller-location component identity moved for %s", key))
	}
	for _, id in second {
		expect(state, len(rt.nodes[id].site.file) > 0 && rt.nodes[id].site.component == "button", "auto widget API must retain caller source site")
	}
	alicorn.destroy_runtime(&rt)
}

test_structure_layout_invalidation :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 200})
	empty_values := []int{}
	first := render_keyed(&rt, []string{"a", "b", "c"}, empty_values, false, false)
	expect(state, rt.nodes[first["a"]].bounds.y == 0 && rt.nodes[first["b"]].bounds.y == 24 && rt.nodes[first["c"]].bounds.y == 48, "initial keyed rows must be laid out in declaration order")

	reordered := render_keyed(&rt, []string{"c", "a", "b"}, empty_values, false, false)
	expect(state, rt.nodes[reordered["c"]].bounds.y == 0 && rt.nodes[reordered["a"]].bounds.y == 24 && rt.nodes[reordered["b"]].bounds.y == 48, "reordering children must recompute retained geometry")
	hit := alicorn.hit_test(&rt, rt.nodes[reordered["c"]].bounds.x+4, rt.nodes[reordered["c"]].bounds.y+12)
	expect(state, hit == reordered["c"], "hit testing must follow reordered child geometry")

	removed := render_keyed(&rt, []string{"c", "b"}, empty_values, false, false)
	expect(state, rt.nodes[removed["c"]].bounds.y == 0 && rt.nodes[removed["b"]].bounds.y == 24, "removing a child must close the retained layout gap")
	expect(state, alicorn.hit_test(&rt, rt.nodes[removed["b"]].bounds.x+4, rt.nodes[removed["b"]].bounds.y+12) == removed["b"], "hit testing must follow removal-adjusted geometry")
	expect(state, alicorn.hit_test(&rt, 4, 60) == 0, "removed child must not remain hit-testable at its old position")
	alicorn.destroy_runtime(&rt)
}

test_virtualization_and_gpu :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 600})
	metrics := alicorn.virtual_list_metrics(100, 12.5, 100, 20)
	expect(state, metrics.first == 0 && metrics.last == 6, "virtual metrics include the partially visible leading row")
	expect(state, metrics.offset_y == 12.5 && metrics.max_scroll_y == 1900, "virtual metrics preserve fractional scroll and use the real viewport")
	expect(state, metrics.leading_offset_y == 12.5, "virtual metrics expose the residual leading offset")
	clamped_metrics := alicorn.virtual_list_metrics(100, 9999, 100, 20)
	expect(state, clamped_metrics.offset_y == clamped_metrics.max_scroll_y && clamped_metrics.first == 95 && clamped_metrics.leading_offset_y == 0, "virtual metrics clamp to the content end")
	render_virtual(&rt, 0)
	expect(state, len(rt.nodes) <= 14, "million logical rows must retain only viewport-scale nodes")
	first_count := len(rt.nodes)
	render_virtual(&rt, 500000)
	expect(state, len(rt.nodes) == first_count, "scrolling fixed-height virtual list keeps bounded node count")
	logical_keys := []string{"k0", "k1", "k2", "k3", "k4", "k5", "k6", "k7", "k8", "k9", "k10", "k11"}
	ids := render_virtual_data(&rt, logical_keys, 0)
	for key, id in ids { rt.nodes[id].local_counter = 900 + len(key) }
	expect(state, alicorn.select(&rt, ids["k3"]), "visible virtual row can be selected explicitly")
	logical_keys = []string{"k5", "k0", "k1", "k2", "k3", "k4", "k6", "k7", "k8", "k9", "k10", "k11"}
	ids = render_virtual_data(&rt, logical_keys, 0)
	for key, id in ids {
		expect(state, rt.nodes[id].local_counter == 900+len(key), fmt.tprintf("virtual row identity moved for %s", key))
	}
	expect(state, rt.selected == ids["k3"] && rt.nodes[ids["k3"]].selected, "virtual selection follows logical row identity")
	geometry_scrolls := []f32{0, 12, 24, 240, 1800}
	for scroll in geometry_scrolls {
		geometry_ids := render_virtual_geometry(&rt, scroll)
		geometry := alicorn.virtual_list_metrics(100, scroll, 200, 20)
		list_id := alicorn.Node_ID(0)
		for id in rt.order {
			if node, ok := rt.nodes[id]; ok && node.kind == .Virtual_List {
				list_id = id
				break
			}
		}
		list := rt.nodes[list_id]
		first_id := geometry_ids[fmt.tprintf("item-%d", geometry.first)]
		expect(state, rt.nodes[first_id].bounds.y == list.bounds.y-geometry.leading_offset_y, fmt.tprintf("virtual first row position at scroll %.1f", scroll))
		hit_index := geometry.first+1
		hit_id := geometry_ids[fmt.tprintf("item-%d", hit_index)]
		hit_y := rt.nodes[hit_id].bounds.y + 10
		expect(state, alicorn.hit_test(&rt, list.bounds.x+4, hit_y) == hit_id, fmt.tprintf("virtual hit testing at scroll %.1f", scroll))
	}
	gpu := alicorn.new_gpu_backend()
	for i := 0; i < 10000; i += 1 {
		command := alicorn.gpu_begin_commands(&gpu)
		fence := alicorn.gpu_submit(&gpu, command)
		alicorn.gpu_replace_resource(&gpu, fence)
		if i%3 == 0 { alicorn.gpu_retire_completed(&gpu, fence) }
	}
	alicorn.gpu_retire_completed(&gpu, gpu.next_fence)
	expect(state, !gpu.command_open && gpu.resource_retirements > 0, "submitted GPU work must retire through fences")
	expect(state, gpu.resource_retirements <= u64(gpu.next_fence), "GPU retirement bookkeeping must remain bounded")
	expect(state, len(gpu.retirement_queue) == 0, "retired GPU queue must be compacted")
	alicorn.destroy_runtime(&rt)
}

test_virtualized_activation_is_one_shot :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 180})
	_, row_id := render_virtual_focus(&rt, 0)
	expect(state, row_id != 0, "activation fixture realizes its target row")
	row := rt.nodes[row_id]
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=row.bounds.x+4, y=row.bounds.y+4, button=1})
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=row.bounds.x+4, y=row.bounds.y+4, button=1})
	_, _ = render_virtual_focus(&rt, 0)
	consumed_sequence := rt.activation_sequence
	expect(state, rt.nodes[row_id].last_consumed_activation == consumed_sequence, "the realized row consumes its click once")
	expect(state, rt.activation_node == 0, "a consumed activation is cleared globally")
	_, _ = render_virtual_focus(&rt, 240)
	_, retained := rt.nodes[row_id]
	expect(state, !retained, "scrolling the target out of the virtual window retires its node")
	_, recreated_id := render_virtual_focus(&rt, 0)
	expect(state, recreated_id == row_id, "the virtual row returns with the same stable identity")
	_, _ = render_virtual_focus(&rt, 0)
	expect(state, rt.nodes[row_id].last_consumed_activation == 0, "a recreated row does not replay a consumed click")
	alicorn.destroy_runtime(&rt)

	rt = alicorn.new_runtime(alicorn.Rect{0, 0, 320, 180})
	_, row_id = render_virtual_focus(&rt, 0)
	row = rt.nodes[row_id]
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=row.bounds.x+4, y=row.bounds.y+4, button=1})
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=row.bounds.x+4, y=row.bounds.y+4, button=1})
	_, _ = render_virtual_focus(&rt, 240)
	expect(state, rt.activation_node == 0, "an activation expires when its target disappears before consumption")
	_, _ = render_virtual_focus(&rt, 0)
	_, _ = render_virtual_focus(&rt, 0)
	expect(state, rt.nodes[row_id].last_consumed_activation == 0, "a later incarnation cannot consume an expired click")
	alicorn.destroy_runtime(&rt)
}
test_virtualized_focus_retirement :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 180})
	open_id, row_id := render_virtual_focus(&rt, 0)
	expect(state, open_id != 0 && row_id != 0, "virtual focus fixture emits both the unrelated action and first row")
	row := rt.nodes[row_id]
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=row.bounds.x+4, y=row.bounds.y+4, button=1})
	expect(state, rt.focused == row_id, "pointer-down focuses the realized virtual row button")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=row.bounds.x+4, y=row.bounds.y+4, button=1})
	_, _ = render_virtual_focus(&rt, 0)
	expect(state, rt.focused == row_id, "a completed row click keeps focus on that row while it remains realized")
	_, _ = render_virtual_focus(&rt, 240)
	expect(state, rt.focused == 0, "retiring a focused virtual row clears focus instead of jumping to the first global control")
	expect(state, rt.activation_node != open_id, "retiring a focused virtual row does not activate an unrelated action")
	alicorn.destroy_runtime(&rt)
}

test_layout_geometry :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 100, 40})
	alicorn.invalidate_root(&rt, "layout test")
	ui, build := alicorn.begin_frame(&rt)
	if build {
		row_style := alicorn.layout_style(.Row, -1, -1, 0, -1, 0, -1, 0, 0, 0, .Stretch, false)
		alicorn.container_begin_ex(&ui, .Root, S_ROOT, style=row_style)
		fixed := alicorn.layout_style(.Column, 30, 20, 0, -1, 0, -1, 0, 0, 0, .Stretch, false)
		grow := alicorn.layout_style(.Column, -1, 20, 0, -1, 0, -1, 1, 0, 0, .Stretch, false)
		fixed_id, _ := alicorn.button_ex(&ui, "fixed", S_LAYOUT_A, style=fixed)
		grow_id := alicorn.text_ex(&ui, "grow", S_LAYOUT_B, style=grow)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
		expect(state, rt.nodes[fixed_id].bounds.w == 30, "fixed row child width")
		expect(state, rt.nodes[grow_id].bounds.w == 70, "grow row child consumes remaining width")
		expect(state, rt.nodes[grow_id].bounds.x == 30, "row child placement")
		expect(state, rt.stats.layout_updates >= 2, "layout changes must be counted")
	}
	alicorn.destroy_runtime(&rt)
}

test_layout_constraints_position_siblings :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 200, 80})
	alicorn.invalidate_root(&rt, "row layout constraint test")
	ui, build := alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="row-constraints", style=alicorn.layout_style(.Row))
		fixed := alicorn.container_begin_ex(&ui, .Container, S_LAYOUT_A, label="fixed-min", style=alicorn.layout_style(width=50, height=20, min_width=80))
		alicorn.container_end(&ui)
		limited := alicorn.container_begin_ex(&ui, .Container, S_LAYOUT_LIMITED, label="limited-grow", style=alicorn.layout_style(height=20, max_width=30, grow=1))
		alicorn.container_end(&ui)
		fill := alicorn.container_begin_ex(&ui, .Container, S_LAYOUT_FILL, label="fill-grow", style=alicorn.layout_style(height=20, grow=1))
		alicorn.container_end(&ui)
		trailing := alicorn.container_begin_ex(&ui, .Container, S_LAYOUT_TRAILING, label="trailing-fixed", style=alicorn.layout_style(width=10, height=20))
		alicorn.container_end(&ui)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
		expect(state, rt.nodes[fixed].bounds.x == 0 && rt.nodes[fixed].bounds.w == 80, "row fixed minimum resolves before placement")
		expect(state, rt.nodes[limited].bounds.x == 80 && rt.nodes[limited].bounds.w == 30, "row max-constrained grow starts after the resolved fixed size")
		expect(state, rt.nodes[fill].bounds.x == 110 && rt.nodes[fill].bounds.w == 80, "row remaining grow absorbs space released by the max-constrained sibling")
		expect(state, rt.nodes[trailing].bounds.x == 190 && rt.nodes[trailing].bounds.w == 10, "row trailing fixed sibling follows resolved grow allocation")
	}
	alicorn.destroy_runtime(&rt)

	rt = alicorn.new_runtime(alicorn.Rect{0, 0, 100, 160})
	alicorn.invalidate_root(&rt, "column layout constraint test")
	ui, build = alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="column-constraints", style=alicorn.layout_style(.Column))
		fixed := alicorn.container_begin_ex(&ui, .Container, S_LAYOUT_A, label="fixed-min", style=alicorn.layout_style(width=20, height=30, min_height=50))
		alicorn.container_end(&ui)
		limited := alicorn.container_begin_ex(&ui, .Container, S_LAYOUT_LIMITED, label="limited-grow", style=alicorn.layout_style(width=20, max_height=20, grow=1))
		alicorn.container_end(&ui)
		fill := alicorn.container_begin_ex(&ui, .Container, S_LAYOUT_FILL, label="fill-grow", style=alicorn.layout_style(width=20, grow=1))
		alicorn.container_end(&ui)
		trailing := alicorn.container_begin_ex(&ui, .Container, S_LAYOUT_TRAILING, label="trailing-fixed", style=alicorn.layout_style(width=20, height=10))
		alicorn.container_end(&ui)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
		expect(state, rt.nodes[fixed].bounds.y == 0 && rt.nodes[fixed].bounds.h == 50, "column fixed minimum resolves before placement")
		expect(state, rt.nodes[limited].bounds.y == 50 && rt.nodes[limited].bounds.h == 20, "column max-constrained grow starts after the resolved fixed size")
		expect(state, rt.nodes[fill].bounds.y == 70 && rt.nodes[fill].bounds.h == 80, "column remaining grow absorbs space released by the max-constrained sibling")
		expect(state, rt.nodes[trailing].bounds.y == 150 && rt.nodes[trailing].bounds.h == 10, "column trailing fixed sibling follows resolved grow allocation")
	}
	alicorn.destroy_runtime(&rt)
}

test_text_intrinsic_layout_invalidation :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 80})
	expect(state, alicorn.text_engine_load_font(&rt.text_engine, TEST_UI_FONT_DATA), "text measurement invalidation test font must load")
	first, second := render_text_growth_pair(&rt, "CPU 0.0%", "System memory 0 MB")
	first_measure := rt.measure_states[first]
	first_layout_hash := rt.nodes[first].layout_hash
	before_updates := rt.stats.layout_updates
	first, second = render_text_growth_pair(&rt, "CPU 100.0%", "System memory 12.7 GB / 32.0 GB")
	second_measure := rt.measure_states[first]
	expect(state, second_measure.input_revision > first_measure.input_revision &&
		second_measure.result.size.width > first_measure.result.size.width,
		"text growth must advance its input revision and change the retained measure result")
	expect(state, rt.nodes[first].layout_hash == first_layout_hash && rt.stats.layout_updates > before_updates,
		"text measurement changes must revisit layout without changing the node's local layout description hash")
	expect(state, rt.nodes[second].bounds.x >= rt.nodes[first].bounds.x+rt.nodes[first].bounds.w, "text siblings must remain laid out after a dynamic value grows")
	alicorn.destroy_runtime(&rt)
}

test_container_paint_defaults :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	alicorn.invalidate_root(&rt, "test container paint defaults")
	ui, build := alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="root")
		layout_only := alicorn.container_begin_ex(&ui, .Container, S_WRAP, label="layout-only")
		alicorn.container_end(&ui)
		colored := alicorn.container_begin_ex(&ui, .Container, S_EXTRA, label="colored", color=alicorn.Color{0.1, 0.2, 0.3, 1})
		alicorn.container_end(&ui)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
		expect(state, len(rt.nodes[rt.top_level[0]].paint) == 1, "root must retain its default background paint")
		expect(state, len(rt.nodes[layout_only].paint) == 0, "layout-only containers must not emit a background paint command")
		expect(state, len(rt.nodes[colored].paint) == 1, "explicitly colored containers must retain a background paint command")
	}
	alicorn.destroy_runtime(&rt)
}

test_presentation_invalidation :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	id, _ := render_single_button(&rt)
	frames_before := rt.stats.frames_built
	rt.invalidated = false
	node := rt.nodes[id]
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=node.bounds.x+2, y=node.bounds.y+2, button=0})
	expect(state, !rt.invalidated, "hover must not invalidate the application description")
	expect(state, alicorn.presentation_needs_frame(&rt), "hover must request a retained presentation frame")
	_, build := alicorn.begin_frame(&rt)
	expect(state, !build && rt.stats.frames_built == frames_before, "presentation-only wake must not rebuild the application description")
	presentation_ui, ready := alicorn.begin_presentation_frame(&rt)
	expect(state, ready, "presentation-only wake must open a retained frame")
	if ready { alicorn.end_presentation_frame(&presentation_ui) }
	expect(state, !alicorn.presentation_needs_frame(&rt), "flushing presentation work must consume its pending wake")
	alicorn.destroy_runtime(&rt)
}

test_presentation_submission_lifecycle :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	render_single_button(&rt)
	first_revision := rt.presentation_revision
	expect(state, first_revision != rt.submitted_revision, "a reconciled display must remain pending until native submission succeeds")
	expect(state, alicorn.frame_needs_submission(&rt), "a reconciled display must request its first submission")

	// Simulate a swapchain acquisition that returns no drawable texture. The
	// host must leave the revision pending so its next loop iteration retries.
	expect(state, alicorn.frame_needs_submission(&rt), "an unavailable initial swapchain must leave the surface-less display pending")
	alicorn.frame_submission_succeeded(&rt)
	expect(state, !alicorn.frame_needs_submission(&rt), "successful submission must consume the retained display revision")
	alicorn.invalidate_root(&rt, "submission retry test")
	ui, build := alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="retry-root")
		alicorn.text_ex(&ui, "updated", S_EXTRA)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
	}
	second_revision := rt.presentation_revision
	expect(state, second_revision != first_revision, "a later retained rebuild must advance the presentation revision")
	expect(state, alicorn.frame_needs_submission(&rt), "a later retained rebuild must remain pending")
	expect(state, alicorn.frame_needs_submission(&rt), "an unavailable swapchain must not consume pending work")
	alicorn.frame_submission_succeeded(&rt)
	expect(state, !alicorn.frame_needs_submission(&rt), "the retry must clear pending work only after submission")

	alicorn.destroy_runtime(&rt)
}

test_text_geometry :: proc(state: ^Test_State) {
	run := make_geometry_run()
	defer alicorn.text_run_destroy(&run)

	caret := alicorn.text_run_caret_geometry(&run, alicorn.Text_Position{1, .Leading})
	expect(state, caret.valid && caret.line_index == 0 && caret.rect.x == 10 && caret.rect.y == 0, "caret geometry must map a logical boundary to line coordinates")
	hit := alicorn.text_run_hit_test(&run, 19, 2)
	expect(state, hit.byte == 2, "text hit testing must choose the nearest visual cluster boundary")
	hit = alicorn.text_run_hit_test(&run, 1, 12)
	expect(state, hit.byte == 2, "text hit testing must select the correct wrapped line")

	selection := alicorn.text_run_selection_rects(&run, alicorn.Text_Position{1, .Leading}, alicorn.Text_Position{3, .Trailing})
	expect(state, len(selection) == 2, "selection across wrapped lines must produce one rectangle per line")
	if len(selection) == 2 {
		expect(state, selection[0].rect.x == 10 && selection[0].rect.w == 10, "first selection line must begin at the selected boundary")
		expect(state, selection[1].rect.x == 0 && selection[1].rect.w == 10, "second selection line must end at the selected boundary")
	}
	delete(selection)

	ligature_value, ligature_err := strings.clone("ffi")
	ligature := alicorn.Text_Run{
		value=ligature_value,
		glyphs=make([dynamic]alicorn.Text_Glyph, 0, 1),
		lines=make([dynamic]alicorn.Text_Line, 0, 1),
		width=30,
		height=10,
	}
	if ligature_err == nil {
		append(&ligature.glyphs, alicorn.Text_Glyph{cluster_start=0, cluster_end=3, x=0, x_advance=30, line_index=0})
		append(&ligature.lines, alicorn.Text_Line{glyph_start=0, glyph_end=1, byte_start=0, byte_end=3, width=30, height=10})
		ligature_caret := alicorn.text_run_caret_geometry(&ligature, alicorn.Text_Position{1, .Leading})
		expect(state, ligature_caret.valid && ligature_caret.rect.x == 10, "ligature caret must expose internal grapheme boundaries")
	}
	alicorn.text_run_destroy(&ligature)

	rtl_value, rtl_err := strings.clone("אב")
	rtl := alicorn.Text_Run{
		value=rtl_value,
		glyphs=make([dynamic]alicorn.Text_Glyph, 0, 2),
		lines=make([dynamic]alicorn.Text_Line, 0, 1),
		width=20,
		height=10,
	}
	if rtl_err == nil {
		// Runa gives the visual line order to consumers. The logical first
		// Hebrew cluster is therefore on the right-hand side here.
		append(&rtl.glyphs,
			alicorn.Text_Glyph{cluster_start=2, cluster_end=4, x=0, x_advance=10, line_index=0, level=1},
			alicorn.Text_Glyph{cluster_start=0, cluster_end=2, x=10, x_advance=10, line_index=0, level=1},
		)
		append(&rtl.lines, alicorn.Text_Line{glyph_start=0, glyph_end=2, byte_start=0, byte_end=4, width=20, height=10})
		rtl_caret := alicorn.text_run_caret_geometry(&rtl, alicorn.Text_Position{0, .Leading})
		expect(state, rtl_caret.valid && rtl_caret.rect.x == 20, "RTL caret leading edge must use visual glyph direction")
	}
	alicorn.text_run_destroy(&rtl)

	logical := alicorn.text_move_logical("Aé世😀", alicorn.Text_Position{len("Aé世😀"), .Leading}, -1)
	expect(state, logical.byte == len("Aé世"), "logical movement must step by grapheme rather than byte")
	visual := alicorn.text_run_move_visual(&run, alicorn.Text_Position{1, .Leading}, 1)
	expect(state, visual.byte == 2, "visual movement must advance to the next boundary on the line")
	visual = alicorn.text_run_move_visual(&run, alicorn.Text_Position{2, .Trailing}, 1)
	expect(state, visual.byte == 2, "visual movement at a wrapped line end must enter the next line deterministically")
}

test_retained_text_interaction :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 400, 120})
	defer alicorn.destroy_runtime(&rt)
	expect(state, alicorn.text_engine_load_font(&rt.text_engine, TEST_UI_FONT_DATA), "retained text interaction test font must load")

	value := "Aé世界"
	anchor := alicorn.Text_Position{len(value), .Trailing}
	focus := alicorn.Text_Position{1, .Leading}
	id, accepted := render_interactive_text(&rt, value, anchor, focus, true)
	node, found := rt.nodes[id]
	expect(state, accepted && found && node != nil && node.kind == .Text, "text interaction must decorate the just-emitted retained Text node")
	if !found || node == nil { return }
	expect(state, node.text_interaction && node.text_interaction_show_caret, "retained Text node must preserve its interaction opt-in and caller caret policy")
	expect(state, node.text_interaction_anchor == anchor && node.text_interaction_focus == focus, "retained Text node must preserve directional anchor/focus positions")
	expect(state, node.text_run_valid && len(node.text_run.lines) > 0, "retained Text node must use its one shaped Runa run")
	if !node.text_run_valid || len(node.text_run.lines) == 0 { return }

	hit, hit_ok := alicorn.text_node_hit_test(
		&rt,
		id,
		node.bounds.x+node.text_run.width+16,
		node.bounds.y+node.text_run.height/2,
	)
	expect(state, hit_ok && hit.byte == len(value), "retained text hit testing must return a local UTF-8 byte offset at the end of the run")
	caret := alicorn.text_node_caret_geometry(&rt, id, focus)
	local_caret := alicorn.text_run_caret_geometry(&node.text_run, focus)
	expect(state, caret.valid && caret.position.byte == focus.byte, "retained text caret geometry must resolve the focused local byte position")
	expected_caret := alicorn.layout_finalize_rect(
		alicorn.Rect{node.bounds.x+local_caret.rect.x, node.bounds.y+local_caret.rect.y, local_caret.rect.w, local_caret.rect.h},
		rt.presentation_scale_x,
		rt.presentation_scale_y,
	)
	expect(state,
		caret.rect == expected_caret,
		"retained text caret geometry must use finalized absolute coordinates shared with paint",
	)

	selection_commands, text_commands, caret_commands := 0, 0, 0
	selection_index, text_index, caret_index := -1, -1, -1
	selection_color := alicorn.style_environment_color(&rt, node.style_environment, .Selection)
	caret_color := alicorn.style_environment_color(&rt, node.style_environment, .Accent)
	for command, index in rt.display {
		if command.owner != id { continue }
		if test_paint_surface_matches_color(command, selection_color) {
			selection_commands += 1
			if selection_index < 0 { selection_index = index }
		}
		if alicorn.paint_command_is_text(command) {
			text_commands += 1
			if text_index < 0 { text_index = index }
		}
		if test_paint_surface_matches_color(command, caret_color) && command.bounds == caret.rect {
			caret_commands += 1
			if caret_index < 0 { caret_index = index }
		}
	}
	expect(state, selection_commands > 0 && text_commands == 1 && caret_commands == 1, "opted-in Text must paint selected text, one retained text run, and its requested caret")
	expect(state, selection_index >= 0 && selection_index < text_index && text_index < caret_index, "selection paints below text and caret paints above the same retained text run")

	_, accepted = render_interactive_text(&rt, value, anchor, focus, false)
	node = rt.nodes[id]
	selection_commands, caret_commands = 0, 0
	for command in node.paint {
		if test_paint_surface_matches_color(command, selection_color) { selection_commands += 1 }
		if test_paint_surface_matches_color(command, caret_color) { caret_commands += 1 }
	}
	expect(state, accepted && selection_commands > 0 && caret_commands == 0, "selection remains visible without focus while show_caret=false suppresses only the caret")
	expect(state, node.text_interaction_anchor == anchor && node.text_interaction_focus == focus, "selection direction must survive a retained rebuild")
}

test_interactive_text_caret_at_end_and_empty_line :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 400, 120})
	defer alicorn.destroy_runtime(&rt)
	expect(state, alicorn.text_engine_load_font(&rt.text_engine, TEST_UI_FONT_DATA), "text boundary caret test font must load")

	value := "abc"
	end_position := alicorn.Text_Position{byte=len(value), affinity=.Trailing}
	id, accepted := render_natural_interactive_text(&rt, value, end_position)
	node, found := rt.nodes[id]
	expect(state, accepted && found && node != nil && node.text_run_valid, "natural-width interactive text must retain its shaped run")
	if !found || node == nil || !node.text_run_valid { return }
	end_caret := alicorn.text_node_caret_geometry(&rt, id, end_position)
	expect(state, end_caret.valid && end_caret.position.byte == len(value), "caret geometry must remain valid at the trailing text boundary")
	caret_commands := 0
	caret_color := alicorn.style_environment_color(&rt, node.style_environment, .Accent)
	for command in rt.display {
		if command.owner != id || !test_paint_surface_matches_color(command, caret_color) || command.bounds != end_caret.rect { continue }
		caret_commands += 1
		expect(state, command.clip == node.clip, "trailing caret must use the containing clip instead of glyph bounds")
		expect(state, command.clip.w > node.bounds.w, "trailing caret clip must extend past the natural-width glyph bounds")
	}
	expect(state, caret_commands == 1, "trailing text boundary must emit one visible caret command")

	empty_position := alicorn.Text_Position{byte=0, affinity=.Leading}
	id, accepted = render_natural_interactive_text(&rt, "", empty_position)
	node, found = rt.nodes[id]
	expect(state, accepted && found && node != nil && node.text_run_valid, "empty interactive text must retain a shaped run")
	if !found || node == nil || !node.text_run_valid { return }
	empty_caret := alicorn.text_node_caret_geometry(&rt, id, empty_position)
	expect(state, empty_caret.valid && empty_caret.position.byte == 0, "empty text must provide valid caret geometry at byte zero")
	caret_commands = 0
	for command in rt.display {
		if command.owner != id || !test_paint_surface_matches_color(command, caret_color) || command.bounds != empty_caret.rect { continue }
		caret_commands += 1
		expect(state, command.clip == node.clip && command.clip.w > 0 && command.clip.h > 0, "empty-line caret must retain the nonempty ancestor viewport clip")
	}
	expect(state, caret_commands == 1, "empty interactive text must emit one visible caret command")
}

test_gpu_text_resource_boundary :: proc(state: ^Test_State) {
	// The key is CPU-resource identity, not GPU residency. Every raster
	// parameter that can change pixels must participate in the key.
	size_16: f32 = 16
	size_18: f32 = 18
	base := alicorn.Glyph_Resource_Key{font_generation=1, size_bits=transmute(u32)size_16, subpixel_bucket=0, hint=true, is_color=false}
	other_size := base
	other_size.size_bits = transmute(u32)size_18
	other_subpixel := base
	other_subpixel.subpixel_bucket = 1
	other_font := base
	other_font.font_generation = 2
	expect(state, base != other_size, "glyph key must include pixel size")
	expect(state, base != other_subpixel, "glyph key must include subpixel bucket")
	expect(state, base != other_font, "glyph key must include font generation")

	atlas := runa.atlas_make(16, 16)
	defer runa.atlas_destroy(&atlas)
	pixels := [4]u8{255, 128, 64, 32}
	_, pack_err := runa.atlas_pack_alpha(&atlas, pixels[:], 2, 2, [2]f32{})
	expect(state, pack_err == .None, "synthetic glyph must pack into the CPU atlas")
	snapshot := runa.atlas_dirty_snapshot(&atlas)
	expect(state, len(snapshot) == 1, "dirty snapshot must expose the page without clearing it")
	if len(snapshot) == 1 {
		view, view_ok := runa.atlas_page_view(&atlas, snapshot[0].page_index, snapshot[0].is_color)
		expect(state, view_ok && len(view.Pixels) == 16*16, "atlas page view must expose stable page pixels")
	}
	// A second write after the snapshot must survive acknowledgement of the
	// first upload generation. This is the retry/lost-update invariant.
	second_pixel := [1]u8{7}
	_, second_err := runa.atlas_pack_alpha(&atlas, second_pixel[:], 1, 1, [2]f32{})
	expect(state, second_err == .None, "second synthetic glyph must pack")
	runa.atlas_dirty_ack(&atlas, snapshot)
	delete(snapshot)
	remaining := runa.atlas_dirty_snapshot(&atlas)
	expect(state, len(remaining) == 1, "dirty writes after a snapshot must remain pending")
	if len(remaining) > 0 { runa.atlas_dirty_ack(&atlas, remaining) }
	delete(remaining)
	final_snapshot := runa.atlas_dirty_snapshot(&atlas)
	expect(state, len(final_snapshot) == 0, "acknowledged atlas page must become clean")
	delete(final_snapshot)
}

test_multiline_text_controls :: proc(state: ^Test_State) {
	engine := alicorn.new_text_engine("multiline-test", allocator=context.allocator)
	defer alicorn.text_engine_destroy(&engine)
	expect(state, alicorn.text_engine_load_font(&engine, TEST_UI_FONT_DATA), "bundled UI font must load for multiline regression")
	run, ok := alicorn.text_run_build(
		&engine,
		"first\nsecond",
		16,
		allocator=context.allocator,
		scratch_allocator=context.temp_allocator,
	)
	if !ok {
		expect(state, false, "multiline text must shape successfully")
		return
	}
	defer alicorn.text_run_destroy(&run)
	expect(state, len(run.lines) >= 2, "newline must advance to a second text line")
	newline_placeholder_found := false
	for glyph in run.glyphs {
		if glyph.cluster_start != 5 { continue }
		newline_placeholder_found = true
		space_glyph := runa.font_lookup_glyph(&engine.font, ' ')
		expect(state, space_glyph != 0 && glyph.glyph_id == space_glyph, "newline cluster may retain the font's blank space glyph, not .notdef")
		expect(state, glyph.x_advance == 0, "newline's retained space glyph must not advance the pen")
		_, drawable, glyph_ok := alicorn.text_engine_glyph(&engine, glyph.glyph_id, 16, scratch_allocator=context.temp_allocator)
		expect(state, glyph_ok && !drawable, "newline placeholder must not produce a drawable glyph quad")
	}
	// Runa 1.5.2+ can retain hard-break controls as zero-advance space glyphs
	// for cluster/source mapping. Their presence is valid; only drawable ink
	// at the hard-break position is forbidden.
	expect(state, newline_placeholder_found, "newline source cluster must retain the font's zero-advance space glyph")
	if len(run.lines) >= 2 {
		expect(state, run.lines[1].y > run.lines[0].y, "newline line geometry must advance vertically")
	}

	tab_run, tab_ok := alicorn.text_run_build(
		&engine,
		"A\tB",
		16,
		allocator=context.allocator,
		scratch_allocator=context.temp_allocator,
	)
	if !tab_ok {
		expect(state, false, "tab text must shape successfully")
		return
	}
	defer alicorn.text_run_destroy(&tab_run)
	expect(state, tab_run.value == "A\tB", "control normalization must preserve the original source bytes")
	tab_index := -1
	a_index := -1
	b_index := -1
	for glyph, i in tab_run.glyphs {
		if glyph.cluster_start == 0 { a_index = i }
		if glyph.cluster_start == 1 && glyph.cluster_end == 2 {
			tab_index = i
			expect(state, glyph.control_advance, "tab must be retained as non-rendering advance geometry")
		}
		if glyph.cluster_start == 2 { b_index = i }
	}
	expect(state, a_index >= 0 && tab_index >= 0 && b_index >= 0, "tab and surrounding glyphs must map to their original UTF-8 byte positions")
	if a_index >= 0 && tab_index >= 0 && b_index >= 0 {
		tab := tab_run.glyphs[tab_index]
		b := tab_run.glyphs[b_index]
		expect(state, tab.x == tab_run.glyphs[a_index].x+tab_run.glyphs[a_index].x_advance, "tab begins at the preceding text advance")
		expect(state, b.x == tab.x+tab.x_advance, "following text begins after the tab-stop advance")
		expect(state, b.x > tab.x, "tab must advance to the next four-space stop")
		caret_before := alicorn.text_run_caret_geometry(&tab_run, alicorn.Text_Position{1, .Leading})
		caret_after := alicorn.text_run_caret_geometry(&tab_run, alicorn.Text_Position{2, .Leading})
		expect(state, caret_before.valid && caret_after.valid && caret_after.rect.x == b.x, "tab source-byte caret positions must span the tab advance")
		tab_selection := alicorn.text_run_selection_rects(&tab_run, alicorn.Text_Position{1, .Leading}, alicorn.Text_Position{2, .Trailing})
		if len(tab_selection) == 1 {
			selection_delta := tab_selection[0].rect.w-tab.x_advance
			if selection_delta < 0 { selection_delta = -selection_delta }
			expect(state, selection_delta < 0.01, "tab selection geometry must cover the tab advance")
		} else {
			expect(state, false, "selecting a tab must produce its visible advance rectangle")
		}
		delete(tab_selection)
		hit := alicorn.text_run_hit_test(&tab_run, tab.x+tab.x_advance*0.75, 0)
		expect(state, hit.byte == 2, "hit testing inside the tab advance must resolve to its trailing source boundary")
	}
	space_stop_width: f32 = 0
	space_run, space_ok := alicorn.text_run_build(&engine, " ", 16, allocator=context.allocator)
	if space_ok {
		defer alicorn.text_run_destroy(&space_run)
		if a_index >= 0 && b_index >= 0 && len(space_run.glyphs) == 1 {
			space_stop := space_run.glyphs[0].x_advance * f32(alicorn.TEXT_TAB_WIDTH_SPACES)
			space_stop_width = space_stop
			line_x := tab_run.glyphs[a_index].x_advance
			next_stop := f32(int(line_x/space_stop)+1) * space_stop
			delta := tab_run.glyphs[b_index].x-next_stop
			if delta < 0 { delta = -delta }
			expect(state, delta < 0.01, "tab must place following text at the next four-space tab stop")
		}
	} else {
		expect(state, false, "space metrics must shape for tab-stop verification")
	}
	metric_width, _, _, metrics_ok := alicorn.text_layout(&engine, "A\tB", 16)
	if metrics_ok {
		delta := metric_width-tab_run.width
		if delta < 0 { delta = -delta }
		expect(state, delta < 0.01, "measurement-only layout must use the same tab stops as retained text runs")
	} else {
		expect(state, false, "tab text metrics must shape successfully")
	}

	repeated_tabs := "foo\t\tbar"
	repeated_run, repeated_ok := alicorn.text_run_build(&engine, repeated_tabs, 16, allocator=context.allocator)
	if repeated_ok {
		defer alicorn.text_run_destroy(&repeated_run)
		expect(state, repeated_run.value == repeated_tabs, "repeated tabs must preserve source bytes")
		tab_advances := 0
		second_tab_advance: f32 = 0
		for glyph in repeated_run.glyphs {
			if glyph.control_advance {
				tab_advances += 1
				if tab_advances == 2 { second_tab_advance = glyph.x_advance }
			}
		}
		expect(state, tab_advances == 2, "each repeated tab must produce non-rendering geometry")
		if space_stop_width > 0 {
			delta := second_tab_advance-space_stop_width
			if delta < 0 { delta = -delta }
			expect(state, delta < 0.01, "a tab beginning on a stop must advance to the following stop")
		}
	} else {
		expect(state, false, "repeated tabs must shape successfully")
	}

	mixed_breaks := "a\r\nb\rc\nd"
	break_run, breaks_ok := alicorn.text_run_build(
		&engine,
		mixed_breaks,
		16,
		allocator=context.allocator,
		scratch_allocator=context.temp_allocator,
	)
	if !breaks_ok {
		expect(state, false, "CR, CRLF, and LF text must shape successfully")
		return
	}
	defer alicorn.text_run_destroy(&break_run)
	expect(state, break_run.value == mixed_breaks, "line-break normalization must preserve the original CR and LF bytes")
	expect(state, len(break_run.lines) == 4, "CR, CRLF, and LF must each produce one line break")
	if len(break_run.lines) == 4 {
		expect(state, break_run.lines[1].byte_start == 3, "CRLF must map the second line to its original byte offset")
		expect(state, break_run.lines[2].byte_start == 5, "CR must map the third line to its original byte offset")
		expect(state, break_run.lines[3].byte_start == 7, "LF must map the fourth line to its original byte offset")
	}

	controls := "A\x01B\x7fC"
	control_run, controls_ok := alicorn.text_run_build(
		&engine,
		controls,
		16,
		allocator=context.allocator,
		scratch_allocator=context.temp_allocator,
	)
	if !controls_ok {
		expect(state, false, "unsupported C0 controls must be normalized before shaping")
		return
	}
	defer alicorn.text_run_destroy(&control_run)
	expect(state, control_run.value == controls, "C0 control handling must preserve application text")
	control_advances := 0
	for glyph in control_run.glyphs {
		if glyph.control_advance { control_advances += 1 }
	}
	expect(state, control_advances == 2, "unsupported C0 controls must become non-rendering advances")
	for glyph in control_run.glyphs {
		if glyph.cluster_start == 1 || glyph.cluster_start == 3 {
			expect(state, glyph.control_advance, "C0 source positions must map to the non-rendering advances")
		}
	}
	c1_bytes := make([]u8, 4, context.allocator)
	c1_bytes[0], c1_bytes[1], c1_bytes[2], c1_bytes[3] = 'A', 0xc2, 0x85, 'B'
	c1_controls := string(c1_bytes)
	defer delete(c1_bytes, context.allocator)
	c1_run, c1_ok := alicorn.text_run_build(&engine, c1_controls, 16, allocator=context.allocator)
	if c1_ok {
		defer alicorn.text_run_destroy(&c1_run)
		expect(state, c1_run.value == c1_controls, "C1 control normalization must preserve source bytes")
		c1_advance := false
		for glyph in c1_run.glyphs {
			if glyph.cluster_start == 1 && glyph.cluster_end == 3 { c1_advance = glyph.control_advance }
		}
		expect(state, c1_advance, "C1 controls must become non-rendering advances")
	} else {
		expect(state, false, "C1 controls must normalize before shaping")
	}
}

test_text_ellipsis :: proc(state: ^Test_State) {
	engine := alicorn.new_text_engine("ellipsis-test", allocator=context.allocator)
	defer alicorn.text_engine_destroy(&engine)
	expect(state, alicorn.text_engine_load_font(&engine, TEST_UI_FONT_DATA), "bundled UI font must load for ellipsis regression")
	source := "origin/port/macos-history-6ca8c47"
	full, full_ok := alicorn.text_run_build(&engine, source, 16, overflow=.Clip, allocator=context.allocator)
	if !full_ok {
		expect(state, false, "single-line source text must shape")
		return
	}
	width := full.width * 0.62
	alicorn.text_run_destroy(&full)
	run, ok := alicorn.text_run_build_with_overflow(
		&engine, source, 16, width,
		context.allocator, context.temp_allocator,
		.UI, alicorn.FONT_WEIGHT_REGULAR, .Ellipsis,
	)
	if !ok {
		expect(state, false, "ellipsized text must shape successfully")
		return
	}
	defer alicorn.text_run_destroy(&run)
	expect(state, len(run.lines) == 1, "ellipsis overflow must remain single-line")
	expect(state, run.value != source && strings.has_suffix(run.value, "…"), "overflowed text must end with an ellipsis")
	expect(state, run.source_value_override && run.source_value == source, "ellipsized run must retain the original source value for invalidation")
	expect(state, run.width <= width, "ellipsized text width must fit its assigned logical width")

	unicode_source := "feature/👩‍💻-implementation-with-a-long-name"
	unicode_full, unicode_full_ok := alicorn.text_run_build(&engine, unicode_source, 16, overflow=.Clip, allocator=context.allocator)
	if !unicode_full_ok {
		expect(state, false, "Unicode source text must shape")
		return
	}
	unicode_width := unicode_full.width * 0.56
	alicorn.text_run_destroy(&unicode_full)
	unicode_run, unicode_ok := alicorn.text_run_build_with_overflow(
		&engine, unicode_source, 16, unicode_width,
		context.allocator, context.temp_allocator,
		.UI, alicorn.FONT_WEIGHT_REGULAR, .Ellipsis,
	)
	if !unicode_ok {
		expect(state, false, "Unicode ellipsis must shape successfully")
		return
	}
	defer alicorn.text_run_destroy(&unicode_run)
	if strings.has_suffix(unicode_run.value, "…") {
		prefix_length := len(unicode_run.value)-len("…")
		expect(state, alicorn.grapheme_floor_boundary(unicode_source, prefix_length) == prefix_length, "ellipsis must not split an extended grapheme cluster")
	} else {
		expect(state, false, "Unicode ellipsis must retain the terminal ellipsis")
	}
}

test_monospace_font_role :: proc(state: ^Test_State) {
	engine := alicorn.new_text_engine("font-role-test", allocator=context.allocator)
	defer alicorn.text_engine_destroy(&engine)
	expect(state, alicorn.text_engine_load_font(&engine, TEST_UI_FONT_DATA), "bundled UI font role must load")
	mono_loaded := alicorn.text_engine_load_font_role(&engine, .Monospace, TEST_MONO_FONT_DATA)
	expect(state, mono_loaded, "bundled monospace font role must load")
	ui_axes := runa.font_axes(&engine.font)
	mono_axes := runa.font_axes(&engine.monospace_font)
	expect(state, len(ui_axes) > 0, "bundled UI font must expose its variable axes")
	expect(state, len(mono_axes) > 0, "bundled monospace font must expose its variable axes")
	weight_axis_found := false
	for axis in ui_axes {
		if axis.tag == runa.Axis_Tag(0x77676874) {
			weight_axis_found = true
			expect(state, axis.min_value <= alicorn.FONT_WEIGHT_REGULAR && axis.max_value >= alicorn.FONT_WEIGHT_SEMIBOLD, "UI wght axis must cover regular through semibold")
		}
	}
	expect(state, weight_axis_found, "bundled UI face must expose the OpenType wght axis")
	ui_run, ui_ok := alicorn.text_run_build(&engine, "iW", 16, allocator=context.allocator, font_role=.UI)
	mono_run, mono_ok := alicorn.text_run_build(&engine, "iW", 16, allocator=context.allocator, font_role=.Monospace)
	defer {
		if ui_ok { alicorn.text_run_destroy(&ui_run) }
		if mono_ok { alicorn.text_run_destroy(&mono_run) }
	}
	expect(state, ui_ok && mono_ok, "both font roles must shape text")
	if ui_ok && mono_ok && len(ui_run.glyphs) == 2 && len(mono_run.glyphs) == 2 {
		ui_delta := ui_run.glyphs[0].x_advance-ui_run.glyphs[1].x_advance
		mono_delta := mono_run.glyphs[0].x_advance-mono_run.glyphs[1].x_advance
		if ui_delta < 0 { ui_delta = -ui_delta }
		if mono_delta < 0 { mono_delta = -mono_delta }
		expect(state, ui_run.font == .UI && mono_run.font == .Monospace, "text runs must retain the selected font role")
		expect(state, ui_delta > 0.1, "UI font should retain proportional glyph advances")
		expect(state, mono_delta < 0.1, "bundled monospace role should use equal advances for i and W")
	}
	regular_run, regular_ok := alicorn.text_run_build(&engine, "Alicorn", 18, allocator=context.allocator, font_weight=alicorn.FONT_WEIGHT_REGULAR)
	semibold_run, semibold_ok := alicorn.text_run_build(&engine, "Alicorn", 18, allocator=context.allocator, font_weight=alicorn.FONT_WEIGHT_SEMIBOLD)
	defer {
		if regular_ok { alicorn.text_run_destroy(&regular_run) }
		if semibold_ok { alicorn.text_run_destroy(&semibold_run) }
	}
	expect(state, regular_ok && semibold_ok, "regular and semibold text runs must shape")
	if regular_ok && semibold_ok {
		expect(state, regular_run.font_weight == alicorn.FONT_WEIGHT_REGULAR, "regular run must retain its selected weight")
		expect(state, semibold_run.font_weight == alicorn.FONT_WEIGHT_SEMIBOLD, "semibold run must retain its selected weight")
	}
	font_weight_glyph := runa.font_lookup_glyph(&engine.font, 'A')
	runa.font_reset_variations(&engine.font)
	regular_outline: runa.Outline
	semibold_outline: runa.Outline
	defer runa.outline_destroy(&regular_outline)
	defer runa.outline_destroy(&semibold_outline)
	regular_axis_err := runa.font_set_variation(&engine.font, runa.Axis_Tag(0x77676874), alicorn.FONT_WEIGHT_REGULAR)
	regular_outline_err := runa.font_glyph_outline(&engine.font, font_weight_glyph, &regular_outline)
	runa.font_reset_variations(&engine.font)
	semibold_axis_err := runa.font_set_variation(&engine.font, runa.Axis_Tag(0x77676874), alicorn.FONT_WEIGHT_SEMIBOLD)
	semibold_outline_err := runa.font_glyph_outline(&engine.font, font_weight_glyph, &semibold_outline)
	runa.font_reset_variations(&engine.font)
	outline_weight_differs := false
	if regular_outline_err == .None && semibold_outline_err == .None && len(regular_outline.points) == len(semibold_outline.points) {
		for point, i in regular_outline.points {
			if point != semibold_outline.points[i] { outline_weight_differs = true; break }
		}
	}
	expect(state, regular_axis_err == .None && semibold_axis_err == .None && outline_weight_differs, "wght axis must produce a distinct semibold outline")
	glyph_cache_before := engine.glyph_cache_misses
	_, _, regular_glyph_ok := alicorn.text_engine_glyph(&engine, font_weight_glyph, 18, font_weight=alicorn.FONT_WEIGHT_REGULAR)
	_, _, semibold_glyph_ok := alicorn.text_engine_glyph(&engine, font_weight_glyph, 18, font_weight=alicorn.FONT_WEIGHT_SEMIBOLD)
	expect(state, regular_glyph_ok && semibold_glyph_ok, "regular and semibold glyphs must rasterize")
	expect(state, engine.glyph_cache_misses >= glyph_cache_before+2, "glyph cache identity must distinguish font weights")
	fallback_generation := engine.font_generation
	fallback_loaded := alicorn.text_engine_load_fallback_font_role(&engine, .UI, TEST_MONO_FONT_DATA)
	expect(state, fallback_loaded && engine.fallback_font_loaded, "optional UI fallback face must load and remain independently owned")
	expect(state, engine.font_generation > fallback_generation, "loading a fallback face must invalidate retained font resources")
}

test_runa_feature_tags :: proc(state: ^Test_State) {
	engine := alicorn.new_text_engine("runa-feature-tags-test", allocator=context.allocator)
	defer alicorn.text_engine_destroy(&engine)
	expect(state, alicorn.text_engine_load_font_role(&engine, .Monospace, TEST_MONO_FONT_DATA), "bundled monospace font must load for feature-tag integration")
	if !engine.monospace_font_loaded { return }

	expect(state, runa.font_has_feature(&engine.monospace_font, "zero"), "Runa should report the bundled monospace face's OpenType zero feature")
	plain := make([dynamic]runa.Shaped_Glyph, 0, context.temp_allocator)
	zeroed := make([dynamic]runa.Shaped_Glyph, 0, context.temp_allocator)
	ligatures_off := make([dynamic]runa.Shaped_Glyph, 0, context.temp_allocator)
	runa.shape_text(&engine.monospace_font, "0", 16, &plain)
	runa.shape_text(&engine.monospace_font, "0", 16, &zeroed, features=[]runa.Feature_Setting{runa.feature("zero")})
	// This public convenience is intentionally a sliceable @(rodata) array.
	runa.shape_text(&engine.monospace_font, "0", 16, &ligatures_off, features=runa.NO_LIGATURES[:])
	expect(state, len(plain) == 1 && len(zeroed) == 1 && len(ligatures_off) == 1, "feature-tag shaping and the NO_LIGATURES slice should produce ordinary glyph runs")
	if len(plain) == 1 && len(zeroed) == 1 {
		expect(state, plain[0].glyph_id != zeroed[0].glyph_id, "the zero feature should select the bundled face's slashed-zero glyph")
	}
}

render_style_spanned_text :: proc(rt: ^alicorn.Runtime, spans: []alicorn.Text_Style_Span) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "text style span regression")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="text-style-root")
	id := alicorn.text_ex(&ui, "Alicorn", S_ROOT, key="styled", explicit_key=true, font=.Monospace)
	_ = alicorn.text_style_spans(&ui, id, spans)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

test_text_typography_spans :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 100})
	defer alicorn.destroy_runtime(&rt)
	expect(state, alicorn.text_engine_load_font(&rt.text_engine, TEST_UI_FONT_DATA), "typography test UI font must load")
	expect(state, alicorn.text_engine_load_font_role(&rt.text_engine, .Monospace, TEST_MONO_FONT_DATA), "typography test mono font must load")
	expect(state, alicorn.text_engine_load_italic_font_role(&rt.text_engine, .UI, TEST_UI_ITALIC_FONT_DATA), "authentic UI italic face must load")
	expect(state, alicorn.text_engine_load_italic_font_role(&rt.text_engine, .Monospace, TEST_MONO_ITALIC_FONT_DATA), "authentic monospace italic face must load")

	regular_id := render_style_spanned_text(&rt, nil)
	regular_node, regular_found := rt.nodes[regular_id]
	expect(state, regular_found && regular_node != nil && regular_node.text_run_valid, "unspanned monospace text must shape before style changes")
	regular_width := regular_node.text_run.width if regular_found && regular_node != nil else 0
	regular_height := regular_node.text_run.height if regular_found && regular_node != nil else 0
	regular_generation := regular_node.text_run_generation if regular_found && regular_node != nil else 0

	styles := []alicorn.Text_Style_Span{{
		start=0, end=len("Alicorn"),
		font_weight=alicorn.FONT_WEIGHT_BOLD, font_weight_set=true,
		italic=true, italic_set=true,
	}}
	styled_id := render_style_spanned_text(&rt, styles)
	styled_node, styled_found := rt.nodes[styled_id]
	expect(state, styled_id == regular_id && styled_found && styled_node != nil, "typography changes must retain text-node identity")
	if styled_found && styled_node != nil {
		expect(state, len(styled_node.text_style_spans) == 1, "runtime must retain the active typography span")
		expect(state, styled_node.text_run_valid && styled_node.text_run_generation > regular_generation, "typography span changes must rebuild the shaped text product")
		if styled_node.text_run_valid {
			expect(state, len(styled_node.text_run.glyphs) == len("Alicorn"), "test word must produce one glyph per ASCII character")
			for glyph in styled_node.text_run.glyphs {
				expect(state, glyph.italic, "styled glyphs must select the genuine italic face")
				expect(state, glyph.font_weight == alicorn.FONT_WEIGHT_BOLD, "styled glyphs must retain their shaping weight for rasterization")
			}
			// The bundled Mono variants are expected to preserve editor columns.
			// This assertion tests the real bundled faces rather than making it an
			// invariant of Text_Style_Span, whose contract allows metric changes.
			expect(state, abs(styled_node.text_run.width-regular_width) < 0.01, "bundled mono bold-italic advances must preserve logical column geometry")
			expect(state, abs(styled_node.text_run.height-regular_height) < 0.01, "bundled mono italic metrics must preserve editor row height")
			caret := alicorn.text_run_caret_geometry(&styled_node.text_run, alicorn.Text_Position{len("Alicorn"), .Trailing})
			expect(state, caret.valid && abs(caret.rect.x-styled_node.text_run.width) < 0.01, "caret geometry must follow the actual styled run advances")

			misses_before := rt.text_engine.glyph_cache_misses
			glyph_id := styled_node.text_run.glyphs[0].glyph_id
			_, _, upright_ok := alicorn.text_engine_glyph(&rt.text_engine, glyph_id, 16, font_role=.Monospace, font_weight=alicorn.FONT_WEIGHT_BOLD)
			_, _, italic_ok := alicorn.text_engine_glyph(&rt.text_engine, glyph_id, 16, font_role=.Monospace, font_weight=alicorn.FONT_WEIGHT_BOLD, italic=true)
			expect(state, upright_ok && italic_ok && rt.text_engine.glyph_cache_misses >= misses_before+2, "glyph raster resources must distinguish italic face and weight from upright glyphs")
		}
	}
	clamped_styles := []alicorn.Text_Style_Span{{start=0, end=len("Alicorn"), font_weight=900, font_weight_set=true}}
	clamped_run, clamped_ok := alicorn.text_run_build(&rt.text_engine, "Alicorn", 16, allocator=context.allocator, font_role=.Monospace, text_style_spans=clamped_styles)
	if clamped_ok {
		defer alicorn.text_run_destroy(&clamped_run)
		for glyph in clamped_run.glyphs {
			expect(state, glyph.font_weight == rt.text_engine.monospace_font_weight_axis.max_value, "out-of-range span weight must clamp identically for shaping and rasterization")
		}
	}
	expect(state, clamped_ok, "out-of-range typography weight must still shape at the supported face limit")
	control_styles := []alicorn.Text_Style_Span{{start=3, end=4, italic=true, italic_set=true}}
	control_run, control_ok := alicorn.text_run_build(&rt.text_engine, "A\r\nB", 16, allocator=context.allocator, font_role=.Monospace, text_style_spans=control_styles)
	if control_ok {
		defer alicorn.text_run_destroy(&control_run)
		styled_b, plain_a := false, false
		for glyph in control_run.glyphs {
			if glyph.cluster_start == 3 { styled_b = glyph.italic }
			if glyph.cluster_start == 0 { plain_a = !glyph.italic }
		}
		expect(state, styled_b && plain_a, "source typography ranges must map through CRLF normalization to the correct glyphs")
	}
	expect(state, control_ok, "typography spans over normalized source controls must still shape")

	// Runa is public to runtime consumers: reject a style boundary in the
	// middle of a multibyte codepoint instead of silently dropping its style.
	bad_span := []runa.Font_Style_Span{{start=1, end=2, variation_tag=alicorn.FONT_WEIGHT_AXIS_TAG, variation_value=alicorn.FONT_WEIGHT_BOLD, variation_set=true}}
	bad_opts := runa.Paragraph_Opts{fonts=runa.Font_Stack{&rt.text_engine.monospace_font}, size=16, font_style_spans=bad_span}
	bad_lines, bad_err := runa.layout_paragraph("éx", bad_opts, &rt.text_engine.cache, allocator=context.allocator)
	expect(state, bad_err == .Invalid_Table && len(bad_lines) == 0, "Runa must reject typography spans that split a UTF-8 codepoint")
}

test_public_monospace_font_role :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	ui, build := alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="font-role-root")
		id := alicorn.text(&ui, "source", font=.Monospace)
		field_id := alicorn.text_field(&ui, "editable source", font=.Monospace)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
		node, found := rt.nodes[id]
		expect(state, found && node != nil && node.font == .Monospace, "public text API must retain the requested monospace role")
		field, field_found := rt.nodes[field_id]
		expect(state, field_found && field != nil && field.font == .Monospace, "public text-field API must retain the requested monospace role")
	} else {
		expect(state, false, "font-role description frame must build")
	}
	alicorn.destroy_runtime(&rt)
}

test_retained_text_weight :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	expect(state, alicorn.text_engine_load_font(&rt.text_engine, TEST_UI_FONT_DATA), "retained-weight test font must load")
	regular_id := render_weighted_text(&rt, alicorn.FONT_WEIGHT_REGULAR)
	regular_node, regular_found := rt.nodes[regular_id]
	expect(state, regular_found && regular_node != nil && regular_node.text_run_valid, "regular text style must create a retained text product")
	regular_measure := rt.measure_states[regular_id]
	regular_measure_misses := rt.stats.measure_cache_misses
	regular_run_generation := regular_node.text_run_generation if regular_found && regular_node != nil else 0
	semibold_id := render_weighted_text(&rt, alicorn.FONT_WEIGHT_SEMIBOLD)
	semibold_node, semibold_found := rt.nodes[semibold_id]
	expect(state, semibold_id == regular_id, "changing weight must preserve retained text identity")
	expect(state, semibold_found && semibold_node != nil && semibold_node.text_style.font_weight == alicorn.FONT_WEIGHT_SEMIBOLD, "retained node must adopt its new typography style")
	if semibold_found && semibold_node != nil {
		expect(state, semibold_node.text_run_valid && semibold_node.text_run.font_weight == alicorn.FONT_WEIGHT_SEMIBOLD, "weight changes must rebuild the text product with the selected instance")
		semibold_measure := rt.measure_states[semibold_id]
		expect(state, semibold_measure.input_revision > regular_measure.input_revision &&
			rt.stats.measure_cache_misses > regular_measure_misses,
			"weight changes must invalidate the local measurement cache without changing layout-description inputs")
		expect(state, semibold_node.text_run_generation > regular_run_generation, "weight changes must advance retained text generation")
	}
}

test_retained_text_product_lifetime :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	id := render_text_field(&rt, "retained")
	node, found := rt.nodes[id]
	expect(state, found && node != nil, "text field must create a retained node")
	if found && node != nil {
		// A real GPU/native run is populated only when a font provider is
		// configured. This sentinel exercises the ownership boundary: changing
		// the retained text must invalidate and destroy the node-owned product.
		node.text_run_valid = true
	}
	changed_id := render_text_field(&rt, "changed")
	expect(state, changed_id == id, "text changes must preserve text-field identity")
	if node, ok := rt.nodes[id]; ok {
		expect(state, !node.text_run_valid, "changed text must invalidate the retained text product")
	}
	alicorn.destroy_runtime(&rt)
}

test_runtime_edit_invalidates_text_product :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	id := render_text_field(&rt, "hello")
	node, found := rt.nodes[id]
	if found && node != nil {
		// Model the run that a configured text provider would have built. This
		// test deliberately does not depend on a host font being installed in
		// headless CI.
		node.text_run.value, _ = strings.clone("hello")
		node.text_run_valid = true
		old_generation := node.text_run_generation
		alicorn.set_text_caret(&rt, id, 3)
		change := alicorn.process_text_edit(&rt, id, alicorn.Text_Edit{.Backspace, ""})
		expect(state, change.changed && change.text == "helo", "runtime backspace must return the edited application value")
		expect(state, !node.text_run_valid, "runtime text mutation must invalidate the retained text run immediately")
		expect(state, node.text_run_generation > old_generation, "runtime text mutation must advance text-run generation")
		// Simulate the direct-style application echoing Text_Change.text on the
		// next frame. The retained identity survives, but the old run must not.
		render_text_field(&rt, change.text)
		expect(state, rt.nodes[id].text == "helo", "application echo must preserve the edited retained value")
		expect(state, !rt.nodes[id].text_run_valid, "application echo must not resurrect the previous text run")
		if len(change.text) > 0 { delete(change.text) }
	}
	alicorn.destroy_runtime(&rt)
}

render_gpu_surface :: proc(rt: ^alicorn.Runtime, show: bool) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test GPU surface description")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="surface-root")
	id: alicorn.Node_ID = 0
	if show {
		id = alicorn.gpu_surface_ex(&ui, "waveform", alicorn.Rect{10, 12, 240, 80}, 480, 160, 2, source=S_SURFACE)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

render_geometry_surface :: proc(rt: ^alicorn.Runtime, show: bool, interaction := alicorn.GPU_Surface_Interaction.Inert) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "test retained geometry surface description")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin_ex(&ui, .Root, S_ROOT, label="geometry-root")
	id: alicorn.Node_ID = 0
	if show {
		id = alicorn.gpu_geometry_surface(
			&ui,
			"dag",
			alicorn.layout_style(grow=1, clip=true),
			2,
			interaction,
		)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

test_gpu_surface_contract :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 160})
	id := render_gpu_surface(&rt, true)
	ctx, ok := alicorn.gpu_surface_context(&rt, id)
	expect(state, ok, "GPU surface handle must resolve to an active retained node")
	expect(state, ok && ctx.logical_bounds.w == 240 && ctx.logical_bounds.h == 80, "surface context must retain laid-out logical bounds")
	expect(state, ok && ctx.pixel_width == 480 && ctx.pixel_height == 160 && ctx.dpi_scale == 2, "surface context must retain physical extent and DPI")
	expect(state, ok && ctx.clip.w == 240 && ctx.clip.h == 80, "surface context must expose an effective clip bounded to the surface")
	alicorn.frame_submission_succeeded(&rt)
	expect(state, !alicorn.frame_needs_submission(&rt), "initial surface description must be acknowledged only after a successful submission")
	samples := []f32{0.1, 0.4, 0.8, 0.2}
	before := rt.stats
	expect(state, alicorn.gpu_surface_update(&rt, id, samples[:]), "ordinary surface update must assign its own revision")
	expect(state, !rt.invalidated && alicorn.gpu_surface_needs_frame(&rt), "surface update must wake composition without invalidating the procedural root")
	expect(state, u64(rt.nodes[id].surface_payload_revision) == 1 && len(rt.nodes[id].surface_samples) == 4 && rt.nodes[id].surface_samples[2] == 0.8, "surface samples must be copied into retained runtime storage")
	_, build := alicorn.begin_frame(&rt)
	expect(state, !build, "surface-only update must not execute the application description")
	expect(state, rt.stats.frames_built == before.frames_built && rt.stats.reconcile_nodes_visited == before.reconcile_nodes_visited && rt.stats.layout_nodes_visited == before.layout_nodes_visited && rt.stats.paint_nodes_visited == before.paint_nodes_visited, "surface-only update must leave ordinary frame work untouched")
	alicorn.gpu_surface_frame_consumed(&rt)
	expect(state, !alicorn.gpu_surface_needs_frame(&rt), "successful surface submission must consume the pending frame")
	alicorn.frame_submission_succeeded(&rt)
	expect(state, !alicorn.frame_needs_submission(&rt), "successful surface submission must acknowledge the presentation revision")
	// A later root wake with the same description must not roll back the
	// independently updated retained surface revision or its copied samples.
	render_gpu_surface(&rt, true)
	expect(state, u64(rt.nodes[id].surface_payload_revision) == 1 && len(rt.nodes[id].surface_samples) == 4, "ordinary root rebuild must preserve the last valid payload")
	expect(state, alicorn.gpu_surface_clear(&rt, id), "explicit clear must remove retained waveform data")
	expect(state, len(rt.nodes[id].surface_samples) == 0 && u64(rt.nodes[id].surface_payload_revision) == 2, "clear must advance the payload revision and leave no samples")
	expect(state, alicorn.gpu_surface_needs_frame(&rt), "explicit clear must request a presentation")
	alicorn.gpu_surface_frame_consumed(&rt)
	expect(state, !alicorn.gpu_surface_clear(&rt, id), "clearing an already-empty payload must be a no-op")
	render_gpu_surface(&rt, false)
	expect(state, !alicorn.gpu_surface_update(&rt, id, samples[:]), "retired surface handles must reject updates")
	expect(state, rt.focused == 0 && len(rt.nodes) == 1, "surface removal must retire its retained node")
	alicorn.destroy_runtime(&rt)
}

test_gpu_surface_versioned_updates_are_monotonic :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 160})
	id := render_gpu_surface(&rt, true)
	first := []f32{0.2, 0.4}
	stale := []f32{0.9, 0.9}
	expect(state, alicorn.gpu_surface_update_versioned(&rt, id, alicorn.GPU_Surface_Update_Revision(5), first[:]), "a newer versioned waveform payload must be accepted")
	expect(state, !alicorn.gpu_surface_update_versioned(&rt, id, alicorn.GPU_Surface_Update_Revision(5), stale[:]), "an equal versioned waveform payload must be rejected")
	expect(state, !alicorn.gpu_surface_update_versioned(&rt, id, alicorn.GPU_Surface_Update_Revision(4), stale[:]), "an older versioned waveform payload must be rejected")
	expect(state, rt.nodes[id].surface_samples[0] == 0.2 && u64(rt.nodes[id].surface_payload_revision) == 5, "stale waveform payloads must leave the current complete data untouched")
	expect(state, rt.stats.surface_stale_update_rejections == 2, "equal and stale waveform updates must be observable")
	expect(state, alicorn.gpu_surface_update(&rt, id, stale[:]), "ordinary updates must continue after versioned updates")
	expect(state, u64(rt.nodes[id].surface_payload_revision) == 6 && rt.nodes[id].surface_samples[0] == 0.9, "ordinary update revision must advance beyond the retained version")
	alicorn.destroy_runtime(&rt)
}

test_gpu_geometry_surface_contract :: proc(state: ^Test_State) {
	stats := alicorn.Runtime_Allocation_Stats{}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 160}, alicorn.Runtime_Config{
		persistent_allocator = context.allocator,
		scratch_backing_allocator = context.allocator,
		trace_capacity = 32,
		allocation_stats = &stats,
	})
	id := render_geometry_surface(&rt, true)
	ctx, ok := alicorn.gpu_surface_context(&rt, id)
	expect(state, ok && ctx.logical_bounds.w == 320 && ctx.logical_bounds.h == 160, "geometry surface bounds must come from flex layout")
	expect(state, ok && ctx.pixel_width == 640 && ctx.pixel_height == 320 && ctx.dpi_scale == 2, "geometry surface pixel extent must derive from resolved layout bounds and DPI")
	expect(state, ok && ctx.clip.w == 320 && ctx.clip.h == 160, "geometry surface must expose Alicorn's effective layout clip")

	segments := [1]alicorn.GPU_Surface_Line_Segment{{
		start={4, 6}, end={44, 26}, thickness=2, color={0.2, 0.8, 1, 1},
	}}
	circles := [1]alicorn.GPU_Surface_Filled_Circle{{center={44, 26}, radius=5, color={1, 0.4, 0.1, 1}}}
	expect(state, alicorn.gpu_surface_update_geometry(&rt, id, segments[:], circles[:]), "retained geometry update must succeed")
	node := rt.nodes[id]
	expect(state, node.surface_geometry_active && u64(node.surface_payload_revision) == 1, "geometry update must switch the retained payload and assign a revision")
	expect(state, len(node.surface_segments) == 1 && len(node.surface_circles) == 1, "typed segments and circles must be retained")
	segments[0].start.x = 999
	circles[0].radius = 999
	expect(state, node.surface_segments[0].start.x == 4 && node.surface_circles[0].radius == 5, "runtime must copy geometry instead of retaining application slices")
	expect(state, !alicorn.gpu_surface_update_geometry_versioned(&rt, id, alicorn.GPU_Surface_Update_Revision(1), segments[:], circles[:]), "equal versioned geometry revisions must be rejected")
	expect(state, alicorn.gpu_surface_needs_frame(&rt), "geometry update must request presentation")
	updates_before := rt.stats.surface_geometry_updates
	too_many: [1366]alicorn.GPU_Surface_Line_Segment
	expect(state, !alicorn.gpu_surface_update_geometry(&rt, id, too_many[:], nil), "geometry exceeding the shared 8192-vertex budget must be rejected")
	expect(state, rt.stats.surface_geometry_overflow_rejections == 1 && rt.stats.surface_geometry_updates == updates_before, "overflow rejection must be observable without counting as an update")
	expect(state, u64(node.surface_payload_revision) == 1 && len(node.surface_segments) == 1 && len(node.surface_circles) == 1, "overflow rejection must preserve the prior complete geometry revision")
	invalid := [1]alicorn.GPU_Surface_Line_Segment{{start={0, 0}, end={1, 1}, thickness=0, color={1, 1, 1, 1}}}
	expect(state, !alicorn.gpu_surface_update_geometry(&rt, id, invalid[:], nil), "non-positive segment thickness must be rejected")
	expect(state, u64(node.surface_payload_revision) == 1, "invalid geometry must not advance or replace the retained revision")

	max_segments: [1365]alicorn.GPU_Surface_Line_Segment
	for &segment, i in max_segments {
		segment = alicorn.GPU_Surface_Line_Segment{start={f32(i), 0}, end={f32(i), 1}, thickness=1, color={0.5, 0.5, 0.5, 1}}
	}
	expect(state, alicorn.gpu_surface_update_geometry(&rt, id, max_segments[:], nil), "geometry fitting the exact public primitive budget must be accepted")
	expect(state, len(node.surface_segments) == 1365 && len(node.surface_circles) == 0, "accepted capacity-boundary geometry must remain complete")
	expect(state, !alicorn.gpu_surface_update_geometry_versioned(&rt, id, alicorn.GPU_Surface_Update_Revision(3), max_segments[:], circles[:]), "circle tessellation vertices must be included in overflow checks")
	expect(state, rt.stats.surface_geometry_overflow_rejections == 2 && u64(node.surface_payload_revision) == 2 && len(node.surface_segments) == 1365, "circle overflow must preserve the complete prior geometry")
	live_with_geometry := stats.persistent_requested_bytes_live

	// Payload lifetime is independent of the procedural description, so an
	// ordinary root wake must not erase the last valid geometry update.
	render_geometry_surface(&rt, true)
	expect(state, node.surface_geometry_active && u64(node.surface_payload_revision) == 2 && len(node.surface_segments) == 1365, "ordinary root rebuild must preserve explicit geometry data")
	expect(state, !alicorn.gpu_surface_update_geometry_versioned(&rt, id, alicorn.GPU_Surface_Update_Revision(1), segments[:], circles[:]), "older versioned updates must be rejected")
	expect(state, rt.stats.surface_stale_update_rejections == 2, "equal and stale versioned updates must be observable")
	expect(state, alicorn.gpu_surface_clear(&rt, id), "geometry surface must explicitly clear its payload")
	expect(state, node.surface_geometry_active && len(node.surface_segments) == 0 && len(node.surface_circles) == 0, "clear must keep the declared geometry kind while removing primitives")
	expect(state, rt.stats.surface_clear_count == 1, "explicit payload clear must be observable")
	render_geometry_surface(&rt, false)
	expect(state, !alicorn.gpu_surface_update_geometry(&rt, id, nil, nil), "retired geometry handles must reject updates")
	expect(state, len(rt.nodes) == 1, "geometry removal must retire the retained node and its arrays")
	expect(state, stats.persistent_requested_bytes_live < live_with_geometry, "retiring the surface must release retained segment/circle storage")
	alicorn.destroy_runtime(&rt)
	expect(state, stats.persistent_requested_bytes_live == 0, "runtime destruction must release all retained geometry storage")
}

test_gpu_geometry_surface_is_inert_by_default :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 160})
	id := render_geometry_surface(&rt, true)
	node := rt.nodes[id]
	rt.invalidated = false
	frames_before := rt.stats.frames_built
	x := node.bounds.x + node.bounds.w/2
	y := node.bounds.y + node.bounds.h/2
	target := alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=x, y=y})
	expect(state, target == 0 && !node.hovered && !rt.invalidated, "pointer motion over a decorative GPU surface must not create retained hover state")
	target = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=x, y=y, button=1})
	expect(state, target == 0, "a GPU surface must not participate in hit testing by default")
	expect(state, rt.captured_node == 0 && rt.focused == 0, "a decorative GPU surface must not capture the pointer or take focus")
	expect(state, !rt.invalidated, "pressing a decorative GPU surface must not invalidate the application description")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=x, y=y, button=1})
	expect(state, !rt.invalidated && rt.stats.frames_built == frames_before, "clicking a decorative GPU surface must not rebuild the ordinary application UI")
	alicorn.destroy_runtime(&rt)

	interactive_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 160})
	interactive_id := render_geometry_surface(&interactive_rt, true, .Pointer)
	interactive_node := interactive_rt.nodes[interactive_id]
	interactive_target := alicorn.process_pointer(&interactive_rt, alicorn.Pointer_Event{
		kind=.Down,
		x=interactive_node.bounds.x+interactive_node.bounds.w/2,
		y=interactive_node.bounds.y+interactive_node.bounds.h/2,
		button=1,
	})
	expect(state, interactive_target == interactive_id && interactive_rt.captured_node == interactive_id, "pointer-interactive GPU surfaces must opt in to hit testing and capture")
	alicorn.destroy_runtime(&interactive_rt)
}

test_retained_scroll_region :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 160})
	defer alicorn.destroy_runtime(&rt)
	alicorn.invalidate_root(&rt, "scroll region test")
	ui, build := alicorn.begin_frame(&rt)
	expect(state, build, "scroll region test builds an initial description")
	if build {
		alicorn.container_begin(&ui, .Root, label="scroll-root")
		region := alicorn.scroll_region_begin(&ui, key=alicorn.key_string("items"), viewport_height=60, content_height=400, line_height=20, style=alicorn.layout_style(.Column, -1, 60, 0, -1, 0, -1, 0, 0, 0, .Stretch, true))
		metrics := alicorn.virtual_list_metrics(20, region.offset_y, region.viewport_height, 20)
		alicorn.container_begin(&ui, .Virtual_List, label="items", style=alicorn.layout_style(.Column, -1, 60, 0, -1, 0, -1, 0, 0, 0, .Stretch, true), scroll_offset_y=metrics.offset_y, layout_scroll_offset_y=metrics.leading_offset_y)
		for i := metrics.first; i < metrics.last; i += 1 {
			_ = alicorn.button(&ui, fmt.tprintf("item %d", i), key=alicorn.key_u64(u64(i)), style=alicorn.layout_style(.Row, -1, 20, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
		}
		alicorn.container_end(&ui)
		alicorn.scroll_region_end(&ui)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
	}
	region_id: alicorn.Node_ID = 0
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok && node.kind == .Scroll_Region { region_id = id; break }
	}
	expect(state, region_id != 0, "scroll region retains a stable node")
	if region_id != 0 {
		node := rt.nodes[region_id]
		expect(state, len(node.paint) == 0, "transparent scroll region emits no background paint")
		handled_precise := alicorn.process_scroll(&rt, alicorn.Scroll_Event{delta_y=-0.1, ticks_y=-1, x=node.bounds.x+4, y=node.bounds.y+4})
		expect(state, handled_precise, "precise wheel input is claimed by the retained region")
		expect(state, alicorn.scroll_region_offset(&rt, region_id) == 2, "precise delta remains authoritative over accumulated ticks")
		_ = alicorn.scroll_region_set_offset(&rt, region_id, 0)
		handled := alicorn.process_scroll(&rt, alicorn.Scroll_Event{delta_y=-1, x=node.bounds.x+4, y=node.bounds.y+4})
		expect(state, handled, "wheel input is claimed by the retained region under the pointer")
		expect(state, alicorn.scroll_region_offset(&rt, region_id) == 20, "wheel input advances the region by its line height")
	}
}

render_high_level_virtual_list :: proc(rt: ^alicorn.Runtime, keys: []u64) -> (list_id: alicorn.Node_ID, ids: map[u64]alicorn.Node_ID) {
	ids = make(map[u64]alicorn.Node_ID)
	alicorn.invalidate_root(rt, "high-level virtual list test")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="high-level-list-root", style=alicorn.layout_style(clip=true))
	list := alicorn.virtual_list_begin(
		&ui,
		len(keys),
		20,
		key=alicorn.key_string("items"),
		style=alicorn.layout_style(height=60),
	)
	list_id = list.scroll.id
	for position := list.first; position < list.last; position += 1 {
		key := keys[position]
		if alicorn.component_begin(&ui, alicorn.key_u64(key)) {
			ids[key] = alicorn.text(&ui, fmt.tprintf("item %d", key), style=alicorn.layout_style(height=20))
			alicorn.component_end(&ui)
		}
	}
	alicorn.virtual_list_end(&ui, list)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

test_high_level_virtual_list_and_style_defaults :: proc(state: ^Test_State) {
	style := alicorn.layout_style(.Row, width=100, height=30, grow=1, padding=4, gap=8, clip=true)
	expect(state, style.direction == .Row && style.width == 100 && style.height == 30, "layout_style names the ordinary row dimensions")
	expect(state, style.min_width == 0 && style.max_width == -1 && style.min_height == 0 && style.max_height == -1, "layout_style preserves default constraints")
	expect(state, style.grow == 1 && style.padding == 4 && style.gap == 8 && style.align == .Stretch && style.clip, "layout_style preserves named layout behavior")

	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	keys_a := []u64{10, 20, 30, 40, 50, 60, 70, 80}
	_, ids_a := render_high_level_virtual_list(&rt, keys_a)
	list_id := alicorn.Node_ID(0)
	for id, node in rt.nodes {
		if node.kind == .Scroll_Region && node.label == "virtual-list" { list_id = id; break }
	}
	expect(state, list_id != 0, "high-level virtual list retains a scroll region")
	expect(state, len(ids_a) <= 4, "high-level virtual list realizes only the visible row frontier")
	if list_id != 0 {
		node := rt.nodes[list_id]
		expect(state, node.scroll_content_height == 160 && node.scroll_viewport_height == 60, "high-level virtual list owns content and viewport geometry")
		content_id := alicorn.Node_ID(0)
		for id, child in rt.nodes {
			if child.parent == list_id && child.kind == .Virtual_List { content_id = id; break }
		}
		expect(state, content_id != 0, "high-level virtual list retains its content viewport")
		if content_id != 0 {
			content := rt.nodes[content_id]
			expect(state, content.bounds.h == node.scroll_viewport_height, "virtual content height matches the resolved viewport")
			expect(state, content.clip.h == node.scroll_viewport_height, "virtual content clip covers the resolved viewport")
		}
		if text_id, ok := ids_a[u64(10)]; ok {
			row := rt.nodes[text_id]
			expect(state, row.bounds.h == 20, "fixed-height virtual row keeps its requested height")
			expect(state, row.clip.h == node.scroll_viewport_height, "virtual row clip is not reduced to the intrinsic fallback height")
		}
		expect(state, alicorn.virtual_list_ensure_visible(&rt, list_id, 6), "high-level virtual list can ensure a logical row is visible")
		expect(state, alicorn.scroll_region_offset(&rt, list_id) == 80, "ensure-visible uses retained row geometry")
	}
	keys_b := []u64{40, 30, 20, 10, 50, 60, 70, 80}
	_, ids_b := render_high_level_virtual_list(&rt, keys_b)
	for key, id in ids_b {
		if old, ok := ids_a[key]; ok {
			expect(state, old == id, "logical keys preserve retained row identity under reorder")
		}
	}
}

test_variable_virtual_list_metrics :: proc(state: ^Test_State) {
	index: alicorn.Virtual_List_Height_Index
	initialized := alicorn.virtual_list_height_index_init(&index, 100, 22, context.allocator)
	defer alicorn.virtual_list_height_index_destroy(&index)
	expect(state, initialized, "variable virtual list initializes from a fixed estimate")
	_ = alicorn.virtual_list_height_index_set_height(&index, 1, 66)
	_ = alicorn.virtual_list_height_index_set_height(&index, 4, 44)
	metrics := alicorn.virtual_list_variable_metrics(&index, 24, 44)
	expect(state, index.total_height == 2_266, "sparse measured heights adjust total scroll extent")
	expect(state, metrics.first == 1 && metrics.last == 2, "fractional viewport maps to the one expanded logical row it intersects")
	expect(state, abs(metrics.leading_offset_y-2) < 0.01, "variable list retains the fractional offset into its first measured row")
	expect(state, alicorn.virtual_list_height_index_item_top(&index, 4) == 132, "prefix geometry includes earlier expanded rows")
	metrics = alicorn.virtual_list_variable_metrics(&index, 90, 30)
	expect(state, metrics.first == 2 && metrics.last == 4, "range calculation crosses the boundary after an expanded row")
	_ = alicorn.virtual_list_height_index_set_height(&index, 1, 22)
	expect(state, index.total_height == 2_222, "returning a measured row to its estimate removes its sparse override")
	_ = alicorn.virtual_list_height_index_set_count(&index, 3)
	expect(state, index.total_height == 66, "shrinking item count retires out-of-range measurements")

	alicorn.virtual_list_height_index_destroy(&index)
	_ = alicorn.virtual_list_height_index_init(&index, 10, 10, context.allocator)
	_ = alicorn.virtual_list_height_index_set_height(&index, 2, 20)
	_ = alicorn.virtual_list_height_index_set_height(&index, 7, 30)
	expect(state,
		alicorn.virtual_list_height_index_apply_edit(&index, 3, 2, 4, 12),
		"inserting logical rows shifts later sparse measurements")
	expect(state,
		alicorn.virtual_list_height_index_item_height(&index, 2) == 20 &&
		alicorn.virtual_list_height_index_item_height(&index, 7) == 10 &&
		alicorn.virtual_list_height_index_item_height(&index, 9) == 30,
		"an edit drops replaced row heights and shifts unaffected later rows")
	expect(state, index.total_height == 150, "insertion reflows total sparse-list geometry")
	expect(state,
		!alicorn.virtual_list_height_index_apply_edit(&index, 1, 1, 0, 12),
		"inconsistent resulting item counts are rejected without changing the index")
	expect(state, index.item_count == 12 && alicorn.virtual_list_height_index_item_height(&index, 9) == 30,
		"rejected height-index edits are transactional")
	expect(state,
		alicorn.virtual_list_height_index_apply_edit(&index, 1, 4, 1, 9),
		"deleting logical rows shifts later sparse measurements")
	expect(state,
		alicorn.virtual_list_height_index_item_height(&index, 6) == 30 && index.total_height == 110,
		"deletion preserves only unaffected measurements at their new logical indexes")
	expect(state,
		alicorn.virtual_list_height_index_item_at(&index, 69) == 6 &&
		alicorn.virtual_list_height_index_item_at(&index, 110) == 8,
		"content-space lookup resolves variable rows and clamps to the last logical item")
}

render_both_scroll :: proc(rt: ^alicorn.Runtime) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "both-axis scroll test")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin(&ui, .Root, label="both-axis-scroll-root", style=alicorn.layout_style(.Column, -1, -1, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	region := alicorn.scroll_region_begin(&ui, key=alicorn.key_string("both-axis"), viewport_width=100, content_width=500, line_width=10, viewport_height=60, content_height=400, line_height=20, style=alicorn.layout_style(.Column, 100, 60, 0, -1, 0, -1, 0, 0, 0, .Stretch, true), axes=.Both, axis_behavior=.Auto_Lock)
	alicorn.container_begin(&ui, .Virtual_List, label="both-axis-content", style=alicorn.layout_style(.Column, 500, 400, 0, -1, 0, -1, 0, 0, 0, .Stretch, true), layout_scroll_offset_y=region.offset_y, layout_scroll_offset_x=region.offset_x)
	alicorn.text(&ui, "two dimensional content", style=alicorn.layout_style(.Row, 500, 400, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	alicorn.container_end(&ui)
	alicorn.scroll_region_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return region.id
}

render_scroll_pair :: proc(rt: ^alicorn.Runtime, viewport_height: f32) -> [2]alicorn.Node_ID {
	ids: [2]alicorn.Node_ID
	alicorn.invalidate_root(rt, "scroll pair test")
	ui, build := alicorn.begin_frame(rt)
	if !build { return ids }
	alicorn.container_begin(&ui, .Root, label="scroll-pair-root", style=alicorn.layout_style(.Row, -1, -1, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	left := alicorn.scroll_region_begin(&ui, key=alicorn.key_string("left"), viewport_height=viewport_height, content_height=400, line_height=20, style=alicorn.layout_style(.Column, 100, viewport_height, 0, -1, 0, -1, 0, 0, 0, .Stretch, true))
	ids[0] = left.id
	alicorn.scroll_region_end(&ui)
	right := alicorn.scroll_region_begin(&ui, key=alicorn.key_string("right"), viewport_height=viewport_height, content_height=400, line_height=20, style=alicorn.layout_style(.Column, 100, viewport_height, 0, -1, 0, -1, 0, 0, 0, .Stretch, true))
	ids[1] = right.id
	alicorn.scroll_region_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return ids
}

render_horizontal_scroll :: proc(rt: ^alicorn.Runtime, viewport_width: f32) -> alicorn.Node_ID {
	alicorn.invalidate_root(rt, "horizontal scroll test")
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin(&ui, .Root, label="horizontal-scroll-root", style=alicorn.layout_style(.Column, -1, -1, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	region := alicorn.scroll_region_begin(
		&ui,
		key=alicorn.key_string("horizontal"),
		viewport_width=viewport_width,
		content_width=500,
		line_width=10,
		viewport_height=60,
		content_height=60,
		style=alicorn.layout_style(.Column, viewport_width, 60, 0, -1, 0, -1, 0, 0, 0, .Stretch, true),
		axes=.Horizontal,
	)
	id := region.id
	alicorn.container_begin(&ui, .Virtual_List, label="horizontal-content", style=alicorn.layout_style(.Column, 500, 60, 0, -1, 0, -1, 0, 0, 0, .Stretch, true), layout_scroll_offset_x=region.offset_x)
	alicorn.text(&ui, "a very long line that must remain wider than the viewport", style=alicorn.layout_style(.Row, 500, 60, 0, -1, 0, -1, 0, 0, 0, .Stretch, false))
	alicorn.container_end(&ui)
	alicorn.scroll_region_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return id
}

test_scroll_region_routing_and_clamp :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	ids := render_scroll_pair(&rt, 60)
	left := rt.nodes[ids[0]]
	right := rt.nodes[ids[1]]
	left_before := alicorn.scroll_region_offset(&rt, ids[0])
	right_before := alicorn.scroll_region_offset(&rt, ids[1])
	expect(state, alicorn.process_scroll(&rt, alicorn.Scroll_Event{delta_y=-1, x=left.bounds.x+4, y=left.bounds.y+4}), "left region claims wheel input")
	expect(state, alicorn.scroll_region_offset(&rt, ids[0]) == left_before+20 && alicorn.scroll_region_offset(&rt, ids[1]) == right_before, "wheel over left changes only left offset")
	expect(state, alicorn.process_scroll(&rt, alicorn.Scroll_Event{delta_y=-1, x=right.bounds.x+4, y=right.bounds.y+4}), "right region claims wheel input")
	expect(state, alicorn.scroll_region_offset(&rt, ids[1]) == right_before+20, "wheel over right changes only right offset")
	expect(state, !alicorn.process_scroll(&rt, alicorn.Scroll_Event{delta_y=-1, x=280, y=20}), "wheel outside regions remains available to the application")
	expect(state, alicorn.scroll_region_set_offset(&rt, ids[0], 999), "scroll region accepts a changed programmatic offset")
	expect(state, alicorn.scroll_region_offset(&rt, ids[0]) == 340, "scroll region clamps to content minus viewport")
	_ = alicorn.scroll_region_set_offset(&rt, ids[0], -1)
	expect(state, alicorn.scroll_region_offset(&rt, ids[0]) == 0, "scroll region clamps negative offsets")
	ids = render_scroll_pair(&rt, 100)
	expect(state, alicorn.scroll_region_set_offset(&rt, ids[0], 999), "resized scroll region accepts a new offset")
	expect(state, alicorn.scroll_region_offset(&rt, ids[0]) == 300, "resized viewport recomputes the maximum offset")
	horizontal := render_horizontal_scroll(&rt, 100)
	horizontal_node := rt.nodes[horizontal]
	expect(state, alicorn.process_scroll(&rt, alicorn.Scroll_Event{delta_x=-1, x=horizontal_node.bounds.x+4, y=horizontal_node.bounds.y+4}), "horizontal region claims horizontal wheel input")
	expect(state, alicorn.scroll_region_offset_x(&rt, horizontal) == 10, "horizontal wheel changes the retained x offset")
	expect(state, alicorn.scroll_region_set_offset_x(&rt, horizontal, 999), "horizontal region accepts a changed programmatic offset")
	expect(state, alicorn.scroll_region_offset_x(&rt, horizontal) == 400, "horizontal region clamps to content minus viewport")
	_ = render_horizontal_scroll(&rt, 100)
	expect(state, alicorn.scroll_region_offset_x(&rt, horizontal) == 400, "horizontal offset survives the rebuild triggered by scrolling")
	both := render_both_scroll(&rt)
	both_node := rt.nodes[both]
	expect(state, alicorn.process_scroll(&rt, alicorn.Scroll_Event{delta_x=-1, delta_y=-1, x=both_node.bounds.x+4, y=both_node.bounds.y+4}), "two-axis region claims diagonal wheel input")
	expect(state, alicorn.scroll_region_offset(&rt, both) == 20 && alicorn.scroll_region_offset_x(&rt, both) == 0, "auto-lock keeps an equal diagonal gesture on one axis")
}

render_scrollbar_fixture :: proc(
	rt: ^alicorn.Runtime,
	content_width, content_height: f32,
	axes: alicorn.Scroll_Axes,
	policy := alicorn.Scrollbar_Policy.Auto,
	outer_width: f32 = 100,
	outer_height: f32 = 60,
	text_owner := false,
	invalidate := true,
) -> (id: alicorn.Node_ID, handle: alicorn.Scroll_Region_Handle) {
	if invalidate { alicorn.invalidate_root(rt, "scrollbar fixture") }
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="scrollbar-root", style=alicorn.layout_style())
	handle = alicorn.scroll_region_begin(
		&ui,
		key=alicorn.key_string("scrollbar-region"),
		viewport_width=outer_width,
		viewport_height=outer_height,
		content_width=content_width,
		content_height=content_height,
		style=alicorn.layout_style(width=outer_width, height=outer_height, clip=true),
		axes=axes,
		scrollbars=policy,
		focusable=text_owner,
	)
	id = handle.id
	if text_owner { _ = alicorn.text_input_target(&ui, id) }
	alicorn.container_begin(&ui, .Virtual_List, label="scrollbar-content", style=alicorn.layout_style(width=content_width, height=content_height, clip=true))
	alicorn.text(&ui, "retained scroll content", style=alicorn.layout_style(width=content_width, height=24))
	alicorn.container_end(&ui)
	alicorn.scroll_region_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

settle_scrollbar_fixture :: proc(
	rt: ^alicorn.Runtime,
	content_width, content_height: f32,
	axes: alicorn.Scroll_Axes,
	policy := alicorn.Scrollbar_Policy.Auto,
	outer_width: f32 = 100,
	outer_height: f32 = 60,
	text_owner := false,
) {
	for pass in 0..<4 {
		if !rt.invalidated { return }
		_, _ = render_scrollbar_fixture(
			rt, content_width, content_height, axes, policy,
			outer_width, outer_height, text_owner, invalidate=false,
		)
	}
}

Modal_Scrollbar_Test_Nodes :: struct {
	workspace:    alicorn.Node_ID,
	overlay:      alicorn.Node_ID,
	modal_panel:  alicorn.Node_ID,
	modal_scroll: alicorn.Node_ID,
	modal_inner_scroll: alicorn.Node_ID,
	modal_text:   alicorn.Node_ID,
	modal_sibling: alicorn.Node_ID,
}

render_modal_scrollbar_fixture :: proc(rt: ^alicorn.Runtime) -> Modal_Scrollbar_Test_Nodes {
	result: Modal_Scrollbar_Test_Nodes
	alicorn.invalidate_root(rt, "modal scrollbar composition fixture")
	ui, build := alicorn.begin_frame(rt)
	if !build { return result }
	alicorn.container_begin(&ui, .Root, label="modal-scrollbar-workspace", style=alicorn.layout_style())
	workspace := alicorn.scroll_region_begin(
		&ui,
		key=alicorn.key_string("workspace-scroll"),
		viewport_width=100,
		viewport_height=120,
		content_width=100,
		content_height=600,
		style=alicorn.layout_style(width=100, height=120, clip=true),
		axes=.Vertical,
		label="workspace-scroll-region",
	)
	result.workspace = workspace.id
	alicorn.container_begin(&ui, .Virtual_List, label="workspace-scroll-content", style=alicorn.layout_style(width=100, height=600, clip=true))
	alicorn.text(&ui, "Workspace row", style=alicorn.layout_style(.Row, height=24))
	alicorn.container_end(&ui)
	alicorn.scroll_region_end(&ui)
	alicorn.container_end(&ui)

	result.overlay = alicorn.modal_overlay_begin(
		&ui,
		alicorn.key_string("scrollbar-overlay"),
		style=alicorn.layout_style(.Column, align=.Center, clip=true),
	)
	result.modal_panel = alicorn.container_begin(
		&ui,
		.Container,
		label="scrollbar-modal-panel",
		style=alicorn.layout_style(width=240, height=170, padding=8, gap=4, clip=true),
		color=alicorn.Color{0.06, 0.08, 0.12, 1},
	)
	alicorn.text(&ui, "Commands", style=alicorn.layout_style(.Row, height=20))
	modal_scroll := alicorn.scroll_region_begin(
		&ui,
		key=alicorn.key_string("modal-scroll"),
		viewport_width=120,
		viewport_height=100,
		content_width=120,
		content_height=500,
		style=alicorn.layout_style(width=120, height=100, clip=true),
		axes=.Vertical,
		label="modal-scroll-region",
	)
	result.modal_scroll = modal_scroll.id
	alicorn.container_begin(&ui, .Virtual_List, label="modal-scroll-content", style=alicorn.layout_style(width=120, height=500, clip=true))
	modal_inner_scroll := alicorn.scroll_region_begin(
		&ui,
		key=alicorn.key_string("modal-inner-scroll"),
		viewport_width=60,
		viewport_height=60,
		content_width=60,
		content_height=300,
		style=alicorn.layout_style(width=60, height=60, clip=true),
		axes=.Vertical,
		label="modal-inner-scroll-region",
	)
	result.modal_inner_scroll = modal_inner_scroll.id
	alicorn.container_begin(&ui, .Virtual_List, label="modal-inner-scroll-content", style=alicorn.layout_style(width=60, height=300, clip=true))
	result.modal_text = alicorn.text(&ui, "Modal command row", style=alicorn.layout_style(.Row, height=24))
	alicorn.container_end(&ui)
	alicorn.scroll_region_end(&ui)
	alicorn.container_end(&ui)
	alicorn.scroll_region_end(&ui)
	result.modal_sibling, _ = alicorn.button_ex(&ui, "After the list", style=alicorn.layout_style(.Row, width=120, height=24))
	alicorn.container_end(&ui)
	alicorn.modal_overlay_end(&ui)
	alicorn.end_frame(&ui)
	return result
}

test_modal_scrollbar_composition :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	nodes := render_modal_scrollbar_fixture(&rt)
	expect(state, nodes.workspace != 0 && nodes.overlay != 0 && nodes.modal_panel != 0 && nodes.modal_scroll != 0 && nodes.modal_inner_scroll != 0 && nodes.modal_text != 0 && nodes.modal_sibling != 0,
		"workspace and modal scroll regions should both be retained")
	if nodes.workspace == 0 || nodes.overlay == 0 || nodes.modal_panel == 0 || nodes.modal_scroll == 0 || nodes.modal_inner_scroll == 0 || nodes.modal_text == 0 || nodes.modal_sibling == 0 { return }

	workspace_bar_index, backdrop_index := -1, -1
	modal_panel_index := -1
	modal_text_index, modal_inner_bar_index, modal_bar_index := -1, -1, -1
	modal_sibling_index := -1
	for command, index in rt.display {
		if command.owner == nodes.workspace && command.bounds == rt.nodes[nodes.workspace].scrollbar_vertical_track && workspace_bar_index < 0 {
			workspace_bar_index = index
		}
		if command.owner == nodes.overlay && alicorn.paint_command_is_surface(command) && command.bounds == rt.nodes[nodes.overlay].bounds {
			backdrop_index = index
		}
		if command.owner == nodes.modal_panel && alicorn.paint_command_is_surface(command) && command.bounds == rt.nodes[nodes.modal_panel].bounds {
			modal_panel_index = index
		}
		if command.owner == nodes.modal_text && alicorn.paint_command_is_text(command) {
			modal_text_index = index
		}
		if command.owner == nodes.modal_inner_scroll && command.bounds == rt.nodes[nodes.modal_inner_scroll].scrollbar_vertical_track && modal_inner_bar_index < 0 {
			modal_inner_bar_index = index
		}
		if command.owner == nodes.modal_scroll && command.bounds == rt.nodes[nodes.modal_scroll].scrollbar_vertical_track && modal_bar_index < 0 {
			modal_bar_index = index
		}
		if command.owner == nodes.modal_sibling && alicorn.paint_command_is_surface(command) && command.bounds == rt.nodes[nodes.modal_sibling].bounds && modal_sibling_index < 0 {
			modal_sibling_index = index
		}
	}
	expect(state, workspace_bar_index >= 0 && backdrop_index > workspace_bar_index && modal_panel_index > backdrop_index,
		"workspace scrollbar must compose below the modal backdrop and panel")
	expect(state, modal_text_index >= 0 && modal_inner_bar_index > modal_text_index && modal_bar_index > modal_inner_bar_index,
		"nested scrollbars must compose after their own content and in subtree order")
	expect(state, modal_sibling_index > modal_bar_index,
		"later modal siblings must compose above preceding scroll-region chrome")

	workspace := rt.nodes[nodes.workspace]
	hidden_x := workspace.scrollbar_vertical_track.x+workspace.scrollbar_vertical_track.w/2
	hidden_y := workspace.scrollbar_vertical_track.y+workspace.scrollbar_vertical_track.h/2
	target := alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=hidden_x, y=hidden_y, button=1})
	expect(state, target == nodes.overlay && rt.scrollbar_drag_node != nodes.workspace,
		"pointer input over a covered workspace scrollbar must be consumed by the modal layer")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=hidden_x, y=hidden_y, button=1})

	modal := rt.nodes[nodes.modal_scroll]
	modal_track := modal.scrollbar_vertical_track
	modal_x := modal_track.x+modal_track.w/2
	modal_y := modal_track.y+modal_track.h-1
	target = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=modal_x, y=modal_y, button=1})
	expect(state, target == nodes.modal_scroll && alicorn.scroll_region_offset(&rt, nodes.modal_scroll) > 0,
		"modal-owned scrollbar must remain interactive above modal content")
}

test_scrollbar_layout_projection :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)

	id, handle := render_scrollbar_fixture(&rt, 100, 200, .Vertical)
	node := rt.nodes[id]
	expect(state, handle.vertical_bar_visible && !handle.horizontal_bar_visible, "Auto shows only the overflowing enabled axis")
	expect(state, handle.viewport_width == 88 && handle.viewport_height == 60, "vertical solid bar reserves width in the handle before virtualizing")
	expect(state, node.scroll_viewport_bounds.w == 88 && node.scroll_viewport_bounds.h == 60, "resolved viewport excludes reserved vertical bar")
	expect(state, node.scrollbar_vertical_track.h == 60 && node.scrollbar_vertical_thumb.h >= alicorn.SCROLLBAR_MIN_THUMB, "vertical bar has a persistent usable thumb")
	content_id := node.children[0]
	content := rt.nodes[content_id]
	expect(state, content.clip.w == node.scroll_viewport_bounds.w && content.clip.h == node.scroll_viewport_bounds.h, "scroll content clip matches effective viewport")

	// Horizontal overflow reserves the bottom strip, which makes the height
	// overflow and therefore requires the vertical strip too.
	id, handle = render_scrollbar_fixture(&rt, 101, 55, .Both)
	node = rt.nodes[id]
	expect(state, handle.horizontal_bar_visible && handle.vertical_bar_visible, "cross-axis overflow is solved to a stable two-bar layout")
	expect(state, handle.viewport_width == 88 && handle.viewport_height == 48, "both bars reserve their solid corner from the effective viewport")
	expect(state, node.scrollbar_vertical_track.h == 48 && node.scrollbar_horizontal_track.w == 88, "both scrollbar tracks stop before the shared corner")
	corner_found := false
	for command in rt.display {
		if command.owner == id && alicorn.paint_command_is_surface(command) && command.bounds.x == node.scrollbar_vertical_track.x && command.bounds.y == node.scrollbar_horizontal_track.y {
			corner_found = command.bounds.w == alicorn.SCROLLBAR_THICKNESS && command.bounds.h == alicorn.SCROLLBAR_THICKNESS
		}
	}
	expect(state, corner_found, "two-axis bars retain an explicitly painted shared corner")
	expect(state, node.scrollbar_vertical_thumb.h >= alicorn.SCROLLBAR_MIN_THUMB && node.scrollbar_horizontal_thumb.w >= alicorn.SCROLLBAR_MIN_THUMB, "both axes enforce the minimum usable thumb")
	expect(state, node.scrollbar_vertical_thumb.h <= node.scrollbar_vertical_track.h && node.scrollbar_horizontal_thumb.w <= node.scrollbar_horizontal_track.w, "minimum thumb never exceeds a short track")

	text_index, bar_index := -1, -1
	for command, i in rt.display {
		if alicorn.paint_command_is_text(command) && command.owner != id { text_index = i }
		if command.owner == id && alicorn.paint_command_is_surface(command) &&
			(command.bounds == node.scrollbar_vertical_track || command.bounds == node.scrollbar_vertical_thumb ||
			 command.bounds == node.scrollbar_horizontal_track || command.bounds == node.scrollbar_horizontal_thumb) && bar_index < 0 {
			bar_index = i
		}
	}
	expect(state, text_index >= 0 && bar_index > text_index, "scrollbar display commands are composed after content and remain visible")

	id, handle = render_scrollbar_fixture(&rt, 99, 59, .Both)
	node = rt.nodes[id]
	expect(state, !handle.horizontal_bar_visible && !handle.vertical_bar_visible, "Auto hides bars when content fits the base viewport")
	for command in rt.display {
		if command.owner == id {
			expect(state, command.bounds != node.scrollbar_vertical_track && command.bounds != node.scrollbar_vertical_thumb &&
				command.bounds != node.scrollbar_horizontal_track && command.bounds != node.scrollbar_horizontal_thumb,
				"hidden Auto bars emit no geometry")
		}
	}

	id, handle = render_scrollbar_fixture(&rt, 10, 10, .Both, .Always)
	expect(state, handle.horizontal_bar_visible && handle.vertical_bar_visible, "Always displays enabled bars even when content fits")
	expect(state, handle.max_scroll_x == 0 && handle.max_scroll_y == 0, "Always bars with fitting content remain non-scrollable")

	// The high-level virtual list must use the reserved content viewport while
	// it chooses its realized row interval, including the cross-axis case.
	alicorn.invalidate_root(&rt, "scrollbar virtual list projection")
	ui, build := alicorn.begin_frame(&rt)
	list: alicorn.Virtual_List_Handle
	if build {
		alicorn.container_begin(&ui, .Root, label="scrollbar-vlist-root")
		list = alicorn.virtual_list_begin(
			&ui, 100, 2,
			key=alicorn.key_string("scrollbar-vlist"),
			style=alicorn.layout_style(width=100, height=60),
			content_width=101,
			axes=.Both,
		)
		alicorn.virtual_list_end(&ui, list)
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
	}
	expect(state, list.scroll.viewport_width == 88 && list.scroll.viewport_height == 48, "virtual_list_begin returns the effective reserved viewport")
	expect(state, list.last-list.first <= 25, "virtual list realization is bounded by its effective content viewport")

	id, handle = render_scrollbar_fixture(&rt, 80, 45, .Both, .Auto, 70, 40)
	expect(state, handle.horizontal_bar_visible && handle.vertical_bar_visible, "small viewport activates both auto bars")
	_ = alicorn.scroll_region_set_offset(&rt, id, 999)
	_ = alicorn.scroll_region_set_offset_x(&rt, id, 999)
	id, handle = render_scrollbar_fixture(&rt, 80, 45, .Both, .Auto, 100, 60)
	node = rt.nodes[id]
	expect(state, !handle.horizontal_bar_visible && !handle.vertical_bar_visible, "resizing larger removes bars once content fits")
	expect(state, alicorn.scroll_region_offset(&rt, id) == 0 && alicorn.scroll_region_offset_x(&rt, id) == 0, "resize reclamps both retained offsets to the new maxima")
	expect(state, node.scroll_viewport_bounds.w == 100 && node.scroll_viewport_bounds.h == 60, "resized effective viewport returns all formerly reserved space")
	id, handle = render_scrollbar_fixture(&rt, 100, 100, .Both, .Auto, 8, 8)
	node = rt.nodes[id]
	expect(state, handle.viewport_width == 0 && handle.viewport_height == 0, "tiny two-axis viewport retains zero effective dimensions without negative geometry")
	_ = alicorn.scroll_region_set_offset(&rt, id, 999)
	expect(state, alicorn.scroll_region_offset(&rt, id) == 100, "zero-sized resolved viewport still clamps against its true maximum")
}

test_scrollbar_interaction :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	id, _ := render_scrollbar_fixture(&rt, 100, 600, .Vertical)
	node := rt.nodes[id]
	track := node.scrollbar_vertical_track
	thumb := node.scrollbar_vertical_thumb
	expect(state, alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=track.x+track.w/2, y=track.y+track.h-1, button=1}) == id, "vertical track click is claimed by the scroll region")
	expect(state, alicorn.scroll_region_offset(&rt, id) == node.scroll_viewport_height, "vertical track click pages by one effective viewport")

	// Build a fresh geometry at the top before testing pointer capture.
	_, _ = render_scrollbar_fixture(&rt, 100, 600, .Vertical)
	node = rt.nodes[id]
	thumb = node.scrollbar_vertical_thumb
	start_x, start_y := thumb.x+thumb.w/2, thumb.y+thumb.h/2
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=start_x, y=start_y, button=1})
	expect(state, rt.scrollbar_drag_node == id && rt.captured_node == id, "thumb down captures the retained scroll region")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=start_x, y=500, button=0})
	expect(state, alicorn.scroll_region_offset(&rt, id) == node.scroll_content_height-node.scroll_viewport_height, "captured vertical drag outside the track clamps to the end")
	expect(state, alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Cancel}) == 0, "pointer cancellation is handled without a target")
	expect(state, rt.scrollbar_drag_node == 0 && rt.captured_node == 0, "focus-loss cancellation clears both retained capture states")
	before := alicorn.scroll_region_offset(&rt, id)
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=start_x, y=0, button=0})
	expect(state, alicorn.scroll_region_offset(&rt, id) == before, "motion after focus-loss cancellation cannot continue dragging")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=start_x, y=500, button=1})
	expect(state, rt.scrollbar_drag_node == 0 && rt.captured_node == 0, "pointer release outside the bar ends capture")
	before = alicorn.scroll_region_offset(&rt, id)
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=start_x, y=0, button=0})
	expect(state, alicorn.scroll_region_offset(&rt, id) == before, "moves after outside release do not continue the drag")
	_ = alicorn.scroll_region_set_offset(&rt, id, 0)
	_, _ = render_scrollbar_fixture(&rt, 100, 600, .Vertical)
	node = rt.nodes[id]
	thumb = node.scrollbar_vertical_thumb
	start_x, start_y = thumb.x+thumb.w/2, thumb.y+thumb.h/2
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=start_x, y=start_y, button=1})
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=start_x, y=500, button=0})
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=start_x, y=500, button=1})
	expect(state, rt.scrollbar_drag_node == 0 && rt.captured_node == 0, "outside pointer-up releases an active drag capture")
	expect(state, alicorn.scroll_region_offset(&rt, id) == node.scroll_content_height-node.scroll_viewport_height, "drag position remains clamped after outside release")

	id, _ = render_scrollbar_fixture(&rt, 500, 55, .Both)
	node = rt.nodes[id]
	track_x, thumb_x := node.scrollbar_horizontal_track, node.scrollbar_horizontal_thumb
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=track_x.x+track_x.w-1, y=track_x.y+track_x.h/2, button=1})
	expect(state, alicorn.scroll_region_offset_x(&rt, id) == node.scroll_viewport_width, "horizontal track click pages by one effective viewport")
	_, _ = render_scrollbar_fixture(&rt, 500, 55, .Both)
	node = rt.nodes[id]
	thumb_x = node.scrollbar_horizontal_thumb
	start_x, start_y = thumb_x.x+thumb_x.w/2, thumb_x.y+thumb_x.h/2
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=start_x, y=start_y, button=1})
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=500, y=start_y, button=0})
	expect(state, alicorn.scroll_region_offset_x(&rt, id) == node.scroll_content_width-node.scroll_viewport_width, "captured horizontal drag clamps to the end")
	alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=500, y=start_y, button=1})
	expect(state, rt.scrollbar_drag_node == 0, "horizontal drag capture releases outside the window")
}

test_pointer_motion_hover_work :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	id, _ := render_scrollbar_fixture(&rt, 100, 600, .Vertical, .Always, 100, 60, text_owner=true)
	settle_scrollbar_fixture(&rt, 100, 600, .Vertical, .Always, 100, 60, text_owner=true)
	expect(state, rt.nodes[id].text_input_target && rt.nodes[id].focusable,
		"editor-like scroll owner remains a focusable text-input hit target")
	alicorn.frame_submission_succeeded(&rt)

	owner := rt.nodes[id]
	x, y := owner.bounds.x+12, owner.bounds.y+12
	revision_before_entry := rt.presentation_revision
	expect(state, alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=x, y=y, button=0}) == id,
		"pointer motion enters the generic text-input owner")
	expect(state, rt.stats.hover_target_transitions == 1 && alicorn.presentation_needs_frame(&rt),
		"entering the generic target produces one hover transition and one pending presentation")
	ui, ready := alicorn.begin_presentation_frame(&rt)
	expect(state, ready, "generic target entry flushes its retained presentation")
	if ready { alicorn.end_presentation_frame(&ui) }
	expect(state, rt.presentation_revision == revision_before_entry+1,
		"generic target entry resolves as one retained presentation revision")
	alicorn.frame_submission_succeeded(&rt)
	builds := rt.stats.frames_built
	revision := rt.presentation_revision
	paints := rt.stats.paint_nodes_visited
	compositions := rt.stats.composition_nodes_visited
	transitions := rt.stats.hover_target_transitions
	submissions := rt.stats.gpu_submits
	for i := 0; i < 8; i += 1 {
		_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=x+f32(i+1), y=y+f32(i+1), button=0})
	}
	expect(state, rt.stats.pointer_events == 9, "every ordinary move remains observable host input")
	expect(state, rt.last_hovered == id && rt.stats.hover_target_transitions == transitions,
		"movement inside an unchanged editor target has no further hover transition")
	expect(state, rt.stats.frames_built == builds, "ordinary editor pointer motion does not rebuild the application")
	expect(state, rt.presentation_revision == revision && !alicorn.presentation_needs_frame(&rt),
		"ordinary editor pointer motion requests no retained presentation")
	expect(state, rt.stats.paint_nodes_visited == paints && rt.stats.composition_nodes_visited == compositions,
		"ordinary editor pointer motion visits neither paint nor composition stages")
	expect(state, !alicorn.frame_needs_submission(&rt) && rt.stats.gpu_submits == submissions,
		"ordinary editor pointer motion leaves no GPU submission pending")

	// The scrollbar strip is not an editor hit target. Crossing its edge may
	// produce one transition; repeated motion within the strip should be inert.
	bar := rt.nodes[id].scrollbar_vertical_track
	bar_x, bar_y := bar.x+bar.w/2, bar.y+bar.h/2
	expect(state, alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=bar_x, y=bar_y, button=0}) == 0,
		"scrollbar track boundary is not reported as the editor owner")
	expect(state, rt.stats.hover_target_transitions == transitions+1 && alicorn.presentation_needs_frame(&rt),
		"crossing to the scrollbar causes only one target transition")
	revision_before_scrollbar := rt.presentation_revision
	ui, ready = alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	expect(state, rt.presentation_revision == revision_before_scrollbar+1,
		"leaving the generic owner for the scrollbar resolves as one presentation")
	alicorn.frame_submission_succeeded(&rt)
	revision = rt.presentation_revision
	paints = rt.stats.paint_nodes_visited
	compositions = rt.stats.composition_nodes_visited
	for i := 0; i < 4; i += 1 {
		_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=bar_x, y=bar_y+f32(i+1), button=0})
	}
	expect(state, rt.stats.hover_target_transitions == transitions+1 && rt.presentation_revision == revision,
		"motion within the scrollbar boundary does not repeatedly present")
	expect(state, rt.stats.paint_nodes_visited == paints && rt.stats.composition_nodes_visited == compositions,
		"unchanged scrollbar-boundary motion performs no paint/composition work")

	button_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&button_rt)
	button_id, _ := render_canonical_button(&button_rt)
	alicorn.frame_submission_succeeded(&button_rt)
	button := button_rt.nodes[button_id]
	button_x, button_y := button.bounds.x+button.bounds.w/2, button.bounds.y+button.bounds.h/2
	_ = alicorn.process_pointer(&button_rt, alicorn.Pointer_Event{kind=.Move, x=button_x, y=button_y, button=0})
	ui, ready = alicorn.begin_presentation_frame(&button_rt)
	expect(state, ready && button_rt.nodes[button_id].hovered,
		"hover-painted button receives its retained hover presentation")
	if ready { alicorn.end_presentation_frame(&ui) }
	alicorn.frame_submission_succeeded(&button_rt)
	button_builds := button_rt.stats.frames_built
	button_revision := button_rt.presentation_revision
	button_transitions := button_rt.stats.hover_target_transitions
	button_paints := button_rt.stats.paint_nodes_visited
	_ = alicorn.process_pointer(&button_rt, alicorn.Pointer_Event{kind=.Move, x=button_x+1, y=button_y+1, button=0})
	expect(state, button_rt.stats.hover_target_transitions == button_transitions &&
		button_rt.presentation_revision == button_revision && button_rt.stats.paint_nodes_visited == button_paints,
		"motion within one hover-painted control does not repaint repeatedly")
	_ = alicorn.process_pointer(&button_rt, alicorn.Pointer_Event{kind=.Move, x=300, y=110, button=0})
	ui, ready = alicorn.begin_presentation_frame(&button_rt)
	expect(state, ready && !button_rt.nodes[button_id].hovered && button_rt.stats.frames_built == button_builds,
		"leaving a hover-painted control is retained-only work, not an application rebuild")
	if ready { alicorn.end_presentation_frame(&ui) }

	drag_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&drag_rt)
	drag_id, _ := render_scrollbar_fixture(&drag_rt, 100, 600, .Vertical, .Always, 100, 60, text_owner=true)
	settle_scrollbar_fixture(&drag_rt, 100, 600, .Vertical, .Always, 100, 60, text_owner=true)
	drag_node := drag_rt.nodes[drag_id]
	drag_x, drag_y := drag_node.bounds.x+12, drag_node.bounds.y+12
	_ = alicorn.process_pointer(&drag_rt, alicorn.Pointer_Event{kind=.Down, x=drag_x, y=drag_y, button=1})
	_, _ = render_scrollbar_fixture(&drag_rt, 100, 600, .Vertical, .Always, 100, 60, text_owner=true)
	settle_scrollbar_fixture(&drag_rt, 100, 600, .Vertical, .Always, 100, 60, text_owner=true)
	alicorn.frame_submission_succeeded(&drag_rt)
	_ = alicorn.process_pointer(&drag_rt, alicorn.Pointer_Event{kind=.Move, x=drag_x, y=drag_y, button=0})
	ui, ready = alicorn.begin_presentation_frame(&drag_rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	alicorn.frame_submission_succeeded(&drag_rt)
	drag_builds := drag_rt.stats.frames_built
	drag_revision := drag_rt.presentation_revision
	drag_paints := drag_rt.stats.paint_nodes_visited
	drag_compositions := drag_rt.stats.composition_nodes_visited
	drag_transitions := drag_rt.stats.hover_target_transitions
	for i := 0; i < 5; i += 1 {
		_ = alicorn.process_pointer(&drag_rt, alicorn.Pointer_Event{kind=.Move, x=drag_x+f32(i+1), y=drag_y, button=0})
	}
	expect(state, drag_rt.captured_node == drag_id && drag_rt.last_hovered == drag_id,
		"editor pointer capture survives motion during a selection drag")
	expect(state, drag_rt.stats.hover_target_transitions == drag_transitions && drag_rt.stats.frames_built == drag_builds,
		"captured movement within the editor does not trigger repeated hover or app work")
	expect(state, drag_rt.presentation_revision == drag_revision && drag_rt.stats.paint_nodes_visited == drag_paints &&
		drag_rt.stats.composition_nodes_visited == drag_compositions && !alicorn.frame_needs_submission(&drag_rt),
		"captured movement within the editor does not schedule presentation/GPU work")
	_ = alicorn.process_pointer(&drag_rt, alicorn.Pointer_Event{kind=.Move, x=280, y=110, button=0})
	expect(state, drag_rt.captured_node == drag_id && drag_rt.stats.hover_target_transitions == drag_transitions+1,
		"capture remains stable across one pointer-target exit")
}

Split_Test_Nodes :: struct {
	split: alicorn.Split_Handle,
	first: alicorn.Node_ID,
	divider: alicorn.Node_ID,
	second: alicorn.Node_ID,
}

render_split_test :: proc(rt: ^alicorn.Runtime, axis: alicorn.Split_Axis, initial, min_first, min_second: f32) -> Split_Test_Nodes {
	result: Split_Test_Nodes
	alicorn.invalidate_root(rt, "split test render")
	ui, build := alicorn.begin_frame(rt)
	if !build { return result }
	alicorn.container_begin(&ui, .Root, label="split-root", style=alicorn.layout_style(direction=.Column, grow=1, clip=true))
	result.split = alicorn.split_begin(&ui, key=alicorn.key_string("main-split"), axis=axis, initial=initial, min_first=min_first, min_second=min_second)
	result.first = alicorn.split_first_begin(&ui, result.split)
	alicorn.text(&ui, "first pane")
	alicorn.split_first_end(&ui, result.split)
	result.divider = alicorn.split_divider(&ui, result.split)
	result.second = alicorn.split_second_begin(&ui, result.split)
	alicorn.text(&ui, "second pane")
	alicorn.split_second_end(&ui, result.split)
	alicorn.split_end(&ui, result.split)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return result
}

render_nested_split_test :: proc(rt: ^alicorn.Runtime) -> (outer, inner: alicorn.Split_Handle, outer_divider, inner_divider: alicorn.Node_ID) {
	alicorn.invalidate_root(rt, "nested split test render")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="nested-split-root", style=alicorn.layout_style(direction=.Column, grow=1, clip=true))
	outer = alicorn.split_begin(&ui, key=alicorn.key_string("outer"), axis=.Horizontal, initial=210, min_first=100, min_second=180)
	_ = alicorn.split_first_begin(&ui, outer)
	alicorn.text(&ui, "left")
	alicorn.split_first_end(&ui, outer)
	outer_divider = alicorn.split_divider(&ui, outer)
	_ = alicorn.split_second_begin(&ui, outer)
	inner = alicorn.split_begin(&ui, key=alicorn.key_string("inner"), axis=.Vertical, initial=90, min_first=40, min_second=40, style=alicorn.layout_style(grow=1, clip=true))
	_ = alicorn.split_first_begin(&ui, inner)
	alicorn.text(&ui, "top")
	alicorn.split_first_end(&ui, inner)
	inner_divider = alicorn.split_divider(&ui, inner)
	_ = alicorn.split_second_begin(&ui, inner)
	alicorn.text(&ui, "bottom")
	alicorn.split_second_end(&ui, inner)
	alicorn.split_end(&ui, inner)
	alicorn.split_second_end(&ui, outer)
	alicorn.split_end(&ui, outer)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return outer, inner, outer_divider, inner_divider
}

Adjacent_Three_Pane_Test_Nodes :: struct {
	outer:         alicorn.Split_Handle,
	inner:         alicorn.Split_Handle,
	outer_divider: alicorn.Node_ID,
	inner_divider: alicorn.Node_ID,
	pane_a:        alicorn.Node_ID,
	pane_b:        alicorn.Node_ID,
	pane_c:        alicorn.Node_ID,
}

render_adjacent_three_pane_test :: proc(rt: ^alicorn.Runtime) -> Adjacent_Three_Pane_Test_Nodes {
	result: Adjacent_Three_Pane_Test_Nodes
	alicorn.invalidate_root(rt, "adjacent three pane split test render")
	ui, build := alicorn.begin_frame(rt)
	if !build { return result }
	alicorn.container_begin(&ui, .Root, label="three-pane-root", style=alicorn.layout_style(direction=.Column, grow=1, clip=true))
	result.outer = alicorn.split_begin(&ui, key=alicorn.key_string("workspace-detail"), axis=.Horizontal, initial=702, min_first=452, min_second=250, style=alicorn.layout_style(.Row, grow=1, clip=true))
	_ = alicorn.split_first_begin(&ui, result.outer)
	result.inner = alicorn.split_begin(&ui, key=alicorn.key_string("sidebar-content"), axis=.Horizontal, initial=300, min_first=150, min_second=200, style=alicorn.layout_style(.Row, grow=1, clip=true))
	result.pane_a = alicorn.split_first_begin(&ui, result.inner)
	alicorn.text(&ui, "pane A")
	alicorn.split_first_end(&ui, result.inner)
	result.inner_divider = alicorn.split_divider(&ui, result.inner)
	result.pane_b = alicorn.split_second_begin(&ui, result.inner)
	alicorn.text(&ui, "pane B")
	alicorn.split_second_end(&ui, result.inner)
	alicorn.split_end(&ui, result.inner)
	alicorn.split_first_end(&ui, result.outer)
	result.outer_divider = alicorn.split_divider(&ui, result.outer)
	result.pane_c = alicorn.split_second_begin(&ui, result.outer)
	alicorn.text(&ui, "pane C")
	alicorn.split_second_end(&ui, result.outer)
	alicorn.split_end(&ui, result.outer)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return result
}

test_adjacent_three_pane_split_redistribution :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 1000, 320})
	defer alicorn.destroy_runtime(&rt)
	nodes := render_adjacent_three_pane_test(&rt)
	a := rt.nodes[nodes.pane_a].bounds.w
	b := rt.nodes[nodes.pane_b].bounds.w
	c := rt.nodes[nodes.pane_c].bounds.w
	expect(state, a == 300 && b == 400 && c == 296, "three-pane adjacent split begins at the expected pane widths")

	inner_handle := rt.nodes[nodes.inner_divider]
	start_x := inner_handle.bounds.x + inner_handle.bounds.w/2
	start_y := inner_handle.bounds.y + 20
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=start_x, y=start_y, button=1})
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=start_x+50, y=start_y, button=0})
	ui, ready := alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	a_after_inner := rt.nodes[nodes.pane_a].bounds.w
	b_after_inner := rt.nodes[nodes.pane_b].bounds.w
	c_after_inner := rt.nodes[nodes.pane_c].bounds.w
	expect(state, a_after_inner == a+50 && b_after_inner == b-50 && c_after_inner == c, "first divider redistributes only pane A and B")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=start_x+50, y=start_y, button=1})

	outer_handle := rt.nodes[nodes.outer_divider]
	start_x = outer_handle.bounds.x + outer_handle.bounds.w/2
	start_y = outer_handle.bounds.y + 20
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=start_x, y=start_y, button=1})
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=start_x+40, y=start_y, button=0})
	ui, ready = alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	a_after_outer := rt.nodes[nodes.pane_a].bounds.w
	b_after_outer := rt.nodes[nodes.pane_b].bounds.w
	c_after_outer := rt.nodes[nodes.pane_c].bounds.w
	expect(state, a_after_outer == a_after_inner && b_after_outer == b_after_inner+40 && c_after_outer == c_after_inner-40, "second divider redistributes only pane B and C")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=start_x+40, y=start_y, button=1})
}

test_retained_split_drag_and_clamp :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 600, 320})
	defer alicorn.destroy_runtime(&rt)
	nodes := render_split_test(&rt, .Horizontal, 200, 150, 200)
	parent := rt.nodes[nodes.split.id]
	handle := rt.nodes[nodes.divider]
	first := rt.nodes[nodes.first]
	second := rt.nodes[nodes.second]
	expect(state, first.bounds.w == 200 && second.bounds.w == 398, "horizontal split allocates preferred first size and remaining second pane")
	expect(state, len(parent.paint) == 0, "structural split emits no background paint")
	expect(state, handle.bounds.w == 2 && handle.hit_bounds.w == 10, "visible split divider stays thin and hit target is expanded")
	// The pointer is just outside the visible two-pixel divider, inside the
	// expanded hit region.
	start_x := handle.bounds.x - 3
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=start_x, y=80, button=1})
	expect(state, rt.captured_node == nodes.divider && parent.split_dragging, "pointer down captures the retained split divider")
	expect(state, !rt.invalidated, "split pointer down does not invalidate the application description")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=999, y=80, button=0})
	expect(state, parent.split_position == 398, "dragging beyond the window clamps to the second-pane minimum")
	expect(state, !rt.invalidated, "split drag moves remain retained presentation work")
	ui, ready := alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	expect(state, first.bounds.w == 398 && second.bounds.w == 200, "retained-only presentation lays out panes during a drag")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=999, y=500, button=1})
	expect(state, rt.captured_node == 0 && !parent.split_dragging, "pointer release outside the window ends the captured drag")
	expect(state, !handle.hovered && rt.last_hovered == 0, "release outside clears the divider hover state")
	expect(state, !rt.invalidated, "split release outside does not trigger app-level pointer handling")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=first.bounds.x+first.bounds.w-3, y=40, button=1})
	rt.viewport.w = 400
	nodes = render_split_test(&rt, .Horizontal, 40, 150, 200)
	parent = rt.nodes[nodes.split.id]
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=500, y=40, button=0})
	expect(state, parent.split_position == 198 && rt.captured_node == nodes.divider, "resize during capture reclamps drag and preserves capture")
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Up, x=500, y=40, button=1})

	rt.viewport.w = 400
	nodes = render_split_test(&rt, .Horizontal, 40, 150, 200)
	parent = rt.nodes[nodes.split.id]
	first = rt.nodes[nodes.first]
	second = rt.nodes[nodes.second]
	expect(state, parent.split_position == 198 && first.bounds.w == 198 && second.bounds.w == 200, "window resize reclamps retained position to pane minima")
	rt.viewport.w = 60
	nodes = render_split_test(&rt, .Horizontal, 40, 150, 200)
	first = rt.nodes[nodes.first]
	second = rt.nodes[nodes.second]
	expect(state, first.bounds.w == 150 && second.bounds.w == 200 && first.bounds.x == 0 && second.clip.w == 60,
		"when pane minima exceed the viewport, Split preserves both hard minima and clips the overflow to the parent")
}

test_split_axis_nested_identity_and_cancel :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 520, 360})
	defer alicorn.destroy_runtime(&rt)
	vertical := render_split_test(&rt, .Vertical, 120, 80, 100)
	expect(state, rt.nodes[vertical.first].bounds.h == 120 && rt.nodes[vertical.second].bounds.h == 238, "vertical split allocates along the y axis")
	outer, inner, outer_divider, inner_divider := render_nested_split_test(&rt)
	expect(state, outer.id != inner.id && outer_divider != inner_divider, "nested split keys retain distinct parent and divider identities")
	rt.nodes[outer.id].split_position = 275
	rt.nodes[inner.id].split_position = 155
	outer2, inner2, outer_divider2, inner_divider2 := render_nested_split_test(&rt)
	expect(state, outer.id == outer2.id && inner.id == inner2.id && outer_divider == outer_divider2 && inner_divider == inner_divider2, "nested split identities survive description rebuild")
	expect(state, rt.nodes[outer.id].split_position == 275 && rt.nodes[inner.id].split_position == 155, "nested split positions persist independently")
	handle := rt.nodes[inner_divider]
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=handle.bounds.x+3, y=handle.bounds.y+1, button=1})
	owner := rt.nodes[inner.id]
	expect(state, owner.split_dragging && rt.captured_node == inner_divider, "nested divider begins its own retained drag")
	alicorn.cancel_pointer_capture(&rt)
	expect(state, rt.captured_node == 0 && !owner.split_dragging && !rt.nodes[inner_divider].pressed, "host capture cancellation clears the active split drag")
}

render_split_virtual_test :: proc(rt: ^alicorn.Runtime, axis := alicorn.Split_Axis.Vertical) -> (divider: alicorn.Node_ID, last: int) {
	alicorn.invalidate_root(rt, "vertical split virtual-list test")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="virtual-split-root", style=alicorn.layout_style(direction=.Column, grow=1, clip=true))
	split := alicorn.split_begin(&ui, key=alicorn.key_string("virtual-split"), axis=axis, initial=120, min_first=60, min_second=60)
	_ = alicorn.split_first_begin(&ui, split)
	list := alicorn.virtual_list_begin(&ui, 100, 20, key=alicorn.key_string("virtual-split-list"), style=alicorn.layout_style(grow=1, clip=true))
	last = list.last
	alicorn.virtual_list_end(&ui, list)
	alicorn.split_first_end(&ui, split)
	divider = alicorn.split_divider(&ui, split)
	_ = alicorn.split_second_begin(&ui, split)
	alicorn.text(&ui, "second pane")
	alicorn.split_second_end(&ui, split)
	alicorn.split_end(&ui, split)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

render_split_geometry_test :: proc(rt: ^alicorn.Runtime) -> (divider, surface: alicorn.Node_ID) {
	alicorn.invalidate_root(rt, "split geometry surface test")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="split-geometry-root", style=alicorn.layout_style(.Row, grow=1, clip=true))
	split := alicorn.split_begin(&ui, key=alicorn.key_string("split-geometry"), axis=.Horizontal, initial=120, min_first=60, min_second=60, style=alicorn.layout_style(grow=1, clip=true))
	alicorn.split_first_begin(&ui, split)
	alicorn.text(&ui, "sidebar")
	alicorn.split_first_end(&ui, split)
	divider = alicorn.split_divider(&ui, split)
	alicorn.split_second_begin(&ui, split)
	surface = alicorn.gpu_geometry_surface(&ui, "resizable-geometry", alicorn.layout_style(grow=1, clip=true))
	alicorn.split_second_end(&ui, split)
	alicorn.split_end(&ui, split)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

test_geometry_surface_resize_invalidation :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 400, 200})
	defer alicorn.destroy_runtime(&rt)
	divider, surface := render_split_geometry_test(&rt)
	before, before_ok := alicorn.gpu_surface_context(&rt, surface)
	expect(state, before_ok && before.logical_bounds.w == 278, "initial split geometry surface resolves its app-authored width")
	segments := [1]alicorn.GPU_Surface_Line_Segment{{start={10, 10}, end={60, 30}, thickness=2, color={0.2, 0.8, 1, 1}}}
	expect(state, alicorn.gpu_surface_update_geometry(&rt, surface, segments[:], nil), "resizable geometry surface accepts its first complete payload")
	payload_revision := rt.nodes[surface].surface_payload_revision
	rt.viewport.w = 500
	divider, surface = render_split_geometry_test(&rt)
	window_resized, window_resize_ok := alicorn.gpu_surface_context(&rt, surface)
	expect(state, window_resize_ok && window_resized.logical_bounds.w == 378, "window resize rebuilds geometry at the new resolved width")
	expect(state, len(rt.nodes[surface].surface_segments) == 1 && rt.nodes[surface].surface_payload_revision == payload_revision, "resize must retain the last complete GPU payload until a replacement is published")
	handle := rt.nodes[divider]
	x, y := handle.bounds.x+handle.bounds.w/2, handle.bounds.y+handle.bounds.h/2
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=x, y=y, button=1})
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=x+40, y=y, button=0})
	ui, ready := alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	after, after_ok := alicorn.gpu_surface_context(&rt, surface)
	expect(state, after_ok && after.logical_bounds.w == 338, "retained splitter drag updates the geometry surface bounds")
	expect(state, rt.invalidated, "geometry surface extent change requests one app description rebuild")
	frames_before_rebuild := rt.stats.frames_built
	_, rebuilt_surface := render_split_geometry_test(&rt)
	expect(state, rt.stats.frames_built == frames_before_rebuild+1, "host can immediately rebuild the app-authored geometry projection after resize")
	rebuilt, rebuilt_ok := alicorn.gpu_surface_context(&rt, rebuilt_surface)
	expect(state, rebuilt_ok && rebuilt.logical_bounds.w == after.logical_bounds.w, "rebuilt geometry surface preserves the resized coordinate space")
	expect(state, !rt.invalidated, "geometry surface resize invalidation is consumed by the rebuilt description")
}

test_split_virtual_viewport_followup :: proc(state: ^Test_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 400, 400})
	defer alicorn.destroy_runtime(&rt)
	divider: alicorn.Node_ID
	before: int
	for _ in 0..<4 {
		divider, before = render_split_virtual_test(&rt)
		if !rt.invalidated { break }
	}
	handle := rt.nodes[divider]
	x, y := handle.bounds.x+10, handle.bounds.y+handle.bounds.h/2
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Down, x=x, y=y, button=1})
	_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=x, y=y+100, button=0})
	expect(state, !rt.invalidated, "vertical split drag remains presentation-local until retained layout resolves")
	ui, ready := alicorn.begin_presentation_frame(&rt)
	if ready { alicorn.end_presentation_frame(&ui) }
	expect(state, rt.invalidated, "changed virtual-list viewport requests one follow-up description")
	_, after := render_split_virtual_test(&rt)
	expect(state, after > before, "follow-up description realizes rows exposed by the taller split pane")

	horizontal_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 400, 400})
	defer alicorn.destroy_runtime(&horizontal_rt)
	horizontal_divider: alicorn.Node_ID
	for _ in 0..<4 {
		horizontal_divider, _ = render_split_virtual_test(&horizontal_rt, .Horizontal)
		if !horizontal_rt.invalidated { break }
	}
	horizontal_handle := horizontal_rt.nodes[horizontal_divider]
	hx, hy := horizontal_handle.bounds.x+horizontal_handle.bounds.w/2, horizontal_handle.bounds.y+10
	_ = alicorn.process_pointer(&horizontal_rt, alicorn.Pointer_Event{kind=.Down, x=hx, y=hy, button=1})
	_ = alicorn.process_pointer(&horizontal_rt, alicorn.Pointer_Event{kind=.Move, x=hx+50, y=hy, button=0})
	horizontal_ui, horizontal_ready := alicorn.begin_presentation_frame(&horizontal_rt)
	if horizontal_ready { alicorn.end_presentation_frame(&horizontal_ui) }
	expect(state, !horizontal_rt.invalidated, "width-only split drag keeps fixed-row virtualization presentation-local")

	test_geometry_surface_resize_invalidation(state)
}

test_runtime_allocator_ownership :: proc(state: ^Test_State) {
	base_allocator := context.allocator
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, base_allocator)
	defer mem.tracking_allocator_destroy(&tracking)

	stats := alicorn.Runtime_Allocation_Stats{}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120}, alicorn.Runtime_Config{
		persistent_allocator = base_allocator,
		scratch_backing_allocator = base_allocator,
		trace_capacity = 32,
		allocation_stats = &stats,
	})
	// Deliberately change the ambient allocator after construction. Runtime
	// allocations and destruction must continue through their captured owners.
	context.allocator = mem.tracking_allocator(&tracking)
	alicorn.invalidate_root(&rt, "allocator ownership test")
	ui, build := alicorn.begin_frame(&rt)
	if build {
		alicorn.container_begin(&ui, .Root, label="allocator-root")
		alicorn.text(&ui, "retained allocation")
		geometry := alicorn.gpu_geometry_surface(&ui, "allocator-surface", alicorn.layout_style(height=24))
		alicorn.container_end(&ui)
		alicorn.end_frame(&ui)
		segment := [1]alicorn.GPU_Surface_Line_Segment{{start={0, 0}, end={10, 10}, thickness=1, color={1, 1, 1, 1}}}
		expect(state, alicorn.gpu_surface_update_geometry(&rt, geometry, segment[:], nil), "geometry backing storage must allocate through the runtime-owned persistent allocator")
	}
	expect(state, len(tracking.allocation_map) == 0, "runtime must not allocate through a later ambient allocator")
	expect(state, stats.persistent_alloc_calls > 0 && stats.persistent_requested_bytes_peak > 0, "persistent requested-byte telemetry must record retained work")
	expect(state, stats.scratch_alloc_calls > 0 && stats.scratch_requested_bytes_peak > 0, "scratch requested-byte telemetry must record frame work")
	expect(state, stats.scratch_resets > 0 && stats.scratch_requested_bytes_epoch > 0, "runtime-owned scratch arena must reset at the frame boundary")
	// Keep the changed ambient allocator active while destroying the runtime.
	alicorn.destroy_runtime(&rt)
	expect(state, len(tracking.allocation_map) == 0, "runtime destruction must release through the original allocator")
	expect(state, stats.persistent_requested_bytes_live == 0, "persistent requested-byte live total must return to zero")
	context.allocator = base_allocator
}

main :: proc() {
	state: Test_State
	test_cpu_paint_reference(&state)
	test_identity_and_ambiguity(&state)
	test_region_diagnostics(&state)
	test_typed_key_variants(&state)
	test_property_sequences(&state)
	test_regions_and_stages(&state)
	test_retained_subtree_reuse(&state)
	test_region_identity_sequences(&state)
	test_focus_and_editing(&state)
	test_keyboard_focus_and_activation(&state)
	test_checkbox_and_slider_controls(&state)
	test_button_states_and_content_layout(&state)
	test_button_label_geometry_stable_across_states(&state)
	test_unicode_editing(&state)
	test_text_commands(&state)
	test_text_input_composition(&state)
	test_generic_text_input_target(&state)
	test_interaction_paint_invalidation(&state)
	test_invalidation_during_description_survives(&state)
	test_interaction_regressions(&state)
	test_shape_pointer_and_accessibility_contract(&state)
	test_disabled_button_semantics(&state)
	test_ergonomic_identity(&state)
	test_structure_layout_invalidation(&state)
	test_virtualization_and_gpu(&state)
	test_virtualized_focus_retirement(&state)
	test_virtualized_activation_is_one_shot(&state)
	test_layout_geometry(&state)
	test_layout_constraints_position_siblings(&state)
	test_text_intrinsic_layout_invalidation(&state)
	test_container_paint_defaults(&state)
	test_presentation_invalidation(&state)
	test_presentation_submission_lifecycle(&state)
	test_text_geometry(&state)
	test_retained_text_interaction(&state)
	test_retained_text_paint_spans(&state)
	test_full_width_wrapped_visual_row_background(&state)
	test_interactive_text_caret_at_end_and_empty_line(&state)
	test_gpu_text_resource_boundary(&state)
	test_multiline_text_controls(&state)
	test_text_ellipsis(&state)
	test_monospace_font_role(&state)
	test_runa_feature_tags(&state)
	test_text_typography_spans(&state)
	test_public_monospace_font_role(&state)
	test_retained_text_weight(&state)
	test_retained_text_product_lifetime(&state)
	test_runtime_edit_invalidates_text_product(&state)
	test_gpu_surface_contract(&state)
	test_gpu_surface_versioned_updates_are_monotonic(&state)
	test_gpu_geometry_surface_contract(&state)
	test_gpu_geometry_surface_is_inert_by_default(&state)
	test_retained_scroll_region(&state)
	test_high_level_virtual_list_and_style_defaults(&state)
	test_variable_virtual_list_metrics(&state)
	test_scroll_region_routing_and_clamp(&state)
	test_scrollbar_layout_projection(&state)
	test_modal_scrollbar_composition(&state)
	test_scrollbar_interaction(&state)
	test_pointer_motion_hover_work(&state)
	test_retained_split_drag_and_clamp(&state)
	test_adjacent_three_pane_split_redistribution(&state)
	test_split_axis_nested_identity_and_cancel(&state)
	test_split_virtual_viewport_followup(&state)
	test_style_environment_local_typography_invalidation(&state)
	test_style_environment_domains_and_density(&state)
	test_style_environment_theme_paint_locality(&state)
	test_style_theme_replace_is_paint_local_and_preserves_state(&state)
	test_style_contract_end_to_end_domains_and_semantic_separation(&state)
	test_runtime_allocator_ownership(&state)
	if state.failures == 0 {
		fmt.println("Alicorn foundation tests: PASS")
		return
	}
	fmt.println("Alicorn foundation tests: FAILURES", state.failures)
	os.exit(1)
}
