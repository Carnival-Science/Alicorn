package alicorn

import "core:strings"
import "core:unicode/utf8"
import clipboard "../host/clipboard"

// Text_Field clipboard editing. Hosts bind one clipboard capability and one
// change sink per Runtime; copy, cut and paste then behave the same on every
// surface.
//
// The application stays the owner of the value. A cut or paste reaches it as
// one Text_Change through the bound sink, and never through the key-routing
// result, so a host cannot deliver the same mutation twice.
//
// A browser answers asynchronously, possibly after a permission prompt. A cut
// or paste therefore remembers the field, value and selection it was asked
// for, and is dropped unless all three are unchanged when the answer arrives.
// Any failed result leaves the text alone.

// TEXT_FIELD_PASTE_MAX_BYTES bounds one paste. It matches the browser
// clipboard adapter's limit so every host refuses the same payloads.
TEXT_FIELD_PASTE_MAX_BYTES :: 1024 * 1024

// Text_Field_Clipboard_Change_Proc delivers a committed cut or paste. The
// receiver owns change, exactly as for application_dispatch_text_change.
Text_Field_Clipboard_Change_Proc :: proc(data: rawptr, rt: ^Runtime, change: Text_Change)

Text_Field_Clipboard_Operation :: enum { None, Cut, Paste }

// Only one mutating request is live; a newer one supersedes it.
Text_Field_Clipboard_Request :: struct {
	operation: Text_Field_Clipboard_Operation,
	id: clipboard.Clipboard_Request_ID,
	owner: Node_ID,
	value: string, // owned copy of the field text at request time
	anchor, focus: int,
}

Text_Field_Clipboard :: struct {
	service: clipboard.Clipboard_Service, // asynchronous hosts
	native: Clipboard_Service,            // synchronous hosts
	change_data: rawptr,
	on_change: Text_Field_Clipboard_Change_Proc,
	next_id: u64,
	pending: Text_Field_Clipboard_Request,
}

// text_field_change_sink_bind installs only the receiver for edits the Runtime
// makes outside key routing: clipboard completions and menu commands. Without
// one there is no default editing menu.
text_field_change_sink_bind :: proc(rt: ^Runtime, data: rawptr, on_change: Text_Field_Clipboard_Change_Proc) {
	if rt == nil { return }
	rt.text_clipboard.change_data = data
	rt.text_clipboard.on_change = on_change
}

// text_field_clipboard_bind installs an asynchronous clipboard capability.
text_field_clipboard_bind :: proc(
	rt: ^Runtime,
	service: clipboard.Clipboard_Service,
	data: rawptr,
	on_change: Text_Field_Clipboard_Change_Proc,
) {
	if rt == nil { return }
	text_field_clipboard_cancel(rt)
	rt.text_clipboard.service = service
	rt.text_clipboard.native = {}
	rt.text_clipboard.change_data = data
	rt.text_clipboard.on_change = on_change
}

// text_field_clipboard_bind_native installs the synchronous native shape.
text_field_clipboard_bind_native :: proc(
	rt: ^Runtime,
	service: Clipboard_Service,
	data: rawptr,
	on_change: Text_Field_Clipboard_Change_Proc,
) {
	if rt == nil { return }
	text_field_clipboard_cancel(rt)
	rt.text_clipboard.service = {}
	rt.text_clipboard.native = service
	rt.text_clipboard.change_data = data
	rt.text_clipboard.on_change = on_change
}

// text_field_clipboard_cancel drops a pending cut or paste. A completion that
// arrives afterwards is ignored.
text_field_clipboard_cancel :: proc(rt: ^Runtime) {
	if rt == nil { return }
	pending := &rt.text_clipboard.pending
	if len(pending.value) > 0 { delete(pending.value, rt.persistent_allocator) }
	pending^ = {}
}

@(private)
text_field_clipboard_target :: proc(rt: ^Runtime, owner: Node_ID) -> (^Node, bool) {
	if rt == nil || owner == 0 || owner != rt.focused { return nil, false }
	node, found := rt.nodes[owner]
	if !found || !node_is_presentation_active(rt, owner) || node.kind != .Text_Field ||
	   node.composition.active {
		return nil, false
	}
	return node, true
}

@(private)
text_field_selected_range :: proc(node: ^Node) -> (start, end: int) {
	start, end = node.selection_anchor.byte, node.selection_focus.byte
	if start > end { start, end = end, start }
	return grapheme_floor_boundary(node.text, start), grapheme_ceil_boundary(node.text, end)
}

@(private)
text_field_clipboard_ignore_completion :: proc(data: rawptr, request_id: clipboard.Clipboard_Request_ID, result: clipboard.Clipboard_Result, text: string) {}

@(private)
text_field_clipboard_completion :: proc(
	data: rawptr,
	request_id: clipboard.Clipboard_Request_ID,
	result: clipboard.Clipboard_Result,
	text: string,
) {
	rt := cast(^Runtime)data
	if rt == nil { return }
	pending := rt.text_clipboard.pending
	if pending.operation == .None || pending.id != request_id { return }
	defer {
		if len(pending.value) > 0 { delete(pending.value, rt.persistent_allocator) }
	}
	rt.text_clipboard.pending = {}
	if result != .Success { return }
	node, ok := text_field_clipboard_target(rt, pending.owner)
	if !ok || node.text != pending.value ||
	   node.selection_anchor.byte != pending.anchor || node.selection_focus.byte != pending.focus {
		return
	}
	change: Text_Change
	if pending.operation == .Cut {
		rt.text_history.break_group = true
		change = process_text_edit(rt, pending.owner, Text_Edit{.Backspace, ""})
		rt.text_history.break_group = true
	} else {
		change = text_field_paste_text(rt, pending.owner, text)
	}
	text_field_clipboard_deliver(rt, change)
}

