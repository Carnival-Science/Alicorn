package main

// Issue #304 measurement: what does invalidating the root after an ordinary
// on_wake cost, compared with an application that invalidates by hand?
//
// Every workload runs through testui.wake, which delivers the application's
// on_wake on the harness thread, applies the Wake_Update_Policy and then runs
// the same bounded description turn a host runs after one wake. No GPU, host or
// present is involved, so the numbers are the CPU cost of the description path
// (the Description stage plus layout, paint and semantics) and nothing else.
//
//   odin build benchmarks/wake_invalidation -collection:alicorn=. <accesskit> -o:speed
//   out/wake_invalidation.exe [--turns=N] [--warmup=N]
//
// Rows are one line of key=value pairs prefixed WAKE_INVALIDATION so a record
// can be diffed across revisions.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import alicorn "alicorn:runtime"
import scratchpad "alicorn:benchmarks/scratchpad_scene"
import testui "alicorn:testui"
import ui "alicorn:ui"

Scene :: enum { Rows_1000, Regions_50x20, Scratchpad }

// What the application's on_wake does after it adopts a result.
Adoption :: enum {
	// Manual_Root: invalidate_root, the documented pre-#304 contract.
	Manual_Root,
	// Manual_Region: bump the region revision and call invalidate_region.
	Manual_Region,
	// Ordinary: adopt only. The host policy is responsible for the description.
	Ordinary,
}

Wake_Kind :: enum {
	// Changed: a worker published a new result before each wake.
	Changed,
	// No_Op: the wake carries nothing new (a spurious or coalesced worker wake,
	// or a high-frequency producer whose output never reaches the description).
	No_Op,
}

REGION_COUNT :: 50
REGION_ROWS :: 20
ROW_COUNT :: 1000

App :: struct {
	scene: Scene,
	adoption: Adoption,
	published, adopted: int,
	revisions: [REGION_COUNT]u64,
	target_region: int,
	wake_callbacks: int,
	scratchpad: scratchpad.Scene,
}

app_render :: proc(app: ^App, ctx: ^alicorn.UI) {
	switch app.scene {
	case .Rows_1000:
		_ = ui.text(ctx, fmt.tprintf("Result: %d", app.adopted), key=alicorn.key_string("result"))
		for index in 0..<ROW_COUNT {
			alicorn.container_begin(ctx, .Container, key=alicorn.key_u64(0x2500+u64(index)),
				style=alicorn.layout_style(.Row, width=240, height=20, padding=2))
			_ = alicorn.text(ctx, "row", key=alicorn.key_u64(0x2600+u64(index)),
				style=alicorn.layout_style(.Row, width=60, height=12))
			alicorn.container_end(ctx)
		}
	case .Regions_50x20:
		_ = ui.text(ctx, fmt.tprintf("Result: %d", app.adopted), key=alicorn.key_string("result"))
		for region in 0..<REGION_COUNT {
			id, reused := alicorn.region_begin(ctx, fmt.tprintf("region-%d", region), app.revisions[region])
			if !reused {
				for row in 0..<REGION_ROWS {
					alicorn.container_begin(ctx, .Container, key=alicorn.key_u64(0x4000+u64(region*64+row)),
						style=alicorn.layout_style(.Row, width=240, height=20, padding=2))
					_ = alicorn.text(ctx, "row", key=alicorn.key_u64(0x6000+u64(region*64+row)),
						style=alicorn.layout_style(.Row, width=60, height=12))
					alicorn.container_end(ctx)
				}
			}
			alicorn.region_end(ctx, id, reused, 0)
		}
	case .Scratchpad:
		scratchpad.scene_describe(&app.scratchpad, ctx)
	}
}

app_initialize :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	if app.scene == .Scratchpad { _ = scratchpad.register_theme(&app.scratchpad, rt) }
}

