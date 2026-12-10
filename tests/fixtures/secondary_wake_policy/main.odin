package main

// Secondary-window wake-policy acceptance fixture (#304).
//
// One primary window and one tool window own independent Runtimes. A producer
// thread plays the part of an application worker and requests wakes for one
// window at a time through that window's own waker. on_wake adopts a value and
// never invalidates, so a description can only follow from wake_update_policy.
//
// For every phase and window the fixture prints three counts separately:
//   requests   host.application_wake calls the producer made for that window
//   callbacks  on_wake invocations in that window (one per delivered SDL event)
//   builds     descriptions built by that window's Runtime
//
// Run: tools/secondary_wake_policy.ps1 [-Explicit | -Manual]

import "core:fmt"
import "core:os"
import "core:sync"
import "core:thread"
import "core:time"
import alicorn "../../../runtime"
import host "../../../native/sdl_gpu"
import ui "alicorn:ui"

Window_State :: struct {
	shared:    ^Shared,
	is_tool:   bool,
	name:      string,
	services:  host.Application_Services,
	waker:     host.Application_Waker,
	pending:   u64,
	shown:     u64,
	requests:  u64,
	callbacks: u64,
	builds:    u64,
	started:   u32,
}

Shared :: struct {
	primary:  Window_State,
	tool:     Window_State,
	producer: ^thread.Thread,
	quit:     u32,
	manual:   bool,
	explicit: bool,
}

wake_build :: proc(state: rawptr, rt: ^alicorn.Runtime, w, h: int, dpi: f32) -> alicorn.Node_ID {
	app := cast(^Window_State)state
	ctx, should_build := alicorn.begin_frame(rt)
	if !should_build { return 0 }
	sync.atomic_add(&app.builds, 1)
	root := alicorn.container_begin(&ctx, .Root, label="wake-policy-root", style=alicorn.layout_style(grow=1))
	if ui.column(&ctx, grow=1, padding=20, gap=8) {
		ui.text(&ctx, fmt.tprintf("%s window · result=[%d]", app.name, app.shown), size=22)
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return root
}

wake_services :: proc(state: rawptr, services: host.Application_Services) {
	(cast(^Window_State)state).services = services
}

wake_start :: proc(state: rawptr, waker: host.Application_Waker) {
	app := cast(^Window_State)state
	app.waker = waker
	sync.atomic_store(&app.started, 1)
	if app.is_tool { return }
	// Primary: open the tool window, then start the producer.
	tool_app := wake_application(app.shared, &app.shared.tool, "Alicorn wake policy · tool", 520, 360)
	description := host.Application_Window_Description{application=tool_app, width=520, height=360}
	if !host.application_open_window(app.services.windows, description) {
		fmt.eprintln("wake-policy fixture: the tool window could not be opened")
		os.exit(1)
	}
	app.shared.producer = thread.create_and_start_with_data(rawptr(app.shared), wake_producer, name="wake-policy-producer")
}

// on_wake adopts the published value and returns. It never invalidates.
wake_callback :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Window_State)state
	sync.atomic_add(&app.callbacks, 1)
	app.shown = sync.atomic_load(&app.pending)
	if app.shared.manual { alicorn.invalidate_root(rt, "wake-policy fixture manual adoption") }
	if !app.is_tool && sync.atomic_load(&app.shared.quit) != 0 {
		host.application_request_quit(app.services.quit)
	}
}

wake_stop :: proc(state: rawptr) {
	app := cast(^Window_State)state
	if !app.is_tool && app.shared.producer != nil {
		thread.join(app.shared.producer)
		thread.destroy(app.shared.producer)
		app.shared.producer = nil
	}
}

wake_application :: proc(shared: ^Shared, window: ^Window_State, title: string, width, height: int) -> host.Application {
	window.shared = shared
	policy: host.Application_Wake_Update_Policy = .Explicit if shared.explicit else .Invalidate_Root
	return host.Application{
		state=rawptr(window), title=title, width=width, height=height,
		build=wake_build, on_services=wake_services, on_start=wake_start,
		on_wake=wake_callback, on_stop=wake_stop, wake_update_policy=policy,
	}
}

Counts :: struct { requests, callbacks, builds: u64 }

snapshot :: proc(w: ^Window_State) -> Counts {
	return Counts{sync.atomic_load(&w.requests), sync.atomic_load(&w.callbacks), sync.atomic_load(&w.builds)}
}

request_wakes :: proc(w: ^Window_State, value: u64, count: int) {
	sync.atomic_store(&w.pending, value)
	for _ in 0..<count {
		sync.atomic_add(&w.requests, 1)
		host.application_wake(w.waker)
	}
}

wake_producer :: proc(data: rawptr) {
	shared := cast(^Shared)data
	primary, tool := &shared.primary, &shared.tool
	deadline := time.tick_now()
	for sync.atomic_load(&tool.started) == 0 || sync.atomic_load(&primary.builds) == 0 || sync.atomic_load(&tool.builds) == 0 {
		if time.tick_since(deadline) > 15 * time.Second {
			fmt.eprintln("wake-policy fixture: windows did not start")
			os.exit(1)
		}
		time.sleep(20 * time.Millisecond)
	}
	variant := "Explicit" if shared.explicit else "Invalidate_Root"
	if shared.manual { variant = "Explicit+manual_invalidate" }
	phase :: proc(shared: ^Shared, variant, name: string, run: proc(shared: ^Shared)) {
		before_p, before_t := snapshot(&shared.primary), snapshot(&shared.tool)
		run(shared)
		time.sleep(600 * time.Millisecond)
		after_p, after_t := snapshot(&shared.primary), snapshot(&shared.tool)
		fmt.printfln("WAKE_WINDOWS policy=%s phase=%q primary requests=%d callbacks=%d builds=%d tool requests=%d callbacks=%d builds=%d shown_primary=%d shown_tool=%d",
			variant, name,
			after_p.requests-before_p.requests, after_p.callbacks-before_p.callbacks, after_p.builds-before_p.builds,
			after_t.requests-before_t.requests, after_t.callbacks-before_t.callbacks, after_t.builds-before_t.builds,
			shared.primary.shown, shared.tool.shown)
	}
	time.sleep(700 * time.Millisecond)
	phase(shared, variant, "settled (no wake)", proc(_: ^Shared) {})
	phase(shared, variant, "primary: 1 request", proc(s: ^Shared) { request_wakes(&s.primary, 1, 1) })
	phase(shared, variant, "tool: 1 request", proc(s: ^Shared) { request_wakes(&s.tool, 2, 1) })
	phase(shared, variant, "primary: burst of 5", proc(s: ^Shared) { request_wakes(&s.primary, 3, 5) })
	phase(shared, variant, "tool: burst of 5", proc(s: ^Shared) { request_wakes(&s.tool, 4, 5) })
	phase(shared, variant, "idle 1.5 s", proc(_: ^Shared) { time.sleep(1500 * time.Millisecond) })
	sync.atomic_store(&shared.quit, 1)
	host.application_wake(primary.waker)
}

main :: proc() {
	shared := new(Shared)
	for argument in os.args { if argument == "--explicit" { shared.explicit = true }; if argument == "--manual" { shared.explicit, shared.manual = true, true } }
	shared.primary = Window_State{name="Primary"}
	shared.tool = Window_State{name="Tool", is_tool=true}
	host.Run(wake_application(shared, &shared.primary, "Alicorn wake policy", 520, 360))
}
