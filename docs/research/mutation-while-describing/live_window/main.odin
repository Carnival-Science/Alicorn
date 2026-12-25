package main
import "core:fmt"
import "core:os"
import "core:thread"
import "core:time"
import sdl3 "vendor:sdl3"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import web "alicorn:ui/webgpu"

Item :: struct { id: u64 }
App :: struct {
	items: [dynamic]Item, notes: ui.Text_Buffer, query: ui.Text_Buffer, tab: int, dialog, focus_search: bool,
	waker: ui.Application_Waker, worker: ^thread.Thread, stop: bool, step, failed, partial, frames: int, y: f32, built: u64,
}
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=12, gap=8) {
		tabs: [20]ui.Tab_Bar_Item
		for &t, i in tabs { t = {key=u64(i), label="document", selected=i == app.tab} }
		r := ui.tab_bar(ctx, "tabs", tabs[:], {min_tab_width=120, max_tab_width=120, height=30, gap=2}, ui.layout_style(.Row, width=420, height=30))
		if r.action == .Select { app.tab = r.item_index; return }
		if ui.button(ctx, "Find", key="find", width=90) { app.dialog, app.focus_search = true, true }
		_ = ui.text_field(ctx, "Notes", &app.notes, key="notes", width=300)
		if ui.column(ctx, key="log", height=160, overflow=.Scroll_Y) {
			for item in app.items { if row(app, ctx, item) { return } }
		}
		ui.text(ctx, "end of page", key="end")
	}
}
row :: proc(app: ^App, ctx: ^ui.UI, item: Item) -> bool {
	if ui.row(ctx, key=item.id, gap=8) {
		if ui.button(ctx, fmt.tprintf("Delete %d", item.id), key="delete") {
			for other, i in app.items { if other.id == item.id { ordered_remove(&app.items, i); return true } }
		}
		ui.text(ctx, fmt.tprintf("note %d", item.id))
	}
	return false
}
overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if !app.dialog { return }
	d, _ := ui.modal_begin(ctx, "dialog", ui.layout_style(.Column, width=300, height=160, padding=12, gap=8))
	if ui.button(ctx, "Cancel", key="cancel") { app.dialog = false }
	_ = ui.text_field(ctx, "Search", &app.query, key="search")
	if app.focus_search { _ = ui.initial_focus(ctx); app.focus_search = false }
	ui.modal_end(ctx, d)
}
node :: proc(rt: ^alicorn.Runtime, name: string) -> (^alicorn.Node, bool) {
	for _, n in rt.nodes { if n.active { if e, ok := rt.semantic_entities[n.semantic_id]; ok && e.node.label == name { return n, true } } }
	return nil, false
}
log_node :: proc(rt: ^alicorn.Runtime) -> ^alicorn.Node { for _, n in rt.nodes { if n.active && n.kind == .Scroll_Region && n.scroll_axes != .Horizontal && n.bounds.h > 100 { return n } }; return nil }
strip :: proc(rt: ^alicorn.Runtime) -> ^alicorn.Node { for _, n in rt.nodes { if n.active && n.kind == .Scroll_Region && n.bounds.h < 60 { return n } }; return nil }
check :: proc(app: ^App, what: string, ok: bool, detail: string = "") { fmt.printfln("  %s %s %s", "ok  " if ok else "FAIL", what, detail); if !ok { app.failed += 1 } }
window_id :: proc() -> sdl3.WindowID { n: i32; w := sdl3.GetWindows(&n); if n == 0 { return 0 }; defer sdl3.free(w); return sdl3.GetWindowID(w[0]) }
click :: proc(rt: ^alicorn.Runtime, name: string) {
	n, ok := node(rt, name); if !ok { fmt.println("  FAIL no control", name); return }
	x, y := n.bounds.x+n.bounds.w/2, n.bounds.y+n.bounds.h/2
	e: sdl3.Event; e.type = .MOUSE_MOTION; e.motion.windowID = window_id(); e.motion.x, e.motion.y = x, y; _ = sdl3.PushEvent(&e)
	for down in ([2]bool{true, false}) {
		b: sdl3.Event; b.type = .MOUSE_BUTTON_DOWN if down else .MOUSE_BUTTON_UP
		b.button.windowID = window_id(); b.button.button = 1; b.button.down = down; b.button.clicks = 1; b.button.x, b.button.y = x, y; _ = sdl3.PushEvent(&b)
	}
}
focus_name :: proc(rt: ^alicorn.Runtime) -> string { if n, ok := rt.nodes[alicorn.focused_node(rt)]; ok { return rt.semantic_entities[n.semantic_id].node.label }; return "nothing" }
wake :: proc(app: ^App, window: ui.Application_Context) {
	rt := ui.runtime_of(window); app.step += 1
	switch app.step {
	case 1: click(rt, "Notes")
	case 2: e: sdl3.Event; e.type = .TEXT_INPUT; e.text.windowID = window_id(); e.text.text = "typed "; _ = sdl3.PushEvent(&e)
	case 3:
		check(app, "typing", focus_name(rt) == "Notes" && len(app.notes.text) == 9, app.notes.text)
		n := log_node(rt); m: sdl3.Event; m.type = .MOUSE_MOTION; m.motion.windowID = window_id(); m.motion.x, m.motion.y = n.bounds.x+200, n.bounds.y+80; _ = sdl3.PushEvent(&m)
		w: sdl3.Event; w.type = .MOUSE_WHEEL; w.wheel.windowID = window_id(); w.wheel.y = -2; w.wheel.mouse_x, w.wheel.mouse_y = m.motion.x, m.motion.y; _ = sdl3.PushEvent(&w)
	case 4: app.y = log_node(rt).scroll_offset_y; check(app, "wheel scroll", app.y > 0, fmt.tprint(app.y)); app.partial = 0; click(rt, "Delete 6")
	case 5:
		n := log_node(rt)
		check(app, "delete, then return", len(app.items) == 29 && n != nil && n.scroll_offset_y == app.y, fmt.tprintf("items=%d scroll %v -> %v", len(app.items), app.y, n.scroll_offset_y if n != nil else -1))
		check(app, "focus stays beside the deleted row", focus_name(rt) == "Delete 7" || focus_name(rt) == "Delete 5", focus_name(rt))
		check(app, "no partial frame was laid out", app.partial == 0, fmt.tprint(app.partial))
		click(rt, "Find")
	case 6: check(app, "one-shot initial focus", focus_name(rt) == "Search", focus_name(rt)); click(rt, "Cancel")
	case 7: check(app, "focus restored to the opener", focus_name(rt) == "Find", focus_name(rt)); click(rt, "Scroll tabs right")
	case 8: x := strip(rt).scroll_offset_x; check(app, "tab strip scrolls", x > 0, fmt.tprint(x)); click(rt, "Scroll tabs right")
	case 9: x := strip(rt).scroll_offset_x; check(app, "and scrolls again", x > 400, fmt.tprint(x)); click(rt, "Scroll tabs left")
	case 10:
		check(app, "and back", strip(rt).scroll_offset_x < 400, fmt.tprint(strip(rt).scroll_offset_x)); app.partial = 0
		for id, n in rt.nodes { if n.active && n.label == "document" { _ = id } }
		s := strip(rt); e: sdl3.Event; x, y := s.bounds.x+s.bounds.w/2, s.bounds.y+10
		e.type = .MOUSE_MOTION; e.motion.windowID = window_id(); e.motion.x, e.motion.y = x, y; _ = sdl3.PushEvent(&e)
		for down in ([2]bool{true, false}) { b: sdl3.Event; b.type = .MOUSE_BUTTON_DOWN if down else .MOUSE_BUTTON_UP; b.button.windowID = window_id(); b.button.button = 1; b.button.down = down; b.button.clicks = 1; b.button.x, b.button.y = x, y; _ = sdl3.PushEvent(&b) }
	case 11:
		check(app, "switch document, then return", app.tab > 0 && log_node(rt) != nil && log_node(rt).scroll_offset_y == app.y && app.partial == 0, fmt.tprintf("tab=%d scroll=%v partial=%d", app.tab, log_node(rt).scroll_offset_y if log_node(rt) != nil else -1, app.partial))
		app.built = rt.stats.frames_built; app.frames = 0
	case 12: // Only the wake that reads this describes.
		check(app, "idle", rt.stats.frames_built-app.built <= 1 && !rt.hard_error, fmt.tprintf("%d descriptions in 1.2 s, hard error=%v", rt.stats.frames_built-app.built, rt.hard_error))
		fmt.printfln("  %d failed", app.failed); e: sdl3.Event; e.type = .QUIT; _ = sdl3.PushEvent(&e)
	}
}
after :: proc(app: ^App, window: ui.Application_Context) { app.frames += 1; if node_text(ui.runtime_of(window), "end of page") == nil { app.partial += 1 } }
node_text :: proc(rt: ^alicorn.Runtime, s: string) -> ^alicorn.Node { for _, n in rt.nodes { if n.active && n.text == s { return n } }; return nil }
start :: proc(app: ^App, window: ui.Application_Context) {
	app.waker = ui.waker(window)
	app.worker = thread.create_and_start_with_poly_data(app, proc(app: ^App) {
		time.sleep(900*time.Millisecond)
		for i in 0..<12 { if app.stop { return }; ui.wake(app.waker); time.sleep(1200*time.Millisecond if i == 10 else 260*time.Millisecond) }
	})
}
stop :: proc(app: ^App) { app.stop = true; thread.join(app.worker); thread.destroy(app.worker) }
main :: proc() {
	app: App; app.notes, _ = ui.text_buffer("abc"); app.query, _ = ui.text_buffer("")
	for i in 0..<30 { append(&app.items, Item{u64(i)}) }
	p := ui.Program(App){render=render, render_overlays=overlays, on_start=start, on_wake=wake, on_stop=stop, on_after_frame=after}
	if len(os.args) > 1 && os.args[1] == "web" { web.run(&app, p, title="live", width=560, height=420) } else { ui.run(&app, p, title="live", width=560, height=420) }
	os.exit(1 if app.failed > 0 else 0)
}
