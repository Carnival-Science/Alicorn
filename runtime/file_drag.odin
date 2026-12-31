package alicorn

import "core:strings"

// File_Drag_Outcome is how a drag of files into another application ended.
// .Refused and .Cancelled are kept apart only where the platform does; treat
// both as "nothing was taken".
File_Drag_Outcome :: enum u8 {
	None,        // no drag ended since this was last asked
	Copied,      // another application took the files
	Refused,     // they were let go where nothing takes them
	Cancelled,   // Escape, or the platform ended it
	Unavailable, // this host cannot drag files out
	Failed,      // the platform would not begin the drag, or a file is not there
}

// File_Drag_Start_Proc runs one native drag that offers existing filesystem
// paths, and returns how it ended. The host copies or encodes the paths before
// it returns. It is synchronous with the initiating pointer gesture, as native
// drag source APIs require, and may run the platform's own message loop: it must
// not describe, or deliver input to, the Runtime meanwhile.
File_Drag_Start_Proc :: proc(data: rawptr, paths: []string) -> File_Drag_Outcome

// File_Drag_Service is a UI-thread-only bridge for exporting filesystem items
// to another native application. It is shared by the reference SDL_GPU host and
// the hosted SDL3/WebGPU host so an application uses one service vocabulary on
// either renderer. Importing dropped files remains a separate, cross-platform
// host input path; native drag-out is currently provided by the Windows OLE
// implementation in alicorn:host/sdl3/file_drag. A host without it leaves start nil.
File_Drag_Service :: struct {
	data:  rawptr,
	start: File_Drag_Start_Proc,
}

// application_file_drag_run starts a native drag of one or more files and says
// how it ended.
application_file_drag_run :: proc(service: File_Drag_Service, paths: []string) -> File_Drag_Outcome {
	if !file_drag_paths_valid(paths) { return .Failed }
	if service.start == nil { return .Unavailable }
	return service.start(service.data, paths)
}

// application_file_drag_start is application_file_drag_run for one file, and
// says only whether a drag took place.
application_file_drag_start :: proc(service: File_Drag_Service, path: string) -> bool {
	outcome := application_file_drag_run(service, {path})
	return outcome == .Copied || outcome == .Refused || outcome == .Cancelled
}

@(private="file")
file_drag_paths_valid :: proc(paths: []string) -> bool {
	for path in paths { if len(path) == 0 || strings.contains_rune(path, 0) { return false } }
	return len(paths) > 0
}

// ---------------------------------------------------------------------------
// Described sources

// File_Drag_State is the press that may become a file drag, and the outcome that
// waits for its source to be described.
File_Drag_State :: struct {
	pressed: Node_ID,
	target:  Canvas_Target_ID,
	from:    [2]f32,
	ended:   Node_ID,
	outcome: File_Drag_Outcome,
}

// File_Drag_Source is what a node offers. Few nodes do, so it is not kept in Node.
@(private)
File_Drag_Source :: struct {
	paths:  string, // joined by zero bytes
	target: Canvas_Target_ID,
}

@(private)
file_drag_source_is :: proc(rt: ^Runtime, id: Node_ID, wanted: File_Drag_Source) -> bool {
	kept := rt.file_drag_sources[id]
	return kept.paths == wanted.paths && kept.target == wanted.target
}

@(private)
file_drag_source_set :: proc(rt: ^Runtime, id: Node_ID, wanted: File_Drag_Source) {
	if file_drag_source_is(rt, id, wanted) { return }
	kept := rt.file_drag_sources[id]
	replace_owned(&kept.paths, wanted.paths, rt.persistent_allocator)
	kept.target = wanted.target
	if len(kept.paths) > 0 { rt.file_drag_sources[id] = kept } else { delete_key(&rt.file_drag_sources, id) }
}

// drag_file makes the most recently described node one that files are dragged
// from, into another application, and returns how the last such drag from it
// ended, once. See ui.drag_file.
drag_file :: proc(ui: ^UI, paths: []string, target: Canvas_Target_ID = 0) -> File_Drag_Outcome {
	if ui == nil || ui.runtime == nil || len(ui.runtime.pending) == 0 { return .None }
	rt := ui.runtime
	last := len(rt.pending)-1
	if rt.pending[last].kind != .Description { return .None }
	description := &rt.pending[last].description
	if file_drag_paths_valid(paths) {
		// One string holds them all: a path cannot contain the zero between two.
		joined := paths[0] if len(paths) == 1 else strings.join(paths, "\x00", rt.scratch_allocator)
		description.file_drag_paths = described_text(rt, joined)
		description.file_drag_target = target
	}
	state := &rt.file_drag
	if state.outcome == .None || state.ended != description.id || input_waits(rt) { return .None }
	outcome := state.outcome
	state.ended, state.outcome = 0, .None
	interaction_consumption_note(rt, description.id, "the end of a file drag from")
	return outcome
}

