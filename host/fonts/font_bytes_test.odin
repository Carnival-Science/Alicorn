#+build !js

package alicorn_host_fonts

import "core:os"
import "core:slice"
import "core:testing"
import alicorn "../../runtime"
import runa "../../third_party/Runa"

// An installed system font, or "" where this machine has no protected one. Some
// Linux images ship system fonts that anyone can write, and those are copied.
@(private="file")
test_system_font :: proc() -> string {
	path: string
	when ODIN_OS == .Darwin {
		path = "/System/Library/Fonts/SFArabic.ttf"
	} else when ODIN_OS == .Windows {
		path = "C:/Windows/Fonts/segoeui.ttf"
	} else when ODIN_OS == .Linux {
		japanese, _ := linux_find_fallback({family="sans-serif", language="ja", codepoints=LINUX_JAPANESE_SAMPLE[:]}, context.temp_allocator)
		for candidate in ([]string{ui_fallback_font_path(), japanese}) {
			if _, stable := stable_font_path(candidate, context.temp_allocator); stable { return candidate }
		}
	}
	if path == "" || !os.exists(path) { return "" }
	return path
}

// Writes the bundled UI face to a file of the test's own.
@(private="file")
test_temp_font :: proc(t: ^testing.T, name: string) -> (directory, path: string, ok: bool) {
	err: os.Error
	directory, err = os.make_directory_temp("", "alicorn-font-*", context.temp_allocator)
	if !testing.expect(t, err == nil, "a temporary directory") { return }
	path, _ = os.join_path({directory, name}, context.temp_allocator)
	ok = testing.expect(t, os.write_entire_file(path, UI_FONT_DATA) == nil, "a temporary font")
	return
}

@(private="file")
test_face_shapes :: proc(rt: ^alicorn.Runtime, file: alicorn.Font_File_ID) -> bool {
	id := alicorn.font_face_load(rt, file, 0)
	face, found := alicorn.text_engine_font_face(&rt.text_engine, id)
	if !found { return false }
	return runa.font_lookup_glyph(&face.font, 'A') != 0 || runa.font_lookup_glyph(&face.font, 0x0633) != 0
}

@(test)
test_installed_font_is_mapped_and_shared_by_runtimes :: proc(t: ^testing.T) {
	path := test_system_font()
	if path == "" { return }
	first := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	second := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&second)

	files: [2]alicorn.Font_File_ID
	for rt, index in ([2]^alicorn.Runtime{&first, &second}) {
		bytes, ok := open_font_bytes(path, rt.text_engine.allocator)
		if !testing.expectf(t, ok && bytes.source != "", "%q should be mapped", path) {
			close_font_bytes(&bytes, rt.text_engine.allocator)
			alicorn.destroy_runtime(&first)
			return
		}
		size := len(bytes.data)
		files[index], _, _ = register_font_bytes(&rt.text_engine, &bytes, rt.text_engine.allocator)
		stats := alicorn.font_registry_stats(rt)
		testing.expect(t, files[index] != 0 && stats.mapped_bytes == size && stats.file_bytes == 0 && bytes.data == nil,
			"the registry should take the mapping and copy nothing")
	}
	testing.expect(t, test_face_shapes(&first, files[0]), "the first runtime reads its mapping")
	alicorn.destroy_runtime(&first)
	testing.expect(t, test_face_shapes(&second, files[1]), "destroying one runtime must not unmap another's file")
}

@(test)
test_other_fonts_are_copied_and_survive_truncation :: proc(t: ^testing.T) {
	directory, path, ok := test_temp_font(t, "mutable.ttf")
	if !ok { return }
	defer os.remove_all(directory)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)

	bytes, opened := open_font_bytes(path, rt.text_engine.allocator)
	testing.expect(t, opened && bytes.source == "", "a file outside the system directories is copied")
	file, _, _ := register_font_bytes(&rt.text_engine, &bytes, rt.text_engine.allocator)
	testing.expect(t, os.write_entire_file(path, []u8{}) == nil, "truncate the source")
	testing.expect(t, test_face_shapes(&rt, file), "a copy does not depend on its file")
}

@(test)
test_system_font_policy_rejects_temporary_files :: proc(t: ^testing.T) {
	directory, path, ok := test_temp_font(t, "user.ttf")
	if !ok { return }
	defer os.remove_all(directory)
	_, stable := stable_font_path(path, context.temp_allocator)
	testing.expect(t, !stable, "a user's file is not an installed system font")
	_, missing := stable_font_path("no-such-font.ttf", context.temp_allocator)
	testing.expect(t, !missing, "a missing file is not a system font")
}

// The policy exists so that this never happens to a mapped font in use. This pins
// what a mapping does when its file is replaced, and that Windows refuses to
// truncate it. Truncating a mapped file elsewhere faults on the next read, so it
// is not exercised here.
@(test)
test_mapping_under_replacement :: proc(t: ^testing.T) {
	directory, path, ok := test_temp_font(t, "mapped.ttf")
	if !ok { return }
	defer os.remove_all(directory)
	replacement, _ := os.join_path({directory, "replacement.ttf"}, context.temp_allocator)
	testing.expect(t, os.write_entire_file(replacement, []u8{1, 2, 3, 4}) == nil, "a replacement file")

	bytes, mapped := map_font_file(path, context.allocator)
	if !testing.expect(t, mapped, "the temporary font should map") { return }
	defer close_font_bytes(&bytes, context.allocator)

	when ODIN_OS == .Windows {
		testing.expect(t, os.write_entire_file(path, []u8{}) != nil, "Windows refuses to truncate a mapped file")
	}
	_ = os.rename(replacement, path)
	testing.expect(t, slice.equal(bytes.data, UI_FONT_DATA), "replacing the file leaves the old mapping intact")
}

// Every platform face a runtime reads on its own comes from the system, so none
// of them should cost a copy.
@(test)
test_platform_fallbacks_are_mapped :: proc(t: ^testing.T) {
	when ODIN_OS == .Darwin || ODIN_OS == .Windows {
		for mode in System_Fallbacks {
			rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
			defer alicorn.destroy_runtime(&rt)
			testing.expect(t, load_default_fonts(&rt, mode), "default fonts should load")
			run, ok := alicorn.text_run_build(&rt.text_engine, "日本語 简体 한국어 سلام", 20, allocator=context.allocator)
			defer if ok { alicorn.text_run_destroy(&run) }
			stats := alicorn.font_registry_stats(&rt)
			testing.expectf(t, stats.files > 0 && stats.mapped_files == stats.files && stats.file_bytes == 0,
				"%v: %d of %d files mapped, %d bytes copied", mode, stats.mapped_files, stats.files, stats.file_bytes)
		}
	}
}
