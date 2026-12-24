package main

import "core:fmt"
import "core:strings"
import "core:testing"
import testui "alicorn:testui"

click_button :: proc(h: ^testui.Test_Handle(App), name: string) -> testui.Status {
	button := testui.find(h, {role=.Button, name=name, match_role=true, match_name=true})
	defer testui.destroy_find_result(&button)
	return testui.click(h, &button.element)
}

// 1. A handler changes application state, and everything that shows it is
// current, including text described before the button.
@(test)
test_state_changes_reach_the_screen :: proc(t: ^testing.T) {
	app := App{}
	h, status := testui.open(&app, render, width=560, height=560, check_stale=true)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }

	testing.expect_value(t, click_button(&h, "Mute 01"), testui.Status.Ok)
	testing.expect(t, app.muted[0], "the handler changed application state")
	testing.expect(t, testui.expect_text(&h, "1 of 24 tracks muted").ok, "the summary above the button is current")
	testing.expect_value(t, click_button(&h, "Unmute 01"), testui.Status.Ok)
	testing.expect(t, testui.expect_text(&h, "0 of 24 tracks muted").ok, "and current again")
}

// 2. The same program, with no caching code, redoes only what changed.
@(test)
test_unchanged_work_is_reused :: proc(t: ^testing.T) {
	app := App{}
	h, status := testui.open(&app, render, width=560, height=560)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	first := testui.last_turn(&h).work

	testing.expect_value(t, click_button(&h, "Mute 01"), testui.Status.Ok)
	click := testui.last_turn(&h).work
	when #config(ALICORN_REPORT_REUSE, false) {
		fmt.println("| Work | Open | Mute one track |")
		fmt.println("| --- | ---: | ---: |")
		fmt.printf("| Text shaping requests | %d | %d |\n", first.text_shape_requests, click.text_shape_requests)
		fmt.printf("| Layout node visits | %d | %d |\n", first.layout_nodes_visited, click.layout_nodes_visited)
		fmt.printf("| Paint node visits | %d | %d |\n", first.paint_nodes_visited, click.paint_nodes_visited)
	}
	testing.expectf(t, click.text_shape_requests*4 < first.text_shape_requests,
		"a click should shape the changed text, not every row: first %d, click %d",
		first.text_shape_requests, click.text_shape_requests)
	testing.expectf(t, click.layout_nodes_visited*4 < first.layout_nodes_visited,
		"a click should not lay out every row: first %d, click %d",
		first.layout_nodes_visited, click.layout_nodes_visited)

	_ = testui.advance_time(&h, 3_000_000_000)
	_ = testui.advance_time(&h, 1_000_000_000)
	idle := testui.last_turn(&h).work
	testing.expectf(t, idle.descriptions_emitted == 0 && idle.layout_nodes_visited == 0 && idle.paint_nodes_visited == 0,
		"a settled window should do no work: described %d, laid out %d, painted %d",
		idle.descriptions_emitted, idle.layout_nodes_visited, idle.paint_nodes_visited)
}

// 3. The deliberate mistake is reported after the click that exposed it, with
// the line that described the old text.
@(test)
test_the_broken_cache_is_diagnosed :: proc(t: ^testing.T) {
	app := App{broken_cache=true}
	h, status := testui.open(&app, render, width=560, height=560, check_stale=true)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }

	testing.expect_value(t, click_button(&h, "Mute 01"), testui.Status.Stale_Description)
	report := testui.stale_text(&h)
	for part in ([]string{
		"summary/muted-count", "main.odin:",
		`retained Text: "0 of 24 tracks muted"`, `fresh Text:    "1 of 24 tracks muted"`,
		`region "summary" was reused at revision 0`,
	}) {
		testing.expectf(t, strings.contains(report, part), "the report must contain %q:\n%s", part, report)
	}
}
