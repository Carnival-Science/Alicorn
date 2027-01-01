package alicorn

import "core:fmt"
import "core:math"
import "core:mem"
import "core:strings"

// Issue #348: settled-layout overflow diagnostics.
//
// The allocator already preserves hard minima and reports an aggregate overflow
// to the layout trace. This sidecar turns that fact into an actionable,
// source-located finding after the tree has settled: which child could not fit,
// which parent constrained it, where the child was described, the axis and the
// available/required extents, and a suggested fix.
//
// The gate is compile-time. Development builds (Odin debug) and test builds
// (Odin test) enable it by default; release builds compile the audit and its
// traversal out of the Runtime. A dev build can turn it off with
// -define:ALICORN_LAYOUT_OVERFLOW_DIAGNOSTICS=false.
LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED :: (ODIN_DEBUG || ODIN_TEST) && #config(ALICORN_LAYOUT_OVERFLOW_DIAGNOSTICS, true)

// Findings are bounded like the stale-description report. Beyond the limit the
// count is kept and the extra findings are only counted.
LAYOUT_OVERFLOW_LIMIT :: 32
// Layout units are 1/1024 logical units, but styles, text metrics and geometry
// cross f32 boundaries. A half-unit excess is rounding, not a layout mistake.
LAYOUT_OVERFLOW_EPSILON :: f32(0.5)

Layout_Overflow_Axis :: enum u8 {
	Horizontal,
	Vertical,
}

Layout_Overflow_Cause :: enum u8 {
	// An explicit min_width/min_height on the offending child exceeds the
	// allowance left after its siblings and gaps.
	Minimum,
	// A rigid child (content-sized leaf or fixed box) exceeds the allowance.
	Rigid,
	// The child's cross-axis size (height in a Row, width in a Column) exceeds
	// the parent's inner cross extent.
	Cross_Axis,
}

// Layout_Overflow_Finding describes one distinct settled overflow. String
// fields are owned by the report returned from layout_overflow_report and are
// released by layout_overflow_report_destroy.
Layout_Overflow_Finding :: struct {
	child:           Node_ID,
	parent:          Node_ID,
	child_key:       string,
	parent_key:      string,
	child_path:      string,
	parent_path:     string,
	child_kind:      Node_Kind,
	parent_kind:     Node_Kind,
	// file, line, column and component are the child's retained Source_Site:
	// the caller location of the description call that produced the node.
	file:            string,
	line:            int,
	column:          int,
	component:       string,
	axis:            Layout_Overflow_Axis,
	available:       f32,
	required:        f32,
	cause:           Layout_Overflow_Cause,
	suggestion:      string,
}

Layout_Overflow_Report :: struct {
	findings:  [dynamic]Layout_Overflow_Finding,
	omitted:   int,
	allocator: mem.Allocator,
}

Layout_Overflow_Stats :: struct {
	enabled:        bool,
	audit_passes:   u64,
	nodes_audited:  u64,
	reports_new:    u64,
	duplicates:     u64,
	findings:       int,
	omitted:        int,
	last_audit_ns:  u64,
	total_audit_ns: u64,
}

when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED {
	Layout_Overflow_Record :: struct {
		finding:        Layout_Overflow_Finding,
		last_seen_pass: u64,
	}

	Layout_Overflow_State :: struct {
		records:       [dynamic]Layout_Overflow_Record,
		omitted:       int,
		has_viewport:  bool,
		last_viewport: Rect,
		stats:         Layout_Overflow_Stats,
	}
} else {
	Layout_Overflow_State :: struct {}
}

// layout_overflow_diagnostics_enabled reports the compile-time gate so tests
// and hosts can distinguish "quiet" from "not compiled".
layout_overflow_diagnostics_enabled :: proc() -> bool {
	return LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED
}

// layout_overflow_stats returns usage and cost counters for the diagnostic.
// The disabled build returns enabled=false and zero traversal counters.
layout_overflow_stats :: proc(rt: ^Runtime) -> Layout_Overflow_Stats {
	stats := Layout_Overflow_Stats{enabled=LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED}
	when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED {
		if rt != nil {
			stats = rt.layout_overflow.stats
			stats.enabled = true
			stats.findings = len(rt.layout_overflow.records)
			stats.omitted = rt.layout_overflow.omitted
		}
	}
	return stats
}

