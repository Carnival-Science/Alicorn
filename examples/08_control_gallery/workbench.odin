package main

// Signal workbench: the opening screen. An oscillator (waveform, gain,
// frequency, phase) drives a retained waveform plot, a scrubbable playhead,
// and two output meters. Every value lives in App; geometry is republished
// after layout only when an input changes, and the playhead and meters move
// through retained motion without an application tick.

import "core:fmt"
import "core:math"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

GALLERY_WINDOW_MS :: f32(6.8)
SIGNAL_PLOT_INSET :: f32(0)
SIGNAL_FILL_BIN_COUNT :: 192
SIGNAL_MIN_TRACE_POINTS :: 96
SIGNAL_TRACE_SPACING_PIXELS :: f32(3)
SIGNAL_VERTICAL_GRID_LINE_COUNT :: 9
SIGNAL_HORIZONTAL_GRID_LINE_COUNT :: 3
SIGNAL_GRID_SEGMENT_COUNT :: SIGNAL_VERTICAL_GRID_LINE_COUNT + SIGNAL_HORIZONTAL_GRID_LINE_COUNT
// Reserve a small amount of headroom while accounting for the fill, grid, and
// antialiased stroke geometry in Alicorn's bounded retained surface mesh.
SIGNAL_RESERVED_GEOMETRY_VERTICES :: 128
SIGNAL_MAX_TRACE_POINTS :: (alicorn.GPU_SURFACE_MAX_VERTICES-SIGNAL_RESERVED_GEOMETRY_VERTICES-
	SIGNAL_FILL_BIN_COUNT*alicorn.GPU_SURFACE_RECTANGLE_VERTICES-
	SIGNAL_GRID_SEGMENT_COUNT*alicorn.GPU_SURFACE_RECTANGLE_VERTICES-
	alicorn.GPU_SURFACE_STROKE_PATH_CAP_VERTICES)/alicorn.GPU_SURFACE_STROKE_PATH_SEGMENT_VERTICES+1
SIGNAL_DB_FLOOR :: f32(-36)

GALLERY_DEFAULT_GAIN :: f32(0.75)
GALLERY_DEFAULT_FREQUENCY :: f32(440)
GALLERY_DEFAULT_PHASE :: f32(0)

PLAYHEAD_KEYS :: alicorn.Interaction_Key_Set{.Left, .Right, .Home, .End, .Page_Up, .Page_Down}

Signal_Preset :: enum u64 { Sine = 1, Triangle, Square, Harmonic }

Signal_Plot :: struct {
	surface:       alicorn.Node_ID,
	width, height: f32,
	pixel_width:   int,
	preset:        Signal_Preset,
	gain, frequency, phase: f32,
	show_grid, fill: bool,
	trace, grid, shade: alicorn.Color,
	thickness:     f32,
}

gallery_signal_cycles :: proc(frequency, phase, t_ms: f32) -> f32 {
	return frequency*t_ms/1000 + phase/360
}

gallery_signal_sample :: proc(preset: Signal_Preset, cycles: f32) -> f32 {
	x := cycles-math.floor(cycles)
	switch preset {
	case .Sine:
		return math.sin(2*math.PI*x)
	case .Triangle:
		// 0 at the cycle start, +1 at a quarter, -1 at three quarters.
		if x < 0.25 { return 4*x }
		if x < 0.75 { return 2-4*x }
		return 4*x-4
	case .Square:
		return 0.8 if x < 0.5 else -0.8
	case .Harmonic:
		p := 2*math.PI*x
		return 0.72*math.sin(p) + 0.2*math.sin(2*p+0.6) + 0.08*math.sin(3*p)
	}
	return 0
}

gallery_signal_peak :: proc(preset: Signal_Preset) -> f32 {
	switch preset {
	case .Sine, .Triangle: return 1
	case .Square: return 0.8
	case .Harmonic: return 0.93
	}
	return 1
}

