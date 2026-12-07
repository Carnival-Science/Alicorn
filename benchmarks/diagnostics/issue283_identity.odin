// Issue #283 identity-generation benchmark.
//
// One 3,000-row ordinary root description in five identity flavors:
//
//   string   rows and children carry explicit string keys
//   u64      rows and children carry explicit numeric keys
//   pair     rows and children carry explicit pair keys
//   scope    each row is wrapped in key_scope_u64; children are unkeyed
//   nested   each row is wrapped in key_scope_u64 plus two nested string
//            key scopes; children are unkeyed
//
// Scenarios run on a settled tree in a fresh runtime per sample:
//
//   mount       first description of an empty runtime
//   unchanged   invalidate_root with identical state
//   label       one row's label changes
//   reorder     the first row moves to the end (keyed reorder)
//   churn       one row is removed and one new row is inserted
//
// Each scenario's final state is compared with a fresh runtime (node order,
// IDs and bounds), and rows untouched by the change must keep their IDs.
//
//   odin build benchmarks/diagnostics/issue283_identity.odin -file -o:speed -collection:alicorn=. -out:out/issue283_identity
//   out/issue283_identity [--samples=24] [--rows=3000] [--flavor=NAME] [--scenario=NAME]
//   out/issue283_identity --loop=N --flavor=string   (repeat unchanged writes for a sampling profiler)

package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import alicorn "alicorn:runtime"

FONT_DATA :: #load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")
MAX_ROWS :: 4096
MAX_SAMPLES :: 64

Flavor :: enum { String, U64, Pair, Scope, Nested }
Scenario :: enum { Mount, Unchanged, Label, Reorder, Churn }
FLAVOR_NAMES := [Flavor]string{.String="string", .U64="u64", .Pair="pair", .Scope="scope", .Nested="nested"}
SCENARIO_NAMES := [Scenario]string{.Mount="mount", .Unchanged="unchanged", .Label="label", .Reorder="reorder", .Churn="churn"}

Row :: struct {
	id: u64,
	key: string,
	label: string,
}

Model :: struct {
	rows: [dynamic]Row,
	next_id: u64,
	edited_label: string,
}

model_init :: proc(model: ^Model, count: int) {
	model.rows = make([dynamic]Row, 0, count+1)
	for index in 0..<count {
		id := u64(index+1)
		append(&model.rows, Row{id=id, key=fmt.aprintf("row-%d", id), label=fmt.aprintf("Item %d", id)})
	}
	model.next_id = u64(count+1)
	model.edited_label = "Edited label"
}

model_destroy :: proc(model: ^Model) {
	for row in model.rows {
		delete(row.key)
		delete(row.label)
	}
	delete(model.rows)
}

model_apply :: proc(model: ^Model, scenario: Scenario) {
	switch scenario {
	case .Mount, .Unchanged:
	case .Label:
		delete(model.rows[7].label)
		model.rows[7].label = strings.clone(model.edited_label)
	case .Reorder:
		first := model.rows[0]
		ordered_remove(&model.rows, 0)
		append(&model.rows, first)
	case .Churn:
		removed := model.rows[100]
		delete(removed.key)
		delete(removed.label)
		ordered_remove(&model.rows, 100)
		id := model.next_id
		model.next_id += 1
		inject_at(&model.rows, len(model.rows)*2/3, Row{id=id, key=fmt.aprintf("row-%d", id), label=fmt.aprintf("Item %d", id)})
	}
}


