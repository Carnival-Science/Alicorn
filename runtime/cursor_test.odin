#+build !js
package alicorn

import "core:testing"

@(test)
test_pointer_cursor_is_text_over_editable_fields_and_default_elsewhere :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 160})
	defer destroy_runtime(&rt)
	field, button, locked: Node_ID
	{
		ui, build := begin_frame(&rt)
		if !build { return }
		container_begin(&ui, .Root, key=key_string("root"), style=layout_style(.Column, gap=8))
		field = text_field(&ui, "edit me", key=key_string("field"), style=layout_style(width=200, height=28))
		button, _ = button_ex(&ui, "Press", key="button", style=layout_style(width=120, height=28))
		locked = emit_key(&ui, .Text_Field, resolve_source(Source_Site{}, "text_field"), text="locked", key=key_string("locked"),
			style=layout_style(width=200, height=28), focusable=true, disabled=true)
		container_end(&ui)
		end_frame(&ui)
	}
	over :: proc(rt: ^Runtime, id: Node_ID, timestamp_ns: u64) -> Cursor_Kind {
		node := rt.nodes[id]
		_ = process_pointer(rt, Pointer_Event{kind=.Move, x=node.bounds.x+10, y=node.bounds.y+node.bounds.h/2, timestamp_ns=timestamp_ns})
		return pointer_cursor(rt)
	}
	testing.expect_value(t, pointer_cursor(&rt), Cursor_Kind.Default)
	testing.expect_value(t, over(&rt, field, 1), Cursor_Kind.Text)
	testing.expect_value(t, over(&rt, button, 2), Cursor_Kind.Default)
	testing.expect_value(t, over(&rt, locked, 3), Cursor_Kind.Default)
}
