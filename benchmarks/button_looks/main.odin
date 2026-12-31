package main

// Issue #347: what a component-owned button look costs next to a built-in
// variant. No window, GPU or host; one Runtime described directly.
//
//   odin build benchmarks/button_looks -collection:alicorn=. <accesskit> -o:speed
//   out/button_looks.exe [turns]

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:time"
import alicorn "alicorn:runtime"

Counting :: struct { backing: mem.Allocator, count: int }

counting_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	counting := cast(^Counting)data
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed: counting.count += 1
	}
	return counting.backing.procedure(counting.backing.data, mode, size, alignment, old, old_size, loc)
}

Scenario :: enum { Describe, Select, Hover, Theme, Idle }

theme_for :: proc(turn: int) -> alicorn.Style_Theme {
	theme := bench_theme()
	theme.colors[int(alicorn.Style_Color_Role.Subtle_Surface)] = alicorn.color_rgb(0x202020 if turn%2 == 0 else 0x303030)
	return theme
}

describe :: proc(rt: ^alicorn.Runtime, theme: alicorn.Style_Theme_ID, labels: []string, selected: int, own: bool) {
	alicorn.invalidate_root(rt, "bench")
	ui, _ := alicorn.begin_frame(rt)
	alicorn.container_begin(&ui, .Root, key="root", style=alicorn.layout_style(.Column))
	scope := alicorn.style_environment_push(&ui, alicorn.Style_Environment{theme=theme})
	for label, index in labels {
		_ = bench_button(&ui, label, alicorn.key_u64(u64(index)+1), alicorn.Button_State{selected=index == selected}, index, own)
	}
	alicorn.style_environment_pop(&ui, scope)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	free_all(context.temp_allocator)
}

run :: proc(count, turns: int, own: bool, scenario: Scenario) {
	counting := Counting{backing=context.allocator}
	context.allocator = {procedure=counting_proc, data=&counting}
	labels := make([]string, count)
	for &label, index in labels { label = fmt.aprintf("Row %d", index%64) }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 400, 100000})
	theme := alicorn.style_theme_register(&rt, theme_for(0))
	for turn in 0..<4 { describe(&rt, theme, labels, turn, own) }
	samples := make([]f64, turns)
	counting.count = 0
	hits, resolutions, layouts := rt.stats.style_cache_hits, rt.stats.style_resolutions, rt.stats.layout_nodes_visited
	_, _, _ = hits, resolutions, layouts
	for turn in 0..<turns {
		start := time.tick_now()
		switch scenario {
		case .Describe: describe(&rt, theme, labels, 3, own)
		case .Select:   describe(&rt, theme, labels, turn%count, own)
		case .Hover:
			_ = alicorn.process_pointer(&rt, alicorn.Pointer_Event{kind=.Move, x=10, y=f32(turn%count)*30+5})
			describe(&rt, theme, labels, 3, own)
		case .Theme:
			assert(alicorn.style_theme_replace(&rt, theme, theme_for(turn+1)) == .Replaced)
			describe(&rt, theme, labels, 3, own)
		case .Idle:
			ui, ok := alicorn.begin_frame(&rt)
			assert(!ok)
			_ = ui
		}
		samples[turn] = f64(time.duration_nanoseconds(time.tick_since(start)))/f64(count)
	}
	allocations := counting.count
	slice.sort(samples)
	fmt.printfln("%-9v %-5d %-8s p10 %7.1f p50 %7.1f ns/button, %6.2f allocations/turn, looks resolved %d",
		scenario, count, "own" if own else "built-in", samples[turns/10], samples[turns/2], f64(allocations)/f64(turns), rt.stats.style_resolutions)
	alicorn.destroy_runtime(&rt)
}

main :: proc() {
	turns := 120
	if len(os.args) > 1 { turns = strconv.parse_int(os.args[1]) or_else turns }
	fmt.printfln("sizes: Node %d, Description %d, Button_Recipe %d, Style_Theme %d", size_of(alicorn.Node), size_of(alicorn.Description), size_of(alicorn.Button_Recipe), size_of(alicorn.Style_Theme))
	for count in ([]int{1000, 10000}) {
		for scenario in ([]Scenario{.Describe, .Select, .Hover, .Theme}) {
			for own in ([]bool{false, true}) { run(count, turns if count == 1000 else max(turns/6, 10), own, scenario) }
		}
	}
}
