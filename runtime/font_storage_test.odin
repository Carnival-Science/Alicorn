#+build !js
package alicorn

import "core:testing"

// Each test has its own release proc and counter: tests run in parallel and a
// release proc has no context argument.

@(private="file") adopt_releases: int
@(private="file") duplicate_releases: int
@(private="file") rejection_releases: int
@(private="file") collection_releases: int

@(private="file")
font_test_owned_copy :: proc(bytes: []u8) -> []u8 {
	data := make([]u8, len(bytes), context.allocator)
	copy(data, bytes)
	return data
}

@(test)
test_adopted_font_is_not_copied_and_is_released_once :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0,0,80,50})
	data := font_test_owned_copy(IMAGE_ASSET_TEST_FONT)
	id, _, rejected := text_engine_font_file_adopt(&rt.text_engine, data, "font-a", proc(data: []u8) {
		adopt_releases += 1
		delete(data, context.allocator)
	})
	stored := rt.text_engine.font_files[id]
	testing.expect(t, id != 0 && !rejected && stored != nil && raw_data(stored.data) == raw_data(data),
		"the registry should hold the caller's bytes, not a copy")
	stats := font_registry_stats(&rt)
	testing.expect(t, stats.mapped_bytes == len(IMAGE_ASSET_TEST_FONT) && stats.mapped_files == 1 &&
		stats.files == 1 && stats.file_bytes == 0, "mapped bytes are accounted apart from copies")
	testing.expect(t, font_face_load(&rt, id, 0) != 0 && adopt_releases == 0, "bytes stay held while faces exist")
	destroy_runtime(&rt)
	testing.expect(t, adopt_releases == 1, "destruction releases the bytes exactly once")
}

@(test)
test_adopted_font_duplicates_and_application_copies :: proc(t: ^testing.T) {
	release :: proc(data: []u8) {
		duplicate_releases += 1
		delete(data, context.allocator)
	}
	rt := new_runtime(Rect{0,0,80,50})
	first, _, _ := text_engine_font_file_adopt(&rt.text_engine, font_test_owned_copy(IMAGE_ASSET_TEST_FONT), "font-a", release)
	again, _, rejected := text_engine_font_file_adopt(&rt.text_engine, font_test_owned_copy(IMAGE_ASSET_TEST_FONT), "font-a", release)
	testing.expect(t, again == first && !rejected && duplicate_releases == 1,
		"a second mapping of one file should be released and the first reused")

	// Bytes an application supplies stay in a copy of their own.
	copied := font_file_load_bytes(&rt, IMAGE_ASSET_TEST_FONT)
	testing.expect(t, copied != 0 && copied != first && font_registry_stats(&rt).file_bytes == len(IMAGE_ASSET_TEST_FONT),
		"application bytes must not depend on a mapping")
	// A mapping identical to an owned copy is not kept.
	mono, _, _ := text_engine_font_file_adopt(&rt.text_engine, font_test_owned_copy(IMAGE_ASSET_TEST_MONO_FONT), "font-b", release)
	_ = mono
	owned := font_file_load_bytes(&rt, IMAGE_ASSET_TEST_MONO_FONT)
	testing.expect(t, owned != 0 && owned != mono, "an application copy is separate from a mapping of the same file")
	same, _, _ := text_engine_font_file_adopt(&rt.text_engine, font_test_owned_copy(IMAGE_ASSET_TEST_FONT), "font-c", release)
	testing.expect(t, same == copied && duplicate_releases == 2, "an owned copy of the same bytes serves a later mapping")
	destroy_runtime(&rt)
	testing.expect(t, duplicate_releases == 4, "every adopted buffer is released exactly once")
}

@(test)
test_adopted_font_rejections_release_and_name_the_limit :: proc(t: ^testing.T) {
	release :: proc(data: []u8) {
		rejection_releases += 1
		delete(data, context.allocator)
	}
	rt := new_runtime(Rect{0,0,80,50})
	defer destroy_runtime(&rt)

	_, rejection, rejected := text_engine_font_file_adopt(&rt.text_engine, font_test_owned_copy([]u8{0, 1, 2, 3}), "garbage", release)
	testing.expect(t, rejected && rejection == .Unsupported_Format && rejection_releases == 1, "garbage is released")
	_, rejection, rejected = text_engine_font_file_adopt(&rt.text_engine, font_test_padded(FONT_FACE_FILE_BYTE_LIMIT+1, 1), "large", release)
	testing.expect(t, rejected && rejection == .File_Too_Large && rejection_releases == 2, "one file keeps its limit")
	rt.text_engine.font_mapped_bytes = FONT_REGISTRY_MAPPED_BYTE_LIMIT-1
	_, rejection, rejected = text_engine_font_file_adopt(&rt.text_engine, font_test_owned_copy(IMAGE_ASSET_TEST_FONT), "full", release)
	testing.expect(t, rejected && rejection == .Registry_Full && rejection_releases == 3, "mappings are bounded too")
	rt.text_engine.font_mapped_bytes = 0
	testing.expect(t, font_registry_stats(&rt).files == 0, "nothing rejected is retained")
}

@(test)
test_adopted_collection_serves_distinct_faces :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0,0,80,50})
	collection := font_test_owned_copy(font_test_make_two_face_ttc(IMAGE_ASSET_TEST_FONT, IMAGE_ASSET_TEST_MONO_FONT))
	file, _, _ := text_engine_font_file_adopt(&rt.text_engine, collection, "collection", proc(data: []u8) {
		collection_releases += 1
		delete(data, context.allocator)
	})
	first := font_face_load(&rt, file, 0)
	second := font_face_load(&rt, file, 1)
	testing.expect(t, first != 0 && second != 0 && first != second && collection_releases == 0,
		"both faces of one adopted collection should load")
	destroy_runtime(&rt)
	testing.expect(t, collection_releases == 1, "a collection is released once however many faces used it")
}
