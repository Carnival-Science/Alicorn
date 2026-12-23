#+build windows

package alicorn_host_fonts

import "core:mem"
import "core:strings"
import win "core:sys/windows"

foreign import alicorn_font_kernel32 "system:Kernel32.lib"
@(default_calling_convention="system")
foreign alicorn_font_kernel32 {
	@(link_name="GetWindowsDirectoryW")
	alicorn_get_windows_directory :: proc(buffer: [^]u16, size: u32) -> u32 ---
	@(link_name="GetFileAttributesW")
	alicorn_get_file_attributes :: proc(path: cstring16) -> u32 ---
}

// stable_font_path returns the path of a font in the Windows font directory,
// which only an administrator can write. Windows also refuses to truncate or
// delete a file while it is mapped. Per-user fonts are copied.
stable_font_path :: proc(path: string, allocator: mem.Allocator) -> (resolved: string, ok: bool) {
	root_wide: [260]u16
	length := alicorn_get_windows_directory(raw_data(root_wide[:]), len(root_wide))
	if length == 0 || length >= len(root_wide) { return }
	root, err := win.utf16_to_utf8(root_wide[:length], context.allocator)
	if err != nil { return }
	defer delete(root, context.allocator)
	root_lower := strings.to_lower(root, context.allocator)
	defer delete(root_lower, context.allocator)
	fonts := strings.concatenate({root_lower, "\\fonts\\"}, context.allocator)
	defer delete(fonts, context.allocator)
	lower := strings.to_lower(path, context.allocator)
	defer delete(lower, context.allocator)
	full, full_allocated := strings.replace_all(lower, "/", "\\", context.allocator)
	defer if full_allocated { delete(full, context.allocator) }
	if !strings.has_prefix(full, fonts) || strings.contains(full, "\\..") { return }
	wide := win.utf8_to_utf16(full, context.allocator)
	if len(wide) == 0 { return }
	defer delete(wide, context.allocator)
	attributes := alicorn_get_file_attributes(cast(cstring16)raw_data(wide))
	// A link could lead anywhere.
	if attributes == win.INVALID_FILE_ATTRIBUTES || attributes & win.FILE_ATTRIBUTE_REPARSE_POINT != 0 { return }
	return strings.clone(full, allocator), true
}
