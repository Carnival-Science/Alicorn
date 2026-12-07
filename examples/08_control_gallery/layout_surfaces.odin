package main

// Surfaces: a two-axis pad, theme-resolved shapes and gradients, retained
// geometry with surface-local labels, and split/Grid layout.

import "core:fmt"
import "core:math"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

GALLERY_SPECTRUM_HEIGHT :: f32(120)

gallery_split_demo :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	split := alicorn.split_begin(
		ctx,
		"gallery-split",
		.Horizontal,
		150,
		min_first=110,
		min_second=180,
		style=ui.layout_style(.Row, height=152, clip=true),
		label="Draggable split panes",
	)
	if split.id == 0 { return }
	if alicorn.split_first_begin(ctx, split) != 0 {
		if ui.column(ctx, padding=10, gap=6) {
			stages := [4]string{"Oscillator", "Filter", "Drive", "Delay"}
			for stage, index in stages {
				color := alicorn.style_color(ctx, .Text if index == 1 else .Muted_Text)
				ui.text(ctx, gallery_label_text(spec, stage), key=ui.key_u64(u64(index+1)), size=spec.label_size+1,
					font=spec.label_font, color=color, decorative=true)
			}
		}
		alicorn.split_first_end(ctx, split)
	}
	// Leave appearance on the semantic defaults so this divider demonstrates
	// Ember, Paper, and Hardware theme resolution in the Gallery.
	_ = alicorn.split_divider(ctx, split, 1, 10)
	if alicorn.split_second_begin(ctx, split) != 0 {
		if ui.column(ctx, padding=10, gap=8) {
			gallery_label(ctx, spec, "Filter", key="title")
			gallery_grid_demo(app, ctx)
		}
		alicorn.split_second_end(ctx, split)
	}
	alicorn.split_end(ctx, split)
}

gallery_grid_demo :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	columns := [2]alicorn.Grid_Track{alicorn.grid_fixed(84), alicorn.grid_fraction(1)}
	rows := [3]alicorn.Grid_Track{alicorn.grid_fixed(20), alicorn.grid_fixed(20), alicorn.grid_fixed(20)}
	if alicorn.grid_begin(ctx, "gallery-details-grid", columns[:], rows[:],
		style=ui.layout_style(.Column, width=-1, height=72),
		gap_x=8, gap_y=6, label="Filter parameters") == 0 { return }
	labels := [3]string{"Type", "Cutoff", "Resonance"}
	values := [3]string{"Low-pass", fmt.tprintf("%.0f Hz", gallery_pad_cutoff(app)), fmt.tprintf("%.0f%%", (1-app.pad_y)*100)}
	for row in 0..<3 {
		label := ui.text(ctx, labels[row], key=ui.key_u64(u64(row*2+1)), size=spec.caption_size+1,
			color=alicorn.style_color(ctx, .Muted_Text))
		_ = alicorn.grid_cell(ctx, label, row, 0)
		value := ui.text(ctx, values[row], key=ui.key_u64(u64(row*2+2)), size=spec.caption_size+1, font=spec.numeric_font)
		_ = alicorn.grid_cell(ctx, value, row, 1)
	}
	alicorn.grid_end(ctx)
}

gallery_pad_cutoff :: proc(app: ^App) -> f32 {
	// Exponential mapping from 80 Hz to 12 kHz.
	return 80*math.pow(f32(150), app.pad_x)
}

