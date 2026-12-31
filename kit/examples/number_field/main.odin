package main

// Number Field example: a gain, a time and a pitch, each in its own unit.
//
// Run:
//   odin run kit/examples/number_field -collection:alicorn=/path/to/alicorn
//   ./out/number_field_example.exe --smoke

import "core:fmt"
import "core:os"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import nf "../../number_field"

App :: struct {
	fields: [3]nf.State,
	values: [3]f64,
	undo: [dynamic][3]f64,
	smoke: bool,
}

SECONDS := [?]nf.Unit{{"s", 1000}}
OCTAVES := [?]nf.Unit{{"oct", 12}}

render :: proc(app: ^App, ctx: ^ui.UI) {
	names := [3]string{"Gain", "Fade", "Pitch"}
	options := [3]nf.Options{
		{minimum=-60, maximum=12, step=0.5, per_unit=0.1, decimals=1, unit="dB"},
		{minimum=0, maximum=5000, step=5, per_unit=2, decimals=0, unit="ms", units=SECONDS[:]},
		{minimum=-24, maximum=24, step=1, per_unit=0.1, integer=true, unit="st", units=OCTAVES[:]},
	}
	if ui.column(ctx, key="root", grow=1, padding=28, gap=12) {
		_ = ui.text(ctx, "Drag a number, or double-click it and type", size=20)
		_ = ui.text(ctx, "Shift is finer. \"-3 dB\", \"0.25 s\" and \"1 oct + 3\" are understood.", size=13, color=ui.style_color(ctx, .Muted_Text))
		for name, index in names {
			if ui.row(ctx, key=ui.key_u64(u64(index)), height=28, gap=12, align=.Center) {
				_ = ui.text(ctx, name, width=60)
				before := app.values
				event := nf.number_field(ctx, &app.fields[index], name, &app.values[index], options[index], key=ui.key_string("field"), width=110)
				if event.kind == .Committed {
					before[index] = event.before
					append(&app.undo, before)
				}
			}
		}
		if ui.button(ctx, "Undo", width=80) && len(app.undo) > 0 { app.values = pop(&app.undo) }
	}
}

stop :: proc(app: ^App) {
	for &field in app.fields { nf.destroy(&field) }
	delete(app.undo)
	if app.smoke { fmt.println("number_field_smoke", "idle", true) }
}

main :: proc() {
	app: App
	for argument in os.args { if argument == "--smoke" { app.smoke = true } }
	ui.run(&app, ui.Program(App){render=render, on_stop=stop}, title="Alicorn - Number Field", width=520, height=300, smoke=app.smoke)
}
