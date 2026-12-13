package main

import "core:fmt"
import rt "alicorn:runtime"
import ui "alicorn:ui"

FIT :: rt.LAYOUT_SIZE_FIT_CONTENT
MARK_PRIORITY :: rt.Action_ID(1)
ASK_REMOVE :: rt.Action_ID(2)
CONE_SEMANTICS :: u64(0x4B494C4E434F4E45)

section_title :: proc(ctx: ^ui.UI, title: string) {
	ui.text(ctx, title, size=21, text_style={font_weight=rt.FONT_WEIGHT_BOLD})
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	theme := appearance(app, ctx)
	defer rt.style_environment_pop(ctx, theme)

	if !app.archive.queued {
		app.archive.queued = ui.after_frame(ctx, app, queue_archive)
	}
	viewport := ui.viewport_bounds(ctx)
	scale := rt.style_environment_snapshot(ctx.runtime).text_scale
	wide := viewport.w >= max(760, 630*scale)
	direction := rt.Layout_Direction.Row if wide else rt.Layout_Direction.Column
	page_width := min(1010, max(0, viewport.w-32))
	archive_width := max(300, 210*scale+32) if wide else page_width
	archive_height := max(470, 360*scale) if wide else max(270, 210*scale)

	if ui.panel(ctx, grow=1, fill=ui.style_color(ctx, .Window_Background), clip=true, align=.Center) {
		scroll := rt.scroll_region_begin(ctx, key="desk", label="Kiln Desk workspace",
			content_height_auto=true, axes=.Vertical, focusable=true,
			style=ui.layout_style(.Column, grow=1, padding=16, align=.Center, clip=true))
		if scroll.id != 0 {
			if ui.column(ctx, width=page_width, gap=16) {
				ui.text(ctx, "Kiln Desk", size=35, text_style={font_weight=rt.FONT_WEIGHT_BOLD},
					color=ui.style_color(ctx, .Accent))
				if ui.layout(ctx, ui.layout_style(direction, height=FIT, gap=16, align=.Start)) {
					render_plan(app, ctx, page_width-archive_width-16 if wide else page_width, scale)
					render_archive(app, ctx, archive_width, archive_height, scale)
				}
			}
			rt.scroll_region_end(ctx)
		}
		if ui.column(ctx, padding=12, align=.Center) {
			render_status(app, ctx, page_width, scale)
		}
	}
}

render_status :: proc(app: ^App, ctx: ^ui.UI, width, scale: f32) {
	if ui.panel(ctx, width=width, height=FIT, padding=12, gap=4, radius=12) {
		priority_name := PIECE_NAMES[app.priority] if app.priority != .None else "none"
		ui.text(ctx, fmt.tprintf("Priority: %s", priority_name), key="priority",
			color=ui.style_color(ctx, .Success), text_style={overflow=.Wrap})
		if app.archive.failed {
			ui.text(ctx, "The firing archive could not be prepared.", text_style={overflow=.Wrap})
		} else {
			kiln_status(ctx, app.archive.ready, len(app.archive.records))
		}
		if app.removed_piece.piece != .None &&
			ui.button(ctx, "Undo remove", height=max(36, 28*scale)) {
			undo_remove(app)
			rt.invalidate_root(ctx.runtime, "undo firing queue removal")
		}
	}
}

render_plan :: proc(app: ^App, ctx: ^ui.UI, width, text_scale: f32) {
	if ui.column(ctx, width=width, gap=14) {
		if ui.panel(ctx, padding=14, gap=8, radius=12) {
			if app.potter_ready {
				ui.text_field(ctx, "Potter", &app.potter, height=max(34, 25*text_scale), context_menu=false)
			} else {
				ui.text(ctx, "The Potter field could not be opened.", text_style={overflow=.Wrap})
			}
			render_cone(app, ctx, text_scale)
		}
		if ui.panel(ctx, padding=14, gap=6, radius=12) {
			section_title(ctx, "Queue")
			ui.text(ctx, "Glazed", size=13, color=ui.style_color(ctx, .Muted_Text))
			if app.count == 0 { ui.text(ctx, "No pieces in the queue.") }
			for piece, index in app.order[:app.count] {
				render_piece(app, ctx, piece, index, max(36, 28*text_scale), text_scale)
			}
			// Apply the move after emitting the current sequence so each piece
			// keeps exactly one row and one identity in every description.
			if app.move_up > 0 {
				index := app.move_up
				app.order[index-1], app.order[index] = app.order[index], app.order[index-1]
				app.move_up = 0
				rt.invalidate_root(ctx.runtime, "reorder firing queue")
			}
		}
	}
}

