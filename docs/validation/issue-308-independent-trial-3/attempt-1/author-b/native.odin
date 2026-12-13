#+build !js
package main

import "base:runtime"
import "core:os"
import "core:sync"
import "core:thread"
import sdl "vendor:sdl3"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Platform_Work :: struct {
	worker: ^thread.Thread,
	mutex: sync.Mutex,
	finished: bool,
	watching_theme: bool,
}

platform_start :: proc(state: ^App) {
	state.dark = sdl.GetSystemTheme() == .DARK
	follow_theme := true
	for argument in os.args[1:] {
		switch argument {
		case "--dark":  state.dark = true; follow_theme = false
		case "--light": state.dark = false; follow_theme = false
		case "--large-text": state.text_scale = 1.5
		}
	}
	if follow_theme && state.waker.wake != nil {
		state.work.watching_theme = sdl.AddEventWatch(system_theme_changed, state)
	}
}

system_theme_changed :: proc "c" (data: rawptr, event: ^sdl.Event) -> bool {
	if event.type == .SYSTEM_THEME_CHANGED {
		context = runtime.default_context()
		state := cast(^App)data
		ui.wake(state.waker)
	}
	return true
}

platform_scheduled_wake :: proc(state: ^App, rt: ^alicorn.Runtime, class: alicorn.Scheduled_Wake_Class) {
	if class != .Frequent { return }
	state.work.worker = thread.create_and_start_with_data(state, archive_worker, name="kiln-archive")
	if state.work.worker == nil {
		state.archive_failed = true
		alicorn.invalidate_root(rt, "archive worker unavailable")
	}
}

archive_worker :: proc(data: rawptr) {
	state := cast(^App)data
	prepare_archive(&state.archive)
	sync.mutex_lock(&state.work.mutex)
	state.work.finished = true
	sync.mutex_unlock(&state.work.mutex)
	ui.wake(state.waker)
}

platform_wake :: proc(state: ^App, _: ui.Application_Context) {
	if state.work.watching_theme { state.dark = sdl.GetSystemTheme() == .DARK }
	sync.mutex_lock(&state.work.mutex)
	finished := state.work.finished
	state.work.finished = false
	sync.mutex_unlock(&state.work.mutex)
	if finished {
		join_archive_worker(state)
		state.archive_ready = true
	}
}

join_archive_worker :: proc(state: ^App) {
	if state.work.worker == nil { return }
	thread.join(state.work.worker)
	thread.destroy(state.work.worker)
	state.work.worker = nil
}

platform_stop :: proc(state: ^App) {
	if state.work.watching_theme {
		sdl.RemoveEventWatch(system_theme_changed, state)
		state.work.watching_theme = false
	}
	join_archive_worker(state)
}

main :: proc() {
	smoke := false
	for argument in os.args[1:] {
		if argument == "--smoke" { smoke = true }
	}
	ui.run(&app, render, title="Kiln Desk", width=920, height=690, smoke=smoke,
		render_overlays=render_overlays, on_initialize=initialize,
		on_services=store_services, on_start=start, on_after_frame=begin_archive_after_frame,
		on_scheduled_wake=platform_scheduled_wake, on_wake=platform_wake, on_stop=stop)
}
