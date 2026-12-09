// Fresh-runtime oracle for the observed-regions fixture (issue #106's idea,
// applied to this package). The live runtime's public output is compared with
// a brand-new runtime that describes the same final model through the plain
// Root mode, which carries no bookkeeping. Only public queries are used:
// semantic snapshot, node info, text line geometry and the display list.
package observed_regions

import "core:fmt"
import alicorn "alicorn:runtime"

hash_u64 :: proc(hash: u64, value: u64) -> u64 {
	h := hash ~ value
	h = (h << 13) | (h >> 51)
	h ~= h >> 7
	h = (h << 17) | (h >> 47)
	return h
}

hash_f32 :: proc(hash: u64, value: f32) -> u64 {
	return hash_u64(hash, u64(transmute(u32)value))
}

hash_rect :: proc(hash: u64, rect: alicorn.Rect) -> u64 {
	h := hash_f32(hash, rect.x)
	h = hash_f32(h, rect.y)
	h = hash_f32(h, rect.w)
	h = hash_f32(h, rect.h)
	return h
}

hash_color :: proc(hash: u64, color: alicorn.Color) -> u64 {
	h := hash_f32(hash, color.r)
	h = hash_f32(h, color.g)
	h = hash_f32(h, color.b)
	h = hash_f32(h, color.a)
	return h
}

paint_hash :: proc(rt: ^alicorn.Runtime, include_owner := true) -> (count: int, hash: u64) {
	view, ok := alicorn.paint_display_list(rt)
	if !ok { return 0, 0 }
	h := u64(0xcbf29ce484222325)
	for command in view.commands {
		if include_owner { h = hash_u64(h, u64(command.owner)) }
		h = hash_rect(h, command.bounds)
		h = hash_rect(h, command.clip)
		h = hash_f32(h, command.opacity)
		switch payload in command.payload {
		case alicorn.Surface_Paint:
			h = hash_color(h, payload.fill)
			h = hash_color(h, payload.stroke.color)
			h = hash_f32(h, payload.stroke.width)
		case alicorn.Text_Paint:
			h = hash_color(h, payload.color)
			h = hash_u64(h, u64(len(payload.spans)))
		case alicorn.Icon_Paint:
			h = hash_u64(h, u64(payload.id))
		case alicorn.Backdrop_Effect_Paint, alicorn.Geometry_Paint, alicorn.Image_Paint, alicorn.Lighting_Group_Paint:
			h = hash_u64(h, 9)
		}
	}
	return len(view.commands), h
}

semantics_match :: proc(live, fresh: ^alicorn.Runtime, include_identity := true) -> (ok: bool, note: string) {
	left := alicorn.semantic_snapshot(live, context.temp_allocator)
	defer alicorn.semantic_snapshot_destroy(&left)
	right := alicorn.semantic_snapshot(fresh, context.temp_allocator)
	defer alicorn.semantic_snapshot_destroy(&right)
	if len(left.nodes) != len(right.nodes) {
		return false, fmt.tprintf("semantic node count %d != %d", len(left.nodes), len(right.nodes))
	}
	for a, index in left.nodes {
		b := right.nodes[index]
		if (include_identity && (a.id != b.id || a.parent != b.parent)) || a.role != b.role || a.label != b.label ||
		   a.value != b.value || a.states != b.states || a.actions != b.actions || a.bounds != b.bounds ||
		   a.tree_order != b.tree_order {
			return false, fmt.tprintf("semantic node %d differs (role=%v value=%q id=%v/%v parent=%v/%v order=%v/%v actions=%v/%v)",
				index, a.role, a.value, a.id, b.id, a.parent, b.parent, a.tree_order, b.tree_order, a.actions, b.actions)
		}
	}
	return true, ""
}

text_matches :: proc(live, fresh: ^alicorn.Runtime, key: alicorn.UI_Key) -> (ok: bool, note: string) {
	left_id, left_found := alicorn.node_by_key(live, key, .Text)
	right_id, right_found := alicorn.node_by_key(fresh, key, .Text)
	if left_found != right_found { return false, "label presence differs" }
	if !left_found { return true, "" }
	left_info, _ := alicorn.node_info(live, left_id)
	right_info, _ := alicorn.node_info(fresh, right_id)
	if left_info.bounds != right_info.bounds { return false, fmt.tprintf("label bounds differ %v/%v", left_info.bounds, right_info.bounds) }
	lines := alicorn.text_node_line_count(live, left_id)
	if lines != alicorn.text_node_line_count(fresh, right_id) { return false, "label line count differs" }
	for line in 0..<lines {
		a, a_ok := alicorn.text_node_line_geometry(live, left_id, line)
		b, b_ok := alicorn.text_node_line_geometry(fresh, right_id, line)
		if a_ok != b_ok || (a_ok && a != b) { return false, "label line geometry differs" }
	}
	return true, ""
}

// matches_fresh mounts the same final model on a fresh runtime in the same
// authoring mode, so node and semantic identities are comparable, and compares
// every public projection. Returns a note naming the first difference.
matches_fresh :: proc(live: ^Harness, app: ^App) -> (ok: bool, note: string) {
	return matches_oracle(live, app, app.mode, true)
}

// matches_reference compares against the plain Root mode with identity
// removed. Regions give descendants a different identity scope, so only
// geometry, semantics content and resolved paint are comparable across modes.
matches_reference :: proc(live: ^Harness, app: ^App) -> (ok: bool, note: string) {
	return matches_oracle(live, app, .Root, false)
}

matches_oracle :: proc(live: ^Harness, app: ^App, oracle_mode: Mode, identity: bool) -> (ok: bool, note: string) {
	oracle_app := app_clone_for_oracle(app, oracle_mode)
	defer delete(oracle_app.rows)
	fresh: Harness
	if !harness_init(&fresh, &oracle_app) { return false, "oracle runtime could not initialize" }
	defer harness_destroy(&fresh)
	built, _ := describe_frame(&fresh, &oracle_app)
	if !built { return false, "oracle did not describe" }
	if _, settled := settle(&fresh, &oracle_app); !settled { return false, "oracle did not settle" }
	if ok, note = semantics_match(&live.rt, &fresh.rt, identity); !ok { return }
	live_count, live_hash := paint_hash(&live.rt, identity)
	fresh_count, fresh_hash := paint_hash(&fresh.rt, identity)
	if live_count != fresh_count || live_hash != fresh_hash {
		return false, fmt.tprintf("paint differs (%d commands %016x vs %d commands %016x)", live_count, live_hash, fresh_count, fresh_hash)
	}
	// Representative label geometry: stale text shows up here even if a
	// matching length keeps the paint hash equal.
	for index in 0..<app.count {
		if index % 7 != 0 && index != app.count-1 { continue }
		id := app.rows[index].id
		if ok, note = text_matches(&live.rt, &fresh.rt, alicorn.key_string(KEYS.label_text[id])); !ok {
			return false, fmt.tprintf("row %d: %s", id, note)
		}
	}
	return true, ""
}
