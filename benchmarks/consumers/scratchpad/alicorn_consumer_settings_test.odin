package main

// Alicorn consumer harness for Scratchpad's real Settings surface.
//
// This file belongs to Scratchpad's frontend test package. It lives in the
// Alicorn repository so Alicorn performance work (#265, #283, #284, #260)
// can reuse one consumer trace; copy it into a Scratchpad checkout's
// frontends/alicorn/ directory and build it as described in README.md here.
// It runs only with SCRATCHPAD_PHASE265=1.
//
// Drives the real Settings surface through an ordered sequence of app-visible
// changes on one retained Runtime, repeated over fresh runtimes: initial,
// unchanged rebuild, resizes 900->720->480->720->900, a text-scale change at
// fixed extent, and a category switch. Reports per-phase CPU time and
// deterministic work counters, checks retained-vs-fresh snapshot parity at the
// end, and (in ALICORN_MEASURE_REQUEST_TRACE builds) replays the ordered
// measurement requests at cache capacities 1/2/3/4/8.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"

P265_RUNS :: 15
P265_PHASES :: 8

P265_Phase :: struct {
	name: string,
	viewport: alicorn.Rect,
	scale: f32,
	category_editor: bool,
}

P265_SEQUENCE :: [P265_PHASES]P265_Phase{
	{"initial_900",   {0, 0, 900, 650}, 1.5,  false},
	{"unchanged_900", {0, 0, 900, 650}, 1.5,  false},
	{"resize_720",    {0, 0, 720, 420}, 1.5,  false},
	{"resize_480",    {0, 0, 480, 360}, 1.5,  false},
	{"resize_720b",   {0, 0, 720, 420}, 1.5,  false},
	{"resize_900",    {0, 0, 900, 650}, 1.5,  false},
	{"scale_1_25",    {0, 0, 900, 650}, 1.25, false},
	{"category",      {0, 0, 900, 650}, 1.25, true},
}

P265_Work :: struct {
	measure_requests, measure_executed, layout_visits, reconcile_visits, shapes: u64,
	signature_nodes, signature_children, scope_checks: u64,
}

p265_work :: proc(rt: ^alicorn.Runtime, before: alicorn.Frame_Stats) -> P265_Work {
	w := P265_Work{
		measure_requests=rt.stats.measure_requests-before.measure_requests,
		measure_executed=rt.stats.measure_nodes_executed-before.measure_nodes_executed,
		layout_visits=rt.stats.layout_nodes_visited-before.layout_nodes_visited,
		reconcile_visits=rt.stats.reconcile_nodes_visited-before.reconcile_nodes_visited,
		shapes=rt.stats.text_shape_requests-before.text_shape_requests,
	}
	when #defined(alicorn.MEASURE_REQUEST_TRACE_ENABLED) {
		w.signature_nodes = rt.stats.measure_signature_nodes_visited-before.measure_signature_nodes_visited
		w.signature_children = rt.stats.measure_signature_children_examined-before.measure_signature_children_examined
		w.scope_checks = rt.stats.measure_content_scope_checks-before.measure_content_scope_checks
	}
	return w
}

p265_runtime :: proc(t: ^testing.T, app: ^App, viewport: alicorn.Rect) -> (alicorn.Runtime, bool) {
	rt := alicorn.new_runtime(viewport)
	app.settings_surface_open = true
	app.accessibility_appearance_override_enabled = true
	app.settings_category = .Appearance
	fonts := alicorn.text_engine_load_font(&rt.text_engine, ALICORN_TEST_UI_FONT_DATA) &&
		alicorn.text_engine_load_font_role(&rt.text_engine, .Monospace, ALICORN_TEST_MONO_FONT_DATA)
	testing.expect(t, fonts, "phase 265 consumer harness should load bundled fonts")
	return rt, fonts
}

p265_apply :: proc(app: ^App, rt: ^alicorn.Runtime, phase: P265_Phase) -> bool {
	rt.viewport = phase.viewport
	app.settings_category = .Editor if phase.category_editor else .Appearance
	alicorn.invalidate_root(rt, "phase 265 consumer harness")
	return settings_test_build(app, rt, phase.scale)
}

