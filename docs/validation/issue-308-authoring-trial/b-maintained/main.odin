package main

import "core:fmt"
import "core:sync"
import "core:thread"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Profile :: enum { Studio, Travel, Live }
PROFILE_NAMES: [3]string = {"Studio", "Travel", "Live"}
PROFILE_KEYS: [3]u64 = {101, 102, 103}

App :: struct {
	workspace: ui.Text_Buffer,
	enabled: [3]bool,
	reversed: bool,
	stereo: bool,
	text_scale: f32,
	mono_node: alicorn.Node_ID,
	stereo_node: alicorn.Node_ID,
	menu_open: bool,
	confirm_open: bool,
	catalog_ready: bool,
	catalog_count: int,
	catalog_mutex: sync.Atomic_Mutex,
	catalog_thread: ^thread.Thread,
	waker: ui.Application_Waker,
	actions_node: alicorn.Node_ID,
}

profile_row :: proc(ctx: ^ui.UI, name: string, key: u64, enabled: ^bool) {
	if ui.row(ctx, key=ui.key_u64(key), gap=8, align=.Center) {
		ui.checkbox(ctx, name, enabled, key=ui.key_u64(key+1000))
	}
}

draw_profiles :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, key="profiles-panel", padding=14, gap=8, label="Profiles") {
		ui.text(ctx, "Profiles", size=18)
		if ui.column(ctx, key="profile-rows", gap=4) {
			order := [3]Profile{.Travel, .Live, .Studio}
			for offset in 0..<3 {
				profile := order[offset]
				if app.reversed { profile = order[2-offset] }
				i := int(profile)
				profile_row(ctx, PROFILE_NAMES[i], PROFILE_KEYS[i], &app.enabled[i])
			}
		}
		if ui.button(ctx, "Reverse profiles", key="reverse-profiles") { app.reversed = !app.reversed }
	}
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	text_scale := app.text_scale
	if text_scale <= 0 { text_scale = 1 }
	environment := alicorn.Style_Environment{text_scale=text_scale}
	scope := alicorn.style_environment_push(ctx, environment)
	if ui.column(ctx, key="workbench", grow=1, padding=12, gap=8) {
		region := alicorn.scroll_region_begin(ctx, key="workbench-scroll", content_height_auto=true,
			style=ui.layout_style(.Column, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, max_height=496, clip=true), axes=.Vertical)
		if region.id != 0 {
			if ui.column(ctx, key="workbench-content", gap=8) {
				ui.text(ctx, "Preset Workbench", size=24)
				_ = ui.text_field(ctx, "Workspace name", &app.workspace, key="workspace-name")
				draw_profiles(app, ctx)
				actions_node, actions_clicked := alicorn.button_ex(ctx, "Actions", key="actions")
				app.actions_node = actions_node
				if actions_clicked { app.menu_open = !app.menu_open }
				if app.menu_open {
					if ui.panel(ctx, key="actions-menu", padding=10, gap=6) {
						if ui.button(ctx, "Restore defaults", key="restore-defaults") { app.menu_open=false; app.confirm_open=true }
					}
				}
				if app.confirm_open {
					if ui.panel(ctx, key="confirm", padding=12, gap=8, label="Confirm restore defaults") {
						ui.text(ctx, "Restore the workspace name and enabled profiles?")
						if ui.row(ctx, gap=8) {
							if ui.button(ctx, "Confirm", key="confirm-restore") {
								_ = ui.text_buffer_set(&app.workspace, "Studio session")
								app.enabled = {true, false, true}
								app.confirm_open = false
							}
							if ui.button(ctx, "Cancel", key="cancel-restore") { app.confirm_open=false }
						}
					}
				}
				ui.text(ctx, "Monitoring")
				if ui.row(ctx, gap=8, label="Monitoring") {
					_ = alicorn.semantic_description(ctx, .Group, "Monitoring", description="Home selects Mono; End selects Stereo.", value=ifx(app.stereo, "Stereo", "Mono"))
					mono_node, mono_clicked := alicorn.button_begin(ctx, fmt.tprintf("Mono%s", ifx(app.stereo, " ✓", "")), key=ui.key_string("monitor-mono"), state=alicorn.Button_State{selected=!app.stereo}, variant=ifx_variant(!app.stereo))
					app.mono_node = mono_node
					alicorn.button_end(ctx)
					if mono_clicked { app.stereo=false }
					stereo_node, stereo_clicked := alicorn.button_begin(ctx, fmt.tprintf("Stereo%s", ifx(app.stereo, " ✓", "")), key=ui.key_string("monitor-stereo"), state=alicorn.Button_State{selected=app.stereo}, variant=ifx_variant(app.stereo))
					app.stereo_node = stereo_node
					alicorn.button_end(ctx)
					if stereo_clicked { app.stereo=true }
				}
				catalog_status(ctx, app.catalog_ready, app.catalog_count)
				if list, ok := ui.virtual_list(ctx, 1000, 28, key="presets", height=220, label="Presets catalog"); ok {
					for position in list.first..<list.last { ui.text(ctx, fmt.tprintf("Preset %04d", position+1), key=ui.key_u64(u64(position+1)), style=ui.layout_style(height=28)) }
				}
			}
			alicorn.scroll_region_end(ctx)
		}
	}
	alicorn.style_environment_pop(ctx, scope)
}

ifx :: proc(condition: bool, yes, no: string) -> string { if condition { return yes }; return no }

ifx_variant :: proc(selected: bool) -> alicorn.Button_Variant { if selected { return .Primary }; return .Default }

catalog_worker :: proc(t: ^thread.Thread) {
	app := cast(^App)t.data
	count := 0
	for i in 1..=1000 { count += i > 0 ? 1 : 0 }
	if sync.guard(&app.catalog_mutex) { app.catalog_count = count }
	ui.wake(app.waker)
}

on_start :: proc(app: ^App, waker: ui.Application_Waker) {
	app.waker = waker
	app.catalog_thread = thread.create(catalog_worker, name="preset-catalog")
	app.catalog_thread.data = rawptr(app)
	thread.start(app.catalog_thread)
}

on_wake :: proc(app: ^App, _ctx: ui.Application_Context) {
	if sync.guard(&app.catalog_mutex) { app.catalog_ready = app.catalog_count == 1000 }
}

on_key :: proc(app: ^App, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	if key == .Home && (rt.focused == app.mono_node || rt.focused == app.stereo_node) {
		app.stereo = false
		return true
	}
	if key == .End && (rt.focused == app.mono_node || rt.focused == app.stereo_node) {
		app.stereo = true
		return true
	}
	if key == .Escape && (app.menu_open || app.confirm_open) {
		app.menu_open = false
		app.confirm_open = false
		if app.actions_node != 0 { _ = alicorn.focus(rt, app.actions_node) }
		return true
	}
	return false
}

on_stop :: proc(app: ^App) {
	if app.catalog_thread != nil {
		thread.join(app.catalog_thread)
		thread.destroy(app.catalog_thread)
		app.catalog_thread = nil
	}
}

main :: proc() {
	name, ok := ui.text_buffer("Studio session")
	if !ok { return }
	app := App{workspace=name, enabled={true, false, true}, text_scale=1}
	defer ui.text_buffer_destroy(&app.workspace)
	ui.run(&app, render, title="Preset Workbench", width=760, height=780, on_key=on_key, on_start=on_start, on_wake=on_wake, on_stop=on_stop)
}
