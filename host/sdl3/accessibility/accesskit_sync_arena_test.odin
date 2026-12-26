#+build !js

package sdl3_accessibility

import "core:c/libc"
import "core:mem"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ak "accesskit:accesskit"

SYNC_TEST_NAMESPACE :: u64(0x534C4F54455F3133)
SYNC_TEST_PRIMARY_ID :: alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=1}

Sync_Test_Ambient_Temp :: struct {
	arena:    mem.Dynamic_Arena,
	tracking: mem.Tracking_Allocator,
	previous: mem.Allocator,
}

// Helper procedures only take the ambient context by value. Tests must assign
// context.temp_allocator / context.allocator in their own body so the override
// remains visible to the procedures the test calls.
sync_test_ambient_temp_begin :: proc(state: ^Sync_Test_Ambient_Temp) -> (previous, temporary: mem.Allocator) {
	mem.dynamic_arena_init(
		&state.arena,
		block_allocator=context.allocator,
		array_allocator=context.allocator,
	)
	// The tracking wrapper models the default temporary allocator: its backing
	// dynamic arena ignores individual frees, so any temporary allocation that
	// is not reclaimed by a scoped reset remains live for the thread lifetime.
	mem.tracking_allocator_init(
		&state.tracking,
		mem.dynamic_arena_allocator(&state.arena),
		context.allocator,
	)
	state.previous = context.temp_allocator
	return state.previous, mem.tracking_allocator(&state.tracking)
}

sync_test_ambient_temp_destroy :: proc(state: ^Sync_Test_Ambient_Temp) {
	mem.tracking_allocator_destroy(&state.tracking)
	mem.dynamic_arena_destroy(&state.arena)
	state^ = {}
}

Sync_Test_Alloc_Tracker :: struct {
	tracker:   mem.Tracking_Allocator,
	allocator: mem.Allocator,
	previous:  mem.Allocator,
}

sync_test_alloc_tracker_begin :: proc(state: ^Sync_Test_Alloc_Tracker) -> mem.Allocator {
	state.previous = context.allocator
	mem.tracking_allocator_init(&state.tracker, state.previous, state.previous)
	state.allocator = mem.tracking_allocator(&state.tracker)
	return state.allocator
}

sync_test_alloc_tracker_destroy :: proc(state: ^Sync_Test_Alloc_Tracker) {
	mem.tracking_allocator_destroy(&state.tracker)
	state^ = {}
}

Sync_Test_Hook :: struct {
	backing:       mem.Allocator,
	fired:         bool,
	runtime:       ^alicorn.Runtime,
	host:          ^Native_Accessibility_Host,
	revision_bump: bool,
	deactivate:    bool,
}

sync_test_hook_proc :: proc(
	data: rawptr,
	mode: mem.Allocator_Mode,
	size, alignment: int,
	old_memory: rawptr,
	old_size: int,
	loc := #caller_location,
) -> (result: []byte, err: mem.Allocator_Error) {
	hook := cast(^Sync_Test_Hook)data
	if !hook.fired && (mode == .Alloc || mode == .Alloc_Non_Zeroed) {
		hook.fired = true
		if hook.revision_bump && hook.runtime != nil {
			hook.runtime.semantic_revision += 1
		}
		if hook.deactivate && hook.host != nil {
			native_accessibility_host_shutdown(hook.host)
		}
	}
	return hook.backing.procedure(
		hook.backing.data, mode, size, alignment, old_memory, old_size, loc,
	)
}

sync_test_hook_allocator :: proc(hook: ^Sync_Test_Hook) -> mem.Allocator {
	return mem.Allocator{procedure=sync_test_hook_proc, data=hook}
}

sync_test_runtime_make :: proc(t: ^testing.T, node_count: int, label_size: int) -> alicorn.Runtime {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	label := strings.repeat("x", label_size)
	defer delete(label, context.allocator)
	for index in 0..<node_count {
		id := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=u64(index)+1}
		ok := alicorn.semantic_node_set(&rt, alicorn.Semantic_Node_Description{
			id=id,
			role=.Static_Text,
			label=label,
			description=label,
			value=label,
			tree_order=u64(index)+1,
		})
		testing.expectf(t, ok, "semantic fixture node %d should publish", index)
	}
	testing.expect(t, alicorn.semantic_commit(&rt), "semantic fixture should commit")
	return rt
}

