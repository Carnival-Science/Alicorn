package alicorn

// Modal focus ownership.
//
// A modal overlay takes keyboard focus when it opens and gives it back when it
// closes. Both happen inside the reconciliation that adds or removes the
// overlay, before layout and paint, so no frame shows focus in the old place
// and the published keyboard focus never disagrees with it.
//
// Each Runtime keeps one entry per open overlay. Windows have separate
// Runtimes, so focus never returns to a control in another window.

// Descriptions of an opening overlay that may still place its initial focus.
// It covers a control that a corrective description adds, and matches the
// host's own bound on descriptions in one turn.
@(private="file")
MODAL_FOCUS_INITIAL_PASSES :: 4

Modal_Focus_Entry :: struct {
	overlay: Node_ID,
	// return_lineage is the opener followed by its ancestors, nearest first. It
	// is empty when nothing had focus.
	return_lineage: [dynamic]Node_ID,
	// return_candidates is where focus goes if the opener cannot take it back.
	return_candidates: [dynamic]Focus_Candidate,
	// return_global allows the first control in the window as a last resort. A
	// virtual list row that has gone does not send focus somewhere unrelated.
	return_global: bool,
	// initial_passes counts down while initial focus can still be placed.
	initial_passes: int,
	// initial_default is the control focused because none was nominated yet.
	initial_default: Node_ID,
}

// modal_initial_focus nominates the control that receives keyboard focus when
// the modal overlay being described opens. If node cannot take focus itself, its
// first focusable descendant does. With several nominations the first one that
// can take focus wins; with none, the overlay's first focusable control does.
//
// Call it on every description. It acts only while the overlay opens, so it
// never takes focus back from the person using the overlay, and it has no
// effect outside a modal overlay.
modal_initial_focus :: proc(ui: ^UI, node: Node_ID) -> bool {
	if ui == nil || ui.runtime == nil || !ui.runtime.frame_open || node == 0 { return false }
	append(&ui.runtime.modal_initial_focus_requests, node)
	return true
}

@(private)
modal_focus_destroy :: proc(rt: ^Runtime) {
	for entry in rt.modal_focus { delete(entry.return_lineage); delete(entry.return_candidates) }
	delete(rt.modal_focus)
	delete(rt.modal_initial_focus_requests)
}

@(private="file")
modal_focus_contains :: proc(ids: []Node_ID, id: Node_ID) -> bool {
	for candidate in ids { if candidate == id { return true } }
	return false
}

@(private="file")
modal_focus_entry_index :: proc(rt: ^Runtime, overlay: Node_ID) -> int {
	for entry, index in rt.modal_focus { if entry.overlay == overlay { return index } }
	return -1
}

@(private="file")
modal_focus_first_in :: proc(rt: ^Runtime, ancestor: Node_ID) -> Node_ID {
	if focus_candidate_is_valid(rt, ancestor) { return ancestor }
	if _, found := rt.nodes[ancestor]; !found { return 0 }
	for id in rt.order {
		if focus_candidate_is_valid(rt, id) && node_is_in_modal_overlay(rt, id, ancestor) { return id }
	}
	return 0
}

