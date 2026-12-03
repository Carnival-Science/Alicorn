#+build !js

package alicorn

import "core:fmt"
import "core:strings"
import "core:testing"

// Issue #283: the source-site hash memo must return exactly hash_string for
// every input, including strings that reuse a memoized address with new bytes.

@(test)
test_source_hash_memo_matches_hash_string :: proc(t: ^testing.T) {
	memo := new(Source_Hash_Memo)
	defer free(memo)
	lengths := [?]int{0, 1, 7, 63, 64, 255, SOURCE_HASH_MEMO_MAX_BYTES, SOURCE_HASH_MEMO_MAX_BYTES+1, 1000}
	values := make([dynamic]string, 0, len(lengths)*3)
	defer {
		for value in values { delete(value) }
		delete(values)
	}
	for length in lengths {
		for variant in 0..<3 {
			sb := strings.builder_make(0, length)
			for index in 0..<length { strings.write_byte(&sb, u8('a'+(index*7+variant)%26)) }
			append(&values, strings.to_string(sb))
		}
	}
	// Two passes: the first populates slots, the second must hit or rehash
	// exactly; more strings than slots force collisions and eviction.
	for _ in 0..<2 {
		for value in values {
			testing.expectf(t, source_hash_string(memo, value) == hash_string(value),
				"memoized hash must equal hash_string for a %d-byte string", len(value))
		}
	}
	for index in 0..<SOURCE_HASH_MEMO_SLOTS*3 {
		value := fmt.tprintf("/src/app/feature_%d/component.odin", index)
		testing.expect(t, source_hash_string(memo, value) == hash_string(value), "colliding source strings must hash exactly")
		testing.expect(t, source_hash_string(memo, value) == hash_string(value), "a repeated lookup must hash exactly")
	}
	testing.expect(t, memo.hits > 0 && memo.misses > 0, "the memo should both hit and miss across the fixture")
	testing.expect(t, source_hash_string(nil, "no memo") == hash_string("no memo"), "a nil memo hashes directly")
}

@(test)
test_source_hash_memo_rehashes_reused_address_with_new_bytes :: proc(t: ^testing.T) {
	memo := new(Source_Hash_Memo)
	defer free(memo)
	buffer := make([]u8, 40)
	defer delete(buffer)
	copy(buffer, "/Users/example/app/settings_surface.odin")
	first := string(buffer)
	first_hash := source_hash_string(memo, first)
	testing.expect(t, first_hash == hash_string(first) && source_hash_string(memo, first) == first_hash,
		"a memoized heap string should hash exactly")
	copy(buffer, "/Users/example/app/workbench_surface.odin")
	second := string(buffer)
	testing.expect(t, raw_data(first) == raw_data(second) && len(first) == len(second),
		"the fixture reuses the memoized address and length")
	testing.expect(t, source_hash_string(memo, second) == hash_string(second) && hash_string(second) != first_hash,
		"new bytes at a memoized address must rehash, not reuse the stale hash")
}

source_hash_memo_test_describe :: proc(rt: ^Runtime) {
	invalidate_root(rt, "source hash memo identity fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("memo-root"), style=layout_style(.Column, width=-1, height=-1))
	for index in 0..<8 {
		container_begin(&ui, .Container, key=key_u64(u64(index+1)), style=layout_style(.Row, width=-1, height=20))
		_ = text(&ui, "label", key=key_string("label"))
		container_end(&ui)
		if key_scope_u64(&ui, u64(100+index)) {
			if key_scope_begin_ex(&ui, "nested") {
				container_begin(&ui, .Container, key=key_pair(u64(index), 7), style=layout_style(.Row, width=-1, height=20))
				container_end(&ui)
				key_scope_end(&ui)
			}
			key_scope_end(&ui)
		}
	}
	container_end(&ui)
	end_frame(&ui)
}

@(test)
test_node_ids_do_not_depend_on_source_hash_memo :: proc(t: ^testing.T) {
	with_memo := new_runtime(Rect{0, 0, 320, 600})
	defer destroy_runtime(&with_memo)
	without_memo := new_runtime(Rect{0, 0, 320, 600})
	defer destroy_runtime(&without_memo)
	saved := without_memo.source_hash_memo
	without_memo.source_hash_memo = nil
	defer without_memo.source_hash_memo = saved
	for _ in 0..<2 {
		source_hash_memo_test_describe(&with_memo)
		source_hash_memo_test_describe(&without_memo)
	}
	testing.expect(t, len(with_memo.order) > 0 && len(with_memo.order) == len(without_memo.order),
		"both runtimes should describe the same tree")
	same := len(with_memo.order) == len(without_memo.order)
	for index in 0..<min(len(with_memo.order), len(without_memo.order)) {
		if with_memo.order[index] != without_memo.order[index] { same = false }
	}
	testing.expect(t, same, "node IDs and order must be identical with and without the source hash memo")
	testing.expect(t, with_memo.source_hash_memo.hits > 0, "repeated source sites should hit the memo")
}
