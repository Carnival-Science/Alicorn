package alicorn

import "core:fmt"
import "core:mem"
import "core:reflect"
import "core:slice"
import "core:strings"

// The stale description check answers one question about a settled Runtime: if
// the application described itself again right now, would anything change?
//
// A correct application answers no. Any difference is output the user is
// looking at that no longer matches application state, because an invalidation
// was forgotten or a region kept its revision while its content changed. The
// check describes the application again on the same Runtime with region reuse
// turned off, and reconciliation reports exactly what differed. It never builds
// a second Runtime, so focus, scrolling, text editing and native resources are
// the real ones.
//
// It asks nothing of the application that a window resize does not already ask:
// describing twice must be harmless. A description that differs every time it
// runs (it reads a clock, or changes state while describing) is told apart by
// describing once more and is reported as unstable, not stale.
//
// The check is diagnostic. It repairs what it finds, since the new description
// is now the retained one, so each stale value is reported once, by the check
// that follows the event that caused it.

// STALE_DESCRIPTION_LIMIT bounds a report. Later findings are only counted.
STALE_DESCRIPTION_LIMIT :: 32
// Longer text is shortened in reports. Comparison always uses the full value.
@(private="file")
STALE_DESCRIPTION_TEXT_LIMIT :: 120
@(private="file")
STALE_DESCRIPTION_PATH_DEPTH :: 6

Stale_Description_Change :: enum {
	Text,
	Label,
	Value,
	State,
	Layout,
	Paint,
	Drawing,
	Semantics,
	Added,
	Removed,
	Reordered,
	Other,
}

Stale_Description_Status :: enum {
	// Ok: the check ran. Read findings for its answer.
	Ok,
	// Not_Settled: work was already pending, so a difference would prove
	// nothing. Settle the Runtime and check again.
	Not_Settled,
	// Not_Described: describe returned without completing a description.
	Not_Described,
}

Stale_Description_Finding :: struct {
	change:    Stale_Description_Change,
	node:      Node_ID,
	parent:    Node_ID,
	node_kind: Node_Kind,
	// path names the node by its nearest keyed or labelled ancestors, outermost
	// first. file and line are where the application described it.
	path:      string,
	file:      string,
	line:      int,
	before:    string,
	after:     string,
	// command_index is the zero-based first differing described-canvas command,
	// or -1 for findings that do not describe a drawing command.
	command_index: int,
	// region is the nearest keyed region that would have been reused, or "". The
	// change happened inside it while its revision stayed region_revision, so
	// invalidating the root would not have fixed it.
	region:          string,
	region_revision: u64,
	// unstable: the node differed again on an immediate second description.
	unstable: bool,
}

Stale_Description_Report :: struct {
	status:   Stale_Description_Status,
	findings: [dynamic]Stale_Description_Finding,
	// omitted counts findings beyond STALE_DESCRIPTION_LIMIT.
	omitted:  int,
	// last_invalidation is the reason given for the last description before the
	// check: what the application did declare.
	last_invalidation: string,
	allocator: mem.Allocator,
}

@(private)
Stale_Description_Probe :: struct {
	report:       ^Stale_Description_Report,
	confirming:   bool,
	reused:       map[Node_ID]bool,
	noted:        map[Node_ID]bool,
	added:        map[Node_ID]bool,
}

// Stale_Description_Proc runs one application description on rt, exactly as the
// host's build callback does: begin_frame, describe, end_frame.
Stale_Description_Proc :: proc(data: rawptr, rt: ^Runtime)

