package alicorn

import "core:math"

// Rounded_Clip is the inner edge of a clipping surface. Rectangular clips
// continue to use the ordinary clip rectangle without a shape test.
Rounded_Clip :: struct {
	bounds: Rect,
	radii: Surface_Corner_Radii,
}

// Scrollbar commands are appended after the owner's children. Their bounds
// identify the retained chrome geometry without enlarging every paint command.
paint_command_is_scrollbar_chrome :: proc(rt: ^Runtime, node: ^Node, command: Paint_Command) -> bool {
	if node == nil || node.kind != .Scroll_Region || !paint_command_is_surface(command) { return false }
	final := proc(runtime: ^Runtime, bounds: Rect) -> Rect {
		return layout_finalize_rect(bounds, runtime.presentation_scale_x, runtime.presentation_scale_y)
	}
	if node.scrollbar_vertical_visible &&
	   (command.bounds == final(rt, node.scrollbar_vertical_track) || command.bounds == final(rt, node.scrollbar_vertical_thumb)) { return true }
	if node.scrollbar_horizontal_visible &&
	   (command.bounds == final(rt, node.scrollbar_horizontal_track) || command.bounds == final(rt, node.scrollbar_horizontal_thumb)) { return true }
	if node.scrollbar_vertical_visible && node.scrollbar_horizontal_visible {
		corner := Rect{node.scrollbar_vertical_track.x, node.scrollbar_horizontal_track.y,
			node.scrollbar_vertical_track.w, node.scrollbar_horizontal_track.h}
		return command.bounds == final(rt, corner)
	}
	return false
}

rounded_clip_for_node :: proc(rt: ^Runtime, node: ^Node) -> (clip: Rounded_Clip, ok: bool) {
	if rt == nil || node == nil || !(node.style.clip || node.kind == .Scroll_Region) { return }
	style, found := rt.semantic_surfaces[node.id]
	if !found || !surface_shape_has_rounded_corners(style.shape) { return }
	bounds := layout_node_finalized_geometry(rt, node.id).bounds
	presentation := compose_inherited_presentation(rt, node.id)
	if presentation.valid && presentation.clip_follow {
		bounds = paint_rect_translate(bounds, presentation.presentation.translation)
	}
	radii := surface_shape_normalized_corner_radii(style.shape, bounds.w, bounds.h)
	inset := maxf(style.stroke.width, 0)
	switch style.stroke_placement {
	case .Inside:
	case .Centered: inset *= 0.5
	case .Outside, .Count: inset = 0
	}
	bounds = Rect{bounds.x+inset, bounds.y+inset, maxf(bounds.w-2*inset, 0), maxf(bounds.h-2*inset, 0)}
	radii = Surface_Corner_Radii{
		maxf(radii.top_left-inset, 0), maxf(radii.top_right-inset, 0),
		maxf(radii.bottom_right-inset, 0), maxf(radii.bottom_left-inset, 0),
	}
	return Rounded_Clip{bounds, surface_corner_radii_normalize(radii, bounds.w, bounds.h)}, true
}

// The horizontal interval inside a convex rounded rectangle at a given y.
// Both hit testing and the GPU scissor lowering use this equation.
rounded_clip_span :: proc(clip: Rounded_Clip, y: f32) -> (left, right: f32, ok: bool) {
	b, r := clip.bounds, clip.radii
	if b.w <= 0 || b.h <= 0 || y < b.y || y >= b.y+b.h { return }
	left, right = b.x, b.x+b.w
	top, bottom := y-b.y, b.y+b.h-y
	if top < r.top_left {
		d := r.top_left-top
		left = maxf(left, b.x+r.top_left-math.sqrt(maxf(r.top_left*r.top_left-d*d, 0)))
	}
	if bottom < r.bottom_left {
		d := r.bottom_left-bottom
		left = maxf(left, b.x+r.bottom_left-math.sqrt(maxf(r.bottom_left*r.bottom_left-d*d, 0)))
	}
	if top < r.top_right {
		d := r.top_right-top
		right = minf(right, b.x+b.w-r.top_right+math.sqrt(maxf(r.top_right*r.top_right-d*d, 0)))
	}
	if bottom < r.bottom_right {
		d := r.bottom_right-bottom
		right = minf(right, b.x+b.w-r.bottom_right+math.sqrt(maxf(r.bottom_right*r.bottom_right-d*d, 0)))
	}
	return left, right, right > left
}

rounded_clip_contains :: proc(clip: Rounded_Clip, x, y: f32) -> bool {
	left, right, ok := rounded_clip_span(clip, y)
	return ok && x >= left && x < right
}

// Test only ancestors for ordinary content. A scrollbar additionally belongs
// to the inner contour of its own surface.
rounded_clip_hit :: proc(rt: ^Runtime, id: Node_ID, x, y: f32, include_owner := false) -> bool {
	if rt == nil { return false }
	if len(rt.semantic_surfaces) == 0 { return true }
	node, found := rt.nodes[id]
	if !found || node == nil { return true }
	current := id if include_owner else node.parent
	for current != 0 {
		node, found = rt.nodes[current]
		if !found || node == nil { return false }
		if clip, shaped := rounded_clip_for_node(rt, node); shaped {
			if !rounded_clip_contains(clip, x, y) { return false }
		}
		current = node.parent
	}
	return true
}
