package main

import "base:runtime"
import "core:fmt"
import "core:slice"
import alicorn "alicorn:runtime"

Process_Memory :: struct {
	private_bytes, working_set_bytes, gpu_local_bytes, gpu_shared_bytes: u64,
}

// Counts heap requests made through context.allocator, which the runtime and
// the renderers capture at creation. Temporary-allocator use is not counted.
Allocation_Counter :: struct {
	backing: runtime.Allocator,
	requests, bytes: u64,
}

counting_allocator_proc :: proc(
	data: rawptr, mode: runtime.Allocator_Mode, size, alignment: int,
	old_memory: rawptr, old_size: int, loc := #caller_location,
) -> ([]byte, runtime.Allocator_Error) {
	counter := cast(^Allocation_Counter)data
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed:
		counter.requests += 1
		counter.bytes += u64(size)
	}
	return counter.backing.procedure(counter.backing.data, mode, size, alignment, old_memory, old_size, loc)
}

counting_allocator :: proc(counter: ^Allocation_Counter) -> runtime.Allocator {
	counter.backing = context.allocator
	return {counting_allocator_proc, counter}
}

REPORTED_STAGES :: [?]alicorn.Runtime_Timing_Stage{
	.Description, .Reconcile, .Measure, .Layout, .Paint, .Composition,
}

// Per measured frame, in nanoseconds.
Samples :: struct {
	encode, completion, turn, cpu: []i64,
	stages: [alicorn.Runtime_Timing_Stage][]i64,
}

samples_make :: proc(frames: int) -> (samples: Samples) {
	samples.encode = make([]i64, frames)
	samples.completion = make([]i64, frames)
	samples.turn = make([]i64, frames)
	samples.cpu = make([]i64, frames)
	for stage in REPORTED_STAGES { samples.stages[stage] = make([]i64, frames) }
	return
}

percentile :: proc(values: []i64, fraction: f64) -> i64 {
	slice.sort(values)
	return values[int(fraction*f64(len(values)-1))]
}

mean :: proc(values: []i64) -> i64 {
	total: i64
	for value in values { total += value }
	return total/i64(len(values))
}

// Appends " name_p50_ns v name_p95_ns v name_p99_ns v" to the report line.
print_percentiles :: proc(name: string, values: []i64) {
	fmt.print("", fmt.tprintf("%s_p50_ns", name), percentile(values, 0.50),
		fmt.tprintf("%s_p95_ns", name), percentile(values, 0.95),
		fmt.tprintf("%s_p99_ns", name), percentile(values, 0.99))
}
