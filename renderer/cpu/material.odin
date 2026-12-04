package cpu_renderer

import "core:math"
import alicorn "../../runtime"

// Analytic relief uses a fixed upper-left light. Directional edge response is
// intentionally small and deterministic; physical height changes its optical
// sign/strength but never the paint command's compositor depth or order.
MATERIAL_LIGHT_COMPONENT :: 0.70710678118
ROUNDED_CORNER_SEGMENTS :: 8
ROUNDED_CONTOUR_POINTS :: 4 * (ROUNDED_CORNER_SEGMENTS + 1)
ROUNDED_FILL_VERTICES :: ROUNDED_CONTOUR_POINTS * 9
ROUNDED_RING_VERTICES :: ROUNDED_CONTOUR_POINTS * 6
ROUNDED_ANTIALIAS_FRINGE :: 0.75
CONNECTED_TAB_STEPS :: 20
CONNECTED_TAB_VERTICES :: CONNECTED_TAB_STEPS*18+6
VECTOR_CURVE_MIN_SEGMENTS :: 16
VECTOR_CURVE_MAX_SEGMENTS :: 96
VECTOR_ANTIALIAS_FRINGE :: 0.75
ISSUE248_CPU_RADIAL_GRADIENT_SUBDIVISIONS :: 16
ISSUE248_CPU_RADIAL_ROUNDED_SUBDIVISIONS :: 8

// Material effects are expanded into ordinary surface vertices. The
// flat path remains one quad per Surface_Paint and needs no material geometry.
Shape_Is_Rounded :: proc(shape: alicorn.Surface_Shape) -> bool {
	return (shape.kind == .Rounded_Rectangle || shape.kind == .Rounded_Rectangle_Per_Corner) &&
	       alicorn.surface_shape_has_rounded_corners(shape)
}

Material_Vertex_Count :: proc(
	material: alicorn.Style_Material,
	physical_height: f32,
	shape := alicorn.Surface_Shape{kind=.Rectangle},
	stroke := alicorn.Paint_Stroke{},
	top_edge_gap := [2]f32{},
	bounds := alicorn.Rect{},
	scale_x: f32 = 1,
	scale_y: f32 = 1,
	fill := alicorn.Color{1, 1, 1, 1},
) -> int {
	if shape.kind == .Connected_Tab { return CONNECTED_TAB_VERTICES }
	if shape.kind == .Circle {
		segments := Vector_Segments(shape, bounds, scale_x, scale_y)
		fill_vertices := segments*9 if fill.a > 0 else 0
		stroke_vertices := segments*18 if stroke.width > 0 else 0
		return fill_vertices + stroke_vertices
	}
	if shape.kind == .Arc || shape.kind == .Cubic_Bezier {
		segments := Vector_Segments(shape, bounds, scale_x, scale_y)
		if segments < 2 || stroke.width <= 0 { return 0 }
		return segments*18+12
	}
	if Shape_Is_Rounded(shape) {
		count := ROUNDED_FILL_VERTICES
		if material.kind == .Analytic_Relief && physical_height != 0 {
			if physical_height > 0 && material.outer_shadow_strength > 0 && material.outer_shadow_radius > 0 { count += ROUNDED_FILL_VERTICES*2 }
			if material.bevel_strength > 0 && material.bevel_width > 0 { count += ROUNDED_RING_VERTICES }
			if material.inner_shadow_strength > 0 { count += ROUNDED_RING_VERTICES }
		}
		if stroke.width > 0 { count += ROUNDED_RING_VERTICES*3 }
		return count
	}
	count := 6 // the filled surface itself
	if stroke.width > 0 { count += 24 }
	if top_edge_gap[1] > top_edge_gap[0] && stroke.width > 0 { count += 6 }
	if material.kind != .Analytic_Relief || physical_height == 0 { return count }
	if physical_height > 0 && material.outer_shadow_strength > 0 && material.outer_shadow_radius > 0 { count += 12 }
	if material.bevel_strength > 0 && material.bevel_width > 0 { count += 24 }
	if material.inner_shadow_strength > 0 { count += 24 }
	if top_edge_gap[1] > top_edge_gap[0] {
		if material.bevel_strength > 0 && material.bevel_width > 0 { count += 6 }
		if material.inner_shadow_strength > 0 { count += 6 }
	}
	return count
}

// Curved paths use a pixel-sensitive but strictly bounded segment budget.
// Ordinary rectangles, lines and rounded rectangles never enter this path.
Vector_Segments :: proc(shape: alicorn.Surface_Shape, bounds: alicorn.Rect, scale_x, scale_y: f32) -> int {
	maximum_scale := max(scale_x, scale_y)
	length_pixels: f32
	#partial switch shape.kind {
	case .Circle:
		length_pixels = min(bounds.w, bounds.h)*0.5*maximum_scale*6.2831853
	case .Arc:
		length_pixels = shape.arc.radius*min(bounds.w, bounds.h)*abs(shape.arc.sweep_angle)*maximum_scale
	case .Cubic_Bezier:
		points := shape.bezier.points
		for index in 0..<3 {
			dx := (points[index+1][0]-points[index][0])*bounds.w*scale_x
			dy := (points[index+1][1]-points[index][1])*bounds.h*scale_y
			length_pixels += math.sqrt(dx*dx+dy*dy)
		}
	case:
		return 0
	}
	if length_pixels <= 0 { return 0 }
	segments := int(math.ceil(6.2831853*math.sqrt(max(length_pixels, 1))))
	return clamp(segments, VECTOR_CURVE_MIN_SEGMENTS, VECTOR_CURVE_MAX_SEGMENTS)
}

shape_vertex :: proc(point: [2]f32, color: [4]f32) -> Vertex {
	return Vertex{[3]f32{point[0], point[1], 0}, color, [2]f32{0.5, 0.5}}
}

append_triangle :: proc(
	vertices: ^[dynamic]Vertex,
	a, b, c: [2]f32,
	color_a, color_b, color_c: [4]f32,
) {
	append(vertices,
		shape_vertex(a, color_a),
		shape_vertex(b, color_b),
		shape_vertex(c, color_c),
	)
}

append_circle_ring :: proc(
	vertices: ^[dynamic]Vertex,
	cx, cy, rx, ry, inner_radius, outer_radius: f32,
	inner_color, outer_color: [4]f32,
	segments: int,
) {
	if segments < 3 || rx <= 0 || ry <= 0 || outer_radius <= inner_radius { return }
	for index in 0..<segments {
		a0 := 6.2831853*f32(index)/f32(segments)
		a1 := 6.2831853*f32(index+1)/f32(segments)
		inner_a := [2]f32{cx+math.cos(a0)*rx*inner_radius, cy+math.sin(a0)*ry*inner_radius}
		inner_b := [2]f32{cx+math.cos(a1)*rx*inner_radius, cy+math.sin(a1)*ry*inner_radius}
		outer_a := [2]f32{cx+math.cos(a0)*rx*outer_radius, cy+math.sin(a0)*ry*outer_radius}
		outer_b := [2]f32{cx+math.cos(a1)*rx*outer_radius, cy+math.sin(a1)*ry*outer_radius}
		append_triangle(vertices, inner_a, inner_b, outer_b, inner_color, inner_color, outer_color)
		append_triangle(vertices, inner_a, outer_b, outer_a, inner_color, outer_color, outer_color)
	}
}

append_circle_gradient_ring :: proc(
	vertices: ^[dynamic]Vertex,
	cx, cy, rx, ry, inner_radius, outer_radius: f32,
	bounds: alicorn.Rect,
	start, end: alicorn.Color,
	axis: alicorn.Surface_Gradient_Axis,
	opacity, inverse_extent: f32,
	segments: int,
) {
	if segments < 3 || rx <= 0 || ry <= 0 || outer_radius <= inner_radius { return }
	for index in 0..<segments {
		a0 := 6.2831853*f32(index)/f32(segments)
		a1 := 6.2831853*f32(index+1)/f32(segments)
		inner_a := [2]f32{cx+math.cos(a0)*rx*inner_radius, cy+math.sin(a0)*ry*inner_radius}
		inner_b := [2]f32{cx+math.cos(a1)*rx*inner_radius, cy+math.sin(a1)*ry*inner_radius}
		outer_a := [2]f32{cx+math.cos(a0)*rx*outer_radius, cy+math.sin(a0)*ry*outer_radius}
		outer_b := [2]f32{cx+math.cos(a1)*rx*outer_radius, cy+math.sin(a1)*ry*outer_radius}
		inner_a_color := Gradient_Color_At(start, end, axis, bounds,
			inner_a[0], inner_a[1], opacity, inverse_extent)
		inner_b_color := Gradient_Color_At(start, end, axis, bounds,
			inner_b[0], inner_b[1], opacity, inverse_extent)
		outer_a_color := Gradient_Color_At(start, end, axis, bounds,
			outer_a[0], outer_a[1], opacity, inverse_extent)
		outer_b_color := Gradient_Color_At(start, end, axis, bounds,
			outer_b[0], outer_b[1], opacity, inverse_extent)
		outer_a_color[3] = 0
		outer_b_color[3] = 0
		append_triangle(vertices, inner_a, inner_b, outer_b, inner_a_color, inner_b_color, outer_b_color)
		append_triangle(vertices, inner_a, outer_b, outer_a, inner_a_color, outer_b_color, outer_a_color)
	}
}

