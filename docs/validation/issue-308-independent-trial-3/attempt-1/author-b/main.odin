package main

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Color_Role :: alicorn.Style_Color_Role

Piece :: enum { None, Celadon, Vase, Tea, Tiles, Moon }

PIECE_NAMES := [Piece]string{
	.None = "none", .Celadon = "Celadon bowl", .Vase = "Tall vase",
	.Tea = "Tea set", .Tiles = "Wall tiles", .Moon = "Moon jar",
}
CONE_OPTIONS := [?]alicorn.Select_Option{
	{key=1, label="Low"}, {key=2, label="Mid"}, {key=3, label="High"},
}
ARCHIVE_COUNT :: 2500
Firing :: [len("Firing 0000")]byte
MARK_PRIORITY :: alicorn.Action_ID(1)
REMOVE_PIECE :: alicorn.Action_ID(2)

App :: struct {
	potter: ui.Text_Buffer,
	potter_ready: bool,
	queue: [5]Piece,
	queue_count: int,
	glazed: [Piece]bool,
	priority: Piece,
	cone: u64,

	options_buttons: [Piece]alicorn.Node_ID,
	potter_node: alicorn.Node_ID,
	menu_piece: Piece,
	remove_piece: Piece,
	focus_piece: Piece,
	focus_pending: bool,
	cancel_button: alicorn.Node_ID,

	archive: [ARCHIVE_COUNT]Firing,
	archive_ready: bool,
	archive_started: bool,
	archive_failed: bool,
	waker: ui.Application_Waker,
	scheduler: alicorn.Application_Scheduler,
	work: Platform_Work,

	dark: bool,
	text_scale: f32,
	light_theme, dark_theme: alicorn.Style_Theme_ID,
}

// Browser callbacks outlive main.
app: App

start :: proc(state: ^App, waker: ui.Application_Waker) {
	state.queue = {.Celadon, .Vase, .Tea, .Tiles, .Moon}
	state.queue_count = len(state.queue)
	state.glazed[.Tea] = true
	state.glazed[.Moon] = true
	state.cone = 2
	state.potter, state.potter_ready = ui.text_buffer("Ana Müller — Studio 2")
	state.waker = waker
	platform_start(state)
}

stop :: proc(state: ^App) {
	_ = alicorn.application_cancel_scheduled_wake(state.scheduler, .Frequent)
	state.scheduler = {}
	platform_stop(state)
	if state.potter_ready {
		ui.text_buffer_destroy(&state.potter)
		state.potter_ready = false
	}
	state.waker = {}
}

prepare_archive :: proc(records: ^[ARCHIVE_COUNT]Firing) {
	for &record, index in records {
		copy(record[:], "Firing 0000")
		number := index + 1
		for column := len(record) - 1; column >= len("Firing "); column -= 1 {
			record[column] = '0' + byte(number % 10)
			number /= 10
		}
	}
}

move_up :: proc(state: ^App, index: int) {
	if index <= 0 || index >= state.queue_count { return }
	state.queue[index-1], state.queue[index] = state.queue[index], state.queue[index-1]
}

remove_from_queue :: proc(state: ^App, piece: Piece) -> Piece {
	for queued, index in state.queue[:state.queue_count] {
		if queued != piece { continue }
		copy(state.queue[index:], state.queue[index+1:state.queue_count])
		state.queue_count -= 1
		state.queue[state.queue_count] = .None
		if state.priority == piece { state.priority = .None }
		if state.queue_count == 0 { return .None }
		return state.queue[min(index, state.queue_count-1)]
	}
	return .None
}

