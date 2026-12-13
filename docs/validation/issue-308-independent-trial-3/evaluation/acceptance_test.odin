#+build !js
package main

// Frozen before either author started. Assertions target the maintained brief.
// Each submission supplies an adapter with: trial_new_app, trial_open_app,
// trial_complete_archive and trial_release_app. Adapters wire the callbacks the
// submission passes to ui.run and contain no assertions.

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"

H :: testui.Test_Handle(App)
PIECES :: [5]string{"Moon jar", "Wall tiles", "Celadon bowl", "Tea set", "Tall vase"}

open_trial :: proc(t: ^testing.T, app: ^App, width := 900, height := 820, text_scale: f32 = 1) -> (h: H, ok: bool) {
	status: testui.Status
	h, status = trial_open_app(app, width, height)
	if !testing.expectf(t, status == .Ok, "open: %v %s", status, testui.hard_error_text(&h)) { return h, false }
	if text_scale != 1 {
		_ = alicorn.style_root_accessibility_observation_set(h.runtime, {text_scale=text_scale, text_scale_known=true})
		status = testui.refresh(&h)
		if !testing.expectf(t, status == .Ok, "scale: %v %s", status, testui.hard_error_text(&h)) { return h, false }
	}
	return h, true
}

find :: proc(h: ^H, role: alicorn.Semantic_Role, name := "") -> testui.Find_Result {
	return testui.find(h, {role=role, match_role=true, name=name, match_name=name != ""})
}

must :: proc(t: ^testing.T, h: ^H, role: alicorn.Semantic_Role, name := "", loc := #caller_location) -> (testui.Find_Result, bool) {
	r := find(h, role, name)
	return r, testing.expectf(t, r.match == .Unique, "expected one %v %q, got %v %s", role, name, r.match, testui.last_turn_diagnostic(h), loc=loc)
}

inside :: proc(e: ^testui.Element, w, h: f32) -> bool {
	b := e.bounds
	return e.has_bounds && b.x >= -0.5 && b.y >= -0.5 && b.x+b.w <= w+0.5 && b.y+b.h <= h+0.5
}

// reach scrolls the way a user would, from several points in the window, until
// the control is wholly inside the viewport and is what a pointer would hit.
reach :: proc(t: ^testing.T, h: ^H, role: alicorn.Semantic_Role, name: string, w, hh: f32, loc := #caller_location) -> bool {
	for y_fraction in ([5]f32{0.5, 0.7, 0.35, 0.85, 0.2}) {
		for delta in ([2]f32{-60, 60}) {
			for _ in 0..<60 {
				r := find(h, role, name)
				done := r.match == .Unique && inside(&r.element, w, hh) && hit(h, &r.element)
				testui.destroy_find_result(&r)
				if done { return true }
				_ = testui.step(h, {kind=.Scroll, scroll={x=w*0.5, y=hh*y_fraction, delta_y=delta}})
			}
		}
	}
	return testing.expectf(t, false, "%v %q cannot be reached at %vx%v", role, name, w, hh, loc=loc)
}

hit :: proc(h: ^H, e: ^testui.Element) -> bool {
	_ = testui.step(h, {kind=.Pointer, pointer={kind=.Move, x=e.bounds.x+e.bounds.w*0.5, y=e.bounds.y+e.bounds.h*0.5}})
	node := testui.last_turn(h).pointer_target
	for node != 0 {
		if node == e.visual_node { return true }
		info, ok := alicorn.node_info(h.runtime, node)
		if !ok { return false }
		node = info.parent
	}
	return false
}

click :: proc(t: ^testing.T, h: ^H, role: alicorn.Semantic_Role, name: string, loc := #caller_location) -> bool {
	r, ok := must(t, h, role, name, loc)
	defer testui.destroy_find_result(&r)
	if !ok { return false }
	status := testui.click(h, &r.element)
	return testing.expectf(t, status == .Ok, "click %q: %v %s", name, status, testui.last_turn_diagnostic(h), loc=loc)
}

key :: proc(t: ^testing.T, h: ^H, k: testui.Key, loc := #caller_location) -> bool {
	status := testui.step(h, {kind=.Key, key=k})
	return testing.expectf(t, status == .Ok, "key %v: %v %s", k, status, testui.last_turn_diagnostic(h), loc=loc)
}

