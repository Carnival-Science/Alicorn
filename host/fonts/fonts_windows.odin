#+build windows

package alicorn_host_fonts

import "core:mem"
import "core:strings"
import win "core:sys/windows"
import "core:unicode/utf8"
import alicorn "../../runtime"
import runa "../../third_party/Runa"

foreign import alicorn_dwrite "system:Dwrite.lib"
foreign alicorn_dwrite {
	DWriteCreateFactory :: proc "system" (factory_type: u32, iid: ^win.GUID, factory: ^rawptr) -> win.HRESULT ---
}

foreign import alicorn_kernel32 "system:Kernel32.lib"
foreign alicorn_kernel32 {
	GetUserDefaultUILanguage :: proc "system" () -> u16 ---
}

WIN32_DWRITE_FACTORY2_IID :: win.GUID{
	Data1=0x0439FC60, Data2=0xCA44, Data3=0x4994,
	Data4=[8]win.BYTE{0x8D,0xEE,0x3A,0x9A,0xF7,0xB7,0x32,0xEC},
}
WIN32_DWRITE_TEXT_ANALYSIS_SOURCE_IID :: win.GUID{
	Data1=0x688E1A58, Data2=0x5094, Data3=0x47C8,
	Data4=[8]win.BYTE{0xAD,0xC8,0xFB,0xCE,0xA6,0x0A,0xE9,0x2B},
}
WIN32_DWRITE_LOCAL_FONT_FILE_LOADER_IID :: win.GUID{
	Data1=0xB2D9F3EC, Data2=0xC9FE, Data3=0x4A11,
	Data4=[8]win.BYTE{0xA2,0xEC,0xD8,0x62,0x08,0xF7,0xC0,0xA2},
}
WIN32_IUNKNOWN_IID :: win.GUID{
	Data1=0, Data2=0, Data3=0,
	Data4=[8]win.BYTE{0xC0,0,0,0,0,0,0,0x46},
}

Win32_DWrite_Object :: struct { vtable: ^rawptr }
Win32_DWrite_Text_Source :: struct {
	vtable: ^rawptr,
	text: []u16,
	locale: []u16,
	reading_direction: i32,
}

Win32_DWrite_Sample :: struct {
	text: string,
	locale: string,
}

Win32_DWrite_Query_Interface :: proc "system" (self: rawptr, iid: ^win.GUID, result: ^rawptr) -> win.HRESULT
Win32_DWrite_Add_Ref :: proc "system" (self: rawptr) -> u32
Win32_DWrite_Release :: proc "system" (self: rawptr) -> u32
Win32_DWrite_Get_Text_At_Position :: proc "system" (self: rawptr, position: u32, text: ^^u16, length: ^u32) -> win.HRESULT
Win32_DWrite_Get_Text_Before_Position :: proc "system" (self: rawptr, position: u32, text: ^^u16, length: ^u32) -> win.HRESULT
Win32_DWrite_Get_Reading_Direction :: proc "system" (self: rawptr) -> i32
Win32_DWrite_Get_Locale_Name :: proc "system" (self: rawptr, position: u32, length: ^u32, locale: ^^u16) -> win.HRESULT
Win32_DWrite_Get_Number_Substitution :: proc "system" (self: rawptr, position: u32, length: ^u32, substitution: ^rawptr) -> win.HRESULT

