package main

// Live AliKit dogfood. These are the packages themselves, built against the
// pinned AliKit source collection; the gallery owns only the example values.

import "core:fmt"
import "core:strings"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import kit_dialog "alicorn:kit/dialog"
import kit_notices "alicorn:kit/notices"
import kit_progress "alicorn:kit/progress"
import kit_radio "alicorn:kit/radio_group"
import kit_segmented "alicorn:kit/segmented"

GALLERY_KIT_VIEWS := [3]kit_segmented.Item{
	{value=1, label="Waveform"},
	{value=2, label="Spectrum"},
	{value=3, label="Timeline"},
}

GALLERY_KIT_QUALITY := [3]kit_radio.Option{
	{value=1, label="Fast", description="Low-latency preview"},
	{value=2, label="Balanced", description="Everyday rendering"},
	{value=3, label="Studio", description="Highest quality"},
}

gallery_alikit_components :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	gallery_page_title(app, ctx, "Components",
		"AliKit packages composed from the same public primitives, pinned at 9ae0359.")
	wide := gallery_wide(app, ctx)
	if gallery_columns(ctx, "alikit-demo-columns", wide, spec.section_gap) {
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			gallery_alikit_selection_card(app, ctx)
			gallery_alikit_notice_card(app, ctx)
		}
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			gallery_alikit_progress_card(app, ctx)
			gallery_alikit_dialog_card(app, ctx)
		}
	}
}

gallery_alikit_selection_card :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if gallery_panel(app, ctx, "alikit-selection-card", "AliKit selection components") {
		gallery_heading(ctx, spec, "Workspace")

		if ui.column(ctx, key=ui.key_string("alikit-segmented-scope"), width=-1,
			height=alicorn.LAYOUT_SIZE_FIT_CONTENT) {
			width := clamp(gallery_content_width(app, ctx)*(0.5 if gallery_wide(app, ctx) else 1)-2*spec.panel_padding-4, f32(150), f32(440))
			if event := kit_segmented.control(
				ctx,
				&app.kit_segmented_state,
				GALLERY_KIT_VIEWS[:],
				app.kit_segmented_value,
				kit_segmented.Options{
					accessible_label="Signal workspace view",
					width=width,
					height=40,
					corner_radius=app.kit_component_radius,
				},
				key=ui.key_string("alikit-workspace-view"),
				instance_id=8301,
			); event.kind == .Selection_Proposed {
				app.kit_segmented_value = event.value
			}
		}

		view_label := "Waveform"
		view_detail := "Inspect the signal shape and place a playhead."
		switch app.kit_segmented_value {
		case 2:
			view_label = "Spectrum"
			view_detail = "Compare the frequency balance before export."
		case 3:
			view_label = "Timeline"
			view_detail = "Review clips and transitions in sequence."
		case:
		}
		if ui.row(ctx, key=ui.key_string("alikit-view-preview"), gap=10,
			align=.Center, justify=.Space_Between) {
			if ui.column(ctx, grow=1, gap=2) {
				ui.text(ctx, view_label, size=14,
					text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
				ui.text(ctx, view_detail, size=11, color=alicorn.style_color(ctx, .Muted_Text),
					text_style=alicorn.Text_Style{overflow=.Wrap})
			}
			ui.icon(ctx, .Chevron_Right, size=18, color_role=.Accent)
		}

		gallery_label(ctx, spec, "Render quality", key="quality-label", color_role=.Muted_Text)
		if ui.column(ctx, key=ui.key_string("alikit-radio-scope"), width=-1,
			height=alicorn.LAYOUT_SIZE_FIT_CONTENT) {
			orientation := kit_radio.Orientation.Vertical
			item_min_width := f32(0)
			if gallery_content_width(app, ctx) >= 680 {
				orientation = .Horizontal
				item_min_width = 90
			}
			if event := kit_radio.radio_group(
				ctx,
				&app.kit_radio_state,
				GALLERY_KIT_QUALITY[:],
				app.kit_radio_value,
				kit_radio.Options{
					accessible_label="Render quality",
					orientation=orientation,
					item_height=36,
					item_min_width=item_min_width,
					item_gap=4,
					item_padding=6,
				},
				key=ui.key_string("alikit-render-quality"),
				instance_id=8302,
				style=kit_radio.Style{corner_radius=app.kit_component_radius, focus_width=2},
			); event.kind == .Selection_Proposed {
				app.kit_radio_value = event.value
			}
		}
		_ = ui.slider_f32(ctx, "Component corner radius", &app.kit_component_radius,
			4, 16, step=1, key=ui.key_string("alikit-radius"), height=34)
	}
}

