#+build !js
package alicorn

import "core:testing"

// A host that takes files, and how it ends each drag.
File_Drag_Test_Host :: struct {
	outcome: File_Drag_Outcome,
	starts, count: int,
	first, last: [64]u8,
	first_length, last_length: int,
	held: bool, // something was still pressed when the platform took over
	rt: ^Runtime,
}

File_Drag_Test :: struct {
	rt: Runtime,
	services: Application_Host_Services,
	host: File_Drag_Test_Host,
	pressed, ended: int,
	last: File_Drag_Outcome,
	without_row, without_file, disabled, two, reorder: bool,
	row, panel, action, heading: Node_ID,
	downs, cancels: int,
}

file_drag_test_start :: proc(data: rawptr, paths: []string) -> File_Drag_Outcome {
	host := cast(^File_Drag_Test_Host)data
	host.starts += 1
	host.count = len(paths)
	host.first_length = copy(host.first[:], paths[0])
	host.last_length = copy(host.last[:], paths[len(paths)-1])
	if pointer_capture_owner(host.rt) != 0 { host.held = true }
	for _, node in host.rt.nodes { if node.pressed { host.held = true } }
	return host.outcome
}

file_drag_test_init :: proc(f: ^File_Drag_Test, outcome := File_Drag_Outcome.Copied) {
	f.rt = new_runtime(Rect{0, 0, 300, 200})
	f.host = {outcome=outcome, rt=&f.rt}
	f.services.file_drag = {data=&f.host, start=file_drag_test_start}
	application_services_bind(&f.rt, &f.services)
	file_drag_test_frame(f)
}

file_drag_test_frame :: proc(f: ^File_Drag_Test) {
	invalidate_root(&f.rt, "file drag fixture")
	ui, build := begin_frame(&f.rt)
	if !build { return }
	root := container_begin_ex(&ui, .Root, REUSE_ROOT_SITE, key="root", explicit_key=true,
		style=layout_style(.Column, width=300, height=200))
	if !f.without_row {
		clicked: bool
		f.row, clicked = button_ex(&ui, "kick.wav", key="row", explicit_key=true, style=layout_style(width=200, height=30))
		ui.runtime.pending[len(ui.runtime.pending)-1].description.disabled = f.disabled
		if f.reorder { _ = drag_source(&ui, Drag_Type(1), Semantic_ID{1, 1}) }
		if clicked { f.pressed += 1 }
		paths := []string{"C:/a/kick.wav", "C:/a/snare.wav"}
		outcome := drag_file(&ui, {} if f.without_file else paths if f.two else paths[:1])
		if outcome != .None { f.ended += 1; f.last = outcome }
	}
	f.panel = container_begin_ex(&ui, .Container, REUSE_TEXT_SITE, key="deck", explicit_key=true,
		style=layout_style(.Column, width=200, height=80))
	outcome := drag_file(&ui, {"C:/a/deck.wav"})
	if outcome != .None { f.ended += 1; f.last = outcome }
	f.heading = emit(&ui, .Text, REUSE_TEXT_SITE, text="deck.wav", style=layout_style(width=200, height=30))
	clicked: bool
	f.action, clicked = button_ex(&ui, "Play", key="play", explicit_key=true, style=layout_style(width=60, height=30))
	if clicked { f.pressed += 1 }
	container_end(&ui)
	container_end(&ui)
	_ = root
	end_frame(&ui)
}

file_drag_test_pointer :: proc(f: ^File_Drag_Test, kind: Pointer_Kind, x, y: f32) {
	_ = application_route_pointer(&f.rt, f, proc(state: rawptr, _: ^Runtime, event: Pointer_Event, _: Node_ID) {
		f := cast(^File_Drag_Test)state
		#partial switch event.kind { case .Down: f.downs += 1; case .Cancel: f.cancels += 1 }
	}, nil, {kind=kind, x=x, y=y, button=0 if kind == .Move else POINTER_BUTTON_PRIMARY})
}

file_drag_test_nothing_held :: proc(t: ^testing.T, f: ^File_Drag_Test, loc := #caller_location) {
	testing.expect_value(t, pointer_capture_owner(&f.rt), Node_ID(0), loc=loc)
	testing.expect_value(t, f.rt.file_drag.pressed, Node_ID(0), loc=loc)
	testing.expect_value(t, f.rt.activation_node, Node_ID(0), loc=loc)
	for _, node in f.rt.nodes { testing.expect(t, !node.pressed, "no node stays pressed", loc=loc) }
}

@(test)
test_file_drag_is_told_from_a_press_by_distance :: proc(t: ^testing.T) {
	f: File_Drag_Test
	file_drag_test_init(&f)
	defer destroy_runtime(&f.rt)
	file_drag_test_pointer(&f, .Down, 20, 10)
	file_drag_test_frame(&f)
	file_drag_test_pointer(&f, .Move, 23, 12)
	file_drag_test_pointer(&f, .Up, 23, 12)
	file_drag_test_frame(&f)
	testing.expect(t, f.pressed == 1 && f.host.starts == 0 && f.ended == 0, "a press that moves a little is a press")
	file_drag_test_nothing_held(t, &f)

	file_drag_test_pointer(&f, .Down, 20, 10)
	file_drag_test_frame(&f)
	file_drag_test_pointer(&f, .Move, 24, 14)
	testing.expect(t, f.host.starts == 1 && !f.host.held, "the host has the files, and nothing is held meanwhile")
	testing.expect_value(t, string(f.host.first[:f.host.first_length]), "C:/a/kick.wav")
	file_drag_test_nothing_held(t, &f)
	testing.expect(t, f.downs == 2 && f.cancels == 1, "the window's own handler hears that the press is over")
	// The platform took the release; a host may still report one afterwards.
	file_drag_test_pointer(&f, .Move, 60, 14)
	file_drag_test_pointer(&f, .Up, 60, 14)
	file_drag_test_frame(&f)
	testing.expect(t, f.pressed == 1 && f.host.starts == 1 && f.ended == 1 && f.last == .Copied, "a drag is not a press")
	file_drag_test_frame(&f)
	testing.expect(t, f.ended == 1, "how it ended is said once")
}

