package main

// Rotary knob and XY pad: two copyable custom controls built from public
// primitives. A Button owner (custom presentation, circular hit target) or a
// focusable container supplies focus and identity; an interaction scope
// receives keys and the primary press; ui.pointer_capture_begin keeps the drag
// with the owner after the pointer leaves it. Cancellation (focus loss, a
// modal, a context menu) arrives as Pointer.Cancel and restores the value the
// drag started from.

import "core:fmt"
import "core:math"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

KNOB_START_ANGLE :: f32(0.75*math.PI)
KNOB_SWEEP :: f32(1.5*math.PI)
KNOB_DRAG_RANGE :: f32(180) // logical units of vertical travel for the full range

Knob_Drag :: struct {
	active: int,
	start_y: f32,
	start_value: f32,
}

KNOB_KEYS :: alicorn.Interaction_Key_Set{.Left, .Right, .Up, .Down, .Home, .End, .Page_Up, .Page_Down}

gallery_knob_snap :: proc(value, minimum, maximum, step: f32) -> f32 {
	result := clamp(value, minimum, maximum)
	if step > 0 { result = minimum + math.round((result-minimum)/step)*step }
	return clamp(result, minimum, maximum)
}

// gallery_knob_line returns a straight cubic Bezier from radius r0 to r1 at
// angle in the owner's normalized square.
gallery_knob_line :: proc(angle, r0, r1: f32) -> [4][2]f32 {
	dx, dy := math.cos(angle), math.sin(angle)
	a := [2]f32{0.5+dx*r0, 0.5+dy*r0}
	b := [2]f32{0.5+dx*r1, 0.5+dy*r1}
	return {a, a+(b-a)/3, a+(b-a)*2/3, b}
}

gallery_knob_arc :: proc(ctx: ^ui.UI, key: string, size, radius, sweep, width: f32, color: alicorn.Color, role: alicorn.Semantic_Surface_Color_Role) {
	if sweep <= 0.01 { return }
	arc := alicorn.surface_begin(ctx, role, key=key, style=ui.layout_style(width=size, height=size),
		shape=alicorn.surface_shape_arc(KNOB_START_ANGLE, sweep, radius=radius),
		fill=alicorn.Color{0, 0, 0, 0}, stroke=alicorn.Paint_Stroke{color=color, width=width}, label="knob arc")
	if arc == 0 { return }
	alicorn.surface_end(ctx)
	_ = alicorn.position_child(ctx, arc, alicorn.positioned(0, 0))
}

gallery_knob_circle :: proc(ctx: ^ui.UI, key: string, diameter: f32, role: alicorn.Semantic_Surface_Color_Role,
	stroke := alicorn.Paint_Stroke{}, fill := alicorn.NO_BACKGROUND_COLOR, label := "knob face") -> alicorn.Node_ID {
	id := alicorn.surface_begin(ctx, role, key=key, style=ui.layout_style(.Column, width=diameter, height=diameter),
		shape=alicorn.surface_shape_circle(), stroke=stroke, fill=fill, label=label)
	if id != 0 { alicorn.surface_end(ctx) }
	return id
}

gallery_knob_center :: proc(ctx: ^ui.UI, id: alicorn.Node_ID, size, diameter: f32) {
	if id == 0 { return }
	_ = alicorn.position_child(ctx, id, alicorn.positioned((size-diameter)*0.5, (size-diameter)*0.5))
}

Knob_Format :: #type proc(value: f32) -> string

gallery_format_gain :: proc(value: f32) -> string { return fmt.tprintf("%.2f", value) }
gallery_format_hz :: proc(value: f32) -> string { return fmt.tprintf("%.0f Hz", value) }
gallery_format_degrees :: proc(value: f32) -> string { return fmt.tprintf("%.0f°", value) }

