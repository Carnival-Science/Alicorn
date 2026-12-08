package alicorn

import "core:mem"
import "core:strings"
import "core:time"

// Text_Field undo and redo (issue #295).
//
// Each edited field keeps a bounded list of deltas under its stable identity,
// and all fields share one byte budget. Nothing is allocated until a field is
// edited, history survives focus changes, and it is released with its node.
//
// The application still owns the value. An entry records the length and hash of
// the text before and after it, and is applied only to text that matches. An
// application that rejects an edit, rejects an undo or replaces the value leaves
// text that either matches an earlier point in the list, which then becomes
// current, or matches nothing, which discards the list. Undo is an ordinary
// edit delivered as a Text_Change, so the application can refuse it.

TEXT_HISTORY_DEFAULT_BUDGET_BYTES :: 256 * 1024
TEXT_HISTORY_MAX_ENTRIES :: 100
// A pause longer than this ends a run of typing or deleting.
TEXT_HISTORY_GROUP_WINDOW :: time.Second

Text_History_Kind :: enum u8 { Other, Typing, Backspace, Delete }

Text_History_Value :: struct {
	length: int,
	hash: u64,
}

Text_History_Entry :: struct {
	start: int,
	removed, inserted: string, // owned
	anchor, focus: int,        // selection before the edit
	before, after: Text_History_Value,
	// The latest step merged into a run, so a rejected keystroke can be taken
	// back off without discarding the run.
	step_before: Text_History_Value,
	step_bytes: int,
	tick: time.Tick,
	kind: Text_History_Kind,
}

Text_Field_History :: struct {
	entries: [dynamic]Text_History_Entry,
	cursor: int, // entries[:cursor] can be undone, entries[cursor:] redone
	bytes: int,
	stamp: u64,  // last edit, for evicting the least recently edited field
}

Text_History :: struct {
	fields: map[Node_ID]^Text_Field_History, // created on the first edit
	bytes: int,
	budget: int, // zero selects TEXT_HISTORY_DEFAULT_BUDGET_BYTES
	stamp: u64,
	break_group: bool,
}

// text_history_set_budget changes the byte budget shared by every field.
// A negative value turns undo history off.
text_history_set_budget :: proc(rt: ^Runtime, bytes: int) {
	if rt == nil { return }
	rt.text_history.budget = bytes
	text_history_enforce_budget(rt, 0)
}

// text_history_bytes reports what the retained history currently holds.
text_history_bytes :: proc(rt: ^Runtime) -> int {
	return rt.text_history.bytes if rt != nil else 0
}

@(private)
text_history_budget :: proc(rt: ^Runtime) -> int {
	budget := rt.text_history.budget
	return TEXT_HISTORY_DEFAULT_BUDGET_BYTES if budget == 0 else max(budget, 0)
}

// text_history_value identifies the concatenation of parts without building it.
@(private)
text_history_value :: proc(parts: ..string) -> Text_History_Value {
	result := Text_History_Value{hash=14695981039346656037}
	for part in parts {
		result.length += len(part)
		for index in 0..<len(part) { result.hash = (result.hash ~ u64(part[index])) * 1099511628211 }
	}
	return result
}

@(private)
text_history_entry_bytes :: proc(entry: Text_History_Entry) -> int {
	return size_of(Text_History_Entry)+len(entry.removed)+len(entry.inserted)
}

@(private)
text_history_entry_destroy :: proc(rt: ^Runtime, history: ^Text_Field_History, entry: Text_History_Entry) {
	cost := text_history_entry_bytes(entry)
	history.bytes -= cost
	rt.text_history.bytes -= cost
	if len(entry.removed) > 0 { delete(entry.removed, rt.persistent_allocator) }
	if len(entry.inserted) > 0 { delete(entry.inserted, rt.persistent_allocator) }
}

