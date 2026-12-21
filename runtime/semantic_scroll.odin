package alicorn

// Semantic_Scroll is the resolved scroll position and range of a semantic node
// whose visual node is a Scroll_Region. Values are logical content coordinates
// with a minimum of zero, matching scroll_region_state. An axis is absent when
// its content fits, so has_x and has_y also say which way the node scrolls.
Semantic_Scroll :: struct {
	x, x_max: f64,
	y, y_max: f64,
	has_x, has_y: bool,
}

semantic_scroll_from_node :: proc(node: ^Node) -> (scroll: Semantic_Scroll) {
	if node == nil || node.kind != .Scroll_Region || !node.scroll_geometry_resolved { return }
	max_x := maxf(node.scroll_content_width-node.scroll_viewport_width, 0)
	max_y := maxf(node.scroll_content_height-node.scroll_viewport_height, 0)
	if node.scroll_axes != .Vertical && max_x > 0 {
		scroll.x, scroll.x_max, scroll.has_x = f64(clampf(node.scroll_offset_x, 0, max_x)), f64(max_x), true
	}
	if node.scroll_axes != .Horizontal && max_y > 0 {
		scroll.y, scroll.y_max, scroll.has_y = f64(clampf(node.scroll_offset_y, 0, max_y)), f64(max_y), true
	}
	return
}

// semantic_sync_scroll republishes a region after its offset, content extent or
// viewport settles. Layout resolves these after the node's own bounds, so
// semantic_sync_bounds cannot cover them.
semantic_sync_scroll :: proc(rt: ^Runtime, node: ^Node) {
	if rt == nil || node == nil || node.kind != .Scroll_Region || !semantic_id_is_valid(node.semantic_id) { return }
	entity, found := &rt.semantic_entities[node.semantic_id]
	if !found || entity.node.visual_node != node.id { return }
	scroll := semantic_scroll_from_node(node)
	if entity.node.scroll == scroll { return }
	entity.node.scroll = scroll
	entity.node.actions = semantic_scroll_view_actions(entity.node.role, node, entity.node.actions)
	rt.semantic_pending_changed[node.semantic_id] = true
	rt.stats.semantic_entities_resolved += 1
}

// semantic_scroll_view_actions offers paging on a Scroll_View only while its
// content overflows. The runtime performs these actions, so authored values for
// them are replaced. Other roles and visuals keep what they were given.
semantic_scroll_view_actions :: proc(role: Semantic_Role, node: ^Node, actions: Semantic_Actions) -> Semantic_Actions {
	if role != .Scroll_View || node == nil || node.kind != .Scroll_Region { return actions }
	scroll := semantic_scroll_from_node(node)
	if scroll.has_x || scroll.has_y { return actions + {.Scroll_Forward, .Scroll_Backward} }
	return actions - {.Scroll_Forward, .Scroll_Backward}
}

// semantic_actions_resolve settles the actions a described node publishes: a
// Scroll_View's paging, and the inherited Scroll_Into_View below.
semantic_actions_resolve :: proc(rt: ^Runtime, node: ^Node, semantic: Semantic_Descriptor, parent_id: Semantic_ID) -> Semantic_Actions {
	return semantic_actions_inherit_reveal(rt, semantic, parent_id,
		semantic_scroll_view_actions(semantic.role, node, semantic.actions))
}

// semantic_actions_inherit_reveal adds Scroll_Into_View to a node described inside a
// Scroll_View. The nearest semantic parent already carries the answer for its
// own ancestors, so no visual ancestry walk is needed. Collection items keep
// their authored actions: the application owns how they are revealed.
semantic_actions_inherit_reveal :: proc(rt: ^Runtime, semantic: Semantic_Descriptor, parent_id: Semantic_ID, actions: Semantic_Actions) -> Semantic_Actions {
	if semantic_id_is_valid(semantic.collection_id) || semantic.role == .Text_Run ||
	   semantic_actions_has(actions, .Scroll_Into_View) { return actions }
	parent, found := &rt.semantic_entities[parent_id]
	if !found || semantic_id_is_valid(parent.node.collection_id) { return actions }
	if semantic_node_is_scroll_view(rt, &parent.node) || semantic_actions_has(parent.node.actions, .Scroll_Into_View) {
		return semantic_actions_add(actions, .Scroll_Into_View)
	}
	return actions
}

