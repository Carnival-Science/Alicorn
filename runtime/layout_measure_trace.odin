package alicorn

// This opt-in diagnostic records complete measurement requests for offline
// cache-reuse simulations. It is deliberately absent from ordinary builds.
MEASURE_REQUEST_TRACE_ENABLED :: #config(ALICORN_MEASURE_REQUEST_TRACE, false)

when MEASURE_REQUEST_TRACE_ENABLED {
	Measure_Request_Miss_Reason :: enum {
		None,
		Initial,
		Input,
		Content,
		Dependencies,
		Constraints,
		Multiple,
		Natural_Width_Shape,
	}

	Measure_Request_Trace_Event :: struct {
		Sequence: u64,
		Phase: u32,
		Node: Node_ID,
		Depth: int,
		Force_Unbounded_Text_Shape: bool,
		Lookup_Key: Measure_Cache_Key,
		Stored_Key: Measure_Cache_Key,
		Cache_Hit: bool,
		Executed: bool,
		Miss_Reason: Measure_Request_Miss_Reason,
		Height_Max_Floor: Layout_Unit,
		Height_Max_Floor_Valid: bool,
	}

	Measure_Request_Trace_State :: struct {
		Events: [dynamic]Measure_Request_Trace_Event,
		Sequence: u64,
		Phase: u32,
	}
} else {
	Measure_Request_Trace_State :: struct {}
}

when MEASURE_REQUEST_TRACE_ENABLED {
	measure_request_trace_miss_reason :: proc(old, next: Measure_Cache_Key) -> Measure_Request_Miss_Reason {
		if !old.valid { return .Initial }
		changes := 0
		if old.input_revision != next.input_revision { changes += 1 }
		if old.content_signature != next.content_signature { changes += 1 }
		if old.dependencies != next.dependencies { changes += 1 }
		if !layout_constraints_equal(old.constraints, next.constraints) { changes += 1 }
		if changes > 1 { return .Multiple }
		if old.input_revision != next.input_revision { return .Input }
		if old.content_signature != next.content_signature { return .Content }
		if old.dependencies != next.dependencies { return .Dependencies }
		if !layout_constraints_equal(old.constraints, next.constraints) { return .Constraints }
		return .Multiple
	}

	measure_request_trace_record :: proc(
		rt: ^Runtime,
		node: ^Node,
		lookup_key, stored_key: Measure_Cache_Key,
		cache_hit, force_unbounded_text_shape: bool,
		miss_reason: Measure_Request_Miss_Reason,
		height_max_floor: Layout_Unit,
		height_max_floor_valid: bool,
	) {
		if rt == nil || node == nil { return }
		depth := 0
		parent_id := node.parent
		for parent_id != 0 {
			parent, ok := rt.nodes[parent_id]
			if !ok || parent == nil { break }
			depth += 1
			parent_id = parent.parent
		}
		if cap(rt.measure_request_trace.Events) == 0 {
			rt.measure_request_trace.Events = make([dynamic]Measure_Request_Trace_Event,
				allocator=rt.persistent_allocator)
		}
		rt.measure_request_trace.Sequence += 1
		_ = append(&rt.measure_request_trace.Events, Measure_Request_Trace_Event{
			Sequence=rt.measure_request_trace.Sequence,
			Phase=rt.measure_request_trace.Phase,
			Node=node.id,
			Depth=depth,
			Force_Unbounded_Text_Shape=force_unbounded_text_shape,
			Lookup_Key=lookup_key,
			Stored_Key=stored_key,
			Cache_Hit=cache_hit,
			Executed=!cache_hit,
			Miss_Reason=miss_reason,
			Height_Max_Floor=height_max_floor,
			Height_Max_Floor_Valid=height_max_floor_valid,
		})
	}

	Measure_Request_Trace_Reset :: proc(rt: ^Runtime) {
		if rt == nil { return }
		clear(&rt.measure_request_trace.Events)
		rt.measure_request_trace.Sequence = 0
		rt.measure_request_trace.Phase = 0
	}

	Measure_Request_Trace_Set_Phase :: proc(rt: ^Runtime, phase: u32) {
		if rt != nil { rt.measure_request_trace.Phase = phase }
	}

	Measure_Request_Trace_Events :: proc(rt: ^Runtime) -> []Measure_Request_Trace_Event {
		if rt == nil { return nil }
		return rt.measure_request_trace.Events[:]
	}
}
