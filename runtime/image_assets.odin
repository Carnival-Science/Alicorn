#+vet explicit-allocators
package alicorn

import "core:mem"
import "core:bytes"
import "core:fmt"
import runa "../third_party/Runa"
import odin_image "core:image"
import odin_png "core:image/png"
import odin_qoi "core:image/qoi"

// Importing the format packages registers their bounded built-in decoders.
_ :: odin_png
_ :: odin_qoi

IMAGE_MAX_ENCODED_BYTES :: 128 * 1024 * 1024
IMAGE_MAX_DECODED_BYTES :: 64 * 1024 * 1024
IMAGE_MAX_DIMENSION :: 16384

// Odin's image decoder has exposed pixel storage as bytes.Buffer, a dynamic
// byte array, and a pointer to one across supported compiler releases. Keep
// that standard-library representation detail behind this compile-time shim.
image_decoded_pixels_bytes :: proc(pixels: $T) -> []u8 {
	when T == bytes.Buffer {
		buffer := pixels
		return bytes.buffer_to_bytes(&buffer)
	} else when T == [dynamic]u8 {
		return pixels[:]
	} else when T == ^[dynamic]u8 {
		return pixels^[:]
	} else {
		#panic("unsupported core:image pixel buffer representation")
	}
}

image_read_be_u32 :: proc(data: []u8, offset: int) -> (value: u32, ok: bool) {
	if offset < 0 || offset+4 > len(data) { return 0, false }
	value = u32(data[offset])<<24 | u32(data[offset+1])<<16 | u32(data[offset+2])<<8 | u32(data[offset+3])
	return value, true
}

image_header_dimensions :: proc(data: []u8) -> (width, height: u32, format_ok: bool, header_ok: bool) {
	if len(data) < 4 { return }
	#partial switch odin_image.which_bytes(data) {
	case .PNG:
		if len(data) < 24 { return 0, 0, true, false }
		width, _ = image_read_be_u32(data, 16)
		height, _ = image_read_be_u32(data, 20)
		return width, height, true, true
	case .QOI:
		if len(data) < 14 { return 0, 0, true, false }
		width, _ = image_read_be_u32(data, 4)
		height, _ = image_read_be_u32(data, 8)
		return width, height, true, true
	case:
		return 0, 0, false, false
	}
}

// image_decode_bytes is independent of Runtime state and may run on a worker.
// The scratch allocator must be worker-local; the pixel allocator must support
// cross-thread ownership transfer and remain alive after the worker exits.
image_decode_bytes :: proc(data: []u8, allocator := context.allocator, scratch_allocator := context.temp_allocator) -> (pixels: Image_Decoded, err: Image_Load_Error) {
	if len(data) == 0 { return {}, .Empty_Input }
	if len(data) > IMAGE_MAX_ENCODED_BYTES { return {}, .Input_Too_Large }
	width, height, recognized, header_ok := image_header_dimensions(data)
	if !recognized { return {}, .Unsupported_Format }
	if !header_ok || width == 0 || height == 0 { return {}, .Invalid_Header }
	if width > IMAGE_MAX_DIMENSION || height > IMAGE_MAX_DIMENSION || u64(width)*u64(height)*4 > IMAGE_MAX_DECODED_BYTES {
		return {}, .Dimensions_Too_Large
	}
	decoded, decode_error := odin_image.load_from_bytes(data, options={.alpha_add_if_missing}, allocator=scratch_allocator)
	if decode_error != nil || decoded == nil {
		if decoded != nil { odin_image.destroy(decoded, scratch_allocator) }
		return {}, .Decode_Failed
	}
	defer odin_image.destroy(decoded, scratch_allocator)
	if decoded.width != int(width) || decoded.height != int(height) || decoded.depth != 8 && decoded.depth != 16 || decoded.channels < 1 || decoded.channels > 4 {
		return {}, .Unsupported_Pixel_Format
	}
	pixel_count := decoded.width*decoded.height
	channel_bytes := decoded.depth/8
	expected_bytes := pixel_count*decoded.channels*channel_bytes
	decoded_pixels := image_decoded_pixels_bytes(decoded.pixels)
	if len(decoded_pixels) != expected_bytes { return {}, .Decode_Failed }
	rgba := make([]u8, pixel_count*4, allocator)
	if rgba == nil && pixel_count > 0 { return {}, .Resource_Limit }
	if decoded.depth == 8 {
		for i := 0; i < pixel_count; i += 1 {
			pixel := decoded_pixels[i*decoded.channels:]
		switch decoded.channels {
		case 1: rgba[i*4+0], rgba[i*4+1], rgba[i*4+2], rgba[i*4+3] = pixel[0], pixel[0], pixel[0], 255
		case 2: rgba[i*4+0], rgba[i*4+1], rgba[i*4+2], rgba[i*4+3] = pixel[0], pixel[0], pixel[0], pixel[1]
		case 3: rgba[i*4+0], rgba[i*4+1], rgba[i*4+2], rgba[i*4+3] = pixel[0], pixel[1], pixel[2], 255
		case 4: copy(rgba[i*4:i*4+4], pixel[:4])
		}
		}
	} else {
		pixels16 := mem.slice_data_cast([]u16, decoded_pixels)
		for i := 0; i < pixel_count; i += 1 {
			pixel := pixels16[i*decoded.channels:]
		switch decoded.channels {
		case 1: rgba[i*4+0], rgba[i*4+1], rgba[i*4+2], rgba[i*4+3] = u8(pixel[0]>>8), u8(pixel[0]>>8), u8(pixel[0]>>8), 255
		case 2: rgba[i*4+0], rgba[i*4+1], rgba[i*4+2], rgba[i*4+3] = u8(pixel[0]>>8), u8(pixel[0]>>8), u8(pixel[0]>>8), u8(pixel[1]>>8)
		case 3: rgba[i*4+0], rgba[i*4+1], rgba[i*4+2], rgba[i*4+3] = u8(pixel[0]>>8), u8(pixel[1]>>8), u8(pixel[2]>>8), 255
		case 4: for channel := 0; channel < 4; channel += 1 { rgba[i*4+channel] = u8(pixel[channel]>>8) }
		}
		}
	}
    return Image_Decoded{decoded.width, decoded.height, rgba, allocator}, .None
}

