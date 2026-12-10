package testui

// Issue #302: TestUI behaves like the ordinary ui.run host by default. These
// tests drive unmodified application render logic (the Getting Started counter,
// a controlled text field, a repeated-identity helper) through the public
// package API only, with no direct Runtime fields.

import "core:fmt"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// ---------------------------------------------------------------------------
// The Getting Started counter, verbatim apart from the package name.
// ---------------------------------------------------------------------------

Counter_App :: struct {
	count: int,
}

counter_render :: proc(app: ^Counter_App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, "Hello, Alicorn", size=24)
		if ui.button(ctx, "Increment", key=ui.key_string("hello.increment")) {
			app.count += 1
		}
		ui.text(ctx, fmt.tprintf("Count: %d", app.count))
	}
}

// The same application with the readout described before the control. Without a
// corrective description this label would trail the button by one turn.
counter_label_first_render :: proc(app: ^Counter_App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, fmt.tprintf("Count: %d", app.count))
		if ui.button(ctx, "Increment", key=ui.key_string("hello.increment")) {
			app.count += 1
		}
	}
}

@(private="file")
click_named :: proc(t: ^testing.T, handle: ^Test_Handle($T), name: string) -> bool {
	found := find(handle, Query{role=.Button, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&found)
	if !testing.expectf(t, found.match == .Unique, "expected one button named %q", name) { return false }
	status := click(handle, &found.element)
	return testing.expectf(t, status == .Ok, "click %q: %v (%s)", name, status, last_turn_diagnostic(handle))
}

@(private="file")
expect_visible_text :: proc(t: ^testing.T, handle: ^Test_Handle($T), text: string) -> bool {
	report := expect_text(handle, text)
	return testing.expect(t, report.ok, text_diagnostic(handle, text, report))
}

@(test)
test_ordinary_host_counter_label_after_control :: proc(t: ^testing.T) {
	app := Counter_App{}
	h, status := open(&app, counter_render)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	expect_visible_text(t, &h, "Count: 0")
	if !click_named(t, &h, "Increment") { return }
	testing.expect_value(t, app.count, 1)
	expect_visible_text(t, &h, "Count: 1")

	// Repeated interactions keep counting exactly once per click.
	for _ in 0..<3 { if !click_named(t, &h, "Increment") { return } }
	testing.expect_value(t, app.count, 4)
	expect_visible_text(t, &h, "Count: 4")
	stale := expect_text(&h, "Count: 3")
	testing.expect_value(t, stale.failure, Text_Failure.Not_Found)
}

@(test)
test_ordinary_host_counter_label_before_control :: proc(t: ^testing.T) {
	app := Counter_App{}
	h, status := open(&app, counter_label_first_render)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	if !click_named(t, &h, "Increment") { return }
	testing.expect_value(t, app.count, 1)
	// The ordinary host corrects the description after the consumed activation,
	// so the label described before the button already shows the new state.
	expect_visible_text(t, &h, "Count: 1")
	testing.expect(t, last_turn(&h).descriptions >= 2, "a corrective description follows the consumed activation")
	testing.expect(t, last_turn(&h).descriptions <= MAX_DESCRIPTIONS_PER_TURN, "stabilization stays bounded")
}

@(test)
test_explicit_policy_keeps_the_one_turn_lag :: proc(t: ^testing.T) {
	app := Counter_App{}
	h, status := open(&app, counter_label_first_render, interaction_update_policy=.Explicit)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	if !click_named(t, &h, "Increment") { return }
	testing.expect_value(t, app.count, 1)
	// .Explicit describes only when someone invalidated: the label described
	// before the control still shows the previous state, and the activation was
	// not applied twice.
	testing.expect_value(t, expect_text(&h, "Count: 0").ok, true)
	testing.expect_value(t, expect_text(&h, "Count: 1").ok, false)
	testing.expect_value(t, refresh(&h), Status.Ok)
	expect_visible_text(t, &h, "Count: 1")
	testing.expect_value(t, app.count, 1)
}

@(test)
test_keyboard_activation_matches_pointer_activation :: proc(t: ^testing.T) {
	app := Counter_App{}
	h, status := open(&app, counter_label_first_render)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Tab}), Status.Ok)
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Return}), Status.Ok)
	testing.expect_value(t, app.count, 1)
	expect_visible_text(t, &h, "Count: 1")
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Space}), Status.Ok)
	testing.expect_value(t, app.count, 2)
	expect_visible_text(t, &h, "Count: 2")
}

