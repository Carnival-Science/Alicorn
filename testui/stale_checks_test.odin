package testui

import "core:strings"
import "core:testing"
import "core:time"
import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Stale_App :: struct {
	results: int,
	pending: int,
	invalidates: bool,
	region_revision: u64,
	bump_revision: bool,
	rows: [dynamic]string,
	hint: string,
	descriptions: int,
	selected: bool,
}

stale_app_render :: proc(app: ^Stale_App, ctx: ^ui.UI) {
	app.descriptions += 1
	if ui.column(ctx, key="search", padding=16, gap=8) {
		ui.text(ctx, fmt.tprintf("%d results", app.results), key="result-count")
		if ui.button(ctx, "Search again", key="again") { app.results += 1 }
	}
}

stale_app_wake :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Stale_App)state
	app.results = app.pending
	if app.invalidates { alicorn.invalidate_root(rt, "results adopted") }
}

@(test)
test_stale_check_reports_a_wake_that_forgot_to_invalidate :: proc(t: ^testing.T) {
	app := Stale_App{results=12, pending=19}
	h, status := open_host(&app, stale_app_render, on_wake=stale_app_wake, wake_update_policy=.Explicit, check_stale=true)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }

	testing.expect_value(t, wake(&h), Status.Stale_Description)
	text := stale_text(&h)
	for part in ([]string{"after: application wake", "search/result-count", `retained Text: "12 results"`,
	                      `fresh Text:    "19 results"`, "stale_checks_test.odin"}) {
		testing.expectf(t, strings.contains(text, part), "the report must contain %q:\n%s", part, text)
	}
	testing.expect_value(t, last_turn(&h).descriptions, 0)
	// The check repaired the screen, so the same fault is reported once.
	testing.expect_value(t, check_stale(&h), Status.Ok)

	app.pending, app.invalidates = 23, true
	testing.expect_value(t, wake(&h), Status.Ok)
}

@(test)
test_stale_check_passes_an_ordinary_application :: proc(t: ^testing.T) {
	app := Stale_App{results=12, pending=19}
	h, status := open_host(&app, stale_app_render, on_wake=stale_app_wake, check_stale=true)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	testing.expect_value(t, wake(&h), Status.Ok)
	button := find(&h, Query{role=.Button, name="Search again", match_role=true, match_name=true})
	defer destroy_find_result(&button)
	testing.expect_value(t, click(&h, &button.element), Status.Ok)
	testing.expect_value(t, app.results, 20)
	testing.expect(t, expect_text(&h, "20 results").ok, "the click is on screen")
}

// The text is described before the button that changes it, so without the
// corrective description the screen keeps the old count.
@(test)
test_stale_check_reports_an_uncorrected_click :: proc(t: ^testing.T) {
	app := Stale_App{results=1}
	h, status := open_host(&app, stale_app_render, interaction_update_policy=.Explicit, check_stale=true)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	button := find(&h, Query{role=.Button, name="Search again", match_role=true, match_name=true})
	defer destroy_find_result(&button)
	testing.expect_value(t, click(&h, &button.element), Status.Stale_Description)
	testing.expect_value(t, app.results, 2)
	testing.expectf(t, strings.contains(stale_text(&h), `retained Text: "1 results"`), "report: %s", stale_text(&h))
}

stale_region_render :: proc(app: ^Stale_App, ctx: ^ui.UI) {
	if ui.column(ctx, key="sidebar") {
		id, reused := alicorn.region_begin(ctx, "file-tree", app.region_revision)
		if id != 0 && !reused {
			for row, index in app.rows { ui.text(ctx, row, key=alicorn.key_u64(u64(index))) }
			alicorn.region_end(ctx, id, false, 0)
		}
	}
}

@(test)
test_stale_check_reports_a_region_whose_revision_did_not_move :: proc(t: ^testing.T) {
	app := Stale_App{region_revision=417}
	defer delete(app.rows)
	append(&app.rows, "README.md")
	h, status := open(&app, stale_region_render, check_stale=true)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }

	app.rows[0] = "GUIDE.md"
	append(&app.rows, "main.odin")
	// A root invalidation does not help: the region is reused.
	testing.expect_value(t, refresh(&h), Status.Stale_Description)
	text := stale_text(&h)
	for part in ([]string{`"README.md"`, `"GUIDE.md"`, `missing: Text "main.odin"`,
	                      `region "file-tree" was reused at revision 417`}) {
		testing.expectf(t, strings.contains(text, part), "the report must contain %q:\n%s", part, text)
	}

	app.rows[0] = "NOTES.md"
	app.region_revision += 1
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect(t, expect_text(&h, "NOTES.md").ok, "a new revision describes the region")
}

stale_clock_render :: proc(app: ^Stale_App, ctx: ^ui.UI) {
	app.descriptions += 1
	ui.text(ctx, fmt.tprintf("%d at %d", app.descriptions, time.tick_now()._nsec), key="clock")
	ui.text(ctx, "keyed by nothing stable", key=alicorn.key_u64(u64(app.descriptions)))
}

@(test)
test_stale_check_does_not_blame_a_description_that_never_repeats :: proc(t: ^testing.T) {
	app: Stale_App
	h, status := open(&app, stale_clock_render, check_stale=true)
	defer close(&h)
	testing.expectf(t, status == .Ok, "an unstable description is not a forgotten invalidation: %s", stale_text(&h))
}

stale_structure_render :: proc(app: ^Stale_App, ctx: ^ui.UI) {
	if ui.column(ctx, key="list") {
		for row in app.rows { ui.text(ctx, row, key=row) }
	}
	if len(app.hint) > 0 { ui.text(ctx, app.hint, key="hint") }
}

@(test)
test_stale_check_reports_membership_and_order :: proc(t: ^testing.T) {
	app: Stale_App
	defer delete(app.rows)
	append(&app.rows, "a", "b", "c")
	app.hint = "three rows"
	h, status := open(&app, stale_structure_render, check_stale=true)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }

	app.rows[0], app.rows[2] = app.rows[2], app.rows[0]
	testing.expect_value(t, check_stale(&h), Status.Stale_Description)
	testing.expect(t, strings.contains(stale_text(&h), "different order"), stale_text(&h))

	app.hint = ""
	testing.expect_value(t, check_stale(&h), Status.Stale_Description)
	testing.expect(t, strings.contains(stale_text(&h), `should be gone: Text "three rows"`), stale_text(&h))
}

// A value only assistive technology reads is as stale as one on screen.
stale_semantic_render :: proc(app: ^Stale_App, ctx: ^ui.UI) {
	if ui.row(ctx, key="inbox") {
		_ = ui.semantic_describe(ctx, .Group, label="Inbox", value=fmt.tprintf("%d unread", app.results))
		ui.text(ctx, "Inbox")
	}
}

@(test)
test_stale_check_reports_values_only_assistive_technology_reads :: proc(t: ^testing.T) {
	app := Stale_App{results=3}
	h, status := open(&app, stale_semantic_render, check_stale=true)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	app.results = 4
	testing.expect_value(t, check_stale(&h), Status.Stale_Description)
	testing.expect(t, strings.contains(stale_text(&h), `value="4 unread"`), stale_text(&h))
}