initialize :: proc(state: ^App, rt: ^alicorn.Runtime) {
	light := alicorn.DEFAULT_STYLE_THEME
	light.colors = {
		int(Color_Role.Window_Background)=ui.rgb(0xeee9e0), int(Color_Role.Surface)=ui.rgb(0xfffbf4),
		int(Color_Role.Subtle_Surface)=ui.rgb(0xf4ede2), int(Color_Role.Editor_Background)=ui.rgb(0xffffff),
		int(Color_Role.Text)=ui.rgb(0x282822), int(Color_Role.Muted_Text)=ui.rgb(0x635d51),
		int(Color_Role.Accent)=ui.rgb(0x346449), int(Color_Role.Accent_Hover)=ui.rgb(0x2d5840),
		int(Color_Role.Accent_Pressed)=ui.rgb(0x264c37), int(Color_Role.Accent_Text)=ui.rgb(0xffffff),
		int(Color_Role.Selection)=ui.rgb(0xc3dfc9), int(Color_Role.Focus)=ui.rgb(0x256347),
		int(Color_Role.Semantic_Focus)=ui.rgb(0x256347), int(Color_Role.Border)=ui.rgb(0xd4cab9),
		int(Color_Role.Danger)=ui.rgb(0x9b3827), int(Color_Role.Success)=ui.rgb(0x346449),
		int(Color_Role.Scrollbar_Track)=ui.rgb(0xeee5d7), int(Color_Role.Scrollbar_Thumb)=ui.rgb(0x847969),
	}
	state.light_theme = alicorn.style_theme_register(rt, light)

	dark := alicorn.DEFAULT_STYLE_THEME
	dark.colors = {
		int(Color_Role.Window_Background)=ui.rgb(0x1c1e1a), int(Color_Role.Surface)=ui.rgb(0x292b25),
		int(Color_Role.Subtle_Surface)=ui.rgb(0x33372e), int(Color_Role.Editor_Background)=ui.rgb(0x22251f),
		int(Color_Role.Text)=ui.rgb(0xf1ebde), int(Color_Role.Muted_Text)=ui.rgb(0xc3bbaa),
		int(Color_Role.Accent)=ui.rgb(0x9dcea9), int(Color_Role.Accent_Hover)=ui.rgb(0xb0d9b9),
		int(Color_Role.Accent_Pressed)=ui.rgb(0x8abb98), int(Color_Role.Accent_Text)=ui.rgb(0x192b1e),
		int(Color_Role.Selection)=ui.rgb(0x435e4c), int(Color_Role.Focus)=ui.rgb(0xa3d5b0),
		int(Color_Role.Semantic_Focus)=ui.rgb(0xa3d5b0), int(Color_Role.Border)=ui.rgb(0x53594b),
		int(Color_Role.Danger)=ui.rgb(0xe99c87), int(Color_Role.Success)=ui.rgb(0xa3d5b0),
		int(Color_Role.Scrollbar_Track)=ui.rgb(0x22251f), int(Color_Role.Scrollbar_Thumb)=ui.rgb(0x8a9381),
	}
	state.dark_theme = alicorn.style_theme_register(rt, dark)
}

appearance :: proc(state: ^App) -> alicorn.Style_Environment {
	return {theme=state.dark_theme if state.dark else state.light_theme, text_scale=state.text_scale}
}

render :: proc(state: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, clip=true) {
		style := alicorn.style_environment_push(ctx, appearance(state))
		defer alicorn.style_environment_pop(ctx, style)

		scale := alicorn.style_appearance_revision(ctx.runtime).text_scale
		viewport := ui.viewport_bounds(ctx)
		wide := viewport.w >= 740 * max(1, scale)
		padding: f32 = 28 if wide else 14
		if ui.panel(ctx, grow=1, fill=alicorn.style_color(ctx, .Window_Background), clip=true) {
			page := alicorn.scroll_region_begin(ctx, key="desk", label="Kiln desk",
				content_height_auto=true, axes=.Vertical,
				style=ui.layout_style(grow=1, clip=true))
			if page.id == 0 { return }
			defer alicorn.scroll_region_end(ctx)

			if ui.column(ctx, padding=padding, gap=16) {
				ui.text(ctx, "Kiln Desk", size=34, text_style={font_weight=alicorn.FONT_WEIGHT_BOLD})
				render_plan(state, ctx, wide)
				direction: ui.Layout_Direction = .Row if wide else .Column
				if ui.layout(ctx, ui.layout_style(direction, gap=16, align=.Start), key="work-area") {
					render_queue(state, ctx, wide)
					render_archive(state, ctx, max(250, viewport.h - 332 * max(1, scale)) if wide else 320 * scale)
				}
			}
		}
	}
}

