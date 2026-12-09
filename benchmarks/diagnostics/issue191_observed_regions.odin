// Issues #191 and #192: observed-value and receipt invalidation vs explicit
// region revisions, on the same keyed-row application as issue #190.
//
// Six authoring modes (root, region, hand, receipts, observed, broadcast)
// describe the same rows and must produce the same retained output; the
// fixture and its correctness tests live in tests/fixtures/observed_regions.
// This runner measures them. Every sample is a fresh runtime; each scenario's
// final state is compared with a fresh runtime before its numbers are kept.
//
// Build and run from the repository root:
//
//   odin build benchmarks/diagnostics/issue191_observed_regions.odin -file -o:speed \
//       -collection:alicorn=. -out:out/issue191_observed_regions
//   out/issue191_observed_regions
//
// Optional arguments:
//   --samples=N         samples per (mode, size, scenario) (default 12)
//   --sizes=100,1000    live-row sizes (default 100,1000,3000)
//   --scenario=name     one scenario
//   --virtual           also run the 100,000-row virtual leg
package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import alicorn "alicorn:runtime"
import or "alicorn:tests/fixtures/observed_regions"

Scenario :: enum { Mount, Label_Change, Identical_Write, Selection, Width_Change, Structure, Clear_Selection }

SCENARIO_NAMES := [Scenario]string{
	.Mount = "initial_mount",
	.Label_Change = "one_label_change",
	.Identical_Write = "identical_value_write",
	.Selection = "two_row_selection",
	.Width_Change = "one_row_width",
	.Structure = "reorder_insert_remove",
	.Clear_Selection = "bulk_clear",
}

Sample :: struct {
	api_ns:   i64, // the application's mutation call(s)
	frame_ns: i64, // mutation + every description and retained stage until idle
	stats:    alicorn.Frame_Stats,
	ledger:   or.Counters,
	passes:   int,
}

now_ns :: proc(start: time.Tick) -> i64 {
	return i64(time.duration_nanoseconds(time.tick_since(start)))
}

fail :: proc(message: string, args: ..any) {
	fmt.eprintf("BENCHMARK FAILURE: ")
	fmt.eprintfln(message, ..args)
	os.exit(1)
}

stats_delta :: proc(before, after: alicorn.Frame_Stats) -> alicorn.Frame_Stats {
	return alicorn.Frame_Stats{
		descriptions_emitted = after.descriptions_emitted-before.descriptions_emitted,
		regions_skipped = after.regions_skipped-before.regions_skipped,
		measure_nodes_executed = after.measure_nodes_executed-before.measure_nodes_executed,
		layout_nodes_visited = after.layout_nodes_visited-before.layout_nodes_visited,
		paint_nodes_visited = after.paint_nodes_visited-before.paint_nodes_visited,
		composition_nodes_visited = after.composition_nodes_visited-before.composition_nodes_visited,
		nodes_created = after.nodes_created-before.nodes_created,
		nodes_retired = after.nodes_retired-before.nodes_retired,
	}
}

counters_delta :: proc(before, after: or.Counters) -> or.Counters {
	return or.Counters{
		reads = after.reads-before.reads,
		subscribes = after.subscribes-before.subscribes,
		unsubscribes = after.unsubscribes-before.unsubscribes,
		region_invalidations = after.region_invalidations-before.region_invalidations,
		ancestor_invalidations = after.ancestor_invalidations-before.ancestor_invalidations,
		root_invalidations = after.root_invalidations-before.root_invalidations,
		equal_writes_filtered = after.equal_writes_filtered-before.equal_writes_filtered,
		publishes = after.publishes-before.publishes,
		regions_retired = after.regions_retired-before.regions_retired,
	}
}

Run_Result :: struct {
	samples:      [dynamic]Sample,
	correct:      bool,
	note:         string,
	ledger_bytes: i64, // live ledger bytes after the scenario settled
	ledger_allocs: i64, // allocations the ledger made during the scenario
	ledger_size:  or.Ledger_Size,
	idle_ok:      bool,
}

