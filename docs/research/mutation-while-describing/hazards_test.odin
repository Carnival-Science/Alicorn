package main
import "core:testing"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "base:runtime"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import testui "alicorn:testui"

// Freed bytes become 'X' and stay mapped, so a later read is visible, not fatal.
// QUARANTINE keeps them intact until the description has ended.
quarantine: bool
rt_now: ^alicorn.Runtime
held: [dynamic][]u8
scribble_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	h := runtime.heap_allocator()
	#partial switch mode {
	case .Free:
		if old == nil { return nil, nil }
		// strings and slices pass their size
		if quarantine && alicorn.description_is_open(rt_now) { append(&held, mem.byte_slice(old, old_size)); return nil, nil }
		mem.set(old, 'X', old_size)
		return nil, nil
	case .Resize, .Resize_Non_Zeroed:
		fresh, err := h.procedure(h.data, .Alloc, size, alignment, nil, 0, loc)
		if err != nil { return nil, err }
		mem.copy(raw_data(fresh), old, min(size, old_size))
		_, _ = scribble_proc(data, .Free, 0, 0, old, old_size, loc)
		return fresh, nil
	}
	return h.procedure(h.data, mode, size, alignment, old, old_size, loc)
}

Doc :: struct { id: int, title: string }
App :: struct { docs: [dynamic]Doc, variant: string, field: ui.Text_Buffer, app_read_freed, rt_read_freed: bool, log: ui.Node_ID, passes: int }

delete_doc :: proc(app: ^App, id: int) {
	for d, i in app.docs { if d.id == id { delete(d.title, app.docs.allocator); ordered_remove(&app.docs, i); return } }
}
row :: proc(app: ^App, ctx: ^ui.UI, d: Doc) -> bool {
	gone := false
	if ui.key_scope(ctx, u64(d.id)) { if ui.button(ctx, d.title, height=20) { delete_doc(app, d.id); gone = true } }
	return gone
}
render :: proc(app: ^App, ctx: ^ui.UI) {
	rt_now = ctx.runtime
	app.passes += 1
	_ = ui.after_frame(ctx, app, look)
	switch app.variant {
	case "loop":   for d in app.docs { row(app, ctx, d) }
	case "return": for d in app.docs { if row(app, ctx, d) { return } }
	case "slice":  for d in app.docs[:] { row(app, ctx, d) }
	case "index":  n := len(app.docs); for i in 0..<n { row(app, ctx, app.docs[i]) }
	case "inline":
		if ui.column(ctx, key="list") {
			if list, ok := ui.virtual_list(ctx, len(app.docs), row_height=20, height=90, grow=0, key="docs"); ok {
				for i in list.first..<list.last {
					d := app.docs[i]
					if ui.key_scope(ctx, u64(d.id)) {
						if ui.button(ctx, d.title, height=20) { delete_doc(app, d.id); return }
					}
				}
			}
		}
	case "after":  for d in app.docs { row(app, ctx, d); s := fmt.tprintf("%s", d.title); if strings.contains(s, "XX") { app.app_read_freed = true }
		ui.text(ctx, s, key=u64(1000+d.id)) }
	case "form":   r := ui.text_field(ctx, "New", &app.field, key="new"); if r.submitted { ui.text_buffer_set(&app.field, "") }
	}
	if ui.column(ctx, key="log", height=60, overflow=.Scroll_Y) { for i in 0..<20 { ui.text(ctx, "line", key=u64(i)) } }
}
look :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	for _, n in rt.nodes { if n.active && (strings.contains(n.label, "XX") || strings.contains(n.text, "XX")) { app.rt_read_freed = true } }
}
log_offset :: proc(rt: ^alicorn.Runtime) -> f32 {
	for _, n in rt.nodes { if n.active && n.kind == .Scroll_Region { return n.scroll_offset_y } }
	return -1
}

@(test)
run_variant :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	quarantine = os.get_env("QUARANTINE", context.temp_allocator) != ""
	mine := mem.Allocator{scribble_proc, nil}
	app := App{variant=os.get_env("VARIANT", context.temp_allocator)}
	app.docs = make([dynamic]Doc, mine)
	app.field, _ = ui.text_buffer("a typed line of text", mine)
	for i in 1..=4 { append(&app.docs, Doc{i, strings.clone(fmt.tprintf("document %d", i), mine)}) }
	h, st := testui.open(&app, render)
	testing.expect_value(t, st, testui.Status.Ok)
	for _, n in h.runtime.nodes { if n.active && n.kind == .Scroll_Region { b := n.bounds; alicorn.process_scroll(h.runtime, {x=b.x+5, y=b.y+5, delta_y=-40}) } }
	_ = testui.advance_time(&h, 16_000_000)
	before := log_offset(h.runtime)
	app.passes = 0
	r: testui.Status
	if app.variant == "form" {
		f := testui.find(&h, {role=.Text_Field, match_role=true}); if f.match != .Unique { f = testui.find(&h, {name="New", match_name=true}) }
		_ = testui.click(&h, &f.element); app.passes = 0; app.rt_read_freed = false
		r = testui.step(&h, testui.Input{kind=.Key, key=.Return})
	} else {
		b := testui.find(&h, {role=.Button, name="document 2", match_role=true, match_name=true})
		r = testui.click(&h, &b.element)
	}
	w := testui.last_turn(&h).work
	fmt.printfln("RESULT %-7s status=%v passes=%d runtime_read_freed=%v app_read_freed=%v scroll %v->%v layout=%d shape=%d reconciled=%d", app.variant, r, app.passes, app.rt_read_freed, app.app_read_freed, before, log_offset(h.runtime), w.layout_nodes_visited, w.text_shape_requests, w.reconcile_nodes_visited)
}
