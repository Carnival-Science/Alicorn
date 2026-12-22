package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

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




describe :: proc(rt: ^alicorn.Runtime, automatic: bool) -> alicorn.Node_ID {
	ctx, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin(&ctx, .Root, key="root", style=alicorn.layout_style(.Column))
	first: alicorn.Node_ID
	for i in 0..<1_000 {
		id: alicorn.Node_ID
		if automatic {
			scope, ok := ui.column_begin(&ctx, key=alicorn.key_u64(u64(i+1)), height=60, overflow=.Scroll_Y, label="viewport")
			if ok { id = scope.node }
			if i == 0 { first = id }
			for j in 0..<3 {
				alicorn.container_begin(&ctx, .Container, key=alicorn.key_u64(u64(j+1)), style=alicorn.layout_style(height=40))
				alicorn.container_end(&ctx)
			}
			ui.column_end(&ctx, scope)
		} else {
			view := alicorn.scroll_region_begin(&ctx, key=alicorn.key_u64(u64(i+1)), axes=.Vertical, content_height=120,
				style=alicorn.layout_style(.Column, height=60, clip=true), label="viewport", focusable=true)
			if i == 0 { first = view.id }
			_ = alicorn.semantic_description(&ctx, .Scroll_View, "viewport", actions=alicorn.semantic_actions_add({}, .Focus))
			for j in 0..<3 {
				alicorn.container_begin(&ctx, .Container, key=alicorn.key_u64(u64(j+1)), style=alicorn.layout_style(height=40))
				alicorn.container_end(&ctx)
			}
			alicorn.scroll_region_end(&ctx)
		}
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return first
}

measure :: proc(automatic: bool, state: ^Bench_Allocator_State) {
	rt := alicorn.new_runtime(alicorn.Rect{0,0,800,600})
	alloc_before := allocation_snapshot(state)
	start := time.now()
	id := describe(&rt, automatic)
	elapsed := time.duration_nanoseconds(time.since(start))
	cold_alloc := allocation_delta(alloc_before, allocation_snapshot(state))
	fmt.println("cold", "auto", automatic, "ns", elapsed, "alloc", cold_alloc.allocations, "bytes", cold_alloc.allocated_bytes,
		"measure", rt.stats.measure_nodes_executed, "layout", rt.stats.layout_nodes_visited)
	before := rt.stats
	alloc_before = allocation_snapshot(state)
	samples: [80]i64
	for i in 0..<len(samples) {
		_ = alicorn.scroll_region_set_offset(&rt, id, 20 if i%2 == 0 else 0)
		start = time.now()
		_ = describe(&rt, automatic)
		samples[i] = time.duration_nanoseconds(time.since(start))
	}
	for i in 1..<len(samples) {
		x := samples[i]
		j := i
		for j > 0 && samples[j-1] > x { samples[j] = samples[j-1]; j -= 1 }
		samples[j] = x
	}
	warm_alloc := allocation_delta(alloc_before, allocation_snapshot(state))
	fmt.println("scroll", "auto", automatic, "p50_ns", samples[39], "p95_ns", samples[75], "p99_ns", samples[79],
		"alloc", warm_alloc.allocations, "bytes", warm_alloc.allocated_bytes,
		"measure", rt.stats.measure_nodes_executed-before.measure_nodes_executed, "layout", rt.stats.layout_nodes_visited-before.layout_nodes_visited,
		"shapes", rt.stats.text_shape_requests-before.text_shape_requests)
	alicorn.destroy_runtime(&rt)
}

main :: proc() {
	state := Bench_Allocator_State{backing=context.allocator}
	context.allocator = bench_allocator(&state)
	if len(os.args) > 1 && os.args[1] == "auto-first" {
		measure(true, &state)
		measure(false, &state)
	} else {
		measure(false, &state)
		measure(true, &state)
	}
	context.allocator = state.backing
}
