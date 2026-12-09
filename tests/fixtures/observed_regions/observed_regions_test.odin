#+build !js
package observed_regions

import "core:fmt"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"

// Issue #191 / #192 conformance. Every scenario is checked against the fresh
// Root-mode oracle; the seeded-bug tests prove which mistakes the ledger removes
// and which only the oracle can find.

ALL_MODES :: [?]Mode{.Root, .Region, .Hand, .Receipts, .Observed, .Broadcast}

hard_error_free :: proc(h: ^Harness) -> bool {
	inspection := alicorn.inspect(&h.rt)
	defer delete(inspection)
	return !strings.contains(inspection, "HARD ERROR:")
}

mount :: proc(t: ^testing.T, h: ^Harness, app: ^App) -> bool {
	if !harness_init(h, app) {
		testing.expect(t, false, "fixture runtime must initialize")
		return false
	}
	built, _ := describe_frame(h, app)
	testing.expect(t, built, "a fresh runtime describes its initial tree")
	passes, settled := settle(h, app)
	testing.expect(t, settled, "the fixture must reach idle")
	_ = passes
	return true
}

expect_current :: proc(t: ^testing.T, h: ^Harness, app: ^App, what: string) {
	_, settled := settle(h, app)
	testing.expect(t, settled, fmt.tprintf("%s: must settle within the bounded drain", what))
	ok, note := matches_fresh(h, app)
	testing.expect(t, ok, fmt.tprintf("%s [%s]: output differs from a fresh runtime: %s", what, mode_name(app.mode), note))
	// Every authoring mode must also agree with the bookkeeping-free Root mode
	// on content, geometry and resolved paint.
	ok, note = matches_reference(h, app)
	testing.expect(t, ok, fmt.tprintf("%s [%s]: output differs from the Root reference: %s", what, mode_name(app.mode), note))
	testing.expect(t, hard_error_free(h), fmt.tprintf("%s [%s]: no hard runtime error", what, mode_name(app.mode)))
}

@(test)
test_every_mode_matches_a_fresh_runtime_after_each_scenario :: proc(t: ^testing.T) {
	for mode in ALL_MODES {
		app: App
		app_init(&app, mode, 100)
		h: Harness
		if !mount(t, &h, &app) { continue }
		defer { harness_destroy(&h); app_destroy(&app) }

		set_label(&h, &app, 7, KEYS.edited_label[7])
		expect_current(t, &h, &app, "label change")
		set_label(&h, &app, 7, KEYS.edited_label[7])
		expect_current(t, &h, &app, "identical write")
		select_row(&h, &app, 42)
		expect_current(t, &h, &app, "selection 7 to 42")
		set_width(&h, &app, 11, 1)
		expect_current(t, &h, &app, "width change")
		apply_structure(&h, &app)
		expect_current(t, &h, &app, "reorder, insert and remove")
		select_row(&h, &app, 3)
		expect_current(t, &h, &app, "selection after the structure change")
		select_row(&h, &app, -1)
		expect_current(t, &h, &app, "bulk clear")
	}
}

@(test)
test_an_equal_write_schedules_no_work_in_every_filtering_mode :: proc(t: ^testing.T) {
	// Root has no filter (the application calls invalidate_root); the others
	// filter, by hand or in Observed.set.
	for mode in ALL_MODES {
		if mode == .Root { continue }
		app: App
		app_init(&app, mode, 100)
		h: Harness
		if !mount(t, &h, &app) { continue }
		defer { harness_destroy(&h); app_destroy(&app) }
		before := alicorn.frame_stats_snapshot(&h.rt)
		set_label(&h, &app, 7, app.rows[7].label.value)
		select_row(&h, &app, app.selection.selected)
		built, _ := describe_frame(&h, &app)
		testing.expect(t, !built, fmt.tprintf("[%s] an equal write must not build", mode_name(mode)))
		after := alicorn.frame_stats_snapshot(&h.rt)
		testing.expect_value(t, after.descriptions_emitted, before.descriptions_emitted)
	}
}

