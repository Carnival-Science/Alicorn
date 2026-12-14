#+build !js
package main

import "core:fmt"
import "core:os"
import "core:thread"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Archive_Work :: struct {
	worker: ^thread.Thread,
}

prepare_archive :: proc(app: ^App, rt: ^alicorn.Runtime, _: alicorn.Scheduled_Wake_Class) {
	app.work.worker = thread.create_and_start_with_data(rawptr(app), archive_worker, name="kiln-archive")
	if app.work.worker == nil {
		app.archive_state = .Unavailable
		alicorn.invalidate_root(rt, "archive worker unavailable")
	}
}

archive_worker :: proc(data: rawptr) {
	app := cast(^App)data
	fill_archive(&app.archive)
	ui.wake(app.waker)
}

adopt_archive :: proc(app: ^App, _: ui.Application_Context) {
	if app.work.worker == nil { return }
	// The join publishes the worker's writes before the render callback reads them.
	stop_archive(app)
	app.archive_state = .Ready
}

stop_archive :: proc(app: ^App) {
	if app.work.worker == nil { return }
	thread.join(app.work.worker)
	thread.destroy(app.work.worker)
	app.work.worker = nil
}

smoke_requested :: proc() -> bool {
	for arg in os.args[1:] {
		if arg == "--smoke" { return true }
	}
	return false
}

report_smoke_result :: proc(app: ^App) {
	if app.archive_state != .Ready || app.work.worker != nil || app.potter_ready {
		fmt.eprintln("Kiln Desk smoke failed: archive state", app.archive_state,
			"worker joined", app.work.worker == nil, "editor released", !app.potter_ready)
		os.exit(1)
	}
	fmt.printf("Kiln Desk smoke complete: %d firings, %s through %s; worker joined and editor released.\n",
		len(app.archive), string(app.archive[0][:]), string(app.archive[ARCHIVE_COUNT-1][:]))
}