// gallery_knob describes one rotary control and returns true when its value
// changed. format turns the value into the human-readable text used for both
// the caption and the published Slider value. It runs after this description
// has applied the control's pending input, so the indicator, caption, and
// numeric semantics always describe the same value.
gallery_knob :: proc(
	app: ^App, ctx: ^ui.UI, id: int, key: string, label: string,
	value: ^f32, minimum, maximum, step: f32, format: Knob_Format, size: f32 = 0,
) -> (changed: bool) {
	spec := gallery_spec(app)
	size := size if size > 0 else spec.knob_size
	before := value^
	// The column takes its content's width: the wider of the knob and its
	// centred captions, at any text scale.
	if ui.column(ctx, key=key, width=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=6 if spec.knob != .Skirted_Pointer else 4,
		align=.Center, label=label) {
		owner, _ := alicorn.button_begin(ctx, label, key="knob",
			style=ui.layout_style(.Column, width=size, height=size),
			presentation=.Custom, pointer_hit_shape=.Circle)
		if owner != 0 {
			// Keys, the captured drag, and assistive-technology value actions all
			// arrive through the one scope; registering the value actions also
			// publishes them on the knob's Slider semantics.
			_ = ui.interaction_scope(ctx, owner, rawptr(app), ui.Interaction_Scope_Options{
				keys=KNOB_KEYS, pointers={.Primary_Down},
				semantic_actions={.Increment, .Decrement, .Set_Value},
			})
			for {
				event, found := ui.interaction_event_next(ctx, owner)
				if !found { break }
				switch event.kind {
				case .Key:
					#partial switch event.key {
					case .Right, .Up: value^ += step
					case .Left, .Down: value^ -= step
					case .Page_Up: value^ += step*10
					case .Page_Down: value^ -= step*10
					case .Home: value^ = minimum
					case .End: value^ = maximum
					}
				case .Pointer:
					#partial switch event.pointer.kind {
					case .Down:
						if ui.pointer_capture_begin(ctx, owner) {
							app.knob_drag = Knob_Drag{active=id, start_y=event.pointer.y, start_value=value^}
							_ = alicorn.focus(ctx.runtime, owner)
						}
					case .Move:
						if app.knob_drag.active == id {
							delta := (app.knob_drag.start_y-event.pointer.y)/KNOB_DRAG_RANGE*(maximum-minimum)
							if event.pointer.modifiers.shift { delta *= 0.2 }
							value^ = app.knob_drag.start_value+delta
						}
					case .Up:
						if app.knob_drag.active == id { app.knob_drag = {} }
					case .Cancel:
						if app.knob_drag.active == id {
							value^ = app.knob_drag.start_value
							app.knob_drag = {}
						}
					}
				}
			}
			for {
				request, found := ui.interaction_semantic_action_next(ctx, owner)
				if !found { break }
				#partial switch request.action {
				case .Increment: value^ += step
				case .Decrement: value^ -= step
				case .Set_Value: value^ = f32(request.numeric_value)
				}
			}
			value^ = gallery_knob_snap(value^, minimum, maximum, step)
			// Semantics are published after input so assistive technology reads the
			// value this description paints, not the one it started with.
			_ = alicorn.semantic_description(ctx, .Slider, label, value=format(value^), actions={.Focus})
			_ = alicorn.semantic_numeric_range(ctx, f64(value^), f64(minimum), f64(maximum), f64(step))
			gallery_knob_paint(app, ctx, owner, size, (value^-minimum)/max(maximum-minimum, 0.0001))
			alicorn.button_end(ctx)
		}
		// Ordinary centred text: each caption is a Row that centres its text
		// within the column, and the value re-measures as its string changes.
		if ui.row(ctx, key="label-row", justify=.Center) {
			ui.text(ctx, gallery_label_text(spec, label), key="label", size=spec.label_size, font=spec.label_font,
				decorative=true, text_style=alicorn.Text_Style{font_weight=spec.label_weight})
		}
		if ui.row(ctx, key="value-row", justify=.Center) {
			ui.text(ctx, format(value^), key="value", size=spec.label_size, font=spec.numeric_font, decorative=true,
				color=alicorn.style_color(ctx, .Muted_Text))
		}
	}
	changed = value^ != before
	if changed { gallery_values_changed(app, ctx) }
	return changed
}

