package main

// Native Text_Field editing acceptance through the shipped ui.run entry point.
// It queues real SDL pointer, text and key events, so the SDL_GPU host's own
// translation and the system clipboard are what run. It saves and restores the
// clipboard, prints one line per check and exits non-zero on any failure.
//
//   sh tools/run.sh tests/fixtures/native_text_editing

import "core:fmt"
import "core:os"
import "core:strings"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import "vendor:sdl3"

App :: struct {
	name: ui.Text_Buffer,
	step, frames, failures: int,
	field: alicorn.Node_ID,
}

app: App

when ODIN_OS == .Darwin {
	PRIMARY :: sdl3.KMOD_LGUI
	WORD :: sdl3.KMOD_LALT
} else {
	PRIMARY :: sdl3.KMOD_LCTRL
	WORD :: sdl3.KMOD_LCTRL
}

window_id :: proc() -> sdl3.WindowID {
	count: i32
	windows := sdl3.GetWindows(&count)
	defer sdl3.free(rawptr(windows))
	return sdl3.GetWindowID(windows[0]) if count > 0 else 0
}

key :: proc(code: sdl3.Keycode, mod := sdl3.Keymod{}) {
	for down in ([]bool{true, false}) {
		event: sdl3.Event
		event.type = .KEY_DOWN if down else .KEY_UP
		event.key.windowID = window_id()
		event.key.key = code
		event.key.mod = mod
		event.key.down = down
		_ = sdl3.PushEvent(&event)
	}
}

type :: proc(text: cstring) {
	event: sdl3.Event
	event.type = .TEXT_INPUT
	event.text.windowID = window_id()
	event.text.text = text
	_ = sdl3.PushEvent(&event)
}

click :: proc(x, y: f32, clicks: u8, button: u8 = 1) {
	for down in ([]bool{true, false}) {
		event: sdl3.Event
		event.type = .MOUSE_BUTTON_DOWN if down else .MOUSE_BUTTON_UP
		event.button.windowID = window_id()
		event.button.button = button
		event.button.clicks = clicks
		event.button.down = down
		event.button.x, event.button.y = x, y
		_ = sdl3.PushEvent(&event)
	}
}

// The default editing menu: item centres below the point it opened at.
MENU_UNDO, MENU_CUT, MENU_PASTE, MENU_SELECT_ALL :: 23, 96, 160, 233

right_click :: proc(x, y: f32) { click(x+300, y, 1, 3) }
choose :: proc(x, y: f32, item: f32) { click(x+360, y+item, 1) }

check :: proc(state: ^App, label, actual, expected: string) {
	ok := actual == expected
	if !ok { state.failures += 1 }
	fmt.printfln("%s %s: %q", "ok  " if ok else "FAIL", label, actual)
}

// Each step queues input; the next one, a few frames later, checks the
// application's own value.
advance :: proc(state: ^App, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	node, found := alicorn.node_by_key(rt, ui.key_string("name"), .Text_Field)
	if !found { return }
	state.frames += 1
	alicorn.invalidate_root(rt, "fixture tick")
	if state.frames % 8 != 0 { return }
	bounds := alicorn.layout_node_finalized_geometry(rt, node).bounds
	x, y := bounds.x+14, bounds.y+bounds.h/2
	value := state.name.text
	switch state.step {
	case 0:
		click(x, y, 1) // focus first; the host starts text input next frame
	case 1:
		type("one two three")
	case 2:
		check(state, "typing", value, "one two three")
		key(sdl3.K_BACKSPACE, WORD)
	case 3:
		check(state, "delete word backward", value, "one two ")
		when ODIN_OS == .Darwin { key(sdl3.K_BACKSPACE, PRIMARY) } else { key(sdl3.K_A, PRIMARY); key(sdl3.K_BACKSPACE) }
	case 4:
		check(state, "delete to line start", value, "")
		type("alpha beta")
		key(sdl3.K_A, PRIMARY)
		key(sdl3.K_C, PRIMARY)
		key(sdl3.K_X, PRIMARY)
	case 5:
		check(state, "cut", value, "")
		key(sdl3.K_V, PRIMARY)
		key(sdl3.K_V, PRIMARY)
	case 6:
		check(state, "paste twice", value, "alpha betaalpha beta")
		key(sdl3.K_A, PRIMARY)
		type("alpha beta")
	case 7:
		click(x, y, 2)
		type("X")
	case 8:
		check(state, "double-click selects a word", value, "X beta")
		_ = sdl3.SetClipboardText("two\r\nlines\n")
		key(sdl3.K_A, PRIMARY)
		key(sdl3.K_V, PRIMARY)
	case 9:
		check(state, "paste is single-line", value, "two lines")
		key(sdl3.K_Z, PRIMARY)
	case 10:
		check(state, "undo", value, "X beta")
		key(sdl3.K_Z, PRIMARY | sdl3.KMOD_LSHIFT)
	case 11:
		check(state, "redo", value, "two lines")
		right_click(x, y)
	case 12:
		choose(x, y, MENU_SELECT_ALL)
	case 13:
		right_click(x, y)
	case 14:
		choose(x, y, MENU_CUT)
	case 15:
		check(state, "menu cut", value, "")
		right_click(x, y)
	case 16:
		choose(x, y, MENU_PASTE)
	case 17:
		check(state, "menu paste", value, "two lines")
		right_click(x, y)
	case 18:
		choose(x, y, MENU_UNDO)
	case 19:
		check(state, "menu undo", value, "")
		fmt.printfln("native text editing: %s", "PASS" if state.failures == 0 else "FAIL")
		quit: sdl3.Event
		quit.type = .QUIT
		_ = sdl3.PushEvent(&quit)
	}
	state.step += 1
}

render :: proc(state: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, grow=1, padding=20, gap=10) {
		ui.text_field(ctx, "Name", &state.name, key=ui.key_string("name"), width=500, height=32)
	}
}

main :: proc() {
	app.name, _ = ui.text_buffer("")
	saved := sdl3.GetClipboardText()
	previous := strings.clone_to_cstring(string(cstring(saved)))
	sdl3.free(rawptr(saved))
	ui.run(
		&app,
		ui.Program(App){
			render=render, on_after_frame=advance,
		},
		title="Alicorn native text editing",
		width=700,
		height=420,
	)
	_ = sdl3.SetClipboardText(previous)
	if app.failures != 0 || app.step < 20 { os.exit(1) }
}