app_wake :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	app.wake_callbacks += 1
	if app.published == app.adopted { return }
	app.adopted = app.published
	switch app.adoption {
	case .Manual_Root:
		alicorn.invalidate_root(rt, "bench worker result adopted")
	case .Manual_Region:
		app.revisions[app.target_region] += 1
		alicorn.invalidate_region(rt, fmt.tprintf("region-%d", app.target_region),
			app.revisions[app.target_region], "bench worker result adopted")
	case .Ordinary:
		// A region applications still owns the revision of the region it changed;
		// the host policy supplies the description request.
		if app.scene == .Regions_50x20 { app.revisions[app.target_region] += 1 }
	}
}

percentile :: proc(values: []u64, percent: int) -> u64 {
	if len(values) == 0 { return 0 }
	index := (len(values)*percent+99)/100-1
	return values[clamp(index, 0, len(values)-1)]
}

parse_flag :: proc(name: string, fallback: int) -> int {
	prefix := fmt.tprintf("--%s=", name)
	for arg in os.args[1:] {
		if strings.has_prefix(arg, prefix) {
			if value, ok := strconv.parse_int(arg[len(prefix):]); ok && value > 0 { return value }
		}
	}
	return fallback
}

run_case :: proc(scene: Scene, adoption: Adoption, policy: alicorn.Wake_Update_Policy, kind: Wake_Kind, turns, warmup: int) -> bool {
	app := new(App)
	defer free(app)
	app.scene = scene
	app.adoption = adoption
	app.target_region = 7
	if scene == .Scratchpad {
		if !scratchpad.scene_init(&app.scratchpad, .Idle, context.allocator) {
			fmt.eprintln("wake benchmark: scratchpad scene init failed")
			return false
		}
	}
	defer if scene == .Scratchpad { scratchpad.scene_destroy(&app.scratchpad) }
	width, height := 960, 640
	if scene == .Scratchpad { width, height = scratchpad.SCRATCHPAD_WIDTH, scratchpad.SCRATCHPAD_HEIGHT }
	handle, status := testui.open_host(app, app_render, width=width, height=height,
		initialize=app_initialize,
		on_wake=app_wake, wake_update_policy=policy,
		// The corrective description after consumed interactions is not part of
		// a wake turn; keep it out of the measurement.
		interaction_update_policy=.Explicit)
	defer testui.close(&handle)
	if status != .Ok {
		fmt.eprintln("wake benchmark: open failed", scene, status, testui.last_turn_diagnostic(&handle))
		return false
	}
	wall := make([]u64, turns)
	defer delete(wall)
	description_stage := make([]u64, turns)
	defer delete(description_stage)
	descriptions, paint_visits, layout_visits, described_nodes: u64
	for turn in 0..<turns+warmup {
		if kind == .Changed { app.published += 1 }
		started := time.tick_now()
		status = testui.wake(&handle)
		elapsed := u64(time.duration_nanoseconds(time.tick_since(started)))
		if status != .Ok {
			fmt.eprintln("wake benchmark: turn failed", scene, adoption, policy, kind, status, testui.last_turn(&handle).message)
			return false
		}
		if turn < warmup { continue }
		index := turn-warmup
		report := testui.last_turn(&handle)
		wall[index] = elapsed
		description_stage[index] = report.work.stage_timings_ns[alicorn.Runtime_Timing_Stage.Description]
		descriptions += u64(report.descriptions)
		paint_visits += report.work.paint_nodes_visited
		layout_visits += report.work.layout_nodes_visited
		described_nodes += report.work.descriptions_emitted
	}
	// Correctness: did the screen show the last published result?
	stale := false
	if scene != .Scratchpad && kind == .Changed {
		found := testui.find_text(&handle, fmt.tprintf("Result: %d", app.published))
		stale = found.match != .Unique
		testui.destroy_element(&found.element)
	}
	slice.sort(wall)
	slice.sort(description_stage)
	n := u64(turns)
	rt := handle.runtime
	fmt.printfln("WAKE_INVALIDATION scene=%v adoption=%v policy=%v wake=%v turns=%d wall_p50_ns=%d wall_p95_ns=%d wall_p99_ns=%d description_stage_p50_ns=%d descriptions_per_wake=%.3f described_per_wake=%d layout_visits_per_wake=%d paint_visits_per_wake=%d wake_callbacks=%d wake_root_invalidations=%d stale=%v",
		scene, adoption, policy, kind, turns, percentile(wall, 50), percentile(wall, 95), percentile(wall, 99),
		percentile(description_stage, 50), f64(descriptions)/f64(n), described_nodes/n, layout_visits/n, paint_visits/n,
		rt.stats.application_wake_callbacks, rt.stats.wake_root_invalidations, stale)
	return true
}