gallery_alikit_ring :: proc(app: ^App, ctx: ^ui.UI) {
	value := f64(app.kit_progress_value)
	part, visible := kit_progress.begin(
		ctx,
		&app.kit_progress_ring,
		value,
		0,
		100,
		kit_progress.Options{
			accessible_label="Mixdown completion ring",
			width=76,
			hide_label=true,
			hide_value=true,
		},
		key=ui.key_string("alikit-ring-progress"),
		instance_id=8402,
	)
	if !visible { return }

	columns := [1]alicorn.Grid_Track{alicorn.grid_fraction(1)}
	if alicorn.grid_begin(ctx, "alikit-ring-stack", columns[:], columns[:],
		style=ui.layout_style(.Column, width=76, height=76), label="Progress ring") != 0 {
		track := alicorn.surface_begin(
			ctx,
			alicorn.surface_core_color_role(.Subtle_Surface),
			key=ui.key_string("alikit-ring-track"),
			style=ui.layout_style(width=64, height=64),
			shape=alicorn.surface_shape_circle(),
			stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Border), width=1},
			label="Progress ring track",
		)
		if track != 0 {
			_ = alicorn.visual_part_attach(ctx, track, part.root, alicorn.visual_part_core(.Surface))
			alicorn.surface_end(ctx)
			_ = alicorn.grid_cell(ctx, track, 0, 0)
		}
		fraction := kit_progress.fraction(value, 0, 100)
		if fraction > 0 {
			indicator := alicorn.surface_begin(
				ctx,
				alicorn.surface_core_color_role(.Accent),
				key=ui.key_string("alikit-ring-indicator"),
				style=ui.layout_style(width=64, height=64),
				shape=kit_progress.ring_shape(fraction),
				fill=alicorn.Color{0, 0, 0, 0},
				stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Accent), width=5},
				label="Progress ring indicator",
			)
			if indicator != 0 {
				_ = alicorn.visual_part_attach(ctx, indicator, part.root, alicorn.visual_part_core(.Indicator))
				alicorn.surface_end(ctx)
				_ = alicorn.grid_cell(ctx, indicator, 0, 0)
			}
		}
		percentage := fmt.tprintf("%.0f%%", value)
		label := ui.text(ctx, percentage,
			style=ui.layout_style(.Column, width=76, height=76, align=.Center, justify=.Center),
			size=12, decorative=true,
			text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
		_ = alicorn.grid_cell(ctx, label, 0, 0)
		alicorn.grid_end(ctx)
	}
	kit_progress.end(ctx, &part)
}

gallery_alikit_linear_progress :: proc(app: ^App, ctx: ^ui.UI) {
	kit_progress.progress(
		ctx,
		&app.kit_progress_bar,
		f64(app.kit_progress_value),
		0,
		100,
		kit_progress.Options{
			accessible_label="Mixdown render progress",
			width=clamp(gallery_content_width(app, ctx)*0.5-150, f32(160), f32(360)),
			track_height=11,
			corner_radius=6,
		},
		key=ui.key_string("alikit-mixdown-progress"),
		instance_id=8401,
	)
	_ = ui.slider_f32(ctx, "Render progress", &app.kit_progress_value, 0, 100,
		step=1, key=ui.key_string("alikit-progress-slider"), height=34)
}

gallery_alikit_progress_card :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if gallery_panel(app, ctx, "alikit-progress-card", "AliKit progress component") {
		gallery_heading(ctx, spec, "Render")
		if gallery_content_width(app, ctx) >= 640 {
			if ui.row(ctx, gap=14, align=.Center) {
				if ui.column(ctx, grow=1, gap=10) {
					gallery_alikit_linear_progress(app, ctx)
				}
				gallery_alikit_ring(app, ctx)
			}
		} else {
			if ui.column(ctx, gap=10, align=.Start) {
				gallery_alikit_linear_progress(app, ctx)
				gallery_alikit_ring(app, ctx)
			}
		}
	}
}

gallery_alikit_notice_card :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if gallery_panel(app, ctx, "alikit-notice-card", "AliKit notice component") {
		gallery_heading(ctx, spec, "Status")
		if app.kit_notice_visible {
			event := kit_notices.card(
				ctx,
				&app.kit_notice_state,
				kit_notices.Item{
					key=8403,
					title="Mixdown ready",
					message="The preview is rendered and ready to review.",
					severity=.Success,
				},
				kit_notices.Options{width=clamp(gallery_content_width(app, ctx)*(0.5 if gallery_wide(app, ctx) else 1)-2*spec.panel_padding-4, f32(240), f32(420))},
			)
			if event.kind == .Dismissed { app.kit_notice_visible = false }
		} else {
			gallery_caption(ctx, spec, "Dismissed.", key="dismissed")
			if ui.button(ctx, "Restore preview notice", key=ui.key_string("alikit-notice-restore"),
				width=178, height=32, variant=.Quiet) {
				app.kit_notice_state = {}
				app.kit_notice_visible = true
			}
		}
	}
}

