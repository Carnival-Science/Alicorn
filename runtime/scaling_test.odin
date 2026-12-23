#+build !js
package alicorn

import "core:fmt"
import "core:math"
import "core:testing"

// Doubling an application's content should about double the work. A comparison
// of each item with every other one goes unnoticed in small fixtures and makes
// large documents, lists and timelines unusable. These tests cost an operation
// at one size and at a multiple of it, 16 times unless a case says otherwise.
// Linear work costs about 16 times as much and quadratic work about 256, on any
// machine and in any build.
//
// The limit is halfway between the two on a logarithmic scale, so either answer
// has to be wrong by a factor of 4 to be misread. Larger fixtures leave the
// processor's caches, which alone can make linear work look twice as expensive.
SCALING_FACTOR :: 16

Scaling_Case :: struct {
	name: string,
	size: int,
	factor: int, // 0 means SCALING_FACTOR
	// run does the work once for count items and returns what the measured part
	// cost by scaling_clock. It returns false when the fixture did not produce
	// its items. visits is optional: how many retained nodes the runtime counted
	// while working. It repeats exactly, so it is held to the linear answer.
	run:  proc(count: int) -> (cost: u64, visits: u64, ok: bool),
}

// expect_scaling alternates the sizes and keeps the cheapest run of each,
// because interference from other programs only ever adds cost.
expect_scaling :: proc(t: ^testing.T, test: Scaling_Case, loc := #caller_location) {
	small, large := max(u64), max(u64)
	small_visits, large_visits: u64
	ratio: f64
	factor := test.factor if test.factor != 0 else SCALING_FACTOR
	limit := f64(factor)*math.sqrt(f64(factor))
	for attempt in 0..<6 {
		a, a_visits, a_ok := test.run(test.size)
		b, b_visits, b_ok := test.run(test.size*factor)
		free_all(context.temp_allocator)
		if !testing.expectf(t, a_ok && b_ok, "%s: the fixture should produce its items", test.name, loc=loc) { return }
		small, large = min(small, a), min(large, b)
		small_visits, large_visits = a_visits, b_visits
		ratio = f64(large)/f64(max(small, 1))
		// The first runs also pay one-time setup, so they never decide alone.
		if attempt > 0 && ratio < limit*0.75 { break }
	}
	when #config(ALICORN_SCALING_REPORT, false) {
		fmt.printfln("[scaling] %s: %d and %d items, cost ratio %.1f, visits %d and %d", test.name, test.size, test.size*factor, ratio, small_visits, large_visits)
	}
	testing.expectf(t, ratio < limit,
		"%s: %d items cost %.1f times as much as %d; work linear in the item count costs about %d times as much",
		test.name, test.size*factor, ratio, test.size, factor, loc=loc)
	testing.expectf(t, large_visits <= small_visits*u64(factor+1),
		"%s: %d items visited %d nodes and %d visited %d, which is more than linear",
		test.name, test.size, small_visits, test.size*factor, large_visits, loc=loc)
}

// scaling_visits counts the retained nodes every stage visited so far.
scaling_visits :: proc(rt: ^Runtime) -> u64 {
	return rt.stats.reconcile_nodes_visited + rt.stats.layout_nodes_visited +
		rt.stats.paint_nodes_visited + rt.stats.composition_nodes_visited
}

scaling_runtime :: proc() -> Runtime {
	rt := new_runtime(Rect{0, 0, 800, 600})
	_ = text_engine_load_font(&rt.text_engine, LONG_LINE_FONT)
	return rt
}

// scaling_list describes count rows. Row heights keep every row inside the
// viewport, so all of them are laid out, painted and given semantics.
scaling_list :: proc(rt: ^Runtime, count: int, edited := -1, reversed := false, buttons := false) -> bool {
	invalidate_root(rt, "scaling fixture")
	ui, build := begin_frame(rt)
	if !build { return false }
	container_begin(&ui, .Root, key="root", style=layout_style(.Column, grow=1))
	row := layout_style(.Row, height=600/f32(count))
	for position in 0..<count {
		index := count-1-position if reversed else position
		label := "changed" if index == edited else "row"
		if buttons {
			button(&ui, label, key=key_u64(u64(index)), style=row)
		} else {
			text(&ui, label, key=key_u64(u64(index)), style=row)
		}
	}
	container_end(&ui)
	end_frame(&ui)
	return len(rt.nodes) >= count && len(rt.display) >= count
}

scaling_text :: proc(count: int) -> string {
	value := make([]u8, count, context.temp_allocator)
	for &b, i in value { b = ' ' if i%6 == 5 else u8('a' + i%26) }
	// A tab makes the run keep a source span for each character.
	value[count/2] = '\t'
	return string(value)
}

@(test)
test_text_work_is_linear_in_its_length :: proc(t: ^testing.T) {
	expect_scaling(t, {"shape a line", 1_000, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		value := scaling_text(count)
		start := scaling_clock()
		run, built := text_run_build(&rt.text_engine, value, 14, editable=true)
		cost = scaling_clock()-start
		defer text_run_destroy(&run)
		return cost, 0, built && len(run.glyphs) == count
	}})
	expect_scaling(t, {"wrap a paragraph", 1_000, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		value := scaling_text(count)
		start := scaling_clock()
		run, built := text_run_build(&rt.text_engine, value, 14, 300)
		cost = scaling_clock()-start
		defer text_run_destroy(&run)
		return cost, 0, built && len(run.lines) > 10
	}})
	expect_scaling(t, {"find a caret, a click and a selection", 1_000, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		run, built := text_run_build(&rt.text_engine, scaling_text(count), 14, editable=true)
		defer text_run_destroy(&run)
		if !built { return }
		start := scaling_clock()
		caret := text_run_caret_geometry(&run, {count-1, .Leading})
		hit := text_run_hit_test(&run, run.width/2, 1)
		rects := text_run_selection_rects(&run, {1, .Leading}, {count-1, .Leading}, context.temp_allocator)
		return scaling_clock()-start, 0, caret.valid && hit.byte > 0 && len(rects) > 0
	}})
}

