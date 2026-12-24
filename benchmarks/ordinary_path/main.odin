package main

// Issue #265 ordinary-path baseline. Drives the issue #229 Scratchpad-shaped
// scene headlessly through testui (no GPU, no host) so CPU frame-build cost
// can be attributed by runtime stage and compared across revisions. Every
// interaction uses ordinary app-owned state and root description; no keyed
// regions are involved.
//
//   odin build benchmarks/ordinary_path -collection:alicorn=. <accesskit> -o:speed
//   out/ordinary_path.exe [--turns=N] [--warmup=N]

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

Bench_App :: struct {
	scene: scratchpad.Scene,
	theme_ready: bool,
}

bench_render :: proc(app: ^Bench_App, ctx: ^ui.UI) {
	scratchpad.scene_describe(&app.scene, ctx)
}

bench_initialize :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Bench_App)state
	app.theme_ready = scratchpad.register_theme(&app.scene, rt)
}

REPORTED_STAGES :: [?]alicorn.Runtime_Timing_Stage{
	.Description, .Reconcile, .Reconcile_Hash, .Reconcile_Copy, .Structure_Diff,
	.Measure, .Measure_Text, .Layout, .Semantic_Sync, .Paint, .Composition, .Finalize,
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

run_interaction :: proc(interaction: scratchpad.Interaction, turns, warmup: int) -> bool {
	app := new(Bench_App)
	defer free(app)
	if !scratchpad.scene_init(&app.scene, interaction, context.allocator) {
		fmt.eprintln("ordinary path benchmark: scene init failed")
		return false
	}
	defer scratchpad.scene_destroy(&app.scene)
	handle, status := testui.open_host(app, bench_render,
		width=scratchpad.SCRATCHPAD_WIDTH, height=scratchpad.SCRATCHPAD_HEIGHT,
		initialize=bench_initialize,
		// Keep each measured turn to the work the scenario asks for; the corrective
		// description of the ordinary host would add a pass to every consumed activation.
		interaction_update_policy=.Explicit)
	defer testui.close(&handle)
	if status != .Ok {
		fmt.eprintln("ordinary path benchmark: scene did not stabilize", status)
		return false
	}
	if interaction == .Typing || interaction == .Selection {
		if !scratchpad.scene_focus_field(&app.scene, handle.runtime) {
			fmt.eprintln("ordinary path benchmark: command field focus failed")
			return false
		}
		_ = testui.step(&handle, testui.Input{kind=.Time_Advance, delta_ns=1_000_000})
	}

	if reason := scratchpad.scene_check(&app.scene, handle.runtime); reason != "" {
		fmt.eprintln("ordinary path benchmark: workload", interaction, reason)
		return false
	}

	total := turns+warmup
	wall := make([]u64, turns)
	defer delete(wall)
	stages: [alicorn.Runtime_Timing_Stage][]u64
	for stage in alicorn.Runtime_Timing_Stage { stages[stage] = make([]u64, turns) }
	defer for stage in alicorn.Runtime_Timing_Stage { delete(stages[stage]) }
	work_sum: testui.Turn_Work
	for turn in 0..<total {
		if !scratchpad.scene_apply_step(&app.scene, handle.runtime, u64(turn+1)) && interaction != .Idle {
			fmt.eprintln("ordinary path benchmark: interaction did not apply", interaction, turn)
			return false
		}
		started := time.tick_now()
		status = testui.step(&handle, testui.Input{kind=.Time_Advance, delta_ns=8_333_333})
		elapsed := u64(time.duration_nanoseconds(time.tick_since(started)))
		if status != .Ok {
			fmt.eprintln("ordinary path benchmark: turn failed", interaction, turn, status, testui.last_turn(&handle).message)
			return false
		}
		if turn < warmup { continue }
		index := turn-warmup
		work := testui.last_turn(&handle).work
		wall[index] = elapsed
		for stage in alicorn.Runtime_Timing_Stage { stages[stage][index] = work.stage_timings_ns[stage] }
		work_sum.descriptions_emitted += work.descriptions_emitted
		work_sum.descriptions_retained_match += work.descriptions_retained_match
		work_sum.reconcile_nodes_visited += work.reconcile_nodes_visited
		work_sum.measure_nodes_executed += work.measure_nodes_executed
		work_sum.layout_nodes_visited += work.layout_nodes_visited
		work_sum.paint_nodes_visited += work.paint_nodes_visited
		work_sum.text_shape_requests += work.text_shape_requests
	}
	if reason := scratchpad.scene_check(&app.scene, handle.runtime); reason != "" {
		fmt.eprintln("ordinary path benchmark: workload", interaction, reason)
		return false
	}
	slice.sort(wall)
	for stage in alicorn.Runtime_Timing_Stage { slice.sort(stages[stage]) }
	builder := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&builder, "ORDINARY_PATH interaction=%s turns=%d wall_p50=%d wall_p95=%d wall_p99=%d",
		scratchpad.interaction_name(interaction), turns, percentile(wall, 50), percentile(wall, 95), percentile(wall, 99))
	for stage in REPORTED_STAGES {
		values := stages[stage]
		fmt.sbprintf(&builder, " %v_p50=%d %v_p95=%d %v_p99=%d", stage, percentile(values, 50), stage, percentile(values, 95), stage, percentile(values, 99))
	}
	n := u64(turns)
	fmt.sbprintf(&builder, " per_turn_described=%d per_turn_exact_match=%d per_turn_reconcile_visits=%d per_turn_measure_exec=%d per_turn_layout_visits=%d per_turn_paint_visits=%d per_turn_shapes=%d",
		work_sum.descriptions_emitted/n, work_sum.descriptions_retained_match/n, work_sum.reconcile_nodes_visited/n,
		work_sum.measure_nodes_executed/n, work_sum.layout_nodes_visited/n, work_sum.paint_nodes_visited/n, work_sum.text_shape_requests/n)
	fmt.println(strings.to_string(builder))
	return true
}

