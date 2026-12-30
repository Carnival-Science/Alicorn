package ui

import "core:fmt"
import alicorn "alicorn:runtime"

// Explicit composition scopes.
//
// row, column and panel are lexical: Odin closes them at the end of the block
// that called them, so they must be called directly as an if condition and
// their children described inside it. A procedure that wraps one closes it
// before the caller can describe children, and the children then lay out as
// siblings of the closed container (see docs/research/issue-206-fit-content-panel.md).
// That shape cannot be told apart from a valid empty container followed by
// siblings, so Alicorn does not try to diagnose it.
//
// row_begin, column_begin and panel_begin are the supported alternative for a
// procedure that owns its container. They share the lexical helpers'
// implementation, defaults, caller-location identity, styling and diagnostics
// and return a Scope: a small value naming the retained container, which is
// also the owner handle for motion. Close it with the matching end procedure,
// normally through defer:
//
//	section :: proc(ctx: ^ui.UI, model: ^Model) {
//		scope, ok := ui.panel_begin(ctx, padding=12, gap=8)
//		defer ui.panel_end(ctx, scope)
//		if !ok { return }
//		...children
//	}
//
// The end procedures are tolerant of the cases an early exit produces and strict
// about the rest:
//
//   - A zero Scope (begin failed, for example a repeated identity or invalid
//     sizing; it already reported a diagnostic) is a no-op, so `defer end` is
//     correct without checking the result first.
//   - Closing anything but the innermost open container (a repeated end, an end
//     in the wrong order, one that skips an unclosed inner scope, or one with an
//     unclosed key_scope or component inside it) records a hard authoring error
//     and closes nothing, so a stray end can never pop a container it does not own.
//   - A begin whose end never runs is reported once by end_frame's unbalanced
//     scope check, which also repairs the stacks for the next description.
//   - Ending a scope with the wrong helper (ui.row_end on a panel scope) is the
//     same rejected end: a hard error that closes nothing.
//   - A Scope belongs to the Runtime and the description that created it. Do not
//     store it across descriptions or pass it to another context: closing one
//     outside its description, in a later description (even when the same keyed
//     container is open again at the same depth), or on another Runtime is a hard
//     error that closes nothing.

Scope_Kind :: enum u8 {
	None,
	Row,
	Column,
	Panel,
	Layout,
	Surface,
	Scroll_Region,
	Scroll_Content,
	Virtual_List,
	Split,
	Split_Pane,
	Modal,
	Context_Menu,
	Button,
	Grid,
	Adaptive,
	Adaptive_Alternative,
}

// Scope names one explicit composition scope. node is the retained container's
// identity: pass it to ui.motion, ui.motion_continuity or the semantic binding
// helpers. The rest records the scope's stack position so its end can verify it
// is closing the right container.
Scope :: struct {
	node: Node_ID,
	kind: Scope_Kind,
	stack: alicorn.Open_Container_Scope,
}

// scope_is_open reports whether a begin call opened a scope.
scope_is_open :: proc(scope: Scope) -> bool {
	return scope.node != 0
}

// current_container returns the innermost open layout container of the
// description in progress, or zero outside one. It is the narrow supported
// query for attaching motion or semantics to a container a lexical helper just
// opened:
//
//	if ui.panel(ctx, padding=12) {
//		_ = ui.motion(ctx, ui.current_container(ctx), target, .Reveal)
//	}
//
// It is read-only and reveals no other Runtime state.
current_container :: proc(ctx: ^UI) -> Node_ID {
	if ctx == nil || ctx.runtime == nil { return 0 }
	return alicorn.current_node_parent(ctx)
}

@(private)
scope_make :: proc(ctx: ^UI, id: Node_ID, kind: Scope_Kind) -> (Scope, bool) {
	if id == 0 { return {}, false }
	return Scope{node=id, kind=kind, stack=alicorn.container_scope_record(ctx, id)}, true
}

@(private)
scope_kind_name :: proc(kind: Scope_Kind) -> string {
	switch kind {
	case .Row:    return "row"
	case .Column: return "column"
	case .Panel:  return "panel"
	case .Layout: return "layout"
	case .Surface: return "surface"
	case .Scroll_Region: return "scroll_region"
	case .Scroll_Content: return "scroll_content"
	case .Virtual_List: return "virtual_list"
	case .Split: return "split"
	case .Split_Pane: return "split_pane"
	case .Modal: return "modal"
	case .Context_Menu: return "context_menu"
	case .Button: return "button"
	case .Grid: return "grid"
	case .Adaptive: return "adaptive"
	case .Adaptive_Alternative: return "adaptive_alternative"
	case .None:   return "none"
	}
	return "none"
}

