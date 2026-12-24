package main

import "core:math"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import theme "alicorn:theme"
import ui "alicorn:ui"

GALLERY_TYPED_STYLE_TEST_THEME :: `{
  "schema": 1,
  "contract": "0.2",
  "extends": "alicorn.base",
  "tokens": {
    "gallery.accent": {
      "$type": "color",
      "$value": { "colorSpace": "srgb", "components": [0.30, 0.56, 0.82], "alpha": 1 }
    }
  },
  "roles": { "core": { "accent": "{gallery.accent}" } }
}`

GALLERY_TYPED_STYLE_TEST_THEME_COMPACT :: `{"schema":1,"contract":"0.2","extends":"alicorn.base","tokens":{"gallery.accent":{"$type":"color","$value":{"colorSpace":"srgb","components":[0.30,0.56,0.82],"alpha":1}}},"roles":{"core":{"accent":"{gallery.accent}"}}}`

gallery_typed_style_test_install_theme :: proc(app: ^App, rt: ^alicorn.Runtime) -> bool {
	if app == nil || rt == nil { return false }
	output := theme.theme_compile_json(GALLERY_TYPED_STYLE_TEST_THEME, "<typed-style-test>", app.allocator)
	defer theme.theme_json_compile_output_destroy(&output, app.allocator)
	if !output.ok { return false }
	runtime_theme, built := gallery_runtime_theme_build(&output, app.typed_style_active, false, app.allocator)
	if !built { return false }
	defer theme.theme_runtime_style_theme_destroy(&runtime_theme, app.allocator)
	// Mirror the real JSON adoption path, which synchronizes the typed draft to
	// the adapted token before later metadata-only reloads.
	app.typed_style_active.fill = gallery_theme_core_color(runtime_theme, .Accent)
	app.typed_style_draft.fill = app.typed_style_active.fill
	theme_id := alicorn.style_theme_register(rt, runtime_theme)
	if theme_id == 0 { return false }
	app.registered_theme = theme_id
	app.theme_generation = 1
	app.active_output = output
	output = theme.Theme_JSON_Compile_Output{}
	return true
}

// These tests drive a bare Runtime, so they request each description that the
// host and gallery_after_frame request in the application.
gallery_typed_style_test_describe :: proc(rt: ^alicorn.Runtime, theme_id: alicorn.Style_Theme_ID) -> alicorn.Style_Node_Inspection {
	alicorn.invalidate_root(rt, "typed style test description")
	ctx, ready := alicorn.begin_frame(rt)
	if !ready { return {} }
	alicorn.container_begin(&ctx, .Root, key="typed-style-test-root",
		style=alicorn.layout_style(.Column, width=320, height=120))
	scope := alicorn.style_environment_push(&ctx, alicorn.Style_Environment{theme=theme_id})
	_ = alicorn.button(&ctx, "Candidate", key=alicorn.key_string("typed-style-preview-button"),
		style=alicorn.layout_style(width=180), variant=.Primary)
	alicorn.style_environment_pop(&ctx, scope)
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	node_id, found := alicorn.node_by_key(rt, alicorn.key_string("typed-style-preview-button"), .Button)
	if !found { return {} }
	return alicorn.Style_Node_Inspect(rt, node_id)
}

@(test)
test_gallery_typed_style_rejects_nonfinite_and_out_of_range_values :: proc(t: ^testing.T) {
	values := Gallery_Typed_Style{
		fill=alicorn.Color{0.30, 0.56, 0.82, 1},
		radius=6,
		button_height=36,
		font_size=14,
		padding=12,
		hover_duration_ms=180,
	}
	testing.expect(t, gallery_typed_style_values_valid(values), "the documented prototype defaults should be accepted")
	values.radius = math.nan_f32()
	testing.expect(t, !gallery_typed_style_values_valid(values), "NaN geometry must not enter a Runtime style candidate")
	values.radius = 17
	testing.expect(t, !gallery_typed_style_values_valid(values), "values outside the bounded recipe range must be rejected")
}