// stale_description_check describes the application again and reports what
// changed. Call it on the owner thread, between host turns, with no work
// pending. The runtime may need another description or presentation frame
// afterward; settle it as after any other invalidation. Release the report with
// stale_description_report_destroy.
stale_description_check :: proc(
	rt: ^Runtime,
	describe: Stale_Description_Proc,
	data: rawptr,
	allocator := context.allocator,
) -> (report: Stale_Description_Report) {
	report.allocator = allocator
	report.findings = make([dynamic]Stale_Description_Finding, 0, allocator=allocator)
	if rt == nil || describe == nil || rt.stale_probe != nil || rt.frame_open || rt.invalidated ||
	   rt.presentation_pending || rt.layout_pending || rt.hard_error {
		report.status = .Not_Settled
		return
	}
	report.last_invalidation = owned_with_allocator(rt.last_invalidation_reason, allocator)
	probe := Stale_Description_Probe{
		report=&report,
		reused=make(map[Node_ID]bool, allocator=allocator),
		noted=make(map[Node_ID]bool, allocator=allocator),
		added=make(map[Node_ID]bool, allocator=allocator),
	}
	defer delete(probe.reused)
	defer delete(probe.noted)
	defer delete(probe.added)
	for confirming in ([2]bool{false, true}) {
		probe.confirming = confirming
		clear(&probe.added)
		frame := rt.stats.frame
		rt.stale_probe = &probe
		invalidate_window(rt, "stale description check")
		describe(data, rt)
		rt.stale_probe = nil
		if rt.stats.frame == frame { report.status = .Not_Described; break }
		if len(report.findings) == 0 { break }
	}
	// Later diagnostics should name what the application asked for, not this.
	if !rt.invalidated { replace_owned(&rt.last_invalidation_reason, report.last_invalidation, rt.persistent_allocator) }
	return
}

stale_description_report_destroy :: proc(report: ^Stale_Description_Report) {
	if report == nil { return }
	for finding in report.findings {
		delete(finding.path, report.allocator)
		delete(finding.file, report.allocator)
		delete(finding.before, report.allocator)
		delete(finding.after, report.allocator)
		delete(finding.region, report.allocator)
	}
	delete(report.findings)
	delete(report.last_invalidation, report.allocator)
	report^ = {}
}

// stale_description_count returns how many findings are stale. Unstable
// findings are excluded: they say the description is not repeatable, not that
// the application forgot an invalidation.
stale_description_count :: proc(report: ^Stale_Description_Report) -> (count: int) {
	if report == nil { return }
	for finding in report.findings { if !finding.unstable { count += 1 } }
	return
}

// stale_description_format renders a report for a person. event names what
// happened just before the check, such as "worker wake"; it may be empty.
stale_description_format :: proc(
	report: ^Stale_Description_Report,
	event := "",
	allocator := context.allocator,
) -> string {
	sb := strings.builder_make(allocator)
	if report == nil || len(report.findings) == 0 { return strings.to_string(sb) }
	stale := stale_description_count(report)
	if stale > 0 {
		fmt.sbprintf(&sb, "Alicorn: stale application description (%d)\n", stale)
	} else {
		fmt.sbprintf(&sb, "Alicorn: unstable application description (%d)\n", len(report.findings))
	}
	if len(event) > 0 { fmt.sbprintf(&sb, "  after: %s\n", event) }
	for unstable in ([2]bool{false, true}) {
		for finding in report.findings {
			if finding.unstable != unstable { continue }
			fmt.sbprintf(&sb, "\n  %s", finding.path)
			if len(finding.file) > 0 { fmt.sbprintf(&sb, "\n    described at %s:%d", finding.file, finding.line) }
			switch finding.change {
			case .Added:     fmt.sbprintf(&sb, "\n    missing: %s", finding.after)
			case .Removed:   fmt.sbprintf(&sb, "\n    should be gone: %s", finding.before)
			case .Reordered: strings.write_string(&sb, "\n    children are in a different order")
			case .Drawing:
				fmt.sbprintf(&sb,
					"\n    first differing drawing command [%d]\n    retained: %s\n    expected: %s",
					finding.command_index, finding.before, finding.after)
			case .Text, .Label, .Value, .State, .Layout, .Paint, .Semantics, .Other:
				fmt.sbprintf(&sb, "\n    retained %v: %s\n    fresh %v:    %s", finding.change, finding.before, finding.change, finding.after)
			}
			if unstable {
				strings.write_string(&sb, "\n    differs on every description: it reads a clock or changes state while describing")
			} else if len(finding.region) > 0 {
				fmt.sbprintf(&sb, "\n    region %q was reused at revision %d although its content changed", finding.region, finding.region_revision)
			}
			strings.write_byte(&sb, '\n')
		}
	}
	if report.omitted > 0 { fmt.sbprintf(&sb, "\n  and %d more\n", report.omitted) }
	if stale > 0 {
		if len(report.last_invalidation) > 0 {
			fmt.sbprintf(&sb, "\n  last declared invalidation: %q\n", report.last_invalidation)
		}
	}
	return strings.to_string(sb)
}