// layout_overflow_report copies the current distinct findings for a headless
// check or host report. Destroy it with layout_overflow_report_destroy.
layout_overflow_report :: proc(rt: ^Runtime, allocator := context.allocator) -> (report: Layout_Overflow_Report) {
	report.allocator = allocator
	report.findings = make([dynamic]Layout_Overflow_Finding, 0, allocator=allocator)
	when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED {
		if rt == nil { return }
		reserve(&report.findings, len(rt.layout_overflow.records))
		for record in rt.layout_overflow.records {
			finding := record.finding
			finding.child_key = owned_with_allocator(finding.child_key, allocator)
			finding.parent_key = owned_with_allocator(finding.parent_key, allocator)
			finding.child_path = owned_with_allocator(finding.child_path, allocator)
			finding.parent_path = owned_with_allocator(finding.parent_path, allocator)
			finding.file = owned_with_allocator(finding.file, allocator)
			finding.component = owned_with_allocator(finding.component, allocator)
			finding.suggestion = owned_with_allocator(finding.suggestion, allocator)
			append(&report.findings, finding)
		}
		report.omitted = rt.layout_overflow.omitted
	}
	return
}

layout_overflow_delete_string :: proc(value: string, allocator: mem.Allocator) {
	// owned_with_allocator returns the shared empty string for "", which must
	// never be passed to allocator free.
	if len(value) > 0 { delete(value, allocator) }
}

layout_overflow_report_destroy :: proc(report: ^Layout_Overflow_Report) {
	if report == nil { return }
	for &finding in report.findings {
		layout_overflow_delete_string(finding.child_key, report.allocator)
		layout_overflow_delete_string(finding.parent_key, report.allocator)
		layout_overflow_delete_string(finding.child_path, report.allocator)
		layout_overflow_delete_string(finding.parent_path, report.allocator)
		layout_overflow_delete_string(finding.file, report.allocator)
		layout_overflow_delete_string(finding.component, report.allocator)
		layout_overflow_delete_string(finding.suggestion, report.allocator)
	}
	delete(report.findings)
	report^ = {}
}

layout_overflow_count :: proc(report: ^Layout_Overflow_Report) -> int {
	if report == nil { return 0 }
	return len(report.findings)+report.omitted
}

// layout_overflow_format renders a report for a person, in the same shape as
// the stale-description report.
layout_overflow_format :: proc(report: ^Layout_Overflow_Report, allocator := context.allocator) -> string {
	sb := strings.builder_make(allocator)
	if report == nil || len(report.findings) == 0 { return strings.to_string(sb) }
	fmt.sbprintf(&sb, "Alicorn: layout overflow (%d)\n", len(report.findings))
	for finding in report.findings {
		axis := "vertical" if finding.axis == .Vertical else "horizontal"
		fmt.sbprintf(&sb, "\n  %s\n    constraining parent: %s\n", finding.child_path, finding.parent_path)
		if len(finding.file) > 0 {
			fmt.sbprintf(&sb, "    described at %s:%d:%d", finding.file, finding.line, finding.column)
			if len(finding.component) > 0 { fmt.sbprintf(&sb, " (%s)", finding.component) }
			strings.write_byte(&sb, '\n')
		}
		overflow := finding.required-finding.available
		fmt.sbprintf(&sb, "    axis: %s; available %.2f, required %.2f (overflow %.2f)\n",
			axis, finding.available, finding.required, overflow)
		if len(finding.suggestion) > 0 {
			fmt.sbprintf(&sb, "    suggestion: %s\n", finding.suggestion)
		}
	}
	if report.omitted > 0 { fmt.sbprintf(&sb, "\n  and %d more\n", report.omitted) }
	return strings.to_string(sb)
}