Win32_DWrite_Get_System_Font_Fallback :: proc "system" (self: rawptr, fallback: ^rawptr) -> win.HRESULT
Win32_DWrite_Map_Characters :: proc "system" (
	self: rawptr,
	source: rawptr,
	text_position, text_length: u32,
	base_font_collection: rawptr,
	base_family_name: ^u16,
	weight, style, stretch: u32,
	mapped_length: ^u32,
	mapped_font: ^rawptr,
	scale: ^f32,
) -> win.HRESULT
Win32_DWrite_Font_Create_Face :: proc "system" (self: rawptr, face: ^rawptr) -> win.HRESULT
Win32_DWrite_Face_Get_Files :: proc "system" (self: rawptr, count: ^u32, files: ^rawptr) -> win.HRESULT
Win32_DWrite_Face_Get_Index :: proc "system" (self: rawptr) -> u32
Win32_DWrite_File_Get_Reference_Key :: proc "system" (self: rawptr, key: ^rawptr, key_size: ^u32) -> win.HRESULT
Win32_DWrite_File_Get_Loader :: proc "system" (self: rawptr, loader: ^rawptr) -> win.HRESULT
Win32_DWrite_Loader_Get_Path_Length :: proc "system" (self: rawptr, key: rawptr, key_size: u32, length: ^u32) -> win.HRESULT
Win32_DWrite_Loader_Get_Path :: proc "system" (self: rawptr, key: rawptr, key_size: u32, path: [^]u16, size: u32) -> win.HRESULT
Win32_DWrite_Loader_Create_Stream :: proc "system" (self: rawptr, key: rawptr, key_size: u32, stream: ^rawptr) -> win.HRESULT
Win32_DWrite_Stream_Get_Size :: proc "system" (self: rawptr, size: ^u64) -> win.HRESULT
Win32_DWrite_Stream_Read_Fragment :: proc "system" (self: rawptr, data: ^^u8, offset, size: u64, fragment_context: ^rawptr) -> win.HRESULT
Win32_DWrite_Stream_Release_Fragment :: proc "system" (self: rawptr, fragment_context: rawptr)

win32_dwrite_succeeded :: proc(result: win.HRESULT) -> bool { return i32(result) >= 0 }

win32_dwrite_method :: proc(object: rawptr, index: int) -> rawptr {
	if object == nil { return nil }
	com := (^Win32_DWrite_Object)(object)
	return (cast([^]rawptr)com.vtable)[index]
}

win32_dwrite_release :: proc(object: rawptr) {
	if object == nil { return }
	release := transmute(Win32_DWrite_Release)(win32_dwrite_method(object, 2))
	_ = release(object)
}

win32_dwrite_source_add_ref :: proc "system" (self: rawptr) -> u32 { _ = self; return 1 }
win32_dwrite_source_release :: proc "system" (self: rawptr) -> u32 { _ = self; return 1 }

win32_dwrite_source_query_interface :: proc "system" (self: rawptr, iid: ^win.GUID, result: ^rawptr) -> win.HRESULT {
	if result == nil { return win.HRESULT(-2147467261) }
	result^ = nil
	if iid == nil { return win.HRESULT(-2147467261) }
	is_unknown := iid.Data1 == WIN32_IUNKNOWN_IID.Data1 && iid.Data2 == WIN32_IUNKNOWN_IID.Data2 &&
		iid.Data3 == WIN32_IUNKNOWN_IID.Data3 && iid.Data4 == WIN32_IUNKNOWN_IID.Data4
	is_source := iid.Data1 == WIN32_DWRITE_TEXT_ANALYSIS_SOURCE_IID.Data1 &&
		iid.Data2 == WIN32_DWRITE_TEXT_ANALYSIS_SOURCE_IID.Data2 &&
		iid.Data3 == WIN32_DWRITE_TEXT_ANALYSIS_SOURCE_IID.Data3 &&
		iid.Data4 == WIN32_DWRITE_TEXT_ANALYSIS_SOURCE_IID.Data4
	if !is_unknown && !is_source {
		return win.HRESULT(-2147467262)
	}
	result^ = self
	_ = win32_dwrite_source_add_ref(self)
	return win.HRESULT(0)
}

win32_dwrite_source_get_text_at :: proc "system" (self: rawptr, position: u32, text: ^^u16, length: ^u32) -> win.HRESULT {
	if text == nil || length == nil { return win.HRESULT(-2147467261) }
	source := (^Win32_DWrite_Text_Source)(self)
	if position >= u32(len(source.text)) {
		text^, length^ = nil, 0
		return win.HRESULT(0)
	}
	text^ = &source.text[int(position)]
	length^ = u32(len(source.text)-int(position))
	return win.HRESULT(0)
}

win32_dwrite_source_get_text_before :: proc "system" (self: rawptr, position: u32, text: ^^u16, length: ^u32) -> win.HRESULT {
	if text == nil || length == nil { return win.HRESULT(-2147467261) }
	source := (^Win32_DWrite_Text_Source)(self)
	if position == 0 || position > u32(len(source.text)) {
		text^, length^ = nil, 0
		return win.HRESULT(0)
	}
	text^ = &source.text[0]
	length^ = position
	return win.HRESULT(0)
}

