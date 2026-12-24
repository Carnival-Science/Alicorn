#+build !js

package main

import "core:os"
import ui "alicorn:ui"
import webgpu "alicorn:ui/webgpu"

main :: proc() {
	app = App{
		view_value=1,
		quality_value=2,
		progress_value=58,
		notice_visible=true,
	}
	smoke := false
	for argument in os.args {
		if argument == "--smoke" {
			smoke = true
		}
	}
	webgpu.run(
		&app,
		ui.Program(App){
			render=render_content, render_overlays=show_dialog,
		},
		title="AliKit · WebGPU showcase",
		width=920,
		height=720,
		smoke=smoke,
	)
}
