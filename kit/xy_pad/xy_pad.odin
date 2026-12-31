package xy_pad

// XY Pad is one point that stands for two values (#221), such as brightness
// across and length upwards.
//
// No accessibility interface has a control with two values, so the pad does not
// claim to be one. It is a named group that says both values, moved with all four
// arrow keys. Each axis is also a number field of its own, which a screen reader
// knows how to read and set, and where an exact value can be typed.
//
// The application owns both values. xy_pad is the stock control. plane_begin and
// plane_end are the same plane with the caller's own drawing in it, and axis_field
// may stand anywhere.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import nf "alicorn:kit/number_field"

Axis :: struct {
	name: string,
	// Words for its ends, for the caller's drawing and the spoken description.
	low, high: string,
	// Where Home and a double press put it.
	rest: f64,
	using options: nf.Options,
}

Event_Kind :: nf.Event_Kind

Event :: struct {
	kind: Event_Kind,
	value, before: [2]f64,
}

State :: struct {
	pressed: bool,
	last: [2]f32,
	raw, before: [2]f64,
	fields: [2]nf.State,
}

Plane :: struct {
	using event: Event,
	node: alicorn.Node_ID,
	// Where the point is, from the top left, in 0..1 and as the caller draws.
	at: [2]f32,
	pressed, focused: bool,
}

destroy :: proc(state: ^State) {
	if state == nil { return }
	for &field in state.fields { nf.destroy(&field) }
	state^ = {}
}

// place is where values are on the plane: greater is to the right and up.
place :: proc(value: [2]f64, axes: [2]Axis) -> [2]f32 {
	x := (value.x-axes.x.minimum)/(axes.x.maximum-axes.x.minimum)
	y := (value.y-axes.y.minimum)/(axes.y.maximum-axes.y.minimum)
	return {f32(clamp(x, 0, 1)), f32(1-clamp(y, 0, 1))}
}

@(private)
KEYS :: alicorn.Interaction_Key_Set{.Left, .Right, .Up, .Down, .Page_Up, .Page_Down, .Home}

// plane_begin describes the plane and applies what was done to it. Draw in it, and
// close it with plane_end. Store plane.value whenever plane.kind is not None.
plane_begin :: proc(
	ctx: ^ui.UI, state: ^State, label: string, value: [2]f64, axes: [2]Axis,
	key: ui.UI_Key = alicorn.UI_Unkeyed{}, width: f32 = 180, height: f32 = 180, disabled := false, loc := #caller_location,
) -> (plane: Plane) {
	plane.value, plane.before = value, value
	if ctx == nil || state == nil || width <= 0 || height <= 0 { return }
	for axis in axes { if !nf.options_valid(axis.options) { return } }
	owner, _ := alicorn.button_begin(ctx, label, key=key, presentation=.Custom,
		style=ui.layout_style(.Column, width=width, height=height), state={disabled=disabled}, loc=loc)
	if owner == 0 { return }
	plane.node = owner
	if disabled {
		state.pressed = false
	} else {
		keys := KEYS
		if state.pressed { keys += {.Escape} }
		_ = ui.interaction_scope(ctx, owner, rawptr(state), {keys=keys, pointers={.Primary_Down}})
		plane_input(ctx, state, owner, axes, &plane)
	}
	plane.at = place(plane.value, axes)
	plane.pressed = state.pressed
	plane.focused = ctx.runtime.focus_visible && alicorn.focused_node(ctx.runtime) == owner
	_ = alicorn.semantic_description(ctx, .Group, label,
		description=fmt.tprintf("Left and Right change %s, Up and Down change %s. Home puts it back. Each is also a slider.", axes.x.name, axes.y.name),
		value=describe(plane.value, axes), states={.Disabled} if disabled else {}, actions={} if disabled else {.Focus})
	return
}

plane_end :: proc(ctx: ^ui.UI, plane: Plane) {
	if plane.node != 0 { alicorn.button_end(ctx) }
}

// describe says both values: "Brightness 0.3, Length -0.2".
describe :: proc(value: [2]f64, axes: [2]Axis) -> string {
	return fmt.tprintf("%s %s, %s %s", axes.x.name, nf.format_value(value.x, axes.x.options), axes.y.name, nf.format_value(value.y, axes.y.options))
}

