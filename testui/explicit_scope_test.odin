package testui

// #303: the explicit begin/end scopes behave exactly like the lexical helpers
// through the ordinary host. The same section is described twice, once with
// `if ui.panel/row/column {}` and once from a procedure that owns its container
// with `ui.panel_begin/panel_end`. Caller locations are pinned so identity
// inputs match; every comparison is between two independently opened handles
// stepped through the same inputs.

import "core:fmt"
import "core:strings"
import "core:testing"
import odin_runtime "base:runtime"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

SCOPE_PAIR_SITE :: odin_runtime.Source_Code_Location{file_path="scope_pair_fixture.odin", line=1, column=1, procedure="fixture"}

Scope_Pair_Mode :: enum { Lexical, Explicit }

Scope_Pair_App :: struct {
	mode: Scope_Pair_Mode,
	expanded: bool,
	toggles: int,
	// early makes the section return after its header.
	early: bool,
	// duplicate describes a second section with the first one's identity.
	duplicate: bool,
	text_scale: f32,
}

scope_pair_text :: proc(ctx: ^ui.UI, value: string, key: string) {
	_ = ui.text(ctx, value, key=key, loc=SCOPE_PAIR_SITE)
}

scope_pair_body :: proc(app: ^Scope_Pair_App, ctx: ^ui.UI) {
	scope_pair_text(ctx, "Output device", "label-device")
	if ui.row(ctx, key="device-row", gap=8, loc=SCOPE_PAIR_SITE) {
		scope_pair_text(ctx, "Built-in speakers", "device-name")
		if ui.panel(ctx, key="device-chip", padding=4, loc=SCOPE_PAIR_SITE) { scope_pair_text(ctx, "48 kHz", "device-rate") }
	}
	scope_pair_text(ctx, "A longer explanatory sentence that wraps when the viewport is compact or the text is enlarged.", "help")
}

// scope_pair_section_lexical is the section described with the lexical helpers.
scope_pair_section_lexical :: proc(app: ^Scope_Pair_App, ctx: ^ui.UI) {
	if ui.panel(ctx, key="section", padding=12, gap=8, loc=SCOPE_PAIR_SITE) {
		if ui.row(ctx, key="header", gap=8, align=.Center, loc=SCOPE_PAIR_SITE) {
			scope_pair_text(ctx, "Audio", "title")
			if ui.button(ctx, "Toggle", key="toggle", loc=SCOPE_PAIR_SITE) {
				app.expanded = !app.expanded
				app.toggles += 1
			}
		}
		if app.early { return }
		if app.expanded {
			if ui.column(ctx, key="body", gap=4, loc=SCOPE_PAIR_SITE) { scope_pair_body(app, ctx) }
		}
	}
}

// scope_pair_section_explicit is the same section in a procedure that owns its
// panel, header row and body column through begin/end and defer.
scope_pair_section_explicit :: proc(app: ^Scope_Pair_App, ctx: ^ui.UI) {
	section, section_ok := ui.panel_begin(ctx, key="section", padding=12, gap=8, loc=SCOPE_PAIR_SITE)
	defer ui.panel_end(ctx, section)
	if !section_ok { return }
	{
		header, header_ok := ui.row_begin(ctx, key="header", gap=8, align=.Center, loc=SCOPE_PAIR_SITE)
		defer ui.row_end(ctx, header)
		if header_ok {
			scope_pair_text(ctx, "Audio", "title")
			if ui.button(ctx, "Toggle", key="toggle", loc=SCOPE_PAIR_SITE) {
				app.expanded = !app.expanded
				app.toggles += 1
			}
		}
	}
	if app.early { return }
	if app.expanded {
		body, body_ok := ui.column_begin(ctx, key="body", gap=4, loc=SCOPE_PAIR_SITE)
		defer ui.column_end(ctx, body)
		if body_ok { scope_pair_body(app, ctx) }
	}
}