@(test)
test_ledger_modes_localize_a_label_change_and_keep_the_shell_current :: proc(t: ^testing.T) {
	for mode in ([?]Mode{.Receipts, .Observed}) {
		app: App
		app_init(&app, mode, 1000)
		h: Harness
		if !mount(t, &h, &app) { continue }
		defer { harness_destroy(&h); app_destroy(&app) }
		before := alicorn.frame_stats_snapshot(&h.rt)
		set_label(&h, &app, 7, KEYS.edited_label[7])
		expect_current(t, &h, &app, "label change")
		after := alicorn.frame_stats_snapshot(&h.rt)
		// One text node plus its enclosing regions' re-emission; all other rows
		// are skipped at region_begin.
		testing.expect(t, after.regions_skipped-before.regions_skipped >= 990, "unchanged rows are skipped, not re-described")
		testing.expect_value(t, h.ledger.counters.region_invalidations, u64(1))
		testing.expect_value(t, h.ledger.counters.ancestor_invalidations, u64(1)) // the shell the label is nested in
	}
}

@(test)
test_dynamic_dependencies_retire_and_dropped_regions_do_not_leak :: proc(t: ^testing.T) {
	app: App
	app_init(&app, .Observed, 100)
	h: Harness
	if !mount(t, &h, &app) { return }
	defer { harness_destroy(&h); app_destroy(&app) }
	// Per row: shell->selected, label->label, action->selected = 3 edges; the
	// root reads every row's width and the structure value = 100 + 1 edges.
	size := ledger_size(&h.ledger)
	testing.expect_value(t, size.regions, 300)
	testing.expect_value(t, size.subscriptions, 3*100+100+1)
	testing.expect_value(t, size.root_edges, 101)
	apply_structure(&h, &app) // reorder, insert one row, remove one row
	expect_current(t, &h, &app, "structure change")
	size = ledger_size(&h.ledger)
	testing.expect_value(t, size.regions, 300)
	testing.expect_value(t, size.subscriptions, 3*100+100+1)
	testing.expect(t, h.ledger.counters.regions_retired == 3, "the removed row retires its shell, label and action regions")
	testing.expect(t, h.ledger.counters.unsubscribes >= 3+1, "retired regions and the removed row's width edge are unsubscribed")
	// A write to the removed row's value must not reach a retired region.
	_ = h.ledger.counters.region_invalidations
	before := h.ledger.counters.region_invalidations
	removed := app.rows[app.count].label
	_ = set(&removed, "gone", &h.ledger)
	testing.expect_value(t, h.ledger.counters.region_invalidations, before)
	testing.expect(t, hard_error_free(&h), "no invalidation of an unknown region key")
}

// Mini app for dependency-shape tests: one region reads `flag`, then either
// `a` or `b`.
Mini :: struct {
	flag:   Observed(bool),
	a, b:   Observed(int),
	writer: bool, // write `a` during every description (non-converging writer)
	theme_id: alicorn.Style_Theme_ID,
}

mini_describe :: proc(ui: ^alicorn.UI, m: ^Mini, l: ^Ledger) {
	root := alicorn.container_begin_ex(ui, .Root, SITE_ROOT, label = "mini-root", style = alicorn.layout_style(.Column, width = -1, height = -1))
	if root == 0 { return }
	scope := region_begin(l, ui, "mini-region", style = alicorn.layout_style(.Row, width = 200, height = 24))
	if scope.id != 0 && !scope.reused {
		value := get(l, &m.a) if get(l, &m.flag) else get(l, &m.b)
		_ = alicorn.text_simple(ui, fmt.tprintf("v=%d", value), alicorn.key_string("mini-text"), alicorn.layout_style(.Row, height = 21), color = TEXT_COLOR)
	}
	region_end(l, ui, scope)
	if m.writer { _ = set(&m.a, m.a.value+1, l) }
	alicorn.container_end(ui)
}

mini_frame :: proc(h: ^Harness, m: ^Mini) -> (built, wants_pass: bool) {
	ui, build := alicorn.begin_frame(&h.rt)
	if !build { return false, false }
	ledger_begin_root(&h.ledger)
	mini_describe(&ui, m, &h.ledger)
	alicorn.end_frame(&ui)
	return true, ledger_end_root(&h.ledger)
}

mini_init :: proc(h: ^Harness) -> bool {
	scratch := App{theme = theme_variant()}
	return harness_init(h, &scratch)
}

