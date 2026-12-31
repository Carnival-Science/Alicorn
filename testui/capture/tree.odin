#+build !js
package capture

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import alicorn "alicorn:runtime"

// TREE_VERSION changes when a field changes meaning or goes away.
TREE_VERSION :: 1
REDACTED :: "[redacted]"

@(private)
Frame :: struct {
	name, renderer, problem: string,
	drawn, wake_pending: bool,
	width, height: int,
	scale: f32,
	time_ns, description: u64,
}

@(private)
Drawn :: struct { first, last, count: int, bounds: alicorn.Rect }

// tree_json writes one element per line, so it reads and diffs as text.
//
// nodes are what layout and paint retain; semantics are what assistive
// technology sees. They are separate trees joined by node: a virtual list item
// has semantics and no node, and a decoration has a node and no semantics.
@(private)
tree_json :: proc(
	rt: ^alicorn.Runtime, display: alicorn.Paint_Display_List_View, frame: Frame, redacted: map[alicorn.Node_ID]bool,
	allocator := context.allocator,
) -> string {
	sb := strings.builder_make(allocator)
	drawn := make(map[alicorn.Node_ID]Drawn, context.temp_allocator)
	for command, index in display.commands {
		bounds, visible := drawn_bounds(command)
		if !visible { continue }
		entry, found := drawn[command.owner]
		if !found { entry = {first=index, bounds=bounds} } else { entry.bounds = rect_union(entry.bounds, bounds) }
		entry.last = index
		entry.count += 1
		drawn[command.owner] = entry
	}
	snapshot := alicorn.semantic_snapshot_borrow(rt, context.temp_allocator)

	fmt.sbprintf(&sb, "{{\n\"version\": %d,\n\"image\": ", TREE_VERSION)
	if frame.drawn { write_string(&sb, fmt.tprintf("%s.png", frame.name)) } else { strings.write_string(&sb, "null") }
	strings.write_string(&sb, ",\n\"problem\": ")
	if frame.problem != "" { write_string(&sb, frame.problem) } else { strings.write_string(&sb, "null") }
	strings.write_string(&sb, ",\n\"renderer\": ")
	if frame.drawn { write_string(&sb, frame.renderer) } else { strings.write_string(&sb, "null") }
	fmt.sbprintf(&sb, ",\n\"platform\": \"%v %v\"", ODIN_OS, ODIN_ARCH)
	font :: proc(rt: ^alicorn.Runtime, role: alicorn.Font_Role) -> string {
		return "application" if rt.text_engine.application_primary_font[role] else "bundled Atkinson Hyperlegible"
	}
	fmt.sbprintf(&sb, ",\n\"fonts\": {{\"ui\": \"%s\", \"monospace\": \"%s\", \"platform_fallback\": false}}", font(rt, .UI), font(rt, .Monospace))
	fmt.sbprintf(&sb, ",\n\"viewport\": [%d, %d],\n\"scale\": %v", frame.width, frame.height, frame.scale)
	fmt.sbprintf(&sb, ",\n\"frame\": {{\"description\": %d, \"paint_revision\": %d, \"time_ns\": %d, \"motion_active\": %v, \"wake_pending\": %v}}",
		frame.description, display.revision, frame.time_ns, alicorn.motion_activity(rt).active_owners > 0, frame.wake_pending)
	strings.write_string(&sb, ",\n\"focus\": {\"node\": ")
	write_node_id(&sb, rt.focused)
	strings.write_string(&sb, ", \"semantic\": ")
	write_semantic_id(&sb, snapshot.keyboard_focus)
	fmt.sbprintf(&sb, ", \"visible\": %v}}", rt.focus_visible)

	strings.write_string(&sb, ",\n\"nodes\": [")
	overlay := alicorn.inspector_overlay_make(context.temp_allocator)
	rows := alicorn.inspector_overlay_tree_rows(&overlay, rt, context.temp_allocator)
	for row, index in rows {
		strings.write_string(&sb, ",\n" if index > 0 else "\n")
		entry, was_drawn := drawn[row.id]
		write_node(&sb, rt, rt.nodes[row.id], row.depth, entry, was_drawn, is_redacted(rt, row.id, redacted))
	}
	strings.write_string(&sb, "\n],\n\"semantics\": [")
	hidden := make(map[alicorn.Semantic_ID]bool, context.temp_allocator)
	for node in snapshot.nodes { if is_redacted(rt, node.visual_node, redacted) { hidden[node.id] = true } }
	for changed := len(hidden) > 0; changed; {
		changed = false
		for node in snapshot.nodes {
			if hidden[node.parent] && !hidden[node.id] { hidden[node.id], changed = true, true }
		}
	}
	for node, index in snapshot.nodes {
		strings.write_string(&sb, ",\n" if index > 0 else "\n")
		write_semantic(&sb, node, hidden[node.id])
	}
	strings.write_string(&sb, "\n],\n\"paint\": [")
	for command, index in display.commands {
		strings.write_string(&sb, ",\n" if index > 0 else "\n")
		write_paint(&sb, command, index)
	}
	strings.write_string(&sb, "\n]\n}\n")
	return strings.to_string(sb)
}

