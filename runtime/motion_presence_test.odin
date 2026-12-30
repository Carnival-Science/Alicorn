#+build !js
package alicorn

import "core:testing"

// Issue #142 conformance: a node leaves the application at once and the screen
// a little later.

Presence_Fixture :: struct {
	sidebar, reduce_motion, undeclared, popup, cut, cut_rows: bool,
	offset: [2]f32,
	delay_ns: u64,
	label: string,
	rows: []u64,
	main_x: f32,
	shadow: Surface_Shadow, // of the sidebar
}

Presence_Nodes :: struct { sidebar, button, chart, main, popup: Node_ID, list: Virtual_List_Handle }

presence_test_build :: proc(rt: ^Runtime, fixture: Presence_Fixture) -> (nodes: Presence_Nodes) {
	invalidate_root(rt, "presence fixture update")
	ui, ready := begin_frame(rt)
	if !ready { return }
	if fixture.cut { _ = motion_cut_declare(rt) }
	container_begin_simple(&ui, .Root, key="presence-root", style=layout_style(.Row, width=300, height=200))
	scope: Style_Environment_Scope
	if fixture.reduce_motion {
		scope = style_environment_push(&ui, Style_Environment{
			accessibility=Accessibility_Appearance_Preferences{reduce_motion=true}, accessibility_set=true,
		})
	}
	if fixture.main_x > 0 { spacer(&ui, "presence-spacer", fixture.main_x) }
	pane := container_begin_simple(&ui, .Container, key="presence-pane", style=layout_style(.Row, width=280, height=200))
	if fixture.sidebar {
		nodes.sidebar = surface_begin(&ui, surface_core_color_role(.Accent), key=key_string("presence-sidebar"),
			style=layout_style(.Column, width=100, height=200, clip=true), fill=Color{0.2, 0.3, 0.4, 1}, shadow=fixture.shadow)
		if !fixture.undeclared { _ = motion_presence_declare(rt, nodes.sidebar, fixture.offset, delay_ns=fixture.delay_ns) }
		label := fixture.label if len(fixture.label) > 0 else "Folder"
		_ = button(&ui, label, key=key_string("presence-button"), style=layout_style(width=90, height=30))
		nodes.chart = gpu_surface(&ui, "presence-chart", Rect{0, 40, 90, 40}, 90, 40, 1)
		surface_end(&ui)
	}
	if fixture.rows != nil {
		nodes.list = virtual_list_begin(&ui, len(fixture.rows), 20, key=key_string("presence-list"),
			style=layout_style(.Column, width=150, height=100), scrollbars=.Hidden)
		_ = motion_continuity_declare(rt, nodes.list.content)
		if fixture.cut_rows { _ = motion_cut_declare(rt, nodes.list.content) }
		for index in nodes.list.first..<nodes.list.last {
			row := surface_begin(&ui, surface_core_color_role(.Accent), key=key_u64(fixture.rows[index]),
				style=layout_style(.Row, width=100, height=20), fill=Color{0.2, 0.3, 0.2, 1})
			_ = motion_presence_declare(rt, row)
			surface_end(&ui)
		}
		virtual_list_end(&ui, nodes.list)
	}
	nodes.main = surface_begin(&ui, surface_core_color_role(.Accent), key=key_string("presence-main"),
		style=layout_style(.Row, width=80, height=200), fill=Color{0.5, 0.5, 0.5, 1})
	surface_end(&ui)
	container_end(&ui)
	_ = pane
	if scope.active { style_environment_pop(&ui, scope) }
	container_end(&ui)
	if fixture.popup {
		nodes.popup = surface_begin(&ui, surface_core_color_role(.Accent), key=key_string("presence-popup"),
			style=layout_style(.Row, width=60, height=60), fill=Color{0.9, 0.5, 0.5, 1})
		_ = motion_presence_declare(rt, nodes.popup)
		surface_end(&ui)
	}
	end_frame(&ui)
	if nodes.chart != 0 {
		segments := [?]GPU_Surface_Line_Segment{{start={0, 0}, end={1, 1}, thickness=2, color={1, 0, 0, 1}}}
		_ = gpu_surface_update_geometry(rt, nodes.chart, segments[:], nil)
		if rt.presentation_pending {
			rt.frame_open = true
			flush := UI{runtime=rt}
			end_presentation_frame(&flush)
		}
	}
	if button_id, found := node_by_key(rt, key_string("presence-button"), .Button); found { nodes.button = button_id }
	return
}

