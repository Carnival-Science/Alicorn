package main

import "core:fmt"
import "core:sync"
import "core:thread"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

App :: struct {
	label: ui.Text_Buffer,
	enabled: [4]bool,
	reversed: bool,
	mode: int,
	text_scale: f32,
	confirm_open: bool,
	retry_focus: bool,
	ready: u32,
	prepared_count: int,
	prepared_checksum: u64,
	actions_id: alicorn.Node_ID,
	waker: ui.Application_Waker,
	worker: ^thread.Thread,
}

handle_key :: proc(app: ^App, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	if key != .Escape || !app.confirm_open { return false }
	dismiss_dialog(app, rt)
	return true
}

catalog_ready :: proc(app: ^App) -> bool { return sync.atomic_load(&app.ready) != 0 }

defaults :: proc(app: ^App) {
	_ = ui.text_buffer_set(&app.label, "Marshlight — Session 04")
	app.enabled = {true, false, false, true}
	app.reversed = false
	app.mode = 0
}

DEFAULT_RUNDOWN_ORDER :: [4]int{2, 3, 1, 0}

dismiss_dialog :: proc(app: ^App, rt: ^alicorn.Runtime) {
	app.confirm_open = false
	app.retry_focus = true
	_ = alicorn.interaction_after_frame_register(rt, app, restore_focus)
	alicorn.invalidate_root(rt, "dismiss rundown confirmation")
}

restore_focus :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	if alicorn.focus(rt, app.actions_id) {
		app.retry_focus = false
		return
	}
	if app.retry_focus {
		app.retry_focus = false
		_ = alicorn.interaction_after_frame_register(rt, app, restore_focus)
	}
}

open_actions_menu_after_frame :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	if alicorn.focus(rt, app.actions_id) { _ = alicorn.context_menu_open_for_focused(rt) }
}

monitoring_key :: proc(app: ^App, key: alicorn.Application_Key) -> bool {
	if key == .Home { app.mode = 0; return true }
	if key == .End { app.mode = 2; return true }
	return false
}

render_rundown_row :: proc(app: ^App, ctx: ^ui.UI, index: int) {
	names := [?]string{"Opening ambience", "Wind pass", "Footsteps", "Closing call"}
	if ui.checkbox(ctx, names[index], &app.enabled[index], key=ui.key_u64(u64(100+index))) {}
}