gallery_alikit_dialog_card :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if gallery_panel(app, ctx, "alikit-dialog-card", "AliKit dialog component") {
		gallery_heading(ctx, spec, "Export")
		if owner, activated := alicorn.button_ex(ctx, "Review export settings",
		key="alikit-dialog-open",
			style=ui.layout_style(width=204, height=spec.button_height), variant=.Primary); activated {
			_ = kit_dialog.open_from_node(&app.kit_dialog_state, ctx.runtime, owner)
		}
		status := gallery_command_status_text(app)
		if strings.has_prefix(status, "AliKit") {
			ui.text(ctx, status, size=11, color=alicorn.style_color(ctx, .Muted_Text))
		}
	}
}

gallery_alikit_dialog_overlay :: proc(app: ^App, ctx: ^ui.UI) {
	visible, event := kit_dialog.begin(
		ctx,
		&app.kit_dialog_state,
		"Export mixdown",
		kit_dialog.Options{
			description="Choose whether to save the current mixdown preset.",
			escape=.Cancel,
			backdrop=.Dismiss,
			focus=.Configured,
			focus_key=ui.key_string("alikit-dialog-cancel"),
			focus_kind=.Button,
			width=440,
			max_height=420,
			padding=22,
			gap=12,
			action_gap=10,
		},
		key=ui.key_string("alikit-export-dialog"),
		instance_id=8404,
	)
	if !visible {
		if event.kind == .Dismissed {
			gallery_command_status_set(app, "AliKit dialog cancelled; focus returned to the opener.")
		}
		return
	}
	// A style environment needs a described container boundary, and a modal
	// overlay may only open at the root, so the gallery theme is pushed inside
	// the open dialog (as the other gallery overlays do), not around it.
	scope := alicorn.Style_Environment_Scope{}
	if theme_id := gallery_active_theme(app); theme_id != 0 {
		scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=theme_id})
	}
	kit_dialog.title(ctx, "Export mixdown")
	kit_dialog.description(ctx, "Keep these settings as a reusable preset for your next session.")
	if kit_dialog.content_begin(ctx, ui.key_string("alikit-export-content")) {
		if ui.panel(ctx, key=ui.key_string("alikit-export-summary"), width=-1,
			padding=14, gap=6, fill=alicorn.style_color(ctx, .Subtle_Surface), radius=10,
			backdrop_effect=alicorn.backdrop_blur(7),
			stroke=ui.border(1, alicorn.style_color(ctx, .Border)), label="Export summary") {
			if ui.row(ctx, gap=10, align=.Center) {
				ui.icon(ctx, .Check, size=18, color_role=.Success)
				if ui.column(ctx, grow=1, gap=2) {
					ui.text(ctx, "Northstar · stereo master", size=13,
						text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
					ui.text(ctx, fmt.tprintf("%.0f%% complete · Studio quality", app.kit_progress_value),
						size=11, color=alicorn.style_color(ctx, .Muted_Text))
				}
			}
		}
		kit_dialog.content_end(ctx)
	}
	if kit_dialog.action_row_begin(ctx, key=ui.key_string("alikit-export-actions")) {
		if kit_dialog.action(ctx, &app.kit_dialog_state, "Cancel", .Cancel,
			key=ui.key_string("alikit-dialog-cancel"), width=106, height=36) {
			gallery_command_status_set(app, "AliKit dialog cancelled; focus returned to the opener.")
			kit_dialog.dismiss(ctx, &app.kit_dialog_state, .Action)
		}
		if kit_dialog.action(ctx, &app.kit_dialog_state, "Save preset", .Primary,
			key=ui.key_string("alikit-dialog-save"), width=130, height=36) {
			gallery_command_status_set(app, "AliKit export preset saved for this session.")
			kit_dialog.dismiss(ctx, &app.kit_dialog_state, .Action)
		}
		kit_dialog.action_row_end(ctx)
	}
	if scope.active { alicorn.style_environment_pop(ctx, scope) }
	kit_dialog.end(ctx, &app.kit_dialog_state)
}
