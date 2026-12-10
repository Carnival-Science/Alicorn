package main

import "core:fmt"
import ui "alicorn:ui"

// The caller owns the loading state and passes the last published item count.
catalog_status :: proc(ctx: ^ui.UI, ready: bool, count: int) {
	if ui.panel(ctx, key="catalog-status", width=-1, padding=10, gap=3) {
		if ready {
			ui.text(ctx, fmt.tprintf("Presets ready: %d", count))
			ui.text(ctx, "Available for this session", size=18, style=ui.layout_style(width=-1))
		} else {
			ui.text(ctx, "Preparing presets…")
		}
	}
}
