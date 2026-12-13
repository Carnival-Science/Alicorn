package main

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

POTTER_ID :: alicorn.Semantic_ID{namespace=0x4B494C4E4445534B, value=1}

Piece_ID :: enum { None, Celadon_Bowl, Tall_Vase, Tea_Set, Wall_Tiles, Moon_Jar }
piece_names := [Piece_ID]string{
	.None = "none",
	.Celadon_Bowl = "Celadon bowl",
	.Tall_Vase = "Tall vase",
	.Tea_Set = "Tea set",
	.Wall_Tiles = "Wall tiles",
	.Moon_Jar = "Moon jar",
}

Cone :: enum { Low, Mid, High }
cone_names := [Cone]string{.Low = "Low", .Mid = "Mid", .High = "High"}

Piece :: struct {
	id: Piece_ID,
	glazed: bool,
}

App :: struct {
	potter: ui.Text_Buffer,
	potter_ready: bool,
	potter_node: alicorn.Node_ID,
	queue: [5]Piece,
	queue_count: int,
	removed: Piece,
	removed_index: int,
	priority: Piece_ID,
	cone: Cone,
	cone_nodes: [Cone]alicorn.Node_ID,
	cone_focus_pending: bool,

	options_nodes: [Piece_ID]alicorn.Node_ID,
	menu_piece: Piece_ID,
	remove_piece: Piece_ID,
	cancel_node: alicorn.Node_ID,
	restore_node: alicorn.Node_ID,
	restore_retry: bool,

	archive: [ARCHIVE_COUNT]Firing,
	archive_state: Archive_State,
	archive_scheduled: bool,
	work: Archive_Work,
	scheduler: ui.UI_Scheduler,
	waker: ui.Application_Waker,
	light_theme: alicorn.Style_Theme_ID,
}

// The browser host borrows this state after main returns.
app: App

initial_app :: proc() -> App {
	return App{
		queue = {{.Moon_Jar, true}, {.Wall_Tiles, false}, {.Celadon_Bowl, false},
			{.Tea_Set, true}, {.Tall_Vase, false}},
		queue_count = 5,
		cone = .Mid,
	}
}

main :: proc() {
	app = initial_app()
	smoke := smoke_requested() when ODIN_OS != .JS else false
	ui.run(&app, render, title="Kiln Desk", width=900, height=690,
		render_overlays=render_overlays, on_key=cone_key,
		on_initialize=appearance_initialize, on_services=receive_services,
		on_start=start, on_scheduled_wake=prepare_archive, on_wake=on_wake,
		on_stop=stop, smoke=smoke)
	when ODIN_OS != .JS {
		if smoke { report_smoke_result(&app) }
	}
}

start :: proc(app: ^App, waker: ui.Application_Waker) {
	app.waker = waker
	app.potter, app.potter_ready = ui.text_buffer("Ana Müller — Studio 2")
}

receive_services :: proc(app: ^App, services: ui.UI_Host_Services) {
	app.scheduler = services.scheduler
}

stop :: proc(app: ^App) {
	_ = ui.ui_cancel_scheduled_wake(app.scheduler, .Frequent)
	stop_archive(app)
	if app.potter_ready {
		ui.text_buffer_destroy(&app.potter)
		app.potter_ready = false
	}
	app.waker = {}
	app.scheduler = {}
}