gallery_signal_rms :: proc(preset: Signal_Preset) -> f32 {
	switch preset {
	case .Sine: return 0.7071
	case .Triangle: return 0.5774
	case .Square: return 0.8
	case .Harmonic: return 0.5299
	}
	return 0.7
}

gallery_signal_y :: proc(value, gain, height: f32) -> f32 {
	return height*0.5 - value*gain*height*0.42
}

gallery_db_fraction :: proc(level: f32) -> f32 {
	if level <= 0.0001 { return 0 }
	db := 20*math.log10(level)
	return clamp((db-SIGNAL_DB_FLOOR)/(-SIGNAL_DB_FLOOR), 0, 1)
}

gallery_workbench :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if ui.row(ctx, key="workbench-header", gap=16, align=.Center) {
		gallery_page_title(app, ctx, "Signal workbench", "Shape, modulate and explore a signal.")
		options := [4]alicorn.Select_Option{
			{key=u64(Signal_Preset.Sine), label="Sine wave"},
			{key=u64(Signal_Preset.Triangle), label="Triangle"},
			{key=u64(Signal_Preset.Square), label="Square"},
			{key=u64(Signal_Preset.Harmonic), label="Harmonic"},
		}
		choice := alicorn.select_control(ctx, "signal-preset", "Waveform", options[:], u64(app.signal_preset),
			style=ui.layout_style(width=164, height=spec.button_height+4))
		if choice.changed { app.signal_preset = Signal_Preset(choice.selected_key) }
	}

	if gallery_panel(app, ctx, "signal-card", "Waveform", gap=8) {
		gallery_signal_plot(app, ctx)
		if ui.row(ctx, key="signal-axis", justify=.Space_Between, align=.Center) {
			labels := [3]string{"0 ms", fmt.tprintf("%.1f ms", GALLERY_WINDOW_MS*0.5), fmt.tprintf("%.1f ms", GALLERY_WINDOW_MS)}
			for label, index in labels {
				ui.text(ctx, label, key=ui.key_u64(u64(index+1)), size=spec.caption_size, font=spec.numeric_font,
					decorative=true, color=alicorn.style_color(ctx, .Muted_Text))
			}
		}
	}

	wide := gallery_wide(app, ctx)
	if gallery_columns(ctx, "signal-workbench", wide, spec.section_gap, stretch=true) {
		gallery_oscillator(app, ctx, wide)
		gallery_output(app, ctx, wide)
	}
}

gallery_plot_height :: proc(ctx: ^ui.UI) -> f32 {
	return clamp(ui.viewport_bounds(ctx).h-440, 170, 360)
}

gallery_playhead_x :: proc(app: ^App, width: f32) -> f32 {
	return SIGNAL_PLOT_INSET + app.playhead_ms/GALLERY_WINDOW_MS*max(width-2*SIGNAL_PLOT_INSET, 0)
}

