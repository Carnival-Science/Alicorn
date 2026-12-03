#+build !js

package alicorn

import "core:testing"

// #260 memory pilot: the pending buffer keeps enough capacity for the largest
// description in a window of frames and releases growth slack and shrunken
// trees, without thrashing when the tree alternates between sizes. Capacity is
// reserved explicitly so the tests do not depend on the compiler runtime's
// dynamic-array growth policy.

pending_retention_describe :: proc(rt: ^Runtime, rows: int) {
	invalidate_root(rt, "pending retention fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("retention-root"), style=layout_style(.Column, width=-1, height=-1))
	for index in 0..<rows {
		container_begin(&ui, .Container, key=key_u64(u64(index+1)), style=layout_style(.Row, width=-1, height=4))
		container_end(&ui)
	}
	container_end(&ui)
	end_frame(&ui)
}

@(test)
test_pending_buffer_releases_growth_slack_after_window :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 8000})
	defer destroy_runtime(&rt)
	rows := 1100
	reserve(&rt.pending, 4096) // growth slack well beyond the retention threshold
	for _ in 0..<PENDING_RETENTION_WINDOW_FRAMES+1 { pending_retention_describe(&rt, rows) }
	items := rows+1
	target := items + items/8
	testing.expectf(t, cap(rt.pending) == target && rt.stats.pending_buffer_trims == 1,
		"a steady tree should retain its peak plus one eighth (capacity %d, expected %d, trims %d)",
		cap(rt.pending), target, rt.stats.pending_buffer_trims)
	for _ in 0..<3*PENDING_RETENTION_WINDOW_FRAMES { pending_retention_describe(&rt, rows) }
	testing.expect(t, rt.stats.pending_buffer_trims == 1, "a right-sized steady buffer must not be trimmed again")

	fresh := new_runtime(Rect{0, 0, 320, 8000})
	defer destroy_runtime(&fresh)
	pending_retention_describe(&fresh, rows)
	testing.expect(t, layout_composition_test_geometry_matches(&rt, &fresh),
		"descriptions after a trim must match a fresh runtime")
}

@(test)
test_pending_buffer_releases_capacity_after_tree_shrinks :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 8000})
	defer destroy_runtime(&rt)
	reserve(&rt.pending, 2048)
	for _ in 0..<PENDING_RETENTION_WINDOW_FRAMES { pending_retention_describe(&rt, 1500) }
	large_capacity := cap(rt.pending)
	for _ in 0..<2*PENDING_RETENTION_WINDOW_FRAMES+1 { pending_retention_describe(&rt, 40) }
	testing.expectf(t, cap(rt.pending) < large_capacity/8 && cap(rt.pending) >= 41,
		"a shrunken tree should release retained capacity (capacity %d after %d)", cap(rt.pending), large_capacity)
}

@(test)
test_pending_buffer_keeps_capacity_for_alternating_sizes :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 8000})
	defer destroy_runtime(&rt)
	reserve(&rt.pending, 4096)
	for frame in 0..<6*PENDING_RETENTION_WINDOW_FRAMES {
		pending_retention_describe(&rt, 1100 if frame%2 == 0 else 30)
	}
	testing.expectf(t, cap(rt.pending) >= 1101 && rt.stats.pending_buffer_trims <= 1,
		"alternating sizes must keep room for the larger tree without repeated trims (capacity %d, trims %d)",
		cap(rt.pending), rt.stats.pending_buffer_trims)
}

@(test)
test_pending_buffer_keeps_moderate_slack :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 8000})
	defer destroy_runtime(&rt)
	// 1,801 items: target 2,026, so 2,048 slots are within the threshold.
	reserve(&rt.pending, 2048)
	for _ in 0..<2*PENDING_RETENTION_WINDOW_FRAMES { pending_retention_describe(&rt, 1800) }
	testing.expectf(t, cap(rt.pending) == 2048 && rt.stats.pending_buffer_trims == 0,
		"capacity within a quarter of the peak plus one eighth is retained (capacity %d, trims %d)",
		cap(rt.pending), rt.stats.pending_buffer_trims)
}
