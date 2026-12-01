package main

import "core:testing"
import alicorn "alicorn:runtime"

hello_test_describe :: proc(rt: ^alicorn.Runtime, app: ^App) -> bool {
	ctx, build := alicorn.begin_frame(rt)
	if !build { return false }
	alicorn.container_begin(&ctx, .Root, key="hello-test-root", style=alicorn.layout_style(.Column, width=720, height=480))
	render(app, &ctx)
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return true
}

@(test)
test_hello_uses_standard_accessible_ui_controls :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 480})
	defer alicorn.destroy_runtime(&rt)
	app := App{}
	if !hello_test_describe(&rt, &app) {
		testing.expect(t, false, "Hello should describe its first frame")
		return
	}

	button_id: alicorn.Node_ID
	text_semantic_found := false
	for id in rt.order {
		node := rt.nodes[id]
		if node.kind == .Button && node.label == "Count: 0" && node.key == "hello.increment" && node.explicit_key {
			button_id = id
		}
		if node.kind == .Text && node.text == "Hello, Alicorn" {
			if semantic, found := rt.semantic_entities[alicorn.semantic_visual_id(id)]; found {
				text_semantic_found = semantic.node.role == .Static_Text && semantic.node.value == "Hello, Alicorn"
			}
		}
	}
	testing.expect(t, button_id != 0 && text_semantic_found && app.count == 0,
		"the starter should use app-owned state, a keyed count button, and accessible text")
	if button_id == 0 { return }

	app.count = 1
	alicorn.invalidate_root(&rt, "hello count changed")
	if !hello_test_describe(&rt, &app) {
		testing.expect(t, false, "the updated Hello state should describe again")
		return
	}
	button_after_id: alicorn.Node_ID
	for id in rt.order {
		node := rt.nodes[id]
		if node.kind == .Button && node.label == "Count: 1" && node.key == "hello.increment" {
			button_after_id = id
		}
	}
	testing.expect(t, button_after_id != 0,
		"the updated count should appear in the explicitly keyed button label")
	testing.expect(t, button_after_id == button_id,
		"the explicit key should preserve the button's retained identity as its label changes")
}