render_piece :: proc(app: ^App, ctx: ^ui.UI, piece: Piece_ID, index: int, height, scale: f32) {
	if ui.key_scope(ctx, ui.key_u64(u64(piece))) {
		row, opened := ui.row_begin(ctx, height=height, align=.Center, gap=4)
		defer ui.row_end(ctx, row)
		if !opened { return }

		name := PIECE_NAMES[piece]
		ui.checkbox(ctx, name, &app.glazed[piece], grow=1, height=height)
		move, clicked := rt.button_begin(ctx, "Move up", key="move", variant=.Quiet,
			style=ui.layout_style(.Row, width=max(64, 61*scale), height=height),
			state={disabled=index == 0},
			text_style={font_size=13}, content_style=rt.button_content_style(padding_x=3, padding_y=2))
		if move != 0 {
			states: rt.Semantic_States = {.Disabled} if index == 0 else {}
			actions: rt.Semantic_Actions = {} if index == 0 else {.Press, .Focus}
			_ = rt.semantic_description(ctx, .Button, fmt.tprintf("Move %s up", name), states=states, actions=actions)
			rt.button_end(ctx)
		}
		if clicked { app.move_up = index }

		options, open := rt.icon_button(ctx, fmt.tprintf("Options for %s", name), .More_Horizontal,
			key="options", style=ui.layout_style(.Row, width=36, height=height))
		app.options_nodes[piece] = options
		if app.restore_piece == piece {
			app.restore_piece = .None
			app.restore_target = options
			app.restore_retry = false
			_ = ui.after_frame(ctx, app, restore_options_focus)
		}
		if open {
			app.menu_piece = piece
			_ = ui.after_frame(ctx, app, open_piece_menu)
		}
	}
}

cone_id :: proc(cone: Cone) -> rt.Semantic_ID {
	return {namespace=CONE_SEMANTICS, value=u64(cone)+2}
}

render_cone :: proc(app: ^App, ctx: ^ui.UI, scale: f32) {
	ui.text(ctx, "Cone", decorative=true)
	height := max(36, 29*scale)
	if ui.row(ctx, height=height, gap=6) {
		if app.cone_focus_pending {
			app.cone_focus_pending = false
			_ = ui.after_frame(ctx, app, focus_cone)
		}
		collection := rt.semantic_collection_begin(ctx, ui.current_container(ctx),
			{namespace=CONE_SEMANTICS, value=1}, .List_Box, "Cone",
			len(CONE_NAMES), selected_id=cone_id(app.cone), realized_last=len(CONE_NAMES))
		next := app.cone
		for choice in Cone {
			selected := choice == app.cone
			node, clicked := rt.button_begin(ctx, CONE_NAMES[choice], key=ui.key_u64(u64(choice)+1),
				style=ui.layout_style(.Row, height=height, grow=1),
				state={selected=selected}, variant=.Primary if selected else .Default,
				focusable=selected)
			if node == 0 { continue }
			_ = rt.semantic_collection_item(ctx, collection, u64(choice), {
				id=cone_id(choice), role=.List_Box_Option, label=CONE_NAMES[choice],
				states={.Selected} if selected else {}, actions={.Focus, .Select} if selected else {.Select},
			})
			_ = rt.interaction_scope_register(ctx.runtime, node, app, {
				keys={.Left, .Right, .Up, .Down, .Home, .End},
			})
			if event, found := rt.interaction_event_next(ctx.runtime, node); found {
				#partial switch event.key {
				case .Left, .Up: next = Cone(max(int(Cone.Low), int(choice)-1))
				case .Right, .Down: next = Cone(min(int(Cone.High), int(choice)+1))
				case .Home: next = .Low
				case .End: next = .High
				case:
				}
			}
			rt.button_end(ctx)
			if clicked { next = choice }
		}
		if next != app.cone {
			app.cone = next
			app.cone_focus_pending = true
			rt.invalidate_root(ctx.runtime, "choose cone")
		}
	}
}

focus_cone :: proc(data: rawptr, runtime: ^rt.Runtime) {
	app := cast(^App)data
	_ = rt.semantic_action_request(runtime, cone_id(app.cone), .Focus)
}