@(private="file")
write_node :: proc(sb: ^strings.Builder, rt: ^alicorn.Runtime, node: ^alicorn.Node, depth: int, drawn: Drawn, was_drawn, redact: bool) {
	strings.write_string(sb, "{\"id\": ")
	write_node_id(sb, node.id)
	strings.write_string(sb, ", \"parent\": ")
	write_node_id(sb, node.parent)
	fmt.sbprintf(sb, ", \"depth\": %d, \"kind\": \"%v\"", depth, node.kind)
	if key, ok := alicorn.node_identity_key(rt, node.id); ok {
		strings.write_string(sb, ", \"key\": ")
		switch value in key {
		case alicorn.UI_Unkeyed: strings.write_string(sb, "null")
		case string: write_string(sb, value)
		case u64: fmt.sbprint(sb, value)
		case alicorn.UI_Key_Pair: fmt.sbprintf(sb, "[%d, %d]", value.first, value.second)
		}
	}
	if node.label != "" { strings.write_string(sb, ", \"label\": "); write_string(sb, REDACTED if redact else node.label) }
	if node.semantic_id != {} { strings.write_string(sb, ", \"semantic\": "); write_semantic_id(sb, node.semantic_id) }
	if look, overridden, ok := alicorn.node_button_look(rt, node.id); ok {
		strings.write_string(sb, ", \"look\": ")
		write_string(sb, look)
		fmt.sbprintf(sb, ", \"look_source\": \"%s\"", "theme" if overridden else "component")
	}
	geometry := alicorn.layout_node_finalized_geometry(rt, node.id)
	write_rect(sb, "bounds", geometry.bounds)
	write_rect(sb, "clip", geometry.clip)
	if was_drawn {
		write_rect(sb, "drawn", drawn.bounds)
		fmt.sbprintf(sb, ", \"paint\": [%d, %d]", drawn.first, drawn.last)
	}
	Flag :: struct { name: string, set: bool }
	flags := [?]Flag{
		{"focused", rt.focused == node.id}, {"focusable", node.focusable}, {"disabled", node.disabled}, {"selected", node.selected},
		{"hovered", node.hovered}, {"pressed", node.pressed}, {"missing_glyphs", node.text_run_valid && has_missing_glyphs(node)},
	}
	for flag in flags { if flag.set { fmt.sbprintf(sb, ", \"%s\": true", flag.name) } }
	if node.site.file != "" {
		strings.write_string(sb, ", \"source\": ")
		write_string(sb, fmt.tprintf("%s:%d", source_path(node.site.file), node.site.line))
	}
	strings.write_string(sb, "}")
}

@(private="file")
has_missing_glyphs :: proc(node: ^alicorn.Node) -> bool {
	return node.text_run.font_generation & alicorn.TEXT_RUN_FALLBACK_GENERATION_MASK != 0
}

@(private="file")
write_semantic :: proc(sb: ^strings.Builder, node: alicorn.Semantic_Node, redact: bool) {
	strings.write_string(sb, "{\"id\": ")
	write_semantic_id(sb, node.id)
	strings.write_string(sb, ", \"parent\": ")
	write_semantic_id(sb, node.parent)
	fmt.sbprintf(sb, ", \"role\": \"%v\", \"name\": ", node.role)
	write_string(sb, REDACTED if redact && node.label != "" else node.label)
	if node.value != "" { strings.write_string(sb, ", \"value\": "); write_string(sb, REDACTED if redact else node.value) }
	if node.description != "" { strings.write_string(sb, ", \"description\": "); write_string(sb, REDACTED if redact else node.description) }
	strings.write_string(sb, ", \"node\": ")
	write_node_id(sb, node.visual_node)
	if node.has_bounds { write_rect(sb, "bounds", node.bounds) }
	fmt.sbprintf(sb, ", \"enabled\": %v", .Disabled not_in node.states)
	strings.write_string(sb, ", \"states\": [")
	first := true
	for state in node.states { fmt.sbprintf(sb, "%s\"%v\"", "" if first else ", ", state); first = false }
	strings.write_string(sb, "], \"actions\": [")
	first = true
	for action in node.actions { fmt.sbprintf(sb, "%s\"%v\"", "" if first else ", ", action); first = false }
	strings.write_string(sb, "]")
	if node.is_collection {
		fmt.sbprintf(sb, ", \"items\": %d, \"selected\": ", node.logical_count)
		write_semantic_id(sb, node.selected_id)
	}
	if node.size_of_set > 0 { fmt.sbprintf(sb, ", \"position\": [%d, %d]", node.position_in_set, node.size_of_set) }
	strings.write_string(sb, "}")
}