gallery_shapes :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if ui.row(ctx, key="shapes", gap=18, align=.Center) {
		ring := alicorn.surface_begin(ctx, gallery_role(app, .Ring), key="gallery-circle",
			style=ui.layout_style(width=48, height=48), shape=alicorn.surface_shape_circle(), label="Circle surface")
		if ring != 0 { alicorn.surface_end(ctx) }
		arc := alicorn.surface_begin(ctx, gallery_role(app, .Arc), key="gallery-arc",
			style=ui.layout_style(width=72, height=56),
			shape=alicorn.surface_shape_arc(KNOB_START_ANGLE, KNOB_SWEEP*app.gain, radius=0.42, center={0.5, 0.56}),
			fill=alicorn.Color{0, 0, 0, 0},
			stroke=alicorn.Paint_Stroke{color=gallery_color(app, ctx, .Arc), width=6 if spec.knob != .Hairline_Dot else 2},
			label="Arc surface")
		if arc != 0 { alicorn.surface_end(ctx) }
		cable := alicorn.surface_begin(ctx, gallery_role(app, .Trace), key="gallery-cable",
			style=ui.layout_style(width=-1, height=56, grow=1),
			shape=alicorn.surface_shape_cubic_bezier({{0.02, 0.85}, {0.30, 0.0}, {0.70, 1.0}, {0.98, 0.15}}),
			fill=alicorn.Color{0, 0, 0, 0},
			stroke=alicorn.Paint_Stroke{color=gallery_color(app, ctx, .Trace), width=spec.trace_thickness+1},
			label="Cubic Bezier surface")
		if cable != 0 { alicorn.surface_end(ctx) }
	}
	if ui.row(ctx, key="gradients", gap=10) {
		axes := [2]alicorn.Surface_Gradient_Axis{.Horizontal, .Vertical}
		names := [2]string{"Horizontal", "Vertical"}
		for axis, index in axes {
			swatch := alicorn.surface_begin(ctx, gallery_role(app, .Gradient_Start), key=ui.key_u64(u64(index+1)),
				style=ui.layout_style(.Row, width=-1, grow=1, height=52, padding=10, align=.End),
				shape=gallery_panel_shape(spec.control_radius),
				gradient=alicorn.surface_gradient_to(gallery_role(app, .Gradient_End), axis),
				label=fmt.tprintf("%s two-stop gradient", names[index]))
			if swatch != 0 {
				ui.text(ctx, gallery_label_text(spec, names[index]), key="label", size=spec.caption_size,
					font=spec.label_font, color=alicorn.style_color(ctx, .Text), decorative=true)
				alicorn.surface_end(ctx)
			}
		}
	}
}

// gallery_spectrum: retained geometry bars (published after layout) and
// positioned frequency labels share one owner-local coordinate space.
gallery_spectrum :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if gallery_well(app, ctx, "gallery-spectrum", "Spectrum", height=GALLERY_SPECTRUM_HEIGHT) {
		surface_id := alicorn.gpu_geometry_surface(ctx, "gallery-retained-geometry",
			ui.layout_style(width=-1, height=GALLERY_SPECTRUM_HEIGHT), 1)
		if surface_id != app.geometry_surface {
			app.geometry_surface = surface_id
			app.geometry_ready = false
		}
		if surface_id != 0 {
			if surface, ok := alicorn.gpu_surface_context(ctx.runtime, surface_id); ok {
				if surface.logical_bounds.w != app.geometry_width || surface.logical_bounds.h != app.geometry_height {
					app.geometry_ready = false
				}
			}
		}
		marks := [5]string{"80", "300", "1k", "4k", "12k"}
		width := app.geometry_width
		if width > 0 {
			for mark, index in marks {
				x := f32(index)/4*width
				horizontal := alicorn.Positioned_Horizontal.Center
				if index == 0 { horizontal = .Start; x += 8 }
				if index == 4 { horizontal = .End; x -= 8 }
				_ = ui.positioned_text(ctx, mark, x, 8, key=ui.key_u64(u64(index+1)), size=spec.caption_size,
					font=spec.numeric_font, color=alicorn.style_color(ctx, .Muted_Text), horizontal=horizontal)
			}
		}
	}
}

gallery_layout :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	gallery_page_title(app, ctx, "Surfaces", "A filter drawn with shapes, gradients, and retained geometry.")
	wide := gallery_wide(app, ctx)
	if gallery_columns(ctx, "gallery-demo-columns", wide, spec.section_gap) {
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "layout-pad", "Filter") {
				if ui.row(ctx, key="title", align=.Center) {
					gallery_heading(ctx, spec, "Filter")
					_ = gallery_space(ctx, height=1, grow=1)
					gallery_value(ctx, spec, fmt.tprintf("%.0f Hz · Q %.0f%%", gallery_pad_cutoff(app), (1-app.pad_y)*100), key="readout")
				}
				pad_width := clamp(gallery_content_width(app, ctx)*(0.5 if wide else 1)-2*spec.panel_padding-8, 200, 520)
				gallery_xy_pad(app, ctx, pad_width, 220)
			}
			if gallery_panel(app, ctx, "layout-surfaces", "Shapes") {
				gallery_heading(ctx, spec, "Shapes")
				gallery_shapes(app, ctx)
			}
		}
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "layout-geometry", "Spectrum") {
				gallery_heading(ctx, spec, "Spectrum")
				gallery_spectrum(app, ctx)
			}
			if gallery_panel(app, ctx, "layout-split", "Chain") {
				gallery_heading(ctx, spec, "Chain")
				gallery_split_demo(app, ctx)
			}
		}
	}
}
