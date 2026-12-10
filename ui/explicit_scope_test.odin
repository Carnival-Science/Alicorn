#+build !js
package ui

import "core:fmt"
import "core:strings"
import "core:testing"
import odin_runtime "base:runtime"
import alicorn "alicorn:runtime"

// Issue #303: explicit begin/end composition scopes.
//
// The lexical helpers close at the end of the block that called them. These
// fixtures pin the supported alternative for a procedure that owns its
// container: what it shares with the lexical form, how it fails, how an early
// exit behaves, and the wrapped-helper mistake it replaces.

// SCOPE_SITE pins the caller location so lexical and explicit forms hash the
// same identity input; distinct keys keep the nodes apart.
SCOPE_SITE :: odin_runtime.Source_Code_Location{file_path="explicit_scope_fixture.odin", line=1, column=1, procedure="fixture"}
SCOPE_FILL :: alicorn.Color{0.1, 0.2, 0.3, 1}

scope_text :: proc(ctx: ^UI, value, key: string) {
	_ = text(ctx, value, key=key, loc=SCOPE_SITE)
}

scope_frame_begin :: proc(rt: ^alicorn.Runtime) -> (ctx: UI, root: alicorn.Node_ID, ok: bool) {
	alicorn.invalidate_root(rt, "explicit scope fixture")
	built: bool
	ctx, built = alicorn.begin_frame(rt)
	if !built { return }
	root = alicorn.container_begin(&ctx, .Root, label="scope-root", key="scope-root",
		style=alicorn.layout_style(.Column, width=-1, height=-1, padding=8, gap=4))
	return ctx, root, root != 0
}

scope_frame_end :: proc(ctx: ^UI) {
	alicorn.container_end(ctx)
	alicorn.end_frame(ctx)
}

scope_bounds :: proc(rt: ^alicorn.Runtime, key: UI_Key, kind: alicorn.Node_Kind) -> (alicorn.Rect, alicorn.Node_ID) {
	id, found := alicorn.node_by_key(rt, key, kind)
	if !found { return {}, 0 }
	info, _ := alicorn.node_info(rt, id)
	return info.bounds, id
}

// ---- the wrapped-helper trap and its supported alternative ------------------

// wrapped_lexical_panel is the mistake: the deferred end runs when this
// procedure returns, before the caller can describe children.
wrapped_lexical_panel :: proc(ctx: ^UI, loc := SCOPE_SITE) -> bool {
	return panel(ctx, key="section", padding=12, fill=SCOPE_FILL, loc=loc)
}

// owned_explicit_panel is the repair: the procedure owns the panel through
// begin/end and describes its own children.
owned_explicit_panel :: proc(ctx: ^UI, loc := SCOPE_SITE) {
	scope, ok := panel_begin(ctx, key="section", padding=12, fill=SCOPE_FILL, loc=loc)
	defer panel_end(ctx, scope)
	if !ok { return }
	scope_text(ctx, "child", "child")
}

@(test)
test_wrapped_lexical_panel_flattens_and_explicit_scope_owns_children :: proc(t: ^testing.T) {
	// Old behaviour, reproduced: the panel closes empty and the child becomes a
	// sibling at the parent's content origin.
	wrapped := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&wrapped)
	{
		ctx, _, ok := scope_frame_begin(&wrapped)
		if !testing.expect(t, ok, "wrapped fixture should open its frame") { return }
		if wrapped_lexical_panel(&ctx) { scope_text(&ctx, "child", "child") }
		scope_frame_end(&ctx)
	}
	panel_bounds, panel_id := scope_bounds(&wrapped, "section", .Container)
	child_bounds, child_id := scope_bounds(&wrapped, "child", .Text)
	child_info, _ := alicorn.node_info(&wrapped, child_id)
	testing.expect(t, panel_id != 0 && child_id != 0, "both nodes are described")
	testing.expect(t, child_info.parent != panel_id, "the wrapped panel does not own its child")
	testing.expect_value(t, panel_bounds.h, f32(24)) // padding only
	testing.expect(t, child_bounds.x < panel_bounds.x+12, "the child sits at the parent's origin, not the padded one")
	testing.expect(t, !wrapped.hard_error, "the wrapped form compiles and runs without a diagnostic")

	// Supported alternative: the explicit scope owns its child at the padded origin.
	owned := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&owned)
	{
		ctx, _, ok := scope_frame_begin(&owned)
		if !testing.expect(t, ok, "owned fixture should open its frame") { return }
		owned_explicit_panel(&ctx)
		scope_frame_end(&ctx)
	}
	owned_panel, owned_id := scope_bounds(&owned, "section", .Container)
	owned_child, owned_child_id := scope_bounds(&owned, "child", .Text)
	owned_child_info, _ := alicorn.node_info(&owned, owned_child_id)
	testing.expect_value(t, owned_child_info.parent, owned_id)
	testing.expect_value(t, owned_child.x, owned_panel.x+12)
	testing.expect_value(t, owned_child.y, owned_panel.y+12)
	testing.expect(t, owned_panel.h > 24, "the fit-content panel measures its child plus padding")
	testing.expect(t, !owned.hard_error, "the explicit form is balanced")
}

