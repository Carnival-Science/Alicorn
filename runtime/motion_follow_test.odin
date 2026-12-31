#+build !js
package alicorn

import "core:math"
import "core:testing"

@(private="file")
SECOND :: i64(1_000_000_000)

@(private="file")
follow_build :: proc(rt: ^Runtime, source: Motion_Source, width: f32 = 200, declare := true, present := true, reduce := false) -> (head: Node_ID) {
	invalidate_root(rt, "follow fixture")
	ui, ready := begin_frame(rt)
	if !ready { return }
	container_begin_simple(&ui, .Root, key="follow-root", style=layout_style(.Column, width=width, height=40))
	scope: Style_Environment_Scope
	if reduce {
		scope = style_environment_push(&ui, Style_Environment{accessibility=Accessibility_Appearance_Preferences{reduce_motion=true}, accessibility_set=true})
	}
	container_begin_simple(&ui, .Container, key="follow-lane", style=layout_style(.Column, width=width, height=40))
	if present {
		head = surface_begin(&ui, surface_core_color_role(.Accent), key=key_string("follow-head"),
			style=layout_style(.Row, height=20), fill=Color{0.2, 0.3, 0.4, 1})
		if declare { _ = motion_follow_declare(rt, head, source, 0, 10) }
		surface_end(&ui)
	}
	container_end(&ui)
	if reduce { style_environment_pop(&ui, scope) }
	container_end(&ui)
	end_frame(&ui)
	frame_submission_succeeded(rt)
	return
}

@(private="file")
follow_drawn :: proc(rt: ^Runtime, id: Node_ID) -> f32 {
	for command in rt.display { if command.owner == id { return command.translation[0] } }
	return math.nan_f32()
}

@(private="file")
follow_present :: proc(rt: ^Runtime) {
	if !rt.presentation_pending { return }
	ui := UI{runtime=rt}
	rt.frame_open = true
	end_presentation_frame(&ui)
	frame_submission_succeeded(rt)
}

@(test)
test_a_followed_value_moves_without_a_description :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 40})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	head := follow_build(&rt, {position=1, age_ns=SECOND/2, rate=1, playing=true, first=0, last=10})
	testing.expect_value(t, follow_drawn(&rt, head), 30)
	built := rt.stats.frames_built
	painted := rt.stats.paint_nodes_visited
	for step in 1..=10 {
		_ = motion_tick(&rt, Motion_Time(i64(step)*SECOND/10))
		follow_present(&rt)
		testing.expect_value(t, follow_drawn(&rt, head), f32(30+2*step))
	}
	testing.expect_value(t, rt.stats.frames_built, built)
	testing.expect_value(t, rt.stats.paint_nodes_visited, painted)
	testing.expect_value(t, rt.nodes[head].bounds.x, 0)
	// At the end it stands still, and the window has nothing more to do.
	_ = motion_tick(&rt, Motion_Time(20*SECOND))
	follow_present(&rt)
	testing.expect_value(t, follow_drawn(&rt, head), 200)
	testing.expect_value(t, motion_activity(&rt).active_owners, 0)
	_ = motion_tick(&rt, Motion_Time(21*SECOND))
	testing.expect(t, !rt.presentation_pending, "a value that stands still asks for no frame")
}

@(test)
test_a_followed_value_is_where_it_is_dragged_and_stays_when_stopped :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 40})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	source := Motion_Source{position=1, rate=1, playing=true, first=0, last=10}
	head := follow_build(&rt, source)
	_ = motion_tick(&rt, Motion_Time(SECOND))
	source.position, source.playing = 7, false
	_ = follow_build(&rt, source)
	testing.expect_value(t, follow_drawn(&rt, head), 140)
	testing.expect_value(t, motion_activity(&rt).active_owners, 0)
	// A new width moves it although it is stopped.
	_ = follow_build(&rt, source, width=400)
	testing.expect_value(t, follow_drawn(&rt, head), 280)
	// Reduced motion does not stop what a person needs to know.
	source.playing = true
	_ = follow_build(&rt, source, width=400, reduce=true)
	testing.expect_value(t, motion_activity(&rt).active_owners, 1)
	// It ends with its node.
	_ = follow_build(&rt, source, present=false)
	testing.expect_value(t, motion_activity(&rt).active_owners, 0)
	testing.expect_value(t, len(rt.motion_follow.follows), 0)
}

@(test)
test_a_followed_value_goes_round :: proc(t: ^testing.T) {
	source := Motion_Source{position=3, rate=1, playing=true, first=2, last=4, loops=true}
	testing.expect_value(t, motion_source_value(source, SECOND/2), 3.5)
	testing.expect_value(t, motion_source_value(source, SECOND*3/2), 2.5)
	testing.expect_value(t, motion_source_value(source, SECOND*7/2), 2.5)
	source.position = 0
	testing.expect_value(t, motion_source_value(source, SECOND), 1) // before the part that repeats
	source.position, source.loops = 3, false
	testing.expect_value(t, motion_source_value(source, 5*SECOND), 4)
	source.playing = false
	testing.expect_value(t, motion_source_value(source, 5*SECOND), 3)
}

@(test)
test_a_small_difference_from_the_source_does_not_show :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 2000, 40})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	source := Motion_Source{position=0, rate=1, playing=true, first=0, last=10}
	head := follow_build(&rt, source, width=2000) // 200 px a second
	off := [?]f64{0.004, -0.006, 0.008, -0.003, 0.009, -0.009}
	previous := follow_drawn(&rt, head)
	for frame in 1..=60 {
		at := i64(frame)*SECOND/60
		_ = motion_tick(&rt, Motion_Time(at))
		if frame%10 == 0 {
			source.position = f64(at)/1e9+off[frame/10-1]
			_ = follow_build(&rt, source, width=2000)
		} else {
			follow_present(&rt)
		}
		now := follow_drawn(&rt, head)
		step := now-previous
		testing.expectf(t, step >= 2 && step <= 5, "frame %d moved %v px of 3.33", frame, step)
		previous = now
	}
	// Somewhere else is shown at once.
	source.position = 5
	_ = follow_build(&rt, source, width=2000)
	testing.expect_value(t, follow_drawn(&rt, head), 1000)
}

@(test)
test_a_followed_value_refuses_what_it_cannot_place :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 40})
	defer destroy_runtime(&rt)
	invalidate_root(&rt, "follow")
	ui, _ := begin_frame(&rt)
	container_begin_simple(&ui, .Root, key="follow-root", style=layout_style(.Column, width=200, height=40))
	head := surface_begin(&ui, surface_core_color_role(.Accent), key=key_string("follow-head"), style=layout_style(.Row, height=20), fill=Color{1, 1, 1, 1})
	testing.expect_value(t, motion_follow_declare(&rt, head, {rate=1, playing=true}, 0, 1), Motion_Runtime_Status.Clock_Unavailable)
	testing.expect_value(t, motion_follow_declare(&rt, head, {}, 1, 1), Motion_Runtime_Status.Invalid_Value)
	testing.expect_value(t, motion_follow_declare(&rt, head, {position=math.nan_f64()}, 0, 1), Motion_Runtime_Status.Invalid_Value)
	testing.expect_value(t, motion_follow_declare(&rt, 99, {}, 0, 1), Motion_Runtime_Status.Owner_Not_Described)
	surface_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	testing.expect_value(t, motion_follow_declare(&rt, head, {}, 0, 1), Motion_Runtime_Status.Description_Required)
}
