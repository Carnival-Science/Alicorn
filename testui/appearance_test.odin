package testui

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Appearance_App :: struct { renders: int }

appearance_app_render :: proc(app: ^Appearance_App, ctx: ^ui.UI) {
	app.renders += 1
	if ui.column(ctx, padding=16, gap=8) {
		ui.text(ctx, fmt.tprintf("Scheme: %v", ui.system_color_scheme(ctx)))
		ui.text(ctx, "Sized by the user")
	}
}

@(test)
test_set_appearance_reaches_the_application_and_settles :: proc(t: ^testing.T) {
	app: Appearance_App
	// Counts descriptions; the check adds one.
	h, status := open(&app, appearance_app_render, width=600, height=300, check_stale=false)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	testing.expect(t, expect_text(&h, "Scheme: Unknown").ok, "the harness reports no scheme until the test does")
	before := find_text(&h, "Sized by the user")
	defer destroy_find_result(&before)

	observation := alicorn.Accessibility_Appearance_Observation{
		color_scheme=.Dark, text_scale=2, text_scale_known=true,
	}
	testing.expect_value(t, set_appearance(&h, observation), Status.Ok)
	testing.expect(t, expect_text(&h, "Scheme: Dark").ok, "the application sees the reported scheme")
	after := find_text(&h, "Sized by the user")
	defer destroy_find_result(&after)
	testing.expect(t, after.element.bounds.h > before.element.bounds.h*1.5, "enlarged text takes more room")

	renders := app.renders
	testing.expect_value(t, set_appearance(&h, observation), Status.Ok)
	testing.expect_value(t, app.renders, renders)
}