@(test)
test_wrapped_helper_is_indistinguishable_from_a_valid_empty_panel :: proc(t: ^testing.T) {
	// Why the wrapped form is documented rather than diagnosed: its description
	// equals a legitimate empty panel followed by a sibling, which authors write
	// for swatches and dividers. The runtime sees the same nodes either way.
	describe_wrapped := proc(rt: ^alicorn.Runtime) {
		ctx, _, ok := scope_frame_begin(rt)
		if !ok { return }
		if wrapped_lexical_panel(&ctx) { scope_text(&ctx, "child", "child") }
		scope_frame_end(&ctx)
	}
	describe_empty := proc(rt: ^alicorn.Runtime) {
		ctx, _, ok := scope_frame_begin(rt)
		if !ok { return }
		if panel(&ctx, key="section", padding=12, fill=SCOPE_FILL, loc=SCOPE_SITE) {}
		scope_text(&ctx, "child", "child")
		scope_frame_end(&ctx)
	}
	a := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&a)
	b := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&b)
	describe_wrapped(&a)
	describe_empty(&b)
	testing.expect_value(t, scope_tree_text(&a), scope_tree_text(&b))
	testing.expect(t, !a.hard_error && !b.hard_error, "neither is an error, so neither can be diagnosed without penalizing the valid form")
}

// scope_tree_text renders node identity, parentage, kind and geometry for a
// stable comparison of two runtimes.
scope_tree_text :: proc(rt: ^alicorn.Runtime) -> string {
	sb := strings.builder_make(allocator=context.temp_allocator)
	for id in rt.order {
		info, found := alicorn.node_info(rt, id)
		if !found { continue }
		fmt.sbprintf(&sb, "%d parent=%d kind=%v bounds=%v hit=%v\n", info.id, info.parent, info.kind, info.bounds, info.hit_bounds)
	}
	view, _ := alicorn.paint_display_list(rt)
	for command in view.commands { fmt.sbprintf(&sb, "paint %v\n", command) }
	return strings.to_string(sb)
}

// ---- lexical/explicit equivalence --------------------------------------------

@(test)
test_row_column_panel_begin_match_lexical_nodes_and_paint :: proc(t: ^testing.T) {
	describe := proc(rt: ^alicorn.Runtime, explicit: bool) {
		ctx, _, ok := scope_frame_begin(rt)
		if !ok { return }
		if explicit {
			outer, outer_ok := panel_begin(&ctx, key="outer", padding=10, gap=6, radius=4, fill=SCOPE_FILL, loc=SCOPE_SITE)
			if outer_ok {
				scope_text(&ctx, "title", "title")
				row, row_ok := row_begin(&ctx, key="row", gap=5, height=20, loc=SCOPE_SITE)
				if row_ok {
					scope_text(&ctx, "a", "a")
					scope_text(&ctx, "b", "b")
				}
				row_end(&ctx, row)
				column, column_ok := column_begin(&ctx, key="column", padding=3, loc=SCOPE_SITE)
				if column_ok { scope_text(&ctx, "c", "c") }
				column_end(&ctx, column)
			}
			panel_end(&ctx, outer)
		} else {
			if panel(&ctx, key="outer", padding=10, gap=6, radius=4, fill=SCOPE_FILL, loc=SCOPE_SITE) {
				scope_text(&ctx, "title", "title")
				if row(&ctx, key="row", gap=5, height=20, loc=SCOPE_SITE) {
					scope_text(&ctx, "a", "a")
					scope_text(&ctx, "b", "b")
				}
				if column(&ctx, key="column", padding=3, loc=SCOPE_SITE) { scope_text(&ctx, "c", "c") }
			}
		}
		scope_frame_end(&ctx)
	}
	lexical := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&lexical)
	explicit := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&explicit)
	describe(&lexical, false)
	describe(&explicit, true)
	testing.expect(t, len(lexical.order) > 6, "the fixture describes a nested tree")
	testing.expect_value(t, scope_tree_text(&explicit), scope_tree_text(&lexical))
	testing.expect(t, !lexical.hard_error && !explicit.hard_error, "both forms are balanced")
	testing.expect_value(t, len(explicit.stack), 0)
	testing.expect_value(t, len(explicit.identity_stack), 0)
}