// scope_check verifies that scope is the innermost open scope of this kind
// without closing anything, for ends that do more than pop one container.
@(private)
scope_check :: proc(ctx: ^UI, scope: Scope, kind: Scope_Kind, api: string) -> bool {
	if scope.node == 0 { return false }
	if ctx == nil || ctx.runtime == nil { return false }
	if scope.kind != kind {
		// Misuse closes nothing, like every other rejected end: the scope stays
		// open, so the matching end (or end_frame's balance check) still finds it.
		alicorn.append_diagnostic(ctx.runtime, fmt.aprintf("%s was given a %s scope; end it with ui.%s_end. Nothing was closed",
			api, scope_kind_name(scope.kind), scope_kind_name(scope.kind),
			allocator=alicorn.runtime_scratch_allocator(ctx.runtime)))
		return false
	}
	return alicorn.container_scope_verify(ctx, scope.stack, api)
}

@(private)
scope_close :: proc(ctx: ^UI, scope: Scope, kind: Scope_Kind, api: string) {
	if !scope_check(ctx, scope, kind, api) { return }
	alicorn.container_end(ctx)
}

// row_begin opens the same container as row. See the package notes above for
// the end/defer contract. ok is false when nothing was opened.
row_begin :: proc(
	ctx: ^UI,
	key: UI_Key = alicorn.UI_Unkeyed{},
	width: f32 = -1,
	height: f32 = alicorn.LAYOUT_SIZE_FIT_CONTENT,
	grow: f32 = 0,
	padding: f32 = 0,
	gap: f32 = 0,
	align: Align = .Stretch,
	justify: Main_Axis_Distribution = .Start,
	clip: bool = false,
	loc := #caller_location,
	label: string = "row",
	overflow: Overflow = .Default,
	sizing: Sizing = {},
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return scope_make(ctx, flow_open(ctx, .Row, key, width, height, grow, padding, gap, align, justify, clip, overflow, loc, label, sizing), .Row)
}

row_end :: proc(ctx: ^UI, scope: Scope) {
	scope_close(ctx, scope, .Row, "ui.row_end")
}

// column_begin opens the same container as column.
column_begin :: proc(
	ctx: ^UI,
	key: UI_Key = alicorn.UI_Unkeyed{},
	width: f32 = -1,
	height: f32 = alicorn.LAYOUT_SIZE_FIT_CONTENT,
	grow: f32 = 0,
	padding: f32 = 0,
	gap: f32 = 0,
	align: Align = .Stretch,
	justify: Main_Axis_Distribution = .Start,
	clip: bool = false,
	loc := #caller_location,
	label: string = "column",
	overflow: Overflow = .Default,
	sizing: Sizing = {},
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return scope_make(ctx, flow_open(ctx, .Column, key, width, height, grow, padding, gap, align, justify, clip, overflow, loc, label, sizing), .Column)
}

column_end :: proc(ctx: ^UI, scope: Scope) {
	scope_close(ctx, scope, .Column, "ui.column_end")
}

// panel_begin opens the same surface-owning column as panel, including typed
// sizing, shape, material and backdrop options.
panel_begin :: proc(
	ctx: ^UI,
	key: UI_Key = alicorn.UI_Unkeyed{},
	width: f32 = -1,
	height: f32 = alicorn.LAYOUT_SIZE_FIT_CONTENT,
	grow: f32 = 0,
	padding: f32 = 0,
	gap: f32 = 0,
	align: Align = .Stretch,
	justify: Main_Axis_Distribution = .Start,
	clip: bool = false,
	fill: Color = PANEL_THEME_FILL,
	radius: f32 = 0,
	stroke: Border = {},
	loc := #caller_location,
	label: string = "panel",
	sizing: Sizing = {},
	shape: alicorn.Surface_Shape = {kind=.Rectangle},
	material: alicorn.Material_ID = alicorn.MATERIAL_FLAT,
	physical_height: f32 = 0,
	backdrop_effect: alicorn.Backdrop_Effect = alicorn.BACKDROP_NONE,
	corner_radii: Surface_Corner_Radii = {},
	overflow: Overflow = .Default,
	shadow: Surface_Shadow = {},
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	id := panel_open(ctx, key, width, height, grow, padding, gap, align, justify, clip, fill, radius, stroke,
		loc, label, sizing, shape, material, physical_height, backdrop_effect, corner_radii, overflow, shadow)
	return scope_make(ctx, id, .Panel)
}

panel_end :: proc(ctx: ^UI, scope: Scope) {
	scope_close(ctx, scope, .Panel, "ui.panel_end")
}
