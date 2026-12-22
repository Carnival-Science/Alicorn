package rounded_clip_scene

import alicorn "../../../runtime"
import "core:fmt"

Scene :: struct {
	outer, inner, content, scrolling: alicorn.Node_ID,
}

// A deliberately oversized child crosses both contours and their borders.
// The same retained scene is used by the SDL_GPU and WebGPU readback tests.
build :: proc(rt: ^alicorn.Runtime) -> (scene: Scene) {
	alicorn.invalidate_root(rt, "rounded clipping pixel fixture")
	ui, active := alicorn.begin_frame(rt)
	if !active { return }
	alicorn.container_begin(&ui, .Root, key="root",
		style=alicorn.layout_style(.Column, width=128, height=128, padding=8, align=.Start),
		color={0,0,0,1})
	scene.outer = alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key="outer", style=alicorn.layout_style(.Column, width=112, height=112, padding=10, clip=true),
		shape=alicorn.surface_shape_rounded_corners({32, 12, 24, 6}),
		fill={0.1, 0.1, 0.1, 1}, stroke={color={1, 1, 0, 1}, width=6}, stroke_placement=.Inside)
	scene.inner = alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key="inner", style=alicorn.layout_style(.Column, width=92, height=92, clip=true),
		shape=alicorn.surface_shape_rounded_corners({8, 26, 4, 18}),
		fill={0.1, 0.1, 0.1, 1}, stroke={color={0, 1, 0, 1}, width=5}, stroke_placement=.Inside)
	scene.content = alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key="content", style=alicorn.layout_style(.Column, width=140, height=140),
		fill={1, 0, 0, 1})
	alicorn.surface_end(&ui)
	alicorn.surface_end(&ui)
	alicorn.surface_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

// Interior sample oracle. Samples within two logical pixels of a contour are
// excluded because the two backends may use different edge antialiasing.
Oracle :: struct {
	outer, inner, outer_content, inner_content: alicorn.Rounded_Clip,
	valid: bool,
}

oracle :: proc(rt: ^alicorn.Runtime, scene: Scene) -> (result: Oracle) {
	outer := rt.nodes[scene.outer]
	inner := rt.nodes[scene.inner]
	if outer == nil || inner == nil { return }
	result.outer = alicorn.Rounded_Clip{outer.bounds,
		alicorn.surface_shape_normalized_corner_radii(rt.semantic_surfaces[scene.outer].shape, outer.bounds.w, outer.bounds.h)}
	result.inner = alicorn.Rounded_Clip{inner.bounds,
		alicorn.surface_shape_normalized_corner_radii(rt.semantic_surfaces[scene.inner].shape, inner.bounds.w, inner.bounds.h)}
	outer_ok, inner_ok: bool
	result.outer_content, outer_ok = alicorn.rounded_clip_for_node(rt, outer)
	result.inner_content, inner_ok = alicorn.rounded_clip_for_node(rt, inner)
	result.valid = outer_ok && inner_ok
	return
}

sample :: proc(reference: Oracle, x, y: f32) -> int {
	if !reference.valid { return -1 }
	if !alicorn.rounded_clip_contains(reference.outer, x, y) { return 0 }
	if !alicorn.rounded_clip_contains(reference.outer_content, x, y) { return 1 }
	if !alicorn.rounded_clip_contains(reference.inner, x, y) { return 2 }
	if !alicorn.rounded_clip_contains(reference.inner_content, x, y) { return 3 }
	return 4
}

stable_sample :: proc(reference: Oracle, x, y, scale: f32) -> int {
	value := sample(reference, x, y)
	if value < 0 { return -1 }
	radius := 2 / scale
	for dy in ([3]f32{-radius, 0, radius}) {
		for dx in ([3]f32{-radius, 0, radius}) {
			if sample(reference, x+dx, y+dy) != value { return -1 }
		}
	}
	return value
}

SAMPLE_COLORS :: [5][4]u8{{0,0,0,255}, {255,255,0,255}, {26,26,26,255}, {0,255,0,255}, {255,0,0,255}}

