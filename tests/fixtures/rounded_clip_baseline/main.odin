package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

render :: proc(_: ^int, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=24, gap=16) {
		ui.text(ctx, "Rounded clipping on master", size=24)
		if ui.row(ctx, gap=20) {
			if ui.panel(ctx, key="control", width=180, height=130, radius=28, clip=true,
				fill=alicorn.Color{0.20, 0.28, 0.36, 1},
				stroke=ui.border(2, alicorn.Color{0.94, 0.72, 0.35, 1})) {}
			if ui.panel(ctx, key="with-child", width=180, height=130, radius=28, clip=true,
				fill=alicorn.Color{0.20, 0.28, 0.36, 1},
				stroke=ui.border(2, alicorn.Color{0.94, 0.72, 0.35, 1})) {
				ui.box(ctx, width=230, height=180, fill=alicorn.Color{0.30, 0.52, 0.65, 1})
			}
		}
	}
}

main :: proc() {
	state := 0
	ui.run(&state, render, title="Rounded clipping baseline", width=470, height=255)
}