// file_drag_press remembers a press on something that files are dragged from. The
// nearest one is meant. A control within it keeps its own press, and a node that
// is dragged inside the window (drag_source) is not also dragged out of it.
@(private)
file_drag_press :: proc(rt: ^Runtime, hit: Node_ID, at: [2]f32) {
	rt.file_drag.pressed = 0
	source := file_drag_source_at(rt, hit) if hit != 0 else file_drag_source_under(rt, at)
	if source == 0 { return }
	bounds := layout_node_finalized_geometry(rt, source).bounds
	rt.file_drag.pressed, rt.file_drag.from = source, at
	rt.file_drag.target = canvas_target_at(rt, source, at-{bounds.x, bounds.y})
}

@(private="file")
file_drag_source_at :: proc(rt: ^Runtime, hit: Node_ID) -> Node_ID {
	for current := hit; current != 0; {
		node, found := rt.nodes[current]
		if !found || node == nil || node.drag_source_type != Drag_Type(0) { return 0 }
		// What a canvas offers can depend on the part under the pointer, and is
		// described only after the pointer came to it.
		if current in rt.file_drag_sources || current in rt.canvas_targets { return current }
		if node.kind == .Split_Handle || drag_source_interaction_boundary(node) { return 0 }
		current = node.parent
	}
	return 0
}

// file_drag_source_under finds a source where no control is: a heading, a picture,
// or the ground of a panel. Positioned content over it hides it.
@(private="file")
file_drag_source_under :: proc(rt: ^Runtime, at: [2]f32) -> Node_ID {
	modal_root := modal_overlay_root(rt)
	if len(rt.file_drag_sources) == 0 { return 0 }
	over: Node_ID // the topmost positioned node here
	for i := len(rt.order)-1; i >= 0; i -= 1 {
		id := rt.order[i]
		node, found := rt.nodes[id]
		if !found || node == nil { continue }
		source := id in rt.file_drag_sources && !node.disabled
		positioned := over == 0 && positioned_placement_is_valid(node.placement)
		if !source && !positioned { continue }
		geometry := layout_node_finalized_geometry(rt, id)
		if !rect_contains(geometry.bounds, at.x, at.y) || !rect_contains(geometry.clip, at.x, at.y) ||
		   !node_is_presentation_active(rt, id) || !node_is_in_modal_overlay(rt, id, modal_root) ||
		   !rounded_clip_hit(rt, id, at.x, at.y) { continue }
		if source {
			if over != 0 && !node_is_within(rt, id, over) && !node_is_within(rt, over, id) { return 0 }
			return file_drag_source_at(rt, id)
		}
		over = id
	}
	return 0
}

// file_drag_begins reports that this movement makes a file drag of the press.
@(private)
file_drag_begins :: proc(rt: ^Runtime, event: Pointer_Event) -> bool {
	state := &rt.file_drag
	if state.pressed == 0 || event.kind != .Move { return false }
	_, canvas := rt.canvas_targets[state.pressed]
	// A canvas would report its own drag from here on.
	far := CANVAS_DRAG_START if canvas else f32(DRAG_START_THRESHOLD)
	moved := [2]f32{event.x, event.y}-state.from
	if moved.x*moved.x+moved.y*moved.y < far*far { return false }
	node, found := rt.nodes[state.pressed]
	source, offered := rt.file_drag_sources[state.pressed]
	if offered && found && node != nil && node.active && !node.disabled &&
	   source.target == state.target && node_is_presentation_active(rt, node.id) { return true }
	// It went away, or offers something else now.
	state.pressed = 0
	return false
}

// file_drag_run gives up the press, so that nothing is left held or activated
// whatever becomes of the drag, and hands the files to the host.
@(private)
file_drag_run :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_pointer: Application_Pointer_Proc,
	on_drag: Hosted_Drag_Proc,
) -> Node_ID {
	source := rt.file_drag.pressed
	joined := strings.clone(rt.file_drag_sources[source].paths, rt.persistent_allocator)
	defer delete(joined, rt.persistent_allocator)
	_ = application_cancel_pointer(rt, state, on_pointer, on_drag)
	rt.file_drag = {}
	paths := strings.split(joined, "\x00", rt.persistent_allocator)
	defer delete(paths, rt.persistent_allocator)
	record_trace_literal(rt, .Pointer, source, "file drag began")
	outcome := application_file_drag_run(application_services(rt).file_drag, paths)
	rt.file_drag.ended, rt.file_drag.outcome = source, outcome
	record_trace_literal(rt, .Pointer, source, "file drag ended")
	invalidate_window(rt, "a file drag ended")
	return source
}

// file_drag_forget runs when a node retires or is disabled.
@(private)
file_drag_forget :: proc(rt: ^Runtime, id: Node_ID) {
	if rt.file_drag.pressed == id { rt.file_drag.pressed = 0 }
	if rt.file_drag.ended == id { rt.file_drag.ended, rt.file_drag.outcome = 0, .None }
}
