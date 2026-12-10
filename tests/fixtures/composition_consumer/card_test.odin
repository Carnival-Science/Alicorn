package composition_consumer

// Maintenance of the reusable card from the consumer's side, through public
// packages only: a compact viewport, enlarged text, a restyle and nesting, each
// asserted with TestUI's public geometry and text queries.

import "core:fmt"
import "core:testing"
import testui "alicorn:testui"
import ui "alicorn:ui"
import alicorn "alicorn:runtime"

Settings_App :: struct {
	audio: Card_State,
	advanced: Card_State,
	treatment: Card_Treatment,
	text_scale: f32,
	volume_changes: int,
	// trigger makes the page describe a second card with the first one's key.
	duplicate: bool,
}

settings_render :: proc(app: ^Settings_App, ctx: ^ui.UI) {
	scope := alicorn.Style_Environment_Scope{}
	if app.text_scale > 0 { scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{text_scale=app.text_scale}) }
	defer if scope.active { alicorn.style_environment_pop(ctx, scope) }
	if ui.column(ctx, key="page", padding=8, gap=8) {
		{
			card, open := card_begin(ctx, &app.audio, "Audio", "audio", app.treatment)
			defer card_end(ctx, card)
			if open {
				ui.text(ctx, "Output device: built-in speakers with a deliberately long description", key="device")
				if ui.button(ctx, "Louder", key="louder") { app.volume_changes += 1 }
				// A card inside a card: the same component, no special casing.
				inner, inner_open := card_begin(ctx, &app.advanced, "Advanced", "advanced", TREATMENT_DENSE)
				defer card_end(ctx, inner)
				if inner_open { ui.text(ctx, "Sample rate 48 kHz", key="rate") }
			}
		}
		if app.duplicate {
			card, open := card_begin(ctx, &app.audio, "Audio again", "audio", app.treatment)
			defer card_end(ctx, card)
			if open { ui.text(ctx, "never described", key="never") }
		}
		ui.text(ctx, fmt.tprintf("Volume changes: %d", app.volume_changes), key="volume")
	}
}

settings_open :: proc(app: ^Settings_App, width, height: int) -> (testui.Test_Handle(Settings_App), testui.Status) {
	app.audio.expanded = true
	app.advanced.expanded = true
	if app.treatment == {} { app.treatment = TREATMENT_COMFORTABLE }
	return testui.open(app, settings_render, width=width, height=height)
}

element_by_text :: proc(handle: ^testui.Test_Handle(Settings_App), text: string) -> (testui.Find_Result, bool) {
	found := testui.find_text(handle, text)
	return found, found.match == .Unique
}

expect_inside_card :: proc(t: ^testing.T, handle: ^testui.Test_Handle(Settings_App), card_key: string, texts: []string, label: string) {
	card_id, card_found := alicorn.node_by_key(handle.runtime, alicorn.key_string(card_key), .Container)
	card_info, _ := alicorn.node_info(handle.runtime, card_id)
	if !testing.expectf(t, card_found, "%s: card %q is described", label, card_key) { return }
	for text in texts {
		found, unique := element_by_text(handle, text)
		defer testui.destroy_find_result(&found)
		if !testing.expectf(t, unique, "%s: %q is visible exactly once", label, text) { continue }
		element := found.element
		testing.expectf(t, element.bounds.x >= card_info.bounds.x-0.5 &&
			element.bounds.x+element.bounds.w <= card_info.bounds.x+card_info.bounds.w+0.5,
			"%s: %q (%v) stays inside the card width (%v)", label, text, element.bounds, card_info.bounds)
	}
}

@(test)
test_card_lays_out_nested_fit_content_children_at_ordinary_size :: proc(t: ^testing.T) {
	app: Settings_App
	handle, status := settings_open(&app, 640, 480)
	if !testing.expectf(t, status == .Ok, "opens: %v", status) { return }
	defer testui.close(&handle)
	expect_inside_card(t, &handle, "audio", []string{"Audio", "Sample rate 48 kHz", "Advanced"}, "ordinary")
	audio_id, _ := alicorn.node_by_key(handle.runtime, alicorn.key_string("audio"), .Container)
	audio, _ := alicorn.node_info(handle.runtime, audio_id)
	volume, volume_unique := element_by_text(&handle, "Volume changes: 0")
	defer testui.destroy_find_result(&volume)
	testing.expect(t, volume_unique && volume.element.bounds.y >= audio.bounds.y+audio.bounds.h-0.5,
		"fit-content: the card measures its body, so the following text sits below it")
}

