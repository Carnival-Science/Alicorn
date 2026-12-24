package main

// 09 · Retained Motion demonstrates intent-based decorative motion and opt-in
// layout continuity. The app declares targets or a continuity scope during
// ordinary UI description; the host injects time and Alicorn retains,
// retargets, samples, and schedules presentation independently.
//
// validation.odin holds the scripted native checks. The lesson is this file.

import "core:fmt"
import "core:os"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

TAB_COUNT :: 3

App :: struct {
	selected: int,
	rotation: int,
	motion_theme: alicorn.Style_Theme_ID, // zero keeps the ordinary response
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=18, grow=1, label="motion-content") {
		ui.text(ctx, "09 · Retained Motion", size=24)
		ui.text(ctx, "Click a tab. Only the decorative marker moves; the application description and layout stay idle.")
		tab_width := max((ui.viewport_bounds(ctx).w-48-16)/f32(TAB_COUNT), 120)
		tab_labels := [3]string{"Library", "Editor", "Settings"}
		if ui.row(ctx, height=36, gap=8, label="motion-tabs") {
			for index in 0..<TAB_COUNT {
				if ui.button(
					ctx, tab_labels[index],
					key=ui.key_u64(u64(index+1)),
					width=tab_width,
					height=36,
					state=ui.Button_State{selected=app.selected == index},
				) {
					app.selected = index
				}
			}
		}
		if ui.row(ctx, height=4, label="motion-indicator-track") {
			motion_scope := alicorn.Style_Environment_Scope{}
			if app.motion_theme != 0 {
				motion_scope = alicorn.style_environment_push(
					ctx, alicorn.Style_Environment{theme=app.motion_theme},
				)
			}
			indicator := alicorn.container_begin(
				ctx,
				.Container,
				label="decorative-motion-indicator",
				key="motion-indicator",
				style=ui.layout_style(.Row, width=tab_width, height=4),
				color=alicorn.Color{0.30, 0.62, 0.98, 1},
			)
			target_x := f64(app.selected)*f64(tab_width+8)
			status := ui.motion(
				ctx,
				indicator,
				ui.Motion_Target{translation=ui.Motion_Vector2{target_x, 0}, has_translation=true},
			)
			if status != .Ok {
				ui.text(ctx, fmt.tprintf("Motion target rejected: %v", status))
			}
			alicorn.container_end(ctx)
			if motion_scope.active { alicorn.style_environment_pop(ctx, motion_scope) }
		}
		ui.text(ctx, fmt.tprintf("Selected tab: %s", tab_labels[app.selected]))
		ui.text(ctx, "The native scheduler coalesces all active motion records into one per-window presentation demand.")
		if ui.button(ctx, "Rotate documents", width=160, height=32) {
			app.rotation += 1
		}
		// The new order is laid out and clickable at once; only paint slides.
		document_labels := [4]string{"notes.md", "main.odin", "theme.json", "todo.txt"}
		if ui.row(ctx, height=32, gap=8, label="motion-documents") {
			_ = ui.motion_continuity(ctx, ui.current_container(ctx))
			for slot in 0..<len(document_labels) {
				index := (slot+app.rotation)%len(document_labels)
				_ = ui.button(ctx, document_labels[index], key=ui.key_u64(u64(index+1)), width=120, height=32)
			}
		}
		if app.selected == 2 {
			if ui.panel(ctx, key="settings-reveal", padding=12, gap=6, fill=ui.rgb(0x1B2430)) {
				panel := ui.current_container(ctx)
				ui.text(ctx, "Settings preview", size=18)
				ui.text(ctx, "A decorative panel reveals without changing target layout or input geometry.")
				status := ui.motion(
					ctx,
					panel,
					ui.Motion_Target{
						translation=ui.Motion_Vector2{0, 0},
						opacity=1,
						has_translation=true,
						has_opacity=true,
					},
					.Reveal,
					ui.Motion_Vector2{0, 8},
				)
				if status != .Ok {
					ui.text(ctx, fmt.tprintf("Panel reveal rejected: %v", status))
				}
			}
		}
	}
}

main :: proc() {
	app := App{}
	if validation, requested := validation_from_args(os.args); requested {
		validation_run(&app, &validation)
		return
	}
	ui.run(&app, render, title="Alicorn · Retained Motion", width=720, height=440)
}
