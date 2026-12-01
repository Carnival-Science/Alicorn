package main

// Overlays: a fit-content confirmation dialog with focus restoration, a
// context menu, delayed tooltips, and notices with an optional custom card.
// Overlays are described after the ordinary root by gallery_render_overlays.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

gallery_overlays_section :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	gallery_page_title(app, ctx, "Overlays", "Dialogs, menus, tooltips, and notices above the workspace.")
	wide := gallery_wide(app, ctx)
	if gallery_columns(ctx, "gallery-demo-columns", wide, spec.section_gap) {
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "overlays-modal", "Dialog") {
				gallery_heading(ctx, spec, "Dialog")
				gallery_caption(ctx, spec, fmt.tprintf("Selected take: %s", gallery_record_label(app, app.selected_record)), key="selection")
				if ui.row(ctx, key="actions", gap=8, align=.Center) {
					opener, clicked := alicorn.button_ex(
						ctx,
						"Open confirmation dialog",
						key="open-dialog",
						style=ui.layout_style(width=216, height=spec.button_height),
						variant=.Primary,
					)
					if clicked {
						app.dialog_opener = opener
						app.dialog_open = true
						alicorn.context_menu_close(ctx.runtime)
					}
				}
				status := gallery_command_status_text(app)
				if len(status) > 0 { gallery_caption(ctx, spec, status, key="status") }
			}
			if gallery_panel(app, ctx, "overlays-context", "Context menu") {
				gallery_heading(ctx, spec, "Context menu")
				if ui.row(ctx, key="actions", gap=8, align=.Center) {
					if ui.button(ctx, "Take actions", key="open-context-menu", width=150, height=spec.button_height) {
						if !alicorn.context_menu_open_for_focused(ctx.runtime) {
							gallery_command_status_set(app, "The menu could not anchor to a focused control.")
						}
					}
					if alicorn.context_menu_is_open(ctx.runtime) {
						gallery_value(ctx, spec, "Open", key="open")
					}
				}
			}
		}
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "overlays-notice", "Notices") {
				gallery_heading(ctx, spec, "Notices")
				if ui.row(ctx, key="actions", gap=8, align=.Center) {
					if ui.button(ctx, "Export finished", key="post-notice", width=150, height=spec.button_height) {
						app.pending_notice = true
					}
					if ui.button(ctx, "Dismiss", key="dismiss-notice", width=96, height=spec.button_height, variant=.Quiet) {
						app.pending_notice_dismiss = true
					}
				}
				_ = ui.checkbox(ctx, "Use the treatment's notice card", &app.custom_notices, key="notice-custom")
			}
			if gallery_panel(app, ctx, "overlays-tooltip", "Tooltip") {
				gallery_heading(ctx, spec, "Tooltip")
				if ui.row(ctx, key="actions", gap=8, align=.Center) {
					_ = ui.icon_button(ctx, "Normalize", .Settings, key="tooltip-target",
						style=ui.layout_style(width=spec.button_height, height=spec.button_height), variant=.Toolbar)
					_ = alicorn.tooltip(ctx, "Normalize the selected take to −1 dBFS", 350)
					gallery_caption(ctx, spec, "Hover or focus the tool button.", key="hint")
				}
			}
		}
	}
}

// gallery_notice_card replaces only the card contents. Placement, expiry,
// queueing, and the Status/Alert announcement remain the runtime's.
gallery_notice_card :: proc(state: rawptr, ctx: ^ui.UI, notice: alicorn.Notice_Presentation_View) -> alicorn.Notice_Presentation_Event {
	app := cast(^App)state
	spec := gallery_spec(app)
	result := alicorn.Notice_Presentation_Event{}
	if ui.row(ctx, key="gallery-notice", gap=10, align=.Center, width=300) {
		bar_width := f32(3)
		switch spec.indicator {
		case .Bar: bar_width = 3
		case .Underline: bar_width = 1.5
		case .Led: bar_width = 6
		}
		bar := alicorn.container_begin(ctx, .Container, key="bar", color=alicorn.style_color(ctx, .Accent),
			style=ui.layout_style(width=bar_width, height=34))
		if bar != 0 { alicorn.container_end(ctx) }
		if ui.column(ctx, key="text", grow=1, gap=2) {
			ui.text(ctx, gallery_label_text(spec, notice.title), key="title", size=spec.label_size+1, font=spec.label_font,
				decorative=true, text_style=alicorn.Text_Style{font_weight=spec.heading_weight, overflow=.Ellipsis})
			ui.text(ctx, notice.message, key="message", size=spec.caption_size+1, decorative=true,
				color=alicorn.style_color(ctx, .Muted_Text), text_style=alicorn.Text_Style{overflow=.Wrap})
		}
		if ui.icon_button(ctx, "Dismiss notice", .Close, key="dismiss",
			style=ui.layout_style(width=28, height=28), variant=.Quiet) {
			result.kind = .Dismiss
		}
	}
	return result
}

gallery_restore_dialog_focus :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	if app == nil || app.dialog_opener == 0 { return }
	if alicorn.focus(rt, app.dialog_opener) {
		app.dialog_focus_restore_attempts = 0
		return
	}
	// The description that consumed Escape still contains the modal subtree.
	// Retry once after the invalidated root has been described without it.
	if app.dialog_focus_restore_attempts == 0 {
		app.dialog_focus_restore_attempts = 1
		_ = alicorn.interaction_after_frame_register(rt, state, gallery_restore_dialog_focus)
	}
}