win32_dwrite_source_get_direction :: proc "system" (self: rawptr) -> i32 {
	return (^Win32_DWrite_Text_Source)(self).reading_direction
}

win32_dwrite_source_get_locale :: proc "system" (self: rawptr, position: u32, length: ^u32, locale: ^^u16) -> win.HRESULT {
	if length == nil || locale == nil { return win.HRESULT(-2147467261) }
	source := (^Win32_DWrite_Text_Source)(self)
	if position >= u32(len(source.text)) {
		length^, locale^ = 0, nil
		return win.HRESULT(0)
	}
	length^ = u32(len(source.text)-int(position))
	locale^ = &source.locale[0]
	return win.HRESULT(0)
}

win32_dwrite_source_get_number_substitution :: proc "system" (self: rawptr, position: u32, length: ^u32, substitution: ^rawptr) -> win.HRESULT {
	if length == nil || substitution == nil { return win.HRESULT(-2147467261) }
	source := (^Win32_DWrite_Text_Source)(self)
	length^ = u32(max(int(len(source.text))-int(position), 0))
	substitution^ = nil
	return win.HRESULT(0)
}

win32_dwrite_utf16 :: proc(value: string, allocator := context.allocator) -> []u16 {
	result := make([dynamic]u16, 0, max(len(value), 2), allocator)
	for offset := 0; offset < len(value); {
		codepoint, byte_count := utf8.decode_rune_in_string(value[offset:])
		if byte_count <= 0 { byte_count = 1 }
		offset += byte_count
		if codepoint <= 0xFFFF {
			append(&result, u16(codepoint))
		} else {
			value32 := u32(codepoint)-0x10000
			append(&result, u16(0xD800+(value32>>10)), u16(0xDC00+(value32&0x3FF)))
		}
	}
	return result[:]
}

win32_dwrite_utf16_locale :: proc(value: string, allocator := context.allocator) -> []u16 {
	result := make([dynamic]u16, 0, len(value)+1, allocator)
	for byte in value { append(&result, u16(byte)) }
	append(&result, 0)
	return result[:]
}

win32_dwrite_localized_samples :: proc() -> [12]Win32_DWrite_Sample {
	language := GetUserDefaultUILanguage()
	preferred_han := "en-US"
	switch language {
	case 0x0411: preferred_han = "ja-JP"
	case 0x0412: preferred_han = "ko-KR"
	case 0x0404, 0x0C04, 0x1404, 0x7C04: preferred_han = "zh-TW"
	case 0x0804, 0x1004, 0x7804: preferred_han = "zh-CN"
	}
	return [12]Win32_DWrite_Sample{
		{"語", preferred_han},
		{"日本語", "ja-JP"},
		{"简体中文", "zh-CN"},
		{"繁體中文", "zh-TW"},
		{"한국어", "ko-KR"},
		{"سلام", "ar-SA"},
		{"🎉", "en-US"},
		{"❤️", "en-US"},
		{"👍🏽", "en-US"},
		{"👩‍💻", "en-US"},
		{"1️⃣", "en-US"},
		{"🇯🇵", "en-US"},
	}
}

win32_dwrite_locale_reading_direction :: proc(locale: string) -> i32 {
	// DWRITE_READING_DIRECTION_RIGHT_TO_LEFT. The small startup sample list
	// currently contains Arabic as its only RTL language.
	if strings.has_prefix(locale, "ar") { return 1 }
	return 0 // DWRITE_READING_DIRECTION_LEFT_TO_RIGHT
}

