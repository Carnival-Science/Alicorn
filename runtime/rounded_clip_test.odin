#+build !js
package alicorn

import "core:testing"

@(test)
test_nested_rounded_clip_hit_and_scrollbar :: proc(t: ^testing.T) {
	rt := new_runtime({0,0,128,128})
	defer destroy_runtime(&rt)
	invalidate_root(&rt, "rounded hit fixture")
	ui, active := begin_frame(&rt)
	if !testing.expect(t, active, "fixture must build") { return }
	container_begin(&ui, .Root, key="root", style=layout_style(.Column, padding=8, align=.Start))
	outer := surface_begin(&ui, surface_core_color_role(.Surface), key="outer",
		style=layout_style(.Column, width=112, height=112, padding=10, clip=true),
		shape=surface_shape_rounded_corners({32,12,24,6}),
		stroke={color={1,1,0,1}, width=6}, stroke_placement=.Inside)
	inner := surface_begin(&ui, surface_core_color_role(.Surface), key="inner",
		style=layout_style(.Column, width=92, height=92, clip=true),
		shape=surface_shape_rounded_corners({8,26,4,18}),
		stroke={color={0,1,0,1}, width=5}, stroke_placement=.Inside)
	target, _ := button_begin(&ui, "target", key="target", style=layout_style(.Column, width=140, height=140))
	button_end(&ui)
	surface_end(&ui)
	surface_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	if !testing.expect(t, outer != 0 && inner != 0 && target != 0, "owners must exist") { return }
	outer_clip, outer_ok := rounded_clip_for_node(&rt, rt.nodes[outer])
	inner_clip, inner_ok := rounded_clip_for_node(&rt, rt.nodes[inner])
	testing.expect(t, outer_ok && inner_ok && outer_clip.bounds == Rect{14,14,100,100} &&
		inner_clip.bounds == Rect{23,23,82,82}, "stroke placement defines the inner clips")
	testing.expect(t, hit_test(&rt, 60, 60) == target, "visible content remains interactive")
	testing.expect(t, hit_test(&rt, 20, 20) != target && hit_test(&rt, 23.5, 23.5) != target,
		"clipped corners and borders cannot receive child input")
	testing.expect(t, !rounded_clip_contains(outer_clip, 15, 15) &&
		rounded_clip_contains(outer_clip, 15, 105), "asymmetric corners retain distinct contours")
}

@(test)
test_rounded_scrollbar_hit_respects_inner_contour :: proc(t: ^testing.T) {
	rt := new_runtime({0,0,128,128})
	defer destroy_runtime(&rt)
	invalidate_root(&rt, "rounded scrollbar hit fixture")
	ui, active := begin_frame(&rt)
	if !testing.expect(t, active, "fixture must build") { return }
	container_begin(&ui, .Root, key="root", style=layout_style(.Column, padding=8, align=.Start))
	panel := surface_begin(&ui, surface_core_color_role(.Surface), key="panel",
		style=layout_style(.Column, width=112, height=112),
		shape=surface_shape_rounded_corners({8,24,40,16}),
		stroke={color={1,1,0,1}, width=6}, stroke_placement=.Inside)
	surface_scroll_enable(&ui, panel, .Both)
	child := surface_begin(&ui, surface_core_color_role(.Surface), key="content",
		style=layout_style(.Column, width=160, height=180))
	surface_end(&ui)
	surface_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	if !testing.expect(t, panel != 0 && child != 0, "owners must exist") { return }
	node := rt.nodes[panel]
	clip, valid := rounded_clip_for_node(&rt, node)
	if !testing.expect(t, valid && node.scrollbar_vertical_visible && node.scrollbar_horizontal_visible,
		"both scrollbars must be present") { return }
	outside, inside := 0, 0
	for y in 8..<120 {
		for x in 8..<120 {
			px, py := f32(x)+0.5, f32(y)+0.5
			if !rect_contains(node.scrollbar_vertical_track, px, py) &&
			   !rect_contains(node.scrollbar_horizontal_track, px, py) { continue }
			hit := scrollbar_hit_test(&rt, px, py)
			if rounded_clip_contains(clip, px, py) {
				if hit.node == panel { inside += 1 }
			} else {
				outside += 1
				testing.expect(t, hit.node != panel, "clipped scrollbar must not capture input")
			}
		}
	}
	testing.expect(t, outside > 0 && inside > 0, "both clipped and visible track samples must be exercised")
}