p265_settle :: proc(app: ^App, rt: ^alicorn.Runtime, phase: P265_Phase) {
	for _ in 0..<8 {
		if !settings_test_build(app, rt, phase.scale) { return }
	}
}

@(test)
test_phase265_consumer_settings_sequence :: proc(t: ^testing.T) {
	if value, found := os.lookup_env_alloc("SCRATCHPAD_PHASE265", context.temp_allocator); !found || value != "1" { return }
	sequence := P265_SEQUENCE
	samples: [P265_PHASES][P265_RUNS]i64
	work: [P265_PHASES]P265_Work
	parity_failures := 0
	for run in 0..<P265_RUNS {
		app: App
		rt, ok := p265_runtime(t, &app, sequence[0].viewport)
		if !ok { alicorn.destroy_runtime(&rt); return }
		when P265_TRACE { if run == 0 { alicorn.Measure_Request_Trace_Reset(&rt) } }
		for phase, index in sequence {
			when P265_TRACE { alicorn.Measure_Request_Trace_Set_Phase(&rt, u32(index+1)) }
			before := rt.stats
			start := time.tick_now()
			built := p265_apply(&app, &rt, phase)
			samples[index][run] = time.duration_nanoseconds(time.tick_since(start))
			work[index] = p265_work(&rt, before)
			testing.expect(t, built && rt.diagnostic == "", fmt.tprintf("phase %s must build without diagnostics: %q", phase.name, rt.diagnostic))
			p265_settle(&app, &rt, phase)
		}
		when P265_TRACE { if run == 0 { p265_trace_report(alicorn.Measure_Request_Trace_Events(&rt)) } }
		if run == 0 {
			final := sequence[P265_PHASES-1]
			fresh_app: App
			fresh, fresh_ok := p265_runtime(t, &fresh_app, final.viewport)
			if fresh_ok {
				_ = p265_apply(&fresh_app, &fresh, final)
				p265_settle(&fresh_app, &fresh, final)
				retained_snapshot := ui_dogfood_scene_snapshot("phase265", &rt)
				fresh_snapshot := ui_dogfood_scene_snapshot("phase265", &fresh)
				if retained_snapshot != fresh_snapshot { parity_failures += 1 }
				testing.expect(t, retained_snapshot == fresh_snapshot,
					"retained Settings after the full sequence must match a fresh runtime (bounds, styles, semantics, paint)")
			}
			alicorn.destroy_runtime(&fresh)
		}
		alicorn.destroy_runtime(&rt)
	}
	for phase, index in sequence {
		slice.sort(samples[index][:])
		w := work[index]
		fmt.printf("SP265 phase=%s viewport=%.0fx%.0f scale=%.2f runs=%d p50_ns=%d p95_ns=%d max_ns=%d measure_requests=%d measure_executed=%d signature_nodes=%d signature_children=%d scope_checks=%d layout_visits=%d reconcile_visits=%d shapes=%d\n",
			phase.name, phase.viewport.w, phase.viewport.h, phase.scale, P265_RUNS,
			samples[index][P265_RUNS/2], samples[index][(P265_RUNS*95+99)/100-1], samples[index][P265_RUNS-1],
			w.measure_requests, w.measure_executed, w.signature_nodes, w.signature_children, w.scope_checks,
			w.layout_visits, w.reconcile_visits, w.shapes)
	}
	fmt.printf("SP265 parity_failures=%d\n", parity_failures)
}

