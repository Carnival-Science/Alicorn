package main

import "core:fmt"
import "core:mem"
import "core:time"
import alicorn "alicorn:runtime"

SAMPLES :: 80

Bench_Allocator_State :: struct {
	backing: mem.Allocator,
	allocations: u64,
	allocated_bytes: u64,
	frees: u64,
	freed_bytes: u64,
}

bench_allocator_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old_memory: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	state := (^Bench_Allocator_State)(data)
	result, err := state.backing.procedure(state.backing.data, mode, size, alignment, old_memory, old_size, loc)
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		state.allocations += 1
		state.allocated_bytes += u64(size)
	case .Free:
		state.frees += 1
		state.freed_bytes += u64(old_size)
	case .Resize, .Resize_Non_Zeroed:
		state.allocations += 1
		state.allocated_bytes += u64(size)
		if old_memory != nil {
			state.frees += 1
			state.freed_bytes += u64(old_size)
		}
	}
	return result, err
}

bench_allocator :: proc(state: ^Bench_Allocator_State) -> mem.Allocator {
	return mem.Allocator{procedure = bench_allocator_proc, data = state}
}

Alloc_Snapshot :: struct {
	allocations: u64,
	allocated_bytes: u64,
	frees: u64,
	freed_bytes: u64,
}

allocation_snapshot :: proc(state: ^Bench_Allocator_State) -> Alloc_Snapshot {
	return Alloc_Snapshot{state.allocations, state.allocated_bytes, state.frees, state.freed_bytes}
}

allocation_delta :: proc(before, after: Alloc_Snapshot) -> Alloc_Snapshot {
	return Alloc_Snapshot{after.allocations-before.allocations, after.allocated_bytes-before.allocated_bytes, after.frees-before.frees, after.freed_bytes-before.freed_bytes}
}



describe :: proc(rt: ^alicorn.Runtime, count: int, mode: int, extra: bool) -> alicorn.Node_ID {
	ctx, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin(&ctx, .Root, key="root", style=alicorn.layout_style(.Column))
	first: alicorn.Node_ID
	for i in 0..<count {
		if mode == 0 {
			alicorn.container_begin(&ctx, .Container, key=alicorn.key_u64(u64(i+1)), style=alicorn.layout_style(height=20))
			alicorn.container_end(&ctx)
		} else {
			region := alicorn.scroll_region_begin(&ctx, key=alicorn.key_u64(u64(i+1)), axes=.Vertical,
				content_height_auto=true, style=alicorn.layout_style(.Column, height=60, clip=true))
			if i == 0 { first = region.id }
			for j in 0..<3 {
				alicorn.container_begin(&ctx, .Container, key=alicorn.key_u64(u64(j+1)), style=alicorn.layout_style(height=40))
				alicorn.container_end(&ctx)
			}
			if i == count/2 && extra {
				alicorn.container_begin(&ctx, .Container, key="inserted", style=alicorn.layout_style(height=10))
				alicorn.container_end(&ctx)
			}
			alicorn.scroll_region_end(&ctx)
		}
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return first
}

sort_samples :: proc(v: []i64) {
	for i in 1..<len(v) {
		x := v[i]
		j := i
		for j > 0 && v[j-1] > x {
			v[j] = v[j-1]
			j -= 1
		}
		v[j] = x
	}
}

describe_nested :: proc(rt: ^alicorn.Runtime, depth: int) {
	ctx, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ctx, .Root, key="root", style=alicorn.layout_style(.Column))
	for i in 0..<depth {
		_ = alicorn.scroll_region_begin(&ctx, key=alicorn.key_u64(u64(i+1)), axes=.Vertical,
			content_height_auto=true, style=alicorn.layout_style(.Column, height=280, padding=1, clip=true))
	}
	_ = alicorn.text(&ctx, "A long sentence that should wrap when the window changes width and the inner viewport shrinks.",
		text_style=alicorn.Text_Style{overflow=.Wrap})
	for _ in 0..<depth { alicorn.scroll_region_end(&ctx) }
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
}

