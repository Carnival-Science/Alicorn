package testui

import "core:log"
import "core:strings"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file")
App :: struct { open, nudged: bool }

// A side panel that opens beside a deck that has to stay.
@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, key="page") {
		if ui.row(ctx, key="tools", height=30, gap=4) {
			if ui.button(ctx, "Open", key="open") { app.open = !app.open }
			if ui.button(ctx, "Nudge", key="nudge") { app.nudged = true }
		}
		if ui.row(ctx, key="work", height=100) {
			ui.motion_continuity(ctx, alicorn.current_node_parent(ctx))
			if app.open {
				if ui.column(ctx, key="panel", width=120) {
					ui.motion_presence(ctx, alicorn.current_node_parent(ctx), offset={-40, 0})
					ui.text(ctx, "Panel", key="panel-text")
				}
			}
			ui.text(ctx, "List", key="list")
		}
		if ui.column(ctx, key="deck", height=40, padding=4) {
			deck := alicorn.current_node_parent(ctx)
			_ = ui.motion(ctx, deck, ui.Motion_Target{translation={0, 1 if app.open && app.nudged else 0}, has_translation=true})
			ui.text(ctx, "Deck", key="deck-text")
		}
	}
}

@(private="file")
app_open :: proc(t: ^testing.T, app: ^App) -> (h: Test_Handle(App), ok: bool) {
	status: Status
	h, status = open(app, ui.Program(App){render=render}, width=400, height=200)
	return h, testing.expect_value(t, status, Status.Ok)
}

@(private="file")
change_of :: proc(changes: []Change, name: string) -> (change: Change, found: bool) {
	for c in changes { if c.name == name { return c, true } }
	return
}

@(test)
test_equal_moments_have_no_changes :: proc(t: ^testing.T) {
	app: App
	h, ok := app_open(t, &app)
	defer close(&h)
	if !ok { return }
	a := moment(&h)
	defer moment_destroy(&a)
	testing.expect_value(t, advance_time(&h, 200*time.Millisecond), Status.Ok)
	b := moment(&h)
	defer moment_destroy(&b)
	changes := moment_compare(a, b, context.temp_allocator)
	testing.expect_value(t, len(changes), 0)
	_, matches := moment_find(a, "deck")
	testing.expect_value(t, matches, 1)
}

@(test)
test_a_transition_is_told_in_words :: proc(t: ^testing.T) {
	app: App
	h, ok := app_open(t, &app)
	defer close(&h)
	if !ok { return }
	before := moment(&h)
	defer moment_destroy(&before)
	testing.expect_value(t, click(&h, "Open"), Status.Ok)
	at_once := moment(&h)
	defer moment_destroy(&at_once)
	name, far := moment_step(before, at_once)
	testing.expectf(t, far < 1, "%s starts where it was and is %v px away", name, far)
	testing.expect(t, expect_still(t, &h, "deck", during=200*time.Millisecond, since=&before))
	later := moment(&h)
	defer moment_destroy(&later)
	changes := moment_compare(at_once, later, context.temp_allocator)
	list, moved := change_of(changes[:], "list")
	testing.expect(t, moved && list.kinds == {.Moved} && list.by.x > 20, change_text(list))
	testing.expect(t, strings.has_suffix(change_text(list), "not redrawn"), change_text(list))
	text, _ := change_of(changes[:], "panel-text")
	testing.expect(t, text.inside, "what the panel holds goes with it")
	testing.expect(t, expect_settled(t, &h, 1*time.Second, idle=true))

	// Turned round midway, and nothing jumps.
	testing.expect_value(t, click(&h, "Open"), Status.Ok)
	leaving := moment(&h)
	defer moment_destroy(&leaving)
	gone := moment_compare(later, leaving, context.temp_allocator)
	panel, _ := change_of(gone[:], "panel")
	testing.expect(t, .Leaving in panel.kinds, change_text(panel))
	testing.expect_value(t, len(moment_ghosts(leaving)), 0)
	testing.expect(t, expect_no_jump(t, &h, 20, during=60*time.Millisecond))
	midway := moment(&h)
	defer moment_destroy(&midway)
	testing.expect_value(t, click(&h, "Open"), Status.Ok)
	testing.expect(t, expect_no_jump(t, &h, 1, since=&midway))
	testing.expect(t, expect_no_jump(t, &h, 20, during=400*time.Millisecond))
}

// The checks have to be able to fail, and to say what, how far and when.
@(test)
test_a_deck_that_moves_by_one_pixel_is_found :: proc(t: ^testing.T) {
	app: App
	h, ok := app_open(t, &app)
	defer close(&h)
	if !ok { return }
	testing.expect_value(t, click(&h, "Nudge"), Status.Ok)
	testing.expect_value(t, click(&h, "Open"), Status.Ok)
	failures := make([dynamic]string)
	defer { for text in failures { delete(text) }; delete(failures) }
	errors_before := t.error_count
	reported := context.logger
	context.logger = {data=&failures, lowest_level=.Debug, procedure=proc(data: rawptr, level: log.Level, text: string, options: log.Options, loc := #caller_location) {
		append((^[dynamic]string)(data), strings.clone(text, (^[dynamic]string)(data).allocator))
	}}
	settled := expect_settled(t, &h, 0)
	still := expect_still(t, &h, "deck", during=300*time.Millisecond)
	unknown := expect_still(t, &h, "dekc")
	context.logger = reported
	// These three failures were intentional and captured for inspection; the
	// current Odin test runner counts them even when the logger is replaced.
	t.error_count = errors_before
	testing.expect(t, !still && !settled && !unknown)
	if !testing.expect_value(t, len(failures), 3) { return }
	testing.expect(t, strings.has_prefix(failures[1], "deck: moved (0.0, ") && strings.has_suffix(failures[1], " ms"), failures[1])
	testing.expect(t, strings.contains(failures[0], "still moving"), failures[0])
	testing.expect_value(t, failures[2], `"dekc" names 0 parts of the window, and it must be one`)
}
