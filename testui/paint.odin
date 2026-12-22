package testui

import alicorn "alicorn:runtime"

// Assertions about what a node paints. Text and layout queries cannot see a
// surface that darkens everything behind it, so ask the retained display list.
// Pass element.visual_node for something found by name, or
// alicorn.node_by_key(handle.runtime, key, kind) for a container.

// paint_commands copies, in paint order, the commands node owns into out, and
// with subtree=true the commands its descendants own too. total counts every
// match: total > len(out) means out was too small to hold them all. ok is false
// for a node that is not retained.
paint_commands :: proc(
	handle: ^Test_Handle($T),
	node: alicorn.Node_ID,
	out: []alicorn.Paint_Command,
	subtree := false,
) -> (total: int, ok: bool) {
	if handle == nil || handle.runtime == nil { return }
	rt := handle.runtime
	if _, found := alicorn.node_presentation(rt, node); !found { return }
	view, view_ok := alicorn.paint_display_list(rt)
	if !view_ok { return }
	for command in view.commands {
		if command.owner != node && !(subtree && alicorn.node_is_within(rt, command.owner, node)) { continue }
		if total < len(out) { out[total] = command }
		total += 1
	}
	return total, true
}

// node_fill reports the color of the last visible surface fill node itself
// paints. painted is false when it paints none, which is what a layout
// container that should show its parent through looks like.
node_fill :: proc(
	handle: ^Test_Handle($T),
	node: alicorn.Node_ID,
) -> (fill: alicorn.Color, painted: bool, ok: bool) {
	if handle == nil || handle.runtime == nil { return }
	rt := handle.runtime
	if _, found := alicorn.node_presentation(rt, node); !found { return }
	view, view_ok := alicorn.paint_display_list(rt)
	if !view_ok { return }
	for command in view.commands {
		if command.owner != node { continue }
		surface, is_surface := command.payload.(alicorn.Surface_Paint)
		if !is_surface || surface.fill.a <= 0 { continue }
		fill, painted = surface.fill, true
	}
	return fill, painted, true
}
