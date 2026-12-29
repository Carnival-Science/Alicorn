package cpu_renderer

import "core:math"
import alicorn "../../runtime"

// Lower nested rounded clips to disjoint pixel-aligned scissors. This keeps
// the rectangular path unchanged and applies equally to every draw family.
// The bands sample the same contour as pointer hit testing at pixel centers.
Rounded_Clip_Bands :: struct {
	shapes: [256]alicorn.Rounded_Clip,
	count: int,
	left, top, right, bottom, next_y: int,
	scale_x, scale_y: f32,
	valid: bool,
}

Rounded_Clip_Bands_Init :: proc(
	rt: ^alicorn.Runtime, command: alicorn.Paint_Command,
	scale_x, scale_y: f32, width, height: int, content_inset_y: f32 = 0,
) -> (bands: Rounded_Clip_Bands) {
	if scale_x <= 0 || scale_y <= 0 || width <= 0 || height <= 0 { return }
	x0, y0, x1, y1 := Logical_To_Pixel_Bounds(command.clip, scale_x, scale_y)
	bands.left, bands.top = clamp(x0, 0, width), clamp(y0, 0, height)
	bands.right, bands.bottom = clamp(x1, 0, width), clamp(y1, 0, height)
	bands.next_y = bands.top
	bands.scale_x, bands.scale_y = scale_x, scale_y
	if rt != nil && command.owner != 0 {
		node, found := rt.nodes[command.owner]
		id: alicorn.Node_ID
		if !found {
			previous := 0
			for {
				shape, next, parent, clipped := alicorn.motion_exit_rounded_clip(rt, command.owner, previous)
				if !clipped { id = parent; break }
				if bands.count == len(bands.shapes) { return }
				shape.bounds.y += content_inset_y
				bands.shapes[bands.count] = shape
				bands.count += 1
				previous = next
			}
		} else if node != nil {
			original := command
			original.bounds.y -= content_inset_y
			id = node.id if alicorn.paint_command_is_scrollbar_chrome(rt, node, original) else node.parent
			// Retained inset layers occupy the same interior as authored child
			// surfaces. Apply the owner's clip to both representations. Outer
			// shadows must remain outside the owner's clip.
			if command.issue248_effect_layer_index > 0 {
				layer, _, found_layer := alicorn.issue248_surface_effect_layer_resolve(rt, node.id, command.issue248_effect_layer_index)
				if found_layer && layer.kind != .Outer_Shadow { id = node.id }
			}
		}
		{
			for id != 0 {
				ancestor, exists := rt.nodes[id]
				if !exists || ancestor == nil { return }
				if shape, shaped := alicorn.rounded_clip_for_node(rt, ancestor); shaped {
					if bands.count == len(bands.shapes) { return }
					shape.bounds.y += content_inset_y
					bands.shapes[bands.count] = shape
					bands.count += 1
				}
				id = ancestor.parent
			}
		}
	}
	// Surface and image meshes have bounded ink. Limit the bands to that
	// footprint so a small child does not repeat draws for distant corners.
	// Text keeps its full clip because glyph bearings may exceed its bounds.
	if bands.count > 0 {
		ink := command.bounds
		ink.x += command.translation[0]
		ink.y += command.translation[1]
		margin := f32(0)
		bounded := alicorn.paint_command_is_icon(command) || alicorn.paint_command_is_image(command)
		if surface, is_surface := command.payload.(alicorn.Surface_Paint); is_surface && command.issue248_effect_layer_index == 0 {
			bounded = true
			margin = max(surface.stroke.width, 0) + 2
		}
		if bounded {
			ink = {ink.x-margin, ink.y-margin, ink.w+2*margin, ink.h+2*margin}
			ix0, iy0, ix1, iy1 := Logical_To_Pixel_Bounds(ink, scale_x, scale_y)
			bands.left, bands.top = max(bands.left, ix0), max(bands.top, iy0)
			bands.right, bands.bottom = min(bands.right, ix1), min(bands.bottom, iy1)
			bands.next_y = bands.top
			if bands.right > bands.left && bands.bottom > bands.top {
				contained := true
				for shape in bands.shapes[:bands.count] {
					for py in ([2]int{bands.top, bands.bottom-1}) {
						for px in ([2]int{bands.left, bands.right-1}) {
							if !alicorn.rounded_clip_contains(shape, (f32(px)+0.5)/scale_x, (f32(py)+0.5)/scale_y) {
								contained = false
							}
						}
					}
				}
				// Convexity makes the four corner checks sufficient. The
				// original scissor is safe when all ink lies inside the clips.
				if contained { bands.count = 0 }
			}
		}
	}
	bands.valid = true
	return
}

rounded_clip_band_span :: proc(bands: ^Rounded_Clip_Bands, y: int) -> (left, right: int) {
	left, right = bands.left, bands.right
	logical_y := (f32(y)+0.5)/bands.scale_y
	for shape in bands.shapes[:bands.count] {
		x0, x1, inside := alicorn.rounded_clip_span(shape, logical_y)
		if !inside { return 0, 0 }
		left = max(left, int(math.ceil(x0*bands.scale_x-0.5)))
		right = min(right, int(math.ceil(x1*bands.scale_x-0.5)))
	}
	if right <= left { return 0, 0 }
	return
}

// Returns each nonempty band once. The caller can reuse its prepared mesh
// for every band; no geometry or atlas data is rebuilt for clipping.
Rounded_Clip_Bands_Next :: proc(bands: ^Rounded_Clip_Bands) -> (rect: Pixel_Rect, ok: bool) {
	if bands == nil || !bands.valid { return }
	for bands.next_y < bands.bottom {
		y := bands.next_y
		left, right := rounded_clip_band_span(bands, y)
		bands.next_y += 1
		if bands.count == 0 {
			bands.next_y = bands.bottom
		} else {
			for bands.next_y < bands.bottom {
				next_left, next_right := rounded_clip_band_span(bands, bands.next_y)
				if next_left != left || next_right != right { break }
				bands.next_y += 1
			}
		}
		if right > left {
			return Pixel_Rect{left, y, right-left, bands.next_y-y}, true
		}
	}
	return
}

Pixel_Rect_Logical :: proc(rect: Pixel_Rect, scale_x, scale_y: f32) -> alicorn.Rect {
	return {f32(rect.x)/scale_x, f32(rect.y)/scale_y, f32(rect.w)/scale_x, f32(rect.h)/scale_y}
}

Pixel_Rect_Intersection :: proc(a, b: Pixel_Rect) -> Pixel_Rect {
	x, y := max(a.x, b.x), max(a.y, b.y)
	r, d := min(a.x+a.w, b.x+b.w), min(a.y+a.h, b.y+b.h)
	return {x, y, max(r-x, 0), max(d-y, 0)}
}