// ---------------------------------------------------------------------------
// Controlled text: the echo is described before the field.
// ---------------------------------------------------------------------------

Echo_App :: struct {
	name: ui.Text_Buffer,
	changes: int,
}

echo_render :: proc(app: ^Echo_App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=16, gap=8) {
		ui.text(ctx, fmt.tprintf("Hello, %s", app.name.text))
		response := ui.text_field(ctx, "Name", &app.name, key=ui.key_string("echo.name"))
		if response.changed { app.changes += 1 }
	}
}

@(test)
test_controlled_text_echo_follows_committed_text :: proc(t: ^testing.T) {
	buffer, ok := ui.text_buffer("Ada")
	if !testing.expect(t, ok) { return }
	app := Echo_App{name=buffer}
	defer ui.text_buffer_destroy(&app.name)
	h, status := open(&app, echo_render)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	expect_visible_text(t, &h, "Hello, Ada")
	field := find(&h, Query{role=.Text_Field, match_role=true})
	defer destroy_find_result(&field)
	if !testing.expect_value(t, field.match, Find_Match.Unique) { return }
	testing.expect_value(t, click(&h, &field.element), Status.Ok)
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Select_All}), Status.Ok)
	testing.expect_value(t, step(&h, Input{kind=.Text_Commit, text="Grace"}), Status.Ok)
	testing.expect_value(t, app.name.text, "Grace")
	expect_visible_text(t, &h, "Hello, Grace")
	testing.expect_value(t, app.changes, 1)

	// The value is a distinct query axis: it matches the field, not the echo.
	by_value := find(&h, Query{role=.Text_Field, value="Grace", match_role=true, match_value=true})
	defer destroy_find_result(&by_value)
	testing.expect_value(t, by_value.match, Find_Match.Unique)
}

// ---------------------------------------------------------------------------
// Text queries are exact and never guess.
// ---------------------------------------------------------------------------

Duplicate_Text_App :: struct{}

duplicate_text_render :: proc(app: ^Duplicate_Text_App, ctx: ^ui.UI) {
	if ui.column(ctx) {
		ui.text(ctx, "Saved")
		ui.text(ctx, "Saved")
		ui.text(ctx, "Draft")
	}
}

@(test)
test_visible_text_queries_report_ambiguity_and_absence :: proc(t: ^testing.T) {
	app := Duplicate_Text_App{}
	h, status := open(&app, duplicate_text_render)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	testing.expect_value(t, expect_text(&h, "Saved").failure, Text_Failure.Ambiguous)
	testing.expect_value(t, expect_text(&h, "Draft").ok, true)
	testing.expect_value(t, expect_text(&h, "draft").failure, Text_Failure.Not_Found)
	testing.expect_value(t, expect_text(&h, "Dra").failure, Text_Failure.Not_Found)
	diagnostic := text_diagnostic(&h, "Saved", expect_text(&h, "Saved"))
	testing.expect(t, strings.contains(diagnostic, "Ambiguous") && strings.contains(diagnostic, "\"Draft\""),
		"the diagnostic names the failure and lists the published texts")
}

@(test)
test_stale_handles_are_rejected_after_another_turn :: proc(t: ^testing.T) {
	app := Counter_App{}
	h, status := open(&app, counter_render)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	found := find(&h, Query{role=.Button, name="Increment", match_role=true, match_name=true})
	defer destroy_find_result(&found)
	if !testing.expect_value(t, found.match, Find_Match.Unique) { return }
	testing.expect_value(t, click(&h, &found.element), Status.Ok)
	// The element was resolved before the turn above; using it again is refused
	// instead of pointing at whatever now occupies its old rectangle.
	testing.expect_value(t, click(&h, &found.element), Status.Stale_Snapshot)
	testing.expect_value(t, app.count, 1)
}

// ---------------------------------------------------------------------------
// An application that never settles fails with a usable diagnostic.
// ---------------------------------------------------------------------------

Restless_App :: struct {
	descriptions: int,
}

restless_render :: proc(app: ^Restless_App, ctx: ^ui.UI) {
	app.descriptions += 1
	ui.text(ctx, fmt.tprintf("Described %d times", app.descriptions))
	// Invalidating from inside the description never lets the turn settle.
	alicorn.invalidate_root(ctx.runtime, "restless application")
}