// Rows workload: the issue #190/#230 shape. A root Column of realized rows
// (not virtualized) with one fit-content middle row whose wrapped text grows
// and shrinks (Main_Height), or one row whose width toggles (Cross_Width), or
// nothing changing at all (Unchanged: pure root re-description cost).
Rows_Scenario :: enum { Unchanged, Main_Height, Cross_Width }

ROWS_SHORT_TEXT :: "Short note"
ROWS_LONG_TEXT :: "This longer note wraps across several lines so the fit-content middle row grows and pushes every later sibling down the column."

rows_describe :: proc(rt: ^alicorn.Runtime, count: int, middle_text: string, wide_row: bool) {
	alicorn.invalidate_root(rt, "ordinary path rows description")
	frame, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&frame, .Root, key=alicorn.key_string("rows-root"),
		style=alicorn.layout_style(.Column, width=-1, height=-1, gap=1))
	middle := count/2
	width_row := count/3
	for index in 0..<count {
		if index == middle {
			alicorn.container_begin(&frame, .Container, key=alicorn.key_string("rows-middle"),
				style=alicorn.layout_style(.Column, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT))
			alicorn.text(&frame, middle_text, key=alicorn.key_string("rows-middle-text"),
				style=alicorn.layout_style(width=-1), text_style=alicorn.Text_Style{overflow=.Wrap})
			alicorn.container_end(&frame)
			continue
		}
		row_width: f32 = 240
		if index == width_row && wide_row { row_width = 320 }
		alicorn.container_begin(&frame, .Container, key=alicorn.key_u64(0x2500+u64(index)),
			style=alicorn.layout_style(.Row, width=row_width, height=20, padding=2))
		alicorn.text(&frame, "row", key=alicorn.key_u64(0x2600+u64(index)), style=alicorn.layout_style(.Row, width=60, height=12))
		alicorn.container_end(&frame)
	}
	alicorn.container_end(&frame)
	alicorn.end_frame(&frame)
}

