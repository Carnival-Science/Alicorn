package main

import "core:fmt"
import "core:os"
import alicorn "alicorn:runtime"

when alicorn.MEASURE_REQUEST_TRACE_ENABLED {
	Trace_Capacities :: [5]int{1, 2, 3, 4, 8}
	Trace_Max_Capacity :: 8
	Trace_Max_Phase :: 12

	Trace_Cache_Entry :: struct {
		valid: bool,
		key: alicorn.Measure_Cache_Key,
		floor: alicorn.Layout_Unit,
		floor_valid: bool,
		last_use: u64,
	}

	Trace_Node_Cache :: struct {
		entries: [Trace_Max_Capacity]Trace_Cache_Entry,
	}

	Trace_Phase_Summary :: struct {
		requests, actual_hits, actual_misses: u64,
		simulated_hits, simulated_misses, rescued_misses, mismatches: u64,
	}

	Trace_Node_Key_Stat :: struct {
		key: alicorn.Measure_Cache_Key,
		last_sequence: u64,
	}

	Trace_Node_Summary :: struct {
		node: alicorn.Node_ID,
		depth: int,
		phase: u32,
		requests, actual_hits, actual_misses: u64,
		distinct_keys: [dynamic]Trace_Node_Key_Stat,
		reuses, reuse_distance_sum, reuse_distance_max: u64,
		equivalent_reuses, equivalent_distance_sum, equivalent_distance_max: u64,
		equivalent_miss_reuses, equivalent_miss_distance_sum, equivalent_miss_distance_max: u64,
		history: [dynamic]Trace_Cache_Entry,
	}

	trace_axis_equal :: proc(a, b: alicorn.Layout_Axis_Constraint) -> bool {
		return a.min == b.min && a.max == b.max && a.unbounded_max == b.unbounded_max
	}

	trace_key_exact_equal :: proc(a, b: alicorn.Measure_Cache_Key) -> bool {
		return a.valid && b.valid &&
			a.input_revision == b.input_revision &&
			a.content_signature == b.content_signature &&
			a.dependencies == b.dependencies &&
			trace_axis_equal(a.constraints.width, b.constraints.width) &&
			trace_axis_equal(a.constraints.height, b.constraints.height)
	}

	trace_cache_key_matches :: proc(entry: Trace_Cache_Entry, request: alicorn.Measure_Cache_Key) -> bool {
		if !entry.valid || !request.valid { return false }
		stored := entry.key
		if stored.input_revision != request.input_revision ||
			stored.content_signature != request.content_signature ||
			stored.dependencies != request.dependencies {
			return false
		}
		if trace_axis_equal(stored.constraints.width, request.constraints.width) &&
			trace_axis_equal(stored.constraints.height, request.constraints.height) {
			return true
		}
		if !entry.floor_valid || !trace_axis_equal(stored.constraints.width, request.constraints.width) { return false }
		old_height := stored.constraints.height
		new_height := request.constraints.height
		if old_height.min != new_height.min || old_height.unbounded_max || new_height.unbounded_max { return false }
		return entry.floor <= new_height.max
	}

	trace_cache_entry_exact_equal :: proc(a, b: Trace_Cache_Entry) -> bool {
		return a.valid == b.valid && a.floor_valid == b.floor_valid && a.floor == b.floor &&
			trace_key_exact_equal(a.key, b.key)
	}

	trace_cache_capacity :: proc(events: []alicorn.Measure_Request_Trace_Event, capacity: int) -> [Trace_Max_Phase+1]Trace_Phase_Summary {
		caches := make(map[alicorn.Node_ID]Trace_Node_Cache, allocator=context.temp_allocator)
		defer delete(caches)
		result: [Trace_Max_Phase+1]Trace_Phase_Summary
		for event in events {
			if int(event.Phase) > Trace_Max_Phase { continue }
			phase := &result[event.Phase]
			phase.requests += 1
			if event.Cache_Hit { phase.actual_hits += 1 } else { phase.actual_misses += 1 }
			cache, found := caches[event.Node]
			if !found { cache = {} }
			hit_index := -1
			for index in 0..<capacity {
				if trace_cache_key_matches(cache.entries[index], event.Lookup_Key) {
					hit_index = index
					break
				}
			}
			if hit_index >= 0 {
				phase.simulated_hits += 1
				if !event.Cache_Hit { phase.rescued_misses += 1 }
				cache.entries[hit_index].key.constraints = event.Lookup_Key.constraints
				cache.entries[hit_index].last_use = event.Sequence
			} else {
				phase.simulated_misses += 1
				if event.Cache_Hit { phase.mismatches += 1 }
				replacement := 0
				oldest := u64(0xFFFFFFFFFFFFFFFF)
				for index in 0..<capacity {
					entry := cache.entries[index]
					if !entry.valid {
						replacement = index
						break
					}
					if entry.last_use < oldest {
						oldest = entry.last_use
						replacement = index
					}
				}
				cache.entries[replacement] = Trace_Cache_Entry{
					valid=true,
					key=event.Stored_Key,
					floor=event.Height_Max_Floor,
					floor_valid=event.Height_Max_Floor_Valid,
					last_use=event.Sequence,
				}
			}
			caches[event.Node] = cache
		}
		return result
	}

	trace_node_summaries :: proc(events: []alicorn.Measure_Request_Trace_Event, phase_filter: u32) -> [dynamic]Trace_Node_Summary {
		nodes := make([dynamic]Trace_Node_Summary, allocator=context.temp_allocator)
		indices := make(map[alicorn.Node_ID]int, allocator=context.temp_allocator)
		for event in events {
			index, found := indices[event.Node]
			if !found {
				index = len(nodes)
				append(&nodes, Trace_Node_Summary{node=event.Node, depth=event.Depth, phase=phase_filter})
				indices[event.Node] = index
			}
			node := &nodes[index]
			if event.Phase == phase_filter {
				node.requests += 1
				if event.Cache_Hit { node.actual_hits += 1 } else { node.actual_misses += 1 }
				key_index := -1
				for key_stat, key_number in node.distinct_keys {
					if trace_key_exact_equal(key_stat.key, event.Lookup_Key) {
						key_index = key_number
						break
					}
				}
				if key_index < 0 {
					append(&node.distinct_keys,
						Trace_Node_Key_Stat{key=event.Lookup_Key, last_sequence=event.Sequence})
				} else {
					previous := node.distinct_keys[key_index].last_sequence
					distance := u64(0)
					for other, other_index in node.distinct_keys {
						if other_index != key_index && other.last_sequence > previous { distance += 1 }
					}
					node.reuses += 1
					node.reuse_distance_sum += distance
					node.reuse_distance_max = max(node.reuse_distance_max, distance)
					node.distinct_keys[key_index].last_sequence = event.Sequence
				}
			}
			previous_compatible := -1
			for history_index := len(node.history)-1; history_index >= 0; history_index -= 1 {
				if trace_cache_key_matches(node.history[history_index], event.Lookup_Key) {
					previous_compatible = history_index
					break
				}
			}
			if event.Phase == phase_filter && previous_compatible >= 0 {
				distance := u64(0)
				for history_index in previous_compatible+1..<len(node.history) {
					candidate := node.history[history_index]
					if trace_cache_key_matches(candidate, event.Lookup_Key) { continue }
					seen := false
					for prior_index in previous_compatible+1..<history_index {
						if trace_cache_entry_exact_equal(node.history[prior_index], candidate) {
							seen = true
							break
						}
					}
					if !seen { distance += 1 }
				}
				node.equivalent_reuses += 1
				node.equivalent_distance_sum += distance
				node.equivalent_distance_max = max(node.equivalent_distance_max, distance)
				if !event.Cache_Hit {
					node.equivalent_miss_reuses += 1
					node.equivalent_miss_distance_sum += distance
					node.equivalent_miss_distance_max = max(node.equivalent_miss_distance_max, distance)
				}
			}
			append(&node.history, Trace_Cache_Entry{
				valid=true,
				key=event.Stored_Key,
				floor=event.Height_Max_Floor,
				floor_valid=event.Height_Max_Floor_Valid,
				last_use=event.Sequence,
			})
		}
		delete(indices)
		return nodes
	}

	trace_miss_reason_name :: proc(reason: alicorn.Measure_Request_Miss_Reason) -> string {
		switch reason {
		case .None: return "none"
		case .Initial: return "initial"
		case .Input: return "input"
		case .Content: return "content"
		case .Dependencies: return "dependencies"
		case .Constraints: return "constraints"
		case .Multiple: return "multiple"
		case .Natural_Width_Shape: return "natural_width_shape"
		}
		return "unknown"
	}

	trace_print_key :: proc(key: alicorn.Measure_Cache_Key, scenario: string, phase: u32, sequence: u64,
		node: alicorn.Node_ID, depth: int, force_shape, hit, executed: bool, reason: string,
		stored_key: alicorn.Measure_Cache_Key, floor: alicorn.Layout_Unit, floor_valid: bool) {
		w := key.constraints.width
		h := key.constraints.height
		sw := stored_key.constraints.width
		sh := stored_key.constraints.height
		fmt.println("TRACE_EVENT", scenario, phase, sequence, node, depth, force_shape, hit, executed, reason,
			key.valid, key.input_revision, key.content_signature,
			key.dependencies.metrics_generation, key.dependencies.typography_generation, key.dependencies.font_generation,
			i64(w.min), i64(w.max), w.unbounded_max, i64(h.min), i64(h.max), h.unbounded_max,
			stored_key.valid, stored_key.input_revision, stored_key.content_signature,
			stored_key.dependencies.metrics_generation, stored_key.dependencies.typography_generation, stored_key.dependencies.font_generation,
			i64(sw.min), i64(sw.max), sw.unbounded_max, i64(sh.min), i64(sh.max), sh.unbounded_max,
			floor_valid, i64(floor))
	}

	trace_emit_events :: proc(events: []alicorn.Measure_Request_Trace_Event, scenario: string, min_phase: u32) {
		fmt.println("TRACE_COLUMNS scenario phase sequence node_id depth force_unbounded_text_shape actual_cache_hit executed miss_reason",
			"lookup_valid lookup_input_revision lookup_content_signature lookup_metrics_generation lookup_typography_generation lookup_font_generation",
			"lookup_width_min lookup_width_max lookup_width_unbounded lookup_height_min lookup_height_max lookup_height_unbounded",
			"stored_valid stored_input_revision stored_content_signature stored_metrics_generation stored_typography_generation stored_font_generation",
			"stored_width_min stored_width_max stored_width_unbounded stored_height_min stored_height_max stored_height_unbounded height_floor_valid height_floor")
		for event in events {
			if event.Phase < min_phase { continue }
			trace_print_key(event.Lookup_Key, scenario, event.Phase, event.Sequence, event.Node, event.Depth,
				event.Force_Unbounded_Text_Shape, event.Cache_Hit, event.Executed,
				trace_miss_reason_name(event.Miss_Reason), event.Stored_Key,
				event.Height_Max_Floor, event.Height_Max_Floor_Valid)
		}
	}

	trace_print_summary :: proc(events: []alicorn.Measure_Request_Trace_Event, scenario: string) {
		for capacity in Trace_Capacities {
			simulation := trace_cache_capacity(events, capacity)
			for phase in 0..<len(simulation) {
				value := simulation[phase]
				if value.requests == 0 { continue }
				if capacity == 1 && (value.mismatches != 0 || value.simulated_hits != value.actual_hits ||
					value.simulated_misses != value.actual_misses) {
					fmt.eprintln("one-entry trace replay did not match observed Runtime", scenario, phase)
					os.exit(1)
				}
				fmt.eprintf("TRACE_CACHE\t%s\tcapacity=%d\tphase=%d\trequests=%d\tactual_hits=%d\tactual_misses=%d\tsim_hits=%d\tsim_misses=%d\trescued_misses=%d\tmismatches=%d\n",
					scenario, capacity, phase, value.requests, value.actual_hits, value.actual_misses,
					value.simulated_hits, value.simulated_misses, value.rescued_misses, value.mismatches)
			}
		}
		for phase in 1..=Trace_Max_Phase {
			nodes := trace_node_summaries(events, u32(phase))
			for left in 0..<len(nodes) {
				for right in left+1..<len(nodes) {
					if nodes[right].requests > nodes[left].requests {
						temporary := nodes[left]
						nodes[left] = nodes[right]
						nodes[right] = temporary
					}
				}
			}
			for node in nodes {
				if node.requests == 0 {
					delete(node.distinct_keys)
					delete(node.history)
					continue
				}
				mean_distance := f64(0)
				if node.reuses > 0 { mean_distance = f64(node.reuse_distance_sum)/f64(node.reuses) }
				equivalent_mean_distance := f64(0)
				if node.equivalent_reuses > 0 {
					equivalent_mean_distance = f64(node.equivalent_distance_sum)/f64(node.equivalent_reuses)
				}
				equivalent_miss_mean_distance := f64(0)
				if node.equivalent_miss_reuses > 0 {
					equivalent_miss_mean_distance = f64(node.equivalent_miss_distance_sum)/f64(node.equivalent_miss_reuses)
				}
				fmt.eprintf("TRACE_NODE\t%s\tphase=%d\tnode=%d\tdepth=%d\trequests=%d\thits=%d\tmisses=%d\tdistinct_exact_keys=%d\texact_reuses=%d\texact_mean_distance=%.2f\texact_max_distance=%d\tfloor_compatible_reuses=%d\tfloor_compatible_mean_distance=%.2f\tfloor_compatible_max_distance=%d\tfloor_compatible_miss_reuses=%d\tfloor_compatible_miss_mean_distance=%.2f\tfloor_compatible_miss_max_distance=%d\n",
					scenario, node.phase, node.node, node.depth, node.requests, node.actual_hits, node.actual_misses,
					len(node.distinct_keys), node.reuses, mean_distance, node.reuse_distance_max,
					node.equivalent_reuses, equivalent_mean_distance, node.equivalent_distance_max,
					node.equivalent_miss_reuses, equivalent_miss_mean_distance, node.equivalent_miss_distance_max)
				delete(node.distinct_keys)
				delete(node.history)
			}
			delete(nodes)
		}
		miss_reasons: [Trace_Max_Phase+1][8]u64
		requests: u64 = 0
		for event in events {
			requests += 1
			if !event.Cache_Hit && int(event.Phase) <= Trace_Max_Phase {
				miss_reasons[event.Phase][int(event.Miss_Reason)] += 1
			}
		}
		fmt.eprintf("TRACE_REASONS\t%s\tall_requests=%d\n", scenario, requests)
		for phase in 1..=Trace_Max_Phase {
			counts := miss_reasons[phase]
			miss_total := counts[int(alicorn.Measure_Request_Miss_Reason.Initial)] + counts[int(alicorn.Measure_Request_Miss_Reason.Input)] +
				counts[int(alicorn.Measure_Request_Miss_Reason.Content)] + counts[int(alicorn.Measure_Request_Miss_Reason.Dependencies)] +
				counts[int(alicorn.Measure_Request_Miss_Reason.Constraints)] + counts[int(alicorn.Measure_Request_Miss_Reason.Multiple)] +
				counts[int(alicorn.Measure_Request_Miss_Reason.Natural_Width_Shape)]
			if miss_total == 0 { continue }
			fmt.eprintf("TRACE_REASON_PHASE\t%s\tphase=%d\tinitial=%d\tinput=%d\tcontent=%d\tdependencies=%d\tconstraints=%d\tmultiple=%d\tnatural_width_shape=%d\n",
				scenario, phase,
				counts[int(alicorn.Measure_Request_Miss_Reason.Initial)],
				counts[int(alicorn.Measure_Request_Miss_Reason.Input)],
				counts[int(alicorn.Measure_Request_Miss_Reason.Content)],
				counts[int(alicorn.Measure_Request_Miss_Reason.Dependencies)],
				counts[int(alicorn.Measure_Request_Miss_Reason.Constraints)],
				counts[int(alicorn.Measure_Request_Miss_Reason.Multiple)],
				counts[int(alicorn.Measure_Request_Miss_Reason.Natural_Width_Shape)])
		}
	}

	trace_prepare_row_case :: proc(rt: ^alicorn.Runtime, buffer: ^alicorn.Text_Field_Buffer, depth: int) -> alicorn.Node_ID {
		rt.viewport = alicorn.Rect{0, 0, 720, 800}
		rt.root_text_scale = 1.35
		if !alicorn.text_engine_load_font(&rt.text_engine,
			#load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")) {
			fmt.eprintln("measurement trace could not load the benchmark fixture font")
			os.exit(1)
		}
		return layout_bench_describe(rt, buffer, depth, .Row_Heavy)
	}

	trace_process_text_edit :: proc(rt: ^alicorn.Runtime, buffer: ^alicorn.Text_Field_Buffer, field: alicorn.Node_ID, value: string) {
		if !alicorn.focus(rt, field) || !alicorn.set_text_caret(rt, field, len(buffer.text)) {
			fmt.eprintln("measurement trace could not focus its text field")
			os.exit(1)
		}
		change := alicorn.process_text_edit(rt, field, alicorn.Text_Edit{.Insert, value})
		if !change.changed { fmt.eprintln("measurement trace text edit was rejected"); os.exit(1) }
		alicorn.text_change_destroy(rt, &change)
	}

	trace_record_stats :: proc(rt: ^alicorn.Runtime, before: alicorn.Frame_Stats, scenario: string, phase: u32, viewport_width: f32) {
		m := layout_bench_metrics(rt, before)
		requests := rt.stats.measure_requests-before.measure_requests
		fmt.eprintf("TRACE_PHASE\t%s\tphase=%d\twidth=%.0f\trequests=%d\texecuted=%d\tcache_hits=%d\tcache_misses=%d\tsignature_nodes=%d\tsignature_children=%d\tscope_checks=%d\n",
			scenario, phase, viewport_width, requests, m.measure,
			rt.stats.measure_cache_hits-before.measure_cache_hits,
			rt.stats.measure_cache_misses-before.measure_cache_misses,
			m.signature_nodes, m.signature_children, m.content_scope_checks)
	}

	trace_run_row_depth :: proc(depth: int, scenario: string, emit_min_phase: u32, report_nodes: bool) {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 800})
		defer alicorn.destroy_runtime(&rt)
		buffer, ok := alicorn.text_field_buffer_init(INITIAL_TEXT, rt.persistent_allocator)
		if !ok { fmt.eprintln("measurement trace text buffer allocation failed"); os.exit(1) }
		defer alicorn.text_field_buffer_destroy(&buffer)
		alicorn.Measure_Request_Trace_Reset(&rt)
		alicorn.Measure_Request_Trace_Set_Phase(&rt, 1)
		before := rt.stats
		field := trace_prepare_row_case(&rt, &buffer, depth)
		if field == 0 || rt.diagnostic != "" { fmt.eprintln("measurement trace initial fixture failed", depth, rt.diagnostic); os.exit(1) }
		trace_record_stats(&rt, before, scenario, 1, 720)

		alicorn.Measure_Request_Trace_Set_Phase(&rt, 2)
		before = rt.stats
		trace_process_text_edit(&rt, &buffer, field, EDIT_TEXT)
		if layout_bench_describe(&rt, &buffer, depth, .Row_Heavy) != field { fmt.eprintln("measurement trace edit identity changed", depth); os.exit(1) }
		trace_record_stats(&rt, before, scenario, 2, 720)

		alicorn.Measure_Request_Trace_Set_Phase(&rt, 3)
		before = rt.stats
		rt.viewport = alicorn.Rect{0, 0, 520, 800}
		alicorn.invalidate_root(&rt, "issue 265 Phase 2A trace clamp resize")
		if layout_bench_describe(&rt, &buffer, depth, .Row_Heavy) != field { fmt.eprintln("measurement trace resize identity changed", depth); os.exit(1) }
		trace_record_stats(&rt, before, scenario, 3, 520)

		events := alicorn.Measure_Request_Trace_Events(&rt)
		trace_print_summary(events, scenario)
		if report_nodes { trace_emit_events(events, scenario, emit_min_phase) }
	}

	trace_run_row_oscillation :: proc() {
		const_depth := 32
		scenario := "row-heavy-depth32-oscillation"
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 800})
		defer alicorn.destroy_runtime(&rt)
		buffer, ok := alicorn.text_field_buffer_init(INITIAL_TEXT, rt.persistent_allocator)
		if !ok { fmt.eprintln("measurement trace oscillation buffer allocation failed"); os.exit(1) }
		defer alicorn.text_field_buffer_destroy(&buffer)
		alicorn.Measure_Request_Trace_Reset(&rt)
		alicorn.Measure_Request_Trace_Set_Phase(&rt, 1)
		before := rt.stats
		field := trace_prepare_row_case(&rt, &buffer, const_depth)
		trace_record_stats(&rt, before, scenario, 1, 720)
		alicorn.Measure_Request_Trace_Set_Phase(&rt, 2)
		before = rt.stats
		trace_process_text_edit(&rt, &buffer, field, EDIT_TEXT)
		_ = layout_bench_describe(&rt, &buffer, const_depth, .Row_Heavy)
		trace_record_stats(&rt, before, scenario, 2, 720)
		widths := [7]f32{520, 720, 520, 720, 520, 720, 520}
		for index in 0..<len(widths) {
			width := widths[index]
			phase := u32(index+3)
			alicorn.Measure_Request_Trace_Set_Phase(&rt, phase)
			before = rt.stats
			rt.viewport = alicorn.Rect{0, 0, width, 800}
			alicorn.invalidate_root(&rt, "issue 265 Phase 2A clamp-threshold oscillation")
			if layout_bench_describe(&rt, &buffer, const_depth, .Row_Heavy) != field { fmt.eprintln("measurement trace oscillation identity changed"); os.exit(1) }
			trace_record_stats(&rt, before, scenario, phase, width)
		}
		events := alicorn.Measure_Request_Trace_Events(&rt)
		trace_print_summary(events, scenario)
		trace_emit_events(events, scenario, 3)
	}

	trace_run_settings_dialog :: proc() {
		scenario := "settings-dialog-text-scale-1.5"
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 800})
		defer alicorn.destroy_runtime(&rt)
		rt.root_text_scale = 1.5
		if !alicorn.text_engine_load_font(&rt.text_engine, #load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")) {
			fmt.eprintln("measurement trace settings fixture could not load its font")
			os.exit(1)
		}
		buffer, ok := alicorn.text_field_buffer_init("Find a preference", rt.persistent_allocator)
		if !ok { fmt.eprintln("measurement trace settings buffer allocation failed"); os.exit(1) }
		defer alicorn.text_field_buffer_destroy(&buffer)
		alicorn.Measure_Request_Trace_Reset(&rt)
		widths := [3]f32{720, 520, 440}
		for index in 0..<len(widths) {
			width := widths[index]
			phase := u32(index+1)
			alicorn.Measure_Request_Trace_Set_Phase(&rt, phase)
			before := rt.stats
			rt.viewport = alicorn.Rect{0, 0, width, 800}
			if index > 0 { alicorn.invalidate_root(&rt, "issue 265 Phase 2A settings dialog resize") }
			layout_settings_dialog_describe(&rt, &buffer)
			trace_record_stats(&rt, before, scenario, phase, width)
		}
		events := alicorn.Measure_Request_Trace_Events(&rt)
		trace_print_summary(events, scenario)
		trace_emit_events(events, scenario, 1)
	}

	layout_measure_trace_main :: proc() {
		fmt.eprintln("Alicorn #265 Phase 2A measurement-request trace; diagnostic build only; timings intentionally omitted")
		for depth in ([6]int{8, 16, 24, 32, 40, 48}) {
			scenario := fmt.tprintf("row-heavy-depth%d-clamped-resize", depth)
			trace_run_row_depth(depth, scenario, 3, depth == 32)
		}
		trace_run_row_oscillation()
		trace_run_settings_dialog()
		fmt.eprintln("TRACE_COMPLETE\tphase2a\tclamped-depths=8,16,24,32,40,48\toscillation=7-resizes\tsettings-text-scale=1.5")
	}
}