sync_test_set_label :: proc(rt: ^alicorn.Runtime, label: string) -> bool {
	id := SYNC_TEST_PRIMARY_ID
	changed := alicorn.semantic_node_set(rt, alicorn.Semantic_Node_Description{
		id=id,
		role=.Static_Text,
		label=label,
		description=label,
		value=label,
		tree_order=1,
	})
	return changed && alicorn.semantic_commit(rt)
}

sync_test_host_init :: proc(host: ^Native_Accessibility_Host, waker: ^Native_Host_Event_Waker) -> bool {
	host^ = {}
	waker^ = Native_Host_Event_Waker{}
	return native_accessibility_host_init(host, waker)
}

sync_test_tracker_balanced :: proc(
	t: ^testing.T,
	tracker: ^mem.Tracking_Allocator,
	baseline: i64,
	context_text: string,
) -> bool {
	return testing.expectf(t, tracker.current_memory_allocated == baseline,
		"%s: live tracked bytes changed from %d to %d",
		context_text, baseline, tracker.current_memory_allocated)
}

@(test)
test_native_accessibility_sync_does_not_touch_thread_temp_allocator :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 48, 1024)
	defer alicorn.destroy_runtime(&rt)
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	defer native_accessibility_host_destroy(&host)
	_ = waker

	ambient: Sync_Test_Ambient_Temp
	previous_temp, ambient_temp := sync_test_ambient_temp_begin(&ambient)
	context.temp_allocator = ambient_temp
	defer {
		context.temp_allocator = previous_temp
		sync_test_ambient_temp_destroy(&ambient)
	}

	sentinel := make([]u8, 128, context.temp_allocator)
	for index in 0..<len(sentinel) { sentinel[index] = u8(index*7+3) }
	ambient_allocations := ambient.tracking.total_allocation_count
	ambient_live := ambient.tracking.current_memory_allocated

	labels := [2]string{strings.repeat("A", 1024), strings.repeat("B", 1024)}
	defer delete(labels[0], context.allocator)
	defer delete(labels[1], context.allocator)

	for cycle in 0..<16 {
		if !sync_test_set_label(&rt, labels[cycle%2]) {
			testing.expect(t, false, "each cycle should publish a changed semantic revision")
			return
		}
		inset := f32(0)
		if cycle%2 == 1 { inset = 1 }
		_ = native_accessibility_sync(&host, &rt, inset, 1, 1)
		testing.expectf(t, ambient.tracking.total_allocation_count == ambient_allocations,
			"cycle %d allocated %d times on the thread temporary allocator",
			cycle, ambient.tracking.total_allocation_count-ambient_allocations)
		testing.expectf(t, ambient.tracking.current_memory_allocated == ambient_live,
			"cycle %d left the temporary arena at %d bytes instead of %d",
			cycle, ambient.tracking.current_memory_allocated, ambient_live)
		expected := u8(0)
		for index in 0..<len(sentinel) {
			if sentinel[index] != u8(index*7+3) {
				expected = u8(index*7+3)
				testing.expectf(t, false, "unrelated temporary byte %d changed from %d to %d",
					index, expected, sentinel[index])
				break
			}
		}
	}
}

