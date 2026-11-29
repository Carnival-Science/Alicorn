package main

import "core:os"
import "core:path/filepath"
import "core:testing"

@(test)
test_gallery_theme_path_resolves_from_executable_build_tree :: proc(t: ^testing.T) {
	root, temp_error := os.make_directory_temp("", "alicorn-gallery-theme-path-*", context.temp_allocator)
	if temp_error != nil {
		testing.expect(t, false, "a temporary source tree should be created")
		return
	}
	defer _ = os.remove_all(root)

	repository, repository_error := filepath.join({root, "repository"}, context.temp_allocator)
	executable_directory, executable_error := filepath.join({repository, "out", "examples"}, context.temp_allocator)
	working_directory, working_error := filepath.join({root, "outside"}, context.temp_allocator)
	theme_directory, theme_directory_error := filepath.join({repository, "examples", "08_control_gallery"}, context.temp_allocator)
	theme_path, theme_path_error := filepath.join({theme_directory, "theme.json"}, context.temp_allocator)
	if repository_error != nil || executable_error != nil || working_error != nil ||
		theme_directory_error != nil || theme_path_error != nil {
		testing.expect(t, false, "temporary source-tree paths should be constructed")
		return
	}

	if directory_error := os.make_directory_all(executable_directory); directory_error != nil {
		testing.expect(t, false, "the executable build directory should be created")
		return
	}
	if directory_error := os.make_directory_all(working_directory); directory_error != nil {
		testing.expect(t, false, "the unrelated working directory should be created")
		return
	}
	if directory_error := os.make_directory_all(theme_directory); directory_error != nil {
		testing.expect(t, false, "the source theme directory should be created")
		return
	}
	if write_error := os.write_entire_file(theme_path, "{}"); write_error != nil {
		testing.expect(t, false, "the source theme file should be created")
		return
	}

	found := gallery_theme_path_resolve_from_dirs(working_directory, executable_directory, context.temp_allocator)
	testing.expect(t, found == theme_path,
		"launching the executable from outside the repository should resolve theme.json from its build tree")
}
