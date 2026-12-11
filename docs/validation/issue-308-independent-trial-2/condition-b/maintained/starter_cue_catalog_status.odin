package main

import "core:fmt"
import ui "alicorn:ui"

// The app owns the loading state and passes the last published take count.
cue_catalog_status :: proc(ctx: ^ui.UI, ready: bool, count: int) {
	if ui.panel(ctx, key="catalog-status-card", grow=1, padding=8, gap=4, label="catalog-status") {
		if ready {
			ui.text(ctx, fmt.tprintf("Library ready: %d takes", count), size=13)
			ui.text(ctx, "Available for this take", size=13)
		} else {
			ui.text(ctx, "Preparing take metadata…", size=13)
		}
	}
}
