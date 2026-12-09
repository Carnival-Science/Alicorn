// Issue #192 virtual leg: a 100,000-row virtualized list with a single
// selection, realized rows only. The point is metadata per *logical* item: a
// hand-kept revision table costs O(logical rows), receipts cost O(realized
// rows), and a selected key that is not realized is a silent no-op for receipts
// but needs an explicit realization check for hand revisions.
package observed_regions

import "core:fmt"
import alicorn "alicorn:runtime"

VIRTUAL_COUNT :: 100_000
VIRTUAL_ROW_HEIGHT :: f32(20)
VIRTUAL_VIEWPORT_HEIGHT :: f32(400)
VIRTUAL_WIDTH :: f32(640)

Virtual_App :: struct {
	mode:      Mode, // Root, Hand or Receipts
	selection: Selection,
	revs:      []u64, // Hand: one revision per logical row
	first:     int,   // last described realized range, kept by the app (Hand)
	last:      int,
	theme_id:  alicorn.Style_Theme_ID,
	scroll_id: alicorn.Node_ID,
}

virtual_init :: proc(v: ^Virtual_App, mode: Mode) {
	v^ = Virtual_App{mode = mode}
	v.selection.selected = 3
	if mode == .Hand {
		v.revs = make([]u64, VIRTUAL_COUNT)
		for index in 0..<VIRTUAL_COUNT { v.revs[index] = 1 }
	}
}

virtual_destroy :: proc(v: ^Virtual_App) {
	delete(v.revs)
	v^ = {}
}

virtual_row_key :: proc(index: int) -> string {
	return fmt.tprintf("vrow-%06d", index)
}

emit_virtual_contents :: proc(ui: ^alicorn.UI, index: int, selected: bool) {
	key := virtual_row_key(index)
	bg_key := fmt.tprintf("%s-bg", key)
	label_key := fmt.tprintf("%s-label", key)
	button_key := fmt.tprintf("%s-button", key)
	bg := alicorn.layout_style(.Row, width = -1, height = VIRTUAL_ROW_HEIGHT, padding = ROW_PADDING, grow = 1)
	inner := alicorn.layout_style(.Row, width = LABEL_WIDTH, height = ROW_INNER_HEIGHT)
	btn := alicorn.layout_style(.Row, width = BUTTON_WIDTH, height = ROW_INNER_HEIGHT)
	_ = alicorn.surface_begin(ui, bg_role(selected), key = alicorn.key_string(bg_key), style = bg, label = "virtual-row-bg")
	_ = alicorn.text_simple(ui, fmt.tprintf("item %06d", index), alicorn.key_string(label_key), inner,
		text_style = alicorn.Text_Style{overflow = .Ellipsis}, color = TEXT_COLOR)
	_ = alicorn.semantic_static_text(ui)
	_ = alicorn.button(ui, "run", alicorn.key_string(button_key), btn, state = alicorn.Button_State{selected = selected})
	alicorn.surface_end(ui)
}

describe_virtual_row :: proc(ui: ^alicorn.UI, v: ^Virtual_App, l: ^Ledger, index: int) {
	key := virtual_row_key(index)
	root_style := alicorn.layout_style(.Row, width = VIRTUAL_WIDTH, height = VIRTUAL_ROW_HEIGHT)
	switch v.mode {
	case .Root, .Region, .Broadcast, .Observed:
		root := alicorn.container_begin_simple(ui, .Container, label = key, key = alicorn.key_string(key), style = root_style, color = alicorn.DEFAULT_COLOR)
		if root == 0 { return }
		emit_virtual_contents(ui, index, v.selection.selected == i64(index))
		alicorn.container_end(ui)
	case .Hand:
		id, reused := alicorn.region_begin(ui, key, v.revs[index], style = root_style) // bk:hand
		if id == 0 { return }
		if !reused { emit_virtual_contents(ui, index, v.selection.selected == i64(index)) }
		alicorn.region_end(ui, id, reused, 0)
	case .Receipts:
		scope := region_begin(l, ui, key, style = root_style)
		if scope.id == 0 { return }
		if !scope.reused { emit_virtual_contents(ui, index, selection_is(l, &v.selection, i64(index))) } // bk:receipts
		region_end(l, ui, scope)
	}
}

