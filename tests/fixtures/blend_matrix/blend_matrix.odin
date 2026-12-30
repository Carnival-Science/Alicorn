// Backend-neutral definitions for the 348-case source-over blend matrix.
//
// The matrix was originally inline in native/sdl_gpu/blend_validation.odin.
// These definitions keep the exact family counts, commands, CPU-owned mask
// sampling, and expected RGBA formulas in one place so the WebGPU mirror (and,
// later, the SDL_GPU suite) exercise the same cases. A backend supplies only
// three operations: a text-run handle, offscreen readback, and text-mask
// sampling from its retained glyph mesh.
package blend_matrix

import "core:fmt"
import "core:math"
import alicorn "../../../runtime"
import cpu_renderer "../../../renderer/cpu"

SIZE :: 128
EXPECTED_CASES :: 348

Sample :: struct {
	x, y:     int,
	coverage: f32,
}

Family :: enum {
	Surface,
	Per_Corner_Surface,
	Geometry,
	Icon,
	Image,
	Text,
	Mixed,
}

Stats :: struct {
	cases, failed: int,
	family_cases, family_failed: [Family]int,
}

expected_family_cases :: proc(family: Family) -> int {
	switch family {
	case .Surface:            return 48
	case .Per_Corner_Surface: return 192
	case .Geometry:           return 24
	case .Icon:               return 24
	case .Image:              return 24
	case .Text:               return 24
	case .Mixed:              return 12
	}
	return -1
}

// Straight source RGB is weighted by coverage/opacity once; destination RGB
// already contains its composited contribution. Alpha uses As + Ad*(1-As).
// Worked anchors: half red then half blue over clear = (.25,0,.5,.75);
// a half-opacity (.8,.4,.2) surface over clear = (.4,.2,.1,.5).
over :: proc(destination: [4]f32, source: alicorn.Color, opacity: f32 = 1, coverage: f32 = 1) -> [4]f32 {
	a := source.a*opacity*coverage
	return {source.r*a+destination[0]*(1-a), source.g*a+destination[1]*(1-a),
		source.b*a+destination[2]*(1-a), a+destination[3]*(1-a)}
}

record :: proc(stats: ^Stats, family: Family, ok: bool) {
	stats.cases += 1
	stats.family_cases[family] += 1
	if !ok { stats.failed += 1; stats.family_failed[family] += 1 }
}

pixel :: proc(pixels: []u8, x, y: int) -> [4]u8 {
	i := (y*SIZE+x)*4
	return {pixels[i], pixels[i+1], pixels[i+2], pixels[i+3]}
}

expect :: proc(name: string, scale: f32, background: [4]f32, pixels: []u8, x, y: int, expected: [4]f32) -> bool {
	actual := pixel(pixels, x, y)
	want: [4]int
	ok := true
	for c in 0..<4 {
		want[c] = int(math.round(expected[c]*255))
		if abs(int(actual[c])-want[c]) > 2 { ok = false }
	}
	if !ok {
		fmt.println("blend_readback_mismatch", "case", name, "scale", scale, "destination_alpha", background[3],
			"pixel", x, y, "actual_rgba8", actual, "expected_rgba8", want)
	}
	return ok
}

// Pick both a fully covered and an antialiased texel from CPU-owned masks.
// Expected coverage never comes from GPU readback or a blend-state enum.
icon_samples :: proc(scale: f32) -> (samples: [2]Sample, ok: bool) {
	origin := int(8*scale)
	size := int(16*scale)
	entry, valid := alicorn.icon_atlas_lookup(.Search, size)
	if !valid || entry.size != size { return }
	page := alicorn.ICON_ATLAS_PAGES[entry.page]
	full, edge := false, false
	for y in 0..<size {
		for x in 0..<size {
			mask := page.pixels[(entry.y+y)*page.width+entry.x+x]
			if mask == 255 && !full {
				samples[0] = {origin+x, origin+y, 1}
				full = true
			}
			if mask >= 64 && mask <= 192 && !edge {
				samples[1] = {origin+x, origin+y, f32(mask)/255}
				edge = true
			}
		}
	}
	return samples, full && edge
}