@(private)
plane_input :: proc(ctx: ^ui.UI, state: ^State, owner: alicorn.Node_ID, axes: [2]Axis, plane: ^Plane) {
	put :: proc(plane: ^Plane, kind: Event_Kind, value, before: [2]f64) {
		plane.event = {kind, value, before if plane.kind != .Committed else plane.before}
	}
	settle :: proc(axes: [2]Axis, value: [2]f64, modifiers: alicorn.Input_Modifiers) -> [2]f64 {
		return {
			nf.settle(value.x, axes.x.options, nf.modified_step(axes.x.options, modifiers)),
			nf.settle(value.y, axes.y.options, nf.modified_step(axes.y.options, modifiers)),
		}
	}
	info, placed := alicorn.node_info(ctx.runtime, owner)
	spans := [2]f64{axes.x.maximum-axes.x.minimum, axes.y.maximum-axes.y.minimum}
	for {
		event := ui.interaction_event_next(ctx, owner) or_break
		switch event.kind {
		case .Key:
			if event.key == .Escape {
				if state.pressed {
					_ = ui.pointer_capture_release(ctx, owner)
					state.pressed = false
					put(plane, .Cancelled, state.before, state.before)
				}
				continue
			}
			if state.pressed { continue }
			steps := [2]f64{nf.modified_step(axes.x.options, event.modifiers), nf.modified_step(axes.y.options, event.modifiers)}
			next := plane.value
			#partial switch event.key {
			case .Left: next.x -= steps.x
			case .Right: next.x += steps.x
			case .Up: next.y += steps.y
			case .Down: next.y -= steps.y
			case .Page_Up: next.y += steps.y*nf.COARSE
			case .Page_Down: next.y -= steps.y*nf.COARSE
			case .Home: next = {axes.x.rest, axes.y.rest}
			}
			// Only the axis that moved: the other may be between two steps.
			if next.x != plane.value.x { next.x = nf.settle(next.x, axes.x.options, steps.x if event.key != .Home else 0) }
			if next.y != plane.value.y { next.y = nf.settle(next.y, axes.y.options, steps.y if event.key != .Home else 0) }
			if next != plane.value { put(plane, .Committed, next, plane.value) }
		case .Pointer:
			p := [2]f32{event.pointer.x, event.pointer.y}
			#partial switch event.pointer.kind {
			case .Down:
				_ = alicorn.focus(ctx.runtime, owner)
				if !placed || info.bounds.w <= 0 || info.bounds.h <= 0 { continue }
				if event.pointer.click_count >= 2 {
					state.pressed = false
					rest := [2]f64{axes.x.rest, axes.y.rest}
					if rest != plane.value { put(plane, .Committed, rest, plane.value) }
					continue
				}
				if !ui.pointer_capture_begin(ctx, owner) { continue }
				state.pressed, state.last, state.before = true, p, plane.value
				state.raw = {
					axes.x.minimum+f64((p.x-info.bounds.x)/info.bounds.w)*spans.x,
					axes.y.maximum-f64((p.y-info.bounds.y)/info.bounds.h)*spans.y,
				}
				if next := settle(axes, state.raw, event.pointer.modifiers); next != plane.value { put(plane, .Changed, next, state.before) }
			case .Move:
				if !state.pressed { continue }
				// Not held at the edges, so that the point is under the pointer again
				// when that comes back.
				slow := nf.FINE if event.pointer.modifiers.shift else 1
				state.raw.x += f64((p.x-state.last.x)/info.bounds.w)*spans.x*slow
				state.raw.y -= f64((p.y-state.last.y)/info.bounds.h)*spans.y*slow
				state.last = p
				if next := settle(axes, state.raw, event.pointer.modifiers); next != plane.value { put(plane, .Changed, next, state.before) }
			case .Up:
				if state.pressed { put(plane, .Committed, plane.value, state.before) }
				state.pressed = false
			case .Cancel:
				if state.pressed { put(plane, .Cancelled, state.before, state.before) }
				state.pressed = false
			}
		}
	}
}

// axis_field is one of the two values as a number field. axis is 0 or 1.
axis_field :: proc(
	ctx: ^ui.UI, state: ^State, axis: int, value: ^[2]f64, axes: [2]Axis,
	key: ui.UI_Key = alicorn.UI_Unkeyed{}, width: f32 = 88, height: f32 = 24, loc := #caller_location,
) -> Event {
	if state == nil || value == nil || axis < 0 || axis > 1 { return {} }
	axes := axes
	before := value^
	found := nf.number_field(ctx, &state.fields[axis], axes[axis].name, &value[axis], axes[axis].options, key, width, height, loc)
	event := Event{found.kind, value^, before}
	event.before[axis] = found.before
	return event
}

// xy_pad is the plane with a cross and a point, and its two fields under it.
xy_pad :: proc(
	ctx: ^ui.UI, state: ^State, label: string, value: ^[2]f64, axes: [2]Axis,
	key: ui.UI_Key = alicorn.UI_Unkeyed{}, width: f32 = 180, height: f32 = 180, disabled := false, loc := #caller_location,
) -> (event: Event) {
	if value == nil { return }
	axes := axes
	if ui.column(ctx, key=key, width=width, gap=6, loc=loc) {
		plane := plane_begin(ctx, state, label, value^, axes, key="plane", width=width, height=height, disabled=disabled)
		if plane.kind != .None { value^, event = plane.value, plane.event }
		if plane.node != 0 {
			plane_draw(ctx, plane, width, height)
			plane_end(ctx, plane)
		}
		if ui.row(ctx, key="fields", gap=6) {
			for &axis, index in axes {
				axis.options.disabled |= disabled
				found := axis_field(ctx, state, index, value, axes, key=ui.key_u64(u64(index+1)), width=(width-6)/2)
				if found.kind != .None { event = found }
			}
		}
	}
	return
}

@(private)
plane_draw :: proc(ctx: ^ui.UI, plane: Plane, width, height: f32) {
	shape := alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=6}
	well := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Subtle_Surface), key="well", shape=shape,
		style=ui.layout_style(.Column, width=width, height=height, clip=true),
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Border), width=1}, stroke_placement=.Inside)
	if well != 0 {
		if c := ui.canvas(ctx, "plane", width=width, height=height); c.open {
			accent := alicorn.style_color(ctx, .Accent)
			cross := accent
			cross.a = 0.4
			at := ui.Canvas_Point{plane.at.x, plane.at.y}
			ui.line(&c, {at.x, 0}, {at.x, 1}, cross)
			ui.line(&c, {0, at.y}, {1, at.y}, cross)
			ui.circle(&c, at, 7 if plane.pressed else 6, accent)
			ui.ring(&c, at, 8, alicorn.style_color(ctx, .Text), 1.5)
		}
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, well, alicorn.positioned(0, 0))
	}
	focus := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Focus), key="focus", shape=shape,
		style=ui.layout_style(width=width, height=height), fill=alicorn.Color{},
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Focus), width=2}, stroke_placement=.Inside)
	if focus != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, focus, alicorn.positioned(0, 0))
		_ = alicorn.visual_part_attach(ctx, focus, plane.node, alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
	}
}