describe_row :: proc(ui: ^alicorn.UI, flavor: Flavor, row: Row) {
	row_style := alicorn.layout_style(.Row, width=-1, height=24, gap=4)
	label_style := alicorn.layout_style(.Row, width=160, height=20)
	button_style := alicorn.layout_style(width=64, height=20)
	switch flavor {
	case .String:
		alicorn.container_begin(ui, .Container, key=alicorn.key_string(row.key), style=row_style)
		_ = alicorn.text(ui, row.label, key=alicorn.key_string("label"), style=label_style)
		_, _ = alicorn.button_begin(ui, "Run", alicorn.key_string("run"), style=button_style)
		alicorn.button_end(ui)
		alicorn.container_end(ui)
	case .U64:
		alicorn.container_begin(ui, .Container, key=alicorn.key_u64(row.id), style=row_style)
		_ = alicorn.text(ui, row.label, key=alicorn.key_u64(1), style=label_style)
		_, _ = alicorn.button_begin(ui, "Run", alicorn.key_u64(2), style=button_style)
		alicorn.button_end(ui)
		alicorn.container_end(ui)
	case .Pair:
		alicorn.container_begin(ui, .Container, key=alicorn.key_pair(row.id, 0x283), style=row_style)
		_ = alicorn.text(ui, row.label, key=alicorn.key_pair(row.id, 1), style=label_style)
		_, _ = alicorn.button_begin(ui, "Run", alicorn.key_pair(row.id, 2), style=button_style)
		alicorn.button_end(ui)
		alicorn.container_end(ui)
	case .Scope:
		if alicorn.key_scope_u64(ui, row.id) {
			alicorn.container_begin(ui, .Container, style=row_style)
			_ = alicorn.text(ui, row.label, style=label_style)
			_, _ = alicorn.button_begin(ui, "Run", style=button_style)
			alicorn.button_end(ui)
			alicorn.container_end(ui)
			alicorn.key_scope_end(ui)
		}
	case .Nested:
		if alicorn.key_scope_u64(ui, row.id) {
			if alicorn.key_scope_begin_ex(ui, "cell") {
				if alicorn.key_scope_begin_ex(ui, "inner") {
					alicorn.container_begin(ui, .Container, style=row_style)
					_ = alicorn.text(ui, row.label, style=label_style)
					_, _ = alicorn.button_begin(ui, "Run", style=button_style)
					alicorn.button_end(ui)
					alicorn.container_end(ui)
					alicorn.key_scope_end(ui)
				}
				alicorn.key_scope_end(ui)
			}
			alicorn.key_scope_end(ui)
		}
	}
}

// describe returns false when the runtime did not request a description.
describe :: proc(rt: ^alicorn.Runtime, flavor: Flavor, model: ^Model) -> bool {
	ui, build := alicorn.begin_frame(rt)
	if !build { return false }
	describe_body(&ui, flavor, model)
	alicorn.end_frame(&ui)
	return true
}

// describe_body is the single description site: identity includes the call
// site, so every frame must describe through the same source locations.
describe_body :: proc(ui: ^alicorn.UI, flavor: Flavor, model: ^Model) {
	alicorn.container_begin(ui, .Root, key=alicorn.key_string("issue283-root"), style=alicorn.layout_style(.Column, width=-1, height=-1))
	alicorn.container_begin(ui, .Container, key=alicorn.key_string("issue283-rows"), style=alicorn.layout_style(.Column, width=-1, height=-1, gap=1))
	for row in model.rows { describe_row(ui, flavor, row) }
	alicorn.container_end(ui)
	alicorn.container_end(ui)
}

new_bench_runtime :: proc() -> alicorn.Runtime {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 960, 720})
	if !alicorn.text_engine_load_font(&rt.text_engine, FONT_DATA) {
		fmt.eprintln("issue283 benchmark could not load its font")
		os.exit(1)
	}
	return rt
}

settle :: proc(rt: ^alicorn.Runtime, flavor: Flavor, model: ^Model) {
	for _ in 0..<8 {
		if !describe(rt, flavor, model) { return }
	}
	fmt.eprintln("issue283 benchmark did not settle")
	os.exit(1)
}

require :: proc(ok: bool, message: string, flavor: Flavor, scenario: Scenario) {
	if ok { return }
	fmt.printf("BENCHMARK FAILURE flavor=%s scenario=%s %s\n", FLAVOR_NAMES[flavor], SCENARIO_NAMES[scenario], message)
	os.exit(1)
}

// row_node_ids records each model row's row-container ID (the first node
// described under the rows column for that row), keyed by row id.
row_ids :: proc(rt: ^alicorn.Runtime) -> map[alicorn.Node_ID]bool {
	result := make(map[alicorn.Node_ID]bool, context.temp_allocator)
	for id in rt.order { result[id] = true }
	return result
}

parity :: proc(rt, fresh: ^alicorn.Runtime) -> bool {
	if len(rt.order) != len(fresh.order) {
		fmt.printf("PARITY order length %d vs %d\n", len(rt.order), len(fresh.order))
		return false
	}
	for index in 0..<len(rt.order) {
		a, b := rt.order[index], fresh.order[index]
		if a != b || rt.nodes[a].bounds != fresh.nodes[b].bounds {
			fmt.printf("PARITY index=%d id %d/%d kind %v/%v bounds %v/%v\n", index, a, b,
				rt.nodes[a].kind, fresh.nodes[b].kind, rt.nodes[a].bounds, fresh.nodes[b].bounds)
			return false
		}
	}
	return true
}

Sample :: struct { describe_ns, frame_ns, emitted, reused: i64 }

