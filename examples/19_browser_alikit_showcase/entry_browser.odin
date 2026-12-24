#+build js wasm32

package main

import ui "alicorn:ui"

main :: proc() {
	app = App{
		view_value=1,
		quality_value=2,
		progress_value=58,
		notice_visible=true,
	}
	ui.run(
		&app,
		ui.Program(App){
			render=render_content, render_overlays=show_dialog,
		},
		title="AliKit · WebGPU showcase",
	)
}
