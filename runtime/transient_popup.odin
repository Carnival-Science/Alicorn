package alicorn

import "core:unicode"
import "core:unicode/utf8"

// POPUP_TYPEAHEAD_CAPACITY bounds committed text retained for prefix search.
// Popup owners keep this small value state beside their own lifecycle state.
POPUP_TYPEAHEAD_CAPACITY :: 64

// Popup_Typeahead_State is caller-owned transient text. It contains no item
// identity or runtime references, so an owner can reset or discard it whenever
// its popup closes.
Popup_Typeahead_State :: struct {
	bytes:  [POPUP_TYPEAHEAD_CAPACITY]u8,
	length: int,
}

// Popup_Item_Label_Proc returns an item's current display label. The returned
// string is borrowed and is read only for the duration of the type-ahead call.
Popup_Item_Label_Proc :: #type proc(data: rawptr, index: int) -> string

// Popup_Item_View combines the shared enabled-item navigation policy with
// the one item-specific operation prefix type-ahead needs. navigation.data is
// also passed to label; callers can build the view from their existing
// Roving_View projection without allocating or retaining application data.
Popup_Item_View :: struct {
	navigation: Roving_View,
	label:      Popup_Item_Label_Proc,
}

// popup_typeahead_reset forgets the current prefix without clearing unused
// bytes. It is suitable for popup open/close paths where the buffer is
// immediately reused by the same owner.
popup_typeahead_reset :: proc(state: ^Popup_Typeahead_State) {
	if state == nil { return }
	state.length = 0
}

// popup_typeahead_match searches forward from current, wrapping through the
// enabled items. A negative or stale current index starts at the first item.
// Labels compare by Unicode lowercase code point; this intentionally does not
// perform locale-specific collation or Unicode normalization.
popup_typeahead_match :: proc(view: Popup_Item_View, current: int, prefix: string) -> int {
	items := view.navigation
	if view.label == nil || len(prefix) == 0 || len(prefix) > POPUP_TYPEAHEAD_CAPACITY || items.count <= 0 {
		return -1
	}
	start := current
	if !roving_index_valid(items, start) { start = items.count-1 }
	for offset in 1..=items.count {
		index := (start+offset)%items.count
		if !roving_enabled(items, index) { continue }
		if popup_text_has_prefix(view.label(items.data, index), prefix) { return index }
	}
	return -1
}

// popup_typeahead_input appends committed text, restarting the prefix when the
// accumulated query stops matching but the new input matches by itself. It
// returns the next matching enabled item after current, or -1 when there is
// no match. Matching is wrap-around. A full buffer may still restart if the
// new input independently matches; when no complete code point fits and no
// restart matches, the prior query is preserved. Callers apply a returned
// index immediately and own focus, reveal, selection, input consumption, and
// invalidation.
popup_typeahead_input :: proc(
	state: ^Popup_Typeahead_State,
	view: Popup_Item_View,
	text: string,
	current: int,
) -> int {
	if state == nil || len(text) == 0 || view.label == nil { return -1 }

	previous_length := clamp(state.length, 0, POPUP_TYPEAHEAD_CAPACITY)
	candidate: [POPUP_TYPEAHEAD_CAPACITY]u8
	for index in 0..<previous_length { candidate[index] = state.bytes[index] }
	candidate_length := popup_typeahead_copy(candidate[:], previous_length, text)

	// Like common native popup type-ahead, repeated or incompatible input starts
	// a new prefix only if that new text can identify an enabled item. Try this
	// even when the old buffer is full or the next complete UTF-8 code point
	// does not fit; capacity must not make type-ahead permanently unresponsive.
	if previous_length > 0 && (candidate_length == previous_length ||
		popup_typeahead_match(view, -1, string(candidate[:candidate_length])) < 0) {
		restarted: [POPUP_TYPEAHEAD_CAPACITY]u8
		restarted_length := popup_typeahead_copy(restarted[:], 0, text)
		if restarted_length > 0 && popup_typeahead_match(view, -1, string(restarted[:restarted_length])) >= 0 {
			candidate = restarted
			candidate_length = restarted_length
		} else if candidate_length == previous_length {
			// Nothing was appended and no valid replacement prefix exists. Keep
			// the last accepted query so callers do not treat ignored input as a
			// new navigation request.
			return -1
		}
	}

	state.bytes = candidate
	state.length = candidate_length
	return popup_typeahead_match(view, current, string(state.bytes[:state.length]))
}

@(private)
popup_typeahead_copy :: proc(destination: []u8, used: int, source: string) -> int {
	length := clamp(used, 0, len(destination))
	for offset := 0; offset < len(source); {
		_, width := utf8.decode_rune_in_string(source[offset:])
		if width <= 0 || width > len(source)-offset { width = 1 }
		if width > len(destination)-length { break }
		for byte_index in 0..<width { destination[length+byte_index] = source[offset+byte_index] }
		offset += width
		length += width
	}
	return length
}

@(private)
popup_text_has_prefix :: proc(value, prefix: string) -> bool {
	if len(prefix) == 0 { return false }
	value_offset := 0
	prefix_offset := 0
	for prefix_offset < len(prefix) {
		if value_offset >= len(value) { return false }
		value_rune, value_width := utf8.decode_rune_in_string(value[value_offset:])
		prefix_rune, prefix_width := utf8.decode_rune_in_string(prefix[prefix_offset:])
		if value_width <= 0 || prefix_width <= 0 { return false }
		if unicode.to_lower(value_rune) != unicode.to_lower(prefix_rune) { return false }
		value_offset += value_width
		prefix_offset += prefix_width
	}
	return true
}