@(test)
test_card_survives_compact_viewport_and_enlarged_text :: proc(t: ^testing.T) {
	app := Settings_App{text_scale=1.5}
	handle, status := settings_open(&app, 260, 600)
	if !testing.expectf(t, status == .Ok, "opens: %v", status) { return }
	defer testui.close(&handle)
	expect_inside_card(t, &handle, "audio", []string{"Audio", "Advanced"}, "compact + enlarged text")
	found, unique := element_by_text(&handle, "Output device: built-in speakers with a deliberately long description")
	defer testui.destroy_find_result(&found)
	if testing.expect(t, unique, "the long description is published once") {
		report := testui.expect_visible_text(&handle, &found.element, "Output device")
		testing.expect(t, report.ok, testui.visible_text_diagnostic(report))
	}
}

@(test)
test_card_restyle_changes_treatment_without_changing_structure_or_interaction :: proc(t: ^testing.T) {
	comfortable, dense: Settings_App
	dense.treatment = TREATMENT_DENSE
	handle_a, status_a := settings_open(&comfortable, 640, 480)
	handle_b, status_b := settings_open(&dense, 640, 480)
	if !testing.expect(t, status_a == .Ok && status_b == .Ok, "both open") { return }
	defer testui.close(&handle_a)
	defer testui.close(&handle_b)
	for text in ([]string{"Audio", "Advanced", "Output device: built-in speakers with a deliberately long description", "Sample rate 48 kHz"}) {
		testing.expectf(t, testui.expect_text(&handle_a, text).ok && testui.expect_text(&handle_b, text).ok,
			"%q is described under both treatments", text)
	}
	id_a, _ := alicorn.node_by_key(handle_a.runtime, alicorn.key_string("audio"), .Container)
	id_b, _ := alicorn.node_by_key(handle_b.runtime, alicorn.key_string("audio"), .Container)
	info_a, _ := alicorn.node_info(handle_a.runtime, id_a)
	info_b, _ := alicorn.node_info(handle_b.runtime, id_b)
	testing.expectf(t, info_b.bounds.h < info_a.bounds.h, "the dense treatment is shorter (%.1f vs %.1f)", info_b.bounds.h, info_a.bounds.h)
	for handle in ([2]^testui.Test_Handle(Settings_App){&handle_a, &handle_b}) {
		found := testui.find(handle, testui.Query{role=.Button, name="Louder", match_role=true, match_name=true})
		defer testui.destroy_find_result(&found)
		testing.expect(t, found.match == .Unique, "the same control is published under each treatment")
		testing.expect_value(t, testui.click(handle, &found.element), testui.Status.Ok)
	}
	testing.expect_value(t, comfortable.volume_changes, 1)
	testing.expect_value(t, dense.volume_changes, 1)
}

@(test)
test_card_toggle_is_owned_by_the_component :: proc(t: ^testing.T) {
	app: Settings_App
	handle, status := settings_open(&app, 640, 480)
	if !testing.expectf(t, status == .Ok, "opens: %v", status) { return }
	defer testui.close(&handle)
	// The application never touches Card_State: the component's own toggle does.
	toggle := testui.find(&handle, testui.Query{role=.Button, name="Toggle Advanced", match_role=true, match_name=true})
	defer testui.destroy_find_result(&toggle)
	if !testing.expect(t, toggle.match == .Unique, "the inner card publishes one toggle") { return }
	testing.expect_value(t, testui.click(&handle, &toggle.element), testui.Status.Ok)
	testing.expect_value(t, app.advanced.expanded, false)
	testing.expect_value(t, app.audio.expanded, true)
	testing.expect_value(t, app.advanced.toggles, 1)
	gone := testui.expect_text(&handle, "Sample rate 48 kHz")
	testing.expect(t, !gone.ok && gone.failure == .Not_Found, "the collapsed body is no longer described")
	// The outer card still owns the rest, and collapses independently.
	outer := testui.find(&handle, testui.Query{role=.Button, name="Toggle Audio", match_role=true, match_name=true})
	defer testui.destroy_find_result(&outer)
	if !testing.expect(t, outer.match == .Unique, "the outer card publishes one toggle") { return }
	testing.expect_value(t, testui.click(&handle, &outer.element), testui.Status.Ok)
	testing.expect_value(t, app.audio.expanded, false)
	testing.expect(t, !testui.expect_text(&handle, "Advanced").ok, "the nested card disappears with its parent body")
}

@(test)
test_card_failed_begin_is_a_hard_error_and_recovers :: proc(t: ^testing.T) {
	app := Settings_App{duplicate=true}
	handle, status := settings_open(&app, 640, 480)
	testing.expect_value(t, status, testui.Status.Hard_Error)
	defer testui.close(&handle)
	testing.expect(t, testui.hard_error_active(&handle), "the repeated card identity is reported")
	// A later description with the mistake removed is clean: the zero Card's
	// deferred end closed nothing, so no scope was left open.
	app.duplicate = false
	testing.expect_value(t, testui.refresh(&handle), testui.Status.Ok)
	testing.expect(t, !testui.hard_error_active(&handle), "the error clears once the description is repaired")
}
