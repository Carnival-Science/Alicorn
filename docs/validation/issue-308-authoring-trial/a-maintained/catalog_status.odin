package main

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// The caller owns the loading state and passes the last published item count.
catalog_status :: proc(ctx: ^ui.UI, ready: bool, count: int) {
	if ui.panel(ctx, padding=10, gap=4, label="Catalog status") {
		if ready {
			ui.text(ctx, fmt.tprintf("Presets ready: %d", count))
			ui.text(ctx, "Available for this session", text_style=alicorn.Text_Style{overflow=.Wrap})
		} else {
			ui.text(ctx, "Preparing presets…")
		}
	}
}
