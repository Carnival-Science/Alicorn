package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

ARCHIVE_COUNT :: 2500
Firing :: [11]byte
Archive_State :: enum { Preparing, Ready, Unavailable }

fill_archive :: proc(records: ^[ARCHIVE_COUNT]Firing) {
	for &record, index in records {
		copy(record[:], "Firing ")
		number := index+1
		for digit := len(record)-1; digit >= 7; digit -= 1 {
			record[digit] = '0' + byte(number%10)
			number /= 10
		}
	}
}

schedule_archive :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	// One deadline gives the first frame a chance to present before work starts.
	if !ui.ui_schedule_after(app.scheduler, .Frequent, 150_000_000) {
		app.archive_state = .Unavailable
		alicorn.invalidate_root(rt, "archive scheduler unavailable")
	}
}

render_archive_status :: proc(app: ^App, ctx: ^ui.UI) {
	if app.archive_state == .Unavailable {
		ui.text(ctx, "The firing archive could not be prepared.", text_style={overflow=.Wrap})
	} else {
		kiln_status(ctx, app.archive_state == .Ready, ARCHIVE_COUNT)
	}
}

render_archive :: proc(app: ^App, ctx: ^ui.UI, narrow: bool, grow, height: f32) {
	if ui.panel(ctx, key="archive-card", grow=grow, padding=16, gap=10, radius=12,
		fill=alicorn.style_color(ctx, .Surface)) {
		ui.text(ctx, "Firing archive", size=22,
			text_style={font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})

		if !narrow { render_archive_status(app, ctx) }

		if app.archive_state != .Ready { return }
		row_height := control_height(ctx, 38)
		if list, ok := ui.virtual_list(ctx, len(app.archive), row_height=row_height,
			height=height, grow=0, key="firings", label="Firing records", focusable=true); ok {
			for index in list.first..<list.last {
				fill_role: alicorn.Style_Color_Role = .Surface if index%2 != 0 else .Subtle_Surface
				if ui.panel(ctx, key=ui.key_u64(u64(index+1)), height=row_height,
					padding=7, radius=4, fill=alicorn.style_color(ctx, fill_role)) {
					ui.text(ctx, string(app.archive[index][:]), size=15, font=.Monospace)
				}
			}
		}
	}
}

when ODIN_OS == .JS {
	Archive_Work :: struct { pending: bool }

	prepare_archive :: proc(app: ^App, _: ^alicorn.Runtime, _: alicorn.Scheduled_Wake_Class) {
		fill_archive(&app.archive)
		app.work.pending = true
		ui.wake(app.waker)
	}

	adopt_archive :: proc(app: ^App, _: ui.Application_Context) {
		if !app.work.pending { return }
		app.work.pending = false
		app.archive_state = .Ready
	}

	stop_archive :: proc(app: ^App) { app.work.pending = false }
}