render_plan :: proc(state: ^App, ctx: ^ui.UI, wide: bool) {
	if ui.panel(ctx, padding=16, gap=10, radius=12, stroke={color=alicorn.style_color(ctx, .Border), width=1}) {
		direction: ui.Layout_Direction = .Row if wide else .Column
		if ui.layout(ctx, ui.layout_style(direction, gap=16, align=.Start)) {
			if ui.column(ctx, grow=1, gap=5) {
				if state.potter_ready {
					scale := alicorn.style_appearance_revision(ctx.runtime).text_scale
					field := ui.text_field(ctx, "Potter", &state.potter, key="potter", height=42 * scale)
					state.potter_node = field.node
				} else {
					ui.text(ctx, "Potter field unavailable")
				}
			}
			width: f32 = 200 if wide else -1
			if ui.column(ctx, width=width, gap=5) {
				ui.text(ctx, "Cone", decorative=true)
				choice := alicorn.select_control(ctx, "cone", "Cone", CONE_OPTIONS[:], state.cone,
					style=ui.layout_style(height=42 * alicorn.style_appearance_revision(ctx.runtime).text_scale))
				if choice.changed { state.cone = choice.selected_key }
			}
		}
	}
}

render_queue :: proc(state: ^App, ctx: ^ui.UI, wide: bool) {
	width: f32 = ui.viewport_bounds(ctx).w * 0.55 - 36 if wide else -1
	if ui.panel(ctx, width=width, padding=16, gap=8, radius=12,
		stroke={color=alicorn.style_color(ctx, .Border), width=1}) {
		ui.text(ctx, "Queue", size=22, text_style={font_weight=alicorn.FONT_WEIGHT_BOLD})
		ui.text(ctx, "Check each piece when glazed.", color=alicorn.style_color(ctx, .Muted_Text))
		move_index := -1
		for piece, index in state.queue[:state.queue_count] {
			if render_piece(state, ctx, piece, index > 0) { move_index = index }
		}
		if move_index >= 0 {
			move_up(state, move_index)
			ui.invalidate(ctx)
		}
		if state.queue_count == 0 { ui.text(ctx, "The queue is empty.") }
		ui.text(ctx, fmt.tprintf("Priority: %s", PIECE_NAMES[state.priority]), key="priority",
			color=alicorn.style_color(ctx, .Text), text_style={overflow=.Wrap})
	}
}

render_piece :: proc(state: ^App, ctx: ^ui.UI, piece: Piece, can_move: bool) -> (moved: bool) {
	if ui.key_scope(ctx, ui.key_u64(u64(piece))) {
		row, ok := ui.panel_begin(ctx, padding=4, radius=7, fill=alicorn.style_color(ctx, .Subtle_Surface))
		if !ok { return }
		defer ui.panel_end(ctx, row)

		if ui.row(ctx, gap=2, align=.Center) {
			name := PIECE_NAMES[piece]
			ui.checkbox(ctx, name, &state.glazed[piece], grow=1)
			move_label := fmt.tprintf("Move %s up", name)
			control_style := ui.layout_style(width=36, height=36)
			scale := alicorn.style_appearance_revision(ctx.runtime).text_scale
			moved = ui.button(ctx, "Up", width=max(48, 34*scale), height=max(36, 24*scale),
				state={disabled=!can_move}, variant=.Quiet)
			states: alicorn.Semantic_States = {} if can_move else {.Disabled}
			actions: alicorn.Semantic_Actions = {.Focus, .Press} if can_move else {}
			_ = alicorn.semantic_description(ctx, .Button, move_label, states=states, actions=actions)
			if can_move { _ = alicorn.tooltip(ctx, move_label) }

			options_label := fmt.tprintf("Options for %s", name)
			id, clicked := alicorn.icon_button(ctx, options_label, .More_Horizontal, style=control_style)
			state.options_buttons[piece] = id
			_ = alicorn.tooltip(ctx, options_label)
			if clicked {
				state.menu_piece = piece
				_ = ui.after_frame(ctx, state, open_menu)
			}
		}
	}
	return
}

render_archive :: proc(state: ^App, ctx: ^ui.UI, list_height: f32) {
	if ui.panel(ctx, grow=1, padding=16, gap=8, radius=12,
		stroke={color=alicorn.style_color(ctx, .Border), width=1}) {
		ui.text(ctx, "Firing archive", size=22, text_style={font_weight=alicorn.FONT_WEIGHT_BOLD})
		if state.archive_failed {
			ui.text(ctx, "The archive could not be prepared.", text_style={overflow=.Wrap})
			return
		}
		count := ARCHIVE_COUNT if state.archive_ready else 0
		kiln_status(ctx, state.archive_ready, count)
		scale := alicorn.style_appearance_revision(ctx.runtime).text_scale
		row_height := 30 * max(1, scale)
		if list, ok := ui.virtual_list(ctx, count, row_height, key="firings",
			height=list_height, grow=0, label="Firing records", focusable=true); ok {
			for index in list.first..<list.last {
				if ui.panel(ctx, key=ui.key_u64(u64(index+1)), height=row_height, padding=4,
					fill=alicorn.style_color(ctx, .Subtle_Surface if index % 2 == 0 else .Surface)) {
					ui.text(ctx, string(state.archive[index][:]))
				}
			}
		}
	}
}