gallery_signal_plot :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	height := gallery_plot_height(ctx)
	owner, _ := alicorn.button_begin(ctx, "Playhead", key="signal-plot",
		style=ui.layout_style(.Column, width=-1, height=height), presentation=.Custom)
	if owner == 0 { return }
	defer alicorn.button_end(ctx)
	_ = ui.interaction_scope(ctx, owner, rawptr(app), ui.Interaction_Scope_Options{
		keys=PLAYHEAD_KEYS, pointers={.Primary_Down},
	})
	info, has_info := alicorn.node_info(ctx.runtime, owner)
	playhead_before := app.playhead_ms
	step := GALLERY_WINDOW_MS/68
	for {
		event, found := ui.interaction_event_next(ctx, owner)
		if !found { break }
		switch event.kind {
		case .Key:
			#partial switch event.key {
			case .Left: app.playhead_ms -= step
			case .Right: app.playhead_ms += step
			case .Page_Down: app.playhead_ms -= step*10
			case .Page_Up: app.playhead_ms += step*10
			case .Home: app.playhead_ms = 0
			case .End: app.playhead_ms = GALLERY_WINDOW_MS
			}
		case .Pointer:
			#partial switch event.pointer.kind {
			case .Down:
				app.scrubbing = ui.pointer_capture_begin(ctx, owner)
				_ = alicorn.focus(ctx.runtime, owner)
				fallthrough
			case .Move:
				if app.scrubbing && has_info && info.bounds.w > 2*SIGNAL_PLOT_INSET {
					t := (event.pointer.x-info.bounds.x-SIGNAL_PLOT_INSET)/(info.bounds.w-2*SIGNAL_PLOT_INSET)
					app.playhead_ms = clamp(t, 0, 1)*GALLERY_WINDOW_MS
				}
			case .Up, .Cancel:
				app.scrubbing = false
			}
		}
	}
	app.playhead_ms = clamp(app.playhead_ms, 0, GALLERY_WINDOW_MS)
	if app.playhead_ms != playhead_before { gallery_values_changed(app, ctx) }
	// Published after input, so the announced position matches the painted one.
	_ = alicorn.semantic_description(ctx, .Slider, "Playhead",
		description="Drag the waveform or use the arrow keys to move the playhead.",
		value=fmt.tprintf("%.2f milliseconds", app.playhead_ms), actions={.Focus})
	_ = alicorn.semantic_numeric_range(ctx, f64(app.playhead_ms), 0, f64(GALLERY_WINDOW_MS), 0.1)

	if gallery_well(app, ctx, "plot-well", "Waveform plot", height=height) {
		app.signal_surface = alicorn.gpu_geometry_surface(ctx, "signal-waveform",
			ui.layout_style(.Column, width=-1, height=height, clip=true))
		labels := [3]string{"+1.0", "0.0", "−1.0"}
		for label, index in labels {
			y := [3]f32{6, height*0.5-3, height-6}
			vertical := [3]alicorn.Positioned_Vertical{.Top, .Bottom, .Bottom}
			_ = ui.positioned_text(ctx, label, 8, y[index], key=ui.key_u64(u64(index+10)),
				size=spec.caption_size, font=spec.numeric_font, color=alicorn.style_color(ctx, .Muted_Text),
				vertical=vertical[index])
		}
		gallery_playhead(app, ctx, height)
	}
	focus := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Focus), key="focus",
		style=ui.layout_style(height=height), shape=gallery_panel_shape(spec.plot_radius),
		fill=alicorn.Color{0, 0, 0, 0}, stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Focus), width=1.5},
		stroke_placement=.Inside, label="plot focus ring")
	if focus != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, focus, alicorn.positioned(0, 0, width_mode=.Fill_Available))
		_ = alicorn.visual_part_attach(ctx, focus, owner, alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
	}
}

// The playhead is an inert layer. Only its paint translation moves: Direct
// while scrubbing, Settle otherwise (which Reduced Motion snaps).
gallery_playhead :: proc(app: ^App, ctx: ^ui.UI, height: f32) {
	width := app.signal_plot.width
	if width <= 2*SIGNAL_PLOT_INSET { return }
	spec := gallery_spec(app)
	treatment := gallery_treatment(app)
	layer := alicorn.container_begin(ctx, .Container, key="signal-playhead-layer",
		style=ui.layout_style(.Column, width=24, height=height))
	if layer == 0 { return }
	line_color := alicorn.style_color(ctx, .Text)
	line_color.a = 0.75
	line_width := f32(1.5) if treatment != .Paper else 1
	line := alicorn.container_begin(ctx, .Container, key="signal-playhead", color=line_color,
		style=ui.layout_style(width=line_width, height=height))
	if line != 0 {
		alicorn.container_end(ctx)
		_ = alicorn.position_child(ctx, line, alicorn.positioned(12-line_width*0.5, 0))
	}
	switch treatment {
	case .Ember:
		head := gallery_knob_circle(ctx, "head", 9, alicorn.surface_core_color_role(.Text), label="playhead handle")
		if head != 0 { _ = alicorn.position_child(ctx, head, alicorn.positioned(7.5, 0)) }
	case .Paper:
	case .Hardware:
		head := alicorn.surface_begin(ctx, gallery_role(app, .Led_On), key="head",
			style=ui.layout_style(width=10, height=6), shape=alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=1},
			label="playhead lamp")
		if head != 0 {
			alicorn.surface_end(ctx)
			_ = alicorn.position_child(ctx, head, alicorn.positioned(7, 0))
		}
	}
	alicorn.container_end(ctx)
	_ = alicorn.position_child(ctx, layer, alicorn.positioned(0, 0))
	_ = spec
	x := f64(gallery_playhead_x(app, width)-12)
	intent := alicorn.Motion_Intent.Direct if app.scrubbing else .Settle
	_ = ui.motion(ctx, layer, ui.Motion_Target{translation={x, 0}, has_translation=true}, intent=intent)
}

