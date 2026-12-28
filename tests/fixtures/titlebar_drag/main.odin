package main

// One tab on a title bar that is draggable all over, in one or two windows.
// Dragging the tab must reach the application; dragging the empty bar must move
// the window. tools/validate_titlebar_drag.py sends the mouse events and reads the
// line printed on every release.
//
//	--sdl-gpu       uses the SDL_GPU host instead of WebGPU
//	--standard      keeps the system title bar and draws the same header below it
//	--menus         gives both windows an Edit menu
//	--second        opens a second window with the same content

import "core:fmt"
import "core:os"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import webgpu "alicorn:ui/webgpu"

HEADER_HEIGHT :: f32(40)

Window :: struct {
	name:          string,
	standard:      bool,
	menus:         bool,
	second:        ^Window,
	second_opened: bool,
	leading:       f32,
	header, tab:   alicorn.Node_ID,
	regions:       [2]alicorn.Window_Chrome_Region,
	held:          bool,
	presses:       int,
	moves:         int,
}

render :: proc(window: ^Window, ctx: ^ui.UI) {
	if alicorn.container_begin(ctx, .Container, label="root", key="root",
		style=alicorn.layout_style(.Column, grow=1), color=alicorn.Color{0.1, 0.1, 0.12, 1}) == 0 { return }
	window.header = alicorn.container_begin(ctx, .Container, label="header", key="header",
		style=alicorn.layout_style(.Row, height=HEADER_HEIGHT), color=alicorn.Color{0.2, 0.2, 0.25, 1})
	alicorn.container_begin(ctx, .Container, label="inset", key="inset", style=alicorn.layout_style(.Row, width=max(window.leading, 90)))
	alicorn.container_end(ctx)
	window.tab = alicorn.container_begin(ctx, .Container, label="tab", key="tab",
		style=alicorn.layout_style(.Row, width=220), color=alicorn.Color{0.3, 0.5, 0.8, 1})
	alicorn.container_end(ctx)
	alicorn.container_end(ctx)
	alicorn.container_end(ctx)
	if window.second != nil && !window.second_opened {
		window.second_opened = ui.open_window(ctx, window.second, program(window.second), title="second", width=640, height=360)
	}
}

pointer :: proc(window: ^Window, _: ui.Application_Context, event: alicorn.Pointer_Event, _: alicorn.Node_ID) {
	#partial switch event.kind {
	case .Down:
		window.held = true
		window.presses, window.moves = 1, 0
	case .Move:
		if window.held { window.moves += 1 }
	case .Up:
		window.held = false
		fmt.printfln("released window=%s presses=%d moves=%d", window.name, window.presses, window.moves)
		os.flush(os.stdout)
		window.presses, window.moves = 0, 0
	}
}

chrome_metrics :: proc(window: ^Window, _: ui.Application_Context, metrics: alicorn.Window_Chrome_Metrics) {
	window.leading = metrics.content_start_x
}

chrome_layout :: proc(window: ^Window, _: ui.Application_Context) -> alicorn.Window_Chrome_Layout {
	window.regions = {{node=window.header, kind=.Window_Drag}, {node=window.tab, kind=.Interactive}}
	return {header=window.header, regions=window.regions[:]}
}

edit_items := [?]alicorn.Menu_Item{{kind=.Command, command=alicorn.Action_ID(0x7001), label="Copy", state={enabled=true}, shortcut={'C', {.Primary}}}}
edit_menus := [?]alicorn.Menu{{label="Edit", items=edit_items[:]}}

program :: proc(window: ^Window) -> ui.Program(Window) {
	result := ui.Program(Window){render=render, on_pointer=pointer}
	if window.menus { result.menus = edit_menus[:] }
	if !window.standard {
		result.window_decorations = .Integrated_Title_Bar
		when ODIN_OS == .Darwin { result.window_decorations = .Content_Title_Bar }
		result.window_chrome_height = HEADER_HEIGHT
		result.window_chrome_metrics = chrome_metrics
		result.window_chrome_layout = chrome_layout
	}
	return result
}

main :: proc() {
	first, second := Window{name="main"}, Window{name="second"}
	sdl_gpu := false
	for argument in os.args[1:] {
		switch argument {
		case "--sdl-gpu":  sdl_gpu = true
		case "--standard": first.standard, second.standard = true, true
		case "--menus":    first.menus, second.menus = true, true
		case "--second":   first.second = &second
		}
	}
	if sdl_gpu {
		ui.run(&first, program(&first), title="main", width=640, height=360)
	} else {
		webgpu.run(&first, program(&first), title="main", width=640, height=360)
	}
}
