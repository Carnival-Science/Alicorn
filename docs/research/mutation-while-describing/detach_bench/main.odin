package main
// Cost of a click on the first or last row of a list, and of a description without input.
import "core:fmt"
import "core:slice"
import "core:time"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"
ROWS :: 1000
App :: struct { titles: [ROWS]string, clicks: int }
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, height=600) { for title, i in app.titles {
		if ui.row(ctx, key=u64(i)) { ui.text(ctx, title); if ui.button(ctx, "Open") { app.clicks += 1 } }
	} }
}
main :: proc() {
	app := new(App)
	for &t, i in app.titles { t = fmt.aprintf("Quarterly report number %04d", i) }
	h, st := testui.open(app, render, width=800, height=640, interaction_update_policy=.Explicit)
	assert(st == .Ok)
	pass :: proc(app: ^App, rt: ^alicorn.Runtime) -> time.Duration {
		alicorn.invalidate_root(rt, "bench")
		t := time.tick_now()
		ctx, _ := alicorn.begin_frame(rt)
		alicorn.container_begin(&ctx, .Root, key=alicorn.key_string("bench-root"), style=alicorn.layout_style())
		render(app, &ctx)
		alicorn.container_end(&ctx)
		d := time.tick_since(t)
		alicorn.end_frame(&ctx)
		return d
	}
	_ = pass(app, h.runtime)
	ids: [dynamic]alicorn.Node_ID
	for id in h.runtime.order { if h.runtime.nodes[id].kind == .Button { append(&ids, id) } }
	assert(len(ids) == ROWS)
	for name, which in ([3]string{"no input", "first row", "last row"}) {
		ns := make([dynamic]f64); strs, bytes: u64
		for turn in 0..<220 {
			s0, b0 := h.runtime.stats.described_strings_copied, h.runtime.stats.described_string_bytes_copied
			if which > 0 { h.runtime.activation_node = ids[0 if which == 1 else ROWS-1]; h.runtime.activation_sequence += 1 }
			d := pass(app, h.runtime)
			if turn < 20 { continue }
			append(&ns, f64(time.duration_microseconds(d)))
			strs = h.runtime.stats.described_strings_copied-s0; bytes = h.runtime.stats.described_string_bytes_copied-b0
		}
		slice.sort(ns[:])
		fmt.printfln("%-10s describe p50=%.0fus p95=%.0fus strings=%d bytes=%d clicks=%d", name, ns[100], ns[190], strs, bytes, app.clicks)
	}
}