@(test)
test_native_accessibility_sync_repeated_updates_bound_owned_memory :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 48, 512)
	defer alicorn.destroy_runtime(&rt)
	labels := [2]string{strings.repeat("A", 512), strings.repeat("B", 512)}
	defer delete(labels[0], context.allocator)
	defer delete(labels[1], context.allocator)

	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	tracker_allocator := sync_test_alloc_tracker_begin(&tracker)
	context.allocator = tracker_allocator
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}

	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)

	runtime_live_before := rt.allocation_stats.persistent_requested_bytes_live
	if !native_accessibility_sync(&host, &rt, 0, 1, 1) {
		testing.expect(t, false, "the initial accessibility sync should publish a projection")
		return
	}
	warm_live := tracker.tracker.current_memory_allocated
	warm_peak := tracker.tracker.peak_memory_allocated
	testing.expectf(t, warm_live > 0,
		"the persistent projection should own tracked storage (live=%d total=%d count=%d nodes=%d)",
		warm_live, tracker.tracker.total_memory_allocated, tracker.tracker.total_allocation_count, len(host.projection.nodes))

	for cycle in 0..<64 {
		if !sync_test_set_label(&rt, labels[cycle%2]) {
			testing.expect(t, false, "each cycle should publish a changed semantic revision")
			return
		}
		inset := f32(0)
		if cycle%2 == 1 { inset = 1 }
		if !native_accessibility_sync(&host, &rt, inset, 1, 1) {
			testing.expectf(t, false, "cycle %d should synchronize", cycle)
			return
		}
		if !sync_test_tracker_balanced(t, &tracker.tracker, warm_live,
			"repeated accessibility sync") { return }
		if cycle == 0 {
			runtime_live_before = rt.allocation_stats.persistent_requested_bytes_live
		} else {
			testing.expectf(t, rt.allocation_stats.persistent_requested_bytes_live == runtime_live_before,
				"cycle %d changed runtime persistent bytes from %d to %d",
				cycle, runtime_live_before, rt.allocation_stats.persistent_requested_bytes_live)
		}
	}
	// A warmup-sized transient snapshot may coexist with the persistent
	// projection, but repeated synchronization must not accumulate either.
	peak_growth := tracker.tracker.peak_memory_allocated - warm_live
	testing.expectf(t, peak_growth <= 1<<20,
		"transient accessibility memory grew by %d bytes, expected a bounded snapshot-sized high-water mark",
		peak_growth)
	testing.expectf(t, tracker.tracker.peak_memory_allocated >= warm_peak,
		"peak memory accounting should remain monotonic")
}

@(test)
test_native_accessibility_projection_owns_copied_data_after_snapshot_and_runtime :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	label := "Persistent label survives runtime"
	description := "Persistent description survives arena"
	value := "Persistent value survives arena"
	if !alicorn.semantic_node_set(&rt, alicorn.Semantic_Node_Description{
		id=SYNC_TEST_PRIMARY_ID,
		role=.Button,
		label=label,
		description=description,
		value=value,
		tree_order=1,
	}) || !alicorn.semantic_commit(&rt) {
		testing.expect(t, false, "ownership fixture should publish")
		alicorn.destroy_runtime(&rt)
		return
	}
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		alicorn.destroy_runtime(&rt)
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)
	label_copy := strings.clone(label)
	defer delete(label_copy)
	description_copy := strings.clone(description)
	defer delete(description_copy)
	value_copy := strings.clone(value)
	defer delete(value_copy)
	if !native_accessibility_sync(&host, &rt, 0, 1, 1) {
		testing.expect(t, false, "initial accessibility sync should succeed")
		alicorn.destroy_runtime(&rt)
		return
	}
	projected, found := accessibility_projection_node_by_semantic_id(host.projection, SYNC_TEST_PRIMARY_ID)
	if !found {
		testing.expect(t, false, "projection should contain the described node")
		alicorn.destroy_runtime(&rt)
		return
	}
	// Destroy both the transient arena (already gone when sync returned) and the
	// runtime that authored the strings. The projection must own its copies.
	alicorn.destroy_runtime(&rt)
	projected, found = accessibility_projection_node_by_semantic_id(host.projection, SYNC_TEST_PRIMARY_ID)
	testing.expect(t, found &&
		projected.label == label_copy &&
		projected.description == description_copy &&
		projected.value == value_copy,
		"the persistent projection must own label, description and value after the runtime is destroyed")
	if found {
		when ODIN_OS == .Windows || ODIN_OS == .Darwin || ODIN_OS == .Linux {
			node, node_ok := native_accessibility_build_node(projected, 0)
			testing.expect(t, node_ok, "an AccessKit node should build from the persistent projection")
			if node_ok {
				defer ak.node_destroy(&node)
				accesskit_label := ak.accesskit_node_label(node.raw)
				if accesskit_label != nil {
					defer ak.accesskit_string_free(accesskit_label)
					testing.expect(t, libc.strcmp(accesskit_label, cstring("Persistent label survives runtime")) == 0,
						"AccessKit must copy the projected label into its own retained node")
				} else {
					testing.expect(t, false, "the AccessKit node should retain the copied label")
				}
			}
		}
	}
}