@(private="file")
spacer :: proc(ui: ^UI, key: string, width: f32) {
	container_begin_simple(ui, .Container, key=key, style=layout_style(.Row, width=width, height=10))
	container_end(ui)
}

presence_test_runtime :: proc(t: ^testing.T) -> Runtime {
	rt := continuity_test_runtime()
	testing.expect(t, text_engine_load_font(&rt.text_engine, TOOLTIP_TEST_FONT), "the test needs the UI font")
	return rt
}

presence_test_step :: proc(rt: ^Runtime, at: Motion_Time) -> Motion_Tick_Result {
	tick := motion_tick(rt, at)
	if rt.presentation_pending {
		rt.frame_open = true
		ui := UI{runtime=rt}
		end_presentation_frame(&ui)
	}
	return tick
}

presence_test_settle :: proc(t: ^testing.T, rt: ^Runtime, loc := #caller_location) {
	at := rt.motion_time
	for _ in 0..<120 {
		at += 16_000_000
		if presence_test_step(rt, at).active_owners == 0 { return }
	}
	testing.expect(t, false, "motion never settled", loc=loc)
}

presence_test_exit_commands :: proc(rt: ^Runtime) -> (count: int) {
	for command in rt.display { if motion_exit_resource(rt, command.owner) != nil { count += 1 } }
	return
}

@(test)
test_presence_control_leaves_at_once_and_its_picture_later :: proc(t: ^testing.T) {
	rt := presence_test_runtime(t)
	defer destroy_runtime(&rt)
	nodes := presence_test_build(&rt, {sidebar=true})
	testing.expect(t, len(rt.motion_owners) == 0, "a first description does not animate")
	testing.expect(t, focus(&rt, nodes.button), "the button takes focus")
	bounds := rt.nodes[nodes.button].bounds
	semantic := rt.nodes[nodes.button].semantic_id
	x, y := bounds.x+5, bounds.y+5
	testing.expect_value(t, hit_test(&rt, x, y), nodes.button)

	_ = presence_test_build(&rt, {})
	_, retained := rt.nodes[nodes.button]
	testing.expect(t, !retained && rt.focused != nodes.button, "the control is gone and has no focus")
	testing.expect(t, hit_test(&rt, x, y) != nodes.button, "nothing of it can be pressed")
	_, exposed := rt.semantic_entities[semantic]
	testing.expect(t, semantic == {} || !exposed, "nothing of it is left for assistive technology")
	stats := motion_exit_stats(&rt)
	testing.expect(t, stats.active == 1 && stats.commands > 2 && stats.bytes > 0, "its picture stays")
	text, geometry := false, false
	for command in rt.display {
		if motion_exit_resource(&rt, command.owner) == nil { continue }
		#partial switch payload in command.payload {
		case Text_Paint:
			run, ok := paint_text_run_resolve(&rt, payload.run)
			text = ok && run.value == "Folder"
		case Geometry_Paint:
			view, ok := gpu_surface_payload_resolve(&rt, payload.geometry)
			geometry = ok && len(view.segments) == 1
		}
	}
	testing.expect(t, text && geometry, "text and geometry are still drawable")

	before := rt.stats
	last := f32(1)
	at := rt.motion_time
	for motion_exits_active(&rt) {
		at += 16_000_000
		_ = presence_test_step(&rt, at)
		for exit in rt.motion_presence.exits {
			testing.expect(t, exit.presented_opacity <= last, "it only fades")
			last = exit.presented_opacity
		}
		if !testing.expect(t, at < 1_000_000_000, "it ends") { return }
	}
	testing.expect(t, last < 0.05, "it ends once it can no longer be seen")
	testing.expect(t, rt.stats.frames_built == before.frames_built && rt.stats.layout_updates == before.layout_updates,
		"an exit describes and lays out nothing")
	stats = motion_exit_stats(&rt)
	testing.expect(t, stats.active == 0 && stats.commands == 0 && stats.resources == 0 && stats.bytes == 0, "it leaves nothing")
	testing.expect(t, presence_test_exit_commands(&rt) == 0, "the last frame without it was composed")
	testing.expect(t, motion_activity(&rt) == Motion_Activity{} && !rt.presentation_pending, "no work is left")
	fresh := continuity_test_runtime()
	defer destroy_runtime(&fresh)
	_ = presence_test_build(&fresh, {})
	testing.expect_value(t, len(rt.display), len(fresh.display))
}

