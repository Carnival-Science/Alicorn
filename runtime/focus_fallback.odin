package alicorn

// Where focus goes when its control can no longer hold it.
//
// A control that is disabled or removed hands focus to the nearest control that
// can take it: the one after it, then the one before it, then its container, and
// so on outwards. The order is captured while the control is still in the tree,
// so it also works for a control that has just been removed.

@(private)
Focus_Candidate_Search :: enum u8 {
	Node,  // Only the node itself: an ancestor.
	First, // The first focusable control in the node's subtree.
	Last,  // The last one.
}

@(private)
Focus_Candidate :: struct {
	id: Node_ID,
	search: Focus_Candidate_Search,
}

// focus_candidates_capture appends the places focus may go when id loses it,
// best first. Siblings above a virtual list are left out: a row that goes away
// must not send focus out of its list.
@(private)
focus_candidates_capture :: proc(rt: ^Runtime, id: Node_ID, candidates: ^[dynamic]Focus_Candidate) {
	in_virtual_list := false
	for current := id; current != 0; {
		node, found := rt.nodes[current]
		if !found { return }
		if node.kind == .Virtual_List { in_virtual_list = true }
		parent, parent_found := rt.nodes[node.parent]
		if !parent_found { return }
		if !in_virtual_list {
			position := -1
			for child, index in parent.children { if child == current { position = index; break } }
			if position >= 0 {
				for child in parent.children[position+1:] { append(candidates, Focus_Candidate{child, .First}) }
				#reverse for child in parent.children[:position] { append(candidates, Focus_Candidate{child, .Last}) }
			}
		}
		append(candidates, Focus_Candidate{parent.id, .Node})
		current = parent.id
	}
}

@(private)
focus_candidates_keep_ancestors :: proc(candidates: ^[dynamic]Focus_Candidate) {
	kept := 0
	for candidate in candidates {
		if candidate.search != .Node { continue }
		candidates[kept] = candidate
		kept += 1
	}
	resize(candidates, kept)
}

@(private)
focus_fallback :: proc(rt: ^Runtime, candidates: []Focus_Candidate, allow_global := true) -> Node_ID {
	for candidate in candidates {
		if candidate.search == .Node {
			if focus_candidate_is_valid(rt, candidate.id) { return candidate.id }
		} else if target := focus_in_subtree(rt, candidate.id, candidate.search == .Last); target != 0 {
			return target
		}
	}
	// Virtualized descendants are transient. If one disappears, moving focus
	// to the first unrelated control in the application is surprising; retain
	// focus only through a surviving ancestor in that list's lineage.
	if !allow_global { return 0 }
	for id in rt.order {
		if focus_candidate_is_valid(rt, id) { return id }
	}
	return 0
}

@(private="file")
focus_in_subtree :: proc(rt: ^Runtime, id: Node_ID, last: bool) -> Node_ID {
	node, found := rt.nodes[id]
	if !found { return 0 }
	if !last {
		if focus_candidate_is_valid(rt, id) { return id }
		for child in node.children {
			if target := focus_in_subtree(rt, child, last); target != 0 { return target }
		}
		return 0
	}
	#reverse for child in node.children {
		if target := focus_in_subtree(rt, child, last); target != 0 { return target }
	}
	return id if focus_candidate_is_valid(rt, id) else 0
}
