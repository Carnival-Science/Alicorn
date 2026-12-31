package ui

import alicorn "alicorn:runtime"
import odin_runtime "base:runtime"

// Experimental (#164). The recorder is valid only in the block that opens it.
// Positions are normalized to the canvas. Stroke widths and radii are logical.
// Describe the shape and Alicorn draws it as faithfully as the display allows:
// slanted and round edges are smooth, level and upright ones are on whole pixels.
Canvas :: struct {
	open: bool,
	node: Node_ID,
	ctx:  ^UI,
}

Canvas_Point :: alicorn.GPU_Surface_Point

canvas_clip_push :: proc(c: ^Canvas, bounds: Rect) {
	if c != nil && c.open { alicorn.gpu_surface_drawing_clip_push(c.ctx, bounds) }
}

canvas_clip_pop :: proc(c: ^Canvas) {
	if c != nil && c.open { alicorn.gpu_surface_drawing_clip_pop(c.ctx) }
}

canvas_transform_push :: proc(c: ^Canvas, translation, scale: Canvas_Point) {
	if c != nil && c.open { alicorn.gpu_surface_drawing_transform_push(c.ctx, translation, scale) }
}

canvas_transform_pop :: proc(c: ^Canvas) {
	if c != nil && c.open { alicorn.gpu_surface_drawing_transform_pop(c.ctx) }
}

// canvas_inset_push maps 0..1 to the current area less a margin on each side, in
// logical units. Use it to keep a fixed margin at any size.
canvas_inset_push :: proc(c: ^Canvas, x, y: f32) {
	if c != nil && c.open { alicorn.gpu_surface_drawing_inset_push(c.ctx, x, y) }
}

canvas_inset_pop :: proc(c: ^Canvas) { canvas_transform_pop(c) }

// canvas opens a described drawing: Alicorn keeps it, redraws it when it differs,
// and reports it when it is stale. Draw in the block that opens it.
@(deferred_in_out=canvas_end)
canvas :: proc(
	ctx: ^UI, key: string, width: f32 = -1, height: f32 = -1, grow: f32 = 0,
	loc := #caller_location,
) -> Canvas {
	if ctx == nil || ctx.runtime == nil { return {} }
	style := alicorn.layout_style(width=width, height=height, grow=grow)
	node := alicorn.gpu_surface_drawing(ctx, key, style, display_scale(ctx), loc)
	return {node != 0 && alicorn.gpu_surface_drawing_begin(ctx, node), node, ctx}
}

@(private)
canvas_end :: proc(ctx: ^UI, _: string, _, _, _: f32, _: odin_runtime.Source_Code_Location, c: Canvas) {
	if c.open { alicorn.gpu_surface_drawing_end(ctx) }
}

Canvas_Target_ID :: alicorn.Canvas_Target_ID
Canvas_Targets_Options :: alicorn.Canvas_Targets_Options
Canvas_Targets_State :: alicorn.Canvas_Targets_State
Canvas_Event :: alicorn.Canvas_Event

// canvas_targets makes a canvas one whose parts can be pointed at, pressed and
// reached by the keyboard and by assistive technology (experimental, #339). Call it
// first in the canvas, read canvas_event_next until there is none, and then say
// where the parts are with canvas_target while you draw. It is one Tab stop.
//
// The selection stays yours: pass it as options.current, and take what an event of
// the kind Current proposes. hovered and held are yours to draw.
canvas_targets :: proc(c: ^Canvas, options: Canvas_Targets_Options) -> Canvas_Targets_State {
	if c == nil || !c.open { return {} }
	return alicorn.canvas_targets_declare(c.ctx, c.node, options)
}

canvas_event_next :: proc(c: ^Canvas) -> (event: Canvas_Event, found: bool) {
	if c == nil || !c.open { return }
	return alicorn.canvas_event_next(c.ctx.runtime, c.node)
}

// canvas_target says where something is that can be pointed at: about a center, in
// the coordinates that drawing uses, with a logical radius or none. id is your own
// number for it, and stays the same wherever it is and in whatever order. The
// nearest one is meant; layer decides between those that lie in one place. One that is
// pointer_only is not offered to the keyboard, so its use must be possible in another
// way.
canvas_target :: proc(c: ^Canvas, id: Canvas_Target_ID, center: Canvas_Point, radius: f32 = 0, name := "", layer: i32 = 0, pointer_only := false) -> bool {
	return c != nil && c.open && alicorn.canvas_target_declare(c.ctx, id, .Disc, center, center, radius, name, layer, pointer_only)
}