@(test)
test_scope_returns_the_motion_owner_and_current_container_query_agrees :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	_ = alicorn.motion_clock_set_time(&rt, 1_000_000)
	ctx, root, ok := scope_frame_begin(&rt)
	if !testing.expect(t, ok, "frame opens") { return }
	testing.expect_value(t, current_container(&ctx), root)
	target := Motion_Target{opacity=1, has_opacity=true}

	scope, begun := panel_begin(&ctx, key="reveal", padding=8, fill=SCOPE_FILL)
	defer panel_end(&ctx, scope)
	testing.expect(t, begun && scope_is_open(scope) && scope.kind == .Panel, "begin reports the opened scope")
	testing.expect_value(t, current_container(&ctx), scope.node)
	testing.expect_value(t, motion(&ctx, scope.node, target, .Reveal, Motion_Vector2{0, 6}), alicorn.Motion_Runtime_Status.Ok)

	// A lexical helper reaches the same owner through the query, no stack access.
	if row(&ctx, key="lexical-row", height=20) {
		testing.expect_value(t, motion_continuity(&ctx, current_container(&ctx)), alicorn.Motion_Runtime_Status.Ok)
	}
	panel_end(&ctx, scope)
	testing.expect_value(t, current_container(&ctx), root)
	scope = {} // the deferred end becomes a no-op: the scope is already closed
	scope_frame_end(&ctx)
	testing.expectf(t, !rt.hard_error, "motion through the public handle is balanced: %s", rt.diagnostic)
}

@(test)
test_current_container_is_zero_outside_a_description :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 100, 100})
	defer alicorn.destroy_runtime(&rt)
	ctx := UI{runtime=&rt}
	testing.expect_value(t, current_container(&ctx), alicorn.Node_ID(0))
	testing.expect_value(t, current_container(nil), alicorn.Node_ID(0))
}

// ---- early exits, failed begin and misuse ------------------------------------

scope_early_exit_section :: proc(ctx: ^UI, bail: bool) {
	scope, ok := column_begin(ctx, key="early", padding=4, loc=SCOPE_SITE)
	defer column_end(ctx, scope)
	if !ok { return }
	scope_text(ctx, "before", "before")
	if bail { return }
	scope_text(ctx, "after", "after")
}

@(test)
test_deferred_end_balances_early_return_and_failed_begin :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	{
		ctx, _, ok := scope_frame_begin(&rt)
		if !testing.expect(t, ok, "frame opens") { return }
		scope_early_exit_section(&ctx, true)
		// Same identity again: begin fails with the existing repeated-identity
		// diagnostic; the deferred end of the zero scope must close nothing.
		scope_early_exit_section(&ctx, false)
		testing.expect_value(t, len(rt.stack), 1) // only the root remains open
		scope_frame_end(&ctx)
	}
	_, before := scope_bounds(&rt, "before", .Text)
	_, after := scope_bounds(&rt, "after", .Text)
	testing.expect(t, before != 0 && after == 0, "the early return skipped the later child; the failed begin described nothing")
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "Repeated widget identity"),
		"the failed begin reports the shared identity diagnostic")
	testing.expect(t, !strings.contains(rt.diagnostic, "ui.column_end"), "the zero scope's end adds no diagnostic of its own")
	testing.expect_value(t, len(rt.stack), 0)
}