@(test)
test_native_accessibility_sync_early_returns_do_not_leak :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 8, 256)
	defer alicorn.destroy_runtime(&rt)
	ambient: Sync_Test_Ambient_Temp
	previous_temp, ambient_temp := sync_test_ambient_temp_begin(&ambient)
	context.temp_allocator = ambient_temp
	defer {
		context.temp_allocator = previous_temp
		sync_test_ambient_temp_destroy(&ambient)
	}
	ambient_live := ambient.tracking.current_memory_allocated
	ambient_allocations := ambient.tracking.total_allocation_count

	if native_accessibility_sync(nil, &rt) { testing.expect(t, false, "nil host must be rejected") }
	if native_accessibility_sync(&Native_Accessibility_Host{}, &rt) {
		testing.expect(t, false, "an uninitialized host must be rejected")
	}
	uninitialized_host := Native_Accessibility_Host{}
	if native_accessibility_sync(&uninitialized_host, nil) { testing.expect(t, false, "nil runtime must be rejected") }
	testing.expect(t, ambient.tracking.current_memory_allocated == ambient_live &&
		ambient.tracking.total_allocation_count == ambient_allocations,
		"argument validation returns must not allocate transient snapshot memory")

	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)
	native_accessibility_host_shutdown(&host)
	if native_accessibility_sync(&host, &rt) { testing.expect(t, false, "an inactive host must not synchronize") }
	if host.projection_ready { testing.expect(t, false, "an inactive host must not build a projection") }
	testing.expect(t, ambient.tracking.current_memory_allocated == ambient_live &&
		ambient.tracking.total_allocation_count == ambient_allocations,
		"the inactive return must not allocate transient snapshot memory")
}

@(test)
test_native_accessibility_sync_plan_idle_returns_without_allocating :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 16, 256)
	defer alicorn.destroy_runtime(&rt)
	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	tracker_allocator := sync_test_alloc_tracker_begin(&tracker)
	context.allocator = tracker_allocator
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)
	if !native_accessibility_sync(&host, &rt, 0, 1, 1) {
		testing.expect(t, false, "first sync should build a projection")
		return
	}
	live := tracker.tracker.current_memory_allocated
	allocations := tracker.tracker.total_allocation_count
	if native_accessibility_sync(&host, &rt, 0, 1, 1) {
		testing.expect(t, false, "an unchanged sync should be idle")
	}
	testing.expect(t, tracker.tracker.current_memory_allocated == live &&
		tracker.tracker.total_allocation_count == allocations,
		"the idle return must not create a snapshot or touch tracked memory")
}

@(test)
test_native_accessibility_sync_revision_mismatch_releases_arena :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 8, 256)
	defer alicorn.destroy_runtime(&rt)
	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	tracker_allocator := sync_test_alloc_tracker_begin(&tracker)
	context.allocator = tracker_allocator
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)

	baseline := tracker.tracker.current_memory_allocated
	hook := Sync_Test_Hook{
		backing=context.allocator,
		runtime=&rt,
		revision_bump=true,
	}
	context.allocator = sync_test_hook_allocator(&hook)
	synced := native_accessibility_sync(&host, &rt, 0, 1, 1)
	context.allocator = tracker_allocator
	testing.expect(t, hook.fired, "the hook allocator should observe the sync arena allocation")
	testing.expect(t, !synced, "a revision change during snapshot capture must reject the snapshot")
	testing.expect(t, !host.projection_ready, "the rejected snapshot must not publish a projection")
	testing.expect(t, tracker.tracker.current_memory_allocated == baseline,
		"the revision mismatch return must destroy the sync arena")
}