@(test)
test_conditional_reads_refresh_subscriptions_atomically :: proc(t: ^testing.T) {
	m := Mini{flag = observed_make(true), a = observed_make(1), b = observed_make(2)}
	h: Harness
	if !mini_init(&h) { testing.fail_now(t) }
	defer harness_destroy(&h)
	_, _ = mini_frame(&h, &m)
	_, _ = mini_frame(&h, &m)
	size := ledger_size(&h.ledger)
	testing.expect_value(t, size.subscriptions, 2) // flag, a
	// b is not read: writing it schedules nothing.
	_ = set(&m.b, 20, &h.ledger)
	built, _ := mini_frame(&h, &m)
	testing.expect(t, !built, "an unread value must not rebuild the region")
	// Flip the branch: the edge moves from a to b atomically.
	_ = set(&m.flag, false, &h.ledger)
	built, _ = mini_frame(&h, &m)
	testing.expect(t, built, "the controlling value rebuilds the region")
	_, _ = mini_frame(&h, &m)
	size = ledger_size(&h.ledger)
	testing.expect_value(t, size.subscriptions, 2) // flag, b
	_ = set(&m.a, 99, &h.ledger)
	built, _ = mini_frame(&h, &m)
	testing.expect(t, !built, "the retired edge no longer invalidates")
	_ = set(&m.b, 21, &h.ledger)
	built, _ = mini_frame(&h, &m)
	testing.expect(t, built, "the new edge invalidates")
}

@(test)
test_a_writer_that_never_converges_is_rejected_after_a_bounded_number_of_passes :: proc(t: ^testing.T) {
	m := Mini{flag = observed_make(true), a = observed_make(1), b = observed_make(2), writer = true}
	h: Harness
	if !mini_init(&h) { testing.fail_now(t) }
	defer harness_destroy(&h)
	passes := 0
	for passes < 12 {
		built, _ := mini_frame(&h, &m)
		if !built { break }
		passes += 1
	}
	testing.expect(t, passes < 12, "the stabilization limit must end the loop")
	testing.expect(t, passes <= STABILIZATION_LIMIT+2, fmt.tprintf("passes=%d", passes))
	testing.expect(t, h.ledger.counters.rejected_unstable > 0, "the unstable writer is counted, not silently accepted")
	// Once the writer stops, the next write is honored again.
	m.writer = false
	_ = set(&m.a, 1000, &h.ledger)
	built, _ := mini_frame(&h, &m)
	testing.expect(t, built, "the ledger recovers after the writer stops")
}

@(test)
test_a_write_during_description_is_applied_after_the_pass :: proc(t: ^testing.T) {
	m := Mini{flag = observed_make(true), a = observed_make(1), b = observed_make(2)}
	h: Harness
	if !mini_init(&h) { testing.fail_now(t) }
	defer harness_destroy(&h)
	_, _ = mini_frame(&h, &m)
	// An action consumed mid-description writes `a` after the region that read
	// it was committed: the write must invalidate that region next pass.
	m.writer = true
	alicorn.invalidate_root(&h.rt, "the action ran")
	_, wants := mini_frame(&h, &m)
	testing.expect(t, wants, "a write after the subscribing region requests one corrective pass")
	m.writer = false
	built, _ := mini_frame(&h, &m)
	testing.expect(t, built, "the corrective pass rebuilds the subscribed region")
}

@(test)
test_a_value_read_by_two_windows_notifies_each_runtime_independently :: proc(t: ^testing.T) {
	app: App
	app_init(&app, .Observed, 100)
	defer app_destroy(&app)
	first, second: Harness
	if !mount(t, &first, &app) { return }
	defer harness_destroy(&first)
	// The second window mounts the same shared model.
	if !mount(t, &second, &app) { return }
	defer harness_destroy(&second)
	row := &app.rows[7]
	_ = set(&row.label, KEYS.edited_label[7], &first.ledger, &second.ledger)
	expect_current(t, &first, &app, "first window")
	expect_current(t, &second, &app, "second window")
	// A later write notifies only the window that is told about it. Revisions
	// are per ledger, never shared.
	_ = set(&row.label, "second edit", &first.ledger)
	_, _ = settle(&first, &app)
	testing.expect(t, first.ledger.regions[KEYS.label_region[7]].revision > second.ledger.regions[KEYS.label_region[7]].revision,
		"region revisions are independent per runtime")
	testing.expect(t, hard_error_free(&first) && hard_error_free(&second), "no runtime error in either window")
}