run_rows :: proc(count: int, scenario: Rows_Scenario, turns, warmup: int) -> bool {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 480, 900})
	defer alicorn.destroy_runtime(&rt)
	if !alicorn.text_engine_load_font(&rt.text_engine, #load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")) {
		fmt.eprintln("ordinary path benchmark: rows font failed")
		return false
	}
	rows_describe(&rt, count, ROWS_SHORT_TEXT, false)
	wall := make([]u64, turns)
	defer delete(wall)
	stages: [alicorn.Runtime_Timing_Stage][]u64
	for stage in alicorn.Runtime_Timing_Stage { stages[stage] = make([]u64, turns) }
	defer for stage in alicorn.Runtime_Timing_Stage { delete(stages[stage]) }
	measure_sum, layout_sum, reconcile_sum, match_sum, paint_sum, shape_sum, described_sum: u64
	for turn in 0..<turns+warmup {
		text := ROWS_SHORT_TEXT
		wide := false
		switch scenario {
		case .Unchanged:
		case .Main_Height: if turn%2 == 0 { text = ROWS_LONG_TEXT }
		case .Cross_Width: wide = turn%2 == 0
		}
		before := rt.stats
		started := time.tick_now()
		rows_describe(&rt, count, text, wide)
		elapsed := u64(time.duration_nanoseconds(time.tick_since(started)))
		if rt.diagnostic != "" { fmt.eprintln("ordinary path benchmark: rows diagnostic", rt.diagnostic); return false }
		if turn < warmup { continue }
		index := turn-warmup
		wall[index] = elapsed
		for stage in alicorn.Runtime_Timing_Stage {
			stages[stage][index] = rt.stats.stage_timings_ns[int(stage)]-before.stage_timings_ns[int(stage)]
		}
		measure_sum += rt.stats.measure_nodes_executed-before.measure_nodes_executed
		layout_sum += rt.stats.layout_nodes_visited-before.layout_nodes_visited
		reconcile_sum += rt.stats.reconcile_nodes_visited-before.reconcile_nodes_visited
		match_sum += rt.stats.descriptions_retained_match-before.descriptions_retained_match
		paint_sum += rt.stats.paint_nodes_visited-before.paint_nodes_visited
		shape_sum += rt.stats.text_shape_requests-before.text_shape_requests
		described_sum += rt.stats.descriptions_emitted-before.descriptions_emitted
	}
	painted := scratchpad.visible_count(&rt, alicorn.paint_command_is_text)
	if len(rt.nodes) < 2*count || painted < 30 {
		fmt.eprintln("ordinary path benchmark: rows workload", count, scenario, "nodes", len(rt.nodes), "painted", painted)
		return false
	}
	slice.sort(wall)
	for stage in alicorn.Runtime_Timing_Stage { slice.sort(stages[stage]) }
	builder := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&builder, "ORDINARY_PATH interaction=rows%d_%v turns=%d wall_p50=%d wall_p95=%d wall_p99=%d",
		count, scenario, turns, percentile(wall, 50), percentile(wall, 95), percentile(wall, 99))
	for stage in REPORTED_STAGES {
		values := stages[stage]
		fmt.sbprintf(&builder, " %v_p50=%d %v_p95=%d %v_p99=%d", stage, percentile(values, 50), stage, percentile(values, 95), stage, percentile(values, 99))
	}
	n := u64(turns)
	fmt.sbprintf(&builder, " per_turn_described=%d per_turn_exact_match=%d per_turn_reconcile_visits=%d per_turn_measure_exec=%d per_turn_layout_visits=%d per_turn_paint_visits=%d per_turn_shapes=%d",
		described_sum/n, match_sum/n, reconcile_sum/n, measure_sum/n, layout_sum/n, paint_sum/n, shape_sum/n)
	fmt.println(strings.to_string(builder))
	return true
}

// Mixer workload: an audio-tool-shaped console described from ordinary app
// state. Each strip has a label, mute/solo buttons, a fader, a pan control and
// a level meter whose fill height follows the latest audio block.
// Meters: every strip's meter changes each turn (60 Hz meter refresh).
// Fader_Value: one strip's controlled fader value changes each turn. This is
// a controlled-value update workload; it does not drive pointer input, so it
// is not a complete drag benchmark (no hit testing, capture or input routing).
// Unchanged: re-description with identical state.
Mixer_Scenario :: enum { Unchanged, Meters, Fader_Value }

MIXER_STRIPS :: 32
MIXER_METER_HEIGHT :: 120

Mixer_State :: struct {
	names: [MIXER_STRIPS]string,
	levels: [MIXER_STRIPS]f32,
	faders: [MIXER_STRIPS]f32,
	pans: [MIXER_STRIPS]f32,
	muted: [MIXER_STRIPS]bool,
	soloed: [MIXER_STRIPS]bool,
}

