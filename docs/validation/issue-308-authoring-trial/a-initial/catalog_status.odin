package main

import "core:fmt"
import ui "alicorn:ui"

// The caller owns the loading state and passes the last published item count.
catalog_status :: proc(ctx: ^ui.UI, ready: bool, count: int) {
	if ready {
		ui.text(ctx, fmt.tprintf("Presets ready: %d", count))
	} else {
		ui.text(ctx, "Preparing presets…")
	}
}
