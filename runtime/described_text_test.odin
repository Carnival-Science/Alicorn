#+build !js
package alicorn

import "core:reflect"
import "core:testing"

// Every proc that stores an application string in the open description must
// copy it once input was delivered (described_text.odin). Each string below is
// a view of one buffer, so a missed copy is a pointer into that buffer.

@(private="file")
Lent_Text :: struct { bytes: [4096]u8, used: int }

@(private="file")
lend :: proc(text: ^Lent_Text, value: string) -> string {
	start := text.used
	text.used += copy(text.bytes[start:], value)
	return string(text.bytes[start:text.used])
}

@(private="file")
is_lent :: proc(text: ^Lent_Text, value: string) -> bool {
	first := uintptr(raw_data(text.bytes[:]))
	at := uintptr(raw_data(value))
	return len(value) > 0 && at >= first && at < first+uintptr(len(text.bytes))
}

// Fields are found by reflection, so a string added to Description or
// Semantic_Descriptor is checked without editing this test.
@(private="file")
expect_no_lent_strings :: proc(t: ^testing.T, text: ^Lent_Text, value: any, loc := #caller_location) {
	for field in reflect.struct_fields_zipped(value.id) {
		if field.type.id != string { continue }
		held := (^string)(uintptr(value.data)+field.offset)^
		testing.expectf(t, !is_lent(text, held), "%v.%s still points at application text %q", value.id, field.name, held, loc=loc)
	}
}

@(private="file")
describe_with_lent_text :: proc(ctx: ^UI, text: ^Lent_Text) {
	container_begin_simple(ctx, .Root, label=lend(text, "root"), key=key_string("root"), style=layout_style())
	_ = key_scope_begin_ex(ctx, lend(text, "string scope"))
	_ = key_scope_begin_key(ctx, key_string(lend(text, "typed scope")))
	_ = text_simple(ctx, lend(text, "body"), key=key_string(lend(text, "body key")))
	_ = semantic_description(ctx, .Status, lend(text, "label"), lend(text, "description"), lend(text, "value"))
	_ = semantic_augment(ctx, description=lend(text, "augmented"))
	_ = tooltip(ctx, lend(text, "help"))
	_, _ = button_ex(ctx, lend(text, "plain key"), key=lend(text, "button key"))
	field := text_field_ex(ctx, lend(text, "field"), key=lend(text, "field key"))
	_ = field
	_ = semantic_text_field_label(ctx, lend(text, "field label"))
	slider := slider_f32(ctx, lend(text, "slider"), 0.5, 0, 1)
	_ = slider
	_ = semantic_range_value_text(ctx, lend(text, "half"))
	list := container_begin_simple(ctx, .Container, key=key_string("list"))
	collection := semantic_collection_begin(ctx, list, Semantic_ID{namespace=9, value=1}, .List, lend(text, "list"), 1, realized_last=1)
	_ = text_simple(ctx, "row")
	_ = semantic_collection_item(ctx, collection, 0, Semantic_Node_Description{
		id=Semantic_ID{namespace=9, value=2}, role=.List_Item,
		label=lend(text, "row label"), description=lend(text, "row description"), value=lend(text, "row value"),
	})
	container_end(ctx)
	_, _ = region_begin(ctx, lend(text, "region"), 1)
}

@(private="file")
describe_menu_with_lent_text :: proc(ctx: ^UI, text: ^Lent_Text) {
	container_begin_simple(ctx, .Root, key=key_string("root"), style=layout_style())
	container_end(ctx)
	if context_menu_begin(ctx, key_string("menu")) {
		context_menu_item(ctx, Action_ID(1), lend(text, "menu item"))
	}
}

@(private="file")
check_lent_text :: proc(t: ^testing.T, input_first: bool, describe: proc(ctx: ^UI, text: ^Lent_Text)) {
	rt := new_runtime(Rect{0, 0, 400, 300})
	defer destroy_runtime(&rt)
	text := new(Lent_Text)
	defer free(text)
	_ = context_menu_open(&rt, Rect{0, 0, 10, 10})
	ctx, should_build := begin_frame(&rt)
	if !testing.expect(t, should_build) { return }
	if input_first { interaction_consumption_note(&rt, 0, "test input") }
	describe(&ctx, text)
	testing.expect(t, text.used > 0 && len(rt.diagnostic) == 0, rt.diagnostic)
	if !input_first {
		testing.expect_value(t, rt.stats.described_strings_copied, 0)
		interaction_consumption_note(&rt, 0, "test input")
	}
	for item in rt.pending {
		expect_no_lent_strings(t, text, item.description)
		expect_no_lent_strings(t, text, item.semantic)
	}
	for label in rt.identity_labels { testing.expectf(t, !is_lent(text, label), "identity label %q", label) }
	for _, declaration in rt.identity_scopes {
		expect_no_lent_strings(t, text, declaration)
		if key, ok := declaration.key.(string); ok { testing.expectf(t, !is_lent(text, key), "scope key %q", key) }
	}
	testing.expect(t, rt.stats.described_strings_copied > 0)
}

@(test)
test_text_described_before_input_is_copied_when_input_arrives :: proc(t: ^testing.T) {
	check_lent_text(t, input_first=false, describe=describe_with_lent_text)
	check_lent_text(t, input_first=false, describe=describe_menu_with_lent_text)
}

@(test)
test_text_described_after_input_is_copied_as_it_arrives :: proc(t: ^testing.T) {
	check_lent_text(t, input_first=true, describe=describe_with_lent_text)
	check_lent_text(t, input_first=true, describe=describe_menu_with_lent_text)
}
