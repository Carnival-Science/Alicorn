#+build !js
package main

import "core:sync"
import "core:thread"
import ui "alicorn:ui"

Archive_Worker :: struct {
	thread: ^thread.Thread,
	mutex: sync.Mutex,
	finished: bool,
}

begin_archive_work :: proc(archive: ^Archive) {
	archive.worker.thread = thread.create_and_start_with_data(archive, archive_worker, name="firing archive")
	if archive.worker.thread == nil {
		archive.failed = true
		ui.wake(archive.waker)
	}
}

archive_worker :: proc(data: rawptr) {
	archive := cast(^Archive)data
	prepare_firings(&archive.records)
	sync.mutex_lock(&archive.worker.mutex)
	archive.worker.finished = true
	sync.mutex_unlock(&archive.worker.mutex)
	ui.wake(archive.waker)
}

archive_work_finished :: proc(archive: ^Archive) -> bool {
	sync.mutex_lock(&archive.worker.mutex)
	defer sync.mutex_unlock(&archive.worker.mutex)
	return archive.worker.finished
}

join_archive_worker :: proc(archive: ^Archive) {
	if archive.worker.thread == nil { return }
	thread.join(archive.worker.thread)
	thread.destroy(archive.worker.thread)
	archive.worker.thread = nil
}