// stale_probe_expand_region reports whether region_begin must describe a region
// it would otherwise reuse, and remembers it so findings inside can name it.
@(private)
stale_probe_expand_region :: proc(rt: ^Runtime, id: Node_ID) -> bool {
	if rt.stale_probe == nil { return false }
	rt.stale_probe.reused[id] = true
	return true
}

@(private)
stale_probe_note_added :: proc(rt: ^Runtime, node: ^Node) {
	probe := rt.stale_probe
	inside_added := probe.added[node.parent]
	probe.added[node.id] = true
	// Report the root of an added subtree, not every node in it.
	if !inside_added { stale_probe_note(rt, node, .Added, "", stale_node_summary(node)) }
}

@(private)
stale_probe_note_removed :: proc(rt: ^Runtime, id: Node_ID) {
	node, found := rt.nodes[id]
	if !found || node == nil { return }
	stale_probe_note(rt, node, .Removed, stale_node_summary(node), "")
}

// stale_probe_note_children runs before parent's child list is replaced. It
// reports each child that is gone, or the parent when only the order changed.
// Added children were already reported when they were reconciled.
@(private)
stale_probe_note_children :: proc(rt: ^Runtime, parent: ^Node, wanted: []Node_ID) {
	kept := 0
	for id in parent.children {
		if slice.contains(wanted, id) { kept += 1 } else { stale_probe_note_removed(rt, id) }
	}
	if kept == len(parent.children) && kept == len(wanted) { stale_probe_note(rt, parent, .Reordered, "", "") }
}

// stale_other_differences names the first plain property that differs between
// what is retained and a fresh description. It runs only to report a finding.
@(private)
stale_other_differences :: proc(node: ^Node, d: Description) -> (before, after: string) {
	d := d
	for field in reflect.struct_fields_zipped(Description) {
		retained := reflect.struct_field_by_name(Node, field.name)
		if retained.type == nil || retained.type.id != field.type.id { continue }
		#partial switch _ in reflect.type_info_base(field.type).variant {
		case ^reflect.Type_Info_Slice, ^reflect.Type_Info_Dynamic_Array, ^reflect.Type_Info_Pointer: continue
		}
		if field.name == "site" || field.name == "key" || field.name == "parent" { continue }
		old_value := any{rawptr(uintptr(node)+retained.offset), retained.type.id}
		new_value := any{rawptr(uintptr(&d)+field.offset), field.type.id}
		// Compare the text, not reflect.equal: that brings half-precision
		// comparisons into every build, and LLVM cannot compile them for WASM.
		before = fmt.tprintf("%s = %v", field.name, old_value)
		after = fmt.tprintf("%s = %v", field.name, new_value)
		if before != after { return }
	}
	return "the previous description", "different properties"
}