@(test)
test_end_in_the_wrong_place_closes_nothing_and_reports :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	ctx, root, ok := scope_frame_begin(&rt)
	if !testing.expect(t, ok, "frame opens") { return }
	outer, _ := column_begin(&ctx, key="outer")
	inner, _ := row_begin(&ctx, key="inner")
	depth := len(rt.stack)

	// Out of order: the outer scope cannot close while the inner one is open.
	column_end(&ctx, outer)
	testing.expect_value(t, len(rt.stack), depth)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "ui.column_end") &&
		strings.contains(rt.diagnostic, "unclosed inner container"), "the skipped inner scope is named")

	// The right order still works afterwards.
	row_end(&ctx, inner)
	testing.expect_value(t, len(rt.stack), depth-1)
	column_end(&ctx, outer)
	testing.expect_value(t, len(rt.stack), depth-2)

	// Repeated end: nothing else is popped.
	column_end(&ctx, outer)
	testing.expect_value(t, len(rt.stack), depth-2)
	testing.expect_value(t, current_container(&ctx), root)
	testing.expect(t, strings.contains(rt.diagnostic, "not the innermost open container"), "the repeated end is reported")
	scope_frame_end(&ctx)
}

@(test)
test_end_with_an_open_key_scope_inside_reports_and_does_not_unbalance_identity :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	ctx, _, ok := scope_frame_begin(&rt)
	if !testing.expect(t, ok, "frame opens") { return }
	scope, _ := row_begin(&ctx, key="holder")
	identity_depth := len(rt.identity_stack)
	testing.expect(t, alicorn.key_scope_begin(&ctx, key_string("leaked")), "the inner key scope opens")
	row_end(&ctx, scope)
	testing.expect_value(t, len(rt.stack), 2)
	testing.expect_value(t, len(rt.identity_stack), identity_depth+1)
	testing.expect(t, strings.contains(rt.diagnostic, "unclosed key_scope or component"), "the leaked identity scope is named")
	alicorn.key_scope_end(&ctx)
	row_end(&ctx, scope)
	testing.expect_value(t, len(rt.stack), 1)
	scope_frame_end(&ctx)
}

@(test)
test_mismatched_end_kind_is_rejected_and_closes_nothing :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	ctx, _, ok := scope_frame_begin(&rt)
	if !testing.expect(t, ok, "frame opens") { return }
	scope, _ := panel_begin(&ctx, key="p")
	depth := len(rt.stack)
	row_end(&ctx, scope)
	testing.expect_value(t, len(rt.stack), depth)
	testing.expect_value(t, current_container(&ctx), scope.node)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "ui.panel_end") &&
		strings.contains(rt.diagnostic, "Nothing was closed"), "the diagnostic names the right end and says nothing closed")
	// The matching end still works afterwards.
	panel_end(&ctx, scope)
	testing.expect_value(t, len(rt.stack), depth-1)
	scope_frame_end(&ctx)
}

@(test)
test_unclosed_scope_is_reported_once_at_end_of_frame_and_repaired :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	{
		ctx, _, ok := scope_frame_begin(&rt)
		if !testing.expect(t, ok, "frame opens") { return }
		_, _ = panel_begin(&ctx, key="forgotten")
		scope_frame_end(&ctx)
	}
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "unbalanced container or identity scope at end_frame"),
		"the forgotten end is a hard error")
	// The next description starts clean.
	ctx, _, ok := scope_frame_begin(&rt)
	if !testing.expect(t, ok, "the next frame opens") { return }
	testing.expect_value(t, len(rt.stack), 1)
	scope_frame_end(&ctx)
}

@(test)
test_scope_closed_after_its_description_is_a_hard_error_not_a_pop :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	stale: Scope
	{
		ctx, _, ok := scope_frame_begin(&rt)
		if !testing.expect(t, ok, "frame opens") { return }
		stale, _ = column_begin(&ctx, key="stale")
		column_end(&ctx, stale)
		scope_frame_end(&ctx)
	}
	ctx, _, ok := scope_frame_begin(&rt)
	if !testing.expect(t, ok, "the next frame opens") { return }
	column_end(&ctx, stale)
	testing.expect_value(t, len(rt.stack), 1)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "ui.column_end"), "closing a stale scope is reported")
	scope_frame_end(&ctx)
}

