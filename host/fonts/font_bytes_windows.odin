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
	root, err := win.utf16_to_utf8(root_wide[:length], context.temp_allocator)
	if err != nil { return }
	fonts := strings.concatenate({strings.to_lower(root, context.temp_allocator), "\\fonts\\"}, context.temp_allocator)
	lower := strings.to_lower(path, context.temp_allocator)
	full, _ := strings.replace_all(lower, "/", "\\", context.temp_allocator)
	if !strings.has_prefix(full, fonts) || strings.contains(full, "\\..") { return }
	attributes := alicorn_get_file_attributes(win.utf8_to_wstring(full, context.temp_allocator))
	// A link could lead anywhere.
	if attributes == win.INVALID_FILE_ATTRIBUTES || attributes & win.FILE_ATTRIBUTE_REPARSE_POINT != 0 { return }
	return strings.clone(full, allocator), true
}