check_samples :: proc(name: string, scale: f32, background: [4]f32, pixels: []u8, samples: [2]Sample, source: alicorn.Color, opacity: f32, layers: int) -> bool {
	ok := true
	for sample in samples {
		expected := background
		for _ in 0..<layers { expected = over(expected, source, opacity, sample.coverage) }
		if !expect(name, scale, background, pixels, sample.x, sample.y, expected) { ok = false }
	}
	if !expect(name, scale, background, pixels, 0, 0, background) { ok = false }
	return ok
}

check_per_corner_surface :: proc(
	mask: int,
	scale: f32,
	background: [4]f32,
	pixels: []u8,
	color: alicorn.Color,
) -> bool {
	left := cpu_renderer.Pixel_Edge(8, scale)
	top := cpu_renderer.Pixel_Edge(8, scale)
	right := cpu_renderer.Pixel_Edge(32, scale)
	bottom := cpu_renderer.Pixel_Edge(32, scale)
	points := [4][2]int{{left,top}, {right-1,top}, {right-1,bottom-1}, {left,bottom-1}}
	bits := [4]int{1,2,4,8}
	names := [?]string{"per_corner_top_left", "per_corner_top_right", "per_corner_bottom_right", "per_corner_bottom_left"}
	destination := background
	ok := true
	for corner in 0..<4 {
		expected := destination
		if (mask & bits[corner]) == 0 {
			expected = over(destination, color, 0.5)
		}
		if !expect(names[corner], scale, background, pixels, points[corner][0], points[corner][1], expected) {
			fmt.println("blend_per_corner_pattern", "mask", mask, "corner", names[corner])
			ok = false
		}
	}
	center := cpu_renderer.Pixel_Edge(20, scale)
	if !expect("per_corner_center", scale, background, pixels, center, center, over(destination, color, 0.5)) {
		fmt.println("blend_per_corner_pattern", "mask", mask, "corner", "center")
		ok = false
	}
	return ok
}

Readback_Proc :: proc(user: rawptr, display: []alicorn.Paint_Command, scale: f32, background: [4]f32, pixels: []u8) -> bool

Text_Samples_Proc :: proc(user: rawptr, scale: f32) -> (samples: [2]Sample, ok: bool)

Setup_Text_Proc :: proc(user: rawptr, rt: ^alicorn.Runtime) -> (handle: alicorn.Text_Run_Handle, ok: bool)

Backend :: struct {
	user:         rawptr,
	readback:     Readback_Proc,
	text_samples: Text_Samples_Proc,
	setup_text:   Setup_Text_Proc,
}

