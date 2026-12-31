#+build !js
package alicorn

import "core:testing"

@(private="file")
Target_Fixture :: struct {
	rt: Runtime,
	options: Canvas_Targets_Options,
	places: [dynamic][2]f32,
	ids: [dynamic]Canvas_Target_ID,
	radius: f32,
	line: bool, // from 50,50 to 150,50, number 98
	area: bool, // one large area under the rest, number 99
	events: [dynamic]Canvas_Event,
	state: Canvas_Targets_State,
	node: Node_ID,
	builds: int,
	gone: bool,
	file_of: Canvas_Target_ID, // the target a file is offered for
	file_outcome: File_Drag_Outcome,
}

@(private="file")
target_open :: proc(f: ^Target_Fixture, places: [][2]f32) {
	f.rt = new_runtime(Rect{0, 0, 400, 200})
	_ = motion_clock_set_time(&f.rt, 0)
	f.places.allocator, f.ids.allocator, f.events.allocator = context.allocator, context.allocator, context.allocator
	for place, i in places { append(&f.places, place); append(&f.ids, Canvas_Target_ID(i+1)) }
	target_describe(f)
}

@(private="file")
target_close :: proc(f: ^Target_Fixture) {
	destroy_runtime(&f.rt)
	delete(f.places)
	delete(f.ids)
	delete(f.events)
}

@(private="file")
target_describe :: proc(f: ^Target_Fixture, force := true) {
	NAMES := [?]string{"one", "two", "three", "four"}
	if force { invalidate_root(&f.rt, "target test") }
	ui, build := begin_frame(&f.rt)
	if !build { return }
	f.builds += 1
	container_begin_simple(&ui, .Root, label="root", key=key_string("root"), style=layout_style(.Column, width=400, height=200))
	if f.gone { container_end(&ui); end_frame(&ui); return }
	f.node = gpu_surface_drawing(&ui, "map", layout_style(width=200, height=100))
	if f.file_of != 0 {
		if outcome := drag_file(&ui, {"C:/a/marker.wav"}, f.file_of); outcome != .None { f.file_outcome = outcome }
	}
	if gpu_surface_drawing_begin(&ui, f.node) {
		f.state = canvas_targets_declare(&ui, f.node, f.options)
		for { event := canvas_event_next(&f.rt, f.node) or_break; append(&f.events, event) }
		gpu_surface_drawing_transform_push(&ui, {0, 0}, {1.0/200, 1.0/100})
		if f.area { _ = canvas_target_declare(&ui, 99, .Area, {0, 0}, {200, 100}, 0, "ground", -1) }
		if f.line { _ = canvas_target_declare(&ui, 98, .Line, {50, 50}, {150, 50}, 5, "", -2, pointer_only=true) }
		for place, i in f.places {
			_ = canvas_target_declare(&ui, f.ids[i], .Disc, {place.x, place.y}, {place.x, place.y}, f.radius, NAMES[(int(f.ids[i])-1)%4], 0)
		}
		gpu_surface_drawing_transform_pop(&ui)
		gpu_surface_drawing_end(&ui)
	}
	container_end(&ui)
	end_frame(&ui)
}

@(private="file")
target_pointer :: proc(f: ^Target_Fixture, kind: Pointer_Kind, x, y: f32, button := POINTER_BUTTON_PRIMARY) {
	_ = application_route_pointer(&f.rt, nil, nil, nil, {kind=kind, x=x, y=y, button=button if kind != .Move else 0, click_count=1})
}

@(private="file")
target_key :: proc(f: ^Target_Fixture, key: Application_Key) -> (event: Canvas_Event) {
	clear(&f.events)
	_ = interaction_scope_dispatch_key(&f.rt, key, {})
	target_describe(f)
	if len(f.events) == 1 { event = f.events[0] }
	return
}

@(test)
test_canvas_target_nearest_is_meant :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", reach=20}
	target_open(&f, {{50, 50}, {70, 50}, {70, 50}, {150, 20}})
	defer target_close(&f)
	at :: proc(f: ^Target_Fixture, x, y: f32) -> Canvas_Target_ID { return canvas_target_at(&f.rt, f.node, {x, y}) }
	testing.expect_value(t, at(&f, 52, 50), Canvas_Target_ID(1))
	testing.expect_value(t, at(&f, 61, 50), Canvas_Target_ID(3)) // of two in one place, the one on top
	testing.expect_value(t, at(&f, 150, 39), Canvas_Target_ID(4))
	testing.expect_value(t, at(&f, 150, 41), Canvas_Target_ID(0))
	// An area under them has whatever they do not reach, and never what they do.
	f.area = true
	target_describe(&f)
	testing.expect_value(t, at(&f, 120, 80), Canvas_Target_ID(99))
	testing.expect_value(t, at(&f, 50, 50), Canvas_Target_ID(1))
	testing.expect_value(t, at(&f, 10, 90), Canvas_Target_ID(99))
}

