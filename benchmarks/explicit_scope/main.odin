package main

// Issue #303 matched ordinary-path comparison: the same scene described with the
// lexical helpers and with explicit begin/end scopes.
//
// Both forms call the one shared open implementation, so the claim to check is
// that neither adds steady-state allocations or a material per-turn cost over
// the other, and that the lexical path did not regress against the revision
// before the explicit API existed. Each measured turn re-describes the whole
// unchanged scene from the root (the ordinary application path). Allocation
// counts come from Runtime_Allocation_Stats, so they cover every persistent and
// scratch allocation the runtime makes, not just this package's.
//
//   odin build benchmarks/explicit_scope -collection:alicorn=. <accesskit> -o:speed
//   out/explicit_scope.exe [--turns=N] [--warmup=N] [--sections=N] [--rounds=N]
//
// Build with -define:EXPLICIT_SCOPES=false against a revision that has no
// explicit API (the lexical baseline). Interleaved rounds alternate the forms so
// machine drift does not favour one.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import odin_runtime "base:runtime"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

EXPLICIT_SCOPES :: #config(EXPLICIT_SCOPES, true)

SITE :: odin_runtime.Source_Code_Location{file_path="explicit_scope_bench.odin", line=1, column=1, procedure="bench"}

Form :: enum { Lexical, Explicit }

describe_card_lexical :: proc(ctx: ^ui.UI, index: int) {
	if ui.panel(ctx, key=ui.key_u64(u64(index)), padding=8, gap=4, loc=SITE) {
		if ui.row(ctx, key="header", gap=6, loc=SITE) {
			_ = ui.text(ctx, "Card", key="title", loc=SITE)
			_ = ui.text(ctx, "detail", key="detail", loc=SITE)
		}
		if ui.column(ctx, key="body", gap=2, loc=SITE) {
			_ = ui.text(ctx, "first line", key="first", loc=SITE)
			_ = ui.text(ctx, "second line", key="second", loc=SITE)
		}
	}
}

when EXPLICIT_SCOPES {
	describe_card_explicit :: proc(ctx: ^ui.UI, index: int) {
		card, card_ok := ui.panel_begin(ctx, key=ui.key_u64(u64(index)), padding=8, gap=4, loc=SITE)
		defer ui.panel_end(ctx, card)
		if !card_ok { return }
		{
			header, header_ok := ui.row_begin(ctx, key="header", gap=6, loc=SITE)
			defer ui.row_end(ctx, header)
			if header_ok {
				_ = ui.text(ctx, "Card", key="title", loc=SITE)
				_ = ui.text(ctx, "detail", key="detail", loc=SITE)
			}
		}
		body, body_ok := ui.column_begin(ctx, key="body", gap=2, loc=SITE)
		defer ui.column_end(ctx, body)
		if body_ok {
			_ = ui.text(ctx, "first line", key="first", loc=SITE)
			_ = ui.text(ctx, "second line", key="second", loc=SITE)
		}
	}
}

