#+build !js
package alicorn

import "core:testing"

@(private="file")
Trip :: struct { row, panel, reduce: bool, scroll: f32, identity: u64, second: bool }

@(private="file")
Trip_Nodes :: struct { row, panel: Node_ID }

@(private="file")
trip_build :: proc(rt: ^Runtime, trip: Trip) -> (nodes: Trip_Nodes) {
	picture :: proc(ui: ^UI, rt: ^Runtime, key: string, width, height: f32, identity: u64) -> Node_ID {
		node := gpu_surface_drawing(ui, key, layout_style(width=width, height=height), 1)
		if gpu_surface_drawing_begin(ui, node) {
			gpu_surface_drawing_rect(ui, {0, 0, 1, 1}, {1, 1, 1, 1})
			gpu_surface_drawing_end(ui)
		}
		_ = motion_travel_declare(rt, node, identity)
		return node
	}
	invalidate_root(rt, "travel fixture")
	ui, ready := begin_frame(rt)
	if !ready { return }
	container_begin_simple(&ui, .Root, key="trip-root", style=layout_style(.Row, width=600, height=200))
	scope: Style_Environment_Scope
	if trip.reduce {
		scope = style_environment_push(&ui, Style_Environment{accessibility=Accessibility_Appearance_Preferences{reduce_motion=true}, accessibility_set=true})
	}
	container_begin_simple(&ui, .Container, key="trip-list", style=layout_style(.Column, width=100, height=200, clip=true))
	if trip.scroll > 0 { container_begin_simple(&ui, .Container, key="trip-space", style=layout_style(width=10, height=trip.scroll)); container_end(&ui) }
	if trip.row {
		container_begin_simple(&ui, .Container, key="trip-row", style=layout_style(.Row, width=100, height=20))
		nodes.row = picture(&ui, rt, "row-picture", 100, 20, trip.identity)
		container_end(&ui)
	}
	container_end(&ui)
	if trip.panel {
		container_begin_simple(&ui, .Container, key="trip-panel", style=layout_style(.Column, width=400, height=100, clip=true))
		nodes.panel = picture(&ui, rt, "panel-picture", 400, 60, trip.identity)
		if trip.second { _ = picture(&ui, rt, "second-picture", 400, 20, trip.identity) }
		_ = button(&ui, "Use", key=key_string("trip-use"), style=layout_style(width=60, height=20))
		container_end(&ui)
	}
	if trip.reduce { style_environment_pop(&ui, scope) }
	container_end(&ui)
	end_frame(&ui)
	frame_submission_succeeded(rt)
	return
}

// What is painted of a canvas: where, and how much of it is there.
@(private="file")
trip_seen :: proc(rt: ^Runtime, id: Node_ID) -> (rect, clip: Rect, count: int, last: bool) {
	for command, index in rt.display {
		if command.owner != id || command.opacity <= 0 { continue }
		geometry := command.payload.(Geometry_Paint)
		stretch := geometry.stretch if geometry.stretch != {} else [2]f32{1, 1}
		rect = {command.bounds.x+command.translation.x, command.bounds.y+command.translation.y, command.bounds.w*stretch.x, command.bounds.h*stretch.y}
		clip, last = command.clip, index == len(rt.display)-1
		count += 1
	}
	return
}

@(private="file")
trip_after :: proc(rt: ^Runtime, ms: i64) {
	_ = motion_tick(rt, rt.motion_time+Motion_Time(ms*1_000_000))
	if !rt.presentation_pending { return }
	ui := UI{runtime=rt}
	rt.frame_open = true
	end_presentation_frame(&ui)
	frame_submission_succeeded(rt)
}

@(test)
test_a_drawing_travels_to_where_it_appears :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 600, 200})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	_ = trip_build(&rt, {row=true, scroll=50, identity=7})
	nodes := trip_build(&rt, {panel=true, identity=7})
	rect, clip, count, last := trip_seen(&rt, nodes.panel)
	testing.expect_value(t, rect, Rect{0, 50, 100, 20})
	testing.expect_value(t, clip, rt.viewport) // no pane cuts it off
	testing.expect(t, count == 1 && last, "it is painted once, above the rest")
	// Its place is where it goes, from the start.
	testing.expect_value(t, rt.nodes[nodes.panel].bounds, Rect{100, 0, 400, 60})
	previous := rect
	for _ in 0..<5 {
		trip_after(&rt, 40)
		rect, _, count, _ = trip_seen(&rt, nodes.panel)
		testing.expect(t, count == 1 && rect.x > previous.x && rect.w > previous.w && rect.y < previous.y, "it goes on and grows")
		previous = rect
	}
	trip_after(&rt, 2000)
	rect, clip, count, last = trip_seen(&rt, nodes.panel)
	testing.expect_value(t, rect, Rect{100, 0, 400, 60})
	testing.expect_value(t, clip, Rect{100, 0, 400, 100}) // that of its pane again
	testing.expect(t, count == 1 && !last)
	testing.expect_value(t, motion_activity(&rt).active_owners, 0)
}