run_sample :: proc(flavor: Flavor, scenario: Scenario, rows: int, check: bool) -> Sample {
	model: Model
	model_init(&model, rows)
	defer model_destroy(&model)
	rt := new_bench_runtime()
	defer alicorn.destroy_runtime(&rt)
	before_ids: map[alicorn.Node_ID]bool
	if scenario != .Mount {
		require(describe(&rt, flavor, &model), "initial description did not build", flavor, scenario)
		settle(&rt, flavor, &model)
		if check { before_ids = row_ids(&rt) }
		model_apply(&model, scenario)
		alicorn.invalidate_root(&rt, "issue283 scenario")
	}
	stats_before := rt.stats
	start := time.tick_now()
	ui, build := alicorn.begin_frame(&rt)
	require(build, "scenario frame did not build", flavor, scenario)
	describe_body(&ui, flavor, &model)
	describe_ns := time.duration_nanoseconds(time.tick_since(start))
	frame_start := time.tick_now()
	alicorn.end_frame(&ui)
	frame_ns := time.duration_nanoseconds(time.tick_since(frame_start))
	require(rt.diagnostic == "", fmt.tprintf("diagnostic: %s", rt.diagnostic), flavor, scenario)
	result := Sample{
		describe_ns=describe_ns,
		frame_ns=frame_ns,
		emitted=i64(rt.stats.descriptions_emitted-stats_before.descriptions_emitted),
		reused=i64(rt.stats.descriptions_reused-stats_before.descriptions_reused),
	}
	if check {
		settle(&rt, flavor, &model)
		fresh := new_bench_runtime()
		defer alicorn.destroy_runtime(&fresh)
		require(describe(&fresh, flavor, &model), "fresh description did not build", flavor, scenario)
		settle(&fresh, flavor, &model)
		require(parity(&rt, &fresh), "retained order, IDs and bounds must match a fresh runtime", flavor, scenario)
		if scenario != .Mount {
			after := row_ids(&rt)
			kept := 0
			for id in before_ids { if id in after { kept += 1 } }
			// Untouched rows keep their IDs: a label edit and a reorder keep
			// every node; churn loses exactly one row's nodes.
			lost := len(before_ids)-kept
			nodes_per_row := (len(before_ids)-2)/rows
			expected_lost := nodes_per_row if scenario == .Churn else 0
			require(lost == expected_lost, fmt.tprintf("identity stability: lost %d nodes, expected %d", lost, expected_lost), flavor, scenario)
		}
	}
	return result
}

parse_int_flag :: proc(name: string, fallback: int) -> int {
	prefix := fmt.tprintf("--%s=", name)
	for arg in os.args[1:] {
		if strings.has_prefix(arg, prefix) {
			if value, ok := strconv.parse_int(arg[len(prefix):]); ok && value > 0 { return value }
		}
	}
	return fallback
}

parse_name_flag :: proc(name: string) -> string {
	prefix := fmt.tprintf("--%s=", name)
	for arg in os.args[1:] {
		if strings.has_prefix(arg, prefix) { return arg[len(prefix):] }
	}
	return ""
}

percentile :: proc(values: []i64, percent: int) -> i64 {
	index := (len(values)*percent+99)/100-1
	return values[clamp(index, 0, len(values)-1)]
}

profile_loop :: proc(flavor: Flavor, rows, iterations: int) {
	model: Model
	model_init(&model, rows)
	defer model_destroy(&model)
	rt := new_bench_runtime()
	defer alicorn.destroy_runtime(&rt)
	_ = describe(&rt, flavor, &model)
	settle(&rt, flavor, &model)
	start := time.tick_now()
	for _ in 0..<iterations {
		alicorn.invalidate_root(&rt, "issue283 profile loop")
		_ = describe(&rt, flavor, &model)
	}
	total := time.duration_nanoseconds(time.tick_since(start))
	fmt.printf("LOOP flavor=%s rows=%d iterations=%d mean_ns=%d\n", FLAVOR_NAMES[flavor], rows, iterations, total/i64(iterations))
}

