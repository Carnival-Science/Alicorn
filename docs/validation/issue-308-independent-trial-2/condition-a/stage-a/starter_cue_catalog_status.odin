package main

import "core:fmt"
import ui "alicorn:ui"

// The app owns the loading state and passes the last published take count.
cue_catalog_status :: proc(ctx: ^ui.UI, ready: bool, count: int) {
	if ready {
		ui.text(ctx, fmt.tprintf("Library ready: %d takes", count))
	} else {
		ui.text(ctx, "Preparing take metadata…")
	}
}
