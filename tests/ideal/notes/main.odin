package main

import "core:fmt"
import "core:strings"
import ui "alicorn:ui"

Note :: struct { id: u64, text: string }

App :: struct {
	notes:   [dynamic]Note,
	next_id: u64,
	field:   ui.Text_Buffer,
}

add_note :: proc(app: ^App) {
	app.next_id += 1
	append(&app.notes, Note{app.next_id, strings.clone(app.field.text)})
	_ = ui.text_buffer_set(&app.field, "")
}

delete_note :: proc(app: ^App, id: u64) {
	for note, index in app.notes {
		if note.id != id { continue }
		delete(note.text)
		ordered_remove(&app.notes, index)
		return
	}
}

// Reports whether the note is gone, so that the caller stops reading it.
note_row :: proc(app: ^App, ctx: ^ui.UI, note: Note) -> (deleted: bool) {
	if ui.row(ctx, key=note.id, gap=8) {
		if ui.button(ctx, fmt.tprintf("Delete %s", note.text)) {
			delete_note(app, note.id)
			return true
		}
		ui.text(ctx, note.text)
	}
	return false
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=12, gap=8) {
		if ui.text_field(ctx, "New note", &app.field).submitted { add_note(app) }
		for note in app.notes {
			if note_row(app, ctx, note) { return }
		}
		if ui.column(ctx, key="log", height=60, overflow=.Scroll_Y) {
			for i in 0..<20 { ui.text(ctx, "history", key=u64(i)) }
		}
	}
}

main :: proc() {
	app: App
	app.field, _ = ui.text_buffer("")
	defer {
		for note in app.notes { delete(note.text) }
		delete(app.notes)
		ui.text_buffer_destroy(&app.field)
	}
	ui.run(&app, render, title="Notes")
}