main :: proc() {
	samples := min(parse_int_flag("samples", 24), MAX_SAMPLES)
	rows := min(parse_int_flag("rows", 3000), MAX_ROWS)
	flavor_name := parse_name_flag("flavor")
	scenario_name := parse_name_flag("scenario")
	loop := parse_int_flag("loop", 0)
	if parse_name_flag("semantic-stats") != "" {
		semantic_stats_main(rows)
		return
	}
	if parse_name_flag("ids") == "checksum" {
		// Node IDs must be identical across identity candidates (#283).
		for flavor in Flavor {
			model: Model
			model_init(&model, rows)
			rt := new_bench_runtime()
			_ = describe(&rt, flavor, &model)
			settle(&rt, flavor, &model)
			checksum := u64(1469598103934665603)
			for id in rt.order { checksum = (checksum ~ u64(id)) * 1099511628211 }
			fmt.printf("IDS flavor=%s nodes=%d checksum=%x first=%d last=%d\n", FLAVOR_NAMES[flavor], len(rt.order), checksum, rt.order[0], rt.order[len(rt.order)-1])
			alicorn.destroy_runtime(&rt)
			model_destroy(&model)
		}
		return
	}
	if loop > 0 {
		for flavor in Flavor {
			if FLAVOR_NAMES[flavor] == flavor_name { profile_loop(flavor, rows, loop); return }
		}
		fmt.eprintln("--loop needs --flavor=string|u64|pair|scope|nested")
		os.exit(1)
	}
	fmt.printf("ISSUE283 rows=%d samples=%d\n", rows, samples)
	for flavor in Flavor {
		if flavor_name != "" && FLAVOR_NAMES[flavor] != flavor_name { continue }
		for scenario in Scenario {
			if scenario_name != "" && SCENARIO_NAMES[scenario] != scenario_name { continue }
			_ = run_sample(flavor, scenario, rows, true)
			describe_samples, frame_samples, total_samples: [MAX_SAMPLES]i64
			last: Sample
			for index in 0..<samples {
				last = run_sample(flavor, scenario, rows, false)
				describe_samples[index] = last.describe_ns
				frame_samples[index] = last.frame_ns
				total_samples[index] = last.describe_ns+last.frame_ns
			}
			slice.sort(describe_samples[:samples])
			slice.sort(frame_samples[:samples])
			slice.sort(total_samples[:samples])
			fmt.printf("ISSUE283 flavor=%s scenario=%s rows=%d samples=%d emitted=%d reused=%d describe_p50_ns=%d frame_p50_ns=%d total_p50_ns=%d total_p95_ns=%d total_p99_ns=%d parity=PASS\n",
				FLAVOR_NAMES[flavor], SCENARIO_NAMES[scenario], rows, samples, last.emitted, last.reused,
				percentile(describe_samples[:samples], 50), percentile(frame_samples[:samples], 50),
				percentile(total_samples[:samples], 50), percentile(total_samples[:samples], 95), percentile(total_samples[:samples], 99))
			free_all(context.temp_allocator)
		}
	}
}

// --semantic-stats=1 (#284): deterministic semantic-sync work for each flavor
// and scenario, on the fast path and with it disabled (reference path).
semantic_stats_main :: proc(rows: int) {
	for reference in ([2]bool{false, true}) {
		for flavor in Flavor {
			for scenario in Scenario {
				model: Model
				model_init(&model, rows)
				stats: alicorn.Runtime_Allocation_Stats
				rt := alicorn.new_runtime(alicorn.Rect{0, 0, 960, 720}, alicorn.Runtime_Config{allocation_stats=&stats})
				rt.semantic_reuse_fast_path_disabled = reference
				_ = alicorn.text_engine_load_font(&rt.text_engine, FONT_DATA)
				if scenario != .Mount {
					_ = describe(&rt, flavor, &model)
					settle(&rt, flavor, &model)
					// A second unchanged pass leaves the runtime publication-stable.
					alicorn.invalidate_root(&rt, "issue283 semantic stats warm pass")
					_ = describe(&rt, flavor, &model)
					model_apply(&model, scenario)
				}
				alicorn.invalidate_root(&rt, "issue283 semantic stats")
				before := rt.stats
				alloc_before := stats
				_ = describe(&rt, flavor, &model)
				fmt.printf("SEMANTIC_STATS path=%s flavor=%s scenario=%s attempts=%d skipped=%d parent_walk_steps=%d entity_changes=%d emitted=%d persistent_alloc_calls=%d persistent_live_delta=%d semantic_entities=%d\n",
					"reference" if reference else "fast", FLAVOR_NAMES[flavor], SCENARIO_NAMES[scenario],
					rt.stats.semantic_reuse_sync_attempts-before.semantic_reuse_sync_attempts,
					rt.stats.semantic_reuse_sync_skipped-before.semantic_reuse_sync_skipped,
					rt.stats.semantic_parent_walk_steps-before.semantic_parent_walk_steps,
					rt.stats.semantic_entities_resolved-before.semantic_entities_resolved,
					rt.stats.descriptions_emitted-before.descriptions_emitted,
					stats.persistent_alloc_calls-alloc_before.persistent_alloc_calls,
					stats.persistent_requested_bytes_live-alloc_before.persistent_requested_bytes_live,
					len(rt.semantic_entities))
				alicorn.destroy_runtime(&rt)
				model_destroy(&model)
			}
		}
	}
}
