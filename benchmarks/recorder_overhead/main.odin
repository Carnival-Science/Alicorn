package main

import "core:fmt"
import "core:sort"
import "core:time"
import diag "alicorn:host/diagnostics"
import alicorn "alicorn:runtime"

BATCHES :: 31
ITERATIONS :: 100_000

measure :: proc(mode: int, values: ^[1024]u64) -> f64 {
	recorder: diag.Recorder
	slow: diag.Slow_Capture
	sum: u64
	start := time.tick_now()
	for i in 0..<ITERATIONS {
		sample := diag.Sample{timestamp_ns=values[i%1024], app_builds=1}
		if mode > 0 { diag.record(&recorder, sample) }
		if mode > 1 { _ = diag.slow_capture_observe(&slow, &recorder, 16_000_000, 1000, u64(i), true) }
		sum += sample.timestamp_ns
	}
	elapsed := time.duration_nanoseconds(time.tick_diff(start, time.tick_now()))
	if sum == 0 || (mode > 0 && (recorder.sequence == 0 || recorder.samples[(recorder.next_index+255)%256].timestamp_ns != values[(ITERATIONS-1)%1024])) { panic("invalid benchmark") }
	return f64(elapsed)/ITERATIONS
}

measure_wake :: proc(enabled: bool) -> f64 {
	rt := alicorn.new_runtime({0, 0, 100, 100})
	defer alicorn.destroy_runtime(&rt)
	timing: diag.Timing
	telemetry: diag.Text_Event_Telemetry
	recorder: diag.Recorder
	cursor := diag.cursor_init(&rt, &timing, &telemetry)
	start := time.tick_now()
	for i in 0..<ITERATIONS {
		rt.stats.frames_built += 1
		if enabled {
			diag.record_wake(&recorder, &cursor, &rt, &timing, &telemetry,
				alicorn.Cause_Context{kind=.Application}, u64(i), 1)
		}
	}
	elapsed := time.duration_nanoseconds(time.tick_diff(start, time.tick_now()))
	if rt.stats.frames_built != ITERATIONS || (enabled && recorder.sequence != ITERATIONS) {
		panic("invalid wake benchmark")
	}
	return f64(elapsed)/ITERATIONS
}

measure_capture :: proc() {
	source, snapshot: diag.Recorder
	for i in 0..<diag.RECORDER_CAPACITY {
		diag.record(&source, diag.Sample{timestamp_ns=u64(i), app_builds=1})
	}
	copies: [BATCHES]f64
	exports: [BATCHES]f64
	for batch in 0..<BATCHES {
		start := time.tick_now()
		checksum: u64
		for i in 0..<100 {
			source.samples[i].timestamp_ns = u64(batch+i)
			snapshot = source
			checksum += snapshot.samples[i].timestamp_ns
		}
		copies[batch] = f64(time.duration_nanoseconds(time.tick_diff(start, time.tick_now())))/100
		if checksum == 0 { panic("invalid snapshot") }
		start = time.tick_now()
		json := diag.timeline_json(&snapshot)
		exports[batch] = f64(time.duration_nanoseconds(time.tick_diff(start, time.tick_now())))
		if len(json) == 0 { panic("invalid export") }
		delete(json)
	}
	sort.quick_sort(copies[:])
	sort.quick_sort(exports[:])
	fmt.printf("snapshot_copy_ns p50=%.0f p95=%.0f p99=%.0f\n", copies[15], copies[29], copies[30])
	fmt.printf("full_timeline_export_ns p50=%.0f p95=%.0f p99=%.0f\n", exports[15], exports[29], exports[30])
}

main :: proc() {
	values: [1024]u64
	seed := u64(1234567)
	for i in 0..<len(values) {
		seed = seed*6364136223846793005+1442695040888963407
		values[i] = seed >> 16
	}
	results: [3][BATCHES]f64
	for batch in 0..<BATCHES {
		for offset in 0..<3 {
			mode := (batch+offset)%3
			results[mode][batch] = measure(mode, &values)
		}
	}
	names := [3]string{"baseline", "record", "record_and_slow_check"}
	for mode in 0..<3 {
		sort.quick_sort(results[mode][:])
		fmt.printf("%s ns_per_iteration p50=%.2f p95=%.2f p99=%.2f\n",
			names[mode], results[mode][15], results[mode][29], results[mode][30])
	}
	wake: [2][BATCHES]f64
	for batch in 0..<BATCHES {
		for offset in 0..<2 {
			mode := (batch+offset)%2
			wake[mode][batch] = measure_wake(mode == 1)
		}
	}
	for mode in 0..<2 {
		sort.quick_sort(wake[mode][:])
		fmt.printf("wake_recording=%t ns_per_wake p50=%.2f p95=%.2f p99=%.2f\n",
			mode == 1, wake[mode][15], wake[mode][29], wake[mode][30])
	}
	measure_capture()
	fmt.printf("recorder_bytes=%d sample_bytes=%d batches=%d iterations=%d\n",
		size_of(diag.Recorder), size_of(diag.Sample), BATCHES, ITERATIONS)
}