@(test)
test_native_accessibility_sync_deactivation_during_snapshot_releases_arena :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 8, 256)
	defer alicorn.destroy_runtime(&rt)
	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	tracker_allocator := sync_test_alloc_tracker_begin(&tracker)
	context.allocator = tracker_allocator
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)

	baseline := tracker.tracker.current_memory_allocated
	hook := Sync_Test_Hook{
		backing=context.allocator,
		host=&host,
		deactivate=true,
	}
	context.allocator = sync_test_hook_allocator(&hook)
	synced := native_accessibility_sync(&host, &rt, 0, 1, 1)
	context.allocator = tracker_allocator
	testing.expect(t, hook.fired, "the hook allocator should observe the sync arena allocation")
	testing.expect(t, !synced, "deactivation before publication must stop the sync")
	testing.expect(t, !host.active && !host.projection_ready,
		"deactivation must leave the host inactive without a projection")
	testing.expect(t, tracker.tracker.current_memory_allocated == baseline,
		"the deactivation return must destroy the sync arena")
}

@(test)
test_native_accessibility_sync_initial_projection_failure_releases_arena :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 8, 256)
	defer alicorn.destroy_runtime(&rt)
	// A zero semantic ID is rejected by the projection builders. Inserting it
	// directly bypasses the public validator to force that failure path.
	rt.semantic_entities[alicorn.Semantic_ID{}] = alicorn.Semantic_Entity{
		node=alicorn.Semantic_Node{role=.Button},
	}
	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	tracker_allocator := sync_test_alloc_tracker_begin(&tracker)
	context.allocator = tracker_allocator
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)
	baseline := tracker.tracker.current_memory_allocated

	if native_accessibility_sync(&host, &rt, 0, 1, 1) {
		testing.expect(t, false, "an invalid semantic snapshot must fail projection")
	}
	testing.expect(t, !host.projection_ready, "failed initial projection must stay unpublished")
	testing.expect(t, tracker.tracker.current_memory_allocated == baseline,
		"the initial projection failure must release snapshot and projection storage")
}

@(test)
test_native_accessibility_sync_full_snapshot_failure_releases_arena :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 8, 256)
	defer alicorn.destroy_runtime(&rt)
	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	tracker_allocator := sync_test_alloc_tracker_begin(&tracker)
	context.allocator = tracker_allocator
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)
	host_baseline := tracker.tracker.current_memory_allocated
	if !native_accessibility_sync(&host, &rt, 0, 1, 1) {
		testing.expect(t, false, "initial sync should publish")
		return
	}
	rt.semantic_entities[alicorn.Semantic_ID{}] = alicorn.Semantic_Entity{
		node=alicorn.Semantic_Node{role=.Button},
	}
	// Force semantic_update_since to require a full snapshot by advancing past
	// the retained exact-base transition.
	rt.semantic_revision += 2

	if native_accessibility_sync(&host, &rt, 0, 1, 1) {
		testing.expect(t, false, "a broken full snapshot must fail the rebuild")
	}
	testing.expect(t, !host.projection_ready, "failed full rebuild must clear projection readiness")
	testing.expect(t, tracker.tracker.current_memory_allocated == host_baseline,
		"the full snapshot failure must release old projection and transient snapshot storage")
}