@(test)
test_non_stabilizing_application_fails_with_bounded_work :: proc(t: ^testing.T) {
	app := Restless_App{}
	h, status := open(&app, restless_render)
	defer close(&h)
	testing.expect_value(t, status, Status.Did_Not_Stabilize)
	testing.expect(t, app.descriptions <= MAX_DESCRIPTIONS_PER_TURN, "the turn does not loop without bound")
	testing.expect(t, strings.contains(last_turn_diagnostic(&h), "bounded UI turn limit"),
		"the diagnostic says which limit was reached")
}

// ---------------------------------------------------------------------------
// Hard authoring errors fail turns and keep their diagnostic text.
// ---------------------------------------------------------------------------

Identity_App :: struct {
	rows: int,
	// Describe two rows through the same helper without distinguishing them.
	collide: bool,
	count: int,
}

identity_row :: proc(ctx: ^ui.UI, label: string, key: ui.UI_Key) {
	_ = ui.button(ctx, label, key=key)
}

identity_render :: proc(app: ^Identity_App, ctx: ^ui.UI) {
	if ui.column(ctx, gap=4) {
		ui.text(ctx, fmt.tprintf("Count: %d", app.count))
		if ui.button(ctx, "Increment", key=ui.key_string("identity.increment")) { app.count += 1 }
		if app.collide {
			// Both calls reach the same keyed helper site: a repeated identity.
			for _ in 0..<2 { identity_row(ctx, "Row", ui.key_string("row")) }
		} else {
			for i in 0..<2 { identity_row(ctx, fmt.tprintf("Row %d", i), ui.key_string(fmt.tprintf("row.%d", i))) }
		}
	}
}

@(test)
test_hard_error_at_open_fails_with_the_diagnostic_text :: proc(t: ^testing.T) {
	app := Identity_App{collide=true}
	h, status := open(&app, identity_render)
	defer close(&h)
	testing.expect_value(t, status, Status.Hard_Error)
	testing.expect(t, hard_error_active(&h), "the handle records the hard error")
	testing.expect(t, strings.contains(hard_error_text(&h), "Repeated widget identity"),
		"the structured diagnostic text is preserved")
	testing.expect(t, strings.contains(last_turn(&h).message, "hard authoring error"),
		"the turn report carries it too")
	testing.expect(t, strings.contains(last_turn_diagnostic(&h), "Repeated widget identity"),
		"last_turn_diagnostic carries it too")

	// Queries and pointer activation are refused while the description is the
	// first-declaration-wins result of a mistaken frame.
	refused := find(&h, Query{role=.Button, name="Increment", match_role=true, match_name=true})
	defer destroy_find_result(&refused)
	testing.expect_value(t, refused.status, Status.Hard_Error)
	testing.expect_value(t, expect_text(&h, "Count: 0").failure, Text_Failure.Hard_Error)
	diagnostic := text_diagnostic(&h, "Count: 0", expect_text(&h, "Count: 0"))
	testing.expect(t, strings.contains(diagnostic, "Repeated widget identity"), "text diagnostics name the hard error")

	// Repairing the application and refreshing returns the handle to normal use.
	app.collide = false
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect(t, !hard_error_active(&h), "a clean description clears the hard error")
	testing.expect_value(t, hard_error_text(&h), "")
	expect_visible_text(t, &h, "Count: 0")
	testing.expect(t, click_named(t, &h, "Increment"), "the repaired application is interactive")
	expect_visible_text(t, &h, "Count: 1")
}

@(test)
test_hard_error_after_a_turn_fails_that_turn :: proc(t: ^testing.T) {
	app := Identity_App{}
	h, status := open(&app, identity_render)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	// State changes between turns introduce the collision; the next input fails.
	app.collide = true
	testing.expect_value(t, refresh(&h), Status.Hard_Error)
	testing.expect(t, strings.contains(hard_error_text(&h), "Repeated widget identity"), "the later turn preserves the text")
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Tab}), Status.Hard_Error)

	app.collide = false
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Tab}), Status.Ok)
}

@(test)
test_hard_error_text_is_bounded_across_repeated_bad_turns :: proc(t: ^testing.T) {
	app := Identity_App{collide=true}
	h, _ := open(&app, identity_render)
	defer close(&h)
	first := strings.clone(hard_error_text(&h))
	defer delete(first)
	for _ in 0..<20 {
		testing.expect_value(t, refresh(&h), Status.Hard_Error)
	}
	testing.expect(t, len(hard_error_text(&h)) <= len(first)*(alicorn.HARD_ERROR_EPISODE_LIMIT+1),
		"a bad turn reports a bounded amount of text however often it repeats")
}

