package main

// The appearance editor (experimental). It stages typed Runtime theme values
// and application-owned description values as one candidate, then adopts it
// after the frame. The live-replacement mechanics are in main.odin.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

gallery_style_source_name :: proc(source: Gallery_Style_Source) -> string {
	switch source {
	case .Runtime_Theme_Token: return "Runtime theme token"
	case .Button_Recipe: return "Button recipe"
	case .Control_Metric: return "Control metric"
	case .Application_Text_Style: return "Application Text_Style"
	case .Application_Layout_Style: return "Application Layout_Style"
	}
	return "unknown"
}

gallery_typed_style_preview :: proc(app: ^App, ctx: ^ui.UI) {
	if app.registered_theme == 0 { return }
	scope := alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=app.registered_theme})
	preview_region, reused := alicorn.region_begin(
		ctx,
		"gallery-typed-style-preview",
		app.typed_style_generation,
		style=ui.layout_style(.Column, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=8),
	)
	if preview_region != 0 && !reused {
		if ui.panel(ctx, key="gallery-typed-style-sample", padding=app.typed_style_active.padding,
			gap=8, fill=alicorn.style_color(ctx, .Surface), radius=8,
			stroke=ui.border(1, alicorn.style_color(ctx, .Border)), label="Typed style preview") {
			ui.text(ctx, "Application-owned typography and layout", size=app.typed_style_active.font_size,
				color=alicorn.style_color(ctx, .Muted_Text))
			_ = ui.button(
				ctx,
				"Render mixdown",
				key="typed-style-preview-button",
				variant=.Primary,
				text_style=alicorn.Text_Style{font_size=app.typed_style_active.font_size, overflow=.Ellipsis},
			)
			ui.text(ctx, fmt.tprintf("Button metric %.0f px · panel padding %.0f px", app.typed_style_active.button_height, app.typed_style_active.padding),
				size=11, color=alicorn.style_color(ctx, .Muted_Text))
		}
	}
	alicorn.region_end(ctx, preview_region, reused, 0)
	if scope.active { alicorn.style_environment_pop(ctx, scope) }
}

