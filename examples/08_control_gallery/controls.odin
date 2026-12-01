package main

// Controls: one settings panel for the workbench. Each control adopts input
// into App; validation, formatting, and error presentation stay with the app.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

GALLERY_SAMPLE_RATES := [4]string{"44.1 kHz", "48 kHz", "96 kHz", "192 kHz"}

gallery_controls :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	gallery_page_title(app, ctx, "Controls", "Session settings. Every value is an ordinary field in App.")
	wide := gallery_wide(app, ctx)
	if gallery_columns(ctx, "gallery-demo-columns", wide, spec.section_gap) {
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "controls-profile", "Session") {
				gallery_heading(ctx, spec, "Session")
				_ = ui.text_field(ctx, "Display name", &app.name, key="gallery-name", width=-1,
					height=spec.button_height)
				if app.name_invalid {
					_ = alicorn.semantic_augment(
						ctx,
						description="Display name is required before the session can be saved.",
						states_add=alicorn.semantic_states_add({}, .Invalid),
					)
				}
				if app.name_invalid {
					ui.text(ctx, "A display name is required.", key="name-error", size=spec.caption_size,
						color=alicorn.style_color(ctx, .Danger))
				}
				gallery_label(ctx, spec, "Sample rate", key="rate-label", decorative=true, color_role=.Muted_Text)
				{
					if ui.row(ctx, key="controls-rate", gap=4 if spec.indicator != .Underline else 12, label="Sample rate") {
						for rate, index in GALLERY_SAMPLE_RATES {
							if ui.button(ctx, rate, key=ui.key_u64(u64(index+1)), height=spec.button_height, width=-1, grow=1,
								variant=.Toolbar, state=ui.Button_State{selected=app.sample_rate == index}) {
								app.sample_rate = index
							}
						}
					}
				}
				gallery_label(ctx, spec, "Density", key="density-label", decorative=true, color_role=.Muted_Text)
				{
					options := [4]alicorn.Select_Option{
						{key=1, label="Compact"},
						{key=2, label="Comfortable"},
						{key=3, label="Spacious"},
						{key=4, label="Custom theme only", disabled=true},
					}
					choice := alicorn.select_control(ctx, "controls-density", "Density", options[:], app.density_key,
						style=ui.layout_style(width=-1, height=spec.button_height))
					if choice.changed { app.density_key = choice.selected_key }
				}
				_ = ui.checkbox(ctx, "Monitor input while recording", &app.notifications, key="controls-monitor")
				_ = ui.checkbox(ctx, "Lock tempo to project", &app.notifications, key="controls-disabled-check", disabled=true)
				gallery_rule(ctx, key="actions-rule")
				if ui.row(ctx, key="actions", gap=8, align=.Center) {
					status := fmt.tprintf("Saved as %s", app.name.text) if !app.name_invalid else "Not saved"
					ui.text(ctx, status, key="status", size=spec.caption_size, color=alicorn.style_color(ctx, .Muted_Text),
						style=ui.layout_style(.Row, grow=1), text_style=alicorn.Text_Style{overflow=.Ellipsis})
					if ui.button(ctx, "Revert", key="controls-reset", width=96, height=spec.button_height, variant=.Quiet) {
						_ = ui.text_buffer_set(&app.name, "Alicorn")
						app.name_invalid = false
					}
					if ui.button(ctx, "Save", key="controls-validate", width=96, height=spec.button_height, variant=.Primary) {
						app.name_invalid = len(app.name.text) == 0
					}
				}
			}
		}
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "controls-values", "Levels") {
				gallery_heading(ctx, spec, "Levels")
				if ui.row(ctx, key="gain-row", gap=12, align=.End) {
					_ = ui.slider_f32(ctx, "Gain", &app.gain, 0, 1, step=0.05, key="controls-gain", width=-1, grow=1)
					_ = alicorn.semantic_range_value_text(ctx, fmt.tprintf("%.0f percent", app.gain*100))
					gallery_value(ctx, spec, fmt.tprintf("%.0f%%", app.gain*100), key="gain-value")
				}
				if ui.row(ctx, key="phase-row", gap=12, align=.End) {
					_ = ui.slider_f32(ctx, "Phase", &app.phase, 0, 360, step=5, key="controls-phase", width=-1, grow=1)
					_ = alicorn.semantic_range_value_text(ctx, fmt.tprintf("%.0f degrees", app.phase))
					gallery_value(ctx, spec, fmt.tprintf("%.0f°", app.phase), key="phase-value")
				}
			}
			gallery_buttons_panel(app, ctx)
		}
	}
}

gallery_buttons_panel :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if gallery_panel(app, ctx, "foundation-buttons", "Buttons") {
		gallery_heading(ctx, spec, "Buttons")
		if ui.row(ctx, key="variants", gap=8, align=.Center) {
			_ = ui.button(ctx, "Primary", key="variant-primary", width=-1, grow=1, height=spec.button_height, variant=.Primary)
			_ = ui.button(ctx, "Default", key="variant-default", width=-1, grow=1, height=spec.button_height)
			_ = ui.button(ctx, "Quiet", key="variant-quiet", width=-1, grow=1, height=spec.button_height, variant=.Quiet)
			_ = ui.button(ctx, "Delete", key="variant-danger", width=-1, grow=1, height=spec.button_height, variant=.Danger)
		}
		if ui.row(ctx, key="tools", gap=6, align=.Center) {
			if ui.icon_button(ctx, "Search", .Search, key="icon-search", selected=app.search_selected,
				style=ui.layout_style(width=spec.button_height, height=spec.button_height), variant=.Toolbar) {
				app.search_selected = !app.search_selected
			}
			_ = ui.icon_button(ctx, "Settings", .Settings, key="icon-settings",
				style=ui.layout_style(width=spec.button_height, height=spec.button_height), variant=.Toolbar)
			if ui.icon_button(ctx, "More actions", .More_Horizontal, key="icon-more",
				style=ui.layout_style(width=spec.button_height, height=spec.button_height), variant=.Toolbar) {
				app.icon_clicks += 1
			}
			_ = gallery_space(ctx, width=-1, height=1, grow=1)
			_ = ui.button(ctx, "Disabled", key="variant-disabled", width=104, height=spec.button_height,
				state=ui.Button_State{disabled=true})
		}
	}
}
