package main

import "core:fmt"
import "core:math"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

GAIN_MIN :: f32(-60)
GAIN_MAX :: f32(6)
GAIN_STEP :: f32(0.1)
DIAL_SWEEP :: f32(1.5*math.PI)
DIAL_START :: f32(0.75*math.PI)
DIAL_DRAG_TRAVEL :: f32(180)

Audio_Drag :: struct {
	active: bool,
	start_y: f32,
	start_gain: f32,
}

Audio_App :: struct {
	gain: f32,
	reduce_motion: bool,
	edit: ui.Text_Buffer,
	edit_invalid: bool,
	drag: Audio_Drag,
	slider_node: alicorn.Node_ID,
	motion_theme: alicorn.Style_Theme_ID,
}

audio_app_init :: proc(app: ^Audio_App) -> bool {
	edit, ok := ui.text_buffer("0.0")
	if !ok { return false }
	app^ = Audio_App{edit=edit}
	return true
}

audio_app_destroy :: proc(app: ^Audio_App) {
	ui.text_buffer_destroy(&app.edit)
}

audio_bound :: proc(value: f32) -> f32 {
	return clamp(math.round(value*10)/10, GAIN_MIN, GAIN_MAX)
}

audio_display :: proc(value: f32) -> string {
	if value > 0 { return fmt.tprintf("+%.1f dB", value) }
	return fmt.tprintf("%.1f dB", value)
}

audio_edit_text :: proc(value: f32) -> string {
	if value > 0 { return fmt.tprintf("+%.1f", value) }
	return fmt.tprintf("%.1f", value)
}

audio_parse_decimal :: proc(input: string) -> (value: f32, ok: bool) {
	if len(input) == 0 { return }
	i := 0
	sign := f64(1)
	if input[0] == '-' || input[0] == '+' {
		if input[0] == '-' { sign = -1 }
		i += 1
	}
	if i == len(input) { return }
	whole, fraction, divisor := f64(0), f64(0), f64(1)
	dot, digits := false, false
	for ; i < len(input); i += 1 {
		ch := input[i]
		if ch == '.' && !dot { dot = true; continue }
		if ch < '0' || ch > '9' { return }
		digits = true
		digit := f64(ch-'0')
		if dot { fraction = fraction*10+digit; divisor *= 10 }
		else { whole = whole*10+digit }
	}
	if !digits { return }
	value, ok = f32(sign*(whole+fraction/divisor)), true
	return
}

audio_apply_gain :: proc(app: ^Audio_App, value: f32, sync_edit: bool = true) {
	app.gain = audio_bound(value)
	app.edit_invalid = false
	if sync_edit { _ = ui.text_buffer_set(&app.edit, audio_edit_text(app.gain)) }
}

audio_dial_line :: proc(angle, inner, outer: f32) -> [4][2]f32 {
	dx, dy := math.cos(angle), math.sin(angle)
	a := [2]f32{0.5+dx*inner, 0.5+dy*inner}
	b := [2]f32{0.5+dx*outer, 0.5+dy*outer}
	return {a, a+(b-a)/3, a+(b-a)*2/3, b}
}

audio_dial_arc :: proc(ctx: ^ui.UI, key: string, size, sweep: f32, color: alicorn.Color, width: f32) {
	if sweep <= 0.005 { return }
	id := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Accent), key=key,
		style=ui.layout_style(width=size, height=size),
		shape=alicorn.surface_shape_arc(DIAL_START, sweep, radius=0.43),
		fill=alicorn.Color{0, 0, 0, 0}, stroke=alicorn.Paint_Stroke{color=color, width=width}, label="output gain arc")
	if id != 0 { alicorn.surface_end(ctx); _ = alicorn.position_child(ctx, id, alicorn.positioned(0, 0)) }
}

