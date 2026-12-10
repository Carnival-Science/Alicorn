package main

import "core:fmt"
import sync "core:sync"
import thread "core:thread"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

PROFILE_COUNT :: 3
PRESET_COUNT :: 1000

Profile :: struct { name: string, enabled: bool }
App :: struct {
	mutex: sync.Mutex,
	worker: ^thread.Thread,
	waker: ui.Application_Waker,
	completed_count: int,
	presets: [PRESET_COUNT]int,
	workspace: ui.Text_Buffer,
	profiles: [PROFILE_COUNT]Profile,
	reversed: bool,
	stereo: bool,
	menu_open: bool,
	confirm_open: bool,
	restore_opener: alicorn.Node_ID,
	presets_ready: bool,
	preset_count: int,
	text_scale: f32,
}

profile_row :: proc(ctx: ^ui.UI, profile: ^Profile) {
	ui.checkbox(ctx, profile.name, &profile.enabled, key=ui.key_string(profile.name))
}

profiles_panel :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, width=alicorn.LAYOUT_SIZE_FIT_CONTENT, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, padding=14, gap=8, label="Profiles") {
		ui.text(ctx, "Profiles", size=18)
		if ui.column(ctx, gap=4) {
			for offset in 0..<PROFILE_COUNT {
				index := offset
				if app.reversed { index = PROFILE_COUNT - 1 - offset }
				profile_row(ctx, &app.profiles[index])
			}
		}
		if ui.button(ctx, "Reverse profiles", key="reverse-profiles") { app.reversed = !app.reversed }
	}
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if app.text_scale > 0 {
		environment := alicorn.style_environment_snapshot(ctx.runtime)
		environment.text_scale = app.text_scale
		scope := alicorn.style_environment_push(ctx, environment)
		render_contents(app, ctx)
		alicorn.style_environment_pop(ctx, scope)
		return
	}
	render_contents(app, ctx)
}

render_contents :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=12, gap=8) {
		ui.text(ctx, "Preset Workbench", size=24)
		ui.text_field(ctx, "Workspace name", &app.workspace, key="workspace-name")
		profiles_panel(app, ctx)
		if ui.row(ctx, gap=8) {
			if ui.button(ctx, "Actions", key="actions") { app.restore_opener = alicorn.focused_node(ctx.runtime); _ = alicorn.context_menu_open_for_focused(ctx.runtime) }
			monitor_button(ctx, "Mono", !app.stereo, &app.stereo, false)
			monitor_button(ctx, "Stereo", app.stereo, &app.stereo, true)
		}
		catalog_status(ctx, app.presets_ready, app.preset_count)
		if list, ok := ui.virtual_list(ctx, PRESET_COUNT, 26, key="presets", height=150, grow=0, label="Preset catalog", focusable=true); ok {
			for i in list.first..<list.last {
						ordinal := i + 1
						if app.presets_ready { ordinal = app.presets[i] + 1 }
						ui.text(ctx, fmt.tprintf("Preset %04d", ordinal), key=ui.key_u64(u64(ordinal)))
					}
		}
	}
}

monitor_button :: proc(ctx: ^ui.UI, label: string, selected: bool, stereo: ^bool, value: bool) {
	state := alicorn.Button_State{selected=selected}
	if alicorn.button(ctx, label, key=ui.key_string(label), state=state, variant=.Tab) { stereo^ = value }
}

worker_proc :: proc(t: ^thread.Thread) {
	app := cast(^App)t.data
	sync.mutex_lock(&app.mutex)
	for i in 0..<PRESET_COUNT { app.presets[i] = i }
	app.completed_count = PRESET_COUNT
	sync.mutex_unlock(&app.mutex)
	ui.wake(app.waker)
}

start_worker :: proc(app: ^App, waker: ui.Application_Waker) {
	app.waker = waker
	app.worker = thread.create(worker_proc, name="preset-catalog")
	if app.worker != nil { app.worker.data = app; thread.start(app.worker) }
}

receive_completion :: proc(app: ^App, _ctx: ui.Application_Context) {
	sync.mutex_lock(&app.mutex)
	app.preset_count = app.completed_count
	app.presets_ready = app.preset_count == PRESET_COUNT
	sync.mutex_unlock(&app.mutex)
}

stop_worker :: proc(app: ^App) {
	if app.worker != nil { thread.destroy(app.worker); app.worker = nil }
}

render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if alicorn.context_menu_begin(ctx, "workbench-actions", width=232) {
		alicorn.context_menu_item(ctx, alicorn.Action_ID(1), "Restore defaults")
		if alicorn.context_menu_end(ctx) == alicorn.Action_ID(1) {
			app.confirm_open = true
		}
	}
	if app.confirm_open && alicorn.modal_overlay_begin(ctx, "confirm-restore-modal") != 0 {
		if ui.panel(ctx, width=380, padding=14, gap=10) {
			_ = alicorn.semantic_description(ctx, .Dialog, "Restore defaults", description="Confirm restoring the default workspace and profile settings.")
			ui.text(ctx, "Restore workspace and profile defaults?")
			if ui.row(ctx, gap=8) {
				if ui.button(ctx, "Confirm", key="confirm-restore") {
					_ = ui.text_buffer_set(&app.workspace, "Studio session")
					app.profiles[0].enabled = false; app.profiles[1].enabled = true; app.profiles[2].enabled = true
					app.confirm_open = false
					_ = alicorn.interaction_after_frame_register(ctx.runtime, rawptr(app), restore_focus)
				}
				if ui.button(ctx, "Cancel", key="cancel-restore") {
					app.confirm_open = false
					_ = alicorn.interaction_after_frame_register(ctx.runtime, rawptr(app), restore_focus)
				}
			}
		}
		alicorn.modal_overlay_end(ctx)
	}
}

restore_focus :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	if app != nil && app.restore_opener != 0 { _ = alicorn.focus(rt, app.restore_opener) }
}

handle_key :: proc(app: ^App, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	if key == .Escape && app.confirm_open {
		app.confirm_open = false
		_ = alicorn.interaction_after_frame_register(rt, rawptr(app), restore_focus)
		return true
	}
	mono, mono_ok := alicorn.node_by_key(rt, ui.key_string("Mono"), .Button)
	stereo, stereo_ok := alicorn.node_by_key(rt, ui.key_string("Stereo"), .Button)
	focused := alicorn.focused_node(rt)
	if focused == mono && mono_ok && key == .Home { app.stereo = false; return true }
	if focused == stereo && stereo_ok && key == .End { app.stereo = true; return true }
	return false
}

main :: proc() {
	name, ok := ui.text_buffer("Studio session")
	if !ok { return }
	app := App{workspace=name, profiles={Profile{"Travel", false}, Profile{"Live", true}, Profile{"Studio", true}}, stereo=true}
	defer ui.text_buffer_destroy(&app.workspace)
	ui.run(&app, render, title="Preset Workbench", width=760, height=780, on_start=start_worker, on_wake=receive_completion, on_stop=stop_worker, render_overlays=render_overlays, on_key=handle_key)
}