mixer_describe :: proc(rt: ^alicorn.Runtime, state: ^Mixer_State) {
	alicorn.invalidate_root(rt, "ordinary path mixer description")
	frame, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&frame, .Root, key=alicorn.key_string("mixer-root"),
		style=alicorn.layout_style(.Column, width=-1, height=-1, padding=8, gap=8))
	alicorn.container_begin(&frame, .Container, key=alicorn.key_string("mixer-transport"),
		style=alicorn.layout_style(.Row, width=-1, height=32, gap=6))
	for label, index in ([?]string{"Play", "Stop", "Record", "Loop"}) {
		_, _ = alicorn.button_begin(&frame, label, alicorn.key_u64(0x7100+u64(index)), style=alicorn.layout_style(width=72, height=28))
		alicorn.button_end(&frame)
	}
	alicorn.container_end(&frame)
	alicorn.container_begin(&frame, .Container, key=alicorn.key_string("mixer-strips"),
		style=alicorn.layout_style(.Row, width=-1, height=-1, gap=4, grow=1))
	for index in 0..<MIXER_STRIPS {
		base := u64(index)*16
		alicorn.container_begin(&frame, .Container, key=alicorn.key_u64(0x8000+base),
			style=alicorn.layout_style(.Column, width=56, height=-1, padding=2, gap=3))
		alicorn.text(&frame, state.names[index], key=alicorn.key_u64(0x8001+base), style=alicorn.layout_style(width=-1, height=16))
		alicorn.container_begin(&frame, .Container, key=alicorn.key_u64(0x8002+base), style=alicorn.layout_style(.Row, width=-1, height=22, gap=2))
		_, _ = alicorn.button_begin(&frame, "M", alicorn.key_u64(0x8003+base), style=alicorn.layout_style(width=24, height=20),
			state=alicorn.Button_State{selected=state.muted[index]})
		alicorn.button_end(&frame)
		_, _ = alicorn.button_begin(&frame, "S", alicorn.key_u64(0x8004+base), style=alicorn.layout_style(width=24, height=20),
			state=alicorn.Button_State{selected=state.soloed[index]})
		alicorn.button_end(&frame)
		alicorn.container_end(&frame)
		_ = alicorn.slider_f32(&frame, "Pan", state.pans[index], -1, 1, key=alicorn.key_u64(0x8005+base), style=alicorn.layout_style(width=-1, height=18))
		alicorn.container_begin(&frame, .Container, key=alicorn.key_u64(0x8006+base),
			style=alicorn.layout_style(.Column, width=-1, height=MIXER_METER_HEIGHT, justify=.End))
		alicorn.container_begin(&frame, .Container, key=alicorn.key_u64(0x8007+base),
			style=alicorn.layout_style(.Column, width=-1, height=state.levels[index]*MIXER_METER_HEIGHT))
		alicorn.container_end(&frame)
		alicorn.container_end(&frame)
		_ = alicorn.slider_f32(&frame, "Fader", state.faders[index], 0, 1, key=alicorn.key_u64(0x8008+base), style=alicorn.layout_style(width=-1, height=18))
		alicorn.container_end(&frame)
	}
	alicorn.container_end(&frame)
	alicorn.container_end(&frame)
	alicorn.end_frame(&frame)
}