scope_pair_render :: proc(app: ^Scope_Pair_App, ctx: ^ui.UI) {
	environment := alicorn.Style_Environment{text_scale=app.text_scale}
	scope := alicorn.Style_Environment_Scope{}
	if app.text_scale > 0 { scope = alicorn.style_environment_push(ctx, environment) }
	defer if scope.active { alicorn.style_environment_pop(ctx, scope) }
	if ui.column(ctx, key="page", padding=8, gap=6, loc=SCOPE_PAIR_SITE) {
		switch app.mode {
		case .Lexical:
			scope_pair_section_lexical(app, ctx)
			if app.duplicate { scope_pair_section_lexical(app, ctx) }
		case .Explicit:
			scope_pair_section_explicit(app, ctx)
			if app.duplicate { scope_pair_section_explicit(app, ctx) }
		}
		scope_pair_text(ctx, fmt.tprintf("Toggled %d times", app.toggles), "toggles")
	}
}

// scope_pair_observation renders everything a user or assistive technology can
// observe: node identity and geometry, paint, and the semantic tree.
scope_pair_observation :: proc(handle: ^Test_Handle(Scope_Pair_App)) -> string {
	rt := handle.runtime
	sb := strings.builder_make(allocator=context.temp_allocator)
	for id in rt.order {
		info, found := alicorn.node_info(rt, id)
		if !found { continue }
		fmt.sbprintf(&sb, "node %d parent=%d kind=%v bounds=%v hit=%v focusable=%v\n",
			info.id, info.parent, info.kind, info.bounds, info.hit_bounds, info.focusable)
	}
	view, _ := alicorn.paint_display_list(rt)
	for command in view.commands { fmt.sbprintf(&sb, "paint %v\n", command) }
	snapshot := alicorn.semantic_snapshot(rt, context.temp_allocator)
	for node in snapshot.nodes {
		fmt.sbprintf(&sb, "semantic id=%v role=%v label=%q value=%q states=%v actions=%v bounds=%v\n",
			node.id, node.role, node.label, node.value, node.states, node.actions, node.bounds)
	}
	fmt.sbprintf(&sb, "hard_error=%v diagnostic=%q\n", rt.hard_error, rt.diagnostic)
	return strings.to_string(sb)
}

scope_pair_open :: proc(app: ^Scope_Pair_App, mode: Scope_Pair_Mode, width, height: int) -> (Test_Handle(Scope_Pair_App), Status) {
	app.mode = mode
	return open(app, scope_pair_render, width=width, height=height, check_overflow=false)
}

// scope_pair_compare opens both modes, applies the same steps, and compares the
// complete observation after each.
scope_pair_compare :: proc(t: ^testing.T, name: string, configure: proc(app: ^Scope_Pair_App), width, height: int) -> (ok: bool, observation: string) {
	lexical_app, explicit_app: Scope_Pair_App
	lexical_app.expanded, explicit_app.expanded = true, true
	if configure != nil { configure(&lexical_app); configure(&explicit_app) }
	lexical, status_a := scope_pair_open(&lexical_app, .Lexical, width, height)
	if !testing.expectf(t, status_a == .Ok || status_a == .Hard_Error, "%s: lexical handle opens: %v", name, status_a) { return }
	defer close(&lexical)
	explicit, status_b := scope_pair_open(&explicit_app, .Explicit, width, height)
	if !testing.expectf(t, status_b == .Ok || status_b == .Hard_Error, "%s: explicit handle opens: %v", name, status_b) { return }
	defer close(&explicit)
	testing.expectf(t, status_a == status_b, "%s: both forms report the same turn status (%v vs %v)", name, status_a, status_b)
	observation_a, observation_b := scope_pair_observation(&lexical), scope_pair_observation(&explicit)
	if !testing.expectf(t, observation_a == observation_b, "%s: observation differs\nlexical:\n%s\nexplicit:\n%s", name, observation_a, observation_b) {
		return
	}
	observation = strings.clone(observation_a, context.temp_allocator)
	testing.expectf(t, len(lexical.runtime.stack) == 0 && len(explicit.runtime.stack) == 0 &&
		len(lexical.runtime.identity_stack) == 0 && len(explicit.runtime.identity_stack) == 0,
		"%s: scope stacks are balanced after a turn", name)
	return true, observation
}