// run_cases executes the complete 348-case matrix against one Runtime. pixels
// must hold at least SIZE*SIZE*4 bytes; backend readback packs rows tightly
// at SIZE pixels regardless of backend row alignment.
run_cases :: proc(backend: ^Backend, rt: ^alicorn.Runtime, pixels: []u8) -> (stats: Stats, ok: bool) {
	if backend == nil || backend.readback == nil || backend.text_samples == nil ||
	   backend.setup_text == nil || rt == nil || len(pixels) < SIZE*SIZE*4 {
		return
	}
	if !alicorn.text_engine_load_font(&rt.text_engine, alicorn.DEFAULT_UI_FONT_DATA) { return }
	text_handle, text_ok := backend.setup_text(backend.user, rt)
	if !text_ok { return }
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, label="blend-probe")
	geometry := alicorn.gpu_geometry_surface(&ui, "blend-line-circle", alicorn.layout_style(width=64,height=48), 1)
	backdrop := alicorn.gpu_geometry_surface(&ui, "blend-full-geometry", alicorn.layout_style(width=64,height=48), 1)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	geometry_color := alicorn.Color{0.8,0.4,0.2,0.5}
	segments := [1]alicorn.GPU_Surface_Line_Segment{{start={0,12}, end={24,12}, thickness=8, color=geometry_color}}
	circles := [1]alicorn.GPU_Surface_Filled_Circle{{center={40,12}, radius=8, color=geometry_color}}
	backdrop_segments := [1]alicorn.GPU_Surface_Line_Segment{{start={0,24}, end={64,24}, thickness=48, color=geometry_color}}
	if !alicorn.gpu_surface_update_geometry(rt, geometry, segments[:], circles[:]) ||
	   !alicorn.gpu_surface_update_geometry(rt, backdrop, backdrop_segments[:], nil) { return }
	geometry_handle := alicorn.paint_geometry_handle_for_node(rt.nodes[geometry])
	backdrop_handle := alicorn.paint_geometry_handle_for_node(rt.nodes[backdrop])
	// A single known QOI pixel, RGB=(.2,.4,.8), alpha=128/255.
	encoded := [27]u8{'q','o','i','f',0,0,0,1,0,0,0,1,4,0,0xFF,51,102,204,128,0,0,0,0,0,0,0,1}
	image, load_error := alicorn.image_load_bytes(rt, encoded[:])
	if load_error != .None { return }
	defer _ = alicorn.image_release(rt, image)
	image_color := alicorn.Color{0.2,0.4,0.8,128.0/255.0}
	clip := alicorn.Rect{0,0,64,64}
	bounds := alicorn.Rect{8,8,24,24}
	text_color := alicorn.Color{0.2,0.8,0.4,0.8}
	icon_color := alicorn.Color{1,0.25,0.5,0.8}
	scales := [4]f32{1,1.25,1.5,2}
	backgrounds := [3][4]f32{{0,0,0,0}, {0.2,0.4,0.6,0.4}, {0.2,0.4,0.6,1}}
	text_handle_local := text_handle
	for scale in scales {
		icon_samples_local, icon_ok := icon_samples(scale)
		if !icon_ok { fmt.println("blend_mask_fixture_failed", "icon", "scale", scale); return stats, false }
		for background in backgrounds {
			destination := background
			probe := int(16*scale)
			surface := alicorn.paint_surface_command(1, bounds, clip, alicorn.Color{0.8,0.4,0.2,1}, opacity=0.5)
			display := [2]alicorn.Paint_Command{surface,surface}
			if !backend.readback(backend.user, display[:1], scale, background, pixels) { return stats, false }
			record(&stats, .Surface, expect("surface_half_opacity",scale,background,pixels,probe,probe,
				over(destination,alicorn.Color{0.8,0.4,0.2,1},0.5)))
			// The source's own alpha and paint-command opacity must multiply.
			display[0] = alicorn.paint_surface_command(1,bounds,clip,geometry_color,opacity=0.5)
			if !backend.readback(backend.user, display[:1], scale, background, pixels) { return stats, false }
			record(&stats,.Surface,expect("surface_alpha_times_opacity",scale,background,pixels,probe,probe,
				over(destination,geometry_color,0.5)))
			display[0] = alicorn.paint_surface_command(1,bounds,clip,geometry_color,opacity=0.5,
				shape=alicorn.Surface_Shape{kind=.Rounded_Rectangle,corner_radius=6})
			if !backend.readback(backend.user, display[:1], scale, background, pixels) { return stats, false }
			record(&stats,.Surface,expect("rounded_surface_interior",scale,background,pixels,probe,probe,
				over(destination,geometry_color,0.5)))
			for mask in 0..<16 {
				radii := alicorn.Surface_Corner_Radii{
					top_left=6 if (mask & 1) != 0 else 0,
					top_right=6 if (mask & 2) != 0 else 0,
					bottom_right=6 if (mask & 4) != 0 else 0,
					bottom_left=6 if (mask & 8) != 0 else 0,
				}
				shape := alicorn.surface_shape_rounded_corners(radii)
				rt.semantic_surfaces[1] = alicorn.Semantic_Surface_Style{
					defined=true,
					role=alicorn.surface_core_color_role(.Surface),
					shape=shape,
				}
				display[0] = alicorn.paint_surface_command(1,bounds,clip,geometry_color,opacity=0.5,shape=shape)
				if !backend.readback(backend.user, display[:1], scale, background, pixels) { return stats, false }
				record(&stats,.Per_Corner_Surface,
					check_per_corner_surface(mask,scale,background,pixels,geometry_color))
			}
			// Over clear the literal answer is (.25,0,.5,.75). Reversal gives
			// (.5,0,.25,.75), so RGB also locks down retained stream order.
			display[0] = alicorn.paint_surface_command(1,bounds,clip,alicorn.Color{1,0,0,0.5})
			display[1] = alicorn.paint_surface_command(2,bounds,clip,alicorn.Color{0,0,1,0.5})
			if !backend.readback(backend.user, display[:], scale, background, pixels) { return stats, false }
			overlap := over(over(destination,alicorn.Color{1,0,0,0.5}),alicorn.Color{0,0,1,0.5})
			record(&stats,.Surface,expect("overlapping_red_then_blue",scale,background,pixels,probe,probe,overlap))
			for layers in 1..=2 {
				geometry_draw := alicorn.paint_geometry_command(geometry,alicorn.Rect{8,8,56,40},clip,geometry_handle,opacity=0.5)
				display = {geometry_draw,geometry_draw}
				if !backend.readback(backend.user, display[:layers], scale, background, pixels) { return stats, false }
				expected := destination
				for _ in 0..<layers { expected = over(expected,geometry_color,0.5) }
				geometry_ok := expect("custom_geometry_line",scale,background,pixels,int(16*scale),int(20*scale),expected)
				if !expect("custom_geometry_circle",scale,background,pixels,int(48*scale),int(20*scale),expected) { geometry_ok = false }
				record(&stats,.Geometry,geometry_ok)
				icon := alicorn.paint_icon_command(1,alicorn.Rect{8,8,16,16},clip,.Search,icon_color,opacity=0.5)
				display = {icon,icon}
				if !backend.readback(backend.user, display[:layers], scale, background, pixels) { return stats, false }
				record(&stats,.Icon,check_samples("icon_mask",scale,background,pixels,icon_samples_local,icon_color,0.5,layers))
				image_draw := alicorn.paint_image_command(1,bounds,clip,image,opacity=0.5)
				display = {image_draw,image_draw}
				if !backend.readback(backend.user, display[:layers], scale, background, pixels) { return stats, false }
				expected = destination
				for _ in 0..<layers { expected = over(expected,image_color,0.5) }
				record(&stats,.Image,expect("sampled_image",scale,background,pixels,probe,probe,expected))
			}
			text := alicorn.paint_text_command(1,alicorn.Rect{8,8,48,48},clip,text_handle_local,text_color,opacity=0.5)
			display = {text,text}
			if !backend.readback(backend.user, display[:1], scale, background, pixels) { return stats, false }
			text_samples, text_ok := backend.text_samples(backend.user, scale)
			if !text_ok { fmt.println("blend_mask_fixture_failed", "text", "scale", scale); return stats, false }
			record(&stats,.Text,check_samples("text_mask",scale,background,pixels,text_samples,text_color,0.5,1))
			if !backend.readback(backend.user, display[:], scale, background, pixels) { return stats, false }
			record(&stats,.Text,check_samples("text_mask_overlap",scale,background,pixels,text_samples,text_color,0.5,2))
			// Align a full-coverage glyph texel with a full-coverage icon texel.
			// All five real pipelines now contribute at one known pixel.
			text.translation = {(f32(icon_samples_local[0].x-text_samples[0].x))/scale,(f32(icon_samples_local[0].y-text_samples[0].y))/scale}
			mixed := [5]alicorn.Paint_Command{
				alicorn.paint_surface_command(1,clip,clip,alicorn.Color{1,0,0,0.5}),
				text,
				alicorn.paint_geometry_command(backdrop,clip,clip,backdrop_handle,opacity=0.5),
				alicorn.paint_icon_command(1,alicorn.Rect{8,8,16,16},clip,.Search,icon_color,opacity=0.5),
				alicorn.paint_image_command(1,clip,clip,image,opacity=0.5),
			}
			if !backend.readback(backend.user, mixed[:], scale, background, pixels) { return stats, false }
			expected := over(destination,alicorn.Color{1,0,0,0.5})
			expected = over(expected,text_color,0.5)
			expected = over(expected,geometry_color,0.5)
			expected = over(expected,icon_color,0.5)
			expected = over(expected,image_color,0.5)
			record(&stats,.Mixed,expect("mixed_surface_text_geometry_icon_image",scale,background,pixels,icon_samples_local[0].x,icon_samples_local[0].y,expected))
			if background[3] == 0 {
				fmt.println("blend_mask_coverage", "scale",scale,"text",text_samples,"icon",icon_samples_local)
			}
		}
	}
	ok = stats.failed == 0
	if stats.cases != EXPECTED_CASES {
		ok = false
		fmt.println("blend_gpu_case_count_mismatch", "actual",stats.cases,"expected",EXPECTED_CASES)
	}
	for family in Family {
		expected_family := expected_family_cases(family)
		if stats.family_cases[family] != expected_family {
			ok = false
			fmt.println("blend_gpu_family_count_mismatch",family,"actual",stats.family_cases[family],
				"expected",expected_family)
		}
	}
	return
}