@(private)
text_history_truncate :: proc(rt: ^Runtime, history: ^Text_Field_History, length: int) {
	for len(history.entries) > length {
		text_history_entry_destroy(rt, history, pop(&history.entries))
	}
	history.cursor = min(history.cursor, length)
}

// text_history_release frees one field's history. Applications may call it when
// a field identity is reused for unrelated content.
text_history_release :: proc(rt: ^Runtime, id: Node_ID) {
	if rt == nil { return }
	history, found := rt.text_history.fields[id]
	if !found { return }
	text_history_truncate(rt, history, 0)
	delete(history.entries)
	free(history, rt.persistent_allocator)
	delete_key(&rt.text_history.fields, id)
}

@(private)
text_history_destroy :: proc(rt: ^Runtime) {
	for len(rt.text_history.fields) > 0 {
		for id in rt.text_history.fields {
			text_history_release(rt, id)
			break
		}
	}
	delete(rt.text_history.fields)
	rt.text_history = {}
}

// A boundary is the text between two entries: before entries[index].
@(private)
text_history_boundary :: proc(history: ^Text_Field_History, index: int) -> Text_History_Value {
	if index < len(history.entries) { return history.entries[index].before }
	return history.entries[len(history.entries)-1].after
}

// text_history_locate finds the boundary matching value, preferring the one
// nearest the cursor.
@(private)
text_history_locate :: proc(history: ^Text_Field_History, value: Text_History_Value) -> (int, bool) {
	count := len(history.entries)
	if count == 0 { return 0, false }
	for distance in 0..=count {
		below, above := history.cursor-distance, history.cursor+distance
		if below >= 0 && text_history_boundary(history, below) == value { return below, true }
		if above <= count && text_history_boundary(history, above) == value { return above, true }
	}
	return 0, false
}

// text_history_sync moves the cursor to the text the application now holds and
// discards history that no longer applies to it.
@(private)
text_history_sync :: proc(rt: ^Runtime, history: ^Text_Field_History, text: string) {
	if len(history.entries) == 0 { return }
	value := text_history_value(text)
	if index, found := text_history_locate(history, value); found {
		history.cursor = index
		return
	}
	// The application refused only the newest keystroke of a run.
	if history.cursor == len(history.entries) {
		entry := &history.entries[history.cursor-1]
		if entry.step_bytes > 0 && entry.step_before == value {
			keep_inserted, keep_removed := entry.inserted, entry.removed
			#partial switch entry.kind {
			case .Typing: keep_inserted = entry.inserted[:len(entry.inserted)-entry.step_bytes]
			case .Backspace:
				keep_removed = entry.removed[entry.step_bytes:]
				entry.start += entry.step_bytes
			case .Delete: keep_removed = entry.removed[:len(entry.removed)-entry.step_bytes]
			}
			inserted, _ := strings.clone(keep_inserted, rt.persistent_allocator)
			removed, _ := strings.clone(keep_removed, rt.persistent_allocator)
			history.bytes -= entry.step_bytes
			rt.text_history.bytes -= entry.step_bytes
			if len(entry.inserted) > 0 { delete(entry.inserted, rt.persistent_allocator) }
			if len(entry.removed) > 0 { delete(entry.removed, rt.persistent_allocator) }
			entry.inserted, entry.removed = inserted, removed
			entry.after = value
			entry.step_bytes = 0
			return
		}
	}
	text_history_truncate(rt, history, 0)
}

@(private)
text_history_single_grapheme :: proc(text: string) -> bool {
	return len(text) > 0 && grapheme_ceil_boundary(text, 1) == len(text)
}

@(private)
text_history_is_space :: proc(byte: u8) -> bool {
	return byte == ' ' || byte == '\t' || byte == '\n'
}

@(private)
text_history_join :: proc(rt: ^Runtime, first, second: string) -> (string, bool) {
	joined, err := strings.concatenate({first, second}, rt.persistent_allocator)
	return joined, err == nil
}