image_decoded_destroy :: proc(pixels: ^Image_Decoded) {
    if pixels == nil { return }
    if pixels.rgba8 != nil { delete(pixels.rgba8, pixels.allocator) }
    pixels^ = {}
}

// image_adopt_decoded transfers the finished pixels without copying or
// decoding. Call only on the Runtime's owner thread. Failure retains ownership
// in pixels; success empties pixels and transfers it to the Runtime.
image_adopt_decoded :: proc(rt: ^Runtime, pixels: ^Image_Decoded) -> (Image_Handle, Image_Load_Error) {
    if rt == nil || pixels == nil { return {}, .Resource_Limit }
    if pixels.width <= 0 || pixels.height <= 0 { return {}, .Invalid_Header }
    if pixels.width > IMAGE_MAX_DIMENSION || pixels.height > IMAGE_MAX_DIMENSION || u64(pixels.width)*u64(pixels.height)*4 > IMAGE_MAX_DECODED_BYTES { return {}, .Dimensions_Too_Large }
    if len(pixels.rgba8) != pixels.width*pixels.height*4 || pixels.allocator.procedure == nil { return {}, .Unsupported_Pixel_Format }
    if rt.image_resource_sequence == max(u64) { return {}, .Resource_Limit }
    rt.image_resource_sequence += 1
    rt.images[rt.image_resource_sequence] = Image_Resource{pixels.width, pixels.height, pixels.rgba8, pixels.allocator}
    pixels^ = {}
    invalidate_window(rt, "application decoded image adopted")
    return Image_Handle(rt.image_resource_sequence), .None
}

// image_load_bytes is the synchronous convenience path for small built-in
// assets. Applications with large files should decode on a worker and adopt.
image_load_bytes :: proc(rt: ^Runtime, data: []u8) -> (Image_Handle, Image_Load_Error) {
    if rt == nil { return {}, .Resource_Limit }
    pixels, err := image_decode_bytes(data, rt.persistent_allocator, rt.scratch_allocator)
    if err != .None { return {}, err }
    defer image_decoded_destroy(&pixels)
    return image_adopt_decoded(rt, &pixels)
}

// image_release retires a Runtime-owned image handle. A stale retained widget
// then resolves as empty and is rebuilt on the next application description.
image_release :: proc(rt: ^Runtime, handle: Image_Handle) -> bool {
	if rt == nil || u64(handle) == 0 { return false }
	resource, ok := rt.images[u64(handle)]
	if !ok { return false }
	delete(resource.rgba8, resource.allocator)
	delete_key(&rt.images, u64(handle))
	rt.presentation_need.image_releases += 1
	invalidate_window(rt, "application image resource released")
	return true
}

image_resolve :: proc(rt: ^Runtime, handle: Image_Handle) -> (view: Image_Pixels_View, ok: bool) {
	if rt == nil || u64(handle) == 0 { return }
	resource, found := rt.images[u64(handle)]
	if !found { return }
	return Image_Pixels_View{resource.width, resource.height, resource.rgba8}, true
}

// font_load_bytes copies and installs bytes as the selected primary face.
// It may be called before host startup or from a UI-thread callback afterward.
font_load_bytes :: proc(rt: ^Runtime, role: Font_Role, data: []u8) -> bool {
	if rt == nil || !text_engine_load_font_role(&rt.text_engine, role, data) { return false }
	rt.text_engine.application_primary_font[role] = true
	invalidate_window(rt, "application font role changed")
	return true
}

font_load_italic_bytes :: proc(rt: ^Runtime, role: Font_Role, data: []u8) -> bool {
	if rt == nil || !text_engine_load_italic_font_role(&rt.text_engine, role, data) { return false }
	rt.text_engine.application_italic_font[role] = true
	invalidate_window(rt, "application italic font role changed")
	return true
}

