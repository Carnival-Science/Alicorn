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
Canvas_Part_ID :: alicorn.Canvas_Part_ID
Canvas_Part_Show :: alicorn.Canvas_Part_Show
Canvas_Part_Look :: alicorn.Canvas_Part_Look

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

Canvas_Area_Shape :: alicorn.Canvas_Area_Shape
Canvas_Area_Options :: alicorn.Canvas_Area_Options
Canvas_Area_Operation :: alicorn.Canvas_Area_Operation

// canvas_area_targets is what lies in the area that an event of the kind Area is about
// (experimental, #345). It lasts as long as the temporary allocator.
canvas_area_targets :: proc(c: ^Canvas, allocator := context.temp_allocator) -> []Canvas_Target_ID {
	if c == nil || !c.open { return nil }
	return alicorn.canvas_area_targets(c.ctx.runtime, c.node, allocator)
}

// canvas_targets_within is what lies within a distance, in logical units, of a target.
// Offer it with a number for those who select without a pointer.
canvas_targets_within :: proc(ctx: ^UI, canvas: Node_ID, id: Canvas_Target_ID, distance: f32, allocator := context.temp_allocator) -> []Canvas_Target_ID {
	if ctx == nil { return nil }
	return alicorn.canvas_targets_within(ctx.runtime, canvas, id, distance, allocator)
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

// A part of a canvas is something with a place of its own, such as the mark of one
// sound (experimental, #340). Draw it where it belongs. When a later description has it
// somewhere else, Alicorn shows it going there from where it was seen, without
// describing or uploading the drawing again. id is your own number for it, and stays the
// same in whatever order. at is its place, in the coordinates that drawing uses. What is
// drawn until canvas_part_pop goes with it, and so do targets.
//
// Give moves=false while it is at another place because a hand put it there, as when
// panning: what it still had to go it keeps, and nothing is added.
//
// A part that was not there before is at its place, and one that is no longer described
// is gone. With reduced motion, a motion_cut, or in a canvas of another size, all of it
// is at its place at once.
//
// Give show to a part that should not simply be there when it is new; see
// canvas_part_reveal and canvas_part_pulse.
canvas_part_push :: proc(c: ^Canvas, id: Canvas_Part_ID, at: Canvas_Point, moves := true, show := Canvas_Part_Show{}) {
	if c != nil && c.open { alicorn.canvas_part_push(c.ctx, id, at, moves, show) }
}

// canvas_part_reveal has a new part appear where it is drawn: after delay it fades in
// over duration, both milliseconds, growing from scale and coming from offset, in
// logical units. It happens once for each time that the canvas gets the part, and
// needs no other description. A part that is there already is not affected.
//
// What is drawn over it in another canvas, with canvas_parts_with, and a control with
// motion_with_part appear along with it. The pointer and the keyboard have it from
// the start. With reduced motion it is there at once.
canvas_part_reveal :: proc(delay: f32 = 0, duration: f32 = 200, scale: f32 = 0.75, offset := [2]f32{}, opacity: f32 = 0) -> Canvas_Part_Show {
	return {from={opacity, scale, offset}, to={1, 1, {}}, delay=delay, duration=duration}
}

// canvas_part_pulse has a part show and vanish, such as a ring that grows and
// dissipates. every repeats it at that interval, for as long as something goes on. To
// stop, describe the part with every=0: what has begun is finished, at the pace of the
// duration given then, and what still waits for its delay is not seen. With reduced motion none of it is, so say what goes
// on in words as well.
//
// While parts appear or pulse their canvas is built anew for every frame. Put a pulse
// on a small canvas of its own.
canvas_part_pulse :: proc(duration: f32, every: f32 = 0, delay: f32 = 0, opacity: f32 = 1, scale: f32 = 1, grown: f32 = 1) -> Canvas_Part_Show {
	return {from={opacity, scale, {}}, to={0, grown, {}}, delay=delay, duration=duration, every=every}
}

canvas_part_pop :: proc(c: ^Canvas) { if c != nil && c.open { alicorn.canvas_part_pop(c.ctx) } }

// canvas_part says where a part is without drawing any of it yet. One that is new starts
// as far from its place as the part `with`, such as the name of a mark on its way.
canvas_part :: proc(c: ^Canvas, id: Canvas_Part_ID, at: Canvas_Point, moves := true, with := Canvas_Part_ID(0), show := Canvas_Part_Show{}) -> bool {
	return c != nil && c.open && alicorn.canvas_part_declare(c.ctx, id, at, moves, with, show)
}

// canvas_part_between_push is for what joins two parts: until canvas_part_pop a line,
// a gradient and a target line begin with one and end with the other. 0 is the ground.
// Such a canvas is built anew while parts move, so put a few joined things on a
// canvas over the many.
canvas_part_between_push :: proc(c: ^Canvas, from, to: Canvas_Part_ID) {
	if c != nil && c.open { alicorn.canvas_part_between_push(c.ctx, from, to) }
}

// canvas_parts_with has the parts of this canvas go where another one, described
// before it and as large, shows them. A ring that is put about a moving mark is then
// about it from the start.
canvas_parts_with :: proc(c: ^Canvas, other: Node_ID) {
	if c != nil && c.open { alicorn.canvas_parts_with(c.ctx, other) }
}

// motion_with_part keeps a node, such as a name, by a part of a canvas while that is on
// its way. Give the node its place by where the part ends. Declare it each time the node
// is described.
motion_with_part :: proc(ctx: ^UI, node, canvas: Node_ID, part: Canvas_Part_ID) -> bool {
	return ctx != nil && alicorn.canvas_part_follow_declare(ctx.runtime, node, canvas, part)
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