// ---------------------------------------------------------------------------
// Compatibility: deprecated app-specific keys still arrive; generic routes work.
// ---------------------------------------------------------------------------

Key_Probe :: struct {
	application_keys: [dynamic]alicorn.Application_Key,
	commands: [dynamic]alicorn.Action_ID,
}

key_probe_render :: proc(app: ^Key_Probe, ctx: ^ui.UI) {
	ui.text(ctx, "probe")
}

key_probe_on_key :: proc(state: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	probe := cast(^Key_Probe)state
	append(&probe.application_keys, key)
	return true
}

key_probe_on_command :: proc(probe: ^Key_Probe, rt: ^alicorn.Runtime, command: alicorn.Action_ID) {
	append(&probe.commands, command)
}

@(test)
test_deprecated_app_keys_still_reach_the_application_and_generic_bindings_work :: proc(t: ^testing.T) {
	probe := Key_Probe{}
	defer delete(probe.application_keys)
	defer delete(probe.commands)
	OPEN_COMMAND :: alicorn.Action_ID(4242)
	bindings := []alicorn.Command_Binding{
		{
			command=OPEN_COMMAND,
			strokes=[][]alicorn.Binding_Key{{alicorn.Binding_Key{key=.O, modifiers={.Primary}}}},
			scope="Global",
		},
	}
	h, status := open(&probe, key_probe_render, on_key=key_probe_on_key,
		bindings=alicorn.Binding_Table{bindings=bindings}, on_command=key_probe_on_command)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	// The aliases are deprecated but unchanged: they still map to the same
	// Application_Key values, so existing tests keep passing.
	for key in ([]Key{.Open_Repository, .Workspace_Search, .Workspace_Rename, .Fit_Selection}) {
		testing.expect_value(t, step(&h, Input{kind=.Key, key=key}), Status.Ok)
	}
	testing.expect_value(t, len(probe.application_keys), 4)

	// The generic route needs no testui vocabulary: a physical key plus modifiers
	// resolved through the application's binding table.
	primary := alicorn.Input_Modifiers{}
	when ODIN_OS == .Darwin { primary.super = true } else { primary.control = true }
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.O, modifiers=primary}), Status.Ok)
	testing.expect_value(t, len(probe.commands), 1)
	if len(probe.commands) == 1 { testing.expect_value(t, probe.commands[0], OPEN_COMMAND) }
}

// ---------------------------------------------------------------------------
// Error, recovery and another error inside one stabilization turn.
// ---------------------------------------------------------------------------

Flapping_App :: struct {
	pass: int,
	// pairs is how many distinct repeated-identity mistakes a bad pass describes.
	pairs: int,
}

flapping_render :: proc(app: ^Flapping_App, ctx: ^ui.UI) {
	app.pass += 1
	if ui.column(ctx) {
		// Passes 1 and 3 are bad, pass 2 is clean: one turn sees an error episode,
		// its recovery, and a second episode before anything is drained.
		if app.pass%2 == 1 {
			for i in 0..<app.pairs {
				key := ui.key_string(fmt.tprintf("pair.%d", i))
				// The same helper (one call site) twice with one key repeats an identity.
				identity_row(ctx, "row", key)
				identity_row(ctx, "row", key)
			}
		} else {
			ui.text(ctx, "clean")
		}
	}
	if app.pass < 3 { alicorn.invalidate_root(ctx.runtime, "flapping application") }
}

@(test)
test_error_recovery_and_error_within_one_turn_is_reported_without_overrun :: proc(t: ^testing.T) {
	// More distinct mistakes per bad pass than the runtime queue holds, so the
	// second episode begins with a full, undrained queue.
	for pairs in ([]int{1, alicorn.HARD_ERROR_EPISODE_LIMIT + 2}) {
		app := Flapping_App{pairs=pairs}
		h, status := open(&app, flapping_render)
		testing.expect_value(t, status, Status.Hard_Error)
		testing.expect(t, app.pass >= 3, "the turn described the bad, clean and bad passes")
		testing.expect(t, strings.contains(hard_error_text(&h), "Repeated widget identity"),
			"the turn keeps the diagnostic text")
		if pairs > alicorn.HARD_ERROR_EPISODE_LIMIT {
			testing.expect(t, strings.contains(hard_error_text(&h), "further distinct hard authoring errors"),
				"the overflow of the bounded queue is summarized")
		}
		close(&h)
	}
}