// GALLERY_HERO_KNOB_SCALE enlarges the Workbench's three knobs relative to the
// treatment's standard knob metric: they are the page's primary controls.
GALLERY_HERO_KNOB_SCALE :: 1.3

// Gallery_Band holds the Workbench band's control sizes. The Oscillator and
// Output panels share one height through the fit-content Row's stretch: each
// panel is auto-height (-1), so both take the taller one's height.
Gallery_Band :: struct {
	height: f32, // -1 (stretch) when side by side; fit-content when stacked
	knob: f32,
	meter: f32,
}

gallery_band :: proc(app: ^App, wide: bool) -> Gallery_Band {
	spec := gallery_spec(app)
	knob := f32(int(spec.knob_size*GALLERY_HERO_KNOB_SCALE))
	return Gallery_Band{height=-1 if wide else alicorn.LAYOUT_SIZE_FIT_CONTENT, knob=knob, meter=knob+8}
}

gallery_oscillator :: proc(app: ^App, ctx: ^ui.UI, wide: bool) {
	spec := gallery_spec(app)
	band := gallery_band(app, wide)
	if gallery_panel(app, ctx, "signal-oscillator", "Oscillator", grow=1 if wide else 0, height=band.height) {
		gallery_heading(ctx, spec, "Oscillator")
		if ui.column(ctx, key="stage", grow=1 if wide else 0, justify=.Center) {
			if ui.row(ctx, key="knobs", align=.Start, justify=.Space_Around) {
				_ = gallery_knob(app, ctx, 1, "gain", "Gain", &app.gain, 0, 1, 0.01, gallery_format_gain, size=band.knob)
				_ = gallery_knob(app, ctx, 2, "frequency", "Frequency", &app.frequency, 110, 1760, 10, gallery_format_hz, size=band.knob)
				_ = gallery_knob(app, ctx, 3, "phase", "Phase", &app.phase, 0, 360, 5, gallery_format_degrees, size=band.knob)
			}
		}
	}
}