// modal_focus_reconcile runs once the described tree is committed and ordinary
// focus recovery has chosen rt.focused. lineage is the previously focused node
// and its ancestors, and candidates where its focus goes if it is lost, both
// captured before anything was retired.
@(private)
modal_focus_reconcile :: proc(rt: ^Runtime, lineage: []Node_ID, candidates: []Focus_Candidate, in_virtual_list: bool) {
	// Overlays that appeared remember who had focus.
	for id in rt.top_level {
		node, found := rt.nodes[id]
		if !found || node.kind != .Modal_Overlay || modal_focus_entry_index(rt, id) >= 0 { continue }
		entry := Modal_Focus_Entry{
			overlay=id,
			return_lineage=make([dynamic]Node_ID, 0, len(lineage), allocator=rt.persistent_allocator),
			return_candidates=make([dynamic]Focus_Candidate, 0, len(candidates), allocator=rt.persistent_allocator),
			return_global=!in_virtual_list,
			initial_passes=MODAL_FOCUS_INITIAL_PASSES,
		}
		if rt.context_menu.open && len(lineage) > 0 && lineage[len(lineage)-1] == rt.context_menu.overlay {
			// A menu row had focus. Its menu closes before this overlay does, so
			// return to the control the menu was opened from.
			for current := rt.context_menu.restore_focus; current != 0; {
				append(&entry.return_lineage, current)
				owner, owner_found := rt.nodes[current]
				if !owner_found { break }
				current = owner.parent
			}
			focus_candidates_capture(rt, rt.context_menu.restore_focus, &entry.return_candidates)
		} else {
			append(&entry.return_lineage, ..lineage)
			append(&entry.return_candidates, ..candidates)
		}
		append(&rt.modal_focus, entry)
	}
	if len(rt.modal_focus) == 0 { return }

	before := rt.focused
	changed := false

	// Overlays that went away hand their return target to whatever was opened
	// from inside them, including an overlay that replaced them just now.
	restore := -1
	for closed, closed_index in rt.modal_focus {
		if modal_focus_contains(rt.top_level[:], closed.overlay) { continue }
		for &other, other_index in rt.modal_focus {
			if other_index == closed_index || !modal_focus_contains(other.return_lineage[:], closed.overlay) { continue }
			clear(&other.return_lineage)
			append(&other.return_lineage, ..closed.return_lineage[:])
			clear(&other.return_candidates)
			append(&other.return_candidates, ..closed.return_candidates[:])
			other.return_global = closed.return_global
		}
		if len(lineage) == 0 || modal_focus_contains(lineage, closed.overlay) { restore = closed_index }
	}
	if restore >= 0 {
		entry := rt.modal_focus[restore]
		if len(entry.return_lineage) > 0 {
			target := entry.return_lineage[0]
			if !focus_candidate_is_valid(rt, target) {
				target = focus_fallback(rt, entry.return_candidates[:], entry.return_global)
			}
			rt.focused = target
			changed = true
		}
	}
	for index := len(rt.modal_focus)-1; index >= 0; index -= 1 {
		if modal_focus_contains(rt.top_level[:], rt.modal_focus[index].overlay) { continue }
		delete(rt.modal_focus[index].return_lineage)
		delete(rt.modal_focus[index].return_candidates)
		ordered_remove(&rt.modal_focus, index)
	}

	// Only the topmost overlay can hold focus. One that opened underneath
	// another places its initial focus when it is uncovered.
	if index := modal_focus_entry_index(rt, modal_overlay_root(rt)); index >= 0 && rt.modal_focus[index].initial_passes > 0 {
		entry := &rt.modal_focus[index]
		first_pass := entry.initial_passes == MODAL_FOCUS_INITIAL_PASSES
		entry.initial_passes -= 1
		if !first_pass && rt.focused != entry.initial_default {
			// Something else has moved focus since the overlay opened.
			entry.initial_passes = 0
		} else {
			target: Node_ID
			// Nominations carried over from a discarded description come after
			// those the current one made.
			count := len(rt.modal_initial_focus_requests)
			for index in 0..<count {
				request := rt.modal_initial_focus_requests[(index+rt.description_turn.carried_focus)%count]
				if !node_is_in_modal_overlay(rt, request, entry.overlay) { continue }
				target = modal_focus_first_in(rt, request)
				if target != 0 { break }
			}
			if target != 0 {
				entry.initial_passes = 0
			} else if focus_candidate_is_valid(rt, rt.focused) {
				target = rt.focused
			} else {
				target = modal_focus_first_in(rt, entry.overlay)
			}
			rt.focused = target
			entry.initial_default = target
			changed = true
		}
	}

	previous: Node_ID
	if len(lineage) > 0 { previous = lineage[0] }
	if !changed || rt.focused == previous && rt.focused == before { return }
	// The covered workspace is still retained, so its field must drop work that
	// belongs to the focused field, exactly as focus() does.
	text_field_clipboard_cancel(rt)
	rt.text_history.break_group = true
	if old, found := rt.nodes[previous]; found && previous != rt.focused && clear_text_composition(old, rt.persistent_allocator) {
		invalidate_interaction_paint(rt, previous, "text composition canceled on focus loss")
	}
	visual_part_invalidate_dependents(rt, previous, "focus lost")
	visual_part_invalidate_dependents(rt, rt.focused, "focus gained")
	record_trace(rt, .Focus, rt.focused, "modal overlay moved focus")
	// An application may describe from the focused node, as after focus().
	invalidate_window(rt, "modal overlay moved focus")
}

// modal_focus_settled ends initial placement once an opening overlay needs no
// corrective description. Content that arrives later, such as a finished load,
// must not pull focus away from the control in use.
@(private)
modal_focus_settled :: proc(rt: ^Runtime) {
	if len(rt.modal_focus) == 0 || rt.invalidated { return }
	if index := modal_focus_entry_index(rt, modal_overlay_root(rt)); index >= 0 { rt.modal_focus[index].initial_passes = 0 }
}
