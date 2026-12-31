package main

// XY Pad example: one point sets how bright and how long a sound should be.
//
// Run:
//   odin run kit/examples/xy_pad -collection:alicorn=/path/to/alicorn
//   ./out/xy_pad_example.exe --smoke

import "core:fmt"
import "core:os"
import ui "alicorn:ui"
import xy "../../xy_pad"

App :: struct {
	pad: xy.State,
	value: [2]f64,
	smoke: bool,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	axes := [2]xy.Axis{
		{name="Brightness", low="Darker", high="Brighter", minimum=-1, maximum=1, step=0.05, decimals=2},
		{name="Length", low="Shorter", high="Longer", minimum=-1, maximum=1, step=0.05, decimals=2},
	}
	if ui.column(ctx, key="root", grow=1, padding=28, gap=12) {
		_ = ui.text(ctx, "Drag the point, or use the arrow keys", size=20)
		_ = xy.xy_pad(ctx, &app.pad, "Sound", &app.value, axes, key=ui.key_string("pad"), width=220, height=220)
		_ = ui.text(ctx, xy.describe(app.value, axes), size=13, color=ui.style_color(ctx, .Muted_Text))
	}
}

stop :: proc(app: ^App) {
	xy.destroy(&app.pad)
	if app.smoke { fmt.println("xy_pad_smoke", "idle", true) }
}

main :: proc() {
	app: App
	for argument in os.args { if argument == "--smoke" { app.smoke = true } }
	ui.run(&app, ui.Program(App){render=render, on_stop=stop}, title="Alicorn - XY Pad", width=520, height=420, smoke=app.smoke)
}
