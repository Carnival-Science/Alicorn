package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

render :: proc(_: ^int, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=24, gap=16) {
		ui.text(ctx, "Rounded clipping", size=24)
		if ui.row(ctx, gap=20) {
			if ui.panel(ctx, key="nested", width=220, height=200, padding=12, clip=true,
				corner_radii={40,12,32,8}, fill={0.12,0.16,0.20,1},
				stroke=ui.border(5, {1,0.72,0.25,1}, .Inside)) {
				if ui.panel(ctx, key="inner", width=210, height=190, clip=true,
					corner_radii={8,36,12,24}, fill={0.14,0.20,0.25,1},
					stroke=ui.border(4, {0.25,0.85,0.65,1}, .Inside)) {
					ui.box(ctx, width=260, height=230, fill={0.75,0.25,0.28,1})
				}
			}
			if ui.panel(ctx, key="scroll", width=220, height=200, overflow=.Scroll_Both,
				corner_radii={8,24,44,16}, fill={0.12,0.16,0.20,1},
				stroke=ui.border(5, {1,0.72,0.25,1}, .Inside)) {
				for index in 0..<12 {
					ui.box(ctx, key=alicorn.key_u64(u64(index+1)), width=300, height=30,
						fill={0.18, 0.42+f32(index%2)*0.12, 0.53, 1})
				}
			}
		}
		ui.text(ctx, "Scroll the right panel in both directions.")
	}
}

main :: proc() {
	state := 0
	ui.run(&state, render, title="Rounded clip review", width=560, height=300)
}