@(test)
test_explicit_and_lexical_sections_match_in_ordinary_and_compact_viewports :: proc(t: ^testing.T) {
	_, _ = scope_pair_compare(t, "ordinary", nil, 640, 480)
	_, _ = scope_pair_compare(t, "compact", nil, 240, 200)
}

@(test)
test_explicit_and_lexical_sections_match_with_enlarged_text :: proc(t: ^testing.T) {
	enlarge :: proc(app: ^Scope_Pair_App) { app.text_scale = 1.5 }
	_, _ = scope_pair_compare(t, "text 1.5 at ordinary size", enlarge, 640, 480)
	_, _ = scope_pair_compare(t, "text 1.5 compact", enlarge, 240, 200)
}

@(test)
test_explicit_and_lexical_sections_match_after_early_return :: proc(t: ^testing.T) {
	_, _ = scope_pair_compare(t, "early return", proc(app: ^Scope_Pair_App) { app.early = true }, 640, 480)
}

@(test)
test_explicit_and_lexical_sections_match_when_begin_fails :: proc(t: ^testing.T) {
	// The repeated section identity is the shared hard error; the zero scope's
	// deferred end must add nothing, so the two forms still observe the same.
	ok, observation := scope_pair_compare(t, "failed begin", proc(app: ^Scope_Pair_App) { app.duplicate = true }, 640, 480)
	testing.expect(t, ok && strings.contains(observation, "hard_error=true") && strings.contains(observation, "Repeated widget identity"),
		"the fixture really exercises a failed begin")
}

@(test)
test_explicit_and_lexical_sections_match_through_interaction :: proc(t: ^testing.T) {
	lexical_app, explicit_app: Scope_Pair_App
	lexical_app.expanded, explicit_app.expanded = true, true
	lexical, status_a := scope_pair_open(&lexical_app, .Lexical, 640, 480)
	explicit, status_b := scope_pair_open(&explicit_app, .Explicit, 640, 480)
	if !testing.expect(t, status_a == .Ok && status_b == .Ok, "both handles open") { return }
	defer close(&lexical)
	defer close(&explicit)
	for round in 0..<3 {
		for handle in ([2]^Test_Handle(Scope_Pair_App){&lexical, &explicit}) {
			found := find(handle, Query{role=.Button, name="Toggle", match_role=true, match_name=true})
			if !testing.expectf(t, found.match == .Unique, "round %d: one Toggle button", round) {
				destroy_find_result(&found)
				return
			}
			status := click(handle, &found.element)
			destroy_find_result(&found)
			testing.expectf(t, status == .Ok, "round %d: click: %v", round, status)
		}
		testing.expectf(t, lexical_app.toggles == explicit_app.toggles && explicit_app.toggles == round+1,
			"round %d: both forms handled the activation once (%d vs %d)", round, lexical_app.toggles, explicit_app.toggles)
		a, b := scope_pair_observation(&lexical), scope_pair_observation(&explicit)
		testing.expectf(t, a == b, "round %d: observation differs after interaction\nlexical:\n%s\nexplicit:\n%s", round, a, b)
	}
}

@(test)
test_explicit_scope_compact_viewport_keeps_children_inside_the_section :: proc(t: ^testing.T) {
	app := Scope_Pair_App{expanded=true, text_scale=1.5}
	handle, status := scope_pair_open(&app, .Explicit, 240, 400)
	if !testing.expectf(t, status == .Ok, "opens: %v", status) { return }
	defer close(&handle)
	section_id, section_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("section"), .Container)
	section_info, _ := alicorn.node_info(handle.runtime, section_id)
	testing.expect(t, section_found && section_info.bounds.w <= 240, "the section fits the compact viewport")
	for key in ([]string{"title", "device-name", "help"}) {
		id, found := alicorn.node_by_key(handle.runtime, alicorn.key_string(key), .Text)
		info, _ := alicorn.node_info(handle.runtime, id)
		testing.expectf(t, found && info.bounds.x >= section_info.bounds.x &&
			info.bounds.x+info.bounds.w <= section_info.bounds.x+section_info.bounds.w+0.5,
			"%s stays inside the padded section at compact width and enlarged text: %v within %v", key, info.bounds, section_info.bounds)
	}
}