// win32_dwrite_map_font returns the IDWriteFont the system fallback would use
// for one sample, without reading its file. The caller releases it.
win32_dwrite_map_font :: proc(fallback: rawptr, sample: string, locale_name: string) -> (font: rawptr, rejection: alicorn.Font_Rejection) {
	text := win32_dwrite_utf16(sample)
	locale := win32_dwrite_utf16_locale(locale_name)
	defer delete(text, context.allocator)
	defer delete(locale, context.allocator)
	rejection = .Unavailable
	if len(text) == 0 { return }
	source_vtable := [?]rawptr{
		transmute(rawptr)win32_dwrite_source_query_interface,
		transmute(rawptr)win32_dwrite_source_add_ref,
		transmute(rawptr)win32_dwrite_source_release,
		transmute(rawptr)win32_dwrite_source_get_text_at,
		transmute(rawptr)win32_dwrite_source_get_text_before,
		transmute(rawptr)win32_dwrite_source_get_direction,
		transmute(rawptr)win32_dwrite_source_get_locale,
		transmute(rawptr)win32_dwrite_source_get_number_substitution,
	}
	source := Win32_DWrite_Text_Source{
		&source_vtable[0], text, locale, win32_dwrite_locale_reading_direction(locale_name),
	}
	map_characters := transmute(Win32_DWrite_Map_Characters)(win32_dwrite_method(fallback, 3))
	mapped_length: u32
	mapped_font: rawptr
	scale: f32
	map_result := map_characters(fallback, rawptr(&source), 0, u32(len(text)), nil, nil, 400, 0, 5, &mapped_length, &mapped_font, &scale)
	if !win32_dwrite_succeeded(map_result) || mapped_font == nil || mapped_length != u32(len(text)) {
		if mapped_font != nil { win32_dwrite_release(mapped_font) }
		return
	}
	// The retained face stack has no per-face em-scale field yet. Refuse
	// non-unit DirectWrite mappings rather than silently producing incorrect
	// glyph size and line metrics.
	if scale < 0.999 || scale > 1.001 {
		win32_dwrite_release(mapped_font)
		return nil, .Unsupported_Format
	}
	return mapped_font, rejection
}

// win32_dwrite_font_file returns the file behind a mapped font. A file in the
// Windows font directory is mapped; any other local file is copied.
win32_dwrite_font_file :: proc(mapped_font: rawptr, allocator: mem.Allocator) -> (bytes: Font_Bytes, face_index: int, rejection: alicorn.Font_Rejection, ok: bool) {
	rejection = .Unavailable
	// IDWriteFont has 11 methods after IUnknown; CreateFontFace is slot 13.
	create_face := transmute(Win32_DWrite_Font_Create_Face)(win32_dwrite_method(mapped_font, 13))
	font_face: rawptr
	if !win32_dwrite_succeeded(create_face(mapped_font, &font_face)) || font_face == nil {
		win32_dwrite_release(font_face)
		return
	}
	defer { win32_dwrite_release(font_face) }
	get_index := transmute(Win32_DWrite_Face_Get_Index)(win32_dwrite_method(font_face, 5))
	face_index = int(get_index(font_face))
	get_files := transmute(Win32_DWrite_Face_Get_Files)(win32_dwrite_method(font_face, 4))
	// A face backed by multiple files is not a single SFNT/TTC byte blob and
	// cannot be registered by Runa's current face loader. Query the count first
	// as required by IDWriteFontFace::GetFiles, then accept exactly one file.
	file_count: u32
	if !win32_dwrite_succeeded(get_files(font_face, &file_count, nil)) { return }
	if file_count != 1 {
		rejection = .Unsupported_Format
		return
	}
	file: rawptr
	requested_file_count := u32(1)
	if !win32_dwrite_succeeded(get_files(font_face, &requested_file_count, &file)) || file == nil {
		win32_dwrite_release(file)
		return
	}
	defer { win32_dwrite_release(file) }
	get_reference_key := transmute(Win32_DWrite_File_Get_Reference_Key)(win32_dwrite_method(file, 3))
	get_loader := transmute(Win32_DWrite_File_Get_Loader)(win32_dwrite_method(file, 4))
	reference_key: rawptr
	reference_key_size: u32
	loader: rawptr
	if !win32_dwrite_succeeded(get_reference_key(file, &reference_key, &reference_key_size)) || reference_key == nil || reference_key_size == 0 { return }
	if !win32_dwrite_succeeded(get_loader(file, &loader)) || loader == nil {
		win32_dwrite_release(loader)
		return
	}
	defer { win32_dwrite_release(loader) }
	// Only consume the documented local-file loader. Calling GetFileSize on
	// DirectWrite's remote-font stream may require downloading the whole file;
	// system fallback discovery must not turn startup into network I/O.
	query_interface := transmute(Win32_DWrite_Query_Interface)(win32_dwrite_method(loader, 0))
	local_loader_iid := WIN32_DWRITE_LOCAL_FONT_FILE_LOADER_IID
	local_loader: rawptr
	if !win32_dwrite_succeeded(query_interface(loader, &local_loader_iid, &local_loader)) || local_loader == nil {
		win32_dwrite_release(local_loader)
		return
	}
	defer { win32_dwrite_release(local_loader) }
	if path, found := win32_dwrite_local_path(local_loader, reference_key, reference_key_size, context.allocator); found {
		defer delete(path, context.allocator)
		stable, is_stable := stable_font_path(path, context.allocator)
		if is_stable {
			mapped, mapped_ok := map_font_file(stable, allocator)
			delete(stable, context.allocator)
			if mapped_ok {
				bytes = mapped
				ok = true
				return
			}
		}
	}
	create_stream := transmute(Win32_DWrite_Loader_Create_Stream)(win32_dwrite_method(local_loader, 3))
	stream: rawptr
	if !win32_dwrite_succeeded(create_stream(local_loader, reference_key, reference_key_size, &stream)) || stream == nil {
		win32_dwrite_release(stream)
		return
	}
	defer { win32_dwrite_release(stream) }
	get_size := transmute(Win32_DWrite_Stream_Get_Size)(win32_dwrite_method(stream, 5))
	file_size: u64
	if !win32_dwrite_succeeded(get_size(stream, &file_size)) || file_size == 0 { return }
	if file_size > u64(alicorn.FONT_FACE_FILE_BYTE_LIMIT) {
		rejection = .File_Too_Large
		return
	}
	read_fragment := transmute(Win32_DWrite_Stream_Read_Fragment)(win32_dwrite_method(stream, 3))
	fragment: ^u8
	fragment_context: rawptr
	release_fragment := transmute(Win32_DWrite_Stream_Release_Fragment)(win32_dwrite_method(stream, 4))
	if !win32_dwrite_succeeded(read_fragment(stream, &fragment, 0, file_size, &fragment_context)) || fragment == nil {
		if fragment_context != nil { release_fragment(stream, fragment_context) }
		return
	}
	defer {
		release_fragment(stream, fragment_context)
	}
	bytes.data = make([]u8, int(file_size), allocator)
	if bytes.data == nil { return }
	copy(bytes.data, (cast([^]u8)fragment)[:int(file_size)])
	ok = true
	return
}

