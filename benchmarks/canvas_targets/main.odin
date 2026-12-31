package main

// How much it costs that marks of a drawing can be pointed at (#339), against
// drawing them alone and against a button for each. The marks are small squares
// spread over a window. Times are medians in microseconds.

import "core:fmt"
import "core:slice"
import "core:time"
import a "alicorn:runtime"
import ui "alicorn:ui"

Mode :: enum { Drawing, Targets, Targets_In_Region, Buttons }
WIDTH, HEIGHT :: f32(1600), f32(900)
// One canvas has room for this many squares.
SQUARES :: 40_000

Scene :: struct { mode: Mode, places: [][2]f32, names: []string, current: ui.Canvas_Target_ID, hovered: ui.Canvas_Target_ID }

describe :: proc(rt: ^a.Runtime, s: ^Scene) -> bool {
	ctx := a.begin_frame(rt) or_return
	a.container_begin(&ctx, .Root, key="root", style=a.layout_style(.Column, width=WIDTH, height=HEIGHT))
	if s.mode == .Buttons {
		for place, i in s.places {
			id, _ := a.button_begin(&ctx, s.names[i], key=a.key_u64(u64(i+1)), presentation=.Custom, style=ui.layout_style(width=5, height=5))
			_ = a.position_child(&ctx, id, a.positioned(place.x, place.y))
			a.button_end(&ctx)
		}
	} else {
		reused: bool
		region: ui.Node_ID
		if s.mode == .Targets_In_Region { region, reused = a.region_begin(&ctx, "marks", 1, style=a.layout_style(width=WIDTH, height=HEIGHT)) }
		if !reused { marks(&ctx, s) }
		if s.mode == .Targets_In_Region { a.region_end(&ctx, region, reused, 0) }
		// What the pointer changes is a drawing of its own.
		if c := ui.canvas(&ctx, "over", width=WIDTH, height=HEIGHT); c.open {
			_ = a.position_child(&ctx, c.node, a.positioned(0, 0))
			node: ui.Node_ID
			node, s.hovered = ui.canvas_hovered(&ctx)
			if s.hovered != 0 {
				at, _, _ := a.canvas_target_info(rt, node, s.hovered)
				ui.ring(&c, {at.x/WIDTH, at.y/HEIGHT}, 8, {1, 1, 1, 1}, 2)
			}
		}
	}
	a.container_end(&ctx)
	a.end_frame(&ctx)
	return true
}

marks :: proc(ctx: ^ui.UI, s: ^Scene) {
	first := 0
	for part := 0; first < len(s.places); part += 1 {
		if c := ui.canvas(ctx, fmt.tprintf("marks-%d", part), width=WIDTH, height=HEIGHT); c.open {
			_ = a.position_child(ctx, c.node, a.positioned(0, 0))
			ui.canvas_transform_push(&c, {0, 0}, {1/WIDTH, 1/HEIGHT})
			for place in s.places[first:min(len(s.places), first+SQUARES)] {
				ui.rectangle(&c, {place.x, place.y, 5, 5}, {0.6, 0.9, 0.7, 1})
			}
			first += SQUARES
			if s.mode != .Drawing && first >= len(s.places) {
				_ = ui.canvas_targets(&c, {label="Marks", current=s.current, reach=12})
				for event in ui.canvas_event_next(&c) { if event.kind == .Current { s.current = event.target } }
				for place, i in s.places { ui.canvas_target(&c, ui.Canvas_Target_ID(i+1), {place.x+2.5, place.y+2.5}, 0, s.names[i]) }
			}
			ui.canvas_transform_pop(&c)
		}
	}
}

median :: proc(times: []time.Duration) -> f64 {
	slice.sort(times)
	return time.duration_microseconds(times[len(times)/2])
}

run :: proc(count: int, mode: Mode, turns: int) {
	places, names := make([][2]f32, count), make([]string, count)
	defer { for name in names { delete(name) }; delete(names); delete(places) }
	seed := u32(1)
	next :: proc(seed: ^u32) -> f32 { seed^ = seed^*1664525+1013904223; return f32(seed^>>8)/f32(1<<24) }
	for &place, i in places { place = {next(&seed)*(WIDTH-5), next(&seed)*(HEIGHT-5)}; names[i] = fmt.aprintf("Mark %d", i+1) }
	rt := a.new_runtime({0, 0, WIDTH, HEIGHT})
	defer a.destroy_runtime(&rt)
	s := Scene{mode=mode, places=places, names=names, current=1}
	turn :: proc(rt: ^a.Runtime, s: ^Scene) -> bool {
		built := describe(rt, s)
		a.gpu_surface_frame_consumed(rt)
		a.presentation_frame_consumed(rt)
		free_all(context.temp_allocator)
		return built
	}
	start := time.tick_now()
	a.invalidate_root(&rt, "first")
	_ = turn(&rt, &s)
	first := time.duration_milliseconds(time.tick_since(start))
	times := make([]time.Duration, turns)
	defer delete(times)
	again: f64
	for &t in times {
		a.invalidate_root(&rt, "again")
		start = time.tick_now()
		_ = turn(&rt, &s)
		t = time.tick_since(start)
	}
	again = median(times)
	if mode == .Drawing { fmt.printfln("%6d %-18v first %8.2f ms  again %9.1f us", count, mode, first, again); return }
	// To another mark, with whatever that makes the application do.
	pointer := make([]time.Duration, turns)
	defer delete(pointer)
	for &t, i in times {
		place := places[(i*7919)%count]
		start = time.tick_now()
		_ = a.application_route_pointer(&rt, nil, nil, nil, {kind=.Move, x=place.x+2.5, y=place.y+2.5})
		pointer[i] = time.tick_since(start)
		_ = turn(&rt, &s)
		t = time.tick_since(start)
	}
	find, hover := median(pointer), median(times)
	fmt.printfln("%6d %-18v first %8.2f ms  again %9.1f us  pointer %8.1f us  hover %9.1f us  nodes %d", count, mode, first, again, find, hover, len(rt.nodes))
}

main :: proc() {
	for count in ([?]int{200, 1000, 10_000, 100_000}) {
		for mode in Mode {
			if mode == .Buttons && count > 10_000 { continue }
			run(count, mode, 100 if count < 10_000 else 24)
		}
	}
}