// gallery_values_changed is called when a custom control applied input to a
// shared value during this description. Other views of the value (the three
// treatment previews, the waveform) may already have been described with the
// old one, so one corrective description is requested after this frame. That
// pass consumes no input and changes nothing, so the loop settles at once.
gallery_values_changed :: proc(app: ^App, ctx: ^ui.UI) {
	if app.control_values_changed { return }
	app.control_values_changed = ui.after_frame(ctx, rawptr(app), proc(data: rawptr, rt: ^alicorn.Runtime) {
		app := cast(^App)data
		app.control_values_changed = false
		alicorn.invalidate_root(rt, "Gallery shared control value changed")
	})
}

gallery_knob_paint :: proc(app: ^App, ctx: ^ui.UI, owner: alicorn.Node_ID, size, t: f32) {
	spec := gallery_spec(app)
	angle := KNOB_START_ANGLE + t*KNOB_SWEEP
	track := gallery_color(app, ctx, .Knob_Track)
	accent := gallery_color(app, ctx, .Trace)
	rim := gallery_color(app, ctx, .Knob_Rim)
	ink := alicorn.style_color(ctx, .Text)
	hover_ring := alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Accent), width=1}
	// Anatomy offsets are authored at the treatment's knob metric and scale
	// with larger (hero) knobs.
	u := size/max(spec.knob_size, 1)
	track_width := spec.knob_track*u

	switch spec.knob {
	case .Value_Arc:
		gallery_knob_arc(ctx, "track", size, 0.46, KNOB_SWEEP, track_width, track, gallery_role(app, .Knob_Track))
		gallery_knob_arc(ctx, "value", size, 0.46, t*KNOB_SWEEP, track_width, accent, gallery_role(app, .Trace))
		face := size-18*u
		gallery_knob_center(ctx, gallery_knob_circle(ctx, "face", face, gallery_role(app, .Knob_Face),
			stroke=alicorn.Paint_Stroke{color=rim, width=1}), size, face)
		hover := gallery_knob_circle(ctx, "hover", face, gallery_role(app, .Knob_Face),
			stroke=hover_ring, fill=alicorn.Color{0, 0, 0, 0}, label="knob hover ring")
		gallery_knob_center(ctx, hover, size, face)
		if hover != 0 { _ = alicorn.visual_part_attach(ctx, hover, owner, alicorn.visual_part_core(.Overlay), .Owner_Hovered) }
		gallery_knob_pointer(ctx, "pointer", size, angle, 0.10, 0.28, 2.5*u, ink, gallery_role(app, .Knob_Face))
	case .Hairline_Dot:
		face := size-10*u
		gallery_knob_center(ctx, gallery_knob_circle(ctx, "face", face, gallery_role(app, .Knob_Face),
			stroke=alicorn.Paint_Stroke{color=rim, width=1}), size, face)
		gallery_knob_arc(ctx, "value", size, 0.46, t*KNOB_SWEEP, 1.5*u, accent, gallery_role(app, .Trace))
		hover := gallery_knob_circle(ctx, "hover", face, gallery_role(app, .Knob_Face),
			stroke=hover_ring, fill=alicorn.Color{0, 0, 0, 0}, label="knob hover ring")
		gallery_knob_center(ctx, hover, size, face)
		if hover != 0 { _ = alicorn.visual_part_attach(ctx, hover, owner, alicorn.visual_part_core(.Overlay), .Owner_Hovered) }
		dot := 6*u
		radius := face*0.5-9*u
		mark := gallery_knob_circle(ctx, "pointer", dot, gallery_role(app, .Trace), label="knob value mark")
		if mark != 0 {
			_ = alicorn.position_child(ctx, mark, alicorn.positioned(
				size*0.5+math.cos(angle)*radius-dot*0.5, size*0.5+math.sin(angle)*radius-dot*0.5))
		}
	case .Skirted_Pointer:
		gallery_knob_arc(ctx, "track", size, 0.48, KNOB_SWEEP, track_width, gallery_color(app, ctx, .Led_Off), gallery_role(app, .Led_Off))
		gallery_knob_arc(ctx, "value", size, 0.48, t*KNOB_SWEEP, track_width, gallery_color(app, ctx, .Led_On), gallery_role(app, .Led_On))
		skirt := size-14*u
		gallery_knob_center(ctx, gallery_knob_circle(ctx, "skirt", skirt, gallery_role(app, .Knob_Rim),
			stroke=alicorn.Paint_Stroke{color=alicorn.Color{0, 0, 0, 0.45}, width=1}), size, skirt)
		cap := skirt-12*u
		gallery_knob_center(ctx, gallery_knob_circle(ctx, "cap", cap, gallery_role(app, .Knob_Face),
			stroke=alicorn.Paint_Stroke{color=alicorn.Color{1, 1, 1, 0.08}, width=1}), size, cap)
		hover := gallery_knob_circle(ctx, "hover", skirt, gallery_role(app, .Knob_Face),
			stroke=hover_ring, fill=alicorn.Color{0, 0, 0, 0}, label="knob hover ring")
		gallery_knob_center(ctx, hover, size, skirt)
		if hover != 0 { _ = alicorn.visual_part_attach(ctx, hover, owner, alicorn.visual_part_core(.Overlay), .Owner_Hovered) }
		gallery_knob_pointer(ctx, "pointer", size, angle, 0.04, 0.36, 3*u, ink, gallery_role(app, .Knob_Face))
	}

	focus := gallery_knob_circle(ctx, "focus", size, alicorn.surface_core_color_role(.Focus),
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Focus), width=1.5},
		fill=alicorn.Color{0, 0, 0, 0}, label="knob focus ring")
	if focus != 0 {
		_ = alicorn.position_child(ctx, focus, alicorn.positioned(0, 0))
		_ = alicorn.visual_part_attach(ctx, focus, owner, alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
	}
}

