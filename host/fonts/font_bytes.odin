#+build !js

// How a host holds a font file. A file the operating system installs and manages
// is mapped read-only, so its pages are shared with the file cache and with every
// other process and Runtime that maps it. Any other file is copied: a mapping is
// not a snapshot, and a file truncated underneath one faults the process.
package alicorn_host_fonts

import "core:mem"
import vmem "core:mem/virtual"
import "core:os"
import "core:strings"
import alicorn "../../runtime"

Font_Bytes :: struct {
	data:   []u8,
	// The mapped file. Empty when data is an owned copy.
	source: string,
}

// open_font_bytes maps an installed system font and copies any other file.
open_font_bytes :: proc(path: string, allocator: mem.Allocator) -> (bytes: Font_Bytes, ok: bool) {
	stable, found := stable_font_path(path, context.allocator)
	if found {
		mapped, mapped_ok := map_font_file(stable, allocator)
		delete(stable, context.allocator)
		if mapped_ok { return mapped, true }
	}
	data, err := os.read_entire_file_from_path(path, allocator)
	return Font_Bytes{data=data}, err == nil
}

// map_font_file maps a file without asking whether it is safe to.
map_font_file :: proc(path: string, allocator: mem.Allocator) -> (bytes: Font_Bytes, ok: bool) {
	data, err := vmem.map_file_from_path(path, {.Read})
	// Windows reports a failed view as success with a nil pointer.
	if err != nil || raw_data(data) == nil { return {}, false }
	return Font_Bytes{data=data, source=strings.clone(path, allocator)}, true
}

unmap_font_data :: proc(data: []u8) {
	vmem.unmap_file(data)
}

close_font_bytes :: proc(bytes: ^Font_Bytes, allocator: mem.Allocator) {
	if bytes.source != "" {
		unmap_font_data(bytes.data)
		delete(bytes.source, allocator)
	} else {
		delete(bytes.data, allocator)
	}
	bytes^ = {}
}

// register_font_bytes gives the file to the registry, which takes a mapping as it
// is and copies anything else. bytes is empty afterwards either way.
register_font_bytes :: proc(
	engine: ^alicorn.Text_Engine,
	bytes: ^Font_Bytes,
	allocator: mem.Allocator,
) -> (id: alicorn.Font_File_ID, rejection: alicorn.Font_Rejection, rejected: bool) {
	if bytes.source != "" {
		id, rejection, rejected = alicorn.text_engine_font_file_adopt(engine, bytes.data, bytes.source, unmap_font_data)
		delete(bytes.source, allocator)
	} else {
		id, rejection, rejected = alicorn.text_engine_font_file_register(engine, bytes.data)
		delete(bytes.data, allocator)
	}
	bytes^ = {}
	return
}