gallery_output :: proc(app: ^App, ctx: ^ui.UI, wide: bool) {
	spec := gallery_spec(app)
	band := gallery_band(app, wide)
	// The dB scale's width follows the text scale so "0 dB" never clips.
	text_scale := app.text_scale if app.text_scale > 0 else 1
	scale_width := max(f32(40), 4*spec.caption_size*0.62*text_scale+8)
	if gallery_panel(app, ctx, "signal-output", "Output", width=196+scale_width if wide else -1, height=band.height) {
		gallery_heading(ctx, spec, "Output")
		meter_height := band.meter
		if ui.column(ctx, key="stage", grow=1 if wide else 0, justify=.Center) {
			if ui.row(ctx, key="meters", gap=10, align=.Start, justify=.Center) {
				level := app.gain if app.playing else 0
				gallery_meter(app, ctx, "peak", "Peak", gallery_db_fraction(level*gallery_signal_peak(app.signal_preset)), meter_height)
				gallery_meter(app, ctx, "rms", "RMS", gallery_db_fraction(level*gallery_signal_rms(app.signal_preset)), meter_height)
				if alicorn.container_begin(ctx, .Container, key="scale", style=ui.layout_style(.Column, width=scale_width, height=meter_height)) != 0 {
					marks := [3]string{"0 dB", "−12", "−24"}
					for mark, index in marks {
						y := meter_height*f32(index)/3
						_ = ui.positioned_text(ctx, mark, 0, y, key=ui.key_u64(u64(index+1)), size=spec.caption_size,
							font=spec.numeric_font, color=alicorn.style_color(ctx, .Muted_Text),
							vertical=.Top if index == 0 else .Middle)
					}
					alicorn.container_end(ctx)
				}
			}
		}
		if ui.row(ctx, key="transport", gap=8) {
			label := "Stop" if app.playing else "Play"
			if ui.button(ctx, label, key="transport-play", height=spec.button_height, width=-1, grow=1, variant=.Primary,
				state=ui.Button_State{selected=app.playing}) {
				app.playing = !app.playing
				if app.playing { app.playhead_ms = GALLERY_WINDOW_MS }
			}
			if ui.button(ctx, "Reset", key="transport-reset", height=spec.button_height, width=-1, grow=1) {
				app.playing = false
				app.gain = GALLERY_DEFAULT_GAIN
				app.frequency = GALLERY_DEFAULT_FREQUENCY
				app.phase = GALLERY_DEFAULT_PHASE
				app.playhead_ms = 0
			}
		}
	}
}

// gallery_meter: the fill is a full-height gradient surface clipped by its
// track; retained motion translates it, so level changes repaint only.
gallery_meter :: proc(app: ^App, ctx: ^ui.UI, key, label: string, fraction, height: f32) {
	spec := gallery_spec(app)
	treatment := gallery_treatment(app)
	width := spec.meter_width
	if ui.column(ctx, key=key, gap=6, align=.Center, label=label) {
		track := alicorn.surface_begin(ctx, gallery_role(app, .Meter_Track), key="track",
			style=ui.layout_style(.Column, width=width, height=height, clip=true),
			shape=gallery_panel_shape(min(spec.control_radius, width*0.5)),
			material=spec.well_material if treatment == .Hardware else alicorn.MATERIAL_FLAT,
			physical_height=spec.well_height if treatment == .Hardware else 0,
			label=fmt.tprintf("%s level", label))
		if track != 0 {
			_ = alicorn.semantic_description(ctx, .Progress, fmt.tprintf("%s level", label),
				value=fmt.tprintf("%.0f percent of scale", fraction*100))
			_ = alicorn.semantic_numeric_range(ctx, f64(fraction), 0, 1, 0)
			gradient := alicorn.SURFACE_GRADIENT_DISABLED
			if treatment != .Paper { gradient = alicorn.surface_gradient_to(gallery_role(app, .Meter_Low)) }
			fill := alicorn.surface_begin(ctx, gallery_role(app, .Meter_High if treatment != .Paper else .Trace), key="fill",
				style=ui.layout_style(width=width, height=height), gradient=gradient,
				shape=gallery_panel_shape(min(spec.control_radius, width*0.5)), label="meter fill")
			if fill != 0 {
				alicorn.surface_end(ctx)
				_ = alicorn.position_child(ctx, fill, alicorn.positioned(0, 0))
				_ = alicorn.visual_part_attach(ctx, fill, track, alicorn.visual_part_core(.Indicator))
				_ = ui.motion(ctx, fill, ui.Motion_Target{translation={0, f64((1-fraction)*height)}, has_translation=true})
			}
			if treatment == .Hardware {
				// LED segments: separators in the window color over the fill.
				segment := f32(6)
				count := int(height/segment)
				for index in 1..<count {
					gap := alicorn.container_begin(ctx, .Container, key=ui.key_u64(u64(100+index)),
						color=alicorn.style_color(ctx, .Editor_Background), style=ui.layout_style(width=width, height=1.5))
					if gap != 0 {
						alicorn.container_end(ctx)
						_ = alicorn.position_child(ctx, gap, alicorn.positioned(0, f32(index)*segment))
					}
				}
			}
			alicorn.surface_end(ctx)
		}
		ui.text(ctx, gallery_label_text(spec, label), key="label", size=spec.caption_size, font=spec.label_font,
			decorative=true, color=alicorn.style_color(ctx, .Muted_Text))
	}
}