when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED {
	layout_overflow_init :: proc(rt: ^Runtime) {
		if rt == nil { return }
		rt.layout_overflow.records = make([dynamic]Layout_Overflow_Record, 0, allocator=rt.persistent_allocator)
	}

	layout_overflow_clear_records :: proc(rt: ^Runtime) {
		if rt == nil { return }
		for &record in rt.layout_overflow.records {
			layout_overflow_finding_strings_destroy(&record.finding, rt.persistent_allocator)
		}
		clear(&rt.layout_overflow.records)
		rt.layout_overflow.omitted = 0
	}

	layout_overflow_destroy :: proc(rt: ^Runtime) {
		if rt == nil { return }
		layout_overflow_clear_records(rt)
		delete(rt.layout_overflow.records)
		rt.layout_overflow = {}
	}

	layout_overflow_finding_strings_destroy :: proc(finding: ^Layout_Overflow_Finding, allocator: mem.Allocator) {
		layout_overflow_delete_string(finding.child_key, allocator)
		layout_overflow_delete_string(finding.parent_key, allocator)
		layout_overflow_delete_string(finding.child_path, allocator)
		layout_overflow_delete_string(finding.parent_path, allocator)
		layout_overflow_delete_string(finding.file, allocator)
		layout_overflow_delete_string(finding.component, allocator)
		layout_overflow_delete_string(finding.suggestion, allocator)
		finding.child_key, finding.parent_key = "", ""
		finding.child_path, finding.parent_path = "", ""
		finding.file, finding.component, finding.suggestion = "", "", ""
	}

	layout_overflow_node_key :: proc(rt: ^Runtime, node: ^Node) -> (text: string, ok: bool) {
		if key, keyed := node_identity_key(rt, node.id); keyed {
			switch value in key {
			case string:
				if len(value) > 0 { return value, true }
			case u64:
				if len(node.label) == 0 { return fmt.tprintf("#%d", value), true }
			case UI_Key_Pair:
				if len(node.label) == 0 { return fmt.tprintf("#%d.%d", value.first, value.second), true }
			case UI_Unkeyed:
			}
		}
		if len(node.key) > 0 { return node.key, true }
		if len(node.label) > 0 { return node.label, true }
		return "", false
	}

	layout_overflow_node_name :: proc(rt: ^Runtime, node: ^Node) -> string {
		if name, ok := layout_overflow_node_key(rt, node); ok { return name }
		return fmt.tprintf("%v", node.kind)
	}

	layout_overflow_node_path :: proc(rt: ^Runtime, node: ^Node, allocator: mem.Allocator) -> string {
		parts: [6]string
		count := 0
		parts[0] = layout_overflow_node_name(rt, node)
		count = 1
		truncated := false
		for id := node.parent; id != 0; {
			ancestor, found := rt.nodes[id]
			if !found || ancestor == nil { break }
			if name, named := layout_overflow_node_key(rt, ancestor); named {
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

	layout_overflow_node_transient :: proc(rt: ^Runtime, id: Node_ID) -> bool {
		if rt == nil || id == 0 { return false }
		if rt.motion_presence != nil {
			if _, found := rt.motion_presence.entries[id]; found { return true }
		}
		if rt.motion_owners != nil {
			if _, found := rt.motion_owners[id]; found { return true }
		}
		return false
	}

	layout_overflow_intent_exempt :: proc(rt: ^Runtime, child, parent: ^Node) -> bool {
		if rt == nil || child == nil || parent == nil { return true }
		// A text leaf that opts into single-line truncation or a clip has stated
		// that its content may be cut. Controls keep their box intent: a button's
		// ellipsized label does not make an oversized button intentional.
		if (child.kind == .Text || child.kind == .Text_Field) &&
		   (child.text_style.overflow == .Ellipsis || child.text_style.overflow == .Clip) {
			return true
		}
		// Scroll regions, virtual lists, overlays and any clipping ancestor state
		// that content outside the box is by design.
		current := parent
		for depth := 0; current != nil && depth < 64; depth += 1 {
			if current.style.clip { return true }
			#partial switch current.kind {
			case .Scroll_Region, .Virtual_List, .Virtual_Row, .Modal_Overlay,
			     .Context_Menu_Overlay, .Context_Menu_Panel:
				return true
			}
			if layout_overflow_node_transient(rt, current.id) { return true }
			if current.parent == 0 { break }
			next, found := rt.nodes[current.parent]
			if !found { break }
			current = next
		}
		return layout_overflow_node_transient(rt, child.id)
	}

	layout_overflow_parent_inner :: proc(parent: ^Node) -> Rect {
		inner := Rect{
			parent.bounds.x+parent.style.padding,
			parent.bounds.y+parent.style.padding,
			parent.bounds.w-2*parent.style.padding,
			parent.bounds.h-2*parent.style.padding,
		}
		if inner.w < 0 { inner.w = 0 }
		if inner.h < 0 { inner.h = 0 }
		return inner
	}

	layout_overflow_flow_parent :: proc(parent: ^Node) -> bool {
		if parent == nil { return false }
		if parent.kind != .Container && parent.kind != .Root { return false }
		return parent.style.direction == .Row || parent.style.direction == .Column
	}

	layout_overflow_append_or_update :: proc(
		rt: ^Runtime,
		child, parent: ^Node,
		axis: Layout_Overflow_Axis,
		available, required: f32,
		cause: Layout_Overflow_Cause,
		suggestion: string,
		pass: u64,
	) {
		state := &rt.layout_overflow
		found_index := -1
		for record, index in state.records {
			if record.finding.child == child.id && record.finding.axis == axis {
				found_index = index
				break
			}
		}
		child_key, child_has_key := layout_overflow_node_key(rt, child)
		parent_key, parent_has_key := layout_overflow_node_key(rt, parent)
		if found_index >= 0 {
			record := &state.records[found_index]
			record.last_seen_pass = pass
			record.finding.parent = parent.id
			record.finding.parent_kind = parent.kind
			record.finding.available = available
			record.finding.required = required
			record.finding.cause = cause
			layout_overflow_replace_string(&record.finding.parent_key, parent_key if parent_has_key else "", rt.persistent_allocator)
			layout_overflow_replace_string(&record.finding.suggestion, suggestion, rt.persistent_allocator)
			layout_overflow_replace_string(&record.finding.file, child.site.file, rt.persistent_allocator)
			layout_overflow_replace_string(&record.finding.component, child.site.component, rt.persistent_allocator)
			record.finding.line = child.site.line
			record.finding.column = child.site.column
			state.stats.duplicates += 1
			return
		}
		if len(state.records) >= LAYOUT_OVERFLOW_LIMIT {
			state.omitted += 1
			return
		}
		finding := Layout_Overflow_Finding{
			child=child.id,
			parent=parent.id,
			child_kind=child.kind,
			parent_kind=parent.kind,
			child_key=owned_with_allocator(child_key if child_has_key else "", rt.persistent_allocator),
			parent_key=owned_with_allocator(parent_key if parent_has_key else "", rt.persistent_allocator),
			child_path=layout_overflow_node_path(rt, child, rt.persistent_allocator),
			parent_path=layout_overflow_node_path(rt, parent, rt.persistent_allocator),
			file=owned_with_allocator(child.site.file, rt.persistent_allocator),
			line=child.site.line,
			column=child.site.column,
			component=owned_with_allocator(child.site.component, rt.persistent_allocator),
			axis=axis,
			available=available,
			required=required,
			cause=cause,
			suggestion=owned_with_allocator(suggestion, rt.persistent_allocator),
		}
		append(&state.records, Layout_Overflow_Record{finding=finding, last_seen_pass=pass})
		state.stats.reports_new += 1
	}

	layout_overflow_replace_string :: proc(destination: ^string, value: string, allocator: mem.Allocator) {
		if destination^ == value { return }
		layout_overflow_delete_string(destination^, allocator)
		destination^ = owned_with_allocator(value, allocator)
	}

	layout_overflow_min_name :: proc(axis: Layout_Overflow_Axis) -> string {
		return "min_height" if axis == .Vertical else "min_width"
	}

	layout_overflow_size_name :: proc(axis: Layout_Overflow_Axis) -> string {
		return "height" if axis == .Vertical else "width"
	}

	layout_overflow_suggestion_for :: proc(
		rt: ^Runtime,
		child, parent: ^Node,
		axis: Layout_Overflow_Axis,
		cause: Layout_Overflow_Cause,
		allowance: f32,
		child_name: string,
		parent_name: string,
	) -> string {
		size_name := layout_overflow_size_name(axis)
		min_name := layout_overflow_min_name(axis)
		parent_size := layout_overflow_size_name(axis)
		switch cause {
		case .Minimum:
			return fmt.aprintf("reduce %s %s to <= %.2f", child_name, min_name, maxf(allowance, 0), allocator=rt.scratch_allocator)
		case .Rigid:
			#partial switch child.kind {
			case .Text:
				if axis == .Horizontal {
					return fmt.aprintf("mark %s with text_style.overflow=.Ellipsis, or give it compress_weight=1 and %s <= %.2f, or widen %s",
						child_name, min_name, maxf(allowance, 0), parent_name, allocator=rt.scratch_allocator)
				}
				return fmt.aprintf("let %s shrink or wrap within %.2f, or make %s %s FIT_CONTENT/scrollable",
					child_name, maxf(allowance, 0), parent_name, parent_size, allocator=rt.scratch_allocator)
			case .Text_Field:
				return fmt.aprintf("give %s compress_weight=1 and %s <= %.2f, or make %s scroll along %s",
					child_name, min_name, maxf(allowance, 0), parent_name, "x" if axis == .Horizontal else "y", allocator=rt.scratch_allocator)
			case .Button:
				return fmt.aprintf("allow %s to compress (%s <= %.2f with compress_weight=1), use a shorter label, or make %s scrollable along %s",
					child_name, min_name, maxf(allowance, 0), parent_name, "x" if axis == .Horizontal else "y", allocator=rt.scratch_allocator)
			}
			return fmt.aprintf("set %s %s to <= %.2f, add compress_weight=1 with %s <= %.2f, or make %s %s FIT_CONTENT/scrollable",
				child_name, size_name, maxf(allowance, 0), min_name, maxf(allowance, 0), parent_name,
				parent_size, allocator=rt.scratch_allocator)
		case .Cross_Axis:
			#partial switch child.kind {
			case .Text:
				return fmt.aprintf("give %s height <= %.2f, wrap or ellipsize with overflow=.Ellipsis, or let %s size to its content",
					child_name, maxf(allowance, 0), parent_name, allocator=rt.scratch_allocator)
			}
			return fmt.aprintf("reduce %s %s to <= %.2f, or give %s %s FIT_CONTENT so it can hold the content",
				child_name, size_name, maxf(allowance, 0), parent_name, parent_size, allocator=rt.scratch_allocator)
		}
		return ""
	}

	layout_overflow_audit_parent_flow :: proc(rt: ^Runtime, parent: ^Node, pass: u64) {
		if !layout_overflow_flow_parent(parent) { return }
		children := parent.children[:]
		if len(children) == 0 { return }
		inner := layout_overflow_parent_inner(parent)
		gap := parent.style.gap
		if math.is_nan(gap) || math.is_inf(gap) || gap < 0 { gap = 0 }
		horizontal := parent.style.direction == .Row
		main_axis := Layout_Overflow_Axis.Horizontal if horizontal else Layout_Overflow_Axis.Vertical
		cross_axis := Layout_Overflow_Axis.Vertical if horizontal else Layout_Overflow_Axis.Horizontal
		flow_count := 0
		required: f32 = 0
		for child_id in children {
			child, found := rt.nodes[child_id]
			if !found || child == nil || !child.active || !child.present { continue }
			if positioned_placement_is_valid(child.placement) { continue }
			required += child.bounds.w if horizontal else child.bounds.h
			flow_count += 1
		}
		if flow_count == 0 { return }
		gap_total := gap*f32(max(flow_count-1, 0))
		main_available := maxf((inner.w if horizontal else inner.h)-gap_total, 0)
		if required-main_available > LAYOUT_OVERFLOW_EPSILON {
			// Offender selection: an explicit minimum that can absorb the deficit
			// is the actionable culprit; otherwise rigid children that exceed their
			// allowance are reported. Victims of another child's impossible floor
			// are not blamed twice.
			has_explicit_offender := false
			has_definite_rigid := false
			for child_id in children {
				child, found := rt.nodes[child_id]
				if !found || child == nil || !child.active || !child.present { continue }
				if positioned_placement_is_valid(child.placement) { continue }
				if layout_overflow_intent_exempt(rt, child, parent) { continue }
				floor := child.bounds.w if horizontal else child.bounds.h
				if floor <= LAYOUT_OVERFLOW_EPSILON { continue }
				allowance := main_available-(required-floor)
				authored_min := child.style.min_width if horizontal else child.style.min_height
				if authored_min > 0 && floor <= authored_min+LAYOUT_OVERFLOW_EPSILON &&
				   authored_min > allowance+LAYOUT_OVERFLOW_EPSILON && allowance >= 0 {
					has_explicit_offender = true
				} else if floor > main_available+LAYOUT_OVERFLOW_EPSILON {
					has_definite_rigid = true
				}
			}
			for child_id in children {
				child, found := rt.nodes[child_id]
				if !found || child == nil || !child.active || !child.present { continue }
				if positioned_placement_is_valid(child.placement) { continue }
				if layout_overflow_intent_exempt(rt, child, parent) { continue }
				floor := child.bounds.w if horizontal else child.bounds.h
				if floor <= LAYOUT_OVERFLOW_EPSILON { continue }
				allowance := main_available-(required-floor)
				authored_min := child.style.min_width if horizontal else child.style.min_height
				explicit_min := authored_min > 0 && floor <= authored_min+LAYOUT_OVERFLOW_EPSILON &&
					authored_min > allowance+LAYOUT_OVERFLOW_EPSILON && allowance >= 0
				if has_explicit_offender {
					if !explicit_min { continue }
				} else if has_definite_rigid {
					if floor <= main_available+LAYOUT_OVERFLOW_EPSILON { continue }
				} else if floor <= allowance+LAYOUT_OVERFLOW_EPSILON {
					continue
				}
				cause := Layout_Overflow_Cause.Minimum if explicit_min else Layout_Overflow_Cause.Rigid
				child_name := layout_overflow_node_name(rt, child)
				parent_name := layout_overflow_node_name(rt, parent)
				suggestion := layout_overflow_suggestion_for(rt, child, parent, main_axis, cause, allowance, child_name, parent_name)
				layout_overflow_append_or_update(rt, child, parent, main_axis, main_available, required, cause, suggestion, pass)
			}
		}
		// Cross-axis: a child whose cross size exceeds the parent's inner cross
		// extent requires space the parent does not have on that axis.
		cross_available := inner.h if horizontal else inner.w
		for child_id in children {
			child, found := rt.nodes[child_id]
			if !found || child == nil || !child.active || !child.present { continue }
			if positioned_placement_is_valid(child.placement) { continue }
			// Cross-axis overflow is actionable when the child explicitly asks for
			// more cross size or minimum than the parent gives. An implicit control
			// hit-target height (for example a 32-unit button in a compact 30-unit
			// row) is a theme default the author did not state as a layout minimum;
			// compact rows commonly rely on that and are not accidental overflow.
			explicit_cross := (child.style.height >= 0 || child.style.min_height > 0) if horizontal else
				(child.style.width >= 0 || child.style.min_width > 0)
			if !explicit_cross { continue }
			cross_required := child.bounds.h if horizontal else child.bounds.w
			if cross_required-cross_available <= LAYOUT_OVERFLOW_EPSILON { continue }
			if layout_overflow_intent_exempt(rt, child, parent) { continue }
			cause := Layout_Overflow_Cause.Cross_Axis
			// If an explicit min on the cross axis is the cause, name it as minimum.
			authored_min := child.style.min_height if horizontal else child.style.min_width
			if authored_min > 0 && cross_required <= authored_min+LAYOUT_OVERFLOW_EPSILON {
				cause = .Minimum
			}
			child_name := layout_overflow_node_name(rt, child)
			parent_name := layout_overflow_node_name(rt, parent)
			suggestion := layout_overflow_suggestion_for(rt, child, parent, cross_axis, cause, cross_available, child_name, parent_name)
			layout_overflow_append_or_update(rt, child, parent, cross_axis, cross_available, cross_required, cause, suggestion, pass)
		}
	}

	layout_overflow_audit :: proc(rt: ^Runtime) {
		if rt == nil { return }
		start := perf_mark_begin()
		state := &rt.layout_overflow
		if len(state.records) == 0 && state.records.allocator.procedure == nil {
			state.records = make([dynamic]Layout_Overflow_Record, 0, allocator=rt.persistent_allocator)
		}
		state.stats.audit_passes += 1
		pass := state.stats.audit_passes
		// A viewport change is a resize: clear earlier findings so the next
		// settle reports only failures that still exist with the new extents.
		if !state.has_viewport || !rect_equal(state.last_viewport, rt.viewport) {
			layout_overflow_clear_records(rt)
			state.last_viewport = rt.viewport
			state.has_viewport = true
		}
		state.omitted = 0
		// Audit each settled node once. The tree order reaches every retained
		// node regardless of overlays or cached regions.
		for id in rt.order {
			node, found := rt.nodes[id]
			if !found || node == nil || !node.active || !node.present { continue }
			state.stats.nodes_audited += 1
			if len(node.children) > 0 {
				layout_overflow_audit_parent_flow(rt, node, pass)
			}
		}
		// Prune findings that no longer occur in the settled tree.
		index := 0
		for index < len(state.records) {
			if state.records[index].last_seen_pass != pass {
				layout_overflow_finding_strings_destroy(&state.records[index].finding, rt.persistent_allocator)
				ordered_remove(&state.records, index)
				continue
			}
			index += 1
		}
		elapsed := perf_mark_elapsed_ns(start)
		state.stats.last_audit_ns = elapsed
		state.stats.total_audit_ns += elapsed
	}
}