describe_virtual :: proc(ui: ^alicorn.UI, v: ^Virtual_App, l: ^Ledger) -> alicorn.Virtual_List_Handle {
	root := alicorn.container_begin_ex(ui, .Root, SITE_ROOT, label = "observed-regions-virtual", style = alicorn.layout_style(.Column, width = -1, height = -1))
	handle: alicorn.Virtual_List_Handle
	if root == 0 { return handle }
	scope := alicorn.style_environment_push(ui, alicorn.Style_Environment{theme = v.theme_id})
	handle = alicorn.virtual_list_begin(ui, VIRTUAL_COUNT, VIRTUAL_ROW_HEIGHT,
		key = alicorn.key_string("observed-regions-virtual-list"),
		style = alicorn.layout_style(.Column, width = VIRTUAL_WIDTH, height = VIRTUAL_VIEWPORT_HEIGHT),
		content_width = VIRTUAL_WIDTH, line_width = VIRTUAL_ROW_HEIGHT, label = "observed-regions-virtual-list")
	if handle.scroll.id != 0 {
		v.first, v.last = handle.first, handle.last
		v.scroll_id = handle.scroll.id
		for index in handle.first..<handle.last { describe_virtual_row(ui, v, l, index) }
		alicorn.virtual_list_end(ui, handle)
	}
	alicorn.style_environment_pop(ui, scope)
	alicorn.container_end(ui)
	return handle
}

virtual_harness_init :: proc(h: ^Harness, v: ^Virtual_App, ledger_allocator := context.allocator) -> bool {
	scratch := App{theme = theme_variant()}
	if !harness_init(h, &scratch, ledger_allocator) { return false }
	v.theme_id = scratch.theme_id
	return true
}

virtual_describe_frame :: proc(h: ^Harness, v: ^Virtual_App) -> bool {
	ui, build := alicorn.begin_frame(&h.rt)
	if !build { return false }
	if uses_ledger(v.mode) { ledger_begin_root(&h.ledger) }
	_ = describe_virtual(&ui, v, &h.ledger)
	alicorn.end_frame(&ui)
	if uses_ledger(v.mode) { _ = ledger_end_root(&h.ledger) }
	return true
}

virtual_settle :: proc(h: ^Harness, v: ^Virtual_App, limit := 8) -> bool {
	for _ in 0..<limit {
		if !virtual_describe_frame(h, v) { return true }
	}
	return false
}

virtual_select :: proc(h: ^Harness, v: ^Virtual_App, id: i64) {
	old := v.selection.selected
	if old == id && v.mode != .Root { return }
	switch v.mode {
	case .Root, .Region, .Broadcast, .Observed:
		v.selection.selected = id
		alicorn.invalidate_root(&h.rt, "selection changed")
	case .Hand:
		v.selection.selected = id
		for key in ([2]i64{old, id}) { // bk:hand
			if key < 0 { continue } // bk:hand
			v.revs[key] += 1 // bk:hand
			// invalidate_region rejects a key that was never described, so the
			// application must know which rows are realized.
			if int(key) >= v.first && int(key) < v.last { // bk:hand
				alicorn.invalidate_region(&h.rt, virtual_row_key(int(key)), v.revs[key]) // bk:hand
			}
		}
	case .Receipts:
		_ = selection_set(&v.selection, id, &h.ledger) // bk:receipts
	}
}

virtual_matches_fresh :: proc(live: ^Harness, v: ^Virtual_App, offset: f32) -> (ok: bool, note: string) {
	oracle := v^
	oracle.mode = .Root
	oracle.revs = nil
	identity := false // regions scope descendant identity; compare content, geometry and paint
	fresh: Harness
	if !virtual_harness_init(&fresh, &oracle) { return false, "oracle runtime could not initialize" }
	defer harness_destroy(&fresh)
	if !virtual_describe_frame(&fresh, &oracle) { return false, "oracle did not describe" }
	if offset != 0 {
		_ = alicorn.scroll_region_set_offset(&fresh.rt, oracle.scroll_id, offset, "oracle scroll")
	}
	if !virtual_settle(&fresh, &oracle) { return false, "oracle did not settle" }
	if ok, note = semantics_match(&live.rt, &fresh.rt, identity); !ok { return }
	live_count, live_hash := paint_hash(&live.rt, identity)
	fresh_count, fresh_hash := paint_hash(&fresh.rt, identity)
	if live_count != fresh_count || live_hash != fresh_hash {
		return false, fmt.tprintf("virtual paint differs (%d %016x vs %d %016x)", live_count, live_hash, fresh_count, fresh_hash)
	}
	return true, ""
}