audio_render :: proc(app: ^Audio_App, ctx: ^ui.UI) {
	if app.motion_theme == 0 {
		theme := alicorn.DEFAULT_STYLE_THEME
		theme.motion_policy = alicorn.DEFAULT_MOTION_THEME_POLICY
		theme.motion_policy.translation.omega = 21
		app.motion_theme = alicorn.style_theme_register(ctx.runtime, theme)
	}
	environment := alicorn.Style_Environment{theme=app.motion_theme}
	if app.reduce_motion {
		preferences := ctx.runtime.style_environment.accessibility
		preferences.reduce_motion = true
		environment.accessibility = preferences
		environment.accessibility_set = true
	}
	env_scope := alicorn.style_environment_push(ctx, environment)
	width := ctx.runtime.viewport.w
	compact := width < 420
	dial_size := f32(220)
	if compact { dial_size = 94 }
	else { dial_size = min(dial_size, max(130, width*0.28)) }
	font_size := f32(36)
	if compact { font_size = 25 }

	if ui.column(ctx, key="audio-root", grow=1, padding=10 if compact else 20, gap=4 if compact else 12, align=.Center, label="Output Gain") {
		if ui.row(ctx, key="audio-header", width=-1, align=.Center) {
			ui.text(ctx, "MASTER BUS", key="header-title", size=11, style=ui.layout_style(.Row, grow=1),
				color=ui.rgb(0xA7B1BE), text_style=alicorn.Text_Style{font_weight=600})
			ui.text(ctx, "OUTPUT · 01", key="header-index", size=10, color=ui.rgb(0x697684))
		}

		owner, _ := alicorn.button_begin(ctx, "Output gain", key="output-gain-slider",
			style=ui.layout_style(.Column, width=dial_size, height=dial_size),
			presentation=.Custom, pointer_hit_shape=.Circle)
		app.slider_node = owner
		if owner != 0 {
			_ = ui.interaction_scope(ctx, owner, rawptr(app), ui.Interaction_Scope_Options{
				keys={.Left, .Right, .Up, .Down, .Home}, pointers={.Primary_Down},
					semantic_actions={.Increment, .Decrement, .Set_Value},
			})
			before := app.gain
			for {
				event, found := ui.interaction_event_next(ctx, owner)
				if !found { break }
				if event.kind == .Key {
					step := f32(1)
					
					#partial switch event.key {
					case .Right, .Up: app.gain += step
					case .Left, .Down: app.gain -= step
					case .Home: app.gain = 0
					}
				} else if event.kind == .Pointer {
					#partial switch event.pointer.kind {
					case .Down:
						if ui.pointer_capture_begin(ctx, owner) {
							app.drag = Audio_Drag{active=true, start_y=event.pointer.y, start_gain=app.gain}
							_ = alicorn.focus(ctx.runtime, owner)
						}
					case .Move:
						if app.drag.active {
							delta := (app.drag.start_y-event.pointer.y)/DIAL_DRAG_TRAVEL*(GAIN_MAX-GAIN_MIN)
							if event.pointer.modifiers.shift { delta *= 0.1 }
							app.gain = app.drag.start_gain+delta
						}
					case .Up: app.drag = {}
					case .Cancel:
						if app.drag.active { app.gain = app.drag.start_gain }
						app.drag = {}
					}
				}
			}
			for {
				request, found := ui.interaction_semantic_action_next(ctx, owner)
				if !found { break }
				#partial switch request.action {
				case .Increment: app.gain += GAIN_STEP
				case .Decrement: app.gain -= GAIN_STEP
				case .Set_Value: app.gain = f32(request.numeric_value)
				}
			}
			app.gain = audio_bound(app.gain)
			if app.gain != before { app.edit_invalid = false; _ = ui.text_buffer_set(&app.edit, audio_edit_text(app.gain)) }
			_ = alicorn.semantic_description(ctx, .Slider, "Output gain", value=audio_display(app.gain), actions={.Focus})
			_ = alicorn.semantic_numeric_range(ctx, f64(app.gain), f64(GAIN_MIN), f64(GAIN_MAX), f64(GAIN_STEP))

			audio_dial_arc(ctx, "dial-track", dial_size, DIAL_SWEEP, ui.rgb(0x35404B), 3)
			fraction := (app.gain-GAIN_MIN)/(GAIN_MAX-GAIN_MIN)
			audio_dial_arc(ctx, "dial-fill", dial_size, fraction*DIAL_SWEEP, ui.rgb(0x66D4B0), 3)
			face := f32(dial_size-18)
			face_id := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Surface), key="dial-face",
				style=ui.layout_style(width=face, height=face), shape=alicorn.surface_shape_circle(),
				fill=ui.rgb(0x1B232B), stroke=alicorn.Paint_Stroke{color=ui.rgb(0x36424D), width=1}, label="dial face")
			if face_id != 0 { alicorn.surface_end(ctx); _ = alicorn.position_child(ctx, face_id, alicorn.positioned((dial_size-face)*0.5, (dial_size-face)*0.5)) }
			hover := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Surface), key="dial-hover",
				style=ui.layout_style(width=dial_size, height=dial_size), shape=alicorn.surface_shape_circle(),
				fill=alicorn.Color{0, 0, 0, 0}, stroke=alicorn.Paint_Stroke{color=ui.rgb(0x66D4B0), width=1}, label="dial hover ring")
			if hover != 0 {
				alicorn.surface_end(ctx); _ = alicorn.position_child(ctx, hover, alicorn.positioned(0, 0))
				_ = alicorn.visual_part_attach(ctx, hover, owner, alicorn.visual_part_core(.Overlay), .Owner_Hovered)
			}
			angle := DIAL_START + fraction*DIAL_SWEEP
			needle := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Accent), key="dial-needle",
				style=ui.layout_style(width=dial_size, height=dial_size),
				shape=alicorn.surface_shape_cubic_bezier(audio_dial_line(angle, 0.12, 0.31)),
				fill=alicorn.Color{0, 0, 0, 0}, stroke=alicorn.Paint_Stroke{color=ui.rgb(0xE7F2EE), width=2}, label="dial value needle")
			if needle != 0 {
				alicorn.surface_end(ctx); _ = alicorn.position_child(ctx, needle, alicorn.positioned(0, 0))
				_ = alicorn.visual_part_attach(ctx, needle, needle, alicorn.visual_part_core(.Indicator))
			}
			dot := f32(8)
			marker := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Accent), key="dial-value-marker",
				style=ui.layout_style(width=dot, height=dot), shape=alicorn.surface_shape_circle(),
				fill=ui.rgb(0x66D4B0), label="settling gain marker")
			if marker != 0 {
				alicorn.surface_end(ctx)
				_ = alicorn.position_child(ctx, marker, alicorn.positioned((dial_size-dot)*0.5, (dial_size-dot)*0.5))
				radius := f64(dial_size*0.34)
				status := ui.motion(ctx, marker, ui.Motion_Target{
					translation=ui.Motion_Vector2{math.cos(f64(angle))*radius, math.sin(f64(angle))*radius},
					has_translation=true,
				})
				_ = status
				_ = alicorn.visual_part_attach(ctx, marker, marker, alicorn.visual_part_core(.Indicator))
			}
			focus_ring := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Focus), key="dial-focus-ring",
				style=ui.layout_style(width=dial_size, height=dial_size), shape=alicorn.surface_shape_circle(),
				fill=alicorn.Color{0, 0, 0, 0}, stroke=alicorn.Paint_Stroke{color=ui.rgb(0xF1C978), width=2}, label="dial keyboard focus ring")
			if focus_ring != 0 {
				alicorn.surface_end(ctx); _ = alicorn.position_child(ctx, focus_ring, alicorn.positioned(0, 0))
				_ = alicorn.visual_part_attach(ctx, focus_ring, owner, alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
			}
			alicorn.button_end(ctx)
		}

		ui.text(ctx, audio_display(app.gain), key="gain-readout", size=font_size, color=ui.rgb(0xE8F0EC), decorative=true,
			text_style=alicorn.Text_Style{font_weight=700})
		if ui.row(ctx, key="audio-readout-meta", width=-1, justify=.Center) {
			ui.text(ctx, "−60 dB", key="gain-min", size=10, color=ui.rgb(0x6D7B88), decorative=true)
			ui.text(ctx, "  /  ", key="gain-separator", size=10, color=ui.rgb(0x495662), decorative=true)
			ui.text(ctx, "+6 dB", key="gain-max", size=10, color=ui.rgb(0x6D7B88), decorative=true)
		}

		if ui.row(ctx, key="gain-actions", width=-1, gap=8, align=.Center) {
			field := ui.text_field(ctx, "Set output (dB)", &app.edit, key="gain-entry", width=-1, grow=1, height=32)
			if field.submitted { audio_commit_entry(app) }
			_ = ui.interaction_scope(ctx, field.node, rawptr(app), ui.Interaction_Scope_Options{
				keys={.Escape}, text_preempt_keys={.Escape},
			})
			for {
				event, found := ui.interaction_event_next(ctx, field.node)
				if !found { break }
				if event.kind == .Key && event.key == .Escape {
					app.edit_invalid = false
					_ = ui.text_buffer_set(&app.edit, audio_edit_text(app.gain))
				}
			}
			if app.edit_invalid {
				_ = alicorn.semantic_augment(ctx, description="Enter a value from minus 60.0 to plus 6.0 dB.",
					states_add=alicorn.semantic_states_add({}, .Invalid))
			}
			if ui.button(ctx, "Reset gain", key="gain-reset", width=94, height=32, variant=.Quiet) { audio_apply_gain(app, 0) }
		}
		if app.edit_invalid {
			ui.text(ctx, "Use −60.0 to +6.0 dB", key="gain-error", size=10, color=ui.rgb(0xF08A79), decorative=true)
		}
		_ = ui.checkbox(ctx, "Reduce motion", &app.reduce_motion, key="reduce-motion", height=18)
	}
	if env_scope.active { alicorn.style_environment_pop(ctx, env_scope) }
}

