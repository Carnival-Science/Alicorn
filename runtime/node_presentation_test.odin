#+build !js
package alicorn

import "core:testing"

@(test)
test_node_presentation_reports_what_the_description_retained :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 200})
	defer destroy_runtime(&rt)
	ctx, _ := begin_frame(&rt)
	root := container_begin(&ctx, .Root, label="root", style=layout_style(.Column, grow=1))
	panel := container_begin(&ctx, .Container, label="panel", color=Color{1, 0, 0, 1})
	label := text(&ctx, "hello")
	container_end(&ctx)
	sibling := text(&ctx, "outside")
	container_end(&ctx)

	_, open_ok := retained_node_order(&rt)
	testing.expect(t, !open_ok)
	end_frame(&ctx)

	panel_view, panel_ok := node_presentation(&rt, panel)
	testing.expect(t, panel_ok)
	testing.expect_value(t, panel_view.label, "panel")
	testing.expect_value(t, panel_view.parent, root)
	testing.expect_value(t, panel_view.kind, Node_Kind.Container)
	testing.expect(t, panel_view.paints_background)
	testing.expect_value(t, panel_view.color, Color{1, 0, 0, 1})
	testing.expect(t, panel_view.bounds.w > 0)

	label_view, label_ok := node_presentation(&rt, label)
	testing.expect(t, label_ok)
	testing.expect_value(t, label_view.text, "hello")

	order, order_ok := retained_node_order(&rt)
	testing.expect(t, order_ok)
	panel_index, label_index := -1, -1
	for id, index in order {
		if id == panel { panel_index = index }
		if id == label { label_index = index }
	}
	testing.expect(t, panel_index >= 0 && label_index > panel_index)

	testing.expect(t, node_is_within(&rt, label, panel))
	testing.expect(t, node_is_within(&rt, panel, panel))
	testing.expect(t, node_is_within(&rt, label, root))
	testing.expect(t, !node_is_within(&rt, sibling, panel))
	testing.expect(t, !node_is_within(&rt, panel, label))
	_, missing := node_presentation(&rt, 0)
	testing.expect(t, !missing)
}