// gallery_update_signal runs after layout. It republishes retained geometry
// only when the plot's inputs or size changed.
gallery_update_signal :: proc(app: ^App, rt: ^alicorn.Runtime) {
	if app.section != .Workbench { return }
	surface, ok := alicorn.gpu_surface_context(rt, app.signal_surface)
	if !ok { return }
	width, height := surface.logical_bounds.w, surface.logical_bounds.h
	if width <= 2*SIGNAL_PLOT_INSET || height <= 0 { return }
	treatment := gallery_treatment(app)
	palette_trace, palette_grid, palette_fill := gallery_signal_colors(app, rt)
	spec := gallery_spec(app)
	plot := Signal_Plot{
		surface=app.signal_surface,
		width=width, height=height, pixel_width=surface.pixel_width,
		preset=app.signal_preset, gain=app.gain, frequency=app.frequency, phase=app.phase,
		show_grid=app.signal_show_grid, fill=treatment != .Paper,
		trace=palette_trace, grid=palette_grid, shade=palette_fill,
		thickness=spec.trace_thickness,
	}
	if plot == app.signal_plot && surface.payload_revision != 0 { return }

	segments: [16]alicorn.GPU_Surface_Line_Segment
	shading: [SIGNAL_FILL_BIN_COUNT]alicorn.GPU_Surface_Filled_Rectangle
	points: [SIGNAL_MAX_TRACE_POINTS]alicorn.GPU_Surface_Point
	segment_count, point_count := 0, 0
	plot_width := width-2*SIGNAL_PLOT_INSET
	baseline := height*0.5
	if plot.show_grid {
		for i in 1..=SIGNAL_VERTICAL_GRID_LINE_COUNT {
			x := SIGNAL_PLOT_INSET + f32(i)*plot_width/f32(SIGNAL_VERTICAL_GRID_LINE_COUNT+1)
			segments[segment_count] = {{x, 0}, {x, height}, 1, plot.grid}
			segment_count += 1
		}
		for i in 1..=SIGNAL_HORIZONTAL_GRID_LINE_COUNT {
			y := f32(i)*height/f32(SIGNAL_HORIZONTAL_GRID_LINE_COUNT+1)
			segments[segment_count] = {{SIGNAL_PLOT_INSET, y}, {width-SIGNAL_PLOT_INSET, y}, 1, plot.grid}
			segment_count += 1
		}
	}

	x_of :: proc(t_ms, inset, plot_width: f32) -> f32 { return inset + t_ms/GALLERY_WINDOW_MS*plot_width }
	switch plot.preset {
	case .Sine, .Harmonic:
		pixel_scale := f32(surface.pixel_width)/width if surface.pixel_width > 0 else surface.dpi_scale
		count := gallery_signal_trace_point_count(plot_width, pixel_scale)
		for i in 0..<count {
			t := f32(i)/f32(count-1)*GALLERY_WINDOW_MS
			v := gallery_signal_sample(plot.preset, gallery_signal_cycles(plot.frequency, plot.phase, t))
			points[point_count] = {x_of(t, SIGNAL_PLOT_INSET, plot_width), gallery_signal_y(v, plot.gain, height)}
			point_count += 1
		}
	case .Triangle, .Square:
		// Both are piecewise linear. Emit exact corners (quarter cycles for the
		// triangle, half-cycle edges for the square) instead of uniform samples.
		division := f32(4) if plot.preset == .Triangle else 2
		start := gallery_signal_cycles(plot.frequency, plot.phase, 0)
		end := gallery_signal_cycles(plot.frequency, plot.phase, GALLERY_WINDOW_MS)
		cycles_per_ms := plot.frequency/1000
		emit :: proc(points: ^[SIGNAL_MAX_TRACE_POINTS]alicorn.GPU_Surface_Point, count: ^int, x, y: f32) {
			if count^ < SIGNAL_MAX_TRACE_POINTS { points[count^] = {x, y}; count^ += 1 }
		}
		first := gallery_signal_sample(plot.preset, start)
		emit(&points, &point_count, SIGNAL_PLOT_INSET, gallery_signal_y(first, plot.gain, height))
		k := math.floor(start*division)+1
		for k/division < end {
			c := k/division
			t := (c-start)/cycles_per_ms
			x := x_of(t, SIGNAL_PLOT_INSET, plot_width)
			if plot.preset == .Square {
				before := gallery_signal_sample(.Square, c-0.0001)
				after := gallery_signal_sample(.Square, c+0.0001)
				emit(&points, &point_count, x, gallery_signal_y(before, plot.gain, height))
				emit(&points, &point_count, x, gallery_signal_y(after, plot.gain, height))
			} else {
				emit(&points, &point_count, x, gallery_signal_y(gallery_signal_sample(.Triangle, c), plot.gain, height))
			}
			k += 1
		}
		last := gallery_signal_sample(plot.preset, end)
		emit(&points, &point_count, width-SIGNAL_PLOT_INSET, gallery_signal_y(last, plot.gain, height))
	}

	fill_count := SIGNAL_FILL_BIN_COUNT if plot.fill else 0
	step := plot_width/f32(SIGNAL_FILL_BIN_COUNT)
	for i in 0..<fill_count {
		x0 := SIGNAL_PLOT_INSET+f32(i)*step
		t := (f32(i)+0.5)/SIGNAL_FILL_BIN_COUNT*GALLERY_WINDOW_MS
		y := gallery_signal_y(gallery_signal_sample(plot.preset, gallery_signal_cycles(plot.frequency, plot.phase, t)), plot.gain, height)
		shading[i] = {alicorn.Rect{x0, min(y, baseline), step, max(abs(y-baseline), 0.01)}, plot.shade}
	}
	trace := alicorn.GPU_Surface_Stroke_Path{points=points[:point_count], thickness=plot.thickness, color=plot.trace}
	if alicorn.gpu_surface_update_geometry_with_rectangles_and_stroke_path(
		rt, plot.surface, shading[:fill_count], segments[:segment_count], nil, trace,
	) {
		width_changed := plot.width != app.signal_plot.width
		app.signal_plot = plot
		if width_changed { alicorn.invalidate_root(rt, "Place the playhead in the resized plot") }
	}
}

gallery_signal_trace_point_count :: proc(plot_width, pixel_scale: f32) -> int {
	return clamp(int(math.ceil(plot_width*pixel_scale/SIGNAL_TRACE_SPACING_PIXELS))+1,
		SIGNAL_MIN_TRACE_POINTS, SIGNAL_MAX_TRACE_POINTS)
}

gallery_signal_colors :: proc(app: ^App, rt: ^alicorn.Runtime) -> (trace, grid, fill: alicorn.Color) {
	if gallery_has_treatment_roles(app) {
		palette := gallery_treatment_palette(gallery_treatment(app))
		return ui.rgb(palette.extension[int(Gallery_Color.Trace)]),
			ui.rgb(palette.extension[int(Gallery_Color.Grid)]),
			ui.rgb(palette.extension[int(Gallery_Color.Trace_Fill)])
	}
	environment := alicorn.style_environment_snapshot(rt)
	environment.theme = gallery_active_theme(app)
	trace = alicorn.style_environment_color(rt, environment, .Accent)
	grid = alicorn.style_environment_color(rt, environment, .Border)
	fill = alicorn.style_environment_color(rt, environment, .Selection)
	return
}