semantic_node_is_scroll_view :: proc(rt: ^Runtime, node: ^Semantic_Node) -> bool {
	if node.role != .Scroll_View { return false }
	visual, found := rt.nodes[node.visual_node]
	return found && visual.kind == .Scroll_Region
}

// semantic_scroll_view_page moves one viewport along the region's scrolling
// axis, like Page Up and Page Down. A region at its edge stays put.
semantic_scroll_view_page :: proc(rt: ^Runtime, visual: ^Node, forward: bool) -> (changed: bool) {
	direction: f32 = 1 if forward else -1
	scroll := semantic_scroll_from_node(visual)
	if scroll.has_y {
		return scroll_region_set_offset(rt, visual.id,
			visual.scroll_offset_y+direction*visual.scroll_viewport_height, "semantic scroll view paged")
	}
	if scroll.has_x {
		return scroll_region_set_offset_x(rt, visual.id,
			visual.scroll_offset_x+direction*visual.scroll_viewport_width, "semantic scroll view paged horizontally")
	}
	return false
}

// semantic_reveal_realized scrolls every Scroll_Region around a realized node
// by the least amount that shows it. An oversized node aligns to its start. It
// returns false when nothing can scroll the node, and true without a wake when
// the node is already visible.
semantic_reveal_realized :: proc(rt: ^Runtime, target: Semantic_Node) -> bool {
	node, found := rt.nodes[target.visual_node]
	if !found || !node.present || !node_is_presentation_active(rt, node.id) ||
	   !node_is_in_modal_overlay(rt, node.id, modal_overlay_root(rt)) { return false }
	bounds := node.bounds
	inside_region, changed := false, false
	for current := node.parent; current != 0; {
		region, region_found := rt.nodes[current]
		if !region_found { break }
		if region.kind == .Scroll_Region && region.scroll_geometry_resolved {
			inside_region = true
			viewport := region.scroll_viewport_bounds
			// Bounds describe the last layout. Another request may have moved the
			// region since, so measure from the offset that layout published.
			laid_out_x, laid_out_y := region.scroll_offset_x, region.scroll_offset_y
			if entity, described := &rt.semantic_entities[region.semantic_id]; described && entity.node.visual_node == region.id {
				if entity.node.scroll.has_x { laid_out_x = f32(entity.node.scroll.x) }
				if entity.node.scroll.has_y { laid_out_y = f32(entity.node.scroll.y) }
			}
			if region.scroll_axes != .Horizontal {
				delta := semantic_reveal_delta(bounds.y, bounds.h, viewport.y, viewport.h)
				if scroll_region_set_offset(rt, current, laid_out_y+delta, "semantic reveal scrolled region") { changed = true }
				bounds.y -= region.scroll_offset_y-laid_out_y
			}
			if region.scroll_axes != .Vertical {
				delta := semantic_reveal_delta(bounds.x, bounds.w, viewport.x, viewport.w)
				if scroll_region_set_offset_x(rt, current, laid_out_x+delta, "semantic reveal scrolled region horizontally") { changed = true }
				bounds.x -= region.scroll_offset_x-laid_out_x
			}
		}
		current = region.parent
	}
	if changed {
		rt.stats.accessibility_reveal_wakes += 1
		record_trace(rt, .Action, node.id, "semantic reveal scrolled retained regions")
	}
	return inside_region
}

semantic_reveal_delta :: proc(start, extent, viewport_start, viewport_extent: f32) -> f32 {
	before := start-viewport_start
	after := (start+extent)-(viewport_start+viewport_extent)
	if before < 0 { return before }
	if after > 0 { return minf(after, before) }
	return 0
}