gallery_typed_style_editor :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if gallery_panel(app, ctx, "themes-typed-style", "Appearance editor") {
		if ui.row(ctx, key="title", align=.Center, gap=8) {
			gallery_heading(ctx, spec, "Appearance editor")
			_ = gallery_space(ctx, height=1, grow=1)
			gallery_value(ctx, spec, "Experimental", key="status")
		}
		if !app.active_output.ok {
			gallery_caption(ctx, spec, "Waiting for the first valid theme.json candidate.", key="waiting")
		} else {
			color_names := [4]string{"Ocean", "Coral", "Plum", "Moss"}
			color_values := [4]alicorn.Color{
				{0.30, 0.56, 0.82, 1},
				{0.82, 0.34, 0.25, 1},
				{0.58, 0.36, 0.78, 1},
				{0.25, 0.59, 0.43, 1},
			}
			items_per_row := 2 if gallery_content_width(app, ctx) < 460 else len(color_values)
			for start := 0; start < len(color_values); start += items_per_row {
				end := min(start+items_per_row, len(color_values))
				if ui.row(ctx, key=ui.key_u64(u64(0x2540+start)), gap=6, align=.Center) {
					for index in start..<end {
						color := color_values[index]
						if ui.button(ctx, color_names[index], key=ui.key_u64(u64(0x2520+index)), width=76, height=spec.button_height-2,
							state=alicorn.Button_State{selected=app.typed_style_draft.fill == color}, variant=.Toolbar) {
							app.typed_style_draft.fill = color
						}
						_ = ui.box(ctx, key=ui.key_u64(u64(0x2530+index)), width=18, height=18, fill=color,
							radius=4, stroke=ui.border(1, alicorn.style_color(ctx, .Border)))
					}
				}
			}
			_ = ui.slider_f32(ctx, "Primary Button radius", &app.typed_style_draft.radius, 0, 16,
				step=1, key="typed-style-radius", width=-1)
			_ = ui.slider_f32(ctx, "Button preferred height", &app.typed_style_draft.button_height, 32, 48,
				step=2, key="typed-style-button-height", width=-1)
			_ = ui.slider_f32(ctx, "Preview font size", &app.typed_style_draft.font_size, 10, 24,
				step=1, key="typed-style-font-size", width=-1)
			_ = ui.slider_f32(ctx, "Preview panel padding", &app.typed_style_draft.padding, 4, 24,
				step=2, key="typed-style-padding", width=-1)
			_ = ui.slider_f32(ctx, "Primary hover duration (ms)", &app.typed_style_draft.hover_duration_ms, 0, 500,
				step=30, key="typed-style-duration", width=-1)

			if ui.row(ctx, key="apply-row", gap=8, align=.Center) {
				if ui.button(ctx, "Apply candidate", key="typed-style-apply", width=140, height=spec.button_height,
					state=alicorn.Button_State{disabled=!app.active_output.ok}, variant=.Primary) {
					_ = gallery_typed_style_stage(app)
				}
				if ui.button(ctx, "Reset draft", key="typed-style-reset", width=100, height=spec.button_height, variant=.Quiet) {
					app.typed_style_draft = app.typed_style_active
				}
				_ = gallery_space(ctx, height=1, grow=1)
				_ = ui.checkbox(ctx, "Inspector", &app.show_inspector, key="typed-style-inspector")
			}

			gallery_typed_style_preview(app, ctx)

			if !app.show_inspector { return }
			// Diagnostics: a passive after-frame snapshot that refreshes on the
			// next application description, never on paint-only frames.
			inspection := app.typed_style_inspection
			ui.text(ctx, fmt.tprintf("Generation %d", app.typed_style_generation), key="generation", size=10,
				font=.Monospace, color=alicorn.style_color(ctx, .Muted_Text))
			if inspection.valid && inspection.target.family == .Button {
				resolved, resolved_ok := inspection.target.payload.(alicorn.Button_Resolved_Style)
				if resolved_ok {
					ui.text(ctx, fmt.tprintf("Resolved fill target: rgba(%.2f, %.2f, %.2f, %.2f) · source %s",
						resolved.surface.r, resolved.surface.g, resolved.surface.b, resolved.surface.a,
						gallery_style_source_name(app.typed_style_provenance.fill)), size=11)
					ui.text(ctx, fmt.tprintf("Resolved radius target: %.1f · source %s",
						resolved.shape.corner_radius, gallery_style_source_name(app.typed_style_provenance.radius)), size=11)
				}
				if inspection.presented.has_surface_fill {
					presented := inspection.presented.surface_fill
					ui.text(ctx, fmt.tprintf("Retained presentation sample: rgba(%.2f, %.2f, %.2f, %.2f) · cache %v",
						presented.r, presented.g, presented.b, presented.a, inspection.cache_state), size=11)
				}
				if inspection.transition.valid {
					transition := inspection.transition
					state := "settled"
					if transition.surface_active { state = "active" }
					ui.text(ctx, fmt.tprintf("Hover fill transition: %s · %d ms · response %v · easing %v",
						state, transition.surface_duration_ns/1_000_000, transition.surface_response,
						transition.surface_easing), size=11)
				}
			}
			ui.text(ctx, fmt.tprintf("Radius: %s · height: %s · hover: %s · font: %s · padding: %s",
				gallery_style_source_name(app.typed_style_provenance.radius),
				gallery_style_source_name(app.typed_style_provenance.button_height),
				gallery_style_source_name(app.typed_style_provenance.hover_duration),
				gallery_style_source_name(app.typed_style_provenance.font_size),
				gallery_style_source_name(app.typed_style_provenance.padding)), size=10,
				color=alicorn.style_color(ctx, .Muted_Text))
			ui.text(ctx, fmt.tprintf("Adoption %.2f ms · describe %d · reconcile %d · measure %d · shape %d · layout %d · paint %d · compose %d",
				app.typed_style_last_adoption_ms,
				app.typed_style_stage_counters.descriptions,
				app.typed_style_stage_counters.reconcile_nodes,
				app.typed_style_stage_counters.measure_requests,
				app.typed_style_stage_counters.text_shapes,
				app.typed_style_stage_counters.layout_nodes,
				app.typed_style_stage_counters.paint_nodes,
				app.typed_style_stage_counters.composition_nodes), size=10,
				color=alicorn.style_color(ctx, .Muted_Text))
		}
	}
}

gallery_accent_demo :: proc(app: ^App, ctx: ^ui.UI) {
	compact := gallery_content_width(app, ctx) < 420
	if compact {
		if ui.column(ctx, gap=8) {
			if ui.row(ctx, key="themes-accent-controls", gap=12, align=.Center) {
				gallery_accent_demo_controls(ctx)
			}
			ui.text(ctx, "This subtree overrides only the accent.",
				key="themes-accent-description",
				size=11, color=alicorn.style_color(ctx, .Muted_Text),
				text_style=alicorn.Text_Style{overflow=.Wrap})
		}
	} else if ui.row(ctx, gap=12, align=.Center) {
		gallery_accent_demo_controls(ctx)
		ui.text(ctx, "This subtree overrides only the accent.",
			key="themes-accent-description",
			size=11, color=alicorn.style_color(ctx, .Muted_Text),
			style=ui.layout_style(.Row, grow=1), text_style=alicorn.Text_Style{overflow=.Ellipsis})
	}
}

gallery_accent_demo_controls :: proc(ctx: ^ui.UI) {
	scope := alicorn.style_environment_push(ctx, alicorn.Style_Environment{
		accent=alicorn.style_accent(ui.rgb(0xE07A3F)),
	})
	_ = ui.button(ctx, "Scoped accent", key="accent-demo-button", width=140, variant=.Primary)
	_ = ui.box(ctx, key="accent-demo-swatch", width=30, height=18,
		fill=alicorn.style_color(ctx, .Accent), radius=4)
	if scope.active { alicorn.style_environment_pop(ctx, scope) }
}