Append_Circle_Surface :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	fill: alicorn.Color,
	stroke: alicorn.Paint_Stroke,
	placement: alicorn.Paint_Stroke_Placement,
	opacity, scale_x, scale_y: f32,
	segments: int,
	gradient: alicorn.Surface_Gradient = alicorn.SURFACE_GRADIENT_NONE,
) {
	if bounds.w <= 0 || bounds.h <= 0 || segments < 3 { return }
	cx, cy := bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5
	radius := min(bounds.w, bounds.h)*0.5
	rx, ry := radius*scale_x, radius*scale_y
	fringe := f32(VECTOR_ANTIALIAS_FRINGE)
	fill_color := [4]f32{fill.r, fill.g, fill.b, fill.a*opacity}
	transparent_fill := fill_color
	transparent_fill[3] = 0
	if fill.a > 0 {
		core_scale := max(1-fringe/max(radius*max(scale_x, scale_y), 0.001), 0)
		pixel_cx, pixel_cy := cx*scale_x, cy*scale_y
		center := [2]f32{pixel_cx, pixel_cy}
		gradient_enabled := gradient.axis != .None && alicorn.Surface_Gradient_Is_Valid(fill, gradient)
		center_color := fill_color
		inverse_extent := f32(1)/bounds.w
		if gradient.axis == .Vertical { inverse_extent = f32(1)/bounds.h }
		if gradient_enabled {
			center_color = Gradient_Color_At(fill, gradient.end, gradient.axis, bounds,
				center[0], center[1], opacity, inverse_extent)
		}
		for index in 0..<segments {
			a0 := 6.2831853*f32(index)/f32(segments)
			a1 := 6.2831853*f32(index+1)/f32(segments)
			p0 := [2]f32{pixel_cx+math.cos(a0)*rx*core_scale, pixel_cy+math.sin(a0)*ry*core_scale}
			p1 := [2]f32{pixel_cx+math.cos(a1)*rx*core_scale, pixel_cy+math.sin(a1)*ry*core_scale}
			p0_color, p1_color := fill_color, fill_color
			if gradient_enabled {
				p0_color = Gradient_Color_At(fill, gradient.end, gradient.axis, bounds,
					p0[0], p0[1], opacity, inverse_extent)
				p1_color = Gradient_Color_At(fill, gradient.end, gradient.axis, bounds,
					p1[0], p1[1], opacity, inverse_extent)
			}
			append_triangle(vertices, center, p0, p1, center_color, p0_color, p1_color)
		}
		inner_scale := core_scale
		outer_scale := 1+fringe/max(radius*max(scale_x, scale_y), 0.001)
		if gradient_enabled {
			append_circle_gradient_ring(vertices, pixel_cx, pixel_cy, rx, ry,
				inner_scale, outer_scale, bounds, fill, gradient.end, gradient.axis, opacity, inverse_extent, segments)
		} else {
			append_circle_ring(vertices, pixel_cx, pixel_cy, rx, ry,
				inner_scale, outer_scale, fill_color, transparent_fill, segments)
		}
	}
	if stroke.width <= 0 { return }
	stroke_color := [4]f32{stroke.color.r, stroke.color.g, stroke.color.b, stroke.color.a*opacity}
	transparent_stroke := stroke_color
	transparent_stroke[3] = 0
	width := stroke.width*max(scale_x, scale_y)
	inner, outer := radius*max(scale_x, scale_y), radius*max(scale_x, scale_y)
	switch placement {
	case .Centered:
		inner -= width*0.5
		outer += width*0.5
	case .Inside:
		inner -= width
	case .Outside:
		outer += width
	case .Count:
		return
	case:
		return
	}
	inner = max(inner, 0)
	nominal_radius := max(radius*max(scale_x, scale_y), 0.001)
	inner_scale := inner/nominal_radius
	outer_scale := outer/nominal_radius
	fringe_scale := fringe/nominal_radius
	append_circle_ring(vertices, cx*scale_x, cy*scale_y, rx, ry,
		inner_scale, outer_scale, stroke_color, stroke_color, segments)
	if outer > 0 {
		append_circle_ring(vertices, cx*scale_x, cy*scale_y, rx, ry,
			outer_scale, outer_scale+fringe_scale, stroke_color, transparent_stroke, segments)
	}
	if inner > 0 {
		append_circle_ring(vertices, cx*scale_x, cy*scale_y, rx, ry,
			max(inner_scale-fringe_scale, 0), inner_scale, transparent_stroke, stroke_color, segments)
	}
}

Append_Stroked_Path :: proc(
	vertices: ^[dynamic]Vertex,
	points: [][2]f32,
	stroke: alicorn.Paint_Stroke,
	opacity: f32,
) {
	if len(points) < 2 || stroke.width <= 0 { return }
	half := stroke.width*0.5
	fringe := f32(VECTOR_ANTIALIAS_FRINGE)
	color := [4]f32{stroke.color.r, stroke.color.g, stroke.color.b, stroke.color.a*opacity}
	transparent := color
	transparent[3] = 0
	left: [VECTOR_CURVE_MAX_SEGMENTS+1][2]f32
	right: [VECTOR_CURVE_MAX_SEGMENTS+1][2]f32
	for index in 0..<len(points) {
		previous := points[max(index-1, 0)]
		next := points[min(index+1, len(points)-1)]
		dx, dy := next[0]-previous[0], next[1]-previous[1]
		length := math.sqrt(dx*dx+dy*dy)
		if length <= 0.0001 {
			dx, dy = next[0]-points[index][0], next[1]-points[index][1]
			length = math.sqrt(dx*dx+dy*dy)
		}
		if length <= 0.0001 {
			dx, dy = points[index][0]-previous[0], points[index][1]-previous[1]
			length = math.sqrt(dx*dx+dy*dy)
		}
		if length <= 0.0001 { return }
		normal := [2]f32{-dy/length, dx/length}
		left[index] = [2]f32{points[index][0]+normal[0]*half, points[index][1]+normal[1]*half}
		right[index] = [2]f32{points[index][0]-normal[0]*half, points[index][1]-normal[1]*half}
	}
	for index in 0..<len(points)-1 {
		p0, p1 := left[index], left[index+1]
		q0, q1 := right[index], right[index+1]
		append_triangle(vertices, p0, q0, q1, color, color, color)
		append_triangle(vertices, p0, q1, p1, color, color, color)
		previous_normal := [2]f32{(p0[0]-q0[0])/(2*half), (p0[1]-q0[1])/(2*half)}
		next_normal := [2]f32{(p1[0]-q1[0])/(2*half), (p1[1]-q1[1])/(2*half)}
		outer_p0 := [2]f32{p0[0]+previous_normal[0]*fringe, p0[1]+previous_normal[1]*fringe}
		outer_p1 := [2]f32{p1[0]+next_normal[0]*fringe, p1[1]+next_normal[1]*fringe}
		outer_q0 := [2]f32{q0[0]-previous_normal[0]*fringe, q0[1]-previous_normal[1]*fringe}
		outer_q1 := [2]f32{q1[0]-next_normal[0]*fringe, q1[1]-next_normal[1]*fringe}
		append_triangle(vertices, p0, p1, outer_p1, color, color, transparent)
		append_triangle(vertices, p0, outer_p1, outer_p0, color, transparent, transparent)
		append_triangle(vertices, q0, outer_q1, q1, color, transparent, color)
		append_triangle(vertices, q0, outer_q0, outer_q1, color, transparent, transparent)
	}
	first_delta := [2]f32{points[1][0]-points[0][0], points[1][1]-points[0][1]}
	first_length := math.sqrt(first_delta[0]*first_delta[0]+first_delta[1]*first_delta[1])
	last_delta := [2]f32{points[len(points)-1][0]-points[len(points)-2][0], points[len(points)-1][1]-points[len(points)-2][1]}
	last_length := math.sqrt(last_delta[0]*last_delta[0]+last_delta[1]*last_delta[1])
	if first_length > 0.0001 {
		direction := [2]f32{first_delta[0]/first_length, first_delta[1]/first_length}
		outer_left := [2]f32{left[0][0]-direction[0]*fringe, left[0][1]-direction[1]*fringe}
		outer_right := [2]f32{right[0][0]-direction[0]*fringe, right[0][1]-direction[1]*fringe}
		append_triangle(vertices, left[0], right[0], outer_right, color, color, transparent)
		append_triangle(vertices, left[0], outer_right, outer_left, color, transparent, transparent)
	}
	if last_length > 0.0001 {
		direction := [2]f32{last_delta[0]/last_length, last_delta[1]/last_length}
		last := len(points)-1
		outer_left := [2]f32{left[last][0]+direction[0]*fringe, left[last][1]+direction[1]*fringe}
		outer_right := [2]f32{right[last][0]+direction[0]*fringe, right[last][1]+direction[1]*fringe}
		append_triangle(vertices, left[last], outer_right, right[last], color, transparent, color)
		append_triangle(vertices, left[last], outer_left, outer_right, color, transparent, transparent)
	}
}

