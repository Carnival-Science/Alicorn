#+build js

package main

import "core:sync"
import ui "alicorn:ui"

start_catalog :: proc(state: ^App, waker: ui.Application_Waker) {
	// Browsers run this package on one owner thread; finish the small catalog
	// operation there instead of introducing an unsupported worker thread.
	_ = waker
	checksum: u64 = 0
	for i in 1..=1000 { checksum += u64(i*i) }
	state.prepared_count = 1000
	state.prepared_checksum = checksum
	sync.atomic_store(&state.ready, u32(1))
}

stop_catalog :: proc(state: ^App) { _ = state }