// canvas_target_area is canvas_target for a rectangle, such as a clip on a timeline.
canvas_target_area :: proc(c: ^Canvas, id: Canvas_Target_ID, bounds: Rect, name := "", layer: i32 = 0, pointer_only := false) -> bool {
	return c != nil && c.open &&
		alicorn.canvas_target_declare(c.ctx, id, .Area, {bounds.x, bounds.y}, {bounds.x+bounds.w, bounds.y+bounds.h}, 0, name, layer, pointer_only)
}

// canvas_target_line is canvas_target for a line, such as a cable between two nodes.
canvas_target_line :: proc(c: ^Canvas, id: Canvas_Target_ID, start, end: Canvas_Point, radius: f32 = 4, name := "", layer: i32 = 0, pointer_only := false) -> bool {
	return c != nil && c.open && alicorn.canvas_target_declare(c.ctx, id, .Line, start, end, radius, name, layer, pointer_only)
}

// canvas_hovered is the target the pointer is over, on whatever canvas. Use it
// where the canvas itself is not described again, because it is in a region.
canvas_hovered :: proc(ctx: ^UI) -> (canvas: Node_ID, target: Canvas_Target_ID) {
	if ctx == nil { return }
	return alicorn.canvas_hovered(ctx.runtime)
}

// canvas_gradient_push shades everything drawn until the matching pop: each point
// has its own color multiplied by that of the stops there, two to four of them,
// evenly spaced between from and to. White leaves a color as it is, a grey darkens
// it, and a stop with less alpha lets it fade, so one call makes a two-tone fill, a
// fading stroke or a soft edge. Gradients inside each other multiply.
//
// It is decoration. With increased contrast, or reduced transparency where a stop
// is see-through, the drawing keeps its own flat colors, so choose those to stand
// without it.
canvas_gradient_push :: proc(c: ^Canvas, from, to: Canvas_Point, stops: []Color) {
	if c != nil && c.open { alicorn.gpu_surface_drawing_gradient_push(c.ctx, from, to, stops) }
}

canvas_gradient_pop :: proc(c: ^Canvas) {
	if c != nil && c.open { alicorn.gpu_surface_drawing_gradient_pop(c.ctx) }
}

line :: proc(c: ^Canvas, start, end: Canvas_Point, color: Color, thickness: f32 = 1) {
	if c == nil || !c.open { return }
	alicorn.gpu_surface_drawing_line(c.ctx, start, end, thickness, color)
}

// polyline is one stroke through all its points: even and without gaps at the
// corners. It closes when it ends where it began.
polyline :: proc(c: ^Canvas, points: []Canvas_Point, color: Color, thickness: f32 = 1) {
	if c == nil || !c.open { return }
	alicorn.gpu_surface_drawing_polyline(c.ctx, points, thickness, color)
}

Canvas_Waveform_Style :: alicorn.GPU_Surface_Waveform_Style

// The runtime copies min/max pairs now and chooses columns after layout, one for
// each physical pixel. Give one pair per sample, both ends equal, where the
// samples are known: those are joined by a line when there is room for them.
// thickness is that of the line, of a silent stretch, and of a bar in .Bars, where
// silence has no bar.
canvas_waveform :: proc(
	c: ^Canvas, peaks: [][2]i16, range_start, range_span: f32, color: Color, thickness: f32 = 1,
	style := Canvas_Waveform_Style.Continuous,
) {
	if c == nil || !c.open { return }
	alicorn.gpu_surface_drawing_waveform(c.ctx, peaks, range_start, range_span, color, thickness, style)
}

rectangle :: proc(c: ^Canvas, bounds: alicorn.Rect, color: Color) {
	if c == nil || !c.open { return }
	alicorn.gpu_surface_drawing_rect(c.ctx, bounds, color)
}

circle :: proc(c: ^Canvas, center: Canvas_Point, radius: f32, color: Color) {
	if c == nil || !c.open { return }
	alicorn.gpu_surface_drawing_circle(c.ctx, center, radius, color)
}

// ring is the outline of a circle. radius is to the middle of its thickness.
ring :: proc(c: ^Canvas, center: Canvas_Point, radius: f32, color: Color, thickness: f32 = 1) {
	if c == nil || !c.open { return }
	alicorn.gpu_surface_drawing_ring(c.ctx, center, radius, color, thickness)
}

// arc is a part of a ring. Angles are in radians, from the right and clockwise.
arc :: proc(c: ^Canvas, center: Canvas_Point, radius, start, sweep: f32, color: Color, thickness: f32 = 1) {
	if c == nil || !c.open { return }
	alicorn.gpu_surface_drawing_arc(c.ctx, center, radius, start, sweep, color, thickness)
}

// glow is a round light that fades to nothing at radius. It is decoration, and is
// left out with increased contrast or reduced transparency.
glow :: proc(c: ^Canvas, center: Canvas_Point, radius: f32, color: Color) {
	if c == nil || !c.open { return }
	alicorn.gpu_surface_drawing_glow(c.ctx, center, radius, color)
}
