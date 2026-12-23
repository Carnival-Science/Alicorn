#+build darwin, linux

package alicorn_host_fonts

import "core:mem"
import "core:strings"
import "core:sys/posix"

// Directories the operating system or its package manager fills. A package
// update there replaces a file by renaming over it, which leaves a mapping of the
// old one intact.
@(private)
system_font_roots :: proc() -> []string {
	when ODIN_OS == .Darwin {
		@(static, rodata) roots := [?]string{"/System/Library/"}
	} else {
		@(static, rodata) roots := [?]string{"/usr/share/fonts/", "/nix/store/"}
	}
	return roots[:]
}

// stable_font_path returns the resolved path of an installed system font: one
// under a system font root that only its owner, the superuser, can write.
stable_font_path :: proc(path: string, allocator: mem.Allocator) -> (resolved: string, ok: bool) {
	buffer: [posix.PATH_MAX]byte
	// Resolving first means a link in a system directory cannot lead elsewhere.
	path_cstring, clone_err := strings.clone_to_cstring(path, context.allocator)
	if clone_err != nil { return }
	defer delete(path_cstring, context.allocator)
	real := posix.realpath(path_cstring, raw_data(buffer[:]))
	if real == nil { return }
	inside := false
	for root in system_font_roots() {
		if strings.has_prefix(string(real), root) { inside = true; break }
	}
	if !inside { return }
	info: posix.stat_t
	if posix.stat(real, &info) != .OK { return }
	if !posix.S_ISREG(info.st_mode) || info.st_uid != 0 || info.st_mode & {.IWGRP, .IWOTH} != {} { return }
	return strings.clone(string(real), allocator), true
}