run_mixer :: proc(scenario: Mixer_Scenario, turns, warmup: int) -> bool {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 1960, 420})
	defer alicorn.destroy_runtime(&rt)
	if !alicorn.text_engine_load_font(&rt.text_engine, #load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")) {
		fmt.eprintln("ordinary path benchmark: mixer font failed")
		return false
	}
	state := new(Mixer_State)
	defer free(state)
	for index in 0..<MIXER_STRIPS {
		state.names[index] = fmt.aprintf("Ch %02d", index+1)
		state.faders[index] = 0.75
		state.levels[index] = 0.3
	}
	defer for index in 0..<MIXER_STRIPS { delete(state.names[index]) }
	mixer_describe(&rt, state)
	wall := make([]u64, turns)
	defer delete(wall)
	stages: [alicorn.Runtime_Timing_Stage][]u64
	for stage in alicorn.Runtime_Timing_Stage { stages[stage] = make([]u64, turns) }
	defer for stage in alicorn.Runtime_Timing_Stage { delete(stages[stage]) }
	measure_sum, layout_sum, reconcile_sum, match_sum, paint_sum, shape_sum, described_sum: u64
	for turn in 0..<turns+warmup {
		switch scenario {
		case .Unchanged:
		case .Meters:
			for index in 0..<MIXER_STRIPS {
				// Deterministic per-strip levels that change every block.
				state.levels[index] = f32((turn*7+index*13)%97)/96.0
			}
		case .Fader_Value:
			state.faders[5] = f32(turn%100)/99.0
		}
		before := rt.stats
		started := time.tick_now()
		mixer_describe(&rt, state)
		elapsed := u64(time.duration_nanoseconds(time.tick_since(started)))
		if rt.diagnostic != "" { fmt.eprintln("ordinary path benchmark: mixer diagnostic", rt.diagnostic); return false }
		if turn < warmup { continue }
		index := turn-warmup
		wall[index] = elapsed
		for stage in alicorn.Runtime_Timing_Stage {
			stages[stage][index] = rt.stats.stage_timings_ns[int(stage)]-before.stage_timings_ns[int(stage)]
		}
		measure_sum += rt.stats.measure_nodes_executed-before.measure_nodes_executed
		layout_sum += rt.stats.layout_nodes_visited-before.layout_nodes_visited
		reconcile_sum += rt.stats.reconcile_nodes_visited-before.reconcile_nodes_visited
		match_sum += rt.stats.descriptions_retained_match-before.descriptions_retained_match
		paint_sum += rt.stats.paint_nodes_visited-before.paint_nodes_visited
		shape_sum += rt.stats.text_shape_requests-before.text_shape_requests
		described_sum += rt.stats.descriptions_emitted-before.descriptions_emitted
	}
	// Each strip shows its name, mute and solo labels.
	painted := scratchpad.visible_count(&rt, alicorn.paint_command_is_text)
	if painted < 3*MIXER_STRIPS {
		fmt.eprintln("ordinary path benchmark: mixer workload", scenario, "painted", painted)
		return false
	}
	slice.sort(wall)
	for stage in alicorn.Runtime_Timing_Stage { slice.sort(stages[stage]) }
	builder := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&builder, "ORDINARY_PATH interaction=mixer_%v turns=%d wall_p50=%d wall_p95=%d wall_p99=%d",
		scenario, turns, percentile(wall, 50), percentile(wall, 95), percentile(wall, 99))
	for stage in REPORTED_STAGES {
		values := stages[stage]
		fmt.sbprintf(&builder, " %v_p50=%d %v_p95=%d %v_p99=%d", stage, percentile(values, 50), stage, percentile(values, 95), stage, percentile(values, 99))
	}
	n := u64(turns)
	fmt.sbprintf(&builder, " per_turn_described=%d per_turn_exact_match=%d per_turn_reconcile_visits=%d per_turn_measure_exec=%d per_turn_layout_visits=%d per_turn_paint_visits=%d per_turn_shapes=%d",
		described_sum/n, match_sum/n, reconcile_sum/n, measure_sum/n, layout_sum/n, paint_sum/n, shape_sum/n)
	fmt.println(strings.to_string(builder))
	return true
}

main :: proc() {
	turns := parse_flag("turns", 300)
	warmup := parse_flag("warmup", 20)
	interactions := [?]scratchpad.Interaction{.Typing, .Scroll, .Selection, .Resize, .Tabs, .Churn, .Idle}
	for interaction in interactions {
		if !run_interaction(interaction, turns, warmup) { os.exit(1) }
		free_all(context.temp_allocator)
	}
	for count in ([?]int{1000, 3000}) {
		for scenario in Rows_Scenario {
			if !run_rows(count, scenario, max(turns/3, 30), warmup) { os.exit(1) }
			free_all(context.temp_allocator)
		}
	}
	for scenario in Mixer_Scenario {
		if !run_mixer(scenario, turns, warmup) { os.exit(1) }
		free_all(context.temp_allocator)
	}
}