@(test)
test_native_accessibility_sync_incremental_fallback_failure_releases_arena :: proc(t: ^testing.T) {
	rt := sync_test_runtime_make(t, 8, 256)
	defer alicorn.destroy_runtime(&rt)
	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	tracker_allocator := sync_test_alloc_tracker_begin(&tracker)
	context.allocator = tracker_allocator
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !sync_test_host_init(&host, &waker) {
		testing.expect(t, false, "accessibility host should initialize")
		return
	}
	_ = waker
	defer native_accessibility_host_destroy(&host)
	host_baseline := tracker.tracker.current_memory_allocated
	if !native_accessibility_sync(&host, &rt, 0, 1, 1) {
		testing.expect(t, false, "initial sync should publish")
		return
	}
	// Make the incremental path report Requires_Snapshot even for an unchanged
	// revision, then make the fallback full snapshot invalid.
	host.projection.keyboard_focus_semantic_id = alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=999}
	rt.semantic_entities[alicorn.Semantic_ID{}] = alicorn.Semantic_Entity{
		node=alicorn.Semantic_Node{role=.Button},
	}
	if native_accessibility_sync(&host, &rt, 4, 1, 1) {
		testing.expect(t, false, "a broken fallback snapshot must fail the sync")
	}
	testing.expect(t, !host.projection_ready, "failed incremental fallback must clear projection readiness")
	testing.expect(t, tracker.tracker.current_memory_allocated == host_baseline,
		"the incremental fallback failure must release delta, snapshot and projection storage")
}

@(test)
test_native_accessibility_sync_multiple_windows_and_activation_cycles :: proc(t: ^testing.T) {
	first := sync_test_runtime_make(t, 12, 256)
	defer alicorn.destroy_runtime(&first)
	second := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&second)
	second_id := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=1000}
	second_label := strings.repeat("S", 256)
	defer delete(second_label, context.allocator)
	if !alicorn.semantic_node_set(&second, alicorn.Semantic_Node_Description{
		id=second_id,
		role=.Static_Text,
		label=second_label,
		tree_order=1,
	}) || !alicorn.semantic_commit(&second) {
		testing.expect(t, false, "second window runtime should publish")
		return
	}
	labels := [2]string{strings.repeat("A", 256), strings.repeat("B", 256)}
	defer delete(labels[0], context.allocator)
	defer delete(labels[1], context.allocator)

	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	tracker_allocator := sync_test_alloc_tracker_begin(&tracker)
	context.allocator = tracker_allocator
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}

	first_host: Native_Accessibility_Host
	first_waker: Native_Host_Event_Waker
	if !sync_test_host_init(&first_host, &first_waker) {
		testing.expect(t, false, "first accessibility host should initialize")
		return
	}
	_ = first_waker
	defer if first_host.mutex != nil { native_accessibility_host_destroy(&first_host) }
	second_host: Native_Accessibility_Host
	second_waker: Native_Host_Event_Waker
	if !sync_test_host_init(&second_host, &second_waker) {
		testing.expect(t, false, "second accessibility host should initialize")
		return
	}
	_ = second_waker
	defer if second_host.mutex != nil { native_accessibility_host_destroy(&second_host) }

	if !native_accessibility_sync(&first_host, &first, 0, 1, 1) ||
	   !native_accessibility_sync(&second_host, &second, 0, 1, 1) {
		testing.expect(t, false, "both window hosts should publish independently")
		return
	}
	baseline := tracker.tracker.current_memory_allocated
	for cycle in 0..<32 {
		if !sync_test_set_label(&first, labels[cycle%2]) {
			testing.expect(t, false, "first window should publish each cycle")
			return
		}
		inset_a := f32(0)
		if cycle%2 == 1 { inset_a = 1 }
		inset_b := f32(2)
		if cycle%2 == 1 { inset_b = 3 }
		if !native_accessibility_sync(&first_host, &first, inset_a, 1, 1) ||
		   !native_accessibility_sync(&second_host, &second, inset_b, 1, 1) {
			testing.expectf(t, false, "cycle %d should synchronize both windows", cycle)
			return
		}
		if !sync_test_tracker_balanced(t, &tracker.tracker, baseline,
			"multi-window synchronization") { return }
	}
	first_node, first_found := accessibility_projection_node_by_semantic_id(first_host.projection, SYNC_TEST_PRIMARY_ID)
	second_node, second_found := accessibility_projection_node_by_semantic_id(second_host.projection, second_id)
	_, cross_found := accessibility_projection_node_by_semantic_id(first_host.projection, second_id)
	testing.expect(t, first_found && first_node.label == labels[31%2] &&
		second_found && second_node.label == second_label && !cross_found,
		"each window projection must own only its own current copied strings")

	// Deactivate and destroy the second window. Its projection storage must be
	// released while the first window remains usable.
	native_accessibility_host_shutdown(&second_host)
	if native_accessibility_sync(&second_host, &second, 0, 1, 1) {
		testing.expect(t, false, "a deactivated window must stop synchronizing")
	}
	if !native_accessibility_sync(&first_host, &first, 4, 1, 1) {
		testing.expect(t, false, "the surviving window must continue synchronizing")
	}
	native_accessibility_host_destroy(&second_host)
	testing.expectf(t, tracker.tracker.current_memory_allocated > 0 &&
		tracker.tracker.current_memory_allocated < baseline,
		"destroying one window host should release only its own storage (%d live, baseline %d)",
		tracker.tracker.current_memory_allocated, baseline)
	native_accessibility_host_destroy(&first_host)
	testing.expectf(t, tracker.tracker.current_memory_allocated == 0,
		"all window host memory should be released, found %d live bytes",
		tracker.tracker.current_memory_allocated)

	// Reactivation cycle: the same runtime can be attached to a fresh host and
	// restore a projection after a deactivated sync was rejected.
	reactivated: Native_Accessibility_Host
	reactivated_waker: Native_Host_Event_Waker
	if !sync_test_host_init(&reactivated, &reactivated_waker) {
		testing.expect(t, false, "reactivated accessibility host should initialize")
		return
	}
	_ = reactivated_waker
	native_accessibility_host_destroy(&reactivated)
	if !sync_test_set_label(&first, labels[0]) {
		testing.expect(t, false, "reactivation should publish a changed revision")
		return
	}
	final_host: Native_Accessibility_Host
	final_waker: Native_Host_Event_Waker
	if !sync_test_host_init(&final_host, &final_waker) {
		testing.expect(t, false, "final accessibility host should initialize")
		return
	}
	_ = final_waker
	defer native_accessibility_host_destroy(&final_host)
	if !native_accessibility_sync(&final_host, &first, 0, 1, 1) {
		testing.expect(t, false, "the fresh host should rebuild the projection")
		return
	}
	final_node, final_found := accessibility_projection_node_by_semantic_id(final_host.projection, SYNC_TEST_PRIMARY_ID)
	testing.expect(t, final_found && final_node.label == labels[0],
		"a reactivated host should own a fresh copy of the current label")
}