// stale_probe_note_changed runs before the description is copied, while node
// still holds what is on screen.
@(private)
stale_probe_note_changed :: proc(rt: ^Runtime, node: ^Node, d: Description, style_changed: bool) {
	switch {
	case node.kind != d.kind:
		stale_probe_note(rt, node, .Other, fmt.tprintf("%v", node.kind), fmt.tprintf("%v", d.kind))
	case node.text != d.text:
		stale_probe_note(rt, node, .Text, stale_quoted(node.text), stale_quoted(d.text))
	case node.label != d.label:
		stale_probe_note(rt, node, .Label, stale_quoted(node.label), stale_quoted(d.label))
	case node.control_value != d.control_value || node.control_minimum != d.control_minimum ||
	     node.control_maximum != d.control_maximum || node.paint_value != d.paint_value:
		stale_probe_note(rt, node, .Value,
			fmt.tprintf("%v in %v..%v (paint value %d)", node.control_value, node.control_minimum, node.control_maximum, node.paint_value),
			fmt.tprintf("%v in %v..%v (paint value %d)", d.control_value, d.control_minimum, d.control_maximum, d.paint_value))
	case node.disabled != d.disabled || node.selected != (d.selected || rt.selected == node.id):
		stale_probe_note(rt, node, .State,
			fmt.tprintf("selected=%t disabled=%t", node.selected, node.disabled),
			fmt.tprintf("selected=%t disabled=%t", d.selected, d.disabled))
	case node.style != d.style || node.placement != d.placement:
		stale_probe_note(rt, node, .Layout,
			fmt.tprintf("width=%v height=%v", node.style.width, node.style.height),
			fmt.tprintf("width=%v height=%v", d.style.width, d.style.height))
	case !color_equal(node.color, d.color) || node.paint_background != d.paint_background || node.icon_id != d.icon_id ||
	     !description_paint_spans_match(node, d) || !description_style_spans_match(node, d) || style_changed:
		stale_probe_note(rt, node, .Paint, fmt.tprintf("%v", node.color), fmt.tprintf("%v", d.color))
	case node.scroll_content_height != d.scroll_content_height || node.scroll_content_width != d.scroll_content_width ||
	     node.scroll_offset_x != d.scroll_offset_x || node.scroll_offset_y != d.scroll_offset_y:
		stale_probe_note(rt, node, .Layout,
			fmt.tprintf("scroll content %vx%v at %v,%v", node.scroll_content_width, node.scroll_content_height, node.scroll_offset_x, node.scroll_offset_y),
			fmt.tprintf("scroll content %vx%v at %v,%v", d.scroll_content_width, d.scroll_content_height, d.scroll_offset_x, d.scroll_offset_y))
	case:
		before, after := stale_other_differences(node, d)
		stale_probe_note(rt, node, .Other, before, after)
	}
}

// stale_probe_note_semantics covers what only assistive technology sees. A node
// whose visible description already differs is reported once, by that change.
@(private)
stale_probe_note_semantics :: proc(rt: ^Runtime, previous, next: Semantic_Node) {
	if previous.label == next.label && previous.description == next.description && previous.value == next.value &&
	   previous.states == next.states && previous.role == next.role && previous.numeric_value == next.numeric_value { return }
	node, found := rt.nodes[next.visual_node]
	if !found || node == nil { return }
	stale_probe_note(rt, node, .Semantics, stale_semantic_summary(previous), stale_semantic_summary(next))
}

@(private="file")
stale_probe_note :: proc(
	rt: ^Runtime,
	node: ^Node,
	change: Stale_Description_Change,
	before, after: string,
	command_index: int = -1,
) {
	probe := rt.stale_probe
	report := probe.report
	if probe.confirming {
		// A node keyed by something that never repeats is a different node each
		// time, so membership changes are matched by parent.
		membership := change == .Added || change == .Removed
		for &finding in report.findings {
			if finding.node == node.id || (membership && finding.parent == node.parent &&
			   (finding.change == .Added || finding.change == .Removed)) { finding.unstable = true }
		}
		return
	}
	if probe.noted[node.id] { return }
	probe.noted[node.id] = true
	if len(report.findings) >= STALE_DESCRIPTION_LIMIT { report.omitted += 1; return }
	finding := Stale_Description_Finding{
		change=change,
		node=node.id,
		parent=node.parent,
		node_kind=node.kind,
		path=stale_node_path(rt, node, report.allocator),
		file=owned_with_allocator(node.site.file, report.allocator),
		line=node.site.line,
		before=owned_with_allocator(before, report.allocator),
		after=owned_with_allocator(after, report.allocator),
		command_index=command_index,
	}
	for id := node.id; id != 0; {
		ancestor, found := rt.nodes[id]
		if !found || ancestor == nil { break }
		if probe.reused[id] {
			finding.region = owned_with_allocator(ancestor.label, report.allocator)
			finding.region_revision = ancestor.region_revision
			break
		}
		id = ancestor.parent
	}
	append(&report.findings, finding)
}