// Bounded component-private contour: two cubic shoulders joined by a flat
// crown and an open baseline. Every vertex stays in the tab's own allocation,
// so its decoration cannot cover an adjacent label or close target.
Append_Connected_Tab :: proc(vertices: ^[dynamic]Vertex, bounds: alicorn.Rect, fill: alicorn.Color, opacity: f32, scale: f32) {
	if bounds.w <= 0 || bounds.h <= 0 { return }
	shoulder, crown := alicorn.connected_tab_contour_insets(bounds.w, bounds.h, scale)
	top := bounds.y+crown
	bottom := bounds.y+bounds.h
	color := [4]f32{fill.r, fill.g, fill.b, fill.a*opacity}
	transparent := color
	transparent[3] = 0
	fringe := f32(ROUNDED_ANTIALIAS_FRINGE)
	previous_x, previous_y := bounds.x, bottom
	for step in 1..=CONNECTED_TAB_STEPS {
		t := f32(step)/f32(CONNECTED_TAB_STEPS)
		u := 1-t
		// Cubic control points give horizontal tangents at both endpoints.
		x := bounds.x+shoulder*(3*u*u*t*0.48+3*u*t*t*0.52+t*t*t)
		y := bottom+(top-bottom)*(3*u*t*t+t*t*t)
		previous_right := bounds.x+bounds.w-(previous_x-bounds.x)
		right := bounds.x+bounds.w-(x-bounds.x)
		uv := [2]f32{0.5,0.5}
		append(vertices,
			Vertex{{previous_x,previous_y,0},color,uv}, Vertex{{previous_right,previous_y,0},color,uv}, Vertex{{right,y,0},color,uv},
			Vertex{{previous_x,previous_y,0},color,uv}, Vertex{{right,y,0},color,uv}, Vertex{{x,y,0},color,uv},
			Vertex{{previous_x,previous_y,0},color,uv}, Vertex{{x,y,0},color,uv}, Vertex{{x-fringe,y,0},transparent,uv},
			Vertex{{previous_x,previous_y,0},color,uv}, Vertex{{x-fringe,y,0},transparent,uv}, Vertex{{previous_x-fringe,previous_y,0},transparent,uv},
			Vertex{{previous_right,previous_y,0},color,uv}, Vertex{{right+fringe,y,0},transparent,uv}, Vertex{{right,y,0},color,uv},
			Vertex{{previous_right,previous_y,0},color,uv}, Vertex{{previous_right+fringe,previous_y,0},transparent,uv}, Vertex{{right+fringe,y,0},transparent,uv},
		)
		previous_x, previous_y = x,y
	}
	uv := [2]f32{0.5,0.5}
	left, right := bounds.x+shoulder, bounds.x+bounds.w-shoulder
	append(vertices,
		Vertex{{left,top,0},color,uv}, Vertex{{right,top,0},color,uv}, Vertex{{right,top-fringe,0},transparent,uv},
		Vertex{{left,top,0},color,uv}, Vertex{{right,top-fringe,0},transparent,uv}, Vertex{{left,top-fringe,0},transparent,uv},
	)
}

corner_radii_adjust :: proc(radii: alicorn.Surface_Corner_Radii, amount: f32) -> alicorn.Surface_Corner_Radii {
	adjust := proc(radius, amount: f32) -> f32 { return max(radius+amount, 0) if radius > 0 else 0 }
	return alicorn.Surface_Corner_Radii{
		adjust(radii.top_left, amount),
		adjust(radii.top_right, amount),
		adjust(radii.bottom_right, amount),
		adjust(radii.bottom_left, amount),
	}
}

rounded_contour_radii :: proc(bounds: alicorn.Rect, radii: alicorn.Surface_Corner_Radii, inset: f32) -> alicorn.Surface_Corner_Radii {
	width, height := max(bounds.w-2*inset, 0), max(bounds.h-2*inset, 0)
	return alicorn.surface_corner_radii_normalize(corner_radii_adjust(radii, -inset), width, height)
}

rounded_contour_point :: proc(bounds: alicorn.Rect, radii: alicorn.Surface_Corner_Radii, inset: f32, index: int) -> (point, normal: [2]f32) {
	contour_index := index % ROUNDED_CONTOUR_POINTS
	corner := contour_index / (ROUNDED_CORNER_SEGMENTS + 1)
	step := contour_index % (ROUNDED_CORNER_SEGMENTS + 1)
	left, top := bounds.x+inset, bounds.y+inset
	width, height := max(bounds.w-2*inset, 0), max(bounds.h-2*inset, 0)
	corner_radii := [4]f32{radii.top_left, radii.top_right, radii.bottom_right, radii.bottom_left}
	corner_radius := corner_radii[corner]
	centers := [4][2]f32{
		{left+corner_radius, top+corner_radius},
		{left+width-corner_radii[1], top+corner_radius},
		{left+width-corner_radii[2], top+height-corner_radius},
		{left+corner_radii[3], top+height-corner_radii[3]},
	}
	starts := [4]f32{3.141592653589793, 4.71238898038469, 0, 1.5707963267948966}
	angle := starts[corner] + f32(step)*1.5707963267948966/f32(ROUNDED_CORNER_SEGMENTS)
	normal = {math.cos(angle), math.sin(angle)}
	point = {centers[corner][0]+normal[0]*corner_radius, centers[corner][1]+normal[1]*corner_radius}
	return
}

append_rounded_ring :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	radii: alicorn.Surface_Corner_Radii,
	outer_inset, inner_inset: f32,
	outer_color, inner_color: [4]f32,
) {
	outer_radii := rounded_contour_radii(bounds, radii, outer_inset)
	inner_radii := rounded_contour_radii(bounds, radii, inner_inset)
	for i in 0..<ROUNDED_CONTOUR_POINTS {
		next := (i+1) % ROUNDED_CONTOUR_POINTS
		outer_a, _ := rounded_contour_point(bounds, outer_radii, outer_inset, i)
		outer_b, _ := rounded_contour_point(bounds, outer_radii, outer_inset, next)
		inner_a, _ := rounded_contour_point(bounds, inner_radii, inner_inset, i)
		inner_b, _ := rounded_contour_point(bounds, inner_radii, inner_inset, next)
		append(vertices,
			Vertex{[3]f32{outer_a[0], outer_a[1], 0}, outer_color, {0.5, 0.5}},
			Vertex{[3]f32{outer_b[0], outer_b[1], 0}, outer_color, {0.5, 0.5}},
			Vertex{[3]f32{inner_b[0], inner_b[1], 0}, inner_color, {0.5, 0.5}},
			Vertex{[3]f32{outer_a[0], outer_a[1], 0}, outer_color, {0.5, 0.5}},
			Vertex{[3]f32{inner_b[0], inner_b[1], 0}, inner_color, {0.5, 0.5}},
			Vertex{[3]f32{inner_a[0], inner_a[1], 0}, inner_color, {0.5, 0.5}},
		)
	}
}

