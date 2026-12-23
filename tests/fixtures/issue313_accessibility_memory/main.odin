package main

// Native accessibility memory probe for issue #313. One small description node
// changes per tick while a stationary 1.4 MB semantic value is retained. Every
// tick therefore creates a new semantic revision and forces accessibility
// synchronization to snapshot the large value, mirroring a document editor
// typing into a large file. The process reports private committed bytes and
// the runtime's persistent-byte oracle before shutdown and after ui.run returns.

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import base_runtime "base:runtime"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

PROBE_DOCUMENT_BYTES :: 1_400_000
PROBE_DEFAULT_CYCLES :: 400

App :: struct {
	document: string,
	cycle: int,
	target_cycles: int,
	runtime: ^alicorn.Runtime,
	quit: alicorn.Hosted_Quit_Service,
	baseline_printed: bool,
	cycle_buffer: [32]byte,
	tick_calls: int,
	render_calls: int,
}

probe_report :: proc(stage: string, app: ^App) {
	persistent_live: i64
	if app != nil && app.runtime != nil {
		persistent_live = app.runtime.allocation_stats.persistent_requested_bytes_live
	}
	cycle := 0
	if app != nil { cycle = app.cycle }
	fmt.printfln(
		"issue313_probe stage=%s cycle=%d persistent_live=%d temp_used=%d temp_capacity=%d revision=%d a11y_updates=%d ticks=%d renders=%d",
		stage, cycle, persistent_live,
		base_runtime.global_default_temp_allocator_data.arena.total_used,
		base_runtime.global_default_temp_allocator_data.arena.total_capacity,
		app.runtime.semantic_revision,
		app.runtime.stats.accessibility_updates_submitted,
		app.tick_calls, app.render_calls,
	)
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	app.render_calls += 1
	if ui.column(ctx, grow=1, padding=16, gap=8, label="issue313-probe-root") {
		ui.text(ctx, "Document")
		_ = alicorn.semantic_description(ctx, .Status, "Document", value=app.document)
		ui.text(ctx, fmt.bprintf(app.cycle_buffer[:], "Cycle %d", app.cycle))
	}
}

initialize :: proc(app: ^App, rt: ^alicorn.Runtime) {
	app.runtime = rt
}

on_services :: proc(app: ^App, services: ui.UI_Host_Services) {
	app.quit = services.quit
}

on_tick :: proc(app: ^App, rt: ^alicorn.Runtime) {
	app.tick_calls += 1
	if !app.baseline_printed {
		app.baseline_printed = true
		probe_report("baseline", app)
	}
	if app.cycle >= app.target_cycles {
		probe_report("final", app)
		ui.ui_quit_request(app.quit)
		return
	}
	app.cycle += 1
	alicorn.invalidate_root(rt, "issue313 probe semantic revision")
}

main :: proc() {
	app := App{
		document=strings.repeat("x", PROBE_DOCUMENT_BYTES),
		target_cycles=PROBE_DEFAULT_CYCLES,
	}
	defer delete(app.document, context.allocator)
	for argument in os.args {
		if parsed, ok := strconv.parse_int(strings.trim_prefix(argument, "--cycles="));
		   ok && strings.has_prefix(argument, "--cycles=") && parsed > 0 {
			app.target_cycles = parsed
		}
	}
	ui.run(
		&app,
		render,
		title="Alicorn issue 313 accessibility memory probe",
		width=560,
		height=320,
		on_initialize=initialize,
		on_services=on_services,
		on_tick=on_tick,
	)
	probe_report("shutdown", &app)
}