@(test)
test_canvas_target_index_agrees_with_a_search_of_all :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", reach=9}
	target_open(&f, {})
	defer target_close(&f)
	seed := u32(7)
	next :: proc(seed: ^u32) -> f32 { seed^ = seed^*1664525+1013904223; return f32(seed^>>8)/f32(1<<24) }
	for i in 0..<2000 { append(&f.places, [2]f32{next(&seed)*240-20, next(&seed)*140-20}); append(&f.ids, Canvas_Target_ID(i+1)) }
	target_describe(&f)
	for _ in 0..<500 {
		at := [2]f32{next(&seed)*200, next(&seed)*100}
		best, distance := Canvas_Target_ID(0), f32(81)
		for place, i in f.places {
			d := place-at
			if square := d.x*d.x+d.y*d.y; square <= distance { best, distance = f.ids[i], square }
		}
		if !testing.expect_value(t, canvas_target_at(&f.rt, f.node, at), best) { return }
	}
}

@(test)
test_canvas_target_hover_describes_once_for_each_target :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", reach=10}
	target_open(&f, {{50, 50}, {100, 50}})
	defer target_close(&f)
	target_describe(&f, force=false)
	builds := f.builds
	for x in 42..=58 { target_pointer(&f, .Move, f32(x), 50); target_describe(&f, force=false) }
	testing.expect_value(t, f.builds, builds+1)
	testing.expect_value(t, f.state.hovered, Canvas_Target_ID(1))
	// Another order, and the same thing is still pointed at.
	f.ids[0], f.ids[1] = 2, 1
	f.places[0], f.places[1] = {100, 50}, {50, 50}
	target_describe(&f)
	target_describe(&f)
	testing.expect_value(t, f.state.hovered, Canvas_Target_ID(1))
	target_pointer(&f, .Move, 100, 50)
	target_describe(&f, force=false)
	testing.expect_value(t, f.state.hovered, Canvas_Target_ID(2))
	// Gone from under the pointer.
	clear(&f.places)
	target_describe(&f)
	target_describe(&f, force=false)
	testing.expect_value(t, f.state.hovered, Canvas_Target_ID(0))
	target_pointer(&f, .Move, 300, 150)
	node, _ := canvas_hovered(&f.rt)
	testing.expect_value(t, node, Node_ID(0))
}

@(test)
test_canvas_target_press_drag_release_and_escape :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", reach=10}
	target_open(&f, {{50, 50}, {100, 50}})
	defer target_close(&f)
	target_pointer(&f, .Down, 52, 51)
	target_describe(&f)
	testing.expect(t, len(f.events) == 1 && f.events[0].kind == .Press && f.events[0].target == 1 && f.events[0].at == {52, 51})
	target_pointer(&f, .Move, 54, 51)
	target_describe(&f)
	testing.expect_value(t, len(f.events), 1) // a hand is not still
	testing.expect_value(t, f.state.held, Canvas_Target_ID(1))
	target_pointer(&f, .Move, 98, 51)
	target_describe(&f)
	testing.expect(t, len(f.events) == 2 && f.events[1].kind == .Drag && f.events[1].target == 1 && f.events[1].from == {52, 51})
	target_pointer(&f, .Up, 98, 51)
	target_describe(&f)
	testing.expect(t, len(f.events) == 3 && f.events[2].kind == .Release && f.events[2].target == 1 && f.events[2].dragged)
	target_describe(&f)
	testing.expect_value(t, f.state.held, Canvas_Target_ID(0))

	clear(&f.events)
	target_pointer(&f, .Down, 150, 90)
	target_describe(&f)
	target_pointer(&f, .Move, 160, 90)
	target_describe(&f)
	testing.expect(t, len(f.events) == 2 && f.events[0].target == 0 && f.events[1].kind == .Drag)
	event := target_key(&f, .Escape)
	testing.expect_value(t, event.kind, Canvas_Event_Kind.Cancel)
	target_pointer(&f, .Up, 160, 90)
	target_describe(&f)
	testing.expect_value(t, len(f.events), 1)

	clear(&f.events)
	target_pointer(&f, .Down, 100, 50, POINTER_BUTTON_SECONDARY)
	target_describe(&f)
	testing.expect(t, len(f.events) == 1 && f.events[0].kind == .Context && f.events[0].target == 2)
}

