package main

// Browser fixture for keyboard-only use (#308). Neither this application nor its
// page does anything for the browser: no semantic request handling, no key
// script. tools/test_web_keyboard.js tabs through it and reads its state back
// from the accessibility tree.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

CHOICES :: u64(0x4B45594649580001)
CHOICE_NAMES := [3]string{"Low", "Mid", "High"}
REMOVE :: alicorn.Action_ID(1)
RENAME :: alicorn.Action_ID(2)

App :: struct {
	name, locked:  ui.Text_Buffer,
	presses:       int,
	checked:       bool,
	level:         f32,
	choice:        int,
	choice_focus:  bool,
	choice_nodes:  [3]alicorn.Node_ID,
	menu_owner:    alicorn.Node_ID,
	dialog:        bool,
	dialog_button: alicorn.Node_ID,
	chosen:        string,
	renders:       int,
}

app: App

render :: proc(state: ^App, ctx: ^ui.UI) {
	state.renders += 1
	if ui.panel(ctx, grow=1, padding=20, gap=8) {
		ui.text_field(ctx, "Name", &state.name, width=600, height=32)
		if ui.text_field(ctx, "Locked", &state.locked, width=600, height=32).changed {
			_ = ui.text_buffer_set(&state.locked, "locked value")
		}
		if ui.button(ctx, "Press", width=200, height=32) { state.presses += 1 }
		ui.checkbox(ctx, "Check", &state.checked)
		ui.slider_f32(ctx, "Level", &state.level, 0, 10, step=1, width=300)
		render_choices(state, ctx)
		owner, open := alicorn.button_ex(ctx, "Options", style=ui.layout_style(width=200, height=32))
		state.menu_owner = owner
		if open { _ = ui.after_frame(ctx, state, open_menu) }
		ui.text(ctx, fmt.tprintf("name=[%s] locked=[%s]", state.name.text, state.locked.text))
		ui.text(ctx, fmt.tprintf("presses=[%d] checked=[%v] level=[%.0f] choice=[%s]",
			state.presses, state.checked, state.level, CHOICE_NAMES[state.choice]))
		ui.text(ctx, fmt.tprintf("chosen=[%s] renders=[%d]", state.chosen, state.renders))
	}
}

// One Tab stop for three options, with the list described as a collection: the
// shape that trapped Tab in the third authoring trial.
render_choices :: proc(state: ^App, ctx: ^ui.UI) {
	if ui.row(ctx, height=32, gap=6) {
		if state.choice_focus {
			state.choice_focus = false
			_ = ui.after_frame(ctx, state, focus_choice)
		}
		id :: proc(index: int) -> alicorn.Semantic_ID { return {namespace=CHOICES, value=u64(index)+2} }
		collection := alicorn.semantic_collection_begin(ctx, ui.current_container(ctx),
			{namespace=CHOICES, value=1}, .List_Box, "Choice", 3, selected_id=id(state.choice), realized_last=3)
		next := state.choice
		for name, index in CHOICE_NAMES {
			selected := index == state.choice
			node, clicked := alicorn.button_begin(ctx, name, key=ui.key_u64(u64(index)+1),
				style=ui.layout_style(width=90, height=32), state={selected=selected}, focusable=selected)
			if node == 0 { continue }
			state.choice_nodes[index] = node
			_ = alicorn.semantic_collection_item(ctx, collection, u64(index), {
				id=id(index), role=.List_Box_Option, label=name,
				states={.Selected} if selected else {}, actions={.Focus, .Select} if selected else {.Select},
			})
			_ = alicorn.interaction_scope_register(ctx.runtime, node, state, {keys={.Left, .Right, .Home, .End}})
			if event, found := alicorn.interaction_event_next(ctx.runtime, node); found {
				#partial switch event.key {
				case .Left: next = max(0, index-1)
				case .Right: next = min(2, index+1)
				case .Home: next = 0
				case .End: next = 2
				}
			}
			alicorn.button_end(ctx)
			if clicked { next = index }
		}
		if next != state.choice {
			state.choice, state.choice_focus = next, true
			ui.invalidate(ctx)
		}
	}
}

focus_choice :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	_ = alicorn.focus(rt, state.choice_nodes[state.choice])
}

open_menu :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	if info, ok := alicorn.node_info(rt, state.menu_owner); ok {
		_ = alicorn.context_menu_open(rt, info.bounds, state.menu_owner)
	}
}

focus_dialog :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	_ = alicorn.focus(rt, (cast(^App)data).dialog_button)
}

focus_opener :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^App)data
	if !alicorn.focus(rt, state.menu_owner) { _ = alicorn.interaction_after_frame_register(rt, state, focus_opener) }
}

render_overlays :: proc(state: ^App, ctx: ^ui.UI) {
	if alicorn.context_menu_begin(ctx, "options-menu") {
		alicorn.context_menu_item(ctx, REMOVE, "Remove")
		alicorn.context_menu_item(ctx, RENAME, "Rename")
		switch alicorn.context_menu_end(ctx) {
		case REMOVE:
			state.dialog = true
			state.dialog_button = 0
			ui.invalidate(ctx)
		case RENAME:
			state.chosen = "rename"
			ui.invalidate(ctx)
		}
	}
	if !state.dialog { return }
	overlay := alicorn.modal_overlay_begin(ctx, "dialog", style=ui.layout_style(.Column, align=.Center, justify=.Center))
	if overlay == 0 { return }
	defer alicorn.modal_overlay_end(ctx)
	_ = alicorn.interaction_scope_register(ctx.runtime, overlay, state, {keys={.Escape}, modal=true})
	close := false
	if event, found := alicorn.interaction_event_next(ctx.runtime, overlay); found && event.key == .Escape {
		close = true
		state.chosen = "escaped"
	}
	if ui.panel(ctx, width=300, padding=16, gap=8) {
		_ = alicorn.semantic_description(ctx, .Dialog, "Confirm")
		cancel, cancelled := alicorn.button_ex(ctx, "Cancel", style=ui.layout_style(height=32))
		if state.dialog_button == 0 {
			state.dialog_button = cancel
			_ = ui.after_frame(ctx, state, focus_dialog)
		}
		if cancelled { close, state.chosen = true, "cancelled" }
		if ui.button(ctx, "Confirm", height=32) { close, state.chosen = true, "confirmed" }
	}
	if close {
		state.dialog = false
		_ = ui.after_frame(ctx, state, focus_opener)
		ui.invalidate(ctx)
	}
}

main :: proc() {
	app.name, _ = ui.text_buffer("")
	app.locked, _ = ui.text_buffer("locked value")
	app.choice, app.level = 1, 5
	ui.run(
		&app,
		ui.Program(App){
			render=render, render_overlays=render_overlays,
		},
		title="Alicorn keyboard fixture",
	)
}