@(test)
test_presence_waits_before_it_enters :: proc(t: ^testing.T) {
	rt := presence_test_runtime(t)
	defer destroy_runtime(&rt)
	_ = presence_test_build(&rt, {})
	nodes := presence_test_build(&rt, {sidebar=true, offset={-50, 0}, delay_ns=100_000_000})
	start := rt.motion_time
	for wait in ([]Motion_Time{48_000_000, 96_000_000}) {
		_ = presence_test_step(&rt, start+wait)
		owner := rt.motion_owners[nodes.sidebar]
		testing.expect(t, owner.presented_opacity == 0 && owner.presented_translation[0] == -50, "it waits unseen")
	}
	testing.expect_value(t, hit_test(&rt, 20, 10), nodes.button)
	_ = presence_test_step(&rt, start+140_000_000)
	shown := rt.motion_owners[nodes.sidebar].presented_opacity
	testing.expect(t, shown > 0 && shown < 1, "then it enters")
	// Going and coming back at once does not start another wait.
	_ = presence_test_build(&rt, {})
	_ = presence_test_build(&rt, {sidebar=true, offset={-50, 0}, delay_ns=100_000_000})
	_ = presence_test_step(&rt, start+172_000_000)
	testing.expect(t, rt.motion_owners[nodes.sidebar].presented_opacity > shown, "it goes on from there")
	presence_test_settle(t, &rt)
}

@(test)
test_presence_turns_back_from_where_it_is :: proc(t: ^testing.T) {
	rt := presence_test_runtime(t)
	defer destroy_runtime(&rt)
	fixture := Presence_Fixture{sidebar=true, offset={-40, 0}, label="Old"}
	nodes := presence_test_build(&rt, fixture)
	_ = presence_test_build(&rt, {})
	_ = presence_test_step(&rt, 80_000_000)
	exit := rt.motion_presence.exits[0]
	opacity, x := exit.presented_opacity, exit.presented_translation[0]
	testing.expect(t, opacity > 0.05 && opacity < 0.95 && x < -1, "it is half way out")

	// The same identity returns with other content, which is what is shown.
	fixture.label = "New"
	nodes = presence_test_build(&rt, fixture)
	testing.expect(t, !motion_exits_active(&rt) && len(rt.motion_presence.resources) == 0, "one of the two is shown, not both")
	owner := rt.motion_owners[nodes.sidebar]
	testing.expectf(t, abs(owner.presented_opacity-opacity) < 0.001 && abs(owner.presented_translation[0]-x) < 0.01,
		"it jumped from %v, %v to %v, %v", opacity, x, owner.presented_opacity, owner.presented_translation[0])
	velocity := motion_translation_sample(owner.translation, rt.motion_time).velocity
	testing.expect(t, velocity.x < 0, "and keeps its speed")
	testing.expect_value(t, rt.nodes[nodes.button].text_run.value, "New")

	// And out again before it is all the way in.
	_ = presence_test_step(&rt, 120_000_000)
	owner = rt.motion_owners[nodes.sidebar]
	opacity, x = owner.presented_opacity, owner.presented_translation[0]
	_ = presence_test_build(&rt, {})
	exit = rt.motion_presence.exits[0]
	first := exit.commands[0]
	testing.expect(t, abs(first.opacity*exit.presented_opacity-opacity) < 0.001, "the exit starts at the entrance's opacity")
	testing.expect(t, abs(first.translation[0]+exit.presented_translation[0]-x) < 0.01, "and at its place")
	target := x+f32(exit.translation.x.target)
	testing.expectf(t, abs(target+40) < 0.01, "it leaves to the same offset, not past it: %v", target)
	presence_test_settle(t, &rt)

	nodes = presence_test_build(&rt, fixture)
	testing.expect(t, rt.motion_owners[nodes.sidebar].presented_opacity == 0, "a later entrance starts over")
	presence_test_settle(t, &rt)
	testing.expect(t, len(rt.motion_owners) == 0, "a settled entrance holds no motion record")
	command, _ := motion_acceptance_find_command(&rt, nodes.sidebar)
	testing.expect(t, command.opacity == 1 && command.translation == [2]f32{}, "it rests at its place")
}