P265_TRACE :: #config(ALICORN_MEASURE_REQUEST_TRACE, false)
when P265_TRACE {
	P265_Cache_Entry :: struct {
		valid: bool,
		key: alicorn.Measure_Cache_Key,
		floor: alicorn.Layout_Unit,
		floor_valid: bool,
		last_use: u64,
	}

	p265_axis_equal :: proc(a, b: alicorn.Layout_Axis_Constraint) -> bool {
		return a.min == b.min && a.max == b.max && a.unbounded_max == b.unbounded_max
	}

	// Same equivalence as benchmarks/layout_composition/measurement_trace.odin.
	p265_key_matches :: proc(entry: P265_Cache_Entry, request: alicorn.Measure_Cache_Key) -> bool {
		if !entry.valid || !request.valid { return false }
		stored := entry.key
		if stored.input_revision != request.input_revision ||
			stored.content_signature != request.content_signature ||
			stored.dependencies != request.dependencies { return false }
		if p265_axis_equal(stored.constraints.width, request.constraints.width) &&
			p265_axis_equal(stored.constraints.height, request.constraints.height) { return true }
		if !entry.floor_valid || !p265_axis_equal(stored.constraints.width, request.constraints.width) { return false }
		old_height := stored.constraints.height
		new_height := request.constraints.height
		if old_height.min != new_height.min || old_height.unbounded_max || new_height.unbounded_max { return false }
		return entry.floor <= new_height.max
	}

	p265_trace_report :: proc(events: []alicorn.Measure_Request_Trace_Event) {
		reasons: [P265_PHASES+1][alicorn.Measure_Request_Miss_Reason]u64
		nodes_per_phase: [P265_PHASES+1]map[alicorn.Node_ID]bool
		for event in events {
			if int(event.Phase) > P265_PHASES { continue }
			if !event.Cache_Hit { reasons[event.Phase][event.Miss_Reason] += 1 }
			if nodes_per_phase[event.Phase] == nil { nodes_per_phase[event.Phase] = make(map[alicorn.Node_ID]bool, allocator=context.temp_allocator) }
			nodes_per_phase[event.Phase][event.Node] = true
		}
		sequence := P265_SEQUENCE
		for phase in 1..=P265_PHASES {
			fmt.printf("SP265_TRACE_MISSES phase=%s requesting_nodes=%d", sequence[phase-1].name, len(nodes_per_phase[phase]))
			for reason in alicorn.Measure_Request_Miss_Reason {
				if reasons[phase][reason] > 0 { fmt.printf(" %v=%d", reason, reasons[phase][reason]) }
			}
			fmt.println()
		}
		capacities := [5]int{1, 2, 3, 4, 8}
		for capacity in capacities {
			caches := make(map[alicorn.Node_ID][8]P265_Cache_Entry, allocator=context.temp_allocator)
			requests, actual_hits, actual_misses, sim_hits, rescued, mismatches: [P265_PHASES+1]u64
			for event in events {
				phase := int(event.Phase)
				if phase > P265_PHASES { continue }
				requests[phase] += 1
				if event.Cache_Hit { actual_hits[phase] += 1 } else { actual_misses[phase] += 1 }
				cache := caches[event.Node]
				hit := -1
				for index in 0..<capacity {
					if p265_key_matches(cache[index], event.Lookup_Key) { hit = index; break }
				}
				if hit >= 0 {
					sim_hits[phase] += 1
					if !event.Cache_Hit { rescued[phase] += 1 }
					cache[hit].key.constraints = event.Lookup_Key.constraints
					cache[hit].last_use = event.Sequence
				} else {
					if event.Cache_Hit { mismatches[phase] += 1 }
					replacement := 0
					oldest := u64(0xFFFFFFFFFFFFFFFF)
					for index in 0..<capacity {
						if !cache[index].valid { replacement = index; break }
						if cache[index].last_use < oldest { oldest = cache[index].last_use; replacement = index }
					}
					cache[replacement] = P265_Cache_Entry{valid=true, key=event.Stored_Key,
						floor=event.Height_Max_Floor, floor_valid=event.Height_Max_Floor_Valid, last_use=event.Sequence}
				}
				caches[event.Node] = cache
			}
			for phase in 1..=P265_PHASES {
				fmt.printf("SP265_TRACE_CACHE capacity=%d phase=%s requests=%d actual_hits=%d actual_misses=%d sim_hits=%d rescued_misses=%d mismatches=%d\n",
					capacity, sequence[phase-1].name, requests[phase], actual_hits[phase], actual_misses[phase],
					sim_hits[phase], rescued[phase], mismatches[phase])
			}
		}
	}
}