@(test)
test_a_foreign_thread_publish_is_rejected_not_queued :: proc(t: ^testing.T) {
	m := Mini{flag = observed_make(true), a = observed_make(1), b = observed_make(2)}
	h: Harness
	if !mini_init(&h) { testing.fail_now(t) }
	defer harness_destroy(&h)
	_, _ = mini_frame(&h, &m)
	h.ledger.owner_thread += 1 // pretend the UI thread is someone else
	changed := set(&m.a, 5, &h.ledger)
	testing.expect(t, changed, "the app-owned value still changes")
	testing.expect_value(t, h.ledger.counters.rejected_foreign_thread, u64(1))
	h.ledger.owner_thread -= 1
	built, _ := mini_frame(&h, &m)
	testing.expect(t, !built, "a rejected publish schedules nothing; the app must hand off to the UI thread")
}

// ---------------------------------------------------------------------------
// Seeded stale-value bugs. These must be detected by the oracle, never hidden.
// ---------------------------------------------------------------------------

stale_after_label_change :: proc(t: ^testing.T, mode: Mode, seed: Seeded_Bug) -> (stale: bool) {
	app: App
	app_init(&app, mode, 100)
	app.seed = seed
	h: Harness
	if !mount(t, &h, &app) { return false }
	defer { harness_destroy(&h); app_destroy(&app) }
	// A first, correct edit commits the dependency edges the bug will omit.
	set_label(&h, &app, 7, KEYS.edited_label[7])
	_, _ = settle(&h, &app)
	set_label(&h, &app, 7, "stale probe")
	_, _ = settle(&h, &app)
	ok, _ := matches_fresh(&h, &app)
	// A stale region is silent: the runtime reports nothing, which is why the
	// fresh-runtime oracle is the only thing that can find it.
	testing.expect(t, hard_error_free(&h), "a stale region raises no runtime diagnostic")
	return !ok
}

@(test)
test_the_oracle_catches_each_seeded_stale_value_bug :: proc(t: ^testing.T) {
	// Control: no bug, no staleness.
	for mode in ALL_MODES { testing.expect(t, !stale_after_label_change(t, mode, .None), mode_name(mode)) }
	// Forgetting to publish / invalidate is stale in every strategy: the ledger
	// cannot see a write that no one reported.
	for mode in ALL_MODES {
		testing.expect(t, stale_after_label_change(t, mode, .Forgot_Publish), fmt.tprintf("[%s] forgot publish must be caught", mode_name(mode)))
	}
	// A raw field read in place of get()/declare() is invisible to the ledger.
	for mode in ([?]Mode{.Receipts, .Observed}) {
		testing.expect(t, stale_after_label_change(t, mode, .Raw_Label_Read), fmt.tprintf("[%s] raw read must be caught", mode_name(mode)))
	}
	// The nested-region edge is a hand-bookkeeping bug the ledger removes by
	// clearing ancestors itself; Hand has it, the ledger modes cannot.
	testing.expect(t, stale_after_label_change(t, .Hand, .Skip_Ancestor_Clear), "hand: a forgotten ancestor clear is stale")
}

// ---------------------------------------------------------------------------
// Issue #192: keyed selection frontiers.
// ---------------------------------------------------------------------------

emitted_by_selection :: proc(t: ^testing.T, mode: Mode, n: int) -> (emitted: u64, invalidated: u64) {
	app: App
	app_init(&app, mode, n)
	h: Harness
	if !mount(t, &h, &app) { return }
	defer { harness_destroy(&h); app_destroy(&app) }
	before := alicorn.frame_stats_snapshot(&h.rt)
	invalidations := h.ledger.counters.region_invalidations+h.ledger.counters.ancestor_invalidations
	select_row(&h, &app, 42)
	expect_current(t, &h, &app, "selection")
	after := alicorn.frame_stats_snapshot(&h.rt)
	return after.descriptions_emitted-before.descriptions_emitted, h.ledger.counters.region_invalidations+h.ledger.counters.ancestor_invalidations-invalidations
}

