package main

import "core:fmt"
import a "alicorn:runtime"
import ui "alicorn:ui"

// Display-backed fixture: drag the button outside its panel, then release.
// The counters make terminal delivery and duplicate cancellation visible.
App :: struct {
	down, moves, up, cancel: int,
	claimed: bool,
	x, y: f32,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ink := a.Color{0.02, 0.03, 0.05, 1}
		ui.text(ctx, "Scoped pointer capture", size=24, color=ink)
		ui.text(ctx, "Drag from the button outside the window and release.", color=ink)
		ui.text(ctx, "Then resize the window and repeat the drag.", color=ink)
		owner := a.container_begin(ctx, .Container, key="capture-owner", label="Capture region",
			style=ui.layout_style(.Column, width=260, height=160, padding=16))
		if owner != 0 {
			_ = ui.interaction_scope(ctx, owner, rawptr(app), a.Interaction_Scope_Options{pointers={.Primary_Down}})
			for {
				event, found := ui.interaction_event_next(ctx, owner)
				if !found { break }
				if event.kind != .Pointer { continue }
				app.x, app.y = event.pointer.x, event.pointer.y
				switch event.pointer.kind {
				case .Down:
					app.down += 1
					app.claimed = ui.pointer_capture_begin(ctx, owner)
				case .Move: app.moves += 1
				case .Up: app.up += 1
				case .Cancel: app.cancel += 1
				case:
				}
			}
			_ = ui.button(ctx, "Drag here", key="capture-button", width=180, height=60)
			a.container_end(ctx)
		}
		ui.text(ctx, fmt.tprintf("Down %d   Move %d   Up %d   Cancel %d   Claimed %v", app.down, app.moves, app.up, app.cancel, app.claimed), color=ink)
		ui.text(ctx, fmt.tprintf("Last position: %.0f, %.0f", app.x, app.y), color=ink)
	}
}

main :: proc() {
	app := App{}
	ui.run(&app, render, title="Scoped capture validation", width=720, height=480)
}
