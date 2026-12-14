package main

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

MARK_PRIORITY :: alicorn.Action_ID(1)
CONFIRM_REMOVAL :: alicorn.Action_ID(2)

open_piece_menu :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	owner := app.options_nodes[app.menu_piece]
	if info, ok := alicorn.node_info(rt, owner); ok {
		_ = alicorn.context_menu_open(rt, info.bounds, owner, width=260, item_height=46)
	}
}

render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if alicorn.context_menu_begin(ctx, "piece-menu", width=260, item_height=control_height(ctx, 46)) {
		alicorn.context_menu_item(ctx, MARK_PRIORITY, "Mark as priority")
		alicorn.context_menu_item(ctx, CONFIRM_REMOVAL, "Remove piece…")
		switch alicorn.context_menu_end(ctx) {
		case MARK_PRIORITY:
			app.priority = app.menu_piece
			ui.invalidate(ctx)
		case CONFIRM_REMOVAL:
			app.remove_piece = app.menu_piece
			app.restore_node = app.options_nodes[app.remove_piece]
		}
	}

	if app.remove_piece == .None { return }
	overlay := alicorn.modal_overlay_begin(ctx, "remove-dialog",
		style=ui.layout_style(.Column, align=.Center, justify=.Center, padding=14))
	if overlay == 0 { return }
	defer alicorn.modal_overlay_end(ctx)
	appearance := appearance_push(app, ctx)
	defer alicorn.style_environment_pop(ctx, appearance)

	_ = alicorn.interaction_scope_register(ctx.runtime, overlay, app, {keys={.Escape}, modal=true})
	if event, found := alicorn.interaction_event_next(ctx.runtime, overlay); found && event.key == .Escape {
		close_dialog(app, ctx)
		return
	}

	if ui.panel(ctx, width=min(400, ui.viewport_bounds(ctx).w-28), padding=18, gap=14, radius=12,
		fill=alicorn.style_color(ctx, .Surface)) {
		_ = alicorn.semantic_description(ctx, .Dialog, "Remove piece")
		ui.text(ctx, fmt.tprintf("Remove %s from the queue?", piece_names[app.remove_piece]),
			size=20, text_style={font_weight=alicorn.FONT_WEIGHT_SEMIBOLD, overflow=.Wrap})

		if ui.row(ctx, gap=8) {
			cancel, clicked := alicorn.button_ex(ctx, "Cancel", key="cancel",
				style=ui.layout_style(grow=1, height=control_height(ctx, 46)))
			if app.cancel_node == 0 {
				app.cancel_node = cancel
				_ = ui.after_frame(ctx, app, focus_cancel)
			}
			if clicked {
				close_dialog(app, ctx)
				return
			}
			if ui.button(ctx, "Remove", variant=.Danger, grow=1, height=control_height(ctx, 46)) {
				remove_from_queue(app)
				close_dialog(app, ctx)
			}
		}
	}
}

remove_from_queue :: proc(app: ^App) {
	for index in 0..<app.queue_count {
		if app.queue[index].id != app.remove_piece { continue }
		app.restore_node = app.potter_node
		if index+1 < app.queue_count {
			app.restore_node = app.options_nodes[app.queue[index+1].id]
		} else if index > 0 {
			app.restore_node = app.options_nodes[app.queue[index-1].id]
		}
		app.removed = app.queue[index]
		app.removed_index = index
		copy(app.queue[index:], app.queue[index+1:app.queue_count])
		app.queue_count -= 1
		app.queue[app.queue_count] = {}
		break
	}
	if app.priority == app.remove_piece { app.priority = .None }
}

close_dialog :: proc(app: ^App, ctx: ^ui.UI) {
	app.remove_piece = .None
	app.cancel_node = 0
	app.restore_retry = true
	_ = ui.after_frame(ctx, app, restore_dialog_focus)
	ui.invalidate(ctx)
}

focus_cancel :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	_ = alicorn.focus(rt, app.cancel_node)
}

restore_dialog_focus :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	if alicorn.focus(rt, app.restore_node) { return }
	// Escape can be consumed in a description whose modal is still active.
	if app.restore_retry {
		app.restore_retry = false
		_ = alicorn.interaction_after_frame_register(rt, app, restore_dialog_focus)
	}
}
