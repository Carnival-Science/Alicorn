package testui

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Paint_App :: struct {}

PAINT_APP_PLAIN :: "paint-plain"
PAINT_APP_SURFACE :: "paint-surface"

paint_app_render :: proc(_app: ^Paint_App, ctx: ^ui.UI) {
	if ui.surface(ctx, ui.Layout_Style{}, key=PAINT_APP_SURFACE, fill=alicorn.Color{0.2, 0.4, 0.6, 1}, label="card") {
		if ui.layout(ctx, ui.Layout_Style{}, key=PAINT_APP_PLAIN, label="plain") {
			ui.text(ctx, "row text")
		}
	}
}

@(test)
test_paint_queries_tell_a_painted_surface_from_a_see_through_container :: proc(t: ^testing.T) {
	app: Paint_App
	h, status := open(&app, paint_app_render, width=300, height=200)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	surface, surface_found := alicorn.node_by_key(h.runtime, PAINT_APP_SURFACE, .Container)
	plain, plain_found := alicorn.node_by_key(h.runtime, PAINT_APP_PLAIN, .Container)
	if !testing.expect(t, surface_found && plain_found) { return }

	fill, painted, ok := node_fill(&h, surface)
	testing.expect(t, ok && painted)
	testing.expect_value(t, fill, alicorn.Color{0.2, 0.4, 0.6, 1})
	_, plain_painted, plain_ok := node_fill(&h, plain)
	testing.expect(t, plain_ok)
	testing.expect(t, !plain_painted)

	own_total, own_ok := paint_commands(&h, plain, nil)
	testing.expect(t, own_ok)
	testing.expect_value(t, own_total, 0)
	buffer: [8]alicorn.Paint_Command
	total, subtree_ok := paint_commands(&h, plain, buffer[:], subtree=true)
	testing.expect(t, subtree_ok && total > 0 && total <= len(buffer))
	texts := 0
	for command in buffer[:total] {
		_, is_text := command.payload.(alicorn.Text_Paint)
		if is_text { texts += 1 }
	}
	testing.expect_value(t, texts, 1)
	// The count still covers commands a short buffer drops.
	whole, _ := paint_commands(&h, surface, buffer[:0], subtree=true)
	testing.expect(t, whole > total)

	_, missing := paint_commands(&h, 0, nil)
	testing.expect(t, !missing)
	_, _, missing_fill := node_fill(&h, 0)
	testing.expect(t, !missing_fill)
}