// A scrolled editor changes a few small nodes every frame while the document's
// text stays the same. The sync must not cost the document's size.
@(test)
test_native_accessibility_sync_does_not_copy_unchanged_document_text :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	area := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=100}
	run := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=101}
	document := strings.repeat("x", 1<<20)
	defer delete(document)
	lengths := make([]u8, len(document))
	defer delete(lengths)
	for &length in lengths { length = 1 }
	testing.expect(t, alicorn.semantic_node_set(&rt, {id=area, role=.Text_Area, label="Document", tree_order=2}), "the area should publish")
	testing.expect(t, alicorn.semantic_text_run_set(&rt, run, area, document, lengths, 0), "the document text should publish")
	testing.expect(t, sync_test_set_label(&rt, "Line 0"), "the status should publish")

	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	context.allocator = sync_test_alloc_tracker_begin(&tracker)
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}
	host: Native_Accessibility_Host
	waker: Native_Host_Event_Waker
	if !testing.expect(t, sync_test_host_init(&host, &waker), "accessibility host should initialize") { return }
	defer native_accessibility_host_destroy(&host)
	if !testing.expect(t, native_accessibility_sync(&host, &rt, 0, 1, 1), "the initial sync should publish the document") { return }

	labels := [2]string{"Line 1", "Line 2"}
	warm_live := tracker.tracker.current_memory_allocated
	for cycle in 0..<8 {
		before := tracker.tracker.total_memory_allocated
		testing.expect(t, sync_test_set_label(&rt, labels[cycle%2]), "each cycle should publish a small change")
		testing.expect(t, native_accessibility_sync(&host, &rt, 0, 1, 1), "each cycle should synchronize")
		allocated := tracker.tracker.total_memory_allocated-before
		testing.expectf(t, allocated < i64(len(document)/4),
			"cycle %d allocated %d bytes for a small change beside %d bytes of unchanged text", cycle, allocated, len(document))
		if !sync_test_tracker_balanced(t, &tracker.tracker, warm_live, "a small change") { return }
	}
	projected, found := accessibility_projection_node_by_semantic_id(host.projection, run)
	testing.expect(t, found && projected.value == document && len(projected.text_run_character_lengths) == len(document),
		"the projection should still hold the whole document")
}