apply_scenario :: proc(h: ^or.Harness, app: ^or.App, scenario: Scenario) {
	switch scenario {
	case .Mount:
	case .Label_Change:     or.set_label(h, app, 7, or.KEYS.edited_label[7])
	case .Identical_Write:  or.set_label(h, app, 7, app.rows[7].label.value)
	case .Selection:        or.select_row(h, app, 42)
	case .Width_Change:     or.set_width(h, app, 11, 1)
	case .Structure:        or.apply_structure(h, app)
	case .Clear_Selection:  or.select_row(h, app, -1)
	}
}

run_sample :: proc(mode: or.Mode, n: int, scenario: Scenario, first: bool, result: ^Run_Result) {
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	ledger_allocator := mem.tracking_allocator(&tracking)

	app: or.App
	or.app_init(&app, mode, n)
	defer or.app_destroy(&app)
	h: or.Harness
	if !or.harness_init(&h, &app, ledger_allocator) { fail("fixture runtime did not initialize") }
	defer or.harness_destroy(&h)

	alloc_before := tracking.total_allocation_count
	stats_before: alicorn.Frame_Stats
	counters_before: or.Counters
	start: time.Tick
	api_ns: i64
	passes: int
	if scenario == .Mount {
		stats_before = alicorn.frame_stats_snapshot(&h.rt)
		start = time.tick_now()
		built, _ := or.describe_frame(&h, &app)
		if !built { fail("fresh runtime must describe its initial tree") }
		settled: bool
		if passes, settled = or.settle(&h, &app); !settled { fail("mount did not settle") }
	} else {
		built, _ := or.describe_frame(&h, &app)
		if !built { fail("fresh runtime must describe its initial tree") }
		if _, settled := or.settle(&h, &app); !settled { fail("mount did not settle") }
		alloc_before = tracking.total_allocation_count
		counters_before = h.ledger.counters
		stats_before = alicorn.frame_stats_snapshot(&h.rt)
		start = time.tick_now()
		apply_scenario(&h, &app, scenario)
		api_ns = now_ns(start)
		settled: bool
		if passes, settled = or.settle(&h, &app); !settled { fail("scenario did not settle: %s", SCENARIO_NAMES[scenario]) }
	}
	frame_ns := now_ns(start)
	append(&result.samples, Sample{
		api_ns = api_ns,
		frame_ns = frame_ns,
		stats = stats_delta(stats_before, alicorn.frame_stats_snapshot(&h.rt)),
		ledger = counters_delta(counters_before, h.ledger.counters),
		passes = passes,
	})
	if first {
		ok, note := or.matches_fresh(&h, &app)
		if ok { ok, note = or.matches_reference(&h, &app) }
		result.correct = ok
		result.note = strings.clone(note)
		result.ledger_bytes = i64(tracking.current_memory_allocated)
		result.ledger_allocs = i64(tracking.total_allocation_count-alloc_before)
		result.ledger_size = or.ledger_size(&h.ledger)
		before := alicorn.frame_stats_snapshot(&h.rt)
		result.idle_ok = true
		for _ in 0..<200 {
			built, _ := or.describe_frame(&h, &app)
			if built { result.idle_ok = false }
		}
		after := alicorn.frame_stats_snapshot(&h.rt)
		if after.descriptions_emitted != before.descriptions_emitted { result.idle_ok = false }
	}
}

percentile :: proc(values: []i64, p: f64) -> f64 {
	if len(values) == 0 { return 0 }
	sorted := slice.clone(values, context.temp_allocator)
	slice.sort(sorted)
	index := min(len(sorted)-1, int(f64(len(sorted))*p))
	return f64(sorted[index]) / 1_000_000
}

