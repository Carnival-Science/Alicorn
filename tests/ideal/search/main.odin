package main

import "core:strings"
import ui "alicorn:ui"

App :: struct {
	query:    ui.Text_Buffer,
	items:    []string,
	selected: string,
}

matches :: proc(app: ^App) -> []string {
	found := make([dynamic]string, context.temp_allocator)
	for item in app.items {
		if strings.contains(item, app.query.text) { append(&found, item) }
	}
	return found[:]
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=20, gap=12) {
		ui.text_field(ctx, "Search", &app.query)
		found := matches(app)
		if len(found) == 0 { ui.text(ctx, "No matches") }
		if list, ok := ui.virtual_list(ctx, len(found), 32); ok {
			for item in found[list.first:list.last] {
				if ui.button(ctx, item, key=item, height=32, state={selected=item == app.selected}) {
					app.selected = item
				}
			}
		}
	}
}

main :: proc() {
	query, ok := ui.text_buffer("")
	if !ok { return }
	app := App{query=query, items={"apple", "apricot", "banana"}}
	defer ui.text_buffer_destroy(&app.query)
	ui.run(&app, render, title="Search")
}