build_scroll :: proc(rt: ^alicorn.Runtime) -> (scene: Scene) {
	alicorn.invalidate_root(rt, "rounded scrollbar pixel fixture")
	ui, active := alicorn.begin_frame(rt)
	if !active { return }
	alicorn.container_begin(&ui, .Root, key="scroll-root",
		style=alicorn.layout_style(.Column, width=128, height=128, padding=8, align=.Start), color={0,0,0,1})
	scene.outer = alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key="scroll-panel", style=alicorn.layout_style(.Column, width=112, height=112),
		shape=alicorn.surface_shape_rounded_corners({8, 24, 40, 16}),
		fill={0.1, 0.1, 0.1, 1}, stroke={color={1,1,0,1}, width=6}, stroke_placement=.Inside)
	alicorn.surface_scroll_enable(&ui, scene.outer, .Both)
	scene.content = alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface),
		key="scroll-content", style=alicorn.layout_style(.Column, width=160, height=180), fill={1,0,0,1})
	alicorn.surface_end(&ui)
	alicorn.surface_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	scene.scrolling = scene.outer
	return
}

// Check the tracks and their shared corner where the panel contour cuts them.
// The inner content and the scrollbar must never overwrite the border.
check_scroll_pixels :: proc(rt: ^alicorn.Runtime, scene: Scene, pixels: []u8, width, height, stride: int, scale: f32) -> (ok: bool, checked, failed: int) {
	node := rt.nodes[scene.scrolling]
	if node == nil || !node.scrollbar_vertical_visible || !node.scrollbar_horizontal_visible ||
	   len(pixels) < stride*height { return }
	outer := alicorn.Rounded_Clip{node.bounds,
		alicorn.surface_shape_normalized_corner_radii(rt.semantic_surfaces[node.id].shape, node.bounds.w, node.bounds.h)}
	inner, valid := alicorn.rounded_clip_for_node(rt, node)
	if !valid { return }
	tracks := [2]alicorn.Rect{node.scrollbar_vertical_track, node.scrollbar_horizontal_track}
	colors := SAMPLE_COLORS
	for y in 0..<height {
		for x in 0..<width {
			lx, ly := (f32(x)+0.5)/scale, (f32(y)+0.5)/scale
			if !alicorn.rect_contains(tracks[0], lx, ly) && !alicorn.rect_contains(tracks[1], lx, ly) { continue }
			// Stay away from antialiased contour edges.
			kind := 1 if alicorn.rounded_clip_contains(outer, lx, ly) else 0
			stable := true
			for dy in ([3]f32{-1/scale, 0, 1/scale}) {
				for dx in ([3]f32{-1/scale, 0, 1/scale}) {
					if alicorn.rounded_clip_contains(inner, lx+dx, ly+dy) ||
					   alicorn.rounded_clip_contains(outer, lx+dx, ly+dy) != (kind == 1) { stable = false }
				}
			}
			if !stable { continue }
			checked += 1
			expected := colors[kind]
			for channel in 0..<4 {
				if abs(int(pixels[y*stride+x*4+channel])-int(expected[channel])) > 3 { failed += 1; break }
			}
		}
	}
	ok = checked > 0 && failed == 0
	return
}

check_pixels :: proc(reference: Oracle, pixels: []u8, width, height, stride: int, scale: f32, report := true) -> (ok: bool, checked, failed: int) {
	if !reference.valid || width <= 0 || height <= 0 || stride < width*4 || len(pixels) < stride*height || scale <= 0 { return }
	counts: [5]int
	colors := SAMPLE_COLORS
	mismatches: [5]int
	for y in 0..<height {
		for x in 0..<width {
			kind := stable_sample(reference, (f32(x)+0.5)/scale, (f32(y)+0.5)/scale, scale)
			if kind < 0 { continue }
			counts[kind] += 1
			checked += 1
			for channel in 0..<4 {
				if abs(int(pixels[y*stride+x*4+channel])-int(colors[kind][channel])) > 3 {
					if report && mismatches[kind] < 3 {
						i := y*stride+x*4
						fmt.println("rounded_clip_mismatch", x, y, "kind", kind, "actual",
							pixels[i:i+4], "expected", colors[kind])
					}
					mismatches[kind] += 1
					failed += 1
					break
				}
			}
		}
	}
	ok = failed == 0
	for count in counts { if count == 0 { ok = false } }
	return
}
