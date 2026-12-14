#+build !js
package main

import "base:runtime"
import "core:os"
import "core:sync"
import "core:thread"
import sdl "vendor:sdl3"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Archive_Work :: struct {
	scheduler: ui.UI_Scheduler,
	worker:    ^thread.Thread,
	mutex:     sync.Mutex,
	complete:  bool,
	watching:  bool,
}

receive_services :: proc(state: ^App, services: ui.UI_Host_Services) {
	state.work.scheduler = services.scheduler
}

read_launch_options :: proc(state: ^App) -> (smoke: bool) {
	for arg in os.args[1:] {
		if arg == "--large-text" { state.text_scale = 1.5 }
		if arg == "--smoke" { smoke = true }
	}
	return
}

start_platform :: proc(state: ^App) {
	state.dark = sdl.GetSystemTheme() == .DARK
	state.work.watching = sdl.AddEventWatch(theme_event, state)
}

theme_event :: proc "c" (data: rawptr, event: ^sdl.Event) -> bool {
	if event.type == .SYSTEM_THEME_CHANGED {
		context = runtime.default_context()
		ui.wake((cast(^App)data).waker)
	}
	return true
}

start_archive :: proc(state: ^App) -> bool {
	return ui.ui_schedule_after(state.work.scheduler, .Frequent, 80_000_000)
}

scheduled_wake :: proc(state: ^App, rt: ^alicorn.Runtime, _: alicorn.Scheduled_Wake_Class) {
	if state.archive != .Preparing { return }

	// Initial description runs before the native window is shown. Wait until
	// the shown window has submitted that description before starting work.
	if alicorn.frame_stats_snapshot(rt).gpu_submits == 0 {
		if start_archive(state) { return }
	} else {
		state.work.worker = thread.create_and_start_with_data(state, archive_worker, name="kiln-archive")
		if state.work.worker != nil { return }
	}

	state.archive = .Unavailable
	alicorn.invalidate_root(rt, "archive preparation could not start")
}

archive_worker :: proc(data: rawptr) {
	state := cast(^App)data
	prepare_archive(state.firings[:])
	sync.mutex_lock(&state.work.mutex)
	state.work.complete = true
	sync.mutex_unlock(&state.work.mutex)
	ui.wake(state.waker)
}

receive_wake :: proc(state: ^App, _: ui.Application_Context) {
	state.dark = sdl.GetSystemTheme() == .DARK
	sync.mutex_lock(&state.work.mutex)
	complete := state.work.complete
	state.work.complete = false
	sync.mutex_unlock(&state.work.mutex)
	if complete {
		join_worker(state)
		state.archive = .Ready
	}
}

join_worker :: proc(state: ^App) {
	if state.work.worker != nil {
		thread.join(state.work.worker)
		thread.destroy(state.work.worker)
		state.work.worker = nil
	}
}

stop_platform :: proc(state: ^App) {
	if state.work.watching { sdl.RemoveEventWatch(theme_event, state) }
	if state.archive == .Preparing { _ = ui.ui_cancel_scheduled_wake(state.work.scheduler, .Frequent) }
	join_worker(state)
}
