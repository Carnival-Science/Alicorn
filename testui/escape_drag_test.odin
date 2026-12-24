#+build !js
package testui

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Escape ends a live drag through the routing the hosts share, and only the
// drag: see application_route_key_down.

@(private="file")
App :: struct {
	started, cancelled, dropped: int,
	pointer_cancels, app_escapes, dialog_escapes: int,
}

@(private="file")
drag_pair :: proc(ctx: ^ui.UI) {
	_, _ = alicorn.button_begin(ctx, "Source", key=alicorn.key_string("source"),
		style=alicorn.layout_style(width=120, height=32))
	_ = alicorn.semantic_bind(ctx, alicorn.Semantic_ID{namespace=701, value=1})
	_ = alicorn.drag_source(ctx, alicorn.Drag_Type(1), alicorn.Semantic_ID{namespace=701, value=1})
	alicorn.button_end(ctx)
	_, _ = alicorn.button_begin(ctx, "Target", key=alicorn.key_string("target"),
		style=alicorn.layout_style(width=120, height=32))
	_ = alicorn.semantic_bind(ctx, alicorn.Semantic_ID{namespace=701, value=2})
	_ = alicorn.drop_target(ctx, alicorn.Drag_Type(1), alicorn.Semantic_ID{namespace=701, value=2}, .On)
	alicorn.button_end(ctx)
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {}

// The drag happens inside a dialog that closes on Escape.
@(private="file")
render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	modal, ok := ui.modal_begin(ctx, "dialog", ui.layout_style(.Column, align=.Center))
	if !ok { return }
	defer ui.modal_end(ctx, modal)
	owner := ui.current_container(ctx)
	_ = ui.interaction_scope(ctx, owner, app, {keys={.Escape}, modal=true})
	for {
		event, found := ui.interaction_event_next(ctx, owner)
		if !found { break }
		if event.kind == .Key { app.dialog_escapes += 1 }
	}
	if ui.panel(ctx, width=300, padding=12, gap=8) { drag_pair(ctx) }
}

@(private="file")
on_drag :: proc(state: rawptr, _: ^alicorn.Runtime, event: alicorn.Drag_Event) {
	app := cast(^App)state
	#partial switch event.kind {
	case .Started: app.started += 1
	case .Cancelled: app.cancelled += 1
	case .Dropped: app.dropped += 1
	}
}

@(private="file")
on_pointer :: proc(state: rawptr, _: ^alicorn.Runtime, event: alicorn.Pointer_Event, _: alicorn.Node_ID) {
	if event.kind == .Cancel { (cast(^App)state).pointer_cancels += 1 }
}

@(private="file")
on_key :: proc(state: rawptr, _: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	if key == .Escape { (cast(^App)state).app_escapes += 1 }
	return false
}

@(private="file")
start :: proc(t: ^testing.T, app: ^App, h: ^Test_Handle(App)) -> bool {
	status: Status
	h^, status = open_host(app, render, width=480, height=360, render_overlays=render_overlays,
		on_key=on_key, on_drag=on_drag, on_pointer=on_pointer)
	return testing.expect_value(t, status, Status.Ok)
}

@(private="file")
center :: proc(h: ^Test_Handle(App), key: string) -> (x, y: f32) {
	id, _ := alicorn.node_by_key(h.runtime, key, .Button)
	bounds := alicorn.layout_node_finalized_geometry(h.runtime, id).bounds
	return bounds.x+bounds.w/2, bounds.y+bounds.h/2
}

@(private="file")
send :: proc(t: ^testing.T, h: ^Test_Handle(App), kind: alicorn.Pointer_Kind, x, y: f32) {
	testing.expect_value(t, step(h, Input{kind=.Pointer, pointer={
		kind=kind, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY,
	}}), Status.Ok)
}

@(private="file")
escape :: proc(t: ^testing.T, h: ^Test_Handle(App), repeat := false) {
	testing.expect_value(t, step(h, Input{kind=.Key, key=.Escape, repeat=repeat}), Status.Ok)
}

@(test)
test_escape_cancels_only_the_live_drag :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer close(&h)
	x, y := center(&h, "source")
	target_x, target_y := center(&h, "target")
	send(t, &h, .Down, x, y)
	send(t, &h, .Move, target_x, target_y)
	if !testing.expect_value(t, app.started, 1) { return }

	escape(t, &h)
	testing.expect(t, app.cancelled == 1 && app.pointer_cancels == 1, "each notification arrives once")
	testing.expect(t, app.dialog_escapes == 0 && app.app_escapes == 0, "nothing else sees that press")
	testing.expect(t, h.runtime.captured_node == 0 && !alicorn.drag_is_active(h.runtime))

	// Holding the key must not go on to close the dialog.
	escape(t, &h, repeat=true)
	escape(t, &h, repeat=true)
	testing.expect(t, app.dialog_escapes == 0 && app.app_escapes == 0)

	// Neither more motion nor the release can finish the cancelled drag.
	send(t, &h, .Move, target_x+2, target_y)
	send(t, &h, .Up, target_x, target_y)
	testing.expect(t, app.dropped == 0 && app.started == 1 && app.cancelled == 1)

	escape(t, &h)
	testing.expect_value(t, app.dialog_escapes, 1)
}

@(test)
test_escape_over_an_unmoved_press_routes_as_before :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer close(&h)
	x, y := center(&h, "source")
	send(t, &h, .Down, x, y)

	escape(t, &h)
	testing.expect(t, app.dialog_escapes == 1 && app.cancelled == 0 && app.pointer_cancels == 0)
	send(t, &h, .Up, x, y)
}