// Later commands paint over earlier ones, so order is what covers what.
@(private="file")
write_paint :: proc(sb: ^strings.Builder, command: alicorn.Paint_Command, index: int) {
	fmt.sbprintf(sb, "{{\"index\": %d, \"node\": ", index)
	write_node_id(sb, command.owner)
	strings.write_string(sb, ", \"kind\": ")
	switch payload in command.payload {
	case alicorn.Surface_Paint:
		strings.write_string(sb, "\"surface\"")
		if payload.fill.a > 0 { write_color(sb, "fill", payload.fill) }
		if payload.stroke.width > 0 && payload.stroke.color.a > 0 {
			write_color(sb, "stroke", payload.stroke.color)
			fmt.sbprintf(sb, ", \"stroke_width\": %v", payload.stroke.width)
		}
	case alicorn.Text_Paint: strings.write_string(sb, "\"text\""); write_color(sb, "color", payload.color)
	case alicorn.Icon_Paint: fmt.sbprintf(sb, "\"icon\", \"icon\": \"%v\"", payload.id); write_color(sb, "color", payload.color)
	case alicorn.Image_Paint: strings.write_string(sb, "\"image\"")
	case alicorn.Geometry_Paint: strings.write_string(sb, "\"geometry\"")
	case alicorn.Backdrop_Effect_Paint: strings.write_string(sb, "\"backdrop\"")
	case alicorn.Lighting_Group_Paint: strings.write_string(sb, "\"lighting\"")
	}
	bounds, visible := drawn_bounds(command)
	write_rect(sb, "bounds", command.bounds)
	if visible { write_rect(sb, "drawn", bounds) }
	if command.opacity != 1 { fmt.sbprintf(sb, ", \"opacity\": %v", command.opacity) }
	strings.write_string(sb, "}")
}

// drawn_bounds is the part of a command that its clip leaves. Something drawn
// may still be covered by a later command.
@(private)
drawn_bounds :: proc(command: alicorn.Paint_Command) -> (bounds: alicorn.Rect, visible: bool) {
	if command.opacity <= 0 { return }
	if surface, ok := command.payload.(alicorn.Surface_Paint); ok &&
	   surface.fill.a <= 0 && (surface.stroke.width <= 0 || surface.stroke.color.a <= 0) && surface.material == 0 { return }
	bounds = command.bounds
	bounds.x += command.translation.x
	bounds.y += command.translation.y
	left, top := max(bounds.x, command.clip.x), max(bounds.y, command.clip.y)
	right := min(bounds.x+bounds.w, command.clip.x+command.clip.w)
	bottom := min(bounds.y+bounds.h, command.clip.y+command.clip.h)
	return {left, top, right-left, bottom-top}, right > left && bottom > top
}

@(private="file")
rect_union :: proc(a, b: alicorn.Rect) -> alicorn.Rect {
	left, top := min(a.x, b.x), min(a.y, b.y)
	return {left, top, max(a.x+a.w, b.x+b.w)-left, max(a.y+a.h, b.y+b.h)-top}
}

@(private)
is_redacted :: proc(rt: ^alicorn.Runtime, node: alicorn.Node_ID, redacted: map[alicorn.Node_ID]bool) -> bool {
	if node == 0 { return false }
	for root in redacted { if node == root || alicorn.node_is_within(rt, node, root) { return true } }
	return false
}

// source_path keeps a path inside the working directory relative to it, and
// otherwise only its last folder: a build machine's folders do not belong in an
// artifact.
@(private="file")
source_path :: proc(path: string) -> string {
	if directory, error := os.get_working_directory(context.temp_allocator); error == nil &&
	   strings.has_prefix(path, directory) && len(path) > len(directory)+1 {
		return path[len(directory)+1:]
	}
	slashes := 0
	for index := len(path)-1; index >= 0; index -= 1 {
		if path[index] != '/' && path[index] != '\\' { continue }
		slashes += 1
		if slashes == 2 { return path[index+1:] }
	}
	return path
}

@(private="file")
write_string :: proc(sb: ^strings.Builder, text: string) {
	encoded, error := json.marshal(text, allocator=context.temp_allocator)
	if error != nil { strings.write_string(sb, "null"); return }
	strings.write_string(sb, string(encoded))
}

// Ids are strings: they use all 64 bits, which most JSON readers round.
@(private="file")
write_node_id :: proc(sb: ^strings.Builder, id: alicorn.Node_ID) {
	if id == 0 { strings.write_string(sb, "null") } else { fmt.sbprintf(sb, "\"%x\"", u64(id)) }
}

@(private="file")
write_semantic_id :: proc(sb: ^strings.Builder, id: alicorn.Semantic_ID) {
	if id == {} { strings.write_string(sb, "null") } else { fmt.sbprintf(sb, "\"%x:%x\"", id.namespace, id.value) }
}

@(private="file")
write_rect :: proc(sb: ^strings.Builder, name: string, r: alicorn.Rect) {
	fmt.sbprintf(sb, ", \"%s\": [%.2f, %.2f, %.2f, %.2f]", name, r.x, r.y, r.w, r.h)
}

@(private="file")
write_color :: proc(sb: ^strings.Builder, name: string, color: alicorn.Color) {
	channel :: proc(value: f32) -> int { return int(clamp(value, 0, 1)*255+0.5) }
	fmt.sbprintf(sb, ", \"%s\": \"#%02x%02x%02x%02x\"", name, channel(color.r), channel(color.g), channel(color.b), channel(color.a))
}

@(private)
parse_u64 :: proc(text: string) -> (u64, bool) { return strconv.parse_u64_of_base(text, 10) }
