package main

// Issue #145 research fixture. Two headless questions:
//
//   1. Would shedding decorative motion make a frame that also carries direct
//      manipulation materially cheaper?
//   2. Does a signal with its own timestamps need a second clock in Alicorn?
//
// This measures CPU work on the UI thread only. It says nothing about GPU time,
// compositor present timing or input-to-photon latency.
//
//   odin run benchmarks/motion_qos -o:speed

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:time"
import alicorn "../../runtime"

FRAME_NS :: i64(16_666_667)
FRAMES :: 600
WARMUP :: 60

Decorative_Policy :: enum {
	// Every decorative response runs and is sampled each frame.
	Animate,
	// Decorative targets are applied with .Snap: the shedding a policy could do
	// today, with no decorative response left to sample.
	Snap,
}

fail :: proc(message: string) {
	fmt.println("MOTION QOS FAILURE:", message)
	os.exit(1)
}

percentile :: proc(sorted: []i64, fraction: f64) -> i64 {
	return sorted[int(fraction*f64(len(sorted)-1))]
}

Scene :: struct {
	rt: alicorn.Runtime,
	direct: alicorn.Motion_Owner_Handle,
	decorative: []alicorn.Motion_Owner_Handle,
}

// scene_build lays out `rows` static text rows (the application the user is
// looking at), one manipulated marker and `decorative` ornament markers.
scene_build :: proc(scene: ^Scene, rows, decorative: int) {
	scene.rt = alicorn.new_runtime(alicorn.Rect{0, 0, 1600, 100_000}, alicorn.Runtime_Config{trace_capacity=256})
	rt := &scene.rt
	_ = alicorn.motion_clock_set_time(rt, 0)
	ui, ready := alicorn.begin_frame(rt)
	if !ready { fail("fresh runtime skipped its first description"); return }
	alicorn.container_begin_ex(&ui, .Root, key="qos-root", explicit_key=true,
		style=alicorn.layout_style(.Column, width=1600, height=100_000))
	nodes := make([]alicorn.Node_ID, decorative+1, allocator=context.temp_allocator)
	for index in 0..<decorative+1 {
		nodes[index] = alicorn.container_begin_ex(&ui, .Container, key=fmt.tprintf("marker-%d", index), explicit_key=true,
			style=alicorn.layout_style(.Row, width=20, height=2), color=alicorn.Color{0.3, 0.6, 0.9, 1})
		alicorn.container_end(&ui)
	}
	for index in 0..<rows {
		_ = alicorn.text(&ui, "An ordinary row of retained application content", key=fmt.tprintf("row-%d", index),
			style=alicorn.layout_style(.Row, width=600, height=20))
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	if rt.diagnostic != "" { fail(rt.diagnostic); return }

	status: alicorn.Motion_Runtime_Status
	scene.direct, status = alicorn.motion_owner_begin(rt, nodes[0])
	if status != .Ok { fail("direct owner rejected"); return }
	scene.decorative = make([]alicorn.Motion_Owner_Handle, decorative)
	for index in 0..<decorative {
		scene.decorative[index], status = alicorn.motion_owner_begin(rt, nodes[index+1])
		if status != .Ok { fail("decorative owner rejected"); return }
	}
}

scene_destroy :: proc(scene: ^Scene) {
	delete(scene.decorative)
	alicorn.destroy_runtime(&scene.rt)
}

scene_present :: proc(rt: ^alicorn.Runtime) {
	ui := alicorn.UI{runtime=rt}
	rt.frame_open = true
	alicorn.end_presentation_frame(&ui)
	alicorn.frame_submission_succeeded(rt)
}

run_frames :: proc(rows, decorative: int, policy: Decorative_Policy, direct: bool) {
	scene: Scene
	scene_build(&scene, rows, decorative)
	defer scene_destroy(&scene)
	rt := &scene.rt
	// A slow response keeps every animated owner active for the whole run.
	config := alicorn.Motion_Config{omega=0.05, position_tolerance=0.001, velocity_tolerance=0.001}
	mode := alicorn.Motion_Mode.Settle if policy == .Animate else alicorn.Motion_Mode.Snap
	for handle in scene.decorative {
		if alicorn.motion_target_translation(rt, handle, {1000, 0}, config, mode, 0) != .Ok { fail("decorative target rejected") }
	}
	scene_present(rt)

	totals := make([]i64, FRAMES)
	samples := make([]i64, FRAMES)
	defer delete(totals)
	defer delete(samples)
	composed_before: u64
	for frame in 0..<WARMUP+FRAMES {
		if frame == WARMUP { composed_before = u64(rt.stats.composition_nodes_visited) }
		at := alicorn.Motion_Time(i64(frame+1)*FRAME_NS)
		started := time.tick_now()
		tick := alicorn.motion_tick(rt, at)
		sampled := time.tick_now()
		if direct {
			// A drag presents exactly at the pointer target every frame.
			x := f64(frame%200)
			if alicorn.motion_target_translation(rt, scene.direct, {x, 0}, config, .Direct, at) != .Ok { fail("direct target rejected") }
		}
		if rt.presentation_pending { scene_present(rt) }
		finished := time.tick_now()
		if tick.status != .Ok { fail("sample failed") }
		if frame >= WARMUP {
			samples[frame-WARMUP] = time.duration_nanoseconds(time.tick_diff(started, sampled))
			totals[frame-WARMUP] = time.duration_nanoseconds(time.tick_diff(started, finished))
		}
	}
	composed := (u64(rt.stats.composition_nodes_visited)-composed_before)/u64(FRAMES)
	slice.sort(totals)
	slice.sort(samples)
	fmt.printf("frame rows=%d decorative=%d policy=%v direct=%t tick_p50_ns=%d tick_p95_ns=%d total_p50_ns=%d total_p95_ns=%d total_p99_ns=%d composed_commands_per_frame=%d\n",
		rows, decorative, policy, direct,
		percentile(samples, 0.5), percentile(samples, 0.95),
		percentile(totals, 0.5), percentile(totals, 0.95), percentile(totals, 0.99), composed)
}

// ---- source clock vs presentation clock ----------------------------------

// The audio callback would do only this: stamp one block's peak. All meter
// ballistics run later, on the UI thread.
Block :: struct {
	at_ns: i64,
	peak_db: f64,
}

BLOCK_NS :: i64(10_666_667) // 512 frames at 48 kHz
SIGNAL_NS :: i64(20_000_000_000)
HOLD_NS :: i64(500_000_000)
RELEASE_DB_PER_SECOND :: f64(20)
FLOOR_DB :: f64(-60)
TRANSIENT_DB :: f64(-3)
TRANSIENT_EVERY :: 137

Held_Peak :: struct {
	db: f64,
	at_ns: i64,
}

// held_value is a pure function of the held block and the time being shown.
held_value :: proc(held: Held_Peak, at_ns: i64) -> f64 {
	release_ns := max(at_ns-held.at_ns-HOLD_NS, 0)
	return max(held.db-RELEASE_DB_PER_SECOND*f64(release_ns)/1e9, FLOOR_DB)
}

run_meter :: proc(blocks: []Block, presentation_hz: f64, stall: bool) {
	interval := i64(1e9/presentation_hz)
	next_block := 0
	held := Held_Peak{db=FLOOR_DB}
	latest := FLOOR_DB
	latest_seen, held_seen, transients := 0, 0, 0
	samples := 0
	// Values at whole seconds let cadences be compared with each other.
	checkpoint := i64(1_000_000_000)
	checkpoint_sum := 0.0
	started := time.tick_now()
	for at := interval; at <= SIGNAL_NS; at += interval {
		if stall && at > 5_000_000_000 && at < 5_200_000_000 { continue }
		fresh_transients := 0
		for next_block < len(blocks) && blocks[next_block].at_ns <= at {
			block := blocks[next_block]
			if block.peak_db >= TRANSIENT_DB { fresh_transients += 1 }
			for checkpoint <= block.at_ns {
				checkpoint_sum += held_value(held, checkpoint)
				checkpoint += 1_000_000_000
			}
			if block.peak_db >= held_value(held, block.at_ns) { held = {block.peak_db, block.at_ns} }
			latest = block.peak_db
			next_block += 1
		}
		samples += 1
		transients += fresh_transients
		if fresh_transients == 0 { continue }
		// A transient is visible if this frame still reads at its level.
		if latest >= TRANSIENT_DB { latest_seen += fresh_transients }
		if held_value(held, at) >= TRANSIENT_DB { held_seen += fresh_transients }
	}
	elapsed := time.duration_nanoseconds(time.tick_diff(started, time.tick_now()))
	for checkpoint <= SIGNAL_NS {
		checkpoint_sum += held_value(held, checkpoint)
		checkpoint += 1_000_000_000
	}
	fmt.printf("meter presentation_hz=%.0f stall_200ms=%t transients=%d shown_by_latest_value=%d shown_by_timestamped_hold=%d checkpoint_sum_db=%.6f ns_per_presentation=%d\n",
		presentation_hz, stall, transients, latest_seen, held_seen, checkpoint_sum, elapsed/i64(max(samples, 1)))
}

main :: proc() {
	fmt.println("Alicorn motion QoS and clock-separation research fixture (headless CPU)")
	for rows in ([2]int{200, 2000}) {
		run_frames(rows, 0, .Animate, direct=true)
		for decorative in ([3]int{10, 100, 1000}) {
			run_frames(rows, decorative, .Animate, direct=true)
			run_frames(rows, decorative, .Snap, direct=true)
			run_frames(rows, decorative, .Animate, direct=false)
		}
	}

	blocks := make([dynamic]Block)
	defer delete(blocks)
	index := 0
	for at := BLOCK_NS; at <= SIGNAL_NS; at += BLOCK_NS {
		peak := -40+3*math.sin(f64(index)*0.21)
		if index%TRANSIENT_EVERY == TRANSIENT_EVERY/2 { peak = TRANSIENT_DB }
		append(&blocks, Block{at, peak})
		index += 1
	}
	for hz in ([3]f64{30, 60, 144}) { run_meter(blocks[:], hz, stall=false) }
	run_meter(blocks[:], 60, stall=true)
}
