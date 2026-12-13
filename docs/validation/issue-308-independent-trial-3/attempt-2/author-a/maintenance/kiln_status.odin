package main

import "core:fmt"
import ui "alicorn:ui"

// The app owns the loading state and passes the number of prepared records.
kiln_status :: proc(ctx: ^ui.UI, ready: bool, count: int) {
	if ready {
		ui.text(ctx, fmt.tprintf("Archive ready: %d firings", count), text_style={overflow=.Wrap})
		ui.text(ctx, "The kiln is free tonight", text_style={overflow=.Wrap})
	} else {
		ui.text(ctx, "Preparing the firing archive…", text_style={overflow=.Wrap})
	}
}