// run_burst models the native host's event batch: many wake events delivered
// before the host's single description. It drives the Runtime directly because
// testui describes after every wake.
run_burst :: proc(burst: int, policy: alicorn.Wake_Update_Policy) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 480, 320})
	defer alicorn.destroy_runtime(&rt)
	rt.invalidated = false // a fresh Runtime starts invalidated; model a settled window
	cause := alicorn.cause_begin(&rt, .Async_Wake, "bench burst")
	started := time.tick_now()
	for _ in 0..<burst { _ = alicorn.application_wake_settle(&rt, policy) }
	elapsed := u64(time.duration_nanoseconds(time.tick_since(started)))
	alicorn.cause_end(&rt, cause)
	fmt.printfln("WAKE_INVALIDATION burst=%d policy=%v total_ns=%d per_wake_ns=%d wake_callbacks=%d wake_root_invalidations=%d invalidated=%v",
		burst, policy, elapsed, elapsed/u64(burst), rt.stats.application_wake_callbacks, rt.stats.wake_root_invalidations, rt.invalidated)
}

main :: proc() {
	turns := parse_flag("turns", 300)
	warmup := parse_flag("warmup", 20)
	ok := true

	// Worker adoption on a flat description: the app has a new result at every
	// wake and the whole tree is one root description.
	{
		adoptions := [?]struct{adoption: Adoption, policy: alicorn.Wake_Update_Policy}{
			// Baseline: the documented explicit contract.
			{.Manual_Root, .Explicit},
			// Default: the app only adopts; the host invalidates.
			{.Ordinary, .Invalidate_Root},
			// Default policy with an app that also invalidates by hand: must not add cost.
			{.Manual_Root, .Invalidate_Root},
			// Negative control: an app that only adopts under the old Explicit policy
			// is stale, which is the finding-6 failure.
			{.Ordinary, .Explicit},
		}
		for case_ in adoptions {
			ok = run_case(.Rows_1000, case_.adoption, case_.policy, .Changed, turns, warmup) && ok
			free_all(context.temp_allocator)
		}
	}
	// Sparse regions: only one of 50 regions changes. The explicit narrower
	// invalidation is the baseline. Under the default policy a region application
	// that bumps the revision and invalidates the region is left alone; one that
	// only bumps the revision gets a root description in which the 49 unchanged
	// regions are skipped.
	{
		adoptions := [?]struct{adoption: Adoption, policy: alicorn.Wake_Update_Policy}{
			{.Manual_Region, .Explicit},
			{.Manual_Region, .Invalidate_Root},
			{.Ordinary, .Invalidate_Root},
			{.Ordinary, .Explicit},
		}
		for case_ in adoptions {
			ok = run_case(.Regions_50x20, case_.adoption, case_.policy, .Changed, turns, warmup) && ok
			free_all(context.temp_allocator)
		}
	}

	// No-op wakes: nothing was published. Explicit does no work; the default
	// pays one description of an unchanged tree.
	for scene in Scene {
		for policy in alicorn.Wake_Update_Policy {
			ok = run_case(scene, .Manual_Root, policy, .No_Op, turns, warmup) && ok
			free_all(context.temp_allocator)
		}
	}

	for burst in ([?]int{1, 8, 64, 1000}) {
		for policy in alicorn.Wake_Update_Policy { run_burst(burst, policy) }
	}
	if !ok { os.exit(1) }
}
