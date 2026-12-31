package alicorn
import "core:mem"
import "core:strings"

hash_mix :: proc "contextless" (h, value: u64) -> u64 {
	result := h ~ value
	result *= 1099511628211
	return result
}

hash_string :: proc "contextless" (value: string) -> u64 {
	h: u64 = 1469598103934665603
	for i := 0; i < len(value); i += 1 {
		h = hash_mix(h, u64(value[i]))
	}
	return h
}

// Source_Hash_Memo memoizes hash_string for source-site strings (#283).
//
// Every emitted node hashes its call site's file path and component name.
// Those strings are long and repeat across thousands of emissions, and FNV-1a
// is strictly serial (one dependent multiply per byte), so hashing the path
// dominated identity generation. The memo returns exactly hash_string(value):
// a slot is reused only when its stored bytes equal the requested string, so
// a reused heap address with different contents misses and rehashes. Strings
// longer than SOURCE_HASH_MEMO_MAX_BYTES are hashed directly. Node IDs are
// unchanged.
SOURCE_HASH_MEMO_SLOTS :: 64
SOURCE_HASH_MEMO_MAX_BYTES :: 256

Source_Hash_Memo_Slot :: struct {
	length: int,
	hash: u64,
	bytes: [SOURCE_HASH_MEMO_MAX_BYTES]u8,
}

Source_Hash_Memo :: struct {
	slots: [SOURCE_HASH_MEMO_SLOTS]Source_Hash_Memo_Slot,
	hits: u64,
	misses: u64,
}

source_hash_string :: proc(memo: ^Source_Hash_Memo, value: string) -> u64 {
	length := len(value)
	if memo == nil || length == 0 || length > SOURCE_HASH_MEMO_MAX_BYTES { return hash_string(value) }
	// The address selects a slot; correctness rests on the byte comparison.
	index := int((u64(uintptr(raw_data(value))) ~ u64(length)) * 0x9E3779B97F4A7C15 >> 58)
	slot := &memo.slots[index]
	if slot.length == length && mem.compare_ptrs(&slot.bytes[0], raw_data(value), length) == 0 {
		memo.hits += 1
		return slot.hash
	}
	h := hash_string(value)
	slot.length = length
	slot.hash = h
	copy(slot.bytes[:], value)
	memo.misses += 1
	return h
}

identity_hash :: proc(parent: Node_ID, source: Source_Site, key: string, explicit_key: bool, memo: ^Source_Hash_Memo = nil) -> Node_ID {
	h := u64(1469598103934665603)
	h = hash_mix(h, u64(parent))
	h = hash_mix(h, source_hash_string(memo, source.file))
	h = hash_mix(h, u64(source.line))
	h = hash_mix(h, u64(source.column))
	h = hash_mix(h, source_hash_string(memo, source.component))
	if explicit_key {
		h = hash_mix(h, hash_string(key))
	}
	if h == 0 {
		h = 1
	}
	return Node_ID(h)
}

identity_hash_u64 :: proc(parent: Node_ID, source: Source_Site, key: u64, memo: ^Source_Hash_Memo = nil) -> Node_ID {
	h := u64(1469598103934665603)
	h = hash_mix(h, u64(parent))
	h = hash_mix(h, source_hash_string(memo, source.file))
	h = hash_mix(h, u64(source.line))
	h = hash_mix(h, u64(source.column))
	h = hash_mix(h, source_hash_string(memo, source.component))
	h = hash_mix(h, key)
	if h == 0 { h = 1 }
	return Node_ID(h)
}

identity_hash_key :: proc(parent: Node_ID, source: Source_Site, key: UI_Key, memo: ^Source_Hash_Memo = nil) -> Node_ID {
	h := u64(1469598103934665603)
	h = hash_mix(h, u64(parent))
	h = hash_mix(h, source_hash_string(memo, source.file))
	h = hash_mix(h, u64(source.line))
	h = hash_mix(h, u64(source.column))
	h = hash_mix(h, source_hash_string(memo, source.component))
	switch value in key {
	case UI_Unkeyed:
		h = hash_mix(h, 0)
	case string:
		h = hash_mix(h, 1)
		h = hash_mix(h, hash_string(value))
	case u64:
		h = hash_mix(h, 2)
		h = hash_mix(h, value)
	case UI_Key_Pair:
		h = hash_mix(h, 3)
		h = hash_mix(h, value.first)
		h = hash_mix(h, value.second)
	}
	if h == 0 { h = 1 }
	return Node_ID(h)
}

owned :: proc(value: string, allocator := context.allocator) -> string {
	if value == "" {
		return ""
	}
	copy, _ := strings.clone(value, allocator)
	return copy
}

owned_with_allocator :: proc(value: string, allocator: mem.Allocator) -> string {
	if value == "" { return "" }
	copy, err := strings.clone(value, allocator)
	if err != nil { return "" }
	return copy
}