main :: proc() {
	allocator_state := Bench_Allocator_State{backing=context.allocator}
	context.allocator = bench_allocator(&allocator_state)
	defer context.allocator = allocator_state.backing
	for count in ([2]int{10_000, 1_000}) {
		mode := 0 if count == 10_000 else 1
		rt := alicorn.new_runtime(alicorn.Rect{0,0,800,600})
		alloc_before := allocation_snapshot(&allocator_state)
		start := time.now()
		id := describe(&rt, count, mode, false)
		cold := time.duration_nanoseconds(time.since(start))
		cold_alloc := allocation_delta(alloc_before, allocation_snapshot(&allocator_state))
		fmt.println("cold", "nodes", count, "elapsed_ns", cold, "retained", len(rt.nodes), "measure", rt.stats.measure_nodes_executed, "layout", rt.stats.layout_nodes_visited, "alloc", cold_alloc.allocations, "bytes", cold_alloc.allocated_bytes)
		samples: [SAMPLES]i64
		before := rt.stats
		alloc_before = allocation_snapshot(&allocator_state)
		for i in 0..<SAMPLES {
			if mode == 1 {
				_ = alicorn.scroll_region_set_offset(&rt, id, 20 if i%2 == 0 else 0)
			} else {
				alicorn.invalidate_root(&rt, "benchmark unchanged")
			}
			started := time.now()
			_ = describe(&rt, count, mode, false)
			samples[i] = time.duration_nanoseconds(time.since(started))
		}
		sort_samples(samples[:])
		warm_alloc := allocation_delta(alloc_before, allocation_snapshot(&allocator_state))
		fmt.println("warm", "nodes", count, "p50_ns", samples[39], "p95_ns", samples[75], "p99_ns", samples[79],
			"measure", rt.stats.measure_nodes_executed-before.measure_nodes_executed,
			"layout", rt.stats.layout_nodes_visited-before.layout_nodes_visited,
			"shapes", rt.stats.text_shape_requests-before.text_shape_requests, "alloc", warm_alloc.allocations, "bytes", warm_alloc.allocated_bytes)
		if mode == 1 {
			before = rt.stats
			alicorn.invalidate_root(&rt, "benchmark insertion")
			started := time.now()
			_ = describe(&rt, count, mode, true)
			fmt.println("insert", "elapsed_ns", time.duration_nanoseconds(time.since(started)), "measure", rt.stats.measure_nodes_executed-before.measure_nodes_executed, "layout", rt.stats.layout_nodes_visited-before.layout_nodes_visited)
		}
		alicorn.destroy_runtime(&rt)
	}
	for depth in ( [4]int{8, 16, 32, 64} ) {
		rt := alicorn.new_runtime(alicorn.Rect{0,0,800,600})
		_ = alicorn.text_engine_load_font(&rt.text_engine, #load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf"))
		describe_nested(&rt, depth)
		samples: [SAMPLES]i64
		before := rt.stats
		for i in 0..<SAMPLES {
			rt.viewport.w = 800 if i%2 == 0 else 420
			alicorn.invalidate_root(&rt, "nested resize")
			start := time.now()
			describe_nested(&rt, depth)
			samples[i] = time.duration_nanoseconds(time.since(start))
		}
		sort_samples(samples[:])
		fmt.println("nested_resize", "depth", depth, "p50_ns", samples[39], "p95_ns", samples[75], "p99_ns", samples[79],
			"measure", rt.stats.measure_nodes_executed-before.measure_nodes_executed,
			"layout", rt.stats.layout_nodes_visited-before.layout_nodes_visited,
			"shapes", rt.stats.text_shape_requests-before.text_shape_requests)
		alicorn.destroy_runtime(&rt)
	}
}
