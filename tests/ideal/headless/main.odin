package main

import ui "alicorn:ui"

COMMAND_SAVE :: ui.Action_ID(1)

App :: struct { saves: int, dark: bool }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.checkbox(ctx, "Dark", &app.dark)
		ui.text(ctx, "Saved" if app.saves > 0 else "Unsaved")
	}
}

command :: proc(app: ^App, _: ui.Application_Context, action: ui.Action_ID) {
	if action == COMMAND_SAVE { app.saves += 1 }
}

bindings := []ui.Command_Binding{{
	command=COMMAND_SAVE,
	strokes={{{key=.S, modifiers={.Primary}}}},
}}

program := ui.Program(App){
	render=render,
	on_command=command,
	bindings={bindings=bindings},
}

main :: proc() {
	app: App
	ui.run(&app, program, title="Headless")
}
