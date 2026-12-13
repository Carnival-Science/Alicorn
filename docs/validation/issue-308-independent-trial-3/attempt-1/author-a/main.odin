package main

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

INITIAL_POTTER :: "Ana Müller — Studio 2"
ARCHIVE_COUNT :: 2500
Firing :: [len("Firing 0001")]byte
Archive_State :: enum { Waiting, Preparing, Ready, Unavailable }

Piece_ID :: enum u8 { None, Bowl, Vase, Tea, Tiles, Jar }
piece_names := [Piece_ID]string{
	.None = "",
	.Bowl = "Celadon bowl",
	.Vase = "Tall vase",
	.Tea = "Tea set",
	.Tiles = "Wall tiles",
	.Jar = "Moon jar",
}

CONE_OPTIONS := [?]alicorn.Select_Option{{1, "Low", false}, {2, "Mid", false}, {3, "High", false}}
MARK_PRIORITY :: alicorn.Action_ID(1)
REMOVE_PIECE :: alicorn.Action_ID(2)

App :: struct {
	potter:         ui.Text_Buffer,
	buffer_ready:   bool,
	order:          [5]Piece_ID,
	piece_count:    int,
	glazed:         [Piece_ID]bool,
	priority:       Piece_ID,
	cone:           u64,

	options:        [Piece_ID]alicorn.Node_ID,
	menu_request:   Piece_ID,
	menu_piece:     Piece_ID,
	dialog_piece:   Piece_ID,
	restore_piece:  Piece_ID,
	focus_retries:  int,
	potter_node:    alicorn.Node_ID,

	firings:        [ARCHIVE_COUNT]Firing,
	archive:        Archive_State,
	waker:          ui.Application_Waker,
	work:           Archive_Work,

	dark:           bool,
	themes:         [2]alicorn.Style_Theme_ID,
	text_scale:     f32,
}

// The browser keeps callbacks after main returns.
app: App

main :: proc() {
	smoke := read_launch_options(&app)
	ui.run(&app, render, title="Kiln Desk", width=720, height=790,
		render_overlays=render_overlays, on_initialize=initialize,
		on_services=receive_services, on_start=start, on_stop=stop,
		on_scheduled_wake=scheduled_wake, on_wake=receive_wake, smoke=smoke)
}

start :: proc(state: ^App, waker: ui.Application_Waker) {
	state.waker = waker
	init_state(state)
	start_platform(state)
}

init_state :: proc(state: ^App) {
	state.order = {.Bowl, .Vase, .Tea, .Tiles, .Jar}
	state.piece_count = len(state.order)
	state.glazed[.Tea] = true
	state.glazed[.Jar] = true
	state.cone = 2
	state.potter, state.buffer_ready = ui.text_buffer(INITIAL_POTTER)
}

stop :: proc(state: ^App) {
	stop_platform(state)
	if state.buffer_ready {
		ui.text_buffer_destroy(&state.potter)
		state.buffer_ready = false
	}
	state.waker = {}
}

prepare_archive :: proc(firings: []Firing) {
	for &record, index in firings {
		fmt.bprintf(record[:], "Firing %04d", index+1)
	}
}

begin_archive :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	if state.archive != .Waiting { return }
	state.archive = .Preparing
	if !start_archive(state) {
		state.archive = .Unavailable
		alicorn.invalidate_root(rt, "archive preparation could not start")
	}
}

