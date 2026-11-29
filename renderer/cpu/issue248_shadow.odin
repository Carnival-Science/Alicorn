package cpu_renderer

import "core:math"
import alicorn "../../runtime"

// Issue #248's first independent-shadow renderer experiment evaluates a
// bounded rounded-rectangle distance field at device-pixel centers, then
// emits pixel-aligned quads through the existing solid GPU pipeline. This is
// deliberately private research code: it adds no renderer pass or public API.

Issue248_Shadow_Signed_Distance :: proc(point: [2]f32, bounds: alicorn.Rect, shape: alicorn.Surface_Shape) -> f32 {
	if bounds.w <= 0 || bounds.h <= 0 { return math.INF_F32 }
	local_x := point[0]-bounds.x
	local_y := point[1]-bounds.y
	radii := alicorn.surface_shape_normalized_corner_radii(shape, bounds.w, bounds.h)
	radius := f32(0)
	if local_x < bounds.w*0.5 {
		radius = radii.top_left if local_y < bounds.h*0.5 else radii.bottom_left
	} else {
		radius = radii.top_right if local_y < bounds.h*0.5 else radii.bottom_right
	}
	qx := abs(local_x-bounds.w*0.5) - (bounds.w*0.5-radius)
	qy := abs(local_y-bounds.h*0.5) - (bounds.h*0.5-radius)
	outside_x := max(qx, 0)
	outside_y := max(qy, 0)
	outside := math.sqrt(outside_x*outside_x+outside_y*outside_y)
	inside := min(max(qx, qy), 0)
	return outside+inside-radius
}

Issue248_Shadow_Alpha :: proc(
	layer: alicorn.Issue248_Surface_Effect_Layer,
	geometry: alicorn.Issue248_Surface_Effect_Geometry,
	shape: alicorn.Surface_Shape,
	command_bounds: alicorn.Rect,
	translation: [2]f32,
	point: [2]f32,
) -> f32 {
	if layer.kind != .Outer_Shadow && layer.kind != .Inner_Shadow { return 0 }
	source := alicorn.Rect{
		command_bounds.x+geometry.source_bounds.x+translation[0],
		command_bounds.y+geometry.source_bounds.y+translation[1],
		geometry.source_bounds.w,
		geometry.source_bounds.h,
	}
	source_distance := Issue248_Shadow_Signed_Distance(point, source, shape)
	shifted_point := [2]f32{point[0]-layer.offset[0], point[1]-layer.offset[1]}
	shifted_distance := Issue248_Shadow_Signed_Distance(shifted_point, source, shape)
	if layer.kind == .Outer_Shadow {
		// The source face is painted after an outer shadow and occludes its
		// interior. Emit only its visible outside tail to bound mesh work.
		if source_distance < 0 { return 0 }
		distance := max(shifted_distance, 0)
		if distance >= layer.softness*3 { return 0 }
		distance /= layer.softness
		return layer.strength*math.exp(-0.5*distance*distance)
	}
	// Inner shadows stay within the original face even when their cast offset
	// moves the sampled rounded rectangle beyond that face.
	if source_distance > 0 { return 0 }
	depth := max(-shifted_distance, 0)
	if depth >= layer.softness*3 { return 0 }
	distance := depth/layer.softness
	return layer.strength*math.exp(-0.5*distance*distance)
}

issue248_shadow_pixel_range :: proc(
	draw: alicorn.Paint_Command,
	scale_x, scale_y: f32,
) -> (x0, y0, x1, y1: int) {
	bounds := draw.bounds
	bounds.x += draw.translation[0]
	bounds.y += draw.translation[1]
	return Logical_To_Pixel_Bounds(bounds, scale_x, scale_y)
}

issue248_shadow_pixel_is_active :: proc(
	rt: ^alicorn.Runtime,
	draw: alicorn.Paint_Command,
	scale_x, scale_y: f32,
	pixel_x, pixel_y: int,
) -> bool {
	layer, geometry, ok := alicorn.issue248_surface_effect_layer_resolve(
		rt, draw.owner, draw.issue248_effect_layer_index,
	)
	if !ok || layer.strength <= 0 || layer.color.a <= 0 || draw.opacity <= 0 { return false }
	shape, shape_ok := alicorn.paint_command_surface_shape_resolve(rt, draw)
	if !shape_ok { return false }
	point := [2]f32{
		(f32(pixel_x)+0.5)/scale_x,
		(f32(pixel_y)+0.5)/scale_y,
	}
	return Issue248_Shadow_Alpha(layer, geometry, shape, draw.bounds, draw.translation, point) > 0
}

Issue248_Shadow_Vertex_Count :: proc(
	rt: ^alicorn.Runtime,
	draw: alicorn.Paint_Command,
	scale_x, scale_y: f32,
) -> int {
	x0, y0, x1, y1 := issue248_shadow_pixel_range(draw, scale_x, scale_y)
	count := 0
	for y in y0..<y1 {
		for x in x0..<x1 {
			if issue248_shadow_pixel_is_active(rt, draw, scale_x, scale_y, x, y) { count += 6 }
		}
	}
	return count
}

Issue248_Shadow_Append_Mesh :: proc(
	vertices: ^[dynamic]Vertex,
	rt: ^alicorn.Runtime,
	draw: alicorn.Paint_Command,
	scale_x, scale_y: f32,
) -> int {
	if vertices == nil || rt == nil || draw.issue248_effect_layer_index == 0 { return 0 }
	layer, geometry, ok := alicorn.issue248_surface_effect_layer_resolve(
		rt, draw.owner, draw.issue248_effect_layer_index,
	)
	if !ok || (layer.kind != .Outer_Shadow && layer.kind != .Inner_Shadow) { return 0 }
	if layer.strength <= 0 || layer.color.a <= 0 || draw.opacity <= 0 { return 0 }
	shape, shape_ok := alicorn.paint_command_surface_shape_resolve(rt, draw)
	if !shape_ok { return 0 }
	x0, y0, x1, y1 := issue248_shadow_pixel_range(draw, scale_x, scale_y)
	first := len(vertices^)
	for y in y0..<y1 {
		for x in x0..<x1 {
			point := [2]f32{(f32(x)+0.5)/scale_x, (f32(y)+0.5)/scale_y}
			alpha := Issue248_Shadow_Alpha(layer, geometry, shape, draw.bounds, draw.translation, point)
			if alpha <= 0 { continue }
			color := [4]f32{
				layer.color.r,
				layer.color.g,
				layer.color.b,
				layer.color.a*alpha*draw.opacity,
			}
			append(vertices,
				Vertex{[3]f32{f32(x), f32(y), 0}, color, [2]f32{0.5, 0.5}},
				Vertex{[3]f32{f32(x+1), f32(y), 0}, color, [2]f32{0.5, 0.5}},
				Vertex{[3]f32{f32(x+1), f32(y+1), 0}, color, [2]f32{0.5, 0.5}},
				Vertex{[3]f32{f32(x), f32(y), 0}, color, [2]f32{0.5, 0.5}},
				Vertex{[3]f32{f32(x+1), f32(y+1), 0}, color, [2]f32{0.5, 0.5}},
				Vertex{[3]f32{f32(x), f32(y+1), 0}, color, [2]f32{0.5, 0.5}},
			)
		}
	}
	return len(vertices^)-first
}