// Replaced, added and removed nodes own their text while unchanged ones hand
// theirs over, whether the update is applied or rejected.
@(test)
test_accessibility_projection_update_keeps_text_ownership_balanced :: proc(t: ^testing.T) {
	keep := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=1}
	change := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=2}
	remove := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=3}
	add := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=4}
	first := accessibility_projection_test_snapshot(1, {
		{id=keep, role=.Group, label="Kept", tree_order=1},
		{id=change, role=.Button, label="Before", parent=keep, tree_order=2},
		{id=remove, role=.Button, label="Removed", parent=keep, tree_order=3},
	})
	next := accessibility_projection_test_snapshot(2, {
		{id=keep, role=.Group, label="Kept", tree_order=1},
		{id=change, role=.Button, label="After", parent=keep, tree_order=2},
		{id=add, role=.Button, label="Added", parent=keep, tree_order=3},
	})
	tracker: Sync_Test_Alloc_Tracker
	previous_allocator := context.allocator
	context.allocator = sync_test_alloc_tracker_begin(&tracker)
	defer {
		context.allocator = previous_allocator
		sync_test_alloc_tracker_destroy(&tracker)
	}

	projection, status := accessibility_projection_from_snapshot(first, context.allocator)
	testing.expect(t, status == .Success, "the first tree should project")
	kept, _ := accessibility_projection_node_by_semantic_id(projection, keep)
	live := tracker.tracker.current_memory_allocated

	// The unknown removal is found after another node was already removed, and
	// the unknown change after another node was already replaced.
	unknown := alicorn.Semantic_ID{namespace=SYNC_TEST_NAMESPACE, value=99}
	rejected := [2]alicorn.Semantic_Update_View{
		{from_revision=1, to_revision=2, removed_ids={remove, unknown}},
		{from_revision=1, to_revision=2, changed_ids={change, add, unknown}, removed_ids={remove}},
	}
	for update in rejected {
		delta, result := accessibility_projection_apply_update(&projection, update, next, context.allocator)
		accessibility_projection_delta_destroy(&delta)
		current, found := accessibility_projection_node_by_semantic_id(projection, change)
		testing.expect(t, result == .Requires_Snapshot && projection.revision == 1 && len(projection.nodes) == 4 &&
			found && current.label == "Before", "a rejected update must leave the projection untouched")
		sync_test_tracker_balanced(t, &tracker.tracker, live, "a rejected update")
	}

	delta, result := accessibility_projection_apply_update(&projection,
		{from_revision=1, to_revision=2, changed_ids={change, add}, removed_ids={remove}}, next, context.allocator)
	changed, changed_found := accessibility_projection_node_by_semantic_id(projection, change)
	added, added_found := accessibility_projection_node_by_semantic_id(projection, add)
	after, _ := accessibility_projection_node_by_semantic_id(projection, keep)
	testing.expect(t, result == .Applied && len(projection.nodes) == 4 && changed_found && changed.label == "After" &&
		added_found && added.label == "Added", "the update should be applied")
	testing.expect(t, after.label == "Kept" && raw_data(after.label) == raw_data(kept.label), "unchanged text should be handed over, not copied")
	accessibility_projection_delta_destroy(&delta)
	accessibility_projection_destroy(&projection)
	sync_test_tracker_balanced(t, &tracker.tracker, 0, "an applied update")
	testing.expect(t, len(tracker.tracker.bad_free_array) == 0, "no text should be released twice")
}