@(test)
test_presence_respects_reduced_motion_viewport_and_opt_in :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_ = presence_test_build(&rt, {sidebar=true, undeclared=true})
	_ = presence_test_build(&rt, {})
	testing.expect(t, rt.motion_presence == nil, "undeclared nodes just go, and allocate nothing")

	_ = presence_test_build(&rt, {sidebar=true, reduce_motion=true})
	testing.expect(t, len(rt.motion_owners) == 0, "reduced motion has no entrance")
	_ = presence_test_build(&rt, {reduce_motion=true})
	testing.expect(t, !motion_exits_active(&rt), "nor an exit")

	_ = presence_test_build(&rt, {sidebar=true})
	presence_test_settle(t, &rt)
	_ = presence_test_build(&rt, {})
	testing.expect(t, motion_exits_active(&rt), "it returns with the preference off")
	_ = presence_test_build(&rt, {reduce_motion=true})
	testing.expect(t, !motion_exits_active(&rt) && presence_test_exit_commands(&rt) == 0, "turning it on ends one under way")

	_ = presence_test_build(&rt, {sidebar=true})
	presence_test_settle(t, &rt)
	_ = presence_test_build(&rt, {})
	testing.expect(t, motion_exits_active(&rt), "one is under way")
	rt.viewport = Rect{0, 0, 320, 200}
	_ = presence_test_build(&rt, {})
	testing.expect(t, !motion_exits_active(&rt), "frozen geometry does not outlive its viewport")

	// No clock, no exit that could never end.
	still := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&still)
	_ = presence_test_build(&still, {sidebar=true})
	_ = presence_test_build(&still, {})
	testing.expect(t, !motion_exits_active(&still), "without a clock it snaps")
}

@(test)
test_presence_keeps_paint_order_and_moves_with_its_parent :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_ = presence_test_build(&rt, {sidebar=true, popup=true})
	nodes := presence_test_build(&rt, {})
	testing.expect_value(t, len(rt.motion_presence.exits), 2)
	side, main, popup := -1, -1, -1
	for command, index in rt.display {
		if command.owner == nodes.main { main = index; continue }
		resource := motion_exit_resource(&rt, command.owner)
		if resource == nil { continue }
		if resource.exit.parent == 0 { popup = index } else if side < 0 { side = index }
	}
	testing.expectf(t, side >= 0 && side < main && main < popup, "order is sidebar %d, main %d, popup %d", side, main, popup)

	x := rt.display[side].bounds.x+rt.display[side].translation[0]
	_ = presence_test_build(&rt, {main_x=15})
	for command in rt.display {
		resource := motion_exit_resource(&rt, command.owner)
		if resource == nil || resource.exit.parent == 0 { continue }
		testing.expect_value(t, command.bounds.x+command.translation[0], x+15)
		break
	}
}

@(test)
test_presence_tells_filtering_from_scrolling :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	all := []u64{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20}
	nodes := presence_test_build(&rt, {rows=all})
	testing.expect(t, len(rt.motion_owners) == 0, "a new list is just there")
	_ = scroll_region_set_offset(&rt, nodes.list.scroll.id, 100)
	nodes = presence_test_build(&rt, {rows=all})
	testing.expect(t, len(rt.motion_owners) == 0 && !motion_exits_active(&rt), "scrolling animates no row")
	_ = scroll_region_set_offset(&rt, nodes.list.scroll.id, 0)
	_ = presence_test_build(&rt, {rows=all})
	_ = presence_test_build(&rt, {rows=all})

	// Rows leave, move up, and come in from below, all at once.
	_ = presence_test_build(&rt, {rows={1, 3, 5, 7, 9, 11, 13, 15, 17, 19}})
	exits, enters, moves := len(rt.motion_presence.exits), 0, 0
	for _, owner in rt.motion_owners { if owner.presence { enters += 1 } else if owner.continuity { moves += 1 } }
	testing.expectf(t, exits >= 2 && enters >= 2 && moves >= 2, "%d left, %d entered, %d moved", exits, enters, moves)
	presence_test_settle(t, &rt)
	testing.expect(t, len(rt.motion_owners) == 0 && len(rt.motion_presence.resources) == 0, "and all of it is let go")

	_ = presence_test_build(&rt, {rows={100, 101, 102}})
	testing.expect(t, !motion_exits_active(&rt) && len(rt.motion_owners) == 0, "another list takes its place whole")
}

