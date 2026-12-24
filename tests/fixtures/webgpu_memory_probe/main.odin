#+build !js

package webgpu_memory_probe

// Issue #292 memory probe: opens the ordinary hosted WebGPU path, describes a
// fixed number of frames of either an empty window or the shared
// scratchpad_scene, signals readiness through a file, and holds the settled
// process so an external sampler can read private and GPU dedicated memory.
// The same source builds against master and the optimization branch.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import alicorn "alicorn:runtime"
import scratchpad "alicorn:benchmarks/scratchpad_scene"
import ui "alicorn:ui"
import webgpu "alicorn:ui/webgpu"

Probe_Scene :: enum { Empty, Scratchpad }

Probe_App :: struct {
	scene_kind: Probe_Scene,
	scene: scratchpad.Scene,
	scene_initialized: bool,
	rt: ^alicorn.Runtime,
	allocator: runtime.Allocator,
	frames: int,
	rendered: int,
	hold_ms: int,
	ready_file: string,
	scheduler: ui.UI_Scheduler,
	quit: alicorn.Hosted_Quit_Service,
	armed: bool,
	reported: bool,
}

probe_render :: proc(app: ^Probe_App, ctx: ^ui.UI) {
	switch app.scene_kind {
	case .Empty:
	case .Scratchpad:
		scratchpad.scene_describe(&app.scene, ctx)
	}
}

probe_initialize :: proc(app: ^Probe_App, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	app.rt = rt
	if app.scene_kind != .Scratchpad { return }
	if !scratchpad.scene_init(&app.scene, .Idle, app.allocator) {
		fmt.eprintln("[webgpu-memory-probe] scratchpad scene initialization failed")
		return
	}
	app.scene_initialized = true
	if !scratchpad.register_theme(&app.scene, rt) {
		fmt.eprintln("[webgpu-memory-probe] scratchpad theme registration failed")
	}
}

probe_services :: proc(app: ^Probe_App, services: ui.UI_Host_Services) {
	app.scheduler = services.scheduler
	app.quit = services.quit
}

probe_after_frame :: proc(app: ^Probe_App, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	app.rendered += 1
	if app.rendered < app.frames {
		alicorn.invalidate_root(rt, "webgpu memory probe next frame")
		return
	}
	if app.armed { return }
	app.armed = ui.ui_schedule_after(app.scheduler, .Frequent, 250_000_000)
	if !app.armed {
		app.reported = true
		if len(app.ready_file) > 0 {
			_ = os.write_entire_file_from_bytes(app.ready_file, transmute([]u8)string("ready\n"))
		}
		fmt.printf("[webgpu-memory-probe] ready scene=%v frames=%d\n", app.scene_kind, app.rendered)
		ui.ui_quit_request(app.quit)
	}
}

probe_scheduled_wake :: proc(app: ^Probe_App, _: ui.Application_Context, _class: ui.UI_Scheduled_Wake_Class) {
	if !app.armed || app.reported { return }
	app.reported = true
	if len(app.ready_file) > 0 {
		_ = os.write_entire_file_from_bytes(app.ready_file, transmute([]u8)string("ready\n"))
	}
	fmt.printf("[webgpu-memory-probe] ready scene=%v frames=%d\n", app.scene_kind, app.rendered)
	if app.hold_ms > 0 {
		time.sleep(time.Duration(app.hold_ms)*time.Millisecond)
	}
	ui.ui_quit_request(app.quit)
}

probe_stop :: proc(app: ^Probe_App) {
	if app.scene_initialized {
		scratchpad.scene_destroy(&app.scene)
		app.scene_initialized = false
	}
}

parse_arg_string :: proc(prefix: string) -> string {
	for argument in os.args {
		if strings.has_prefix(argument, prefix) {
			return strings.trim_prefix(argument, prefix)
		}
	}
	return ""
}

parse_arg_int :: proc(prefix: string, default_value: int) -> int {
	for argument in os.args {
		if !strings.has_prefix(argument, prefix) { continue }
		if value, ok := strconv.parse_int(strings.trim_prefix(argument, prefix)); ok { return value }
	}
	return default_value
}

main :: proc() {
	app := new(Probe_App, context.allocator)
	if app == nil { os.exit(1) }
	app.allocator = context.allocator
	scene_arg := parse_arg_string("--scene=")
	switch scene_arg {
	case "", "empty": app.scene_kind = .Empty
	case "scratchpad": app.scene_kind = .Scratchpad
	case:
		fmt.eprintln("[webgpu-memory-probe] unknown --scene (empty|scratchpad)")
		os.exit(2)
	}
	app.frames = parse_arg_int("--frames=", 3)
	if app.frames < 1 { app.frames = 3 }
	app.hold_ms = parse_arg_int("--hold-ms=", 1500)
	app.ready_file = parse_arg_string("--ready-file=")
	webgpu.run(
		app,
		ui.Program(Probe_App){
			render=probe_render, on_initialize=probe_initialize, on_services=probe_services, on_after_frame=probe_after_frame, on_scheduled_wake=probe_scheduled_wake, on_stop=probe_stop,
		},
		title="Alicorn WebGPU memory probe",
		width=960,
		height=640,
	)
}
