package main

import "core:fmt"
import "core:os"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import webgpu "alicorn:ui/webgpu"

render :: proc(_: ^int, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=20, gap=8) {
		ui.text(ctx, "Scroll latency fixture", size=24)
		if ui.panel(ctx, width=500, height=320, overflow=.Scroll_Y,
			radius=25, stroke=ui.border(2, {1, 0.7, 0.2, 1})) {
			for i in 0..<80 {
				if ui.panel(ctx, key=alicorn.key_u64(u64(i+1)), height=42,
					fill={0.15, 0.3+f32(i%2)*0.15, 0.45, 1}) {
					ui.text(ctx, fmt.tprintf("Scroll row %d", i+1))
				}
			}
		}
	}
}

main :: proc() {
	state := 0
	smoke := false
	for arg in os.args { if arg == "--smoke" { smoke = true } }
	webgpu.run(&state, render, title="Alicorn scroll latency", width=600, height=430, smoke=smoke)
}
