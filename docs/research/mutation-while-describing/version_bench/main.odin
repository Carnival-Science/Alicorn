package main
// One source for v0.2.7, master and #324: only calls that all three have.
import "core:fmt"
import "core:slice"
import "core:time"
import alicorn "alicorn:runtime"
import "alicorn:testui"
import ui "alicorn:ui"
N :: 1000
App :: struct { on: [N]bool, passes, clicks: int, mode: enum { Rows, Return, Type, Slider, Idle }, gone: bool, field: ui.Text_Buffer, level: f32 }
render :: proc(app: ^App, ctx: ^ui.UI) {
	app.passes += 1
	if app.mode == .Return {
		if !app.gone && ui.button(ctx, "Delete", key=u64(1)) { app.gone = true; return }
	}
	if app.mode == .Type { _ = ui.text_field(ctx, "Notes", &app.field, key=u64(2)) }
	if app.mode == .Slider { if ui.slider_f32(ctx, "Level", &app.level, 0, 1000, key=u64(3), width=300) { app.clicks += 1 } }
	if ui.scroll_column(ctx, "list", key=u64(4), height=300) { for &on, i in app.on {
		if ui.row(ctx, key=u64(i), gap=4) {
			if ui.button(ctx, fmt.tprintf("item %d", i)) { on = !on; app.clicks += 1 }
			ui.text(ctx, "on" if on else "off")
		}
	} }
}
scroll_y :: proc(rt: ^alicorn.Runtime) -> f32 { for _, n in rt.nodes { if n.active && n.kind == .Scroll_Region { return n.scroll_offset_y } }; return -1 }
open :: proc(app: ^App) -> testui.Test_Handle(App) {
	when #config(HAS_STALE, true) { h, _ := testui.open(app, render, check_stale=false); return h } else { h, _ := testui.open(app, render); return h }
}
main :: proc() {
	for mode in ([]type_of(App{}.mode){.Rows, .Type, .Slider}) {
		app := new(App); app.mode = mode; app.field, _ = ui.text_buffer("abc")
		h := open(app)
		if mode == .Type { f := testui.find(&h, {name="Notes", match_name=true}); _ = testui.click(&h, &f.element) }
		times: [200]f64; passes: int; nodes: u64
		app.clicks = 0
		for &t, i in times {
			f := testui.find(&h, {name="item 3" if mode == .Rows else ("Notes" if mode == .Type else "Level"), match_name=true})
			free_all(context.temp_allocator)
			app.passes = 0; before := h.runtime.stats.reconcile_nodes_visited
			a := time.tick_now()
			switch mode {
			case .Rows: _ = testui.click(&h, &f.element)
			case .Type: _ = testui.step(&h, {kind=.Text_Commit, text="x"})
			case .Slider: _ = testui.step(&h, {kind=.Key, key=.Right if i < 100 else .Left})
				if i == 0 { _ = testui.click(&h, &f.element) }
			case .Return, .Idle:
			}
			t = time.duration_milliseconds(time.tick_since(a)); passes = app.passes; nodes = h.runtime.stats.reconcile_nodes_visited-before
		}
		slice.sort(times[:])
		fmt.printfln("%v described=%d nodes=%d median=%.2f p25=%.2f p75=%.2f delivered=%d", mode, passes, nodes, times[100], times[50], times[150], app.clicks)
		testui.close(&h)
	}
	app := new(App); app.mode = .Return; h := open(app)
	for _, n in h.runtime.nodes { if n.active && n.kind == .Scroll_Region { alicorn.process_scroll(h.runtime, {x=n.bounds.x+5, y=n.bounds.y+5, delta_y=-3}) } }
	_ = testui.advance_time(&h, 16_000_000)
	before := scroll_y(h.runtime); f := testui.find(&h, {name="Delete", match_name=true}); st := testui.click(&h, &f.element)
	fmt.printfln("Early return: %v deleted=%v scroll %v -> %v", st, app.gone, before, scroll_y(h.runtime))
	frames := h.runtime.stats.frames_built; for _ in 0..<100 { _ = testui.advance_time(&h, 16_000_000) }
	fmt.printfln("Idle: %d descriptions in 100 ticks", h.runtime.stats.frames_built-frames)
}