// Hovering repaints single nodes in place while exits are in the display list.
@(test)
test_presence_exits_agree_with_a_full_composition :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_ = presence_test_build(&rt, {sidebar=true, popup=true, rows={1, 2, 3, 4, 5, 6}})
	nodes := presence_test_build(&rt, {sidebar=true, rows={2, 1, 4, 6}})
	at := rt.motion_time
	for step in 0..<12 {
		at += 16_000_000
		_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=10, y=f32(5+step*20%60)})
		_ = presence_test_step(&rt, at)
		if rt.invalidated { nodes = presence_test_build(&rt, {sidebar=true, rows={2, 1, 4, 6}}) }
		shown := make([]Paint_Command, len(rt.display), context.temp_allocator)
		copy(shown, rt.display[:])
		rebuild_display(&rt)
		if !testing.expect_value(t, len(shown), len(rt.display)) { return }
		for command, index in shown {
			other := rt.display[index]
			testing.expectf(t, command.owner == other.owner && command.opacity == other.opacity && command.clip == other.clip &&
				command.translation == other.translation, "command %d differs at step %d", index, step)
		}
	}
	_ = nodes
}

// The test runner reports whatever an exit would leak.
@(test)
test_presence_churn_accumulates_nothing :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	at := Motion_Time(0)
	peak := 0
	for step in 0..<400 {
		_ = presence_test_build(&rt, {sidebar=step%2 == 0, popup=step%3 == 0, offset={-20, 0},
			rows={u64(step%5), u64(step%7+10), u64(step%11+30), 99}})
		at += Motion_Time(1_000_000*(1+step*37%40))
		_ = presence_test_step(&rt, at)
		stats := motion_exit_stats(&rt)
		peak = max(peak, stats.active)
		if !testing.expect(t, stats.active <= MOTION_EXIT_MAX_COUNT && stats.bytes <= MOTION_EXIT_MAX_BYTES &&
			stats.commands <= MOTION_EXIT_MAX_COMMANDS, "limits hold") { return }
	}
	testing.expect(t, peak > 1, "exits overlapped")
	presence_test_settle(t, &rt)
	stats := motion_exit_stats(&rt)
	testing.expect(t, stats.active == 0 && stats.resources == 0 && len(rt.motion_owners) == 0, "nothing accumulated")
	testing.expect_value(t, stats.started, stats.finished+stats.resumed)
	for owner in rt.semantic_surfaces { testing.expect(t, u64(owner) < MOTION_EXIT_OWNER_BASE, "a style outlived its exit") }

	// Closing with an exit under way frees it too.
	_ = presence_test_build(&rt, {sidebar=true})
	presence_test_settle(t, &rt)
	_ = presence_test_build(&rt, {})
	testing.expect(t, motion_exits_active(&rt), "one is under way at shutdown")
}