@(test)
test_canvas_target_keys_go_to_neighbours :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", current=1}
	target_open(&f, {{50, 50}, {100, 55}, {60, 90}, {60, 90}})
	defer target_close(&f)
	testing.expect(t, focus(&f.rt, f.node), "it is a Tab stop")
	testing.expect_value(t, target_key(&f, .Right).target, Canvas_Target_ID(2))
	testing.expect_value(t, target_key(&f, .Down).target, Canvas_Target_ID(4))
	testing.expect_value(t, target_key(&f, .Up).kind, Canvas_Event_Kind.None)
	f.options.current = 3
	target_describe(&f)
	testing.expect_value(t, target_key(&f, .Page_Down).target, Canvas_Target_ID(4)) // the one in the same place
	event := target_key(&f, .Return)
	testing.expect(t, event.kind == .Activate && event.target == 3)
	testing.expect_value(t, target_key(&f, .Home).target, Canvas_Target_ID(1))
	// Two keys before one description go two steps.
	f.options.current = 1
	target_describe(&f)
	clear(&f.events)
	_ = interaction_scope_dispatch_key(&f.rt, .Page_Down, {})
	_ = interaction_scope_dispatch_key(&f.rt, .Page_Down, {})
	target_describe(&f)
	if len(f.events) < 2 { target_describe(&f, force=false) }
	testing.expect(t, len(f.events) == 2 && f.events[1].target == 3)
}

@(test)
test_canvas_target_accessibility_is_bounded :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", description="All sounds", current=500}
	target_open(&f, {})
	defer target_close(&f)
	for i in 0..<1000 { append(&f.places, [2]f32{f32(i%50)*4, f32(i/50)*5}); append(&f.ids, Canvas_Target_ID(i+1)) }
	target_describe(&f)
	count :: proc(f: ^Target_Fixture) -> (count: int) {
		for _, entity in f.rt.semantic_entities { if entity.node.is_virtual_item { count += 1 } }
		return
	}
	testing.expect_value(t, count(&f), 2*CANVAS_SEMANTIC_NEIGHBOURS+1)
	list, _ := semantic_node_lookup(&f.rt, semantic_visual_id(f.node))
	testing.expect(t, list.role == .List_Box && list.logical_count == 1000 && list.description == "All sounds")
	id := canvas_target_semantic_id(f.node, 500)
	item, found := semantic_node_lookup(&f.rt, id)
	testing.expect(t, found && item.position_in_set == 499 && item.size_of_set == 1000 && .Selected in item.states && list.current_id == id)
	testing.expect(t, item.has_bounds && abs(item.bounds.x+item.bounds.w/2-196) < 0.01 && abs(item.bounds.y+item.bounds.h/2-45) < 0.01)

	next := canvas_target_semantic_id(f.node, 501)
	testing.expect(t, semantic_action_request(&f.rt, next, .Focus))
	testing.expect_value(t, focused_node(&f.rt), f.node)
	target_describe(&f)
	testing.expect(t, len(f.events) == 1 && f.events[0].kind == .Current && f.events[0].target == 501)
	testing.expect(t, semantic_action_request(&f.rt, next, .Press))
	target_describe(&f)
	testing.expect(t, len(f.events) == 2 && f.events[1].kind == .Activate)
	f.options.current = 900
	target_describe(&f)
	testing.expect_value(t, count(&f), 2*CANVAS_SEMANTIC_NEIGHBOURS+1)
}

@(test)
test_canvas_target_tooltip_is_the_name_of_the_target :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", tooltips=true}
	target_open(&f, {{50, 50}, {100, 50}})
	defer target_close(&f)
	target_pointer(&f, .Move, 50, 50)
	testing.expect_value(t, f.rt.tooltip.target, f.node)
	text, anchor, target := canvas_tooltip(&f.rt, f.node)
	testing.expect(t, text == "one" && target == 1 && anchor.x == 50 && anchor.y == 50)
	target_pointer(&f, .Move, 100, 50)
	testing.expect_value(t, f.rt.tooltip.part, Canvas_Target_ID(2))
	target_pointer(&f, .Move, 150, 50)
	testing.expect_value(t, f.rt.tooltip.target, Node_ID(0))
}