gallery_knob_pointer :: proc(ctx: ^ui.UI, key: string, size, angle, r0, r1, width: f32, color: alicorn.Color, role: alicorn.Semantic_Surface_Color_Role) {
	line := alicorn.surface_begin(ctx, role, key=key, style=ui.layout_style(width=size, height=size),
		shape=alicorn.surface_shape_cubic_bezier(gallery_knob_line(angle, r0, r1)),
		fill=alicorn.Color{0, 0, 0, 0}, stroke=alicorn.Paint_Stroke{color=color, width=width}, label="knob pointer")
	if line == 0 { return }
	alicorn.surface_end(ctx)
	_ = alicorn.position_child(ctx, line, alicorn.positioned(0, 0))
	_ = alicorn.visual_part_attach(ctx, line, line, alicorn.visual_part_core(.Indicator))
}

PAD_KEYS :: alicorn.Interaction_Key_Set{.Left, .Right, .Up, .Down, .Home, .End}

// gallery_xy_pad is a two-axis control: pointer capture drags the puck, the
// arrow keys nudge it, and Home/End recenter or reset.
gallery_xy_pad :: proc(app: ^App, ctx: ^ui.UI, width, height: f32) {
	spec := gallery_spec(app)
	owner, _ := alicorn.button_begin(ctx, "Filter pad", key="gallery-xy-pad",
		style=ui.layout_style(.Column, width=width, height=height), presentation=.Custom)
	if owner == 0 { return }
	defer alicorn.button_end(ctx)
	_ = ui.interaction_scope(ctx, owner, rawptr(app), ui.Interaction_Scope_Options{keys=PAD_KEYS, pointers={.Primary_Down}})
	well := alicorn.surface_begin(ctx, gallery_role(app, .Pad), key="well",
		style=ui.layout_style(.Column, width=width, height=height),
		shape=gallery_panel_shape(spec.plot_radius), material=spec.well_material, physical_height=spec.well_height,
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Border), width=1}, stroke_placement=.Inside,
		label="pad surface")
	if well != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, well, alicorn.positioned(0, 0))
	}
	info, has_info := alicorn.node_info(ctx.runtime, owner)
	pad_before := [2]f32{app.pad_x, app.pad_y}
	for {
		event, found := ui.interaction_event_next(ctx, owner)
		if !found { break }
		switch event.kind {
		case .Key:
			#partial switch event.key {
			case .Left: app.pad_x -= 0.05
			case .Right: app.pad_x += 0.05
			case .Up: app.pad_y -= 0.05
			case .Down: app.pad_y += 0.05
			case .Home: app.pad_x, app.pad_y = 0.5, 0.5
			case .End: app.pad_x, app.pad_y = 0.62, 0.38
			}
		case .Pointer:
			#partial switch event.pointer.kind {
			case .Down:
				app.pad_dragging = ui.pointer_capture_begin(ctx, owner)
				_ = alicorn.focus(ctx.runtime, owner)
				fallthrough
			case .Move:
				if app.pad_dragging && has_info && info.bounds.w > 0 && info.bounds.h > 0 {
					app.pad_x = (event.pointer.x-info.bounds.x)/info.bounds.w
					app.pad_y = (event.pointer.y-info.bounds.y)/info.bounds.h
				}
			case .Up:
				app.pad_dragging = false
			case .Cancel:
				app.pad_dragging = false
				app.pad_cancelled += 1
			}
		}
	}
	app.pad_x = clamp(app.pad_x, 0, 1)
	app.pad_y = clamp(app.pad_y, 0, 1)
	if app.pad_x != pad_before.x || app.pad_y != pad_before.y { gallery_values_changed(app, ctx) }
	_ = alicorn.semantic_description(ctx, .Group, "Filter pad",
		description="Cutoff on the horizontal axis, resonance on the vertical axis. Use the arrow keys or drag.",
		value=fmt.tprintf("Cutoff %.0f percent, resonance %.0f percent", app.pad_x*100, (1-app.pad_y)*100),
		actions={.Focus})

	grid := alicorn.style_color(ctx, .Border)
	for index in 1..<4 {
		x := width*f32(index)/4
		y := height*f32(index)/4
		v := alicorn.container_begin(ctx, .Container, key=ui.key_u64(u64(100+index)), color=grid,
			style=ui.layout_style(width=1, height=height))
		if v != 0 { alicorn.container_end(ctx); _ = alicorn.position_child(ctx, v, alicorn.positioned(x, 0)) }
		h := alicorn.container_begin(ctx, .Container, key=ui.key_u64(u64(200+index)), color=grid,
			style=ui.layout_style(width=width, height=1))
		if h != 0 { alicorn.container_end(ctx); _ = alicorn.position_child(ctx, h, alicorn.positioned(0, y)) }
	}
	px, py := app.pad_x*width, app.pad_y*height
	accent := alicorn.style_color(ctx, .Accent)
	cross := accent
	cross.a = 0.45
	cv := alicorn.container_begin(ctx, .Container, key="cross-v", color=cross, style=ui.layout_style(width=1, height=height))
	if cv != 0 { alicorn.container_end(ctx); _ = alicorn.position_child(ctx, cv, alicorn.positioned(px, 0)) }
	ch := alicorn.container_begin(ctx, .Container, key="cross-h", color=cross, style=ui.layout_style(width=width, height=1))
	if ch != 0 { alicorn.container_end(ctx); _ = alicorn.position_child(ctx, ch, alicorn.positioned(0, py)) }
	puck_size := f32(16) if spec.knob != .Skirted_Pointer else 18
	puck := gallery_knob_circle(ctx, "puck", puck_size, alicorn.surface_core_color_role(.Accent),
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Window_Background), width=2}, label="pad position")
	if puck != 0 { _ = alicorn.position_child(ctx, puck, alicorn.positioned(px-puck_size*0.5, py-puck_size*0.5)) }
	focus := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Focus), key="focus",
		style=ui.layout_style(width=width, height=height), shape=gallery_panel_shape(spec.plot_radius),
		fill=alicorn.Color{0, 0, 0, 0}, stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Focus), width=1.5},
		stroke_placement=.Inside, label="pad focus ring")
	if focus != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, focus, alicorn.positioned(0, 0))
		_ = alicorn.visual_part_attach(ctx, focus, owner, alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
	}
}