// text_history_merge extends the newest entry when the edit continues its run.
@(private)
text_history_merge :: proc(
	rt: ^Runtime,
	history: ^Text_Field_History,
	kind: Text_History_Kind,
	start, end: int,
	removed, inserted: string,
	before, after: Text_History_Value,
	now: time.Tick,
) -> bool {
	if rt.text_history.break_group || kind == .Other || history.cursor == 0 { return false }
	entry := &history.entries[history.cursor-1]
	if entry.kind != kind || entry.after != before || time.tick_diff(entry.tick, now) > TEXT_HISTORY_GROUP_WINDOW {
		return false
	}
	text: ^string
	joined: string
	ok: bool
	#partial switch kind {
	case .Typing:
		if len(removed) > 0 || start != entry.start+len(entry.inserted) || len(entry.inserted) == 0 { return false }
		// Each word is its own step.
		if text_history_is_space(inserted[0]) && !text_history_is_space(entry.inserted[len(entry.inserted)-1]) {
			return false
		}
		text = &entry.inserted
		joined, ok = text_history_join(rt, entry.inserted, inserted)
	case .Backspace:
		if end != entry.start { return false }
		text = &entry.removed
		joined, ok = text_history_join(rt, removed, entry.removed)
		if ok { entry.start = start }
	case .Delete:
		if start != entry.start { return false }
		text = &entry.removed
		joined, ok = text_history_join(rt, entry.removed, removed)
	}
	if !ok { return false }
	step := len(joined)-len(text^)
	if len(text^) > 0 { delete(text^, rt.persistent_allocator) }
	text^ = joined
	entry.step_before, entry.step_bytes = before, step
	entry.after = after
	entry.tick = now
	history.bytes += step
	rt.text_history.bytes += step
	return true
}

// text_history_record notes one committed edit: old_text[start:end] is being
// replaced by inserted. anchor and focus are the selection beforehand.
@(private)
text_history_record :: proc(
	rt: ^Runtime,
	id: Node_ID,
	old_text, inserted: string,
	start, end, anchor, focus: int,
) {
	budget := text_history_budget(rt)
	if budget == 0 || old_text[start:end] == inserted { return }
	history, found := rt.text_history.fields[id]
	if !found {
		if rt.text_history.fields == nil {
			rt.text_history.fields = make(map[Node_ID]^Text_Field_History, allocator=rt.persistent_allocator)
		}
		err: mem.Allocator_Error
		history, err = new(Text_Field_History, rt.persistent_allocator)
		if err != nil { return }
		history.entries = make([dynamic]Text_History_Entry, allocator=rt.persistent_allocator)
		rt.text_history.fields[id] = history
	}
	text_history_sync(rt, history, old_text)
	text_history_truncate(rt, history, history.cursor) // a new edit ends redo

	removed := old_text[start:end]
	kind := Text_History_Kind.Other
	selected := anchor != focus
	if text_history_single_grapheme(inserted) {
		kind = .Typing
	} else if len(inserted) == 0 && !selected && text_history_single_grapheme(removed) {
		kind = .Backspace if focus >= end else .Delete
	}
	before := text_history_value(old_text)
	after := text_history_value(old_text[:start], inserted, old_text[end:])
	now := time.tick_now()
	rt.text_history.stamp += 1
	history.stamp = rt.text_history.stamp
	if !text_history_merge(rt, history, kind, start, end, removed, inserted, before, after, now) {
		removed_copy, removed_err := strings.clone(removed, rt.persistent_allocator)
		inserted_copy, inserted_err := strings.clone(inserted, rt.persistent_allocator)
		if removed_err != nil || inserted_err != nil { return }
		entry := Text_History_Entry{
			start=start, removed=removed_copy, inserted=inserted_copy,
			anchor=anchor, focus=focus, before=before, after=after, tick=now, kind=kind,
		}
		append(&history.entries, entry)
		history.cursor += 1
		cost := text_history_entry_bytes(entry)
		history.bytes += cost
		rt.text_history.bytes += cost
		for len(history.entries) > TEXT_HISTORY_MAX_ENTRIES {
			text_history_entry_destroy(rt, history, history.entries[0])
			ordered_remove(&history.entries, 0)
			history.cursor -= 1
		}
	}
	rt.text_history.break_group = false
	text_history_enforce_budget(rt, id)
}