open_menu :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	id := state.options_buttons[state.menu_piece]
	if info, ok := alicorn.node_info(rt, id); ok && alicorn.focus(rt, id) {
		_ = alicorn.context_menu_open(rt, info.bounds, id)
	}
}

render_overlays :: proc(state: ^App, ctx: ^ui.UI) {
	scale := alicorn.style_appearance_revision(ctx.runtime).text_scale
	if state.text_scale > 0 { scale = state.text_scale }
	if alicorn.context_menu_begin(ctx, "piece-menu", width=210 * scale, item_height=38 * scale) {
		style := alicorn.style_environment_push(ctx, {text_scale=state.text_scale})
		alicorn.context_menu_item(ctx, MARK_PRIORITY, "Mark as priority")
		alicorn.context_menu_item(ctx, REMOVE_PIECE, "Remove piece…")
		alicorn.style_environment_pop(ctx, style)
		switch alicorn.context_menu_end(ctx) {
		case MARK_PRIORITY:
			state.priority = state.menu_piece
			ui.invalidate(ctx)
		case REMOVE_PIECE:
			state.remove_piece = state.menu_piece
			ui.invalidate(ctx)
		}
	}

	piece := state.remove_piece
	if piece == .None {
		if state.focus_pending {
			state.focus_pending = false
			_ = ui.after_frame(ctx, state, restore_focus)
		}
		return
	}
	overlay := alicorn.modal_overlay_begin(ctx, "remove-dialog",
		style=ui.layout_style(.Column, align=.Center, justify=.Center, padding=14))
	if overlay == 0 { return }
	defer alicorn.modal_overlay_end(ctx)

	style := alicorn.style_environment_push(ctx, appearance(state))
	defer alicorn.style_environment_pop(ctx, style)
	_ = alicorn.interaction_scope_register(ctx.runtime, overlay, state, {keys={.Escape}, modal=true})
	if event, found := alicorn.interaction_event_next(ctx.runtime, overlay); found && event.key == .Escape {
		close_dialog(state, ctx, piece)
		return
	}
	if ui.panel(ctx, sizing=ui.sizing(width=ui.fit_content(), max_width=ui.logical(440)),
		padding=18, gap=12, radius=12, stroke={color=alicorn.style_color(ctx, .Border), width=1}) {
		_ = alicorn.semantic_description(ctx, .Dialog, "Remove piece")
		ui.text(ctx, fmt.tprintf("Remove %s from the queue?", PIECE_NAMES[piece]), size=20,
			text_style={overflow=.Wrap, font_weight=alicorn.FONT_WEIGHT_BOLD})
		if ui.row(ctx, gap=8) {
			id, canceled := alicorn.button_ex(ctx, "Cancel", key="cancel")
			if state.cancel_button == 0 {
				state.cancel_button = id
				_ = ui.after_frame(ctx, state, focus_cancel)
			}
			if canceled { close_dialog(state, ctx, piece) }
			if ui.button(ctx, "Remove", key="remove", variant=.Danger) {
				close_dialog(state, ctx, remove_from_queue(state, piece))
			}
		}
	}
}

focus_cancel :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	_ = alicorn.focus(rt, state.cancel_button)
}

close_dialog :: proc(state: ^App, ctx: ^ui.UI, target: Piece) {
	state.remove_piece = .None
	state.cancel_button = 0
	state.focus_piece = target
	state.focus_pending = true
	ui.invalidate(ctx)
}

restore_focus :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	target := state.options_buttons[state.focus_piece] if state.focus_piece != .None else state.potter_node
	_ = alicorn.focus(rt, target)
}

store_services :: proc(state: ^App, services: ui.UI_Host_Services) {
	state.scheduler = services.scheduler
}

begin_archive_after_frame :: proc(state: ^App, rt: ^alicorn.Runtime) {
	if state.archive_started { return }
	state.archive_started = true
	// Let the host present the first description and service input independently.
	if !alicorn.application_schedule_after(state.scheduler, .Frequent, 150_000_000) {
		state.archive_failed = true
		alicorn.invalidate_root(rt, "archive scheduler unavailable")
	}
}