append_rounded_tinted_ring :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	radii: alicorn.Surface_Corner_Radii,
	outer_inset, inner_inset: f32,
	fill: alicorn.Color,
	physical_height: f32,
	strength, max_amount, opacity: f32,
) {
	outer_radii := rounded_contour_radii(bounds, radii, outer_inset)
	inner_radii := rounded_contour_radii(bounds, radii, inner_inset)
	for i in 0..<ROUNDED_CONTOUR_POINTS {
		next := (i+1) % ROUNDED_CONTOUR_POINTS
		outer_a, normal_a := rounded_contour_point(bounds, outer_radii, outer_inset, i)
		outer_b, normal_b := rounded_contour_point(bounds, outer_radii, outer_inset, next)
		inner_a, _ := rounded_contour_point(bounds, inner_radii, inner_inset, i)
		inner_b, _ := rounded_contour_point(bounds, inner_radii, inner_inset, next)
		color_a := material_edge_tint(fill, physical_height, normal_a[0], normal_a[1], strength, max_amount)
		color_b := material_edge_tint(fill, physical_height, normal_b[0], normal_b[1], strength, max_amount)
		color_a[3] *= opacity
		color_b[3] *= opacity
		append(vertices,
			Vertex{[3]f32{outer_a[0], outer_a[1], 0}, color_a, {0.5, 0.5}},
			Vertex{[3]f32{outer_b[0], outer_b[1], 0}, color_b, {0.5, 0.5}},
			Vertex{[3]f32{inner_b[0], inner_b[1], 0}, color_b, {0.5, 0.5}},
			Vertex{[3]f32{outer_a[0], outer_a[1], 0}, color_a, {0.5, 0.5}},
			Vertex{[3]f32{inner_b[0], inner_b[1], 0}, color_b, {0.5, 0.5}},
			Vertex{[3]f32{inner_a[0], inner_a[1], 0}, color_a, {0.5, 0.5}},
		)
	}
}

append_rounded_fill :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	radii: alicorn.Surface_Corner_Radii,
	color: [4]f32,
) {
	if bounds.w <= 0 || bounds.h <= 0 || color[3] <= 0 { return }
	center := [2]f32{bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5}
	contour_radii := rounded_contour_radii(bounds, radii, 0)
	for i in 0..<ROUNDED_CONTOUR_POINTS {
		next := (i+1) % ROUNDED_CONTOUR_POINTS
		a, _ := rounded_contour_point(bounds, contour_radii, 0, i)
		b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
		append(vertices,
			Vertex{[3]f32{center[0], center[1], 0}, color, {0.5, 0.5}},
			Vertex{[3]f32{a[0], a[1], 0}, color, {0.5, 0.5}},
			Vertex{[3]f32{b[0], b[1], 0}, color, {0.5, 0.5}},
		)
	}
	transparent := color
	transparent[3] = 0
	append_rounded_ring(vertices, bounds, radii, -ROUNDED_ANTIALIAS_FRINGE, 0, transparent, color)
}

Gradient_Color_At :: proc(
	start, end: alicorn.Color,
	axis: alicorn.Surface_Gradient_Axis,
	bounds: alicorn.Rect,
	x, y, opacity: f32,
	inverse_extent: f32,
) -> [4]f32 {
	t := f32(0)
	if axis == .Horizontal {
		t = clamp((x-bounds.x)*inverse_extent, 0, 1)
	} else if axis == .Vertical {
		t = clamp((y-bounds.y)*inverse_extent, 0, 1)
	}
	return [4]f32{
		start.r+(end.r-start.r)*t,
		start.g+(end.g-start.g)*t,
		start.b+(end.b-start.b)*t,
		(start.a+(end.a-start.a)*t)*opacity,
	}
}

Append_Gradient_Quad :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	start: alicorn.Color,
	gradient: alicorn.Surface_Gradient,
	opacity: f32,
) {
	if bounds.w <= 0 || bounds.h <= 0 || start.a <= 0 { return }
	if gradient.axis == .None {
		Append_Quad(vertices, bounds.x, bounds.y, bounds.x+bounds.w, bounds.y+bounds.h,
			[4]f32{start.r, start.g, start.b, start.a*opacity})
		return
	}
	if !alicorn.Surface_Gradient_Is_Valid(start, gradient) {
		Append_Quad(vertices, bounds.x, bounds.y, bounds.x+bounds.w, bounds.y+bounds.h,
			[4]f32{start.r, start.g, start.b, start.a*opacity})
		return
	}
	x0, y0 := bounds.x, bounds.y
	x1, y1 := bounds.x+bounds.w, bounds.y+bounds.h
	inverse_extent := f32(1)/bounds.w
	if gradient.axis == .Vertical { inverse_extent = f32(1)/bounds.h }
	color00 := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, x0, y0, opacity, inverse_extent)
	color10 := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, x1, y0, opacity, inverse_extent)
	color11 := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, x1, y1, opacity, inverse_extent)
	color01 := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, x0, y1, opacity, inverse_extent)
	uv := [2]f32{0.5, 0.5}
	append(vertices,
		Vertex{[3]f32{x0, y0, 0}, color00, uv},
		Vertex{[3]f32{x1, y0, 0}, color10, uv},
		Vertex{[3]f32{x1, y1, 0}, color11, uv},
		Vertex{[3]f32{x0, y0, 0}, color00, uv},
		Vertex{[3]f32{x1, y1, 0}, color11, uv},
		Vertex{[3]f32{x0, y1, 0}, color01, uv},
	)
}

Issue248_Gradient_Mesh_Point :: struct {
	position: [2]f32,
	coverage: f32,
}

issue248_gradient_coordinate :: proc(
	gradient: alicorn.Issue248_Linear_Gradient,
	bounds: alicorn.Rect,
	point: [2]f32,
) -> f32 {
	if gradient.kind == .Radial {
		field := alicorn.issue248_radial_gradient{
			center=gradient.center,
			radii=gradient.radii,
			count=gradient.count,
			stops=gradient.stops,
		}
		return alicorn.issue248_radial_gradient_coordinate(bounds, field, point)
	}
	if gradient.axis == .Horizontal {
		if bounds.w <= 0 { return 0 }
		return clamp((point[0]-bounds.x)/bounds.w, 0, 1)
	}
	if bounds.h <= 0 { return 0 }
	return clamp((point[1]-bounds.y)/bounds.h, 0, 1)
}

issue248_gradient_vertex :: proc(
	point: Issue248_Gradient_Mesh_Point,
	bounds: alicorn.Rect,
	gradient: alicorn.Issue248_Linear_Gradient,
	opacity: f32,
	shader_gradient_index: u32,
) -> Vertex {
	t := issue248_gradient_coordinate(gradient, bounds, point.position)
	if shader_gradient_index > 0 {
		// RGB and alpha are supplied by the shader stop table; the input alpha
		// carries only the rounded-edge coverage and owner opacity.
		field := [2]f32{t, 0}
		is_radial := f32(0)
		if gradient.kind == .Radial {
			radial := alicorn.issue248_radial_gradient{
				center=gradient.center,
				radii=gradient.radii,
				count=gradient.count,
				stops=gradient.stops,
			}
			field = alicorn.issue248_radial_gradient_field_vector(bounds, radial, point.position)
			is_radial = 1
		}
		return Vertex{
			position=[3]f32{point.position[0], point.position[1], 0},
			// A value above one is a 1-based table ID; ordinary surface colors
			// stay in [0,1] and therefore retain the shader's no-gradient path.
			color=[4]f32{f32(shader_gradient_index+1), is_radial, 0, point.coverage*opacity},
			// UV carries normalized linear t or the elliptical radial field vector.
			uv=field,
		}
	}
	color := alicorn.issue248_gradient_color_at(gradient, t)
	return Vertex{
		position=[3]f32{point.position[0], point.position[1], 0},
		color=[4]f32{color.r, color.g, color.b, color.a*point.coverage*opacity},
		uv=[2]f32{t, 0.5},
	}
}

