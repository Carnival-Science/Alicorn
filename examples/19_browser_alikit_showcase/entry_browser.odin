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
	ui.run(&app, render_content, title="AliKit · WebGPU showcase", render_overlays=show_dialog)
}
