package testui

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// The program a reader would write: a list row in a region that is reused, a
// Copy command for the keyboard, and a tip that promises only what the host does.
@(private="file")
App :: struct {
	revision:   u64,
	auditioned: int,
	exported:   int,
	last:       ui.File_Drag_Outcome,
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, key="root", padding=16, gap=8) {
		id, reused := alicorn.region_begin(ctx, "list", app.revision)
		if id != 0 && !reused {
			if ui.button(ctx, "kick.wav", key="row") { app.auditioned += 1; app.revision += 1 }
			_ = ui.tooltip(ctx, "Drag into another application" if ui.can_drag_files(ctx) else "Copy the file to use it elsewhere")
			if outcome := ui.drag_file(ctx, "C:/samples/kick.wav"); outcome != .None {
				app.last = outcome
				if outcome == .Copied { app.exported += 1 }
				app.revision += 1
			}
			if ui.button(ctx, "Copy path", key="copy") { _ = ui.clipboard_set(ctx, "C:/samples/kick.wav") }
		}
		alicorn.region_end(ctx, id, reused, 0)
	}
}

@(private="file")
drag :: proc(t: ^testing.T, h: ^Test_Handle(App), distance: f32) {
	found := find(h, Query{name="kick.wav", match_name=true})
	defer destroy_find_result(&found)
	b := found.element.bounds
	x, y := b.x+8, b.y+b.h/2
	testing.expect_value(t, step(h, Input{kind=.Pointer, pointer={kind=.Down, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY}}), Status.Ok)
	testing.expect_value(t, step(h, Input{kind=.Pointer, pointer={kind=.Move, x=x+distance, y=y}}), Status.Ok)
	testing.expect_value(t, step(h, Input{kind=.Pointer, pointer={kind=.Up, x=x+distance, y=y, button=alicorn.POINTER_BUTTON_PRIMARY}}), Status.Ok)
}

@(test)
test_program_drags_a_file_from_a_row_in_a_reused_region :: proc(t: ^testing.T) {
	app: App
	h, status := open(&app, render, width=400, height=300)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)
	testing.expect_value(t, refresh(&h), Status.Ok)
	drag(t, &h, 3)
	testing.expect(t, app.auditioned == 1 && len(dragged_files(&h)) == 0)
	drag(t, &h, 30)
	testing.expect(t, app.auditioned == 1 && app.exported == 1 && app.last == .Copied, "the outcome reaches the reused region")
	files := dragged_files(&h)
	testing.expect(t, len(files) == 1 && files[0] == "C:/samples/kick.wav")
	set_file_drag_outcome(&h, .Refused)
	drag(t, &h, 30)
	testing.expect(t, app.last == .Refused && app.exported == 1)
	refuse_file_drags(&h)
	app.revision += 1 // the tip says so
	testing.expect_value(t, refresh(&h), Status.Ok)
	drag(t, &h, 30)
	testing.expect(t, app.last == .Unavailable && app.auditioned == 1)
}
