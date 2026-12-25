package testui
import "core:fmt"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file") Case :: enum { Nested_Return, Tab_Scroll, Motion_Once, Visible_Range, Begin_End_Return, Region_Return, Queue, After_Frame, Virtual_Semantics }
@(private="file") App :: struct {
	c: Case, clicked, gone, open: bool, passes, late, always, hook: int, panel_h: f32,
	field: ui.Text_Buffer, strip, panel, scope: ui.Node_ID, tabs: [30]ui.Tab_Bar_Item,
	want, handled, partial, frames: int, rev: u64, motion_status: alicorn.Motion_Runtime_Status,
}
@(private="file") late :: proc(s: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)s; app.late += 1
	if n, ok := rt.nodes[app.panel]; ok { app.panel_h = n.bounds.h }
}
@(private="file") every :: proc(s: rawptr, rt: ^alicorn.Runtime) { (cast(^App)s).always += 1 }
@(private="file") tail :: proc(app: ^App, ctx: ^ui.UI) {
	_ = ui.text_field(ctx, "Notes", &app.field, key="notes")
	if ui.column(ctx, key="log", height=60, overflow=.Scroll_Y) { for i in 0..<20 { ui.text(ctx, "line", key=u64(i)) } }
}
@(private="file") nested :: proc(app: ^App, ctx: ^ui.UI) -> bool {
	if ui.column(ctx, key="outer") { if ui.row(ctx, key="inner") {
		if !app.gone && ui.button(ctx, "Go", key="go") { app.gone = true; return true }
	} }
	return false
}
@(private="file") render :: proc(app: ^App, ctx: ^ui.UI) {
	app.passes += 1; rt := ctx.runtime
	switch app.c {
	case .Nested_Return: if nested(app, ctx) { return }; tail(app, ctx)
	case .Begin_End_Return:
		r, _ := ui.row_begin(ctx, key="r")
		if !app.gone && ui.button(ctx, "Go", key="go") { app.gone = true; return }
		ui.row_end(ctx, r); tail(app, ctx)
	case .Tab_Scroll: _ = ui.tab_bar(ctx, "tabs", app.tabs[:], {min_tab_width=120, max_tab_width=120, height=30, gap=2}, ui.layout_style(.Row, width=300, height=30))
	case .Motion_Once:
		go := ui.button(ctx, "Go", key="go")
		if ui.column(ctx, key="card", width=50, height=20) { app.panel = ui.current_container(ctx); ui.text(ctx, "card") }
		if go { app.motion_status = ui.motion(ctx, app.panel, ui.Motion_Target{opacity=0.5, has_opacity=true}, .Snap) }
	case .Visible_Range:
		go := ui.button(ctx, "Go", key="go")
		s := alicorn.scroll_region_begin(ctx, key=ui.key_string("s"), content_width=2000, content_height=30, line_width=10, line_height=10, style=ui.layout_style(.Row, width=100, height=30, clip=true), axes=.Horizontal, scrollbars=.Hidden)
		app.strip = s.id
		if ui.row(ctx, key="wide", width=2000, height=20) { ui.text(ctx, "x") }
		alicorn.scroll_region_end(ctx)
		if go { alicorn.scroll_region_request_visible_range_x(rt, s.id, 900, 950) }
	case .Region_Return:
		id, reused := alicorn.region_begin(ctx, "reg", app.rev)
		if !reused {
			defer alicorn.region_end(ctx, id, reused, 0)
			if app.clicked && !app.gone { app.gone = true }
			if ui.button(ctx, "Go", key="go") { return }
			ui.text(ctx, "after the button")
		}
	case .Queue:
		if ui.column(ctx, key="q", width=20, height=20) { app.scope, _ = ui.interaction_scope_current(ctx, app, {pointers={.Primary_Down}})
			if _, found := ui.interaction_event_next(ctx, app.scope); found { app.handled += 1; return } }
		tail(app, ctx)
	case .After_Frame:
		_ = ui.after_frame(ctx, app, every)
		if ui.button(ctx, "Go", key="go") { app.open = true; _ = ui.after_frame(ctx, app, late) }
		if app.open { if ui.column(ctx, key="panel", height=77) { app.panel = ui.current_container(ctx) } }
	case .Virtual_Semantics:
		if ui.column(ctx, key="list", height=20) {
			go := ui.button(ctx, "Go", key="go")
			if go {
				if ui.column(ctx, key="tmp") {
					col := alicorn.semantic_collection_begin(ctx, ui.current_container(ctx), {9, 1}, .List, "tmp", 5)
					for i in 0..<5 { _ = alicorn.semantic_collection_virtual_item(ctx, col, u64(i), {id={9, u64(10+i)}, role=.List_Item, label="ghost"}) }
				}
			}
		}
	}
}
@(private="file") hook :: proc(s: rawptr, rt: ^alicorn.Runtime) { (cast(^App)s).hook += 1 }
@(private="file") log_y :: proc(rt: ^alicorn.Runtime) -> f32 { for _, n in rt.nodes { if n.active && n.kind == .Scroll_Region { return n.scroll_offset_y } }; return -1 }
@(private="file") log_x :: proc(rt: ^alicorn.Runtime) -> f32 { r := f32(-1); for _, n in rt.nodes { if n.active && n.kind == .Scroll_Region { r = max(r, n.scroll_offset_x) } }; return r }