@(test)
test_canvas_target_disabled_and_removed :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map"}
	target_open(&f, {{50, 50}})
	defer target_close(&f)
	target_pointer(&f, .Move, 50, 50)
	f.options.disabled = true
	target_describe(&f)
	testing.expect_value(t, len(f.rt.canvas_targets), 0)
	node, _ := canvas_hovered(&f.rt)
	testing.expect_value(t, node, Node_ID(0))
	testing.expect_value(t, hit_test(&f.rt, 50, 50), Node_ID(0))
	testing.expect(t, !focus(&f.rt, f.node))
}

@(test)
test_canvas_target_line_and_overlapping_discs :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", reach=11}
	f.radius, f.line = 13, true
	target_open(&f, {{50, 50}, {60, 50}, {150, 50}})
	defer target_close(&f)
	at :: proc(f: ^Target_Fixture, x, y: f32) -> Canvas_Target_ID { return canvas_target_at(&f.rt, f.node, {x, y}) }
	testing.expect_value(t, at(&f, 54, 50), Canvas_Target_ID(1)) // in both, nearer to the first
	testing.expect_value(t, at(&f, 57, 50), Canvas_Target_ID(2))
	testing.expect_value(t, at(&f, 78, 52), Canvas_Target_ID(98)) // the line is right here, the sound only near
	testing.expect_value(t, at(&f, 100, 58), Canvas_Target_ID(98))
	testing.expect_value(t, at(&f, 100, 70), Canvas_Target_ID(0))
	// The line is no stop for the keyboard, and is not counted.
	list, _ := semantic_node_lookup(&f.rt, semantic_visual_id(f.node))
	testing.expect_value(t, list.logical_count, 3)
	_ = focus(&f.rt, f.node)
	testing.expect_value(t, target_key(&f, .Home).target, Canvas_Target_ID(1))
	f.options.current = 2
	target_describe(&f)
	testing.expect_value(t, target_key(&f, .Right).target, Canvas_Target_ID(3))
}

@(test)
test_canvas_target_items_leave_with_the_canvas :: proc(t: ^testing.T) {
	count :: proc(f: ^Target_Fixture) -> (count: int) {
		for _, entity in f.rt.semantic_entities { if entity.node.is_virtual_item { count += 1 } }
		return
	}
	for focused in ([]bool{false, true}) {
		for disabled in ([]bool{false, true}) {
			f: Target_Fixture
			f.options = {label="Map", current=2}
			target_open(&f, {{50, 50}, {100, 50}})
			defer target_close(&f)
			testing.expect_value(t, count(&f), 2)
			if focused { testing.expect(t, semantic_action_request(&f.rt, canvas_target_semantic_id(f.node, 2), .Focus)) }
			target_describe(&f)
			if disabled { f.options.disabled = true } else { f.gone = true }
			target_describe(&f)
			testing.expectf(t, count(&f) == 0, "%v items left, focused %v disabled %v", count(&f), focused, disabled)
		}
	}
}

@(test)
test_canvas_target_offers_a_file_and_the_ground_still_drags :: proc(t: ^testing.T) {
	f: Target_Fixture
	f.options = {label="Map", reach=10}
	target_open(&f, {{50, 50}, {100, 50}})
	defer target_close(&f)
	host := File_Drag_Test_Host{outcome=.Copied, rt=&f.rt}
	services: Application_Host_Services
	services.file_drag = {data=&host, start=file_drag_test_start}
	application_services_bind(&f.rt, &services)
	f.file_of = 1
	drag :: proc(f: ^Target_Fixture, x: f32) {
		clear(&f.events)
		target_pointer(f, .Down, x, 50)
		target_describe(f)
		target_pointer(f, .Move, x+4, 50)
		target_pointer(f, .Up, x+4, 50)
		target_describe(f)
	}
	drag(&f, 50)
	testing.expect_value(t, host.starts, 1)
	testing.expect(t, len(f.events) == 2 && f.events[0].kind == .Press && f.events[1].kind == .Cancel,
		"the canvas hears a press that came to nothing, and no drag of its own")
	testing.expect(t, f.file_outcome == .Copied && !host.held)
	// Another part, and the ground, are dragged as before.
	for x in ([]f32{100, 150}) {
		drag(&f, x)
		testing.expect(t, host.starts == 1 && len(f.events) == 3 && f.events[1].kind == .Drag && f.events[2].kind == .Release)
	}
	// What is offered belongs to another part than the one pressed.
	clear(&f.events)
	target_pointer(&f, .Down, 50, 50)
	f.file_of = 2
	target_describe(&f)
	target_pointer(&f, .Move, 60, 50)
	target_describe(&f)
	testing.expect(t, host.starts == 1 && len(f.events) == 2 && f.events[1].kind == .Drag, "the wrong file is never dragged")
}