// stale_probe_note_drawing records the first difference in a described
// canvas's ordered command stream. The drawing recorder calls this before it
// commits the fresh stream, so before is the retained command and after is
// what the current application description asks to draw.
@(private)
stale_probe_note_drawing :: proc(
	rt: ^Runtime,
	node: ^Node,
	command_index: int,
	retained, expected: string,
) {
	// A new canvas is reported with the subtree that was added.
	if rt.stale_probe.added[node.id] { return }
	stale_probe_note(rt, node, .Drawing, retained, expected, command_index)
}

@(private="file")
stale_quoted :: proc(value: string) -> string {
	if len(value) <= STALE_DESCRIPTION_TEXT_LIMIT { return fmt.tprintf("%q", value) }
	end := STALE_DESCRIPTION_TEXT_LIMIT
	// Never cut a UTF-8 sequence.
	for end > 0 && value[end] & 0xC0 == 0x80 { end -= 1 }
	return fmt.tprintf("%q… (%d bytes)", value[:end], len(value))
}

@(private="file")
stale_node_summary :: proc(node: ^Node) -> string {
	if len(node.text) > 0 { return fmt.tprintf("%v %s", node.kind, stale_quoted(node.text)) }
	if len(node.label) > 0 { return fmt.tprintf("%v %s", node.kind, stale_quoted(node.label)) }
	return fmt.tprintf("%v", node.kind)
}

@(private="file")
stale_semantic_summary :: proc(node: Semantic_Node) -> string {
	return fmt.tprintf("%v name=%s value=%s states=%v", node.role, stale_quoted(node.label), stale_quoted(node.value), node.states)
}

@(private="file")
stale_node_name :: proc(rt: ^Runtime, node: ^Node) -> (name: string, named: bool) {
	if key, keyed := node_identity_key(rt, node.id); keyed {
		switch value in key {
		case string:      if len(value) > 0 { return value, true }
		// A label reads better than a number, and a hashed key is only noise.
		case u64:
			if len(node.label) == 0 && value < 1_000_000 { return fmt.tprintf("#%d", value), true }
		case UI_Key_Pair:
			if len(node.label) == 0 && value.first < 1_000_000 { return fmt.tprintf("#%d.%d", value.first, value.second), true }
		case UI_Unkeyed:
		}
	}
	if len(node.label) > 0 { return node.label, true }
	return fmt.tprintf("%v", node.kind), false
}

@(private="file")
stale_node_path :: proc(rt: ^Runtime, node: ^Node, allocator: mem.Allocator) -> string {
	parts: [STALE_DESCRIPTION_PATH_DEPTH]string
	count := 0
	parts[0], _ = stale_node_name(rt, node)
	count = 1
	truncated := false
	for id := node.parent; id != 0; {
		ancestor, found := rt.nodes[id]
		if !found || ancestor == nil { break }
		if name, named := stale_node_name(rt, ancestor); named {
			if count == len(parts) { truncated = true; break }
			parts[count] = name
			count += 1
		}
		id = ancestor.parent
	}
	sb := strings.builder_make(allocator)
	if truncated { strings.write_string(&sb, "…/") }
	for index := count-1; index >= 0; index -= 1 {
		strings.write_string(&sb, parts[index])
		if index > 0 { strings.write_byte(&sb, '/') }
	}
	return strings.to_string(sb)
}