render_rundown :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, key="rundown-card", padding=16, gap=10, label="rundown") {
		ui.text(ctx, "Rundown", size=18)
		if ui.column(ctx, key="rundown-rows", gap=4) {
			order := DEFAULT_RUNDOWN_ORDER
			for offset in 0..<4 {
				index := order[offset]
				if app.reversed { index = order[3-offset] }
				render_rundown_row(app, ctx, index)
			}
		}
	}
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	appearance := alicorn.style_environment_push(ctx, alicorn.Style_Environment{text_scale=app.text_scale})
	if ui.column(ctx, padding=12, gap=7, grow=1, clip=true) {
		if ui.row(ctx, gap=12, align=.Center) {
			ui.text(ctx, "Field session", size=26)
			actions_id, actions_clicked := alicorn.button_ex(ctx, "Actions", key="actions",
				style=ui.layout_style(width=110, height=34), variant=.Primary)
			app.actions_id = actions_id
			if actions_clicked {
				_ = ui.after_frame(ctx, rawptr(app), open_actions_menu_after_frame)
			}
		}
		ui.text_field(ctx, "Session label", &app.label, key="session-label")
		cue_catalog_status(ctx, catalog_ready(app), app.prepared_count)
		details := alicorn.scroll_region_begin(ctx, key="cueboard-details", label="Cueboard details",
			content_height_auto=true, axes=.Vertical, focusable=true,
			style=ui.layout_style(.Column, grow=1, clip=true))
		if details.id != 0 {
			if ui.column(ctx, gap=7) {
				render_rundown(app, ctx)
				if ui.row(ctx, key="monitoring-control", gap=8, align=.Center) {
					owner, registered := ui.interaction_scope_current(ctx, rawptr(app),
						ui.Interaction_Scope_Options{keys={.Home, .End}})
					if registered {
						for event, found := ui.interaction_event_next(ctx, owner); found; event, found = ui.interaction_event_next(ctx, owner) {
							if event.kind == .Key { _ = monitoring_key(app, event.key) }
						}
					}
					ui.text(ctx, "Monitoring", size=16)
					modes := [?]string{"Stereo", "Mid-side", "Mono"}
					for i in 0..<3 {
						label := modes[i]
						if app.mode == i { label = fmt.tprintf("✓ %s", modes[i]) }
						if ui.button(ctx, label, key=ui.key_u64(u64(200+i)), state=alicorn.Button_State{selected=app.mode==i}) { app.mode = i }
					}
				}
				if ui.row(ctx, gap=8) {
					ui.text(ctx, "Cue library", size=18)
					ui.text(ctx, "1,000 takes", size=13)
				}
				if list, ok := ui.virtual_list(ctx, 1000, 30, key="cue-library", height=120, label="Cue library", focusable=true); ok {
					for index in list.first..<list.last {
						ui.text(ctx, fmt.tprintf("Take %04d", index+1), key=ui.key_u64(u64(1000+index)))
					}
				}
				if ui.row(ctx, gap=8, align=.Center) {
					if ui.button(ctx, "Reverse rundown", key="reverse") { app.reversed = !app.reversed }
					if ui.button(ctx, "Text −", key="text-smaller") { app.text_scale = max(0.8, app.text_scale - 0.2) }
					if ui.button(ctx, "Text +", key="text-larger") { app.text_scale = min(2.0, app.text_scale + 0.2) }
				}
			}
			alicorn.scroll_region_end(ctx)
		}
	}
	alicorn.style_environment_pop(ctx, appearance)
}

render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if alicorn.context_menu_begin(ctx, "actions-menu", width=220) {
		alicorn.context_menu_item(ctx, alicorn.Action_ID(1), "Reset rundown")
		action := alicorn.context_menu_end(ctx)
		if action == alicorn.Action_ID(1) {
			app.confirm_open = true
			alicorn.invalidate_root(ctx.runtime, "confirm rundown reset")
		}
	}
	if app.confirm_open && alicorn.modal_overlay_begin(ctx, "reset-confirm", style=ui.layout_style(.Column, align=.Center, justify=.Center)) != 0 {
		overlay_style := alicorn.style_environment_push(ctx,
			alicorn.Style_Environment{text_scale=app.text_scale})
		if ui.panel(ctx, width=380, height=170, padding=18, gap=12) {
			_ = alicorn.semantic_description(ctx, .Dialog, "Reset session confirmation")
			ui.text(ctx, "Restore the session label and rundown defaults?")
			if ui.row(ctx, gap=8) {
				if ui.button(ctx, "Confirm", key="confirm-reset-button") {
					defaults(app)
					dismiss_dialog(app, ctx.runtime)
				}
				if ui.button(ctx, "Cancel", key="cancel-reset-button") {
					dismiss_dialog(app, ctx.runtime)
				}
			}
		}
		if overlay_style.active { alicorn.style_environment_pop(ctx, overlay_style) }
		alicorn.modal_overlay_end(ctx)
	}
}

app: App

start_app :: proc(state: ^App, waker: ui.Application_Waker) {
	label, ok := ui.text_buffer("Marshlight — Session 04")
	if !ok { return }
	state.label = label
	state.enabled = {true, false, false, true}
	state.text_scale = 1.0
	state.waker = waker
	start_catalog(state, waker)
}

stop_app :: proc(state: ^App) {
	stop_catalog(state)
	ui.text_buffer_destroy(&state.label)
}

main :: proc() {
	ui.run(&app, render, title="Field Session Cueboard", width=430, height=540,
		on_start=start_app, on_stop=stop_app, on_key=handle_key, render_overlays=render_overlays)
}