// Retained identities persist across descriptions, so the stale scope's node id
// and both stack depths match the container the next description opens at the
// same place. Only the description generation tells them apart.
@(test)
test_stale_scope_cannot_close_the_same_keyed_container_reopened_later :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	stale: Scope
	{
		ctx, _, ok := scope_frame_begin(&rt)
		if !testing.expect(t, ok, "frame opens") { return }
		stale, _ = panel_begin(&ctx, key="same", loc=SCOPE_SITE)
		panel_end(&ctx, stale)
		scope_frame_end(&ctx)
	}
	ctx, _, ok := scope_frame_begin(&rt)
	if !testing.expect(t, ok, "the next frame opens") { return }
	fresh, fresh_ok := panel_begin(&ctx, key="same", loc=SCOPE_SITE)
	if !testing.expect(t, fresh_ok, "the same keyed panel opens again") { return }
	testing.expect_value(t, fresh.node, stale.node)
	testing.expect_value(t, fresh.stack.depth, stale.stack.depth)
	testing.expect_value(t, fresh.stack.identity_depth, stale.stack.identity_depth)
	depth := len(rt.stack)
	panel_end(&ctx, stale)
	testing.expect_value(t, len(rt.stack), depth)
	testing.expect_value(t, current_container(&ctx), fresh.node)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "earlier description"), "the stale scope names its description")
	// The current description's own scope closes normally.
	panel_end(&ctx, fresh)
	testing.expect_value(t, len(rt.stack), depth-1)
	scope_frame_end(&ctx)
}

@(test)
test_scope_from_another_runtime_is_rejected :: proc(t: ^testing.T) {
	a := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&a)
	b := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&b)
	ctx_a, _, ok_a := scope_frame_begin(&a)
	if !testing.expect(t, ok_a, "runtime a opens a frame") { return }
	ctx_b, _, ok_b := scope_frame_begin(&b)
	if !testing.expect(t, ok_b, "runtime b opens a frame") { return }
	// Identical keys, call sites and stack positions: only the owner differs.
	scope_a, _ := row_begin(&ctx_a, key="same", loc=SCOPE_SITE)
	scope_b, _ := row_begin(&ctx_b, key="same", loc=SCOPE_SITE)
	testing.expect_value(t, scope_a.node, scope_b.node)
	depth_a, depth_b := len(a.stack), len(b.stack)
	row_end(&ctx_b, scope_a)
	row_end(&ctx_a, scope_b)
	testing.expect_value(t, len(a.stack), depth_a)
	testing.expect_value(t, len(b.stack), depth_b)
	testing.expect(t, a.hard_error && strings.contains(a.diagnostic, "different Runtime"), "a reports the foreign scope")
	testing.expect(t, b.hard_error && strings.contains(b.diagnostic, "different Runtime"), "b reports the foreign scope")
	row_end(&ctx_a, scope_a)
	row_end(&ctx_b, scope_b)
	testing.expect_value(t, len(a.stack), depth_a-1)
	testing.expect_value(t, len(b.stack), depth_b-1)
	scope_frame_end(&ctx_a)
	scope_frame_end(&ctx_b)
}

@(test)
test_explicit_scope_helpers_accept_nil_context :: proc(t: ^testing.T) {
	scope, ok := row_begin(nil)
	testing.expect(t, !ok && !scope_is_open(scope), "begin without a context opens nothing")
	row_end(nil, scope)
	panel_end(nil, Scope{node=1})
	column_end(nil, Scope{})
}

@(test)
test_explicit_scope_invalid_sizing_fails_like_the_lexical_panel :: proc(t: ^testing.T) {
	bad := Sizing{width=percent(-5)}
	describe := proc(rt: ^alicorn.Runtime, explicit: bool, bad: Sizing) -> (opened: bool) {
		ctx, _, ok := scope_frame_begin(rt)
		if !ok { return }
		if explicit {
			scope, begun := panel_begin(&ctx, key="bad", sizing=bad, loc=SCOPE_SITE)
			opened = begun
			panel_end(&ctx, scope)
		} else {
			if panel(&ctx, key="bad", sizing=bad, loc=SCOPE_SITE) { opened = true }
		}
		scope_frame_end(&ctx)
		return
	}
	lexical := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&lexical)
	explicit := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&explicit)
	testing.expect(t, !describe(&lexical, false, bad), "the lexical panel rejects the declaration")
	testing.expect(t, !describe(&explicit, true, bad), "the explicit panel rejects the declaration")
	testing.expect(t, lexical.hard_error && explicit.hard_error, "both report")
	testing.expect_value(t, explicit.diagnostic, lexical.diagnostic)
}