@(private="file") run :: proc(t: ^testing.T, c: Case, queued := 0) {
	app := App{c=c, rev=1}; app.field, _ = ui.text_buffer("abc"); defer ui.text_buffer_destroy(&app.field)
	for &tab, i in app.tabs { tab = {key=u64(i), label="tab", selected=i==0} }
	h, st := open_host(&app, render, check_stale=false)
	if st != .Ok { fmt.println("OPEN", c, st); return }
	defer close(&h)
	h.hook_state = &app; h.on_after_frame = hook
	rt := h.runtime
	if c == .Nested_Return || c == .Begin_End_Return || c == .Queue {
		_ = click(&h, "Notes"); _ = step(&h, Input{kind=.Text_Commit, text="Z"})
		for _, n in rt.nodes { if n.active && n.kind == .Scroll_Region { alicorn.process_scroll(rt, {x=n.bounds.x+5, y=n.bounds.y+5, delta_y=-3}) } }
		_ = advance_time(&h, 16_000_000)
	}
	before_y := log_y(rt); app.passes, app.always, app.late, app.hook = 0, 0, 0, 0
	d0 := rt.stats.descriptions_discarded
	s: Status
	if c == .Queue {
		for _ in 0..<queued { record: type_of(rt.interaction_events[0]); record.owner = app.scope; append(&rt.interaction_events, record) }
		alicorn.invalidate_root(rt, "q"); s = advance_time(&h, 16_000_000)
		partial := log_y(rt) == -1
		turns := 1
		for rt.invalidated && turns < 9 { _ = advance_time(&h, 16_000_000); turns += 1 }
		fmt.printfln("CASE Queue n=%d first=%v partial_after_turn1=%v turns=%d handled=%d passes=%d scroll %v->%v", queued, s, partial, turns, app.handled, app.passes, before_y, log_y(rt))
		return
	}
	#partial switch c {
	case .Tab_Scroll: s = click(&h, "Scroll tabs right")
	case: if c == .Region_Return { app.rev = 1 }; s = click(&h, "Go")
	}
	ghosts := 0
	for _, e in rt.semantic_entities { if e.node.label == "ghost" { ghosts += 1 } }
	extra := false; for _, n in rt.nodes { if n.active && strings.contains(n.text, "after the button") { extra = true } }
	fmt.printfln("CASE %v %v passes=%d discarded=%d scrolly %v->%v x=%v focus=%v field=%q after{{once=%d saw=%v always=%d hook=%d}} region_tail=%v ghosts=%d motion=%v opacity=%v msg=%q",
		c, s, app.passes, rt.stats.descriptions_discarded-d0, before_y, log_y(rt), log_x(rt), rt.focused != 0, app.field.text, app.late, app.panel_h, app.always, app.hook, extra, ghosts, app.motion_status, alicorn.motion_composition_values(rt, app.panel).opacity, hard_error_text(&h))
}
@(test) discard_hazards :: proc(t: ^testing.T) {
	for c in Case { if c != .Queue { run(t, c) } }
	for n in 1..=6 { run(t, .Queue, n) }
}