// text_history_enforce_budget drops the oldest entries of the least recently
// edited fields. keep is the field just edited, which goes last.
@(private)
text_history_enforce_budget :: proc(rt: ^Runtime, keep: Node_ID) {
	budget := text_history_budget(rt)
	for rt.text_history.bytes > budget && len(rt.text_history.fields) > 0 {
		victim: Node_ID
		oldest := max(u64)
		for id, history in rt.text_history.fields {
			if (id != keep || len(rt.text_history.fields) == 1) && history.stamp <= oldest {
				victim, oldest = id, history.stamp
			}
		}
		history, found := rt.text_history.fields[victim]
		if !found { return }
		if len(history.entries) <= 1 {
			text_history_release(rt, victim)
			continue
		}
		text_history_entry_destroy(rt, history, history.entries[0])
		ordered_remove(&history.entries, 0)
		history.cursor = max(history.cursor-1, 0)
	}
}

// text_field_can_undo and text_field_can_redo report whether history applies to
// the field's current text.
text_field_can_undo :: proc(rt: ^Runtime, id: Node_ID) -> bool {
	node, ok := rt.nodes[id]
	if !ok { return false }
	history, found := rt.text_history.fields[id]
	if !found { return false }
	index, located := text_history_locate(history, text_history_value(node.text))
	return located && index > 0
}

text_field_can_redo :: proc(rt: ^Runtime, id: Node_ID) -> bool {
	node, ok := rt.nodes[id]
	if !ok { return false }
	history, found := rt.text_history.fields[id]
	if !found { return false }
	index, located := text_history_locate(history, text_history_value(node.text))
	return located && index < len(history.entries)
}

@(private)
text_history_step :: proc(rt: ^Runtime, id: Node_ID, redo: bool) -> Text_Change {
	change := Text_Change{id, "", false}
	node, ok := rt.nodes[id]
	if !ok || !node_is_presentation_active(rt, id) || node.kind != .Text_Field ||
	   node.composition.active || (rt.focused != id && !focus(rt, id)) {
		return change
	}
	history, found := rt.text_history.fields[id]
	if !found { return change }
	text_history_sync(rt, history, node.text)
	if redo ? history.cursor >= len(history.entries) : history.cursor == 0 { return change }
	entry := history.entries[history.cursor if redo else history.cursor-1]
	present := entry.removed if redo else entry.inserted
	restored := entry.inserted if redo else entry.removed
	end := entry.start+len(present)
	if end > len(node.text) || node.text[entry.start:end] != present { return change }
	change = text_field_replace_bytes(rt, node, entry.start, end, restored)
	history.cursor += 1 if redo else -1
	if redo {
		caret := Text_Position{entry.start+len(restored), .Leading}
		node.caret, node.selection_anchor, node.selection_focus = caret, caret, caret
	} else {
		node.selection_anchor = Text_Position{entry.anchor, .Leading}
		node.selection_focus = Text_Position{entry.focus, .Leading}
		node.caret = node.selection_focus
	}
	rt.text_history.break_group = true
	return change
}

// text_field_undo and text_field_redo apply one step to the focused field. The
// caller delivers the returned change like any other edit.
text_field_undo :: proc(rt: ^Runtime, id: Node_ID) -> Text_Change {
	return text_history_step(rt, id, false)
}

text_field_redo :: proc(rt: ^Runtime, id: Node_ID) -> Text_Change {
	return text_history_step(rt, id, true)
}
