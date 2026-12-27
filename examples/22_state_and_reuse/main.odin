package main

// 22 · State and Reuse shows the update model in one program.
//
//   1. Handlers change App. Nothing here asks for an update.
//   2. Alicorn describes again and reuses every product that did not change.
//   3. --broken-cache adds one deliberate mistake, and the stale description
//      check names the line that shows old data.
//
// main_test.odin checks all three. README.md explains them.

import "core:fmt"
import "core:os"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

TRACK_COUNT :: 24

App :: struct {
	muted:            [TRACK_COUNT]bool,
	broken_cache:     bool,
	summary_revision: u64,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=20, gap=12) {
		ui.text(ctx, "22 · State and reuse", size=24)
		// The summary is described before the buttons that change it. It is
		// still current after a click, because ui.run describes again.
		if app.broken_cache { summary_with_broken_cache(app, ctx) } else { summary(app, ctx) }
		if ui.column(ctx, key="tracks", height=-1, grow=1, gap=8, overflow=.Scroll_Y, label="Tracks") {
			for &muted, index in app.muted { track_row(ctx, index, &muted) }
		}
	}
}

summary :: proc(app: ^App, ctx: ^ui.UI) {
	count := 0
	for muted in app.muted { if muted { count += 1 } }
	ui.text(ctx, fmt.tprintf("%d of %d tracks muted", count, TRACK_COUNT), key="muted-count")
}

track_row :: proc(ctx: ^ui.UI, index: int, muted: ^bool) {
	// Tracks never move here. For sortable rows, use the track ID instead.
	if ui.key_scope(ctx, u64(index+1)) {
		if ui.row(ctx, height=26, gap=10, align=.Baseline) {
			ui.text(ctx, fmt.tprintf("Track %02d", index+1), style=ui.layout_style(.Row, grow=1))
			label := fmt.tprintf("%s %02d", "Unmute" if muted^ else "Mute", index+1)
			if ui.button(ctx, label, width=100, height=26) {
				muted^ = !muted^
			}
		}
	}
}

// The deliberate mistake. A region reuses its content until its revision moves,
// and nothing here advances summary_revision when a track is muted.
summary_with_broken_cache :: proc(app: ^App, ctx: ^ui.UI) {
	region, reused := alicorn.region_begin(ctx, "summary", app.summary_revision)
	if region != 0 && !reused { summary(app, ctx) }
	alicorn.region_end(ctx, region, reused, 0)
}

main :: proc() {
	app := App{}
	for argument in os.args {
		if argument == "--broken-cache" { app.broken_cache = true }
	}
	ui.run(&app, render, title="Alicorn · State and Reuse", width=560, height=560)
}