audio_commit_entry :: proc(app: ^Audio_App) {
	value, parsed := audio_parse_decimal(app.edit.text)
	if !parsed || value < GAIN_MIN || value > GAIN_MAX {
		app.edit_invalid = true
		return
	}
	audio_apply_gain(app, value)
}

AUDIO_FINE_INCREMENT :: alicorn.Action_ID(21601)
AUDIO_FINE_DECREMENT :: alicorn.Action_ID(21602)

AUDIO_BINDINGS :: alicorn.Binding_Table{
	bindings=[]alicorn.Command_Binding{
		{
			command=AUDIO_FINE_INCREMENT,
			strokes=[][]alicorn.Binding_Key{
				{{key=.Up, modifiers={.Shift}}},
				{{key=.Right, modifiers={.Shift}}},
			},
			scope="Global",
			description="Fine increment output gain",
		},
		{
			command=AUDIO_FINE_DECREMENT,
			strokes=[][]alicorn.Binding_Key{
				{{key=.Down, modifiers={.Shift}}},
				{{key=.Left, modifiers={.Shift}}},
			},
			scope="Global",
			description="Fine decrement output gain",
		},
	},
}

audio_on_command :: proc(app: ^Audio_App, rt: ^alicorn.Runtime, command: alicorn.Action_ID) {
	if app.slider_node == 0 || alicorn.focused_node(rt) != app.slider_node { return }
	switch command {
	case AUDIO_FINE_INCREMENT: audio_apply_gain(app, app.gain+GAIN_STEP)
	case AUDIO_FINE_DECREMENT: audio_apply_gain(app, app.gain-GAIN_STEP)
	}
}

main :: proc() {
	app: Audio_App
	if !audio_app_init(&app) { return }
	defer audio_app_destroy(&app)
	ui.run(&app, audio_render, title="Output Gain", width=960, height=680,
		bindings=AUDIO_BINDINGS, on_command=audio_on_command)
}
