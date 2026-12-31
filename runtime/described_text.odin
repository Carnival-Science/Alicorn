package alicorn

import "core:strings"

// A description borrows the application's strings until reconciliation copies
// them. A control result, though, reaches a handler in the middle of that
// description, and the handler may free any of them: it deletes a row, or clears
// the field it just read. So before a result is returned, the open description
// takes its own copies, and text described later in the same pass is copied as
// it arrives, because `clicked := ui.button(...)` can be acted on at any point
// after it.
//
// The copies live in the frame arena, which is reset when the next description
// begins, after their last use in end_frame. A description that delivers no
// input copies nothing. Every string stored in rt.pending, the identity stack or
// rt.identity_scopes must be copied here once description_owns_text is set.

// described_text returns the string to keep for the open description.
@(private)
described_text :: #force_inline proc(rt: ^Runtime, value: string) -> string {
	if !rt.description_owns_text { return value }
	return described_text_copy(rt, value)
}

@(private)
described_key :: #force_inline proc(rt: ^Runtime, key: UI_Key) -> UI_Key {
	if !rt.description_owns_text { return key }
	if value, ok := key.(string); ok { return described_text_copy(rt, value) }
	return key
}

// pending_item_own_text copies the text of one emitted node. Emission calls it
// after filling the item, because calls inside that large literal made every
// description about 8% slower, with or without input.
@(private)
pending_item_own_text :: proc(rt: ^Runtime, item: ^Pending_Item) {
	d, semantic := &item.description, &item.semantic
	label, text := d.label, d.text
	d.label = described_text_copy(rt, label)
	d.text = described_text_copy(rt, text)
	d.key = described_text_copy(rt, d.key)
	d.tooltip_text = described_text_copy(rt, d.tooltip_text)
	d.file_drag_paths = described_text_copy(rt, d.file_drag_paths)
	// Built-in semantics repeat the node's own label or text.
	for field in ([3]^string{&semantic.label, &semantic.description, &semantic.value}) {
		switch {
		case same_text_storage(field^, label): field^ = d.label
		case same_text_storage(field^, text):  field^ = d.text
		case: field^ = described_text_copy(rt, field^)
		}
	}
}

// description_own_text makes the open description independent of application
// strings. Call it before returning control input to the application, and before
// the Runtime itself replaces application text.
@(private)
description_own_text :: proc(rt: ^Runtime) {
	if rt == nil || !rt.frame_open || rt.description_owns_text { return }
	rt.description_owns_text = true
	// Nodes in one key scope share its label, so the last copy usually fits.
	// Nodes emitted from here on take it from identity_labels, copied below.
	scope_source, scope_copy: string
	for &item in rt.pending {
		if item.kind != .Description { continue }
		pending_item_own_text(rt, &item)
		if !same_text_storage(item.description.identity_key, scope_source) {
			scope_source = item.description.identity_key
			scope_copy = described_text_copy(rt, scope_source)
		}
		item.description.identity_key = scope_copy
	}
	for &label in rt.identity_labels { label = described_text_copy(rt, label) }
	// These are read only to explain a repeated key.
	for _, &declaration in rt.identity_scopes {
		declaration.label = described_text_copy(rt, declaration.label)
		declaration.scope_key_text = described_text_copy(rt, declaration.scope_key_text)
		declaration.key = described_key(rt, declaration.key)
	}
}

@(private="file")
same_text_storage :: proc(a, b: string) -> bool {
	return raw_data(a) == raw_data(b) && len(a) == len(b)
}

// Out of memory loses the text of one node for one description. It never keeps
// a pointer the application may have freed.
@(private="file")
described_text_copy :: proc(rt: ^Runtime, value: string) -> string {
	if len(value) == 0 { return "" }
	copy, err := strings.clone(value, rt.scratch_allocator)
	if err != nil { return "" }
	rt.stats.described_strings_copied += 1
	rt.stats.described_string_bytes_copied += u64(len(value))
	return copy
}