readable :: proc(t: ^testing.T, h: ^H, text: string, loc := #caller_location) -> bool {
	r := testui.find_text(h, text)
	defer testui.destroy_find_result(&r)
	if !testing.expect(t, r.match == .Unique, testui.text_diagnostic(h, text, testui.expect_text(h, text)), loc=loc) { return false }
	v := testui.expect_visible_text(h, &r.element, text)
	return testing.expectf(t, v.ok, "%q: %s", text, testui.visible_text_diagnostic(v), loc=loc)
}

absent :: proc(t: ^testing.T, h: ^H, role: alicorn.Semantic_Role, name := "", loc := #caller_location) -> bool {
	r := find(h, role, name)
	defer testui.destroy_find_result(&r)
	return testing.expectf(t, r.match == .None, "%v %q should be gone", role, name, loc=loc)
}

// The Cone options may be buttons, radio buttons, tabs or list options; what
// matters is the name and a selected or checked state. Presentation marks before
// or after the name are allowed.
cone :: proc(t: ^testing.T, h: ^H, name: string, loc := #caller_location) -> (id: alicorn.Node_ID, selected, ok: bool) {
	s := alicorn.semantic_snapshot(h.runtime)
	defer alicorn.semantic_snapshot_destroy(&s)
	count := 0
	for n in s.nodes {
		if n.role != .Button && n.role != .Radio_Button && n.role != .Tab && n.role != .List_Box_Option { continue }
		label := strings.trim(n.label, " ✓●○•")
		if label != name { continue }
		count += 1
		id = n.visual_node
		selected = .Selected in n.states || .Checked in n.states
	}
	ok = testing.expectf(t, count == 1, "expected one Cone option %q, got %d", name, count, loc=loc)
	return
}

expect_cone :: proc(t: ^testing.T, h: ^H, name: string, loc := #caller_location) {
	for option in ([3]string{"Low", "Mid", "High"}) {
		_, selected, ok := cone(t, h, option, loc)
		if ok { testing.expectf(t, selected == (option == name), "Cone %q selected=%v while %q is expected", option, selected, name, loc=loc) }
	}
}

order_is :: proc(t: ^testing.T, h: ^H, names: []string, loc := #caller_location) {
	previous := -1
	for name in names {
		r, ok := must(t, h, .Checkbox, name, loc)
		if ok {
			testing.expectf(t, int(r.element.tree_order) > previous, "%q is out of order", name, loc=loc)
			previous = int(r.element.tree_order)
		}
		testui.destroy_find_result(&r)
	}
}

glazed :: proc(t: ^testing.T, h: ^H, name: string, loc := #caller_location) -> bool {
	r, _ := must(t, h, .Checkbox, name, loc)
	defer testui.destroy_find_result(&r)
	return .Checked in r.element.states
}

@(test)
trial_queue_state_and_identity_follow_the_piece :: proc(t: ^testing.T) {
	app: App
	trial_new_app(&app)
	h, ok := open_trial(t, &app)
	defer trial_release_app(&h, &app)
	if !ok { return }
	order_is(t, &h, {"Moon jar", "Wall tiles", "Celadon bowl", "Tea set", "Tall vase"})
	ids: [5]alicorn.Node_ID
	for name, i in PIECES {
		testing.expectf(t, glazed(t, &h, name) == (name == "Moon jar" || name == "Tea set"), "%q glazed default", name)
		r := find(&h, .Checkbox, name)
		ids[i] = r.element.visual_node
		testui.destroy_find_result(&r)
	}
	if !reach(t, &h, .Checkbox, "Celadon bowl", 900, 820) || !click(t, &h, .Checkbox, "Celadon bowl") { return }
	if !reach(t, &h, .Button, "Move Celadon bowl up", 900, 820) || !click(t, &h, .Button, "Move Celadon bowl up") { return }
	if !reach(t, &h, .Button, "Move Celadon bowl up", 900, 820) || !click(t, &h, .Button, "Move Celadon bowl up") { return }
	order_is(t, &h, {"Celadon bowl", "Moon jar", "Wall tiles", "Tea set", "Tall vase"})
	for name, i in PIECES {
		testing.expectf(t, glazed(t, &h, name) == (name != "Wall tiles" && name != "Tall vase"), "%q keeps its own state", name)
		r := find(&h, .Checkbox, name)
		testing.expectf(t, ids[i] != 0 && r.element.visual_node == ids[i], "%q keeps its retained identity", name)
		testui.destroy_find_result(&r)
	}
}

