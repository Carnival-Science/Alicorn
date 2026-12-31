package main

// Two real windows showing one App (#317). A second thread clicks in one window
// while the other sleeps, then reads what each last described. It opens windows
// and exits nonzero if either shows an old value.
//
//	-define:SHARED_WINDOWS_WEBGPU=true   uses the default SDL3/WebGPU host;
//	                                     otherwise the SDL_GPU host is explicit

import "core:fmt"
import "core:os"
import "core:sync"
import "core:thread"
import "core:time"
import ui "alicorn:ui"
import "vendor:sdl3"

WEBGPU :: #config(SHARED_WINDOWS_WEBGPU, false)

Window :: struct {
	app:       ^App,
	shown:     int, // the count this window last described
	passes:    int,
	wakes:     int,
	stopped:   bool,
}

App :: struct {
	main, second: Window,
	count:        int,
	background:   int,
	waker:        ui.Application_Waker,
	driver:       ^thread.Thread,
	failed:       bool,
}

render_window :: proc(window: ^Window, ctx: ^ui.UI, name: string) {
	app := window.app
	if ui.column(ctx, padding=20, gap=10) {
		ui.text(ctx, fmt.tprintf("%s shows %d", name, app.count))
		// Wide and tall, so the driver needs no layout to hit it.
		if ui.button(ctx, "Add one", height=200) { app.count += 1 }
	}
	sync.atomic_add(&window.passes, 1)
	sync.atomic_store(&window.shown, app.count)
}

main_render :: proc(app: ^App, ctx: ^ui.UI) {
	render_window(&app.main, ctx, "Main")
}

second_render :: proc(window: ^Window, ctx: ^ui.UI) { render_window(window, ctx, "Second") }

start :: proc(app: ^App, ctx: ui.Application_Context) {
	app.waker = ui.waker(ctx)
	_ = ui.open_window(ctx, &app.second, ui.Program(Window){
		render=second_render,
		on_stop=proc(window: ^Window) { window.stopped = true; window.app.count += 100 },
	}, title="Second", width=360, height=300)
	app.driver = thread.create_and_start_with_poly_data(app, drive)
}

on_wake :: proc(app: ^App, ctx: ui.Application_Context) { app.count += 1 }

main :: proc() {
	app: App
	app.main.app, app.second.app = &app, &app
	program := ui.Program(App){render=main_render, on_start=start, on_wake=on_wake}
	when WEBGPU {
		ui.run(&app, program, title="Main", width=360, height=300)
	} else {
		ui.run_sdl_gpu(&app, program, title="Main", width=360, height=300)
	}
	thread.destroy(app.driver)
	if app.failed { os.exit(1) }
}

// ---------------------------------------------------------------------------
// The driver

SETTLE :: 400*time.Millisecond

window_ids :: proc() -> (main, second: sdl3.WindowID) {
	count: i32
	windows := sdl3.GetWindows(&count)
	defer sdl3.free(windows)
	for index in 0..<count {
		title := string(sdl3.GetWindowTitle(windows[index]))
		switch title {
		case "Main": main = sdl3.GetWindowID(windows[index])
		case "Second": second = sdl3.GetWindowID(windows[index])
		}
	}
	return
}

move :: proc(id: sdl3.WindowID, x: f32) {
	event: sdl3.Event
	event.motion = {type=.MOUSE_MOTION, timestamp=sdl3.GetTicksNS(), windowID=id, x=x, y=150}
	_ = sdl3.PushEvent(&event)
}

click :: proc(id: sdl3.WindowID) {
	move(id, 180)
	for down in ([2]bool{true, false}) {
		event: sdl3.Event
		event.button = {type=.MOUSE_BUTTON_DOWN if down else .MOUSE_BUTTON_UP, timestamp=sdl3.GetTicksNS(),
			windowID=id, button=sdl3.BUTTON_LEFT, down=down, clicks=1, x=180, y=150}
		_ = sdl3.PushEvent(&event)
		time.sleep(20*time.Millisecond)
	}
}

drive :: proc(app: ^App) {
	main_id, second_id: sdl3.WindowID
	for _ in 0..<100 {
		time.sleep(50*time.Millisecond)
		main_id, second_id = window_ids()
		if main_id != 0 && second_id != 0 && sync.atomic_load(&app.second.passes) > 0 { break }
	}
	time.sleep(SETTLE*2)
	// The two windows' own wakes and events are over before each step begins.
	main_before, second_before: int
	begin :: proc(app: ^App, main_before, second_before: ^int) {
		main_before^, second_before^ = sync.atomic_load(&app.main.passes), sync.atomic_load(&app.second.passes)
	}
	report :: proc(app: ^App, step: string, main_before, second_before: int) {
		time.sleep(SETTLE)
		main_shown, second_shown := sync.atomic_load(&app.main.shown), sync.atomic_load(&app.second.shown)
		stale := main_shown != app.count || (!app.second.stopped && second_shown != app.count)
		if stale { app.failed = true }
		fmt.printfln("%-28s %s  count=%d main=%d second=%d  descriptions main=%d second=%d", step, "STALE" if stale else "ok",
			app.count, main_shown, second_shown, sync.atomic_load(&app.main.passes)-main_before, sync.atomic_load(&app.second.passes)-second_before)
	}
	begin(app, &main_before, &second_before); report(app, "idle", main_before, second_before)
	begin(app, &main_before, &second_before); click(main_id); report(app, "click in main", main_before, second_before)
	begin(app, &main_before, &second_before); click(second_id); report(app, "click in second", main_before, second_before)
	begin(app, &main_before, &second_before); ui.wake(app.waker); report(app, "background wake", main_before, second_before)
	begin(app, &main_before, &second_before)
	for index in 0..<50 { move(second_id, 100+f32(index)); time.sleep(8*time.Millisecond) }
	report(app, "50 pointer moves in second", main_before, second_before)
	begin(app, &main_before, &second_before)
	event: sdl3.Event
	event.window = {type=.WINDOW_CLOSE_REQUESTED, timestamp=sdl3.GetTicksNS(), windowID=second_id}
	_ = sdl3.PushEvent(&event)
	report(app, "second window closes", main_before, second_before)
	if !app.second.stopped { fmt.println("second window did not close"); app.failed = true }
	event = {}
	event.quit = {type=.QUIT, timestamp=sdl3.GetTicksNS()}
	_ = sdl3.PushEvent(&event)
}
