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
	menu_open: bool,
	confirm_open: bool,
	worker: ^thread.Thread,
	waker: ui.Application_Waker,
	ready: u32,
	prepared_count: int,
	prepared_checksum: u64,
	actions_id: alicorn.Node_ID,
	reset_id: alicorn.Node_ID,
}

handle_key :: proc(app: ^App, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	if key != .Escape { return false }
	if app.confirm_open {
		app.confirm_open = false
		if app.reset_id != 0 { _ = alicorn.focus(rt, app.reset_id) }
		return true
	}
	if app.menu_open {
		app.menu_open = false
		if app.actions_id != 0 { _ = alicorn.focus(rt, app.actions_id) }
		return true
	}
	return false
}

prepare_catalog :: proc(data: rawptr) {
	app := cast(^App)data
	checksum: u64 = 0
	for i in 1..=1000 { checksum += u64(i*i) }
	app.prepared_count = 1000
	app.prepared_checksum = checksum
	sync.atomic_store(&app.ready, u32(1))
	ui.wake(app.waker)
}

start_catalog :: proc(app: ^App, waker: ui.Application_Waker) {
	app.waker = waker
	app.worker = thread.create_and_start_with_data(rawptr(app), prepare_catalog, name="cue-catalog")
}

stop_catalog :: proc(app: ^App) {
	if app.worker != nil { thread.join(app.worker); thread.destroy(app.worker); app.worker = nil }
}

catalog_ready :: proc(app: ^App) -> bool {
	return sync.atomic_load(&app.ready) != 0
}

defaults :: proc(app: ^App) {
	_ = ui.text_buffer_set(&app.label, "Marshlight — Session 04")
	app.enabled = {true, false, false, true}
	app.reversed = false
	app.mode = 0
}

DEFAULT_RUNDOWN_ORDER :: [4]int{2, 3, 1, 0}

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
	appearance := alicorn.style_environment_push(ctx, alicorn.Style_Environment{text_scale=1.5})
	if ui.column(ctx, padding=12, gap=7, grow=1) {
		if ui.row(ctx, gap=12, align=.Center) {
			ui.text(ctx, "Field session", size=26)
			actions_id, actions_clicked := alicorn.button_ex(ctx, "Actions", key="actions")
			app.actions_id = actions_id
			if actions_clicked { app.menu_open = !app.menu_open }
		}
		ui.text_field(ctx, "Session label", &app.label, key="session-label")
		if app.menu_open {
			if ui.row(ctx, key="actions-menu", gap=8) {
				ui.text(ctx, "Actions", size=13)
				reset_id, reset_clicked := alicorn.button_ex(ctx, "Reset rundown", key="reset-rundown-menu")
				app.reset_id = reset_id
				if reset_clicked { app.confirm_open = true; app.menu_open = false }
				if ui.button(ctx, "Close", key="close-menu") { app.menu_open = false }
			}
		}
		if app.confirm_open {
			if ui.panel(ctx, key="confirm-reset", padding=10, gap=8, label="Confirm reset") {
				ui.text(ctx, "Restore the session label and rundown defaults?")
				if ui.row(ctx, gap=8) {
					if ui.button(ctx, "Confirm", key="confirm-reset-button") { defaults(app); app.confirm_open = false }
					if ui.button(ctx, "Cancel", key="cancel-reset-button") { app.confirm_open = false }
				}
			}
		}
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
		if list, ok := ui.virtual_list(ctx, 1000, 30, key="cue-library", height=88,
			grow=1, label="Cue library", focusable=true); ok {
			for index in list.first..<list.last {
				ui.text(ctx, fmt.tprintf("Take %04d", index+1), key=ui.key_u64(u64(1000+index)))
			}
		}
		if ui.row(ctx, gap=8, align=.Center) {
			if ui.button(ctx, "Reverse rundown", key="reverse") { app.reversed = !app.reversed }
			cue_catalog_status(ctx, catalog_ready(app), app.prepared_count)
		}
	}
	alicorn.style_environment_pop(ctx, appearance)
}

main :: proc() {
	label, ok := ui.text_buffer("Marshlight — Session 04")
	if !ok { return }
	app := App{label=label, enabled={true, false, false, true}}
	defer ui.text_buffer_destroy(&app.label)
	ui.run(&app, render, title="Field Session Cueboard", width=430, height=540,
			on_start=start_catalog, on_stop=stop_catalog, on_key=handle_key)
}