@(test)
trial_potter_field_takes_composed_text :: proc(t: ^testing.T) {
	app: App
	trial_new_app(&app)
	h, ok := open_trial(t, &app)
	defer trial_release_app(&h, &app)
	if !ok || !reach(t, &h, .Text_Field, "Potter", 900, 820) { return }
	r, found := must(t, &h, .Text_Field, "Potter")
	testing.expect_value(t, r.element.value, "Ana Müller — Studio 2")
	clicked := found && testui.click(&h, &r.element) == .Ok
	testui.destroy_find_result(&r)
	if !testing.expect(t, clicked) || !key(t, &h, .Select_All) { return }
	testing.expect_value(t, testui.step(&h, {kind=.Text_Preedit, text="陶", composition_length_char=1}), testui.Status.Ok)
	testing.expect_value(t, testui.step(&h, {kind=.Text_Commit, text="陶芸 Studio"}), testui.Status.Ok)
	r, _ = must(t, &h, .Text_Field, "Potter")
	testing.expect_value(t, r.element.value, "陶芸 Studio")
	testui.destroy_find_result(&r)
}

@(test)
trial_row_menu_targets_its_piece_and_restores_focus :: proc(t: ^testing.T) {
	app: App
	trial_new_app(&app)
	h, ok := open_trial(t, &app)
	defer trial_release_app(&h, &app)
	if !ok || !readable(t, &h, "Priority: none") { return }
	for name in ([2]string{"Tea set", "Wall tiles"}) {
		opener := strings.concatenate({"Options for ", name}, context.temp_allocator)
		if !reach(t, &h, .Button, opener, 900, 820) || !click(t, &h, .Button, opener) { return }
		menu, has_menu := must(t, &h, .Menu)
		testui.destroy_find_result(&menu)
		if !has_menu || !key(t, &h, .Escape) { return }
		absent(t, &h, .Menu)
		r := find(&h, .Button, opener)
		testing.expectf(t, r.match == .Unique && alicorn.focused_node(h.runtime) == r.element.visual_node, "Escape returns focus to %q", opener)
		testui.destroy_find_result(&r)
		if !click(t, &h, .Button, opener) || !click(t, &h, .Menu_Item, "Mark as priority") { return }
		absent(t, &h, .Menu)
		if !readable(t, &h, strings.concatenate({"Priority: ", name}, context.temp_allocator)) { return }
	}
}

@(test)
trial_removal_confirms_and_undo_restores_the_piece :: proc(t: ^testing.T) {
	app: App
	trial_new_app(&app)
	h, ok := open_trial(t, &app)
	defer trial_release_app(&h, &app)
	if !ok { return }
	absent(t, &h, .Button, "Undo remove")
	opener := "Options for Tea set"
	remove := "Remove piece…"
	if !reach(t, &h, .Button, opener, 900, 820) || !click(t, &h, .Button, opener) || !click(t, &h, .Menu_Item, remove) { return }
	dialog, has_dialog := must(t, &h, .Dialog)
	testui.destroy_find_result(&dialog)
	if !has_dialog || !key(t, &h, .Escape) { return }
	absent(t, &h, .Dialog)
	r := find(&h, .Button, opener)
	testing.expect(t, r.match == .Unique && alicorn.focused_node(h.runtime) == r.element.visual_node, "Escape returns focus from the dialog to its opener")
	testui.destroy_find_result(&r)
	order_is(t, &h, {"Moon jar", "Wall tiles", "Celadon bowl", "Tea set", "Tall vase"})

	if !click(t, &h, .Button, opener) || !click(t, &h, .Menu_Item, remove) || !click(t, &h, .Button, "Remove") { return }
	absent(t, &h, .Dialog)
	absent(t, &h, .Checkbox, "Tea set")
	order_is(t, &h, {"Moon jar", "Wall tiles", "Celadon bowl", "Tall vase"})
	if !reach(t, &h, .Button, "Undo remove", 900, 820) || !click(t, &h, .Button, "Undo remove") { return }
	order_is(t, &h, {"Moon jar", "Wall tiles", "Celadon bowl", "Tea set", "Tall vase"})
	testing.expect(t, glazed(t, &h, "Tea set"), "undo restores the glazed state")
	absent(t, &h, .Button, "Undo remove")
}