@(test)
test_a_travel_turns_back_from_where_it_is :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 600, 200})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	_ = trip_build(&rt, {row=true, scroll=50, identity=7})
	nodes := trip_build(&rt, {panel=true, identity=7})
	trip_after(&rt, 60)
	midway, _, _, _ := trip_seen(&rt, nodes.panel)
	nodes = trip_build(&rt, {row=true, scroll=50, identity=7})
	back, _, count, _ := trip_seen(&rt, nodes.row)
	testing.expectf(t, count == 1 && abs(back.x-midway.x) < 0.01 && abs(back.w-midway.w) < 0.01, "from %v, not %v", midway, back)
	trip_after(&rt, 2000)
	back, _, _, _ = trip_seen(&rt, nodes.row)
	testing.expect_value(t, back, Rect{0, 50, 100, 20})
}

@(test)
test_two_canvases_that_stay_exchange_what_they_show :: proc(t: ^testing.T) {
	pair :: proc(rt: ^Runtime, first, second: u64) -> (a, b: Node_ID) {
		invalidate_root(rt, "pair fixture")
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(&ui, .Root, key="pair-root", style=layout_style(.Column, width=100, height=200))
		for key, index in ([2]string{"first", "second"}) {
			node := gpu_surface_drawing(&ui, key, layout_style(width=100, height=40), 1)
			if gpu_surface_drawing_begin(&ui, node) {
				gpu_surface_drawing_rect(&ui, {0, 0, 1, 1}, {1, 1, 1, 1})
				gpu_surface_drawing_end(&ui)
			}
			identity := first if index == 0 else second
			if identity != 0 { _ = motion_travel_declare(rt, node, identity) }
			if index == 0 { a = node } else { b = node }
		}
		container_end(&ui)
		end_frame(&ui)
		frame_submission_succeeded(rt)
		return
	}
	rt := new_runtime(Rect{0, 0, 600, 200})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	_, _ = pair(&rt, 1, 2)
	a, _ := pair(&rt, 2, 3)
	rect, _, count, _ := trip_seen(&rt, a)
	testing.expect_value(t, rect, Rect{0, 40, 100, 40})
	testing.expect_value(t, count, 1)
	testing.expect_value(t, motion_activity(&rt).active_owners, 1) // 3 comes from nowhere
	_, _ = pair(&rt, 2, 3)
	testing.expect_value(t, motion_activity(&rt).active_owners, 1)
	trip_after(&rt, 2000)
	testing.expect_value(t, motion_activity(&rt).active_owners, 0)
	// One that stays and shows nothing any more has let go of it.
	a, _ = pair(&rt, 3, 0)
	rect, _, _, _ = trip_seen(&rt, a)
	testing.expect_value(t, rect, Rect{0, 40, 100, 40})
}

@(test)
test_nothing_travels_that_did_not_move :: proc(t: ^testing.T) {
	cases := []struct { name: string, before, after: Trip }{
		{"the other one stays", {row=true, identity=7}, {row=true, panel=true, identity=7}},
		{"it is another sound", {row=true, identity=7}, {panel=true, identity=8}},
		{"several had the number", {panel=true, second=true, identity=7}, {row=true, identity=7}},
		{"it was out of view", {row=true, scroll=195, identity=7}, {panel=true, identity=7}},
		{"motion is reduced", {row=true, identity=7}, {panel=true, reduce=true, identity=7}},
		{"there was none", {}, {panel=true, identity=7}},
	}
	for c in cases {
		rt := new_runtime(Rect{0, 0, 600, 200})
		defer destroy_runtime(&rt)
		_ = motion_clock_set_time(&rt, 0)
		_ = trip_build(&rt, c.before)
		_ = trip_build(&rt, c.after)
		testing.expect(t, motion_activity(&rt).active_owners == 0, c.name)
	}
}

@(test)
test_a_travel_ends_with_its_node_and_the_window :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 600, 200})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	_ = trip_build(&rt, {row=true, identity=7})
	_ = trip_build(&rt, {panel=true, identity=7})
	testing.expect_value(t, motion_activity(&rt).active_owners, 1)
	_ = trip_build(&rt, {})
	testing.expect_value(t, motion_activity(&rt).active_owners, 0)
	testing.expect_value(t, len(rt.motion_travel.entries), 0)
	_ = trip_build(&rt, {row=true, identity=7})
	_ = trip_build(&rt, {panel=true, identity=7})
	_ = runtime_set_viewport(&rt, Rect{0, 0, 500, 200})
	_ = trip_build(&rt, {panel=true, identity=7})
	testing.expect_value(t, motion_activity(&rt).active_owners, 0)
}