@(test)
test_file_drag_outcomes_reach_the_source_and_hold_nothing :: proc(t: ^testing.T) {
	f: File_Drag_Test
	file_drag_test_init(&f)
	defer destroy_runtime(&f.rt)
	f.two = true
	file_drag_test_frame(&f)
	for outcome in ([]File_Drag_Outcome{.Copied, .Refused, .Cancelled, .Failed}) {
		f.host.outcome = outcome
		f.last = .None
		file_drag_test_pointer(&f, .Down, 20, 10)
		file_drag_test_pointer(&f, .Move, 40, 10)
		file_drag_test_nothing_held(t, &f)
		file_drag_test_frame(&f)
		testing.expect_value(t, f.last, outcome)
	}
	testing.expect(t, f.host.count == 2 && string(f.host.last[:f.host.last_length]) == "C:/a/snare.wav", "several files go together")
	// A host without the service says so, and the press is over all the same.
	f.services.file_drag = {}
	f.last = .None
	file_drag_test_pointer(&f, .Down, 20, 10)
	file_drag_test_pointer(&f, .Move, 40, 10)
	file_drag_test_nothing_held(t, &f)
	file_drag_test_frame(&f)
	testing.expect_value(t, f.last, File_Drag_Outcome.Unavailable)
	testing.expect_value(t, f.pressed, 0)
}

@(test)
test_file_drag_press_ends_with_escape_and_with_its_source :: proc(t: ^testing.T) {
	f: File_Drag_Test
	file_drag_test_init(&f)
	defer destroy_runtime(&f.rt)
	file_drag_test_pointer(&f, .Down, 20, 10)
	testing.expect(t, application_cancel_pointer(&f.rt, nil, nil, nil), "Escape")
	file_drag_test_pointer(&f, .Move, 60, 10)
	file_drag_test_pointer(&f, .Up, 60, 10)
	file_drag_test_nothing_held(t, &f)
	// On a heading nothing is captured, but the press is there to be given up.
	file_drag_test_pointer(&f, .Down, 150, 45)
	testing.expect(t, f.rt.file_drag.pressed == f.panel && application_cancel_pointer(&f.rt, nil, nil, nil))
	file_drag_test_pointer(&f, .Move, 190, 45)

	Change :: enum { Gone, Disabled, No_File }
	for change in Change {
		file_drag_test_pointer(&f, .Down, 20, 10)
		f.without_row, f.disabled, f.without_file = change == .Gone, change == .Disabled, change == .No_File
		file_drag_test_frame(&f)
		file_drag_test_pointer(&f, .Move, 60, 12)
		if change != .No_File { file_drag_test_nothing_held(t, &f) }
		_ = cancel_pointer_capture(&f.rt)
		f.without_row, f.disabled, f.without_file = false, false, false
		file_drag_test_frame(&f)
		file_drag_test_pointer(&f, .Move, 100, 12)
		file_drag_test_nothing_held(t, &f)
	}
	testing.expect(t, f.host.starts == 0 && f.ended == 0 && f.pressed == 0, "none of these was a drag or a press")

	// Gone by the time it ended: nobody is told, then or when it is back.
	file_drag_test_pointer(&f, .Down, 20, 10)
	file_drag_test_pointer(&f, .Move, 60, 10)
	f.without_row = true
	file_drag_test_frame(&f)
	f.without_row = false
	file_drag_test_frame(&f)
	testing.expect(t, f.host.starts == 1 && f.ended == 0)
}

@(test)
test_file_drag_from_a_panel_leaves_its_controls_alone :: proc(t: ^testing.T) {
	f: File_Drag_Test
	file_drag_test_init(&f)
	defer destroy_runtime(&f.rt)
	file_drag_test_pointer(&f, .Down, 20, 45) // the heading, which is no control
	file_drag_test_pointer(&f, .Move, 40, 45)
	testing.expect_value(t, string(f.host.first[:f.host.first_length]), "C:/a/deck.wav")
	file_drag_test_frame(&f)
	testing.expect(t, f.host.starts == 1 && f.ended == 1)
	file_drag_test_pointer(&f, .Down, 20, 75) // the button in it
	file_drag_test_pointer(&f, .Move, 40, 75)
	file_drag_test_pointer(&f, .Up, 40, 75)
	file_drag_test_frame(&f)
	testing.expect(t, f.host.starts == 1 && f.pressed == 1, "a button in the panel is still a button")
	// A row that is reordered inside the window is not also dragged out of it.
	f.reorder = true
	file_drag_test_frame(&f)
	file_drag_test_pointer(&f, .Down, 20, 10)
	file_drag_test_pointer(&f, .Move, 60, 10)
	testing.expect(t, f.host.starts == 1 && drag_is_active(&f.rt))
	_ = cancel_pointer_capture(&f.rt)
}