@(test)
trial_cone_keyboard_works_from_any_option :: proc(t: ^testing.T) {
	app: App
	trial_new_app(&app)
	h, ok := open_trial(t, &app)
	defer trial_release_app(&h, &app)
	if !ok { return }
	expect_cone(t, &h, "Mid")
	mid, _, found := cone(t, &h, "Mid")
	if !found || !testing.expect(t, alicorn.focus(h.runtime, mid), "the Mid option accepts keyboard focus") { return }
	if !key(t, &h, .End) { return }
	expect_cone(t, &h, "High")
	if !key(t, &h, .Home) { return }
	expect_cone(t, &h, "Low")
	// Roving controls may have moved focus; leave with Tab until outside.
	options: [3]alicorn.Node_ID
	for name, i in ([3]string{"Low", "Mid", "High"}) { options[i], _, _ = cone(t, &h, name) }
	left := false
	for _ in 0..<4 {
		if !key(t, &h, .Tab) { return }
		focused := alicorn.focused_node(h.runtime)
		if focused != options[0] && focused != options[1] && focused != options[2] { left = true; break }
	}
	testing.expect(t, left, "Tab leaves the Cone control")
	if !key(t, &h, .End) { return }
	expect_cone(t, &h, "Low")
}

@(test)
trial_archive_arrives_later_stays_bounded_and_settles :: proc(t: ^testing.T) {
	app: App
	trial_new_app(&app)
	h, ok := open_trial(t, &app)
	defer trial_release_app(&h, &app)
	if !ok { return }
	testing.expect(t, !testui.expect_text(&h, "Archive ready: 2500 firings").ok, "the window is usable before the archive is ready")
	trial_complete_archive(t, &h, &app)
	if !readable(t, &h, "Archive ready: 2500 firings") { return }
	s := alicorn.semantic_snapshot(h.runtime)
	rows := 0
	for n in s.nodes {
		if strings.has_prefix(n.value, "Firing 0") || strings.has_prefix(n.label, "Firing 0") { rows += 1 }
	}
	alicorn.semantic_snapshot_destroy(&s)
	testing.expectf(t, rows > 0 && rows < 120, "realized archive nodes: %d", rows)
	_ = testui.advance_time(&h, 2_000_000_000)
	work := testui.last_turn(&h).work
	testing.expect(t, work.descriptions_emitted == 0 && work.layout_nodes_visited == 0 && work.paint_nodes_visited == 0, "a settled app does no work")
}

@(test)
trial_compact_window_at_large_text_stays_usable :: proc(t: ^testing.T) {
	W, HH :: f32(400), f32(560)
	app: App
	trial_new_app(&app)
	h, ok := open_trial(t, &app, 400, 560, 1.5)
	defer trial_release_app(&h, &app)
	if !ok { return }
	trial_complete_archive(t, &h, &app)
	readable(t, &h, "Priority: none")
	readable(t, &h, "Archive ready: 2500 firings")
	readable(t, &h, "The kiln is free tonight")
	reach(t, &h, .Text_Field, "Potter", W, HH)
	for name in PIECES {
		reach(t, &h, .Checkbox, name, W, HH)
		reach(t, &h, .Button, strings.concatenate({"Options for ", name}, context.temp_allocator), W, HH)
	}
	for name in ([3]string{"Low", "Mid", "High"}) {
		id, _, found := cone(t, &h, name)
		if !found { continue }
		info, has_info := alicorn.node_info(h.runtime, id)
		testing.expectf(t, has_info && info.bounds.x >= -0.5 && info.bounds.x+info.bounds.w <= W+0.5, "Cone %q fits the compact width: %v", name, info.bounds)
	}
	opener := "Options for Tall vase"
	if !reach(t, &h, .Button, opener, W, HH) || !click(t, &h, .Button, opener) { return }
	for item in ([2]string{"Mark as priority", "Remove piece…"}) {
		r, has_item := must(t, &h, .Menu_Item, item)
		if has_item { testing.expectf(t, inside(&r.element, W, HH), "menu item %q fits: %v", item, r.element.bounds) }
		testui.destroy_find_result(&r)
	}
	if !click(t, &h, .Menu_Item, "Remove piece…") { return }
	for button in ([2]string{"Cancel", "Remove"}) {
		r, has_button := must(t, &h, .Button, button)
		if has_button { testing.expectf(t, inside(&r.element, W, HH), "dialog button %q fits: %v", button, r.element.bounds) }
		testui.destroy_find_result(&r)
	}
	readable(t, &h, "Priority: none")
}
