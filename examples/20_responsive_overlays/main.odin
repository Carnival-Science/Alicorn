package main

import "core:os"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

App :: struct {
	text_scale: f32,
	actions: alicorn.Node_ID,
	dialog_open: bool,
	focus_attempts: int,
	removed: bool,
}

REVIEW :: alicorn.Action_ID(1)
PUBLISH :: alicorn.Action_ID(2)
STATUS :: "Available for this take"
DETAIL :: "The original recording is preserved in the session archive."

main :: proc() {
	app: App
	for arg in os.args[1:] {
		if arg == "--large-text" { app.text_scale = 1.5 }
	}
	width, height := 750, 600
	if app.text_scale > 0 { width, height = 430, 540 }
	ui.run(&app, render, title="Review a recording", width=width, height=height,
		render_overlays=render_overlays, on_pointer=on_pointer)
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	// Zero follows the host. --large-text previews a local scale.
	scope := alicorn.style_environment_push(ctx, {text_scale=app.text_scale})
	defer alicorn.style_environment_pop(ctx, scope)
	if ui.column(ctx, grow=1, padding=16, gap=12, clip=true) {
		ui.text(ctx, "Recording review", size=22, text_style={overflow=.Wrap})
		if ui.column(ctx, key="review-scroll", height=-1, grow=1, gap=12, label="Recording details", overflow=.Scroll_Y) {
			if ui.panel(ctx, key="status", padding=14, gap=8) {
				ui.text(ctx, "Room microphone", size=18, text_style={overflow=.Wrap})
				ui.text(ctx, STATUS if !app.removed else "Removed from the review queue",
					key="status-note", text_style={overflow=.Wrap})
			}
			for note, index in NOTES {
				if ui.panel(ctx, key=ui.key_u64(u64(index+1)), padding=14) {
					ui.text(ctx, note, text_style={overflow=.Wrap})
				}
			}
			ui.text(ctx, DETAIL, text_style={overflow=.Wrap})
		}
		if ui.row(ctx) {
			id, clicked := alicorn.button_ex(ctx, "Actions", key="actions", variant=.Primary,
				style=ui.layout_style(width=140, height=46))
			app.actions = id
			if clicked { _ = ui.after_frame(ctx, app, open_actions_menu) }
		}
	}
}

NOTES :: [?]string{
	"Microphone placement was checked before the first take. Keep this version as the reference for the next session.",
	"The opening has several seconds of room tone. Leave enough space for a smooth transition into the first cue.",
	"Listen to the final phrase on headphones and speakers. Record any differences in the session notes.",
	"The review queue is shared with the editor. Removing this item clears the review request while retaining the original recording.",
}

open_actions_menu :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	if alicorn.focus(rt, app.actions) { _ = alicorn.context_menu_open_for_focused(rt) }
}

on_pointer :: proc(app: ^App, rt: ^alicorn.Runtime, event: alicorn.Pointer_Event, target: alicorn.Node_ID) {
	if target != 0 && target == app.actions &&
		event.kind == .Down && event.button == alicorn.POINTER_BUTTON_SECONDARY {
		_ = alicorn.context_menu_open(rt, {event.x, event.y, 0, 0}, app.actions)
	}
}

render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if alicorn.context_menu_begin(ctx, "recording-menu", width=250, item_height=44) {
		alicorn.context_menu_item(ctx, REVIEW, "Remove from queue…", enabled=!app.removed)
		alicorn.context_menu_item(ctx, PUBLISH, "Publish review", enabled=false)
		if alicorn.context_menu_end(ctx) == REVIEW {
			app.dialog_open = true
			alicorn.invalidate_root(ctx.runtime, "show review confirmation")
		}
	}
	if !app.dialog_open { return }
	overlay := alicorn.modal_overlay_begin(ctx, "review-modal",
		style=ui.layout_style(.Column, align=.Center, justify=.Center, padding=12))
	if overlay == 0 { return }
	defer alicorn.modal_overlay_end(ctx)

	_ = alicorn.interaction_scope_register(ctx.runtime, overlay, app, {keys={.Escape}, modal=true})
	if event, found := alicorn.interaction_event_next(ctx.runtime, overlay); found && event.key == .Escape {
		close_dialog(app, ctx)
	}
	if ui.panel(ctx, sizing=ui.sizing(width=ui.fit_content(), max_width=ui.logical(370)),
		padding=16, gap=12) {
		_ = alicorn.semantic_description(ctx, .Dialog, "Remove recording")
		ui.text(ctx, "Remove this recording from the review queue?", size=18,
			text_style={overflow=.Wrap})
		ui.text(ctx, DETAIL, text_style={overflow=.Wrap})
		if ui.row(ctx, gap=8) {
			if ui.button(ctx, "Cancel", key="cancel", width=112, height=46) {
				close_dialog(app, ctx)
			}
			if ui.button(ctx, "Remove", key="remove", width=112, height=46, variant=.Danger) {
				app.removed = true
				close_dialog(app, ctx)
			}
		}
	}
}

close_dialog :: proc(app: ^App, ctx: ^ui.UI) {
	app.dialog_open = false
	app.focus_attempts = 0
	_ = ui.after_frame(ctx, app, restore_actions_focus)
	alicorn.invalidate_root(ctx.runtime, "dismiss review confirmation")
}

restore_actions_focus :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)data
	if alicorn.focus(rt, app.actions) { return }
	// The frame that consumed Escape can still have an active modal. Retry
	// after the invalidated root has been described without that modal.
	if app.focus_attempts == 0 {
		app.focus_attempts += 1
		_ = alicorn.interaction_after_frame_register(rt, app, restore_actions_focus)
	}
}