@(private)
text_field_clipboard_deliver :: proc(rt: ^Runtime, change: Text_Change) {
	if change.changed && rt.text_clipboard.on_change != nil {
		rt.text_clipboard.on_change(rt.text_clipboard.change_data, rt, change)
		application_change_note(rt)
		return
	}
	unused := change
	text_change_destroy(rt, &unused)
}

@(private)
text_field_clipboard_begin :: proc(
	rt: ^Runtime,
	node: ^Node,
	owner: Node_ID,
	operation: Text_Field_Clipboard_Operation,
) -> (clipboard.Clipboard_Request_ID, bool) {
	text_field_clipboard_cancel(rt)
	value, err := strings.clone(node.text, rt.persistent_allocator)
	if err != nil { return 0, false }
	rt.text_clipboard.next_id += 1
	id := clipboard.Clipboard_Request_ID(rt.text_clipboard.next_id)
	rt.text_clipboard.pending = Text_Field_Clipboard_Request{
		operation=operation,
		id=id,
		owner=owner,
		value=value,
		anchor=node.selection_anchor.byte,
		focus=node.selection_focus.byte,
	}
	return id, true
}

// text_field_copy writes the focused field's selection. It returns false when
// this Runtime cannot act, so the host may leave the key to the platform. An
// empty selection is handled without touching the clipboard.
text_field_copy :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	node, ok := text_field_clipboard_target(rt, owner)
	if !ok { return false }
	state := &rt.text_clipboard
	if state.native.set_text == nil && state.service.write_text == nil { return false }
	start, end := text_field_selected_range(node)
	if start == end { return true }
	if state.native.set_text != nil {
		_ = ClipboardSetText(state.native, node.text[start:end])
	} else {
		_ = clipboard.clipboard_write_text(state.service, 0, node.text[start:end], nil, text_field_clipboard_ignore_completion)
	}
	return true
}

// text_field_cut writes the selection and removes it only after the write
// succeeded.
text_field_cut :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	node, ok := text_field_clipboard_target(rt, owner)
	if !ok { return false }
	state := &rt.text_clipboard
	if state.on_change == nil || (state.native.set_text == nil && state.service.write_text == nil) { return false }
	start, end := text_field_selected_range(node)
	if start == end { return true }
	id, begun := text_field_clipboard_begin(rt, node, owner, .Cut)
	if !begun { return true }
	// The service may complete synchronously and the completion may edit the
	// field, so hand it a copy of the selection.
	selected, err := strings.clone(node.text[start:end], rt.scratch_allocator)
	if err != nil {
		text_field_clipboard_cancel(rt)
		return true
	}
	if state.native.set_text != nil {
		result := clipboard.Clipboard_Result.Failed
		if ClipboardSetText(state.native, selected) { result = .Success }
		text_field_clipboard_completion(rawptr(rt), id, result, "")
	} else if !clipboard.clipboard_write_text(state.service, id, selected, rawptr(rt), text_field_clipboard_completion) {
		text_field_clipboard_cancel(rt)
	}
	return true
}

// text_field_paste reads the clipboard and replaces the selection with it.
text_field_paste :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	node, ok := text_field_clipboard_target(rt, owner)
	if !ok { return false }
	state := &rt.text_clipboard
	if state.on_change == nil || (state.native.get_text == nil && state.service.read_text == nil) { return false }
	id, begun := text_field_clipboard_begin(rt, node, owner, .Paste)
	if !begun { return true }
	if state.native.get_text != nil {
		text, read := ClipboardGetText(state.native, rt.persistent_allocator)
		defer if len(text) > 0 { delete(text, rt.persistent_allocator) }
		result := clipboard.Clipboard_Result.Success if read else clipboard.Clipboard_Result.Failed
		text_field_clipboard_completion(rawptr(rt), id, result, text)
	} else if !clipboard.clipboard_read_text(state.service, id, rawptr(rt), text_field_clipboard_completion) {
		text_field_clipboard_cancel(rt)
	}
	return true
}

// text_field_paste_text inserts pasted text over the selection. Text_Field is a
// single-line control, so each line break becomes one space and trailing breaks
// are dropped. Empty, oversized or invalid UTF-8 payloads change nothing.
// Hosts that receive paste text from the platform call this directly.
text_field_paste_text :: proc(rt: ^Runtime, owner: Node_ID, text: string) -> Text_Change {
	change := Text_Change{owner, "", false}
	_, ok := text_field_clipboard_target(rt, owner)
	if !ok || len(text) > TEXT_FIELD_PASTE_MAX_BYTES || !utf8.valid_string(text) { return change }
	trimmed := strings.trim_right(text, "\r\n\x00")
	if len(trimmed) == 0 { return change }
	builder := strings.builder_make(0, len(trimmed), rt.scratch_allocator)
	for index := 0; index < len(trimmed); index += 1 {
		switch trimmed[index] {
		case 0:
		case '\r':
			if index+1 < len(trimmed) && trimmed[index+1] == '\n' { index += 1 }
			strings.write_byte(&builder, ' ')
		case '\n':
			strings.write_byte(&builder, ' ')
		case:
			strings.write_byte(&builder, trimmed[index])
		}
	}
	pasted := strings.to_string(builder)
	if len(pasted) == 0 { return change }
	rt.text_history.break_group = true // a paste is one undo step
	result := process_text_edit(rt, owner, Text_Edit{.Insert, pasted})
	rt.text_history.break_group = true
	return result
}
