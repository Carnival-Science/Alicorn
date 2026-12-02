package alicorn

import "core:fmt"
import "core:strings"
import "core:testing"

// Issue #283: rt.seen keeps only the label and node kind of the first node
// declaration. The repeated-identity diagnostic must still describe the first
// and the duplicate declaration exactly: the first segment carries the first
// node's label and kind, and both carry the shared site, identity parent,
// scope leaf and item key.

Identity_Duplicate_Case :: enum { String_Key, U64_Key, Pair_Key, Unkeyed_Loop_In_Scope }

identity_duplicate_describe :: proc(rt: ^Runtime, c: Identity_Duplicate_Case) {
	invalidate_root(rt, "identity duplicate diagnostic fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("dup-root"), style=layout_style(.Column, width=-1, height=-1))
	labels := [2]string{"First control", "Second control"}
	switch c {
	case .String_Key:
		for label in labels {
			_, _ = button_begin(&ui, label, key_string("same"))
			button_end(&ui)
		}
	case .U64_Key:
		for label in labels {
			_, _ = button_begin(&ui, label, key_u64(7))
			button_end(&ui)
		}
	case .Pair_Key:
		for label in labels {
			_, _ = button_begin(&ui, label, key_pair(3, 9))
			button_end(&ui)
		}
	case .Unkeyed_Loop_In_Scope:
		if key_scope_u64(&ui, 42) {
			for label in labels {
				_, _ = button_begin(&ui, label)
				button_end(&ui)
			}
			key_scope_end(&ui)
		}
	}
	container_end(&ui)
	end_frame(&ui)
}

identity_duplicate_field :: proc(segment, name: string) -> string {
	start := strings.index(segment, name)
	if start < 0 { return "" }
	rest := segment[start+len(name):]
	end := strings.index_any(rest, " \n")
	if end < 0 { return rest }
	return rest[:end]
}

@(test)
test_repeated_node_identity_diagnostic_keeps_first_and_duplicate_declarations :: proc(t: ^testing.T) {
	expected_item_keys := [Identity_Duplicate_Case]string{
		.String_Key="string:\"same\"",
		.U64_Key="u64:7",
		.Pair_Key="pair:(3,9)",
		.Unkeyed_Loop_In_Scope="unkeyed",
	}
	expected_scope_leaf := [Identity_Duplicate_Case]string{
		.String_Key="<root-or-node>",
		.U64_Key="<root-or-node>",
		.Pair_Key="<root-or-node>",
		.Unkeyed_Loop_In_Scope="u64:42",
	}
	for c in Identity_Duplicate_Case {
		rt := new_runtime(Rect{0, 0, 320, 240})
		identity_duplicate_describe(&rt, c)
		message := rt.diagnostic
		first_at := strings.index(message, "first declaration: ")
		duplicate_at := strings.index(message, "duplicate declaration: ")
		testing.expectf(t, strings.contains(message, "Repeated widget identity") && first_at >= 0 && duplicate_at > first_at,
			"%v should report a repeated widget identity with both declarations: %q", c, message)
		if first_at < 0 || duplicate_at <= first_at { destroy_runtime(&rt); continue }
		first := message[first_at:duplicate_at]
		duplicate := message[duplicate_at:]
		testing.expectf(t, strings.contains(first, "label=\"First control\"") && strings.contains(duplicate, "label=\"Second control\""),
			"%v: each declaration must keep its own label: first=%q duplicate=%q", c, first, duplicate)
		testing.expectf(t, identity_duplicate_field(first, "node-kind=") == "Button" && identity_duplicate_field(duplicate, "node-kind=") == "Button",
			"%v: both declarations should report the Button node kind", c)
		for field in ([?]string{"identity-parent=", "scope-depth=", "scope-leaf=", "item-key=", "component="}) {
			testing.expectf(t, identity_duplicate_field(first, field) == identity_duplicate_field(duplicate, field),
				"%v: %s must match between first and duplicate (%q vs %q)", c, field,
				identity_duplicate_field(first, field), identity_duplicate_field(duplicate, field))
		}
		testing.expectf(t, identity_duplicate_field(first, "item-key=") == expected_item_keys[c] &&
			identity_duplicate_field(first, "scope-leaf=") == expected_scope_leaf[c],
			"%v: unexpected item key or scope leaf in %q", c, first)
		site := fmt.tprintf("identity_duplicate_diagnostic_test.odin:")
		testing.expectf(t, strings.contains(first, site) && strings.contains(duplicate, site),
			"%v: both declarations should name the shared call site", c)
		destroy_runtime(&rt)
	}
}