// win32_dwrite_local_path returns where the local loader reads a file from.
win32_dwrite_local_path :: proc(
	local_loader: rawptr,
	key: rawptr,
	key_size: u32,
	allocator := context.allocator,
) -> (path: string, ok: bool) {
	// IDWriteLocalFontFileLoader adds GetFilePathLengthFromKey and
	// GetFilePathFromKey after the loader's CreateStreamFromKey.
	path_length := transmute(Win32_DWrite_Loader_Get_Path_Length)(win32_dwrite_method(local_loader, 4))
	length: u32
	if !win32_dwrite_succeeded(path_length(local_loader, key, key_size, &length)) || length == 0 { return }
	wide := make([]u16, int(length)+1, allocator)
	defer delete(wide, allocator)
	get_path := transmute(Win32_DWrite_Loader_Get_Path)(win32_dwrite_method(local_loader, 5))
	if !win32_dwrite_succeeded(get_path(local_loader, key, key_size, raw_data(wide), length+1)) { return }
	result, err := win.utf16_to_utf8(wide[:length], allocator)
	return result, err == nil
}

win32_dwrite_system_fallback :: proc() -> rawptr {
	factory: rawptr
	factory_iid := WIN32_DWRITE_FACTORY2_IID
	if !win32_dwrite_succeeded(DWriteCreateFactory(0, &factory_iid, &factory)) || factory == nil { return nil }
	defer { win32_dwrite_release(factory) }
	get_fallback := transmute(Win32_DWrite_Get_System_Font_Fallback)(win32_dwrite_method(factory, 26))
	fallback: rawptr
	if !win32_dwrite_succeeded(get_fallback(factory, &fallback)) { return nil }
	return fallback
}