issue248_gradient_clip_half_plane :: proc(
	input: [8]Issue248_Gradient_Mesh_Point,
	input_count: int,
	axis: int,
	threshold: f32,
	keep_greater: bool,
) -> (output: [8]Issue248_Gradient_Mesh_Point, output_count: int) {
	if input_count <= 0 { return }
	previous := input[input_count-1]
	previous_delta := previous.position[axis]-threshold
	previous_inside := previous_delta >= 0 if keep_greater else previous_delta <= 0
	for current_index in 0..<input_count {
		current := input[current_index]
		current_delta := current.position[axis]-threshold
		current_inside := current_delta >= 0 if keep_greater else current_delta <= 0
		if current_inside != previous_inside {
			denominator := current.position[axis]-previous.position[axis]
			if abs(denominator) > 0.000001 && output_count < len(output) {
				amount := clamp((threshold-previous.position[axis])/denominator, 0, 1)
				output[output_count] = Issue248_Gradient_Mesh_Point{
					position={
						previous.position[0]+(current.position[0]-previous.position[0])*amount,
						previous.position[1]+(current.position[1]-previous.position[1])*amount,
					},
					coverage=previous.coverage+(current.coverage-previous.coverage)*amount,
				}
				output_count += 1
			}
		}
		if current_inside && output_count < len(output) {
			output[output_count] = current
			output_count += 1
		}
		previous, previous_inside = current, current_inside
	}
	return
}

issue248_gradient_emit_triangle :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	gradient: alicorn.Issue248_Linear_Gradient,
	opacity: f32,
	shader_gradient_index: u32,
	a, b, c: Issue248_Gradient_Mesh_Point,
) {
	if shader_gradient_index > 0 {
		append(vertices,
			issue248_gradient_vertex(a, bounds, gradient, opacity, shader_gradient_index),
			issue248_gradient_vertex(b, bounds, gradient, opacity, shader_gradient_index),
			issue248_gradient_vertex(c, bounds, gradient, opacity, shader_gradient_index),
		)
		return
	}
	if gradient.kind == .Radial {
		// This path is the bounded CPU fallback for SDL GPU drivers without the
		// Metal shader and for callers that explicitly request CPU references.
		// The wrapper subdivides before sampling, so fragment interpolation stays
		// locally smooth without adding radial data to retained records.
		append(vertices,
			issue248_gradient_vertex(a, bounds, gradient, opacity, 0),
			issue248_gradient_vertex(b, bounds, gradient, opacity, 0),
			issue248_gradient_vertex(c, bounds, gradient, opacity, 0),
		)
		return
	}
	axis := 0
	start, extent := bounds.x, bounds.w
	if gradient.axis == .Vertical { axis, start, extent = 1, bounds.y, bounds.h }
	if extent <= 0 { return }
	original: [8]Issue248_Gradient_Mesh_Point
	original[0], original[1], original[2] = a, b, c
	for stop_index in 0..<int(gradient.count)-1 {
		// Gradient coordinates clamp outside [0, 1]. Keep the rounded
		// antialias fringe beyond the first/last stop instead of cropping it
		// to the owner bounds; the endpoint colors cover that fringe too.
		lowered, lowered_count := original, 3
		if stop_index > 0 {
			lower := gradient.stops[stop_index].position
			lowered, lowered_count = issue248_gradient_clip_half_plane(
				original, 3, axis, start+extent*lower, true,
			)
		}
		clipped, clipped_count := lowered, lowered_count
		if stop_index < int(gradient.count)-2 {
			upper := gradient.stops[stop_index+1].position
			clipped, clipped_count = issue248_gradient_clip_half_plane(
				lowered, lowered_count, axis, start+extent*upper, false,
			)
		}
		if clipped_count < 3 { continue }
		for point_index in 1..<clipped_count-1 {
			append(vertices,
				issue248_gradient_vertex(clipped[0], bounds, gradient, opacity, 0),
				issue248_gradient_vertex(clipped[point_index], bounds, gradient, opacity, 0),
				issue248_gradient_vertex(clipped[point_index+1], bounds, gradient, opacity, 0),
			)
		}
	}
}

issue248_gradient_barycentric_point :: proc(
	a, b, c: Issue248_Gradient_Mesh_Point,
	i, j, divisions: int,
) -> Issue248_Gradient_Mesh_Point {
	u, v := f32(i)/f32(divisions), f32(j)/f32(divisions)
	return Issue248_Gradient_Mesh_Point{
		position={
			a.position[0]+(b.position[0]-a.position[0])*u+(c.position[0]-a.position[0])*v,
			a.position[1]+(b.position[1]-a.position[1])*u+(c.position[1]-a.position[1])*v,
		},
		coverage=a.coverage+(b.coverage-a.coverage)*u+(c.coverage-a.coverage)*v,
	}
}

issue248_gradient_tessellate_triangle :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	gradient: alicorn.Issue248_Linear_Gradient,
	opacity: f32,
	shader_gradient_index: u32,
	a, b, c: Issue248_Gradient_Mesh_Point,
) {
	if gradient.kind != .Radial || shader_gradient_index > 0 {
		issue248_gradient_emit_triangle(vertices, bounds, gradient, opacity, shader_gradient_index, a, b, c)
		return
	}
	N :: ISSUE248_CPU_RADIAL_GRADIENT_SUBDIVISIONS
	for row in 0..<N {
		for column in 0..<N-row {
			p00 := issue248_gradient_barycentric_point(a, b, c, column, row, N)
			p10 := issue248_gradient_barycentric_point(a, b, c, column+1, row, N)
			p01 := issue248_gradient_barycentric_point(a, b, c, column, row+1, N)
			issue248_gradient_emit_triangle(vertices, bounds, gradient, opacity, 0, p00, p10, p01)
			if column+row < N-1 {
				p11 := issue248_gradient_barycentric_point(a, b, c, column+1, row+1, N)
				issue248_gradient_emit_triangle(vertices, bounds, gradient, opacity, 0, p10, p11, p01)
			}
		}
	}
}

Issue248_Gradient_Triangle_Vertex_Count :: proc(
	bounds: alicorn.Rect,
	gradient: alicorn.Issue248_Linear_Gradient,
	a, b, c: Issue248_Gradient_Mesh_Point,
) -> int {
	if bounds.w <= 0 || bounds.h <= 0 || gradient.count < 2 { return 0 }
	if gradient.kind == .Radial {
		return ISSUE248_CPU_RADIAL_GRADIENT_SUBDIVISIONS*ISSUE248_CPU_RADIAL_GRADIENT_SUBDIVISIONS*3
	}
	axis := 0
	start, extent := bounds.x, bounds.w
	if gradient.axis == .Vertical { axis, start, extent = 1, bounds.y, bounds.h }
	if extent <= 0 { return 0 }
	original: [8]Issue248_Gradient_Mesh_Point
	original[0], original[1], original[2] = a, b, c
	vertex_count := 0
	for stop_index in 0..<int(gradient.count)-1 {
		lowered, lowered_count := original, 3
		if stop_index > 0 {
			lower := gradient.stops[stop_index].position
			lowered, lowered_count = issue248_gradient_clip_half_plane(
				original, 3, axis, start+extent*lower, true,
			)
		}
		clipped, clipped_count := lowered, lowered_count
		if stop_index < int(gradient.count)-2 {
			upper := gradient.stops[stop_index+1].position
			clipped, clipped_count = issue248_gradient_clip_half_plane(
				lowered, lowered_count, axis, start+extent*upper, false,
			)
		}
		if clipped_count >= 3 { vertex_count += (clipped_count-2)*3 }
	}
	return vertex_count
}

Issue248_Gradient_Quad_Vertex_Count :: proc(
	bounds: alicorn.Rect,
	gradient: alicorn.Issue248_Linear_Gradient,
) -> int {
	points := [4]Issue248_Gradient_Mesh_Point{
		{{bounds.x, bounds.y}, 1},
		{{bounds.x+bounds.w, bounds.y}, 1},
		{{bounds.x+bounds.w, bounds.y+bounds.h}, 1},
		{{bounds.x, bounds.y+bounds.h}, 1},
	}
	return Issue248_Gradient_Triangle_Vertex_Count(bounds, gradient, points[0], points[1], points[2]) +
		Issue248_Gradient_Triangle_Vertex_Count(bounds, gradient, points[0], points[2], points[3])
}