@(test)
test_gallery_typed_style_rapid_edits_rollback_and_bounded_replacement :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok, "the Gallery app fixture should initialize") { return }
	defer ui.text_buffer_destroy(&app.name)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 640})
	defer alicorn.destroy_runtime(&rt)
	gallery_initialize(&app, ui.Application_Context(&rt))
	defer gallery_stop(&app)
	if !testing.expect(t, gallery_typed_style_test_install_theme(&app, &rt), "the compiled fixture theme should register") { return }

	theme_id := app.registered_theme
	app.typed_style_draft.fill = alicorn.Color{0.82, 0.34, 0.25, 1}
	app.typed_style_draft.radius = 8
	app.typed_style_draft.button_height = 42
	app.typed_style_draft.font_size = 16
	app.typed_style_draft.padding = 16
	app.typed_style_draft.hover_duration_ms = 240
	if !testing.expect(t, gallery_typed_style_stage(&app), "the first typed edit should stage") { return }
	stale := app.typed_style_candidate
	app.typed_style_draft.radius = 11
	if !testing.expect(t, gallery_typed_style_stage(&app), "the newer typed edit should stage") { return }
	latest := app.typed_style_candidate
	app.typed_style_candidate_pending = false
	if !testing.expect(t, latest.request_generation > stale.request_generation &&
		!gallery_typed_style_candidate_adopt(&app, &rt, &stale),
		"rapid edits must prevent an older candidate from being adopted") { return }
	if !testing.expect(t, gallery_typed_style_candidate_adopt(&app, &rt, &latest),
		"the newest valid candidate should be adopted") { return }

	_ = gallery_typed_style_test_describe(&rt, theme_id)
	gallery_typed_style_capture_inspection(&app, &rt)
	inspection := app.typed_style_inspection
	resolved, resolved_ok := inspection.target.payload.(alicorn.Button_Resolved_Style)
	testing.expect(t, inspection.valid && inspection.presented.has_surface_fill && resolved_ok && resolved.shape.corner_radius == 11 &&
		app.typed_style_active.radius == 11 && app.typed_style_active.font_size == 16 && app.typed_style_active.padding == 16,
		"the passive Gallery snapshot should report the resolved Runtime recipe and candidate-owned values")
	testing.expect(t, alicorn.style_theme_control_metrics(&rt, theme_id).button.preferred_height == 42,
		"the Runtime-owned preferred control metric should come from the accepted candidate")
	testing.expect(t, alicorn.style_theme_color(&rt, theme_id, .Accent) == app.typed_style_active.fill,
		"the Runtime theme token should match the accepted application candidate")

	active_before_rejection := app.typed_style_active
	theme_generation_before_rejection := app.theme_generation
	invalid := Gallery_Typed_Style_Candidate{
		request_generation=app.latest_request_generation,
		values=active_before_rejection,
		requested_at=time.now(),
		valid=true,
	}
	invalid.values.radius = 17
	testing.expect(t, !gallery_typed_style_candidate_adopt(&app, &rt, &invalid) &&
		app.typed_style_active == active_before_rejection &&
		app.theme_generation == theme_generation_before_rejection &&
		alicorn.style_theme_color(&rt, app.registered_theme, .Accent) == active_before_rejection.fill,
		"invalid candidates must preserve last-good application values and Runtime generation")

	app.typed_style_draft = app.typed_style_active
	request_before_noop := app.latest_request_generation
	testing.expect(t, !gallery_typed_style_stage(&app) && app.latest_request_generation > request_before_noop,
		"same-value edits must advance request order without changing the Runtime appearance")

	// The first replacement after inspection adds a small one-time Runtime
	// allocation. Warm it before measuring that subsequent replacements do not
	// grow live Runtime memory.
	for index in 0..<1 {
		app.typed_style_draft = app.typed_style_active
		app.typed_style_draft.radius = f32(4+index%13)
		if !gallery_typed_style_stage(&app) { return }
		candidate := app.typed_style_candidate
		app.typed_style_candidate = {}
		app.typed_style_candidate_pending = false
		if !gallery_typed_style_candidate_adopt(&app, &rt, &candidate) { return }
	}
	baseline_bytes := rt.allocation_stats.persistent_requested_bytes_live
	for index in 1..<24 {
		app.typed_style_draft = app.typed_style_active
		app.typed_style_draft.radius = f32(4+index%13)
		if !gallery_typed_style_stage(&app) { return }
		candidate := app.typed_style_candidate
		app.typed_style_candidate = {}
		app.typed_style_candidate_pending = false
		if !gallery_typed_style_candidate_adopt(&app, &rt, &candidate) { return }
	}
	testing.expect(t, app.registered_theme == theme_id && alicorn.style_theme_color(&rt, theme_id, .Accent) == app.typed_style_active.fill,
		"repeated replacement should retain the same usable theme ID")
	testing.expectf(t, rt.allocation_stats.persistent_requested_bytes_live == baseline_bytes,
		"repeated accepted replacements should retire the old owned snapshot without accumulating Runtime bytes: baseline=%d current=%d",
		baseline_bytes, rt.allocation_stats.persistent_requested_bytes_live)
}