// The whole locale-aware set at once, for hosts that load eagerly. Each mapping
// is for a complete UTF-16 sample; Runa still performs cluster-atomic cmap
// selection over the resulting immutable face stack.
load_directwrite_fallback_faces :: proc(rt: ^alicorn.Runtime) -> int {
	fallback := win32_dwrite_system_fallback()
	if fallback == nil { return 0 }
	defer { win32_dwrite_release(fallback) }
	loaded_faces := 0
	for sample in win32_dwrite_localized_samples() {
		mapped_font, map_rejection := win32_dwrite_map_font(fallback, sample.text, sample.locale)
		if mapped_font == nil {
			alicorn.font_report_rejection(rt, map_rejection, sample.locale)
			continue
		}
		allocator := rt.text_engine.allocator
		bytes, face_index, read_rejection, ok := win32_dwrite_font_file(mapped_font, allocator)
		win32_dwrite_release(mapped_font)
		if !ok {
			alicorn.font_report_rejection(rt, read_rejection, sample.locale)
			continue
		}
		file, rejection, rejected := register_font_bytes(&rt.text_engine, &bytes, allocator)
		if rejected { alicorn.font_report_rejection(rt, rejection, sample.locale) }
		if file == 0 { continue }
		face := alicorn.font_face_load(rt, file, face_index)
		if face == 0 { continue }
		added_ui := alicorn.font_face_add_fallback(rt, .UI, face)
		added_monospace := alicorn.font_face_add_fallback(rt, .Monospace, face)
		if added_ui || added_monospace { loaded_faces += 1 }
	}
	return loaded_faces
}

// The per-need candidates: the general UI and monospace faces, then the same
// locale-aware samples as the eager set, then the Japanese UI face.
windows_fallback_candidates :: proc(list: ^[dynamic]Fallback_Candidate) {
	append(list,
		Fallback_Candidate{rank=0, roles={.UI}, general=true, path="C:/Windows/Fonts/segoeui.ttf"},
		Fallback_Candidate{rank=0, roles={.Monospace}, general=true, path=monospace_fallback_font_path()},
	)
	rank := u8(1)
	for sample, index in win32_dwrite_localized_samples() {
		append(list, Fallback_Candidate{
			rank=rank, roles={.UI, .Monospace}, sample=sample.text, locale=sample.locale,
			// The first sample carries the user's preferred Han locale.
			preferred_han=index == 0,
			color=sample.text == "🎉" || sample.text == "❤️" || sample.text == "👍🏽" ||
				sample.text == "👩‍💻" || sample.text == "🇯🇵",
		})
		rank += 1
	}
	append(list, Fallback_Candidate{rank=rank, roles={.UI}, path="C:/Windows/Fonts/NotoSansJP-VF.ttf"})
}

// IDWriteFont::HasCharacter answers coverage without reading the font file.
Win32_DWrite_Font_Has_Character :: proc "system" (self: rawptr, codepoint: u32, exists: ^win.BOOL) -> win.HRESULT

// windows_fallback_map asks DirectWrite, once per candidate, which font its
// sample maps to.
windows_fallback_map :: proc(candidate: ^Fallback_Candidate) -> bool {
	if candidate.native != nil { return true }
	fallback := win32_dwrite_system_fallback()
	if fallback != nil {
		defer { win32_dwrite_release(fallback) }
		candidate.native, candidate.rejection = win32_dwrite_map_font(fallback, candidate.sample, candidate.locale)
	}
	if candidate.native == nil { candidate.status = .Unavailable }
	return candidate.native != nil
}

windows_fallback_covers :: proc(candidate: ^Fallback_Candidate, cluster: string) -> bool {
	if !windows_fallback_map(candidate) { return false }
	has_character := transmute(Win32_DWrite_Font_Has_Character)(win32_dwrite_method(candidate.native, 12))
	for r in cluster {
		if runa.font_coverage_ignorable(r) { continue }
		exists: win.BOOL
		if !win32_dwrite_succeeded(has_character(candidate.native, u32(r), &exists)) || !bool(exists) { return false }
	}
	return true
}

windows_fallback_bytes :: proc(candidate: ^Fallback_Candidate, allocator: mem.Allocator) -> (bytes: Font_Bytes, face_index: int, rejection: alicorn.Font_Rejection, ok: bool) {
	if !windows_fallback_map(candidate) { return {}, 0, candidate.rejection, false }
	return win32_dwrite_font_file(candidate.native, allocator)
}

windows_fallback_release :: proc(candidate: ^Fallback_Candidate) {
	win32_dwrite_release(candidate.native)
	candidate.native = nil
}