describe_scene :: proc(rt: ^alicorn.Runtime, form: Form, sections: int) {
	alicorn.invalidate_root(rt, "explicit scope benchmark")
	ctx, build := alicorn.begin_frame(rt)
	if !build { return }
	root := alicorn.container_begin(&ctx, .Root, key="bench-root", style=alicorn.layout_style(.Column, width=-1, height=-1, gap=2))
	if root != 0 {
		for index in 0..<sections {
			when EXPLICIT_SCOPES {
				if form == .Explicit { describe_card_explicit(&ctx, index); continue }
			}
			describe_card_lexical(&ctx, index)
		}
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
}

Result :: struct {
	wall_p50, wall_p95: u64,
	persistent_allocs_per_turn, scratch_allocs_per_turn: f64,
	persistent_live_growth: i64,
	described_per_turn, layout_per_turn, paint_per_turn: u64,
	signature: u64,
}

percentile :: proc(values: []u64, percent: int) -> u64 {
	if len(values) == 0 { return 0 }
	return values[clamp((len(values)*percent+99)/100-1, 0, len(values)-1)]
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

run_form :: proc(form: Form, sections, turns, warmup: int) -> (result: Result, ok: bool) {
	stats: alicorn.Runtime_Allocation_Stats
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 480, 900}, alicorn.Runtime_Config{allocation_stats=&stats})
	defer alicorn.destroy_runtime(&rt)
	if !alicorn.text_engine_load_default_fonts(&rt) { fmt.eprintln("explicit scope benchmark: fonts failed"); return }
	for _ in 0..<warmup { describe_scene(&rt, form, sections) }
	wall := make([]u64, turns)
	defer delete(wall)
	before_stats := stats
	before_work := alicorn.frame_stats_snapshot(&rt)
	for turn in 0..<turns {
		started := time.tick_now()
		describe_scene(&rt, form, sections)
		wall[turn] = u64(time.duration_nanoseconds(time.tick_since(started)))
		free_all(context.temp_allocator)
	}
	after_work := alicorn.frame_stats_snapshot(&rt)
	slice.sort(wall)
	n := u64(turns)
	result = Result{
		wall_p50=percentile(wall, 50), wall_p95=percentile(wall, 95),
		persistent_allocs_per_turn=f64(stats.persistent_alloc_calls-before_stats.persistent_alloc_calls)/f64(turns),
		scratch_allocs_per_turn=f64(stats.scratch_alloc_calls-before_stats.scratch_alloc_calls)/f64(turns),
		persistent_live_growth=stats.persistent_requested_bytes_live-before_stats.persistent_requested_bytes_live,
		described_per_turn=(after_work.descriptions_emitted-before_work.descriptions_emitted)/n,
		layout_per_turn=(after_work.layout_nodes_visited-before_work.layout_nodes_visited)/n,
		paint_per_turn=(after_work.paint_nodes_visited-before_work.paint_nodes_visited)/n,
	}
	// A cheap structural signature so two forms can be shown to describe the
	// same scene: node count and the root's bounds.
	result.signature = u64(len(rt.order))
	return result, true
}

main :: proc() {
	turns := parse_flag("turns", 200)
	warmup := parse_flag("warmup", 20)
	sections := parse_flag("sections", 150)
	rounds := parse_flag("rounds", 5)
	forms := [?]Form{.Lexical, .Explicit}
	when !EXPLICIT_SCOPES { forms = [?]Form{.Lexical, .Lexical} }
	collected: [2][dynamic]Result
	for _ in 0..<rounds {
		for form, slot in forms {
			result, ok := run_form(form, sections, turns, warmup)
			if !ok { os.exit(1) }
			append(&collected[slot], result)
		}
	}
	for slot in 0..<2 {
		name := "lexical"
		if slot == 1 { name = "explicit" if EXPLICIT_SCOPES else "lexical-repeat" }
		p50s := make([dynamic]u64, context.temp_allocator)
		p95s := make([dynamic]u64, context.temp_allocator)
		for result in collected[slot] { append(&p50s, result.wall_p50); append(&p95s, result.wall_p95) }
		slice.sort(p50s[:])
		slice.sort(p95s[:])
		last := collected[slot][len(collected[slot])-1]
		fmt.printf("EXPLICIT_SCOPE form=%s sections=%d nodes=%d turns=%d rounds=%d wall_p50_median=%d wall_p95_median=%d persistent_allocs_per_turn=%.3f scratch_allocs_per_turn=%.3f persistent_live_growth=%d described_per_turn=%d layout_visits_per_turn=%d paint_visits_per_turn=%d\n",
			name, sections, last.signature, turns, rounds, p50s[len(p50s)/2], p95s[len(p95s)/2],
			last.persistent_allocs_per_turn, last.scratch_allocs_per_turn, last.persistent_live_growth,
			last.described_per_turn, last.layout_per_turn, last.paint_per_turn)
	}
}
