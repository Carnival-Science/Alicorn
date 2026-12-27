package main

import "core:strings"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// A searchable list: type to filter, arrows to move, Enter or a click to choose.
// Focus stays in the search field throughout.

App :: struct {
	query:   ui.Text_Buffer,
	items:   []string,
	current: int, // the highlighted match
	chosen:  string,
}

matches :: proc(app: ^App) -> []string {
	found := make([dynamic]string, context.temp_allocator)
	for item in app.items {
		if strings.contains(item, app.query.text) { append(&found, item) }
	}
	return found[:]
}

on_key :: proc(app: ^App, _: ui.Application_Context, key: alicorn.Application_Key) -> bool {
	found := matches(app)
	#partial switch key {
	case .Up, .Down:
		move, _ := alicorn.roving_move_for_key(key)
		if next := alicorn.roving_propose({count=len(found)}, app.current, move); next >= 0 { app.current = next }
	case .Return:
		if app.current < len(found) { app.chosen = found[app.current] }
	case:
		return false
	}
	return true
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=20, gap=12) {
		field := ui.text_field(ctx, "Search", &app.query)
		_ = ui.initial_focus(ctx, field.node)
		if field.changed { app.current = 0 } // the best match for the new text
		found := matches(app)
		if len(found) == 0 { ui.text(ctx, "No matches") }
		if list, ok := ui.virtual_list(ctx, len(found), 32, current=ui.current_row(app.current, app.query.text, field=field.node)); ok {
			for row in list.first..<list.last {
				if ui.button(ctx, found[row], key=found[row], height=32, state={selected=row == app.current}) {
					app.current = row
					app.chosen = found[row]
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
	ui.run(&app, ui.Program(App){render=render, on_key=on_key}, title="Search")
}