on_wake :: proc(app: ^App, ctx: ui.Application_Context) {
	adopt_archive(app, ctx)
	rt := cast(^alicorn.Runtime)ctx
	for {
		request, found := alicorn.semantic_request_pop(rt)
		if !found { break }
		if request.kind == .Perform && request.id == POTTER_ID && request.action == .Set_Value &&
			app.potter_ready {
			_ = ui.text_buffer_set(&app.potter, request.text_value)
		}
		alicorn.semantic_request_event_destroy(rt, &request)
	}
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if !app.archive_scheduled && app.archive_state == .Preparing && app.scheduler.schedule != nil {
		app.archive_scheduled = ui.after_frame(ctx, app, schedule_archive)
	}

	narrow := ui.viewport_bounds(ctx).w < 750
	background := alicorn.style_theme_color(ctx.runtime, appearance_theme(app, ctx), .Window_Background)
	if ui.panel(ctx, grow=1, fill=background, clip=true) {
		appearance := appearance_push(app, ctx)
		defer alicorn.style_environment_pop(ctx, appearance)
		if narrow {
			if ui.panel(ctx, padding=18, gap=5, fill=alicorn.style_color(ctx, .Surface)) {
				render_priority(app, ctx)
				render_archive_status(app, ctx)
				render_undo(app, ctx)
			}
		}
		page := alicorn.scroll_region_begin(ctx, key="page", label="Kiln Desk",
			content_height_auto=true, axes=.Vertical, focusable=narrow,
			style=ui.layout_style(.Column, grow=1, clip=true))
		if page.id == 0 { return }
		defer alicorn.scroll_region_end(ctx)

		if ui.column(ctx, padding=18 if narrow else 28, gap=18) {
			ui.text(ctx, "Kiln Desk", size=33,
				text_style={font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
			direction := alicorn.Layout_Direction.Column if narrow else alicorn.Layout_Direction.Row
			align := alicorn.Align.Stretch if narrow else alicorn.Align.Start
			if ui.layout(ctx, ui.layout_style(direction, height=alicorn.LAYOUT_SIZE_FIT_CONTENT,
				gap=18, align=align)) {
				render_queue(app, ctx, narrow, width=-1 if narrow else 398)
				render_archive(app, ctx, narrow, grow=0 if narrow else 1, height=296 if narrow else 454)
			}
		}
	}
}

render_queue :: proc(app: ^App, ctx: ^ui.UI, narrow: bool, width: f32) {
	if ui.panel(ctx, key="queue-card", width=width, padding=16, gap=10, radius=12,
		fill=alicorn.style_color(ctx, .Surface)) {
		if app.potter_ready {
			app.potter_node = ui.text_field(ctx, "Potter", &app.potter, height=control_height(ctx, 44)).node
			_ = alicorn.semantic_bind(ctx, POTTER_ID)
		} else {
			ui.text(ctx, "The Potter field could not be initialized.")
		}
		render_cone(app, ctx)

		if ui.row(ctx, align=.Center, gap=8) {
			ui.text(ctx, "Queue", size=22, style=ui.layout_style(grow=1),
				text_style={font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
			ui.text(ctx, "Check glazed pieces", size=13,
				color=alicorn.style_color(ctx, .Muted_Text))
		}
		if app.queue_count == 0 {
			ui.text(ctx, "The queue is empty.")
		}
		move_index := -1
		if ui.column(ctx, gap=3) {
			for index in 0..<app.queue_count {
				if render_piece(app, ctx, &app.queue[index], index > 0) { move_index = index }
			}
		}
		if move_index > 0 {
			app.queue[move_index-1], app.queue[move_index] = app.queue[move_index], app.queue[move_index-1]
			ui.invalidate(ctx)
		}
		if !narrow {
			render_priority(app, ctx)
			render_undo(app, ctx)
		}
	}
}

render_priority :: proc(app: ^App, ctx: ^ui.UI) {
	ui.text(ctx, fmt.tprintf("Priority: %s", piece_names[app.priority]),
		text_style={overflow=.Wrap}, color=alicorn.style_color(ctx, .Muted_Text))
}

render_undo :: proc(app: ^App, ctx: ^ui.UI) {
	if app.removed.id == .None { return }
	if ui.button(ctx, "Undo remove", height=control_height(ctx, 40)) {
		id := app.removed.id
		index := app.removed_index
		copy(app.queue[index+1:], app.queue[index:app.queue_count])
		app.queue[index] = app.removed
		app.queue_count += 1
		app.removed = {}
		app.restore_node = app.options_nodes[id]
		app.restore_retry = true
		_ = ui.after_frame(ctx, app, restore_dialog_focus)
		ui.invalidate(ctx)
	}
}

render_piece :: proc(app: ^App, ctx: ^ui.UI, piece: ^Piece, can_move: bool) -> (move: bool) {
	if ui.key_scope(ctx, ui.key_u64(u64(piece.id))) {
		panel, ok := ui.panel_begin(ctx, padding=3, radius=7,
			fill=alicorn.style_color(ctx, .Subtle_Surface))
		if !ok { return }
		defer ui.panel_end(ctx, panel)
		if ui.row(ctx, gap=4, align=.Center) {
			name := piece_names[piece.id]
			ui.checkbox(ctx, name, &piece.glazed, grow=1, height=control_height(ctx, 39))
			up, clicked := alicorn.button_begin(ctx, "Up", variant=.Quiet,
				style=ui.layout_style(width=46, height=38), state={disabled=!can_move},
				content_style=alicorn.button_content_style(padding_x=0, padding_y=0))
			if up != 0 {
				states: alicorn.Semantic_States = {.Disabled} if !can_move else {}
				actions: alicorn.Semantic_Actions = {.Focus, .Press} if can_move else {}
				_ = alicorn.semantic_description(ctx, .Button, fmt.tprintf("Move %s up", name),
					states=states, actions=actions)
				alicorn.button_end(ctx)
			}
			move = clicked

			options, opened := alicorn.icon_button(ctx, fmt.tprintf("Options for %s", name),
				.More_Horizontal, style=ui.layout_style(width=38, height=38))
			app.options_nodes[piece.id] = options
			if opened {
				app.menu_piece = piece.id
				_ = ui.after_frame(ctx, app, open_piece_menu)
			}
		}
	}
	return
}

render_cone :: proc(app: ^App, ctx: ^ui.UI) {
	ui.text(ctx, "Cone", decorative=true)
	if ui.row(ctx, gap=6) {
		_ = alicorn.semantic_description(ctx, .List_Box, "Cone")
		if app.cone_focus_pending && ui.after_frame(ctx, app, focus_selected_cone) {
			app.cone_focus_pending = false
		}
		active := app.cone
		for choice in Cone {
			label := cone_names[choice]
			selected := active == choice
			node, clicked := alicorn.button_begin(ctx, label, key=ui.key_u64(u64(choice)+1),
				style=ui.layout_style(grow=1, height=control_height(ctx, 42)), state={selected=selected},
				variant=.Primary if selected else .Default, focusable=selected)
			app.cone_nodes[choice] = node
			if node == 0 { continue }
			states: alicorn.Semantic_States = {.Selected} if selected else {}
			actions: alicorn.Semantic_Actions = {.Select}
			if selected { actions += {.Focus} }
			_ = alicorn.semantic_description(ctx, .List_Box_Option, label,
				states=states, actions=actions)
			alicorn.button_end(ctx)
			if clicked && !selected {
				app.cone = choice
				app.cone_focus_pending = true
				ui.invalidate(ctx)
			}
		}
	}
}

focus_selected_cone :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	_ = alicorn.focus(rt, app.cone_nodes[app.cone])
}

cone_key :: proc(app: ^App, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	focused := alicorn.focused_node(rt)
	if focused == 0 { return false }
	for choice in Cone {
		if app.cone_nodes[choice] != focused { continue }
		next: Cone
		#partial switch key {
		case .Left, .Up: next = Cone((int(choice)+2)%3)
		case .Right, .Down: next = Cone((int(choice)+1)%3)
		case .Home: next = .Low
		case .End: next = .High
		case: return false
		}
		if next != app.cone {
			app.cone = next
			app.cone_focus_pending = true
		}
		return true
	}
	return false
}
