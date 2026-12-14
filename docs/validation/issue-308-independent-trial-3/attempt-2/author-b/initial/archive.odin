package main

import rt "alicorn:runtime"
import ui "alicorn:ui"

ARCHIVE_COUNT :: 2500
ARCHIVE_SEMANTICS :: u64(0x4B494C4E41524348)
Firing :: [len("Firing 0001")]u8

Archive :: struct {
	records: [ARCHIVE_COUNT]Firing,
	waker: ui.Application_Waker,
	scheduler: ui.UI_Scheduler,
	worker: Archive_Worker,
	queued, scheduled, ready, failed: bool,
}

prepare_firings :: proc(records: ^[ARCHIVE_COUNT]Firing) {
	for &record, index in records {
		copy(record[:], "Firing 0000")
		value := index + 1
		for digit := len(record)-1; digit >= len("Firing "); digit -= 1 {
			record[digit] = '0' + u8(value % 10)
			value /= 10
		}
	}
}

queue_archive :: proc(data: rawptr, _: ^rt.Runtime) {
	app := cast(^App)data
	// A single deadline gives the presented loading frame time to become usable.
	app.archive.scheduled = ui.ui_schedule_after(app.archive.scheduler, .Frequent, 60_000_000)
	if !app.archive.scheduled {
		app.archive.failed = true
		ui.wake(app.archive.waker)
	}
}

archive_deadline :: proc(app: ^App, _: ^rt.Runtime, _: rt.Scheduled_Wake_Class) {
	app.archive.scheduled = false
	begin_archive_work(&app.archive)
}

adopt_archive :: proc(app: ^App, _: ui.Application_Context) {
	if !app.archive.ready && archive_work_finished(&app.archive) {
		join_archive_worker(&app.archive)
		app.archive.ready = true
	}
}

when ODIN_OS == .JS {
	Archive_Worker :: struct { finished: bool }

	begin_archive_work :: proc(archive: ^Archive) {
		prepare_firings(&archive.records)
		archive.worker.finished = true
		ui.wake(archive.waker)
	}

	archive_work_finished :: proc(archive: ^Archive) -> bool {
		return archive.worker.finished
	}

	join_archive_worker :: proc(_: ^Archive) {}
}

render_archive :: proc(app: ^App, ctx: ^ui.UI, width, height, text_scale: f32) {
	if ui.panel(ctx, width=width, height=height, padding=16, gap=10, radius=12) {
		section_title(ctx, "Firing archive")
		if app.archive.failed {
			ui.text(ctx, "The firing archive could not be prepared.", text_style={overflow=.Wrap})
		} else {
			kiln_status(ctx, app.archive.ready, len(app.archive.records))
		}
		if !app.archive.ready { return }

		row_height := max(31, 23*text_scale)
		if list, ok := ui.virtual_list(ctx, len(app.archive.records), row_height,
			key="firings", label="Firing archive records", focusable=true); ok {
			collection := rt.semantic_collection_begin(ctx, list.scroll.id,
				{namespace=ARCHIVE_SEMANTICS, value=1}, .List, "Firing archive records",
				len(app.archive.records), realized_first=u64(list.first), realized_last=u64(list.last))
			for index in list.first..<list.last {
				if ui.row(ctx, key=ui.key_u64(u64(index+1)), height=row_height, align=.Center, padding=3) {
					label := string(app.archive.records[index][:])
					_ = rt.semantic_collection_item(ctx, collection, u64(index), {
						id={namespace=ARCHIVE_SEMANTICS, value=u64(index)+2}, role=.List_Item, label=label,
					})
					ui.text(ctx, label, font=.Monospace, decorative=true)
				}
			}
		}
	}
}
