package main

// Motion and themes: the same Signal controls rendered in Ember, Paper, and
// Hardware side by side (one App, three registered themes), retained motion
// with a scoped Reduce Motion override, a scoped accent, the active palette,
// the experimental appearance editor, and live theme.json reload.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"


gallery_color_role_row :: proc(app: ^App, ctx: ^ui.UI, captions: []Color_Role_Caption) {
	if len(captions) == 0 { return }
	spec := gallery_spec(app)
	available := gallery_content_width(app, ctx)*(0.5 if gallery_wide(app, ctx) else 1) - 2*spec.panel_padding
	items_per_row := len(captions)
	item_width := (available-f32(items_per_row-1)*8)/f32(items_per_row)
	if item_width < 44 {
		items_per_row = max(int((available+8)/52), 1)
		item_width = (available-f32(items_per_row-1)*8)/f32(items_per_row)
	}
	item_width = min(item_width, 76)
	for start := 0; start < len(captions); start += items_per_row {
		end := min(start+items_per_row, len(captions))
		if ui.row(ctx, key=ui.key_u64(u64(int(captions[start].role))+8000), gap=8, align=.Center) {
			for caption in captions[start:end] {
				if ui.column(ctx, key=ui.key_u64(u64(int(caption.role))+4000), width=item_width, gap=3, label=caption.label) {
					_ = ui.box(ctx, key=ui.key_u64(u64(int(caption.role))+5000), width=item_width, height=18,
						fill=alicorn.style_color(ctx, caption.role), radius=min(spec.control_radius, 4),
						stroke=ui.border(1, alicorn.style_color(ctx, .Border)))
					ui.text(ctx, caption.label, key=ui.key_u64(u64(int(caption.role))+6000), size=9,
						decorative=true, color=alicorn.style_color(ctx, .Muted_Text))
				}
			}
		}
	}
}

gallery_motion_demo :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	labels := [3]string{"Library", "Editor", "Mixer"}
	button_width := f32(96) if gallery_content_width(app, ctx) < 420 else 112
	if ui.row(ctx, key="motion-tabs", gap=8, align=.Center) {
		for label, index in labels {
			if ui.button(ctx, label, key=ui.key_u64(u64(index+1)), width=button_width, height=spec.button_height,
				variant=.Quiet, state=alicorn.Button_State{selected=app.motion_choice == index}) {
				app.motion_choice = index
			}
		}
	}
	if ui.row(ctx, key="motion-track", height=3, gap=0, label="gallery-motion-track") {
		indicator := alicorn.container_begin(ctx, .Container, label="decorative motion indicator",
			key="gallery-motion-indicator", style=ui.layout_style(.Row, width=button_width, height=3),
			color=alicorn.style_color(ctx, .Accent))
		if indicator != 0 {
			target_x := f64(app.motion_choice)*f64(button_width+8)
			_ = ui.motion(ctx, indicator, ui.Motion_Target{translation=ui.Motion_Vector2{target_x, 0}, has_translation=true})
			alicorn.container_end(ctx)
		}
	}
}

gallery_typography_demo :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if gallery_panel(app, ctx, "themes-typography", "Typography") {
		gallery_heading(ctx, spec, "Theme-bound display")
		ui.text(ctx, "A considered sound", key="gallery-typography-display",
			size=spec.title_size, font=spec.title_font,
			text_style=alicorn.Text_Style{font_weight=spec.title_weight, overflow=.Wrap})
		ui.text(ctx, "Every detail has room to breathe.", key="gallery-typography-caption",
			size=spec.body_size, font=spec.caption_font, color=alicorn.style_color(ctx, .Muted_Text),
			text_style=alicorn.Text_Style{slant=spec.caption_slant, overflow=.Wrap})
		gallery_caption(ctx, spec,
			"The Display role follows the active treatment. Labels and controls keep their own semantic roles.",
			key="gallery-typography-description")
	}
}