gallery_close_dialog :: proc(app: ^App, ctx: ^ui.UI, message: string) {
	app.dialog_open = false
	app.dialog_focus_restore_attempts = 0
	gallery_command_status_set(app, message)
	_ = ui.after_frame(ctx, rawptr(app), gallery_restore_dialog_focus)
	alicorn.invalidate_root(ctx.runtime, "gallery dialog dismissed")
}

gallery_delete_selected_record :: proc(app: ^App, ctx: ^ui.UI) {
	if app == nil || ctx == nil { return }
	if app.record_count <= 0 {
		gallery_close_dialog(app, ctx, "There are no recordings left to delete.")
		return
	}
	deleted_position := -1
	for record_id, position in app.record_ids[:app.record_count] {
		if record_id == app.selected_record {
			deleted_position = position
			break
		}
	}
	if deleted_position < 0 { deleted_position = app.record_count-1 }
	deleted_record := app.record_ids[deleted_position]
	for position in deleted_position..<app.record_count-1 {
		app.record_ids[position] = app.record_ids[position+1]
	}
	app.record_count -= 1
	if app.record_count > 0 {
		app.selected_record = app.record_ids[min(deleted_position, app.record_count-1)]
	} else {
		app.selected_record = 0
	}
	app.renamed_record = false
	gallery_close_dialog(app, ctx, fmt.tprintf("Deleted %s.", gallery_record_label(nil, deleted_record)))
}

gallery_context_menu_overlay :: proc(app: ^App, ctx: ^ui.UI) {
	if !alicorn.context_menu_is_open(ctx.runtime) { return }
	if !alicorn.context_menu_begin(ctx, "gallery-context-menu", width=232) { return }
	theme_id := gallery_active_theme(app)
	theme_scope := alicorn.Style_Environment_Scope{}
	if theme_id != 0 {
		theme_scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=theme_id})
	}
	alicorn.context_menu_item(ctx, GALLERY_ACTION_RENAME, "Rename take")
	alicorn.context_menu_item(ctx, GALLERY_ACTION_DUPLICATE, "Duplicate take")
	alicorn.context_menu_separator(ctx)
	alicorn.context_menu_item(ctx, GALLERY_ACTION_DELETE, "Delete take", enabled=false)
	if theme_scope.active { alicorn.style_environment_pop(ctx, theme_scope) }
	action := alicorn.context_menu_end(ctx)
	if action != 0 {
		gallery_apply_command(app, action)
		alicorn.invalidate_root(ctx.runtime, "gallery context command adopted")
	}
}

gallery_dialog_overlay :: proc(app: ^App, ctx: ^ui.UI) {
	overlay := alicorn.modal_overlay_begin(
		ctx,
		"gallery-modal",
		style=ui.layout_style(.Column, align=.Center, justify=.Center),
		backdrop_color=alicorn.Color{0.01, 0.02, 0.04, 0.74},
	)
	if overlay == 0 { return }
	theme_id := gallery_active_theme(app)
	theme_scope := alicorn.Style_Environment_Scope{}
	if theme_id != 0 {
		theme_scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=theme_id})
	}
	_ = alicorn.interaction_scope_register(ctx.runtime, overlay, rawptr(app), alicorn.Interaction_Scope_Options{
		keys={.Escape},
		modal=true,
	})
	for {
		event, found := alicorn.interaction_event_next(ctx.runtime, overlay)
		if !found { break }
		if event.kind == .Key && event.key == .Escape {
			gallery_close_dialog(app, ctx, "Cancelled with Escape; focus returned to the opener.")
		}
	}
	// The dialog is fit-content on both axes: as wide as its content up to 420
	// units (and never wider than the window), and as tall as the wrapped
	// message and action row at any text scale.
	spec := gallery_spec(app)
	if gallery_panel(app, ctx, "gallery-dialog", "Confirmation dialog", width=alicorn.LAYOUT_SIZE_FIT_CONTENT,
		max_width=420, gap=14, padding=spec.panel_padding+6) {
		_ = alicorn.semantic_description(
			ctx,
			.Dialog,
			"Delete recording",
			"A modal confirmation with destructive and cancel actions.",
		)
		ui.text(ctx, fmt.tprintf("Delete %s?", gallery_record_label(app, app.selected_record)), key="title",
			size=spec.heading_size+3, text_style=alicorn.Text_Style{font_weight=spec.heading_weight, overflow=.Wrap})
		ui.text(ctx, "The take is removed from this session's recordings. Other takes keep their names and order.",
			key="body", size=spec.body_size, color=alicorn.style_color(ctx, .Muted_Text),
			text_style=alicorn.Text_Style{overflow=.Wrap})
		if ui.row(ctx, key="actions", gap=8, align=.Center) {
			_ = gallery_space(ctx, height=1, grow=1)
			if ui.button(ctx, "Cancel", key="dialog-cancel", width=104, height=spec.button_height, variant=.Quiet) {
				gallery_close_dialog(app, ctx, "Cancelled; focus returned to the opener.")
			}
			if ui.button(ctx, "Delete", key="dialog-delete", width=104, height=spec.button_height, variant=.Danger) {
				gallery_delete_selected_record(app, ctx)
			}
		}
	}
	if theme_scope.active { alicorn.style_environment_pop(ctx, theme_scope) }
	alicorn.modal_overlay_end(ctx)
}

gallery_render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if app == nil || ctx == nil { return }
	if app.kit_dialog_state.open {
		gallery_alikit_dialog_overlay(app, ctx)
		return
	}
	if app.dialog_open {
		gallery_dialog_overlay(app, ctx)
		return
	}
	gallery_context_menu_overlay(app, ctx)
}
