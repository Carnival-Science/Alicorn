package main

import "core:fmt"
import ui "alicorn:ui"

Entry :: struct {
	path, name: string,
	children:   []Entry,
	open:       bool,
}

App :: struct {
	root:     []Entry,
	selected: string,
}

entry :: proc(app: ^App, ctx: ^ui.UI, item: ^Entry, depth: int) {
	if ui.key_scope(ctx, item.path) {
		if ui.row(ctx, gap=4) {
			ui.box(ctx, width=f32(depth*16))
			folder := len(item.children) > 0
			label := item.name
			if folder { label = fmt.tprintf("%s %s", "-" if item.open else "+", item.name) }
			if ui.button(ctx, label, variant=.Quiet, state={selected=app.selected == item.path}) {
				app.selected = item.path
				if folder { item.open = !item.open }
			}
		}
		if item.open {
			for &child in item.children { entry(app, ctx, &child, depth+1) }
		}
	}
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=12, gap=2, overflow=.Scroll_Y) {
		for &item in app.root { entry(app, ctx, &item, 0) }
	}
}

main :: proc() {
	sources := []Entry{{path="src/main.odin", name="main.odin"}}
	app := App{root={{path="src", name="src", children=sources}}}
	ui.run(&app, render, title="Files")
}
