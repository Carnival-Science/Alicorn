#+build !js

package alicorn

import "core:fmt"
import "core:testing"

// Computed styles and region appearance revisions are dropped on ownership
// transitions rather than on every description. One node keeps its identity
// while its kind, semantic surface and region flag change; a second node is
// omitted, retired and recreated under the same key; and the selected theme is
// replaced in place. After every step the retained paint must match a fresh
// runtime, every computed style must belong to its node's current style
// family, and region revisions must exist exactly for active region nodes.

Style_Sidecar_State :: struct {
	kind: Node_Kind,
	surface: bool,
	region: bool,
	region_revision: u64,
	second_present: bool,
	theme: Style_Theme_ID,
}

STYLE_SIDECAR_SITE :: Source_Site{file="style_sidecar_ownership_test.odin", line=1, column=1, component="sidecar"}
STYLE_SIDECAR_SECOND_SITE :: Source_Site{file="style_sidecar_ownership_test.odin", line=2, column=1, component="sidecar"}

style_sidecar_describe :: proc(rt: ^Runtime, state: Style_Sidecar_State) {
	invalidate_root(rt, "style sidecar ownership fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("sidecar-root"), style=layout_style(.Column, width=-1, height=-1, gap=4))
	scope := style_environment_push(&ui, Style_Environment{theme=state.theme})
	id := emit(&ui, state.kind, STYLE_SIDECAR_SITE, label="Owner", key="owner", explicit_key=true,
		style=layout_style(width=120, height=28), is_region=state.region, region_revision=state.region_revision)
	if id != 0 && state.surface {
		rt.pending[len(rt.pending)-1].semantic_surface_style = Semantic_Surface_Style{
			defined=true, role=surface_core_color_role(.Surface),
		}
	}
	if state.second_present {
		_ = emit(&ui, .Checkbox, STYLE_SIDECAR_SECOND_SITE, label="Second", key="second", explicit_key=true,
			style=layout_style(width=120, height=28))
	}
	style_environment_pop(&ui, scope)
	container_end(&ui)
	end_frame(&ui)
	for _ in 0..<8 {
		frame, again := begin_frame(rt)
		if !again { break }
		end_frame(&frame)
	}
}

style_sidecar_family_owned :: proc(node: ^Node, family: Computed_Style_Family) -> bool {
	if node.has_semantic_surface && family == .Semantic_Surface { return true }
	switch family {
	case .Button: return node.kind == .Button
	case .Text_Field: return node.kind == .Text_Field
	case .Checkbox: return node.kind == .Checkbox
	case .Slider: return node.kind == .Slider
	case .Scrollbar: return node.kind == .Scroll_Region
	case .Semantic_Surface: return false
	}
	return false
}


style_sidecar_check :: proc(t: ^testing.T, rt: ^Runtime, state: Style_Sidecar_State, theme: Style_Theme, step: string) {
	for id, computed in rt.computed_styles {
		node, found := rt.nodes[id]
		testing.expectf(t, found && node.active && style_sidecar_family_owned(node, computed.family),
			"%s: computed style %v for node %d must belong to its current owner (found %v, kind %v, surface %v)",
			step, computed.family, id, found, found ? node.kind : Node_Kind.Root, found ? node.has_semantic_surface : false)
	}
	region_nodes := 0
	for _, node in rt.nodes {
		if !node.active || !node.region { continue }
		region_nodes += 1
		_, has_revision := rt.region_appearance_revisions[node.id]
		testing.expectf(t, has_revision, "%s: active region node %d must keep its appearance revision", step, node.id)
	}
	testing.expectf(t, len(rt.region_appearance_revisions) == region_nodes,
		"%s: region appearance revisions (%d) must exist only for active region nodes (%d)",
		step, len(rt.region_appearance_revisions), region_nodes)

	fresh := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&fresh)
	fresh_state := state
	fresh_state.theme = style_theme_register(&fresh, theme)
	style_sidecar_describe(&fresh, fresh_state)
	same := len(rt.order) == len(fresh.order)
	for index in 0..<min(len(rt.order), len(fresh.order)) {
		a, b := rt.nodes[rt.order[index]], fresh.nodes[fresh.order[index]]
		if a.id != b.id || a.bounds != b.bounds || fmt.tprint(a.paint[:]) != fmt.tprint(b.paint[:]) { same = false }
	}
	testing.expectf(t, same, "%s: retained order, bounds and paint must match a fresh runtime", step)
}

@(test)
test_style_sidecars_follow_ownership_transitions :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	theme := region_appearance_test_theme(Color{0.30, 0.45, 0.80, 1})
	state := Style_Sidecar_State{kind=.Checkbox, region_revision=1, second_present=true}
	state.theme = style_theme_register(&rt, theme)
	testing.expect(t, state.theme != 0, "the fixture theme should register")
	Step :: enum {
		Initial, Unchanged, Kind_To_Container, Kind_To_Slider, Surface_Added, Surface_Removed, Theme_Replaced,
		Kind_To_Button, Region_On, Region_Unchanged, Region_Off, Second_Omitted, Second_Recreated, Kind_To_Checkbox,
		Unchanged_Again,
	}
	for step in Step {
		switch step {
		case .Initial, .Unchanged, .Region_Unchanged, .Unchanged_Again:
		case .Kind_To_Container: state.kind = .Container
		case .Kind_To_Slider: state.kind = .Slider
		case .Surface_Added: state.kind = .Container; state.surface = true
		case .Surface_Removed: state.surface = false
		case .Theme_Replaced:
			theme = region_appearance_test_theme(Color{0.80, 0.25, 0.20, 1})
			testing.expect(t, style_theme_replace(&rt, state.theme, theme) == .Replaced, "the theme should be replaced in place")
		case .Kind_To_Button: state.kind = .Button
		case .Region_On: state.kind = .Container; state.region = true; state.region_revision += 1
		case .Region_Off: state.region = false
		case .Second_Omitted: state.second_present = false
		case .Second_Recreated: state.second_present = true
		case .Kind_To_Checkbox: state.kind = .Checkbox
		}
		style_sidecar_describe(&rt, state)
		testing.expectf(t, rt.diagnostic == "", "%v: unexpected diagnostic %q", step, rt.diagnostic)
		style_sidecar_check(t, &rt, state, theme, fmt.tprintf("%v", step))
	}
	// Checkbox and slider styles now stay cached across descriptions.
	hits_before := rt.stats.style_cache_hits
	invalidate_interaction_paint(&rt, rt.order[len(rt.order)-1])
	presentation, ready := begin_presentation_frame(&rt)
	if ready { end_presentation_frame(&presentation) }
	testing.expect(t, rt.stats.style_cache_hits > hits_before || !ready,
		"a repaint of an unchanged checkbox should reuse its computed style")
}