@(test)
test_a_line_with_a_style_for_each_word_is_linear :: proc(t: ^testing.T) {
	expect_scaling(t, {"styled spans", 250, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		value := scaling_text(count*6)
		paint := make([]Text_Paint_Span, count, context.temp_allocator)
		style := make([]Text_Style_Span, count, context.temp_allocator)
		for i in 0..<count {
			paint[i] = {start=i*6, end=i*6+5, color={f32(i%7)/7, 0.5, 0.5, 1}, color_set=true}
			style[i] = {start=i*6, end=i*6+5, font_weight=700 if i%2 == 0 else 400, font_weight_set=true}
		}
		start := scaling_clock()
		ui, build := begin_frame(&rt)
		if !build { return }
		container_begin(&ui, .Root, key="root", style=layout_style(.Column, grow=1))
		id := text(&ui, value, key="line", style=layout_style(.Row, height=20))
		_ = text_paint_spans(&ui, id, paint)
		_ = text_style_spans(&ui, id, style)
		container_end(&ui)
		end_frame(&ui)
		cost = scaling_clock()-start
		node, found := rt.nodes[id]
		return cost, 0, found && len(node.text_run.glyphs) == count*6
	}})
}

@(test)
test_descriptions_are_linear_in_their_children :: proc(t: ^testing.T) {
	expect_scaling(t, {"first description of a list", 250, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		before := scaling_visits(&rt)
		start := scaling_clock()
		ok = scaling_list(&rt, count)
		return scaling_clock()-start, scaling_visits(&rt)-before, ok
	}})
	expect_scaling(t, {"edit one row", 250, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		if !scaling_list(&rt, count) { return }
		before := scaling_visits(&rt)
		start := scaling_clock()
		ok = scaling_list(&rt, count, edited=count/2)
		return scaling_clock()-start, scaling_visits(&rt)-before, ok
	}})
	expect_scaling(t, {"reverse every row", 250, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		if !scaling_list(&rt, count) { return }
		before := scaling_visits(&rt)
		start := scaling_clock()
		ok = scaling_list(&rt, count, reversed=true)
		return scaling_clock()-start, scaling_visits(&rt)-before, ok
	}})
	expect_scaling(t, {"remove every row", 250, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		if !scaling_list(&rt, count) { return }
		before := scaling_visits(&rt)
		start := scaling_clock()
		ok = scaling_list(&rt, 1)
		return scaling_clock()-start, scaling_visits(&rt)-before, ok
	}})
	expect_scaling(t, {"describe focusable buttons", 250, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		before := scaling_visits(&rt)
		start := scaling_clock()
		ok = scaling_list(&rt, count, buttons=true)
		return scaling_clock()-start, scaling_visits(&rt)-before, ok
	}})
}

@(test)
test_semantic_updates_are_linear_in_their_nodes :: proc(t: ^testing.T) {
	expect_scaling(t, {"publish, change, remove and copy semantic nodes", 500, 0, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := new_runtime(Rect{0, 0, 320, 200})
		defer destroy_runtime(&rt)
		start := scaling_clock()
		for pass in 0..<2 {
			for i in 0..<count {
				node := Semantic_Node_Description{id=semantic_virtual_test_id(u64(i+1)), role=.List_Item, label="first" if pass == 0 else "second"}
				if !semantic_node_set(&rt, node) { return }
			}
			if !semantic_commit(&rt) { return }
		}
		snapshot := semantic_snapshot(&rt)
		defer semantic_snapshot_destroy(&snapshot)
		for i in 0..<count/2 { if !semantic_node_remove(&rt, semantic_virtual_test_id(u64(i*2+1))) { return } }
		if !semantic_commit(&rt) { return }
		return scaling_clock()-start, 0, len(snapshot.nodes) == count
	}})
}

@(test)
test_pointer_queries_are_linear_in_nesting_depth :: proc(t: ^testing.T) {
	// Walking the ancestors of every node, rather than only those of nodes under
	// the pointer that can take it, is quadratic in the depth. Layout recurses, so
	// the depth is limited by the test thread's stack.
	expect_scaling(t, {"find what is under the pointer", 16, 10, proc(count: int) -> (cost: u64, visits: u64, ok: bool) {
		rt := scaling_runtime()
		defer destroy_runtime(&rt)
		ui, build := begin_frame(&rt)
		if !build { return }
		container_begin(&ui, .Root, key="root", style=layout_style(.Column, grow=1))
		button(&ui, "target", key="target", style=layout_style(.Row, height=20))
		for i in 0..<count { container_begin(&ui, .Container, key=key_u64(u64(i)), style=layout_style(.Column, grow=1)) }
		text(&ui, "content", key="content")
		for _ in 0..<count { container_end(&ui) }
		container_end(&ui)
		end_frame(&ui)
		target := modal_overlay_test_button(&rt, "target")
		bounds := layout_node_finalized_geometry(&rt, target).bounds
		hits := 0
		start := scaling_clock()
		for _ in 0..<50 { if hit_test(&rt, bounds.x+1, bounds.y+1) == target { hits += 1 } }
		return scaling_clock()-start, 0, hits == 50 && len(rt.nodes) > count
	}})
}