@(test)
test_presence_and_continuity_stop_at_a_cut :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_ = presence_test_build(&rt, {sidebar=true, rows={1, 2, 3}})
	_ = presence_test_build(&rt, {popup=true, rows={2, 1, 4}, cut=true})
	testing.expect(t, !motion_exits_active(&rt) && len(rt.motion_owners) == 0, "nothing leaves, enters or slides")
	_ = presence_test_build(&rt, {rows={1, 2, 4}})
	testing.expect(t, motion_exits_active(&rt) && len(rt.motion_owners) == 2, "the next change does")
	_ = presence_test_build(&rt, {rows={1, 2, 4}, cut=true})
	testing.expect(t, !motion_exits_active(&rt), "a cut ends what was leaving")

	// Another list while the panes around it move.
	_ = presence_test_build(&rt, {sidebar=true, rows={1, 2, 4}})
	_ = presence_test_build(&rt, {sidebar=true, rows={1, 2, 4}}) // the list learns its height
	presence_test_settle(t, &rt)
	_ = presence_test_build(&rt, {rows={2, 5, 1}, cut_rows=true})
	testing.expectf(t, len(rt.motion_presence.exits) == 1 && len(rt.motion_owners) == 0 && len(rt.motion_cuts) == 0,
		"%v: only the rows are cut, and only once: %d exits, %d moving, %d cuts", motion_exit_stats(&rt), len(rt.motion_presence.exits), len(rt.motion_owners), len(rt.motion_cuts))
}

// Two windows share a Runtime. What leaves one never shows up in the other.
@(test)
test_presence_stays_in_its_window :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	first := presence_test_build(&rt, {sidebar=true, popup=true})
	output, status := presentation_output_register(&rt)
	testing.expect_value(t, status, Presentation_Output_Status.Ok)
	testing.expect_value(t, presentation_output_bind_root(&rt, output, first.popup), Presentation_Output_Status.Ok)
	_ = presence_test_build(&rt, {})
	testing.expect_value(t, len(rt.motion_presence.exits), 1)
	testing.expect(t, rt.motion_presence.exits[0].node == first.sidebar, "a window's own root just closes")
}

@(test)
test_presence_goes_over_no_limit :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	build :: proc(rt: ^Runtime, count: int) {
		invalidate_root(rt, "presence limit")
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(&ui, .Root, key="limit-root", style=layout_style(.Column, width=300, height=200))
		for index in 0..<count {
			row := surface_begin(&ui, surface_core_color_role(.Accent), key=key_u64(u64(index)),
				style=layout_style(.Row, width=100, height=1), fill=Color{0.2, 0.3, 0.2, 1})
			_ = motion_presence_declare(rt, row)
			surface_end(&ui)
		}
		container_end(&ui)
		end_frame(&ui)
	}
	build(&rt, MOTION_EXIT_MAX_COUNT+10)
	build(&rt, 0)
	stats := motion_exit_stats(&rt)
	testing.expect_value(t, stats.active, MOTION_EXIT_MAX_COUNT)
	testing.expect_value(t, stats.dropped, 10)
}

@(test)
test_continuity_slides_a_resized_child_where_the_scope_allows_it :: proc(t: ^testing.T) {
	build :: proc(rt: ^Runtime, side, main: f32, resized: Motion_Continuity_Resized) -> (id: Node_ID) {
		invalidate_root(rt, "resized continuity")
		ui, ready := begin_frame(rt)
		if !ready { return }
		root := container_begin_simple(&ui, .Root, key="resized-root", style=layout_style(.Row, width=300, height=200))
		_ = motion_continuity_declare(rt, root, resized)
		spacer(&ui, "resized-side", side)
		id = surface_begin(&ui, surface_core_color_role(.Accent), key=key_string("resized-main"),
			style=layout_style(.Row, width=main, height=50), fill=Color{0.2, 0.3, 0.2, 1})
		surface_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		return
	}
	for resized in Motion_Continuity_Resized {
		rt := continuity_test_runtime()
		defer destroy_runtime(&rt)
		_ = build(&rt, 100, 200, resized)
		main := build(&rt, 20, 280, resized)
		testing.expect_value(t, rt.nodes[main].bounds, Rect{20, 0, 280, 50})
		testing.expect_value(t, continuity_test_offset(&rt, main), [2]f32{80, 0} if resized == .Slide else [2]f32{})
	}
}