report_scenario :: proc(mode: or.Mode, n: int, scenario: Scenario, result: ^Run_Result) {
	frames := make([]i64, len(result.samples), context.temp_allocator)
	apis := make([]i64, len(result.samples), context.temp_allocator)
	for sample, index in result.samples {
		frames[index] = sample.frame_ns
		apis[index] = sample.api_ns
	}
	first := result.samples[0]
	// The first sample's deterministic counters; the stage columns are exact.
	fmt.printfln("  %-10s %-22s n=%-5d frame p50/p95 %8.4f / %8.4f ms  api p50 %8.4f ms  emit=%-5d skip=%-5d layout=%-5d paint=%-5d compose=%-5d  inv(region/anc/root)=%d/%d/%d  filtered=%d  oracle=%v idle=%v",
		or.mode_name(mode), SCENARIO_NAMES[scenario], n,
		percentile(frames, 0.50), percentile(frames, 0.95), percentile(apis, 0.50),
		first.stats.descriptions_emitted, first.stats.regions_skipped, first.stats.layout_nodes_visited,
		first.stats.paint_nodes_visited, first.stats.composition_nodes_visited,
		first.ledger.region_invalidations, first.ledger.ancestor_invalidations, first.ledger.root_invalidations,
		first.ledger.equal_writes_filtered, result.correct, result.idle_ok)
	if !result.correct { fmt.printfln("    ORACLE MISMATCH: %s", result.note) }
}

main :: proc() {
	samples := 12
	sizes := []int{100, 1000, 3000}
	only: Maybe(Scenario)
	run_virtual := false
	for arg in os.args[1:] {
		switch {
		case strings.has_prefix(arg, "--samples="):
			value, ok := strconv.parse_int(arg[len("--samples="):])
			if !ok || value < 1 { fail("bad --samples") }
			samples = value
		case strings.has_prefix(arg, "--sizes="):
			parts := strings.split(arg[len("--sizes="):], ",", context.temp_allocator)
			parsed := make([]int, len(parts), context.temp_allocator)
			for part, index in parts {
				value, ok := strconv.parse_int(part)
				if !ok || value < 1 || value > or.MAX_ROWS-2 { fail("bad --sizes") }
				parsed[index] = value
			}
			sizes = parsed
		case strings.has_prefix(arg, "--scenario="):
			name := arg[len("--scenario="):]
			found := false
			for scenario in Scenario {
				if SCENARIO_NAMES[scenario] == name { only = scenario; found = true }
			}
			if !found { fail("unknown scenario %s", name) }
		case arg == "--virtual":
			run_virtual = true
		case:
			fail("unknown argument %s", arg)
		}
	}
	fmt.printfln("issue191/192 observed regions: samples=%d odin=%s", samples, ODIN_VERSION)
	for n in sizes {
		for scenario in Scenario {
			if o, ok := only.?; ok && o != scenario { continue }
			for mode in or.Mode {
				// Identical writes only make sense for modes that can filter.
				result: Run_Result
				result.samples = make([dynamic]Sample, 0, samples, context.temp_allocator)
				for sample in 0..<samples {
					// Alternate sample order between modes is handled by the
					// outer loop; each sample here is a fresh runtime.
					run_sample(mode, n, scenario, sample == 0, &result)
				}
				report_scenario(mode, n, scenario, &result)
				if scenario == .Mount && or.uses_ledger(mode) {
					size := result.ledger_size
					per := f64(result.ledger_bytes) / f64(max(size.subscriptions, 1))
					fmt.printfln("    ledger after mount: regions=%d subscriptions=%d root_edges=%d bytes=%d (%.1f B/subscription) allocations=%d",
						size.regions, size.subscriptions, size.root_edges, result.ledger_bytes, per, result.ledger_allocs)
				}
				free_all(context.temp_allocator)
			}
		}
	}
	if run_virtual { run_virtual_leg(samples) }
}

