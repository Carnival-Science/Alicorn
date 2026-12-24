package ui

import alicorn "alicorn:runtime"
import odin_runtime "base:runtime"

// dialog is a modal confirmation or form: backdrop, panel, dialog role, initial
// focus, Escape to close and focus restoration. Describe it from
// render_overlays, directly as an if condition. It describes nothing while
// open^ is false, and clears open^ on Escape. Call ui.initial_focus to choose
// a control other than the first.
@(deferred_in_out=dialog_end)
dialog :: proc(
	ctx: ^UI,
	label: string,
	open: ^bool,
	key: UI_Key = alicorn.UI_Unkeyed{},
	width: f32 = -1,
	max_width: f32 = 420,
	loc := #caller_location,
) -> bool {
	if ctx == nil || ctx.runtime == nil || open == nil || !open^ { return false }
	identity := key
	if _, unkeyed := identity.(alicorn.UI_Unkeyed); unkeyed { identity = label }
	overlay := alicorn.modal_overlay_begin(ctx, identity,
		style=alicorn.layout_style(.Column, align=.Center, justify=.Center, padding=12), loc=loc)
	if overlay == 0 { return false }
	_ = alicorn.interaction_scope_register(ctx.runtime, overlay, rawptr(open), {keys={.Escape}, modal=true})
	if event, found := alicorn.interaction_event_next(ctx.runtime, overlay); found && event.key == .Escape {
		open^ = false
	}
	style := alicorn.layout_style(.Column, width=width, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, padding=16, gap=12)
	style.max_width = max_width
	panel := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Surface), key="dialog-panel",
		style=style, shape=alicorn.surface_shape_uniform_corner_radius(8), label="dialog", loc=loc)
	if panel == 0 {
		alicorn.modal_overlay_end(ctx)
		return false
	}
	_ = alicorn.semantic_description(ctx, .Dialog, label)
	return true
}

@(private)
dialog_end :: proc(ctx: ^UI, _: string, _: ^bool, _: UI_Key, _, _: f32, _: odin_runtime.Source_Code_Location, opened: bool) {
	if !opened { return }
	alicorn.surface_end(ctx)
	alicorn.modal_overlay_end(ctx)
}

// geometry_surface is a bounded custom-painted area. Its content is replaced
// from callbacks with geometry_update, which repaints without describing.
geometry_surface :: proc(
	ctx: ^UI,
	key: string,
	width: f32 = -1,
	height: f32 = -1,
	grow: f32 = 0,
	interaction := alicorn.GPU_Surface_Interaction.Inert,
	loc := #caller_location,
) -> Node_ID {
	if ctx == nil || ctx.runtime == nil { return 0 }
	style := alicorn.layout_style(width=width, height=height, grow=grow)
	return alicorn.gpu_geometry_surface(ctx, key, style, display_scale(ctx), interaction, loc)
}

// surface_size is the laid-out size of a geometry surface, in logical units.
surface_size :: proc(window: Application_Context, surface: Node_ID) -> ([2]f32, bool) {
	info, found := alicorn.gpu_surface_context((^Runtime)(window), surface)
	if !found || info.logical_bounds.w <= 0 || info.logical_bounds.h <= 0 { return {}, false }
	return {info.logical_bounds.w, info.logical_bounds.h}, true
}

geometry_update :: proc(window: Application_Context, surface: Node_ID, segments: []Line_Segment, circles: []Filled_Circle = nil) -> bool {
	return alicorn.gpu_surface_update_geometry((^Runtime)(window), surface, segments, circles)
}

// open_context_menu opens the described context menu for node at a position.
open_context_menu :: proc(window: Application_Context, position: [2]f32, node: Node_ID) -> bool {
	return alicorn.context_menu_open((^Runtime)(window), {position.x, position.y, 0, 0}, node)
}