Issue248_Rounded_Gradient_Vertex_Count :: proc(
	bounds: alicorn.Rect,
	radii: alicorn.Surface_Corner_Radii,
	gradient: alicorn.Issue248_Linear_Gradient,
) -> int {
	if bounds.w <= 0 || bounds.h <= 0 || gradient.count < 2 { return 0 }
	if gradient.kind == .Radial {
		// Each rounded fan wedge gets a bounded radial strip mesh, plus its
	// original two-triangle antialias fringe.
		return ROUNDED_CONTOUR_POINTS*(ISSUE248_CPU_RADIAL_ROUNDED_SUBDIVISIONS*2+2)*3
	}
	contour_radii := alicorn.surface_corner_radii_normalize(radii, bounds.w, bounds.h)
	center := [2]f32{bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5}
	vertex_count := 0
	for index in 0..<ROUNDED_CONTOUR_POINTS {
		next := (index+1) % ROUNDED_CONTOUR_POINTS
		a, _ := rounded_contour_point(bounds, contour_radii, 0, index)
		b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
		vertex_count += Issue248_Gradient_Triangle_Vertex_Count(bounds, gradient,
			Issue248_Gradient_Mesh_Point{center, 1},
			Issue248_Gradient_Mesh_Point{a, 1},
			Issue248_Gradient_Mesh_Point{b, 1},
		)
	}
	outer_radii := rounded_contour_radii(bounds, contour_radii, -ROUNDED_ANTIALIAS_FRINGE)
	for index in 0..<ROUNDED_CONTOUR_POINTS {
		next := (index+1) % ROUNDED_CONTOUR_POINTS
		outer_a, _ := rounded_contour_point(bounds, outer_radii, -ROUNDED_ANTIALIAS_FRINGE, index)
		outer_b, _ := rounded_contour_point(bounds, outer_radii, -ROUNDED_ANTIALIAS_FRINGE, next)
		inner_a, _ := rounded_contour_point(bounds, contour_radii, 0, index)
		inner_b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
		vertex_count += Issue248_Gradient_Triangle_Vertex_Count(bounds, gradient,
			Issue248_Gradient_Mesh_Point{outer_a, 0},
			Issue248_Gradient_Mesh_Point{outer_b, 0},
			Issue248_Gradient_Mesh_Point{inner_b, 1},
		)
		vertex_count += Issue248_Gradient_Triangle_Vertex_Count(bounds, gradient,
			Issue248_Gradient_Mesh_Point{outer_a, 0},
			Issue248_Gradient_Mesh_Point{inner_b, 1},
			Issue248_Gradient_Mesh_Point{inner_a, 1},
		)
	}
	return vertex_count
}

// Append_Issue248_Gradient_Quad is the exact CPU-tessellated reference and the
// GPU mesh builder for rectangular multi-stop fills. The GPU variant emits one
// quad with shader coordinates; the CPU variant cuts at every stop boundary.
Append_Issue248_Gradient_Quad :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	gradient: alicorn.Issue248_Linear_Gradient,
	opacity: f32,
	shader_gradient_index: u32 = 0,
) {
	if bounds.w <= 0 || bounds.h <= 0 || gradient.count < 2 || opacity <= 0 { return }
	points := [4]Issue248_Gradient_Mesh_Point{
		{{bounds.x, bounds.y}, 1},
		{{bounds.x+bounds.w, bounds.y}, 1},
		{{bounds.x+bounds.w, bounds.y+bounds.h}, 1},
		{{bounds.x, bounds.y+bounds.h}, 1},
	}
	issue248_gradient_tessellate_triangle(vertices, bounds, gradient, opacity, shader_gradient_index,
		points[0], points[1], points[2])
	issue248_gradient_tessellate_triangle(vertices, bounds, gradient, opacity, shader_gradient_index,
		points[0], points[2], points[3])
}

// Rounded fills use the same bounded contour and antialias fringe as the
// existing two-stop path. The CPU oracle clips each triangle at stop positions;
// the GPU path keeps the geometry and evaluates the same normalized field.
Append_Issue248_Rounded_Gradient_Fill :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	radii: alicorn.Surface_Corner_Radii,
	gradient: alicorn.Issue248_Linear_Gradient,
	opacity: f32,
	shader_gradient_index: u32 = 0,
) {
	if bounds.w <= 0 || bounds.h <= 0 || gradient.count < 2 || opacity <= 0 { return }
	contour_radii := alicorn.surface_corner_radii_normalize(radii, bounds.w, bounds.h)
	center := [2]f32{bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5}
	if gradient.kind == .Radial && shader_gradient_index == 0 {
		for index in 0..<ROUNDED_CONTOUR_POINTS {
			next := (index+1) % ROUNDED_CONTOUR_POINTS
			a, _ := rounded_contour_point(bounds, contour_radii, 0, index)
			b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
			for step in 0..<ISSUE248_CPU_RADIAL_ROUNDED_SUBDIVISIONS {
				inner_t := f32(step)/ISSUE248_CPU_RADIAL_ROUNDED_SUBDIVISIONS
				outer_t := f32(step+1)/ISSUE248_CPU_RADIAL_ROUNDED_SUBDIVISIONS
				inner_a := [2]f32{center[0]+(a[0]-center[0])*inner_t, center[1]+(a[1]-center[1])*inner_t}
				inner_b := [2]f32{center[0]+(b[0]-center[0])*inner_t, center[1]+(b[1]-center[1])*inner_t}
				outer_a := [2]f32{center[0]+(a[0]-center[0])*outer_t, center[1]+(a[1]-center[1])*outer_t}
				outer_b := [2]f32{center[0]+(b[0]-center[0])*outer_t, center[1]+(b[1]-center[1])*outer_t}
				issue248_gradient_emit_triangle(vertices, bounds, gradient, opacity, 0,
					Issue248_Gradient_Mesh_Point{inner_a, 1},
					Issue248_Gradient_Mesh_Point{outer_a, 1},
					Issue248_Gradient_Mesh_Point{outer_b, 1})
				issue248_gradient_emit_triangle(vertices, bounds, gradient, opacity, 0,
					Issue248_Gradient_Mesh_Point{inner_a, 1},
					Issue248_Gradient_Mesh_Point{outer_b, 1},
					Issue248_Gradient_Mesh_Point{inner_b, 1})
			}
		}
		outer_radii := rounded_contour_radii(bounds, contour_radii, -ROUNDED_ANTIALIAS_FRINGE)
		for index in 0..<ROUNDED_CONTOUR_POINTS {
			next := (index+1) % ROUNDED_CONTOUR_POINTS
			outer_a, _ := rounded_contour_point(bounds, outer_radii, -ROUNDED_ANTIALIAS_FRINGE, index)
			outer_b, _ := rounded_contour_point(bounds, outer_radii, -ROUNDED_ANTIALIAS_FRINGE, next)
			inner_a, _ := rounded_contour_point(bounds, contour_radii, 0, index)
			inner_b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
			issue248_gradient_emit_triangle(vertices, bounds, gradient, opacity, 0,
				Issue248_Gradient_Mesh_Point{outer_a, 0},
				Issue248_Gradient_Mesh_Point{outer_b, 0},
				Issue248_Gradient_Mesh_Point{inner_b, 1})
			issue248_gradient_emit_triangle(vertices, bounds, gradient, opacity, 0,
				Issue248_Gradient_Mesh_Point{outer_a, 0},
				Issue248_Gradient_Mesh_Point{inner_b, 1},
				Issue248_Gradient_Mesh_Point{inner_a, 1})
		}
		return
	}
	for index in 0..<ROUNDED_CONTOUR_POINTS {
		next := (index+1) % ROUNDED_CONTOUR_POINTS
		a, _ := rounded_contour_point(bounds, contour_radii, 0, index)
		b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
		issue248_gradient_tessellate_triangle(vertices, bounds, gradient, opacity, shader_gradient_index,
			Issue248_Gradient_Mesh_Point{center, 1},
			Issue248_Gradient_Mesh_Point{a, 1},
			Issue248_Gradient_Mesh_Point{b, 1})
	}
	outer_radii := rounded_contour_radii(bounds, contour_radii, -ROUNDED_ANTIALIAS_FRINGE)
	for index in 0..<ROUNDED_CONTOUR_POINTS {
		next := (index+1) % ROUNDED_CONTOUR_POINTS
		outer_a, _ := rounded_contour_point(bounds, outer_radii, -ROUNDED_ANTIALIAS_FRINGE, index)
		outer_b, _ := rounded_contour_point(bounds, outer_radii, -ROUNDED_ANTIALIAS_FRINGE, next)
		inner_a, _ := rounded_contour_point(bounds, contour_radii, 0, index)
		inner_b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
		issue248_gradient_tessellate_triangle(vertices, bounds, gradient, opacity, shader_gradient_index,
			Issue248_Gradient_Mesh_Point{outer_a, 0},
			Issue248_Gradient_Mesh_Point{outer_b, 0},
			Issue248_Gradient_Mesh_Point{inner_b, 1})
		issue248_gradient_tessellate_triangle(vertices, bounds, gradient, opacity, shader_gradient_index,
			Issue248_Gradient_Mesh_Point{outer_a, 0},
			Issue248_Gradient_Mesh_Point{inner_b, 1},
			Issue248_Gradient_Mesh_Point{inner_a, 1})
	}
}