render :: proc(state: ^App, ctx: ^ui.UI) {
	if state.archive == .Waiting { _ = ui.after_frame(ctx, state, begin_archive) }

	if ui.panel(ctx, height=-1, grow=1, fill=window_color(state)) {
		appearance := use_appearance(state, ctx)
		defer alicorn.style_environment_pop(ctx, appearance)
		scale := alicorn.style_environment_snapshot(ctx.runtime).text_scale

		scroll := alicorn.scroll_region_begin(ctx, key="desk-scroll", label="Kiln desk",
			content_height_auto=true, axes=.Vertical,
			style=ui.layout_style(.Column, grow=1, clip=true))
		if scroll.id == 0 { return }
		defer alicorn.scroll_region_end(ctx)

		if ui.column(ctx, padding=20, align=.Center) {
			if ui.layout(ctx, ui.layout_style(.Column, height=alicorn.LAYOUT_SIZE_FIT_CONTENT,
				max_width=680, gap=16)) {
				ui.text(ctx, "Kiln Desk", size=30, text_style={font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
				if ui.panel(ctx, padding=14, gap=8, radius=10) {
					if state.buffer_ready {
						field := ui.text_field(ctx, "Potter", &state.potter, height=max(36, 25*scale))
						state.potter_node = field.node
					} else {
						ui.text(ctx, "The potter field could not be initialized.")
					}
					if ui.row(ctx, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=12, align=.Center) {
						ui.text(ctx, "Cone", decorative=true)
						style := ui.layout_style(.Row, width=154, height=max(36, 25*scale))
						options := alicorn.select_control(ctx, "cone", "Cone", CONE_OPTIONS[:], state.cone, style)
						if options.changed { state.cone = options.selected_key }
					}
				}
				render_queue(state, ctx, scale)
				render_archive(state, ctx, scale)
			}
		}
	}
}

render_queue :: proc(state: ^App, ctx: ^ui.UI, scale: f32) {
	if ui.panel(ctx, padding=14, gap=6, radius=10) {
		ui.text(ctx, "Queue", size=20, text_style={font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
		if state.piece_count == 0 {
			ui.text(ctx, "The queue is empty.")
		} else {
			ui.text(ctx, "Glazed", color=alicorn.style_color(ctx, .Muted_Text))
		}

		move := -1
		for id, index in state.order[:state.piece_count] {
			if render_piece(state, ctx, id, index > 0, scale) { move = index }
		}
		if move > 0 {
			state.order[move-1], state.order[move] = state.order[move], state.order[move-1]
			ui.invalidate(ctx, "queue order changed")
		}

		priority := fmt.tprintf("Priority: %s", piece_names[state.priority]) if state.priority != .None else "Priority: none"
		ui.text(ctx, priority, color=alicorn.style_color(ctx, .Muted_Text), text_style={overflow=.Wrap})
	}
}

render_piece :: proc(state: ^App, ctx: ^ui.UI, id: Piece_ID, can_move: bool, scale: f32) -> (move: bool) {
	if ui.key_scope(ctx, u64(id)) {
		row, ok := ui.row_begin(ctx, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=6, align=.Center)
		if !ok { return }
		defer ui.row_end(ctx, row)

		name := piece_names[id]
		line_height := max(34, 25*scale)
		ui.checkbox(ctx, name, &state.glazed[id], height=line_height, grow=1)
		move = ui.button(ctx, "Move up", height=line_height, state={disabled=!can_move}, variant=.Quiet)
		move_states := alicorn.Semantic_States{} if can_move else {.Disabled}
		move_actions := alicorn.Semantic_Actions{.Focus, .Press} if can_move else {}
		_ = alicorn.semantic_description(ctx, .Button, fmt.tprintf("Move %s up", name),
			states=move_states, actions=move_actions)
		options, clicked := alicorn.icon_button(ctx, fmt.tprintf("Options for %s", name),
			.More_Horizontal, style=ui.layout_style(width=42, height=line_height))
		state.options[id] = options
		if clicked {
			state.menu_request = id
			_ = ui.after_frame(ctx, state, open_piece_menu)
		}
	}
	return
}

render_archive :: proc(state: ^App, ctx: ^ui.UI, scale: f32) {
	if ui.panel(ctx, padding=14, gap=8, radius=10) {
		ui.text(ctx, "Firing archive", size=20, text_style={font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
		if state.archive == .Unavailable {
			ui.text(ctx, "The firing archive could not be prepared.")
			return
		}
		ready := state.archive == .Ready
		kiln_status(ctx, ready, len(state.firings))
		if !ready { return }

		row_height := max(28, 22*scale)
		height := clamp(ui.viewport_bounds(ctx).h - 662*scale, 128, 420)
		if list, ok := ui.virtual_list(ctx, len(state.firings), row_height=row_height,
			height=height, grow=0, label="Firing records", focusable=true); ok {
			for index in list.first..<list.last {
				ui.text(ctx, string(state.firings[index][:]), key=u64(index+1),
					style=ui.layout_style(height=row_height))
			}
		}
	}
}

open_piece_menu :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	id := state.menu_request
	state.menu_request = .None
	if alicorn.focus(rt, state.options[id]) && alicorn.context_menu_open_for_focused(rt) {
		state.menu_piece = id
	}
}

render_overlays :: proc(state: ^App, ctx: ^ui.UI) {
	scale := alicorn.style_environment_snapshot(ctx.runtime).text_scale
	if !alicorn.context_menu_is_open(ctx.runtime) { state.menu_piece = .None }
	if state.menu_piece != .None && alicorn.context_menu_begin(ctx, "piece-menu",
		width=245*max(1, scale), item_height=42*max(1, scale)) {
		alicorn.context_menu_item(ctx, MARK_PRIORITY, "Mark as priority")
		alicorn.context_menu_item(ctx, REMOVE_PIECE, "Remove piece…")
		switch alicorn.context_menu_end(ctx) {
		case MARK_PRIORITY:
			state.priority = state.menu_piece
			state.menu_piece = .None
			ui.invalidate(ctx, "priority changed")
		case REMOVE_PIECE:
			state.dialog_piece = state.menu_piece
			state.menu_piece = .None
			ui.invalidate(ctx, "open removal confirmation")
		}
	}

	id := state.dialog_piece
	if id == .None { return }
	overlay := alicorn.modal_overlay_begin(ctx, "remove-piece",
		style=ui.layout_style(.Column, align=.Center, justify=.Center, padding=16))
	if overlay == 0 { return }
	defer alicorn.modal_overlay_end(ctx)
	appearance := use_appearance(state, ctx)
	defer alicorn.style_environment_pop(ctx, appearance)

	_ = alicorn.interaction_scope_register(ctx.runtime, overlay, state, {keys={.Escape}, modal=true})
	if event, found := alicorn.interaction_event_next(ctx.runtime, overlay); found && event.key == .Escape {
		close_dialog(state, ctx, id)
		return
	}
	if ui.panel(ctx, sizing=ui.sizing(max_width=ui.logical(430)), padding=18, gap=16, radius=10) {
		_ = alicorn.semantic_description(ctx, .Dialog, "Remove piece")
		ui.text(ctx, fmt.tprintf("Remove %s from the queue?", piece_names[id]), size=20,
			text_style={overflow=.Wrap})
		if ui.row(ctx, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=8) {
			if ui.button(ctx, "Cancel", height=max(40, 25*scale)) {
				close_dialog(state, ctx, id)
			}
			if ui.button(ctx, "Remove", height=max(40, 25*scale), variant=.Danger) {
				next := remove_piece(state, id)
				close_dialog(state, ctx, next)
			}
		}
	}
}

remove_piece :: proc(state: ^App, id: Piece_ID) -> Piece_ID {
	for piece, index in state.order[:state.piece_count] {
		if piece != id { continue }
		copy(state.order[index:], state.order[index+1:state.piece_count])
		state.piece_count -= 1
		state.order[state.piece_count] = .None
		if state.priority == id { state.priority = .None }
		if state.piece_count > 0 { return state.order[min(index, state.piece_count-1)] }
		break
	}
	return .None
}

close_dialog :: proc(state: ^App, ctx: ^ui.UI, focus_piece: Piece_ID) {
	state.dialog_piece = .None
	state.restore_piece = focus_piece
	state.focus_retries = 0
	_ = ui.after_frame(ctx, state, restore_focus)
	ui.invalidate(ctx, "dismiss removal confirmation")
}

restore_focus :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	target := state.options[state.restore_piece] if state.restore_piece != .None else state.potter_node
	if alicorn.focus(rt, target) { return }
	// The current description can still include the modal. Retry after it closes.
	if state.focus_retries == 0 {
		state.focus_retries += 1
		_ = alicorn.interaction_after_frame_register(rt, state, restore_focus)
	}
}