font_load_fallback_bytes :: proc(rt: ^Runtime, role: Font_Role, data: []u8) -> bool {
	if rt == nil || !text_engine_load_fallback_font_role(&rt.text_engine, role, data) { return false }
	rt.text_engine.application_fallback_font[role] = true
	invalidate_window(rt, "application fallback font role changed")
	return true
}

// font_file_load_bytes copies a validated SFNT/TTC source into the Runtime's
// bounded font registry. Identical bytes share one backing allocation. The
// file remains owned by the Runtime until destruction, including while any
// collection faces reference it.
font_file_load_bytes :: proc(rt: ^Runtime, data: []u8) -> Font_File_ID {
	if rt == nil { return 0 }
	id, rejection, rejected := text_engine_font_file_register(&rt.text_engine, data)
	if rejected { font_report_rejection(rt, rejection, trace_format(rt, "%d byte file", len(data))) }
	return id
}

// font_report_rejection counts a font that did not reach the registry and
// records a .Font_Diagnostic trace event. Hosts call it for platform fonts they
// could not read.
font_report_rejection :: proc(rt: ^Runtime, rejection: Font_Rejection, detail: string) {
	if rt == nil { return }
	text_engine_reject_font(&rt.text_engine, rejection, detail)
	font_rejections_trace(rt)
}

// font_rejections_trace records rejections the engine counted, including those
// found while shaping, which has no Runtime to trace into.
@(private)
font_rejections_trace :: proc(rt: ^Runtime) {
	engine := &rt.text_engine
	if len(engine.font_rejection_notes) == 0 { return }
	for note in engine.font_rejection_notes {
		record_trace(rt, .Font_Diagnostic, 0, trace_format(rt,
			"font rejected (%v): %s; registry holds %d copied and %d mapped bytes in %d files and %d faces",
			note.rejection, note.detail, engine.font_file_bytes, engine.font_mapped_bytes,
			len(engine.font_file_order), len(engine.font_face_order)))
		if len(note.detail) > 0 { delete(note.detail, engine.allocator) }
	}
	clear(&engine.font_rejection_notes)
}

// font_registry_stats reports registry use and rejections.
font_registry_stats :: proc(rt: ^Runtime) -> Font_Registry_Stats {
	if rt == nil { return {} }
	engine := &rt.text_engine
	return Font_Registry_Stats{
		file_bytes=engine.font_file_bytes, mapped_bytes=engine.font_mapped_bytes,
		files=len(engine.font_file_order), mapped_files=engine.font_mapped_files,
		faces=len(engine.font_face_order), rejections=engine.font_rejections,
	}
}

// font_face_load parses one face from a registered font file and returns its
// stable Runtime-local identity. Face index is zero for a standalone SFNT and
// selects a specific face for TTC/OTC collections. Registration alone does
// not change current typography.
font_face_load :: proc(rt: ^Runtime, file: Font_File_ID, face_index: int) -> Font_Face_ID {
	if rt == nil { return 0 }
	id := text_engine_font_face_load(&rt.text_engine, file, face_index)
	if id == 0 {
		// A new face can fail only at the face limit or in the parser. An unknown
		// file or index is a caller mistake, not a font rejection.
		stored, found := rt.text_engine.font_files[file]
		if found && stored != nil && face_index >= 0 && face_index < runa.font_num_faces(stored.data) {
			full := len(rt.text_engine.font_face_order) >= FONT_FACE_COUNT_LIMIT
			font_report_rejection(rt, .Registry_Full if full else .Unsupported_Format,
				trace_format(rt, "face %d of a %d byte file", face_index, len(stored.data)))
		}
	}
	return id
}

// font_family_register creates an immutable Runtime-local family from
// registered faces. The caller may discard `family.fallbacks` after return;
// Alicorn copies the ordered face IDs. Themes bind roles to the returned ID.
font_family_register :: proc(rt: ^Runtime, family: Font_Family) -> Font_Family_ID {
	if rt == nil { return 0 }
	return text_engine_font_family_register(&rt.text_engine, family)
}

// font_face_add_fallback adds an already registered face to one role's
// ordered fallback stack. Appending a face only re-resolves retained text runs
// that previously contained an unresolved cluster. Prepending a face also
// re-resolves runs for that role because it can replace an already-resolved
// lower-priority fallback. Duplicate registrations return false; use
// font_face_has_fallback to make an opt-in loader idempotent.
font_face_add_fallback :: proc(rt: ^Runtime, role: Font_Role, face: Font_Face_ID, prepend := false) -> bool {
	if rt == nil || !text_engine_font_face_add_fallback(&rt.text_engine, role, face, prepend) { return false }
	invalidate_window(rt, "application font fallback face added")
	return true
}

// font_face_has_fallback reports whether a registered face is already present
// in the role's ordered fallback stack. It is read-only and does not resolve
// text or change cache generations.
font_face_has_fallback :: proc(rt: ^Runtime, role: Font_Role, face: Font_Face_ID) -> bool {
	if rt == nil || face == 0 { return false }
	for registered in rt.text_engine.fallback_faces_by_role[text_font_role_index(role)].ids {
		if registered == face { return true }
	}
	return false
}