run_virtual_leg :: proc(samples: int) {
	fmt.printfln("virtual leg: %d logical rows, ~%d realized", or.VIRTUAL_COUNT, int(or.VIRTUAL_VIEWPORT_HEIGHT/or.VIRTUAL_ROW_HEIGHT)+1)
	for mode in ([?]or.Mode{.Root, .Hand, .Receipts}) {
		select_visible := make([dynamic]i64, 0, samples, context.temp_allocator)
		select_far := make([dynamic]i64, 0, samples, context.temp_allocator)
		scroll := make([dynamic]i64, 0, samples, context.temp_allocator)
		emitted_visible, emitted_far, emitted_scroll: u64
		meta_bytes: i64
		ledger_regions: int
		correct := true
		note := ""
		for sample in 0..<samples {
			tracking: mem.Tracking_Allocator
			mem.tracking_allocator_init(&tracking, context.allocator)
			v: or.Virtual_App
			or.virtual_init(&v, mode)
			h: or.Harness
			if !or.virtual_harness_init(&h, &v, mem.tracking_allocator(&tracking)) { fail("virtual runtime did not initialize") }
			if !or.virtual_describe_frame(&h, &v) { fail("virtual mount did not describe") }
			if !or.virtual_settle(&h, &v) { fail("virtual mount did not settle") }
			// 1. select a realized row (3 -> 8)
			before := alicorn.frame_stats_snapshot(&h.rt)
			start := time.tick_now()
			or.virtual_select(&h, &v, 8)
			if !or.virtual_settle(&h, &v) { fail("virtual select did not settle") }
			append(&select_visible, now_ns(start))
			emitted_visible = alicorn.frame_stats_snapshot(&h.rt).descriptions_emitted-before.descriptions_emitted
			// 2. select between two unrealized rows
			or.virtual_select(&h, &v, 70_000)
			_ = or.virtual_settle(&h, &v)
			before = alicorn.frame_stats_snapshot(&h.rt)
			start = time.tick_now()
			or.virtual_select(&h, &v, 71_000)
			if !or.virtual_settle(&h, &v) { fail("virtual far select did not settle") }
			append(&select_far, now_ns(start))
			emitted_far = alicorn.frame_stats_snapshot(&h.rt).descriptions_emitted-before.descriptions_emitted
			// 3. scroll one page down and back
			before = alicorn.frame_stats_snapshot(&h.rt)
			start = time.tick_now()
			_ = alicorn.scroll_region_set_offset(&h.rt, v.scroll_id, or.VIRTUAL_VIEWPORT_HEIGHT, "scroll")
			_ = or.virtual_settle(&h, &v)
			_ = alicorn.scroll_region_set_offset(&h.rt, v.scroll_id, 0, "scroll back")
			if !or.virtual_settle(&h, &v) { fail("virtual scroll did not settle") }
			append(&scroll, now_ns(start))
			emitted_scroll = alicorn.frame_stats_snapshot(&h.rt).descriptions_emitted-before.descriptions_emitted
			if sample == 0 {
				ok, why := or.virtual_matches_fresh(&h, &v, 0)
				correct = ok
				note = strings.clone(why)
				ledger_regions = or.ledger_size(&h.ledger).regions
				meta_bytes = i64(tracking.current_memory_allocated)
				if mode == .Hand { meta_bytes += i64(len(v.revs)*size_of(u64)) }
			}
			or.harness_destroy(&h)
			or.virtual_destroy(&v)
			mem.tracking_allocator_destroy(&tracking)
		}
		fmt.printfln("  %-9s select realized p50/p95 %8.4f / %8.4f ms emit=%-4d | select unrealized p50/p95 %8.4f / %8.4f ms emit=%-4d | scroll down+back p50/p95 %8.4f / %8.4f ms emit=%-4d | metadata %d B (ledger regions %d) oracle=%v",
			or.mode_name(mode),
			percentile(select_visible[:], 0.50), percentile(select_visible[:], 0.95), emitted_visible,
			percentile(select_far[:], 0.50), percentile(select_far[:], 0.95), emitted_far,
			percentile(scroll[:], 0.50), percentile(scroll[:], 0.95), emitted_scroll,
			meta_bytes, ledger_regions, correct)
		if !correct { fmt.printfln("    ORACLE MISMATCH: %s", note) }
		free_all(context.temp_allocator)
	}
}
