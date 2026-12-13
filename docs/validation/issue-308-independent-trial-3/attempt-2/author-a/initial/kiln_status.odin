package main

import "core:fmt"
import ui "alicorn:ui"

// The app owns the loading state and passes the number of prepared records.
kiln_status :: proc(ctx: ^ui.UI, ready: bool, count: int) {
	if ready {
		ui.text(ctx, fmt.tprintf("Archive ready: %d firings", count))
	} else {
		ui.text(ctx, "Preparing the firing archive…")
	}
}
