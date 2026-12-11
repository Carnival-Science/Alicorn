#+build !js

package main

import "core:thread"
import "core:sync"
import ui "alicorn:ui"

prepare_catalog :: proc(data: rawptr) {
	state := cast(^App)data
	checksum: u64 = 0
	for i in 1..=1000 { checksum += u64(i*i) }
	state.prepared_count = 1000
	state.prepared_checksum = checksum
	sync.atomic_store(&state.ready, u32(1))
	ui.wake(state.waker)
}

start_catalog :: proc(state: ^App, waker: ui.Application_Waker) {
	state.waker = waker
	state.worker = thread.create_and_start_with_data(rawptr(state), prepare_catalog, name="cue-catalog")
}

stop_catalog :: proc(state: ^App) {
	if state.worker != nil { thread.join(state.worker); thread.destroy(state.worker); state.worker = nil }
}