append_rounded_gradient_fill :: proc(
	vertices: ^[dynamic]Vertex,
	bounds: alicorn.Rect,
	radii: alicorn.Surface_Corner_Radii,
	start: alicorn.Color,
	gradient: alicorn.Surface_Gradient,
	opacity: f32,
) {
	if bounds.w <= 0 || bounds.h <= 0 || start.a <= 0 { return }
	contour_radii := alicorn.surface_corner_radii_normalize(radii, bounds.w, bounds.h)
	if gradient.axis == .None || !alicorn.Surface_Gradient_Is_Valid(start, gradient) {
		append_rounded_fill(vertices, bounds, contour_radii,
			[4]f32{start.r, start.g, start.b, start.a*opacity})
		return
	}
	inverse_extent := f32(1)/bounds.w
	if gradient.axis == .Vertical { inverse_extent = f32(1)/bounds.h }
	center := [2]f32{bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5}
	center_color := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, center[0], center[1], opacity, inverse_extent)
	for i in 0..<ROUNDED_CONTOUR_POINTS {
		next := (i+1) % ROUNDED_CONTOUR_POINTS
		a, _ := rounded_contour_point(bounds, contour_radii, 0, i)
		b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
		color_a := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, a[0], a[1], opacity, inverse_extent)
		color_b := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, b[0], b[1], opacity, inverse_extent)
		append(vertices,
			Vertex{[3]f32{center[0], center[1], 0}, center_color, {0.5, 0.5}},
			Vertex{[3]f32{a[0], a[1], 0}, color_a, {0.5, 0.5}},
			Vertex{[3]f32{b[0], b[1], 0}, color_b, {0.5, 0.5}},
		)
	}
	// Preserve the existing antialias fringe topology and vertex count while
	// carrying each contour point's local gradient color through its inner edge.
	outer_radii := rounded_contour_radii(bounds, contour_radii, -ROUNDED_ANTIALIAS_FRINGE)
	for i in 0..<ROUNDED_CONTOUR_POINTS {
		next := (i+1) % ROUNDED_CONTOUR_POINTS
		outer_a, _ := rounded_contour_point(bounds, outer_radii, -ROUNDED_ANTIALIAS_FRINGE, i)
		outer_b, _ := rounded_contour_point(bounds, outer_radii, -ROUNDED_ANTIALIAS_FRINGE, next)
		inner_a, _ := rounded_contour_point(bounds, contour_radii, 0, i)
		inner_b, _ := rounded_contour_point(bounds, contour_radii, 0, next)
		outer_color_a := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, inner_a[0], inner_a[1], opacity, inverse_extent)
		outer_color_b := Gradient_Color_At(start, gradient.end, gradient.axis, bounds, inner_b[0], inner_b[1], opacity, inverse_extent)
		inner_color_a, inner_color_b := outer_color_a, outer_color_b
		outer_color_a[3], outer_color_b[3] = 0, 0
		append(vertices,
			Vertex{[3]f32{outer_a[0], outer_a[1], 0}, outer_color_a, {0.5, 0.5}},
			Vertex{[3]f32{outer_b[0], outer_b[1], 0}, outer_color_b, {0.5, 0.5}},
			Vertex{[3]f32{inner_b[0], inner_b[1], 0}, inner_color_b, {0.5, 0.5}},
			Vertex{[3]f32{outer_a[0], outer_a[1], 0}, outer_color_a, {0.5, 0.5}},
			Vertex{[3]f32{inner_b[0], inner_b[1], 0}, inner_color_b, {0.5, 0.5}},
			Vertex{[3]f32{inner_a[0], inner_a[1], 0}, inner_color_a, {0.5, 0.5}},
		)
	}
}

Append_Rounded_Material_Surface :: proc(
	vertices: ^[dynamic]Vertex,
	base, shadow: alicorn.Rect,
	fill: alicorn.Color,
	material: alicorn.Style_Material,
	physical_height, opacity: f32,
	shape: alicorn.Surface_Shape,
	stroke := alicorn.Paint_Stroke{},
	stroke_placement := alicorn.Paint_Stroke_Placement.Centered,
	gradient := alicorn.SURFACE_GRADIENT_NONE,
	multi_gradient := alicorn.ISSUE248_GRADIENT_DISABLED,
	shader_gradient_index: u32 = 0,
) {
	if base.w <= 0 || base.h <= 0 { return }
	radii := alicorn.surface_corner_radii_normalize(alicorn.surface_shape_corner_radii(shape), base.w, base.h)
	height_factor := material_height_factor(physical_height)
	if material.kind == .Analytic_Relief && physical_height > 0 && material.outer_shadow_radius > 0 && material.outer_shadow_strength > 0 {
		expand := max(material.outer_shadow_radius, 0)
		outer := [4]f32{0, 0, 0, material.outer_shadow_strength*0.07*height_factor*opacity}
		middle := [4]f32{0, 0, 0, material.outer_shadow_strength*0.12*height_factor*opacity}
		append_rounded_fill(vertices, shadow, corner_radii_adjust(radii, expand), outer)
		mid := alicorn.Rect{
			shadow.x+(base.x-shadow.x)*0.5,
			shadow.y+(base.y-shadow.y)*0.5,
			shadow.w-(base.x-shadow.x)*0.5-(shadow.x+shadow.w-base.x-base.w)*0.5,
			shadow.h-(base.y-shadow.y)*0.5-(shadow.y+shadow.h-base.y-base.h)*0.5,
		}
		append_rounded_fill(vertices, mid, corner_radii_adjust(radii, expand*0.5), middle)
	}

	if multi_gradient.count > 0 {
		Append_Issue248_Rounded_Gradient_Fill(
			vertices, base, radii, multi_gradient, opacity, shader_gradient_index,
		)
	} else if gradient.axis == .None {
		append_rounded_fill(vertices, base, radii, [4]f32{fill.r, fill.g, fill.b, fill.a*opacity})
	} else {
		append_rounded_gradient_fill(vertices, base, radii, fill, gradient, opacity)
	}
	bevel_width := min(max(material.bevel_width, 0), min(base.w, base.h)*0.5)
	if material.kind == .Analytic_Relief && physical_height != 0 {
		if bevel_width > 0 && material.bevel_strength > 0 {
			append_rounded_tinted_ring(vertices, base, radii, 0, bevel_width,
				fill, physical_height, material.bevel_strength, 0.22, opacity)
		}
		if material.inner_shadow_strength > 0 {
			inner_width := min(max(bevel_width, 1), min(base.w, base.h)*0.5)
			append_rounded_tinted_ring(vertices, base, radii, bevel_width, bevel_width+inner_width,
				fill, physical_height, material.inner_shadow_strength, 0.18, opacity)
		}
	}

	if stroke.width > 0 {
		stroke_color := [4]f32{stroke.color.r, stroke.color.g, stroke.color.b, stroke.color.a*opacity}
		transparent_stroke := stroke_color
		transparent_stroke[3] = 0
		inside := stroke.width*0.5
		outside := stroke.width*0.5
		if stroke_placement == .Inside {
			inside, outside = stroke.width, 0
		} else if stroke_placement == .Outside {
			inside, outside = 0, stroke.width
		}
		inside = min(inside, min(base.w, base.h)*0.5)
		append_rounded_ring(vertices, base, radii, -outside-ROUNDED_ANTIALIAS_FRINGE, -outside, transparent_stroke, stroke_color)
		append_rounded_ring(vertices, base, radii, -outside, inside, stroke_color, stroke_color)
		append_rounded_ring(vertices, base, radii, inside, inside+ROUNDED_ANTIALIAS_FRINGE, stroke_color, transparent_stroke)
	}

}

material_tint :: proc(color: alicorn.Color, toward_white: bool, amount: f32) -> [4]f32 {
	mix := clamp(amount, 0, 1)
	if toward_white {
		return [4]f32{
			color.r+(1-color.r)*mix,
			color.g+(1-color.g)*mix,
			color.b+(1-color.b)*mix,
			color.a,
		}
	}
	return [4]f32{color.r*(1-mix), color.g*(1-mix), color.b*(1-mix), color.a}
}