@(test)
test_gallery_invalid_typed_edit_supersedes_pending_candidate :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok, "the Gallery app fixture should initialize its text buffer") { return }
	defer ui.text_buffer_destroy(&app.name)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 640})
	defer alicorn.destroy_runtime(&rt)
	gallery_initialize(&app, ui.Application_Context(&rt))
	defer gallery_stop(&app)
	if !testing.expect(t, gallery_typed_style_test_install_theme(&app, &rt), "the fixture theme should register") { return }

	app.typed_style_draft.radius = 9
	if !testing.expect(t, gallery_typed_style_stage(&app), "the older valid edit should stage") { return }
	pending := app.typed_style_candidate
	active_before := app.typed_style_active
	generation_before_rejection := app.latest_request_generation
	app.typed_style_draft.radius = math.nan_f32()

	if !testing.expect(t, !gallery_typed_style_stage(&app), "the newer invalid edit should be rejected") { return }
	request_generation_after_rejection := app.latest_request_generation
	testing.expect(t, request_generation_after_rejection > generation_before_rejection &&
		!app.typed_style_candidate_pending && !app.typed_style_candidate.valid,
		"a rejected newer request must supersede and clear an older staged candidate")
	testing.expect(t, !gallery_typed_style_candidate_adopt(&app, &rt, &pending) &&
		app.typed_style_active == active_before,
		"the older valid candidate must remain ineligible after a newer invalid request")
}

@(test)
test_gallery_return_to_active_typed_values_supersedes_pending_candidate :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok, "the Gallery app fixture should initialize its text buffer") { return }
	defer ui.text_buffer_destroy(&app.name)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 640})
	defer alicorn.destroy_runtime(&rt)
	gallery_initialize(&app, ui.Application_Context(&rt))
	defer gallery_stop(&app)
	if !testing.expect(t, gallery_typed_style_test_install_theme(&app, &rt), "the fixture theme should register") { return }

	app.typed_style_draft.radius = 9
	if !testing.expect(t, gallery_typed_style_stage(&app), "the older valid edit should stage") { return }
	pending := app.typed_style_candidate
	active_before := app.typed_style_active
	generation_before_reset := app.latest_request_generation
	app.typed_style_draft = app.typed_style_active

	if !testing.expect(t, !gallery_typed_style_stage(&app), "returning to the active values should be a no-op") { return }
	request_generation_after_reset := app.latest_request_generation
	testing.expect(t, request_generation_after_reset > generation_before_reset &&
		!app.typed_style_candidate_pending && !app.typed_style_candidate.valid,
		"a newer same-value request must supersede and clear an older staged candidate")
	testing.expect(t, !gallery_typed_style_candidate_adopt(&app, &rt, &pending) &&
		app.typed_style_active == active_before,
		"the older changed appearance must not be adopted after the user returns to active values")
}

@(test)
test_gallery_theme_metadata_only_reload_keeps_appearance_generation :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok, "the Gallery app fixture should initialize") { return }
	defer ui.text_buffer_destroy(&app.name)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 640})
	defer alicorn.destroy_runtime(&rt)
	gallery_initialize(&app, ui.Application_Context(&rt))
	defer gallery_stop(&app)
	if !testing.expect(t, gallery_typed_style_test_install_theme(&app, &rt), "the compiled fixture theme should register") { return }

	theme_generation := app.theme_generation
	typed_generation := app.typed_style_generation
	before := gallery_typed_style_test_describe(&rt, app.registered_theme)
	old_token_offset := app.active_output.parsed.source.tokens[0].span.start_offset
	candidate := theme.theme_compile_json(
		GALLERY_TYPED_STYLE_TEST_THEME_COMPACT,
		"<typed-style-test>",
		app.allocator,
	)
	defer theme.theme_json_compile_output_destroy(&candidate, app.allocator)
	if !testing.expect(t, candidate.ok, "the metadata-only candidate should compile") { return }
	testing.expect(t,
		candidate.compiled.theme.content_signature == app.active_output.compiled.theme.content_signature,
		"the source-format edit should preserve the compiled appearance signature")

	if !testing.expect(t, gallery_theme_output_adopt(&app, &rt, &candidate),
		"a semantically unchanged theme candidate should refresh compiler metadata") { return }
	after := gallery_typed_style_test_describe(&rt, app.registered_theme)
	testing.expect(t, !candidate.ok && app.active_output.parsed.source_path == "<typed-style-test>" &&
		app.active_output.parsed.source.tokens[0].span.start_offset != old_token_offset,
		"the new compiler provenance should replace the old owned metadata")
	testing.expect(t, app.theme_generation == theme_generation && app.typed_style_generation == typed_generation,
		"metadata-only reload must not advance Gallery appearance generations")
	testing.expect(t, before.target == after.target && before.cache_state == after.cache_state,
		"metadata-only reload must preserve the resolved target and cache state")
}