open_piece_menu :: proc(data: rawptr, runtime: ^rt.Runtime) {
	app := cast(^App)data
	node := app.options_nodes[app.menu_piece]
	if info, ok := rt.node_info(runtime, node); ok {
		scale := rt.style_environment_snapshot(runtime).text_scale
		_ = rt.context_menu_open(runtime, info.bounds, node, width=max(210, 165*scale),
			item_height=max(40, 30*scale))
	}
}

render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	scale := rt.style_environment_snapshot(ctx.runtime).text_scale
	if rt.context_menu_begin(ctx, "piece-actions", width=max(210, 165*scale),
		item_height=max(40, 30*scale)) {
		rt.context_menu_item(ctx, MARK_PRIORITY, "Mark as priority")
		rt.context_menu_item(ctx, ASK_REMOVE, "Remove piece…")
		switch rt.context_menu_end(ctx) {
		case MARK_PRIORITY:
			app.priority = app.menu_piece
			rt.invalidate_root(ctx.runtime, "mark firing priority")
		case ASK_REMOVE:
			app.dialog_piece = app.menu_piece
			rt.invalidate_root(ctx.runtime, "show removal confirmation")
		case:
		}
	}

	if app.dialog_piece == .None { return }
	overlay := rt.modal_overlay_begin(ctx, "remove-piece",
		style=ui.layout_style(.Column, align=.Center, justify=.Center, padding=12))
	if overlay == 0 { return }
	defer rt.modal_overlay_end(ctx)
	theme := appearance(app, ctx)
	defer rt.style_environment_pop(ctx, theme)
	_ = rt.interaction_scope_register(ctx.runtime, overlay, app, {keys={.Escape}, modal=true})

	piece := app.dialog_piece
	if event, found := rt.interaction_event_next(ctx.runtime, overlay); found && event.key == .Escape {
		close_dialog(app, ctx, app.options_nodes[piece])
	}
	dialog_title := fmt.tprintf("Remove %s?", PIECE_NAMES[piece])
	if ui.panel(ctx, width=min(390, ui.viewport_bounds(ctx).w-24), padding=18, gap=14, radius=12) {
		_ = rt.semantic_description(ctx, .Dialog, dialog_title)
		ui.text(ctx, dialog_title, size=20, text_style={overflow=.Wrap, font_weight=rt.FONT_WEIGHT_BOLD})
		if ui.row(ctx, height=max(40, 30*scale), gap=8) {
			if ui.button(ctx, "Cancel", key="cancel", grow=1) {
				close_dialog(app, ctx, app.options_nodes[piece])
			}
			if ui.button(ctx, "Remove", key="remove", grow=1, variant=.Danger) {
				close_dialog(app, ctx, remove_piece(app, piece))
			}
		}
	}
}

remove_piece :: proc(app: ^App, piece: Piece_ID) -> rt.Node_ID {
	for queued, index in app.order[:app.count] {
		if queued != piece { continue }
		app.removed_piece = {piece=piece, index=index, glazed=app.glazed[piece]}
		copy(app.order[index:], app.order[index+1:app.count])
		app.count -= 1
		app.order[app.count] = .None
		app.glazed[piece] = false
		if app.priority == piece { app.priority = .None }
		if app.count > 0 { return app.options_nodes[app.order[min(index, app.count-1)]] }
		break
	}
	return 0
}

undo_remove :: proc(app: ^App) {
	removed := app.removed_piece
	copy(app.order[removed.index+1:], app.order[removed.index:app.count])
	app.order[removed.index] = removed.piece
	app.count += 1
	app.glazed[removed.piece] = removed.glazed
	app.removed_piece = {}
	app.restore_piece = removed.piece
}

close_dialog :: proc(app: ^App, ctx: ^ui.UI, target: rt.Node_ID) {
	app.dialog_piece = .None
	app.restore_target = target
	app.restore_retry = true
	_ = ui.after_frame(ctx, app, restore_options_focus)
	rt.invalidate_root(ctx.runtime, "dismiss removal confirmation")
}

restore_options_focus :: proc(data: rawptr, runtime: ^rt.Runtime) {
	app := cast(^App)data
	if app.restore_target == 0 || rt.focus(runtime, app.restore_target) { return }
	// The description that consumed Escape or Cancel can still own a modal.
	if app.restore_retry {
		app.restore_retry = false
		_ = rt.interaction_after_frame_register(runtime, app, restore_options_focus)
	}
}