material_height_factor :: proc(physical_height: f32) -> f32 {
	return clamp(abs(physical_height), 0, 2) * 0.5
}

material_edge_tint :: proc(
	fill: alicorn.Color,
	physical_height: f32,
	normal_x, normal_y: f32,
	strength, max_amount: f32,
) -> [4]f32 {
	// Dot the edge normal with a normalized upper-left light direction. A
	// negative height turns the same geometry into a recess by inverting the
	// response; zero height returns to the flat path before this is called.
	response := -(normal_x + normal_y) * MATERIAL_LIGHT_COMPONENT
	if physical_height < 0 { response = -response }
	amount := abs(response) * strength * max_amount * material_height_factor(physical_height)
	return material_tint(fill, response > 0, amount)
}

append_material_edge :: proc(
	vertices: ^[dynamic]Vertex,
	x0, y0, x1, y1: f32,
	color: [4]f32,
) {
	if x1 <= x0 || y1 <= y0 { return }
	Append_Quad(vertices, x0, y0, x1, y1, color)
}

Append_Rect_Stroke :: proc(
	vertices: ^[dynamic]Vertex,
	base: alicorn.Rect,
	stroke: alicorn.Paint_Stroke,
	opacity: f32,
	stroke_placement := alicorn.Paint_Stroke_Placement.Centered,
	top_edge_gap := [2]f32{},
	gradient := alicorn.SURFACE_GRADIENT_NONE,
) {
	if stroke.width <= 0 || base.w <= 0 || base.h <= 0 { return }
	inside := stroke.width*0.5
	outside := stroke.width*0.5
	if stroke_placement == .Inside {
		inside, outside = stroke.width, 0
	} else if stroke_placement == .Outside {
		inside, outside = 0, stroke.width
	}
	inside = min(inside, min(base.w, base.h)*0.5)
	color := [4]f32{stroke.color.r, stroke.color.g, stroke.color.b, stroke.color.a*opacity}
	left := base.x-outside
	top := base.y-outside
	right := base.x+base.w+outside
	bottom := base.y+base.h+outside
	append_top_edge(vertices, left, top, right, base.y+inside, color, top_edge_gap)
	append_material_edge(vertices, left, base.y+base.h-inside, right, bottom, color)
	append_material_edge(vertices, left, base.y+inside, base.x+inside, base.y+base.h-inside, color)
	append_material_edge(vertices, base.x+base.w-inside, base.y+inside, right, base.y+base.h-inside, color)
}

Append_Material_Surface :: proc(
	vertices: ^[dynamic]Vertex,
	base, shadow: alicorn.Rect,
	fill: alicorn.Color,
	material: alicorn.Style_Material,
	physical_height: f32,
	opacity: f32,
	stroke := alicorn.Paint_Stroke{},
	stroke_placement := alicorn.Paint_Stroke_Placement.Centered,
	top_edge_gap := [2]f32{},
	gradient := alicorn.SURFACE_GRADIENT_NONE,
	multi_gradient := alicorn.ISSUE248_GRADIENT_DISABLED,
	shader_gradient_index: u32 = 0,
) {
	if base.w <= 0 || base.h <= 0 { return }
	if material.kind != .Analytic_Relief || physical_height == 0 {
		// Keep flat and zero-height surfaces exactly on the original one-quad
		// path: no shadow/bevel geometry and no intermediate material work.
		if multi_gradient.count > 0 {
			Append_Issue248_Gradient_Quad(vertices, base, multi_gradient, opacity, shader_gradient_index)
		} else {
			Append_Gradient_Quad(vertices, base, fill, gradient, opacity)
		}
		Append_Rect_Stroke(vertices, base, stroke, opacity, stroke_placement, top_edge_gap)
		return
	}
	height_factor := material_height_factor(physical_height)
	if material.kind == .Analytic_Relief && physical_height > 0 && material.outer_shadow_strength > 0 && material.outer_shadow_radius > 0 {
		// Two low-alpha, clipped layers approximate a small broad shadow without
		// a framebuffer, blur, texture, or additional render pass.
		outer_color := [4]f32{0, 0, 0, material.outer_shadow_strength*0.07*height_factor*opacity}
		middle_color := [4]f32{0, 0, 0, material.outer_shadow_strength*0.12*height_factor*opacity}
		append_material_edge(vertices, shadow.x, shadow.y, shadow.x+shadow.w, shadow.y+shadow.h, outer_color)
		mid := alicorn.Rect{
			shadow.x+(base.x-shadow.x)*0.5,
			shadow.y+(base.y-shadow.y)*0.5,
			shadow.w-(base.x-shadow.x)*0.5-(shadow.x+shadow.w-base.x-base.w)*0.5,
			shadow.h-(base.y-shadow.y)*0.5-(shadow.y+shadow.h-base.y-base.h)*0.5,
		}
		append_material_edge(vertices, mid.x, mid.y, mid.x+mid.w, mid.y+mid.h, middle_color)
	}

	if multi_gradient.count > 0 {
		Append_Issue248_Gradient_Quad(vertices, base, multi_gradient, opacity, shader_gradient_index)
	} else {
		Append_Gradient_Quad(vertices, base, fill, gradient, opacity)
	}

	bevel_width := min(material.bevel_width, min(base.w, base.h)*0.5)
	if bevel_width > 0 && material.bevel_strength > 0 {
		top := material_edge_tint(fill, physical_height, 0, -1, material.bevel_strength, 0.22)
		left := material_edge_tint(fill, physical_height, -1, 0, material.bevel_strength, 0.22)
		bottom := material_edge_tint(fill, physical_height, 0, 1, material.bevel_strength, 0.22)
		right := material_edge_tint(fill, physical_height, 1, 0, material.bevel_strength, 0.22)
		top[3] *= opacity
		left[3] *= opacity
		bottom[3] *= opacity
		right[3] *= opacity
		append_top_edge(vertices, base.x, base.y, base.x+base.w, base.y+bevel_width, top, top_edge_gap)
		append_material_edge(vertices, base.x, base.y+bevel_width, base.x+bevel_width, base.y+base.h-bevel_width, left)
		append_material_edge(vertices, base.x, base.y+base.h-bevel_width, base.x+base.w, base.y+base.h, bottom)
		append_material_edge(vertices, base.x+base.w-bevel_width, base.y+bevel_width, base.x+base.w, base.y+base.h-bevel_width, right)
	}
	if material.inner_shadow_strength > 0 {
		inner_width := min(max(material.bevel_width, 1), min(base.w, base.h)*0.5)
		inner_top := material_edge_tint(fill, physical_height, 0, -1, material.inner_shadow_strength, 0.18)
		inner_left := material_edge_tint(fill, physical_height, -1, 0, material.inner_shadow_strength, 0.18)
		inner_bottom := material_edge_tint(fill, physical_height, 0, 1, material.inner_shadow_strength, 0.18)
		inner_right := material_edge_tint(fill, physical_height, 1, 0, material.inner_shadow_strength, 0.18)
		inner_top[3] *= opacity
		inner_left[3] *= opacity
		inner_bottom[3] *= opacity
		inner_right[3] *= opacity
		append_top_edge(vertices, base.x+bevel_width, base.y+bevel_width, base.x+base.w-bevel_width, base.y+bevel_width+inner_width, inner_top, top_edge_gap)
		append_material_edge(vertices, base.x+bevel_width, base.y+bevel_width+inner_width, base.x+bevel_width+inner_width, base.y+base.h-bevel_width, inner_left)
		append_material_edge(vertices, base.x+bevel_width, base.y+base.h-bevel_width-inner_width, base.x+base.w-bevel_width, base.y+base.h-bevel_width, inner_bottom)
		append_material_edge(vertices, base.x+base.w-bevel_width-inner_width, base.y+bevel_width+inner_width, base.x+base.w-bevel_width, base.y+base.h-bevel_width-inner_width, inner_right)
	}
	Append_Rect_Stroke(vertices, base, stroke, opacity, stroke_placement, top_edge_gap)
}

append_top_edge :: proc(vertices: ^[dynamic]Vertex, x0,y0,x1,y1:f32, color:[4]f32, gap:[2]f32) {
	if gap[1] <= gap[0] || gap[1] <= x0 || gap[0] >= x1 {
		append_material_edge(vertices,x0,y0,x1,y1,color)
		return
	}
	append_material_edge(vertices,x0,y0,max(x0,gap[0]),y1,color)
	append_material_edge(vertices,min(x1,gap[1]),y0,x1,y1,color)
}