// A window that closes takes what was leaving it along. The other window keeps
// what it is showing, and neither asks for another frame once that has ended.
@(test)
test_presence_ends_with_its_window :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	build :: proc(rt: ^Runtime, window, tip, sidebar: bool) -> (root: Node_ID) {
		invalidate_root(rt, "two windows")
		ui, ready := begin_frame(rt)
		if !ready { return }
		leaf :: proc(ui: ^UI, rt: ^Runtime, key: string) {
			id := surface_begin(ui, surface_core_color_role(.Accent), key=key_string(key),
				style=layout_style(.Row, width=40, height=40), fill=Color{0.2, 0.3, 0.2, 1})
			_ = motion_presence_declare(rt, id)
			surface_end(ui)
		}
		container_begin_simple(&ui, .Root, key="first", style=layout_style(.Row, width=100, height=100))
		if sidebar { leaf(&ui, rt, "sidebar") }
		container_end(&ui)
		if window {
			root = container_begin_simple(&ui, .Root, key="second", style=layout_style(.Row, width=100, height=100))
			if tip { leaf(&ui, rt, "tip") }
			container_end(&ui)
		}
		end_frame(&ui)
		return
	}
	for round in 0..<50 {
		root := build(&rt, true, true, true)
		output, status := presentation_output_register(&rt)
		if !testing.expect_value(t, status, Presentation_Output_Status.Ok) { return }
		testing.expect_value(t, presentation_output_bind_root(&rt, output, root), Presentation_Output_Status.Ok)
		presence_test_settle(t, &rt)
		_ = build(&rt, true, false, false)
		if !testing.expect_value(t, motion_exit_stats(&rt).active, 2) { return }
		if round%2 == 0 {
			testing.expect_value(t, presentation_output_unregister(&rt, output), Presentation_Output_Status.Ok)
			_ = build(&rt, false, false, false)
		} else {
			_ = build(&rt, false, false, false)
			_ = presentation_output_unregister(&rt, output)
		}
		if !testing.expect_value(t, motion_exit_stats(&rt).active, 1) { return }
		for command in rt.display {
			resource := motion_exit_resource(&rt, command.owner)
			testing.expect(t, resource == nil || command.bounds.y < 100, "nothing of the closed window is drawn")
		}
		presence_test_settle(t, &rt)
		stats := motion_exit_stats(&rt)
		if !testing.expect(t, stats.active == 0 && stats.resources == 0 && stats.bytes == 0, "nothing is kept") { return }
		testing.expect(t, motion_tick(&rt, rt.motion_time+16_000_000).active_owners == 0 && !rt.presentation_pending, "nothing asks for a frame")
	}
}

// A shadow is part of the surface: it is described with it, changes and goes with
// the description, and leaves with a visible exit.
@(test)
test_surface_shadow_follows_its_description_and_its_exit :: proc(t: ^testing.T) {
	rt := presence_test_runtime(t)
	defer destroy_runtime(&rt)
	shadows :: proc(rt: ^Runtime) -> (count: int, last: Paint_Command) {
		for command in rt.display_target {
			if command.issue248_effect_layer_index > 0 { count += 1; last = command }
		}
		return
	}
	fixture := Presence_Fixture{sidebar=true, offset={-100, 0}, shadow={offset={3, 0}, softness=8, color={0, 0, 0, 0.5}}}
	nodes := presence_test_build(&rt, fixture)
	presence_test_settle(t, &rt)
	count, command := shadows(&rt)
	testing.expect_value(t, count, 1)
	testing.expect_value(t, command.bounds, Rect{3-24, -24, 100+48, 200+48})

	fixture.shadow.offset = {0, 5}
	_ = presence_test_build(&rt, fixture)
	_, command = shadows(&rt)
	testing.expect_value(t, command.bounds.y, f32(5-24))
	fixture.shadow = {}
	_ = presence_test_build(&rt, fixture)
	count, _ = shadows(&rt)
	testing.expect_value(t, count, 0)

	fixture.shadow = {softness=8, color={0, 0, 0, 0.5}}
	_ = presence_test_build(&rt, fixture)
	presence_test_settle(t, &rt)
	fixture.sidebar = false
	_ = presence_test_build(&rt, fixture)
	count, command = shadows(&rt)
	testing.expect_value(t, count, 1)
	testing.expect(t, command.owner != nodes.sidebar)
	_, _, resolved := issue248_surface_effect_layer_resolve(&rt, command.owner, command.issue248_effect_layer_index)
	testing.expect(t, resolved, "the shadow of an exit has lost its geometry")
	presence_test_settle(t, &rt)
	count, _ = shadows(&rt)
	testing.expect_value(t, count, 0)
	testing.expect_value(t, len(rt.issue248_surface_effects.entries), 0)
}