@(test)
test_selection_receipts_invalidate_two_keys_while_broadcast_invalidates_every_row :: proc(t: ^testing.T) {
	n := 500
	_, receipts := emitted_by_selection(t, .Receipts, n)
	_, broadcast := emitted_by_selection(t, .Broadcast, n)
	_, observed := emitted_by_selection(t, .Observed, n)
	// Old and new key each own two subscribed regions (shell, action).
	testing.expect_value(t, receipts, u64(4))
	testing.expect_value(t, observed, u64(4))
	// Every row's shell and action subscribed to the single shared value.
	testing.expect_value(t, broadcast, u64(2*n))
}

@(test)
test_selection_state_survives_insert_remove_reorder_in_the_keyed_modes :: proc(t: ^testing.T) {
	for mode in ([?]Mode{.Hand, .Receipts, .Observed}) {
		app: App
		app_init(&app, mode, 100)
		h: Harness
		if !mount(t, &h, &app) { continue }
		defer { harness_destroy(&h); app_destroy(&app) }
		select_row(&h, &app, 4) // inside the range the structure change touches
		expect_current(t, &h, &app, "select")
		apply_structure(&h, &app)
		expect_current(t, &h, &app, "structure change with an active selection")
		select_row(&h, &app, 5)
		expect_current(t, &h, &app, "reselect a moved row")
	}
}

virtual_expect_current :: proc(t: ^testing.T, h: ^Harness, v: ^Virtual_App, offset: f32, what: string) {
	testing.expect(t, virtual_settle(h, v), what)
	ok, note := virtual_matches_fresh(h, v, offset)
	testing.expect(t, ok, fmt.tprintf("%s [%s]: %s", what, mode_name(v.mode), note))
	testing.expect(t, hard_error_free(h), what)
}

@(test)
test_virtual_selection_keys_need_no_realization_for_receipts :: proc(t: ^testing.T) {
	for mode in ([?]Mode{.Root, .Hand, .Receipts}) {
		v: Virtual_App
		virtual_init(&v, mode)
		h: Harness
		if !virtual_harness_init(&h, &v) { continue }
		defer { harness_destroy(&h); virtual_destroy(&v) }
		testing.expect(t, virtual_describe_frame(&h, &v), "mount")
		virtual_expect_current(t, &h, &v, 0, "mount")
		// Visible old and new keys.
		virtual_select(&h, &v, 8)
		virtual_expect_current(t, &h, &v, 0, "select a realized row")
		// Move to a far, unrealized key: the old, realized row is rebuilt.
		virtual_select(&h, &v, 70_000)
		virtual_expect_current(t, &h, &v, 0, "select an unrealized row")
		// Both the old and the new key are now unrealized: receipts schedule no
		// description at all.
		before := alicorn.frame_stats_snapshot(&h.rt)
		virtual_select(&h, &v, 71_000)
		if mode != .Root {
			testing.expect(t, !virtual_describe_frame(&h, &v), fmt.tprintf("[%s] unrealized-to-unrealized selection must not build", mode_name(mode)))
		}
		virtual_expect_current(t, &h, &v, 0, "select between unrealized rows")
		after := alicorn.frame_stats_snapshot(&h.rt)
		if mode != .Root {
			testing.expect_value(t, after.descriptions_emitted-before.descriptions_emitted, u64(0))
		}
		if mode == .Receipts {
			testing.expect_value(t, ledger_size(&h.ledger).regions, v.last-v.first)
		}
		// Scroll to the selected row: the receipt kept its meaning because
		// selection_is reads the app-owned selected key when a row is described.
		_ = alicorn.scroll_region_set_offset(&h.rt, v.scroll_id, f32(70_000)*VIRTUAL_ROW_HEIGHT, "scroll to the selected row")
		virtual_expect_current(t, &h, &v, f32(70_000)*VIRTUAL_ROW_HEIGHT, "scroll to the selection")
		if mode == .Receipts {
			testing.expect_value(t, ledger_size(&h.ledger).regions, v.last-v.first)
		}
		// Bulk clear.
		virtual_select(&h, &v, -1)
		virtual_expect_current(t, &h, &v, f32(70_000)*VIRTUAL_ROW_HEIGHT, "clear selection")
	}
}