// gallery_treatment_card renders the same Signal controls under one
// treatment. The knobs, slider, and buttons are bound to the same App fields
// as the Workbench, so changing one card changes all three.
gallery_treatment_card :: proc(app: ^App, ctx: ^ui.UI, treatment: Treatment, width: f32) {
	theme_id := app.treatment_themes[treatment]
	if theme_id == 0 { return }
	previous_active, previous_treatment := app.preview_active, app.preview_treatment
	app.preview_active, app.preview_treatment = true, treatment
	defer { app.preview_active, app.preview_treatment = previous_active, previous_treatment }
	scope := alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=theme_id})
	defer if scope.active { alicorn.style_environment_pop(ctx, scope) }

	spec := gallery_spec(app)
	active := app.theme_choice == Theme_Choice(int(treatment))
	if ui.key_scope(ctx, u64(int(treatment)+1)) {
		// Side by side, each card is auto-height in a stretching fit-content Row,
		// so every card takes the tallest card's height and its backdrop grows
		// to fill it. Stacked, cards keep their natural height.
		side_by_side := width >= 0
		if ui.column(ctx, key="card", width=width, height=-1 if side_by_side else alicorn.LAYOUT_SIZE_FIT_CONTENT,
			grow=0 if side_by_side else 1, gap=10) {
			if alicorn.container_begin(ctx, .Container, key="backdrop", color=alicorn.style_color(ctx, .Window_Background),
				style=ui.layout_style(.Column, width=-1, height=-1, grow=1 if side_by_side else 0, padding=10)) != 0 {
				if gallery_panel(app, ctx, "signal-controls", "Signal controls") {
					gallery_heading(ctx, spec, "Signal controls")
					if ui.row(ctx, key="knobs", justify=.Space_Between, align=.Start) {
						base := 10+int(treatment)*3
						_ = gallery_knob(app, ctx, base, "gain", "Gain", &app.gain, 0, 1, 0.01, gallery_format_gain)
						_ = gallery_knob(app, ctx, base+1, "frequency", "Pitch", &app.frequency, 110, 1760, 10, gallery_format_hz)
						_ = gallery_knob(app, ctx, base+2, "phase", "Mix", &app.phase, 0, 360, 5, gallery_format_degrees)
					}
					_ = ui.slider_f32(ctx, "Gain", &app.gain, 0, 1, step=0.01, key="gain", width=-1)
					if ui.row(ctx, key="actions", gap=8) {
						if ui.button(ctx, "In use" if active else "Use", key="use", width=-1, grow=1, height=spec.button_height,
							variant=.Primary, state=alicorn.Button_State{selected=active}) {
							gallery_choose_theme(app, ctx, Theme_Choice(int(treatment)))
						}
						if ui.button(ctx, "Reset", key="reset", width=-1, grow=1, height=spec.button_height) {
							app.gain = GALLERY_DEFAULT_GAIN
							app.frequency = GALLERY_DEFAULT_FREQUENCY
							app.phase = GALLERY_DEFAULT_PHASE
						}
					}
				}
				alicorn.container_end(ctx)
			}
		}
	}
	_ = width
}

gallery_treatment_captions :: proc(app: ^App, ctx: ^ui.UI, treatment: Treatment, width: f32) {
	spec := gallery_spec(app)
	info := gallery_treatment_spec(treatment, app.materials)
	if ui.column(ctx, key=ui.key_u64(u64(50+int(treatment))), width=width, grow=1 if width < 0 else 0, gap=2) {
		ui.text(ctx, info.name, key="name", size=spec.body_size+2,
			text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
		ui.text(ctx, info.summary, key="summary", size=spec.caption_size+1, color=alicorn.style_color(ctx, .Muted_Text))
	}
}

gallery_motion_themes :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	gallery_page_title(app, ctx, "Motion & themes", "One application state, three treatments.")

	content := gallery_content_width(app, ctx)
	side_by_side := content >= 860
	if gallery_panel(app, ctx, "themes-choice", "Treatments") {
		card_width := f32(-1)
		if side_by_side { card_width = (content-2*spec.panel_padding-2*12)/3 }
		if side_by_side {
			if ui.row(ctx, key="cards", gap=12, align=.Stretch) {
				for treatment in Treatment { gallery_treatment_card(app, ctx, treatment, card_width) }
			}
			if ui.row(ctx, key="captions", gap=12) {
				for treatment in Treatment { gallery_treatment_captions(app, ctx, treatment, card_width) }
			}
		} else {
			for treatment in Treatment {
				gallery_treatment_card(app, ctx, treatment, -1)
				gallery_treatment_captions(app, ctx, treatment, -1)
			}
		}
	}

	wide := gallery_wide(app, ctx)
	if gallery_columns(ctx, "gallery-demo-columns", wide, spec.section_gap) {
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "themes-motion", "Motion") {
				gallery_heading(ctx, spec, "Motion")
				gallery_motion_demo(app, ctx)
				_ = ui.checkbox(ctx, "Reduce motion in this window", &app.reduce_motion, key="themes-reduce-motion")
			}
			gallery_typography_demo(app, ctx)
			if gallery_panel(app, ctx, "themes-accent", "Scoped accent") {
				gallery_heading(ctx, spec, "Scoped accent")
				gallery_accent_demo(app, ctx)
			}
			if gallery_panel(app, ctx, "themes-live", "theme.json") {
				gallery_heading(ctx, spec, "theme.json")
				if ui.row(ctx, key="actions", gap=8, align=.Center) {
					if ui.button(ctx, "Reload theme.json", key="theme-reload", width=160, height=spec.button_height,
						state=alicorn.Button_State{disabled=app.compiling}, variant=.Primary) {
						app.theme_choice_explicit = false
						gallery_start_compile(app)
					}
					if ui.button(ctx, "Use palette", key="theme-custom", width=120, height=spec.button_height,
						state=alicorn.Button_State{selected=app.theme_choice == .Custom, disabled=app.registered_theme == 0}) {
						gallery_choose_theme(app, ctx, .Custom)
					}
				}
				status := gallery_theme_status_text(app)
				if len(status) == 0 { status = "Loading theme.json." }
				gallery_caption(ctx, spec, status, key="status")
			}
		}
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "themes-palette", "Palette") {
				gallery_heading(ctx, spec, "Palette")
				gallery_color_role_row(app, ctx, GALLERY_COLOR_ROLES[0:6])
				gallery_color_role_row(app, ctx, GALLERY_COLOR_ROLES[6:12])
				gallery_color_role_row(app, ctx, GALLERY_COLOR_ROLES[12:18])
			}
			gallery_typed_style_editor(app, ctx)
		}
	}
}
