package testui

import "core:fmt"
import "core:strings"
import alicorn "alicorn:runtime"

// Assertions that no text or label is cut off. Bounds checks pass for a button
// whose fixed width is smaller than its label, because the button's box is where
// it should be; these ask whether the shaped text fits that box.

Cut_Text_Failure :: enum {
	None,
	Invalid_Handle,
	Hard_Error,
	Missing_Node,
	Cut_Text,
}

// Cut_Text_Report is the outcome of expect_no_cut_text. count is how many nodes
// are cut off; node, cut and text describe the first of them in tree order. text
// is that node's whole text or label, borrowed until the next runtime mutation
// or description, as is the except slice the report keeps.
Cut_Text_Report :: struct {
	ok: bool,
	failure: Cut_Text_Failure,
	count: int,
	node: alicorn.Node_ID,
	cut: alicorn.Text_Cuts,
	text: string,
	within: alicorn.Node_ID,
	except: []alicorn.Node_ID,
}

// expect_no_cut_text asserts that no text or label is ellipsized, or larger than
// its own node's box (alicorn.Node_Presentation.text_cut). By default it covers
// the whole scene. within limits it to one node and its descendants: pass
// element.visual_node, or alicorn.node_by_key(handle.runtime, key, kind) for a
// container. except names subtrees whose truncation is intended, such as a list
// of file paths.
//
// It does not see clipping by an ancestor or the window (use expect_inside), so
// content scrolled out of view passes. Text fields scroll and are not checked.
expect_no_cut_text :: proc(
	handle: ^Test_Handle($T),
	within: alicorn.Node_ID = 0,
	except: []alicorn.Node_ID = nil,
) -> Cut_Text_Report {
	report := Cut_Text_Report{within=within, except=except}
	if handle == nil || handle.runtime == nil {
		report.failure = .Invalid_Handle
		return report
	}
	if handle.hard_error_active {
		report.failure = .Hard_Error
		return report
	}
	rt := handle.runtime
	if within != 0 {
		if _, found := alicorn.node_presentation(rt, within); !found {
			report.failure = .Missing_Node
			return report
		}
	}
	order, order_ok := alicorn.retained_node_order(rt)
	if !order_ok {
		report.failure = .Invalid_Handle
		return report
	}
	for id in order {
		view, cut := cut_text_candidate(rt, id, within, except)
		if !cut { continue }
		if report.count == 0 {
			report.node = id
			report.cut = view.text_cut
			report.text = view.label if len(view.label) > 0 && view.kind != .Text else view.text
		}
		report.count += 1
	}
	if report.count > 0 { report.failure = .Cut_Text }
	report.ok = report.failure == .None
	return report
}

// cut_text_diagnostic explains a failed expect_no_cut_text and lists the cut
// nodes (at most 12). The result uses the temporary allocator.
cut_text_diagnostic :: proc(handle: ^Test_Handle($T), report: Cut_Text_Report) -> string {
	if report.ok { return "no text is cut off" }
	if report.failure != .Cut_Text || handle == nil || handle.runtime == nil {
		return fmt.tprintf("cut text assertion could not run: %v", report.failure)
	}
	rt := handle.runtime
	sb := strings.builder_make(0, 256, context.temp_allocator)
	fmt.sbprintf(&sb, "%d node(s) with cut off text:", report.count)
	shown := 0
	order, _ := alicorn.retained_node_order(rt)
	for id in order {
		view, cut := cut_text_candidate(rt, id, report.within, report.except)
		if !cut { continue }
		if shown == 12 { fmt.sbprintf(&sb, " ..."); break }
		value := view.label if len(view.label) > 0 && view.kind != .Text else view.text
		fmt.sbprintf(&sb, "\n  %v %q (node %d):", view.kind, value, id)
		for way in view.text_cut { fmt.sbprintf(&sb, " %v", way) }
		fmt.sbprintf(&sb, "; node %.1fx%.1f, shaped text %.1fx%.1f",
			view.bounds.w, view.bounds.h, view.text_run.width, view.text_run.height)
		shown += 1
	}
	return strings.to_string(sb)
}

@(private)
cut_text_candidate :: proc(
	rt: ^alicorn.Runtime,
	id, within: alicorn.Node_ID,
	except: []alicorn.Node_ID,
) -> (view: alicorn.Node_Presentation, cut: bool) {
	if within != 0 && !alicorn.node_is_within(rt, id, within) { return }
	found: bool
	view, found = alicorn.node_presentation(rt, id)
	if !found || view.text_cut == {} { return }
	for skipped in except {
		if alicorn.node_is_within(rt, id, skipped) { return }
	}
	return view, true
}
