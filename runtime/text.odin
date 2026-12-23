#+vet explicit-allocators
package alicorn

import "core:mem"
import "core:strings"
import "core:time"
import "core:unicode"
import "core:unicode/utf8"
import runa "../third_party/Runa"

FONT_WEIGHT_AXIS_TAG :: runa.Axis_Tag(0x77676874)
// FONT_FACE_FILE_BYTE_LIMIT bounds one font file.
FONT_FACE_FILE_BYTE_LIMIT :: 64 * 1024 * 1024
// FONT_REGISTRY_BYTE_LIMIT bounds the copies the registry owns. Only registered
// fonts use memory. The eager Windows fallback stack needs about 80 MiB, so this
// is larger than the per-file limit.
FONT_REGISTRY_BYTE_LIMIT :: 128 * 1024 * 1024
// FONT_REGISTRY_MAPPED_BYTE_LIMIT bounds the files the registry holds as
// read-only mappings. Their pages are file-backed, so they do not count against
// the copied limit. Both kinds count against FONT_FILE_COUNT_LIMIT.
FONT_REGISTRY_MAPPED_BYTE_LIMIT :: 512 * 1024 * 1024
FONT_FILE_COUNT_LIMIT :: 64
FONT_FACE_COUNT_LIMIT :: 32

// Font_Rejection says why a font did not reach the registry.
Font_Rejection :: enum u8 {
	// The platform had no readable local file for the request.
	Unavailable,
	// The bytes or face are not something the text engine can load.
	Unsupported_Format,
	// The file is larger than FONT_FACE_FILE_BYTE_LIMIT.
	File_Too_Large,
	// Registering it would pass a registry-wide byte, file or face limit.
	Registry_Full,
}

// Rejections waiting to be traced are bounded; the counts are always exact.
FONT_REJECTION_NOTE_LIMIT :: 16

Font_Rejection_Note :: struct {
	rejection: Font_Rejection,
	detail:    string,
}

// Font_Registry_Stats reports registry use and every rejection since the
// Runtime was created.
Font_Registry_Stats :: struct {
	// Bytes of the copies the registry owns.
	file_bytes:   int,
	// Bytes of the files it holds as mappings.
	mapped_bytes: int,
	// Registered files of both kinds, and how many of them are mappings.
	files:        int,
	mapped_files: int,
	faces:        int,
	rejections:   [Font_Rejection]u32,
}

// Font_Bytes_Release frees the bytes of a file the registry did not copy.
Font_Bytes_Release :: proc(data: []u8)

// Font_File_ID identifies one Runtime-owned copy of a font file. Multiple
// collection faces can reference the same backing bytes.
Font_File_ID :: distinct u32

// Font_Face_ID is stable for the lifetime of its Runtime. Glyph resources use
// this identity instead of assuming that a glyph ID is unique across faces.
Font_Face_ID :: distinct u32

// text_style_requested_size resolves the per-control logical font size while
// preserving the inherited user/host text scale. Non-positive, NaN, or
// unreasonable overrides fall back to the framework default.
text_style_requested_size :: proc(style: Text_Style, environment: Style_Environment) -> f32 {
	size := style.font_size
	if !(size > 0) || !(size < 1_000_000) { size = DEFAULT_TEXT_SIZE }
	scale := environment.text_scale
	if !(scale > 0) || !(scale < 100) { scale = 1 }
	return size * scale
}

Font_Weight_Axis :: struct {
	available: bool,
	tag:       runa.Axis_Tag,
	min_value: f32,
	max_value: f32,
}

// Text_Engine is intentionally a narrow seam. The runtime owns GUI concerns
// while a provider owns shaping, bidi, segmentation, line breaking and glyph
// rasterization. Runa is the foundation provider; its atlas remains behind
// this GUI-facing abstraction.
Text_Engine :: struct {
	allocator:             mem.Allocator,
	name:                  string,
	available:             bool,
	shaped_runs:           u64,
	cache_hits:            u64,
	shape_calls:           u64,
	glyph_cache_hits: u64,
	glyph_cache_misses: u64,
	glyph_rasterizations: u64,
	font_data:            []u8,
	font:                 runa.Font,
	font_weight_axis:     Font_Weight_Axis,
	italic_font_data:     []u8,
	italic_font:          runa.Font,
	italic_font_weight_axis: Font_Weight_Axis,
	fallback_font_data:   []u8,
	fallback_font:        runa.Font,
	fallback_font_weight_axis: Font_Weight_Axis,
	monospace_font_data: []u8,
	monospace_font:       runa.Font,
	monospace_font_weight_axis: Font_Weight_Axis,
	monospace_italic_font_data: []u8,
	monospace_italic_font: runa.Font,
	monospace_italic_font_weight_axis: Font_Weight_Axis,
	monospace_fallback_font_data: []u8,
	monospace_fallback_font:      runa.Font,
	monospace_fallback_font_weight_axis: Font_Weight_Axis,
	cache:                runa.Cache,
	font_loaded:          bool,
	fallback_font_loaded: bool,
	monospace_font_loaded: bool,
	monospace_fallback_font_loaded: bool,
	application_primary_font: [Font_Role]bool,
	application_italic_font: [Font_Role]bool,
	application_fallback_font: [Font_Role]bool,
	primary_face_ids: [Font_Role]Font_Face_ID,
	italic_face_ids: [Font_Role]Font_Face_ID,
	fallback_face_ids: [Font_Role]Font_Face_ID,
	italic_font_loaded:    bool,
	monospace_italic_font_loaded: bool,
	cache_initialized:    bool,
	font_generation:      u64,
	font_fallback_generation: [3]u64,
	font_preferred_fallback_generation: [3]u64,
	font_files:           map[Font_File_ID]^Text_Font_File,
	font_file_order:      [dynamic]Font_File_ID,
	font_faces:           map[Font_Face_ID]^Text_Font_Face,
	font_face_order:      [dynamic]Font_Face_ID,
	font_face_ids_by_pointer: map[rawptr]Font_Face_ID,
	fallback_faces_by_role: [3]Text_Font_Fallback_List,
	font_families:         [dynamic]Text_Font_Family,
	// Platform fallbacks are resolved per need. A host arms a resolver before
	// the first frame; shaping asks it, synchronously, once for each grapheme
	// cluster that no loaded face covers, or that wants color no loaded face
	// draws.
	system_fallback_resolver: Text_System_Fallback_Resolver,
	system_fallback_release:  Text_System_Fallback_Release,
	system_fallback_context:  rawptr,
	system_fallback_asked:    map[u64]bool,
	system_fallback_armed:    bool,
	system_fallback_requests: int,
	system_fallback_faces:    int,
	// Time spent resolving, in total and for the longest single shaping pass.
	system_fallback_ns:       u64,
	system_fallback_max_ns:   u64,
	system_fallback_fired_at: time.Tick,
	// Platform faces occupy one region of each role's fallback list, ordered by
	// the rank the host gave them. Faces registered before the resolver was
	// armed stay ahead of the region; later application faces follow it.
	platform_fallback_start: [3]int,
	platform_fallback_ranks: [3][dynamic]u8,
	font_file_bytes:      int,
	font_mapped_bytes:    int,
	font_mapped_files:    int,
	font_rejections:      [Font_Rejection]u32,
	font_rejection_notes: [dynamic]Font_Rejection_Note,
	next_font_file_id:    u32,
	next_font_face_id:    u32,
	atlas:                 runa.Atlas,
	atlas_initialized:    bool,
	glyphs:                map[Glyph_Resource_Key]runa.Atlas_Slot,
}

Text_Font_File :: struct {
	id: Font_File_ID,
	data: []u8,
	// Set for a file the registry did not copy, along with the source it names.
	release: Font_Bytes_Release,
	source:  string,
}

Text_Font_Face :: struct {
	id: Font_Face_ID,
	file: Font_File_ID,
	face_index: int,
	font: runa.Font,
	weight_axis: Font_Weight_Axis,
}

Text_Font_Fallback_List :: struct {
	ids: [dynamic]Font_Face_ID,
}

Text_Font_Family :: struct {
	id: Font_Family_ID,
	regular: Font_Face_ID,
	italic: Font_Face_ID,
	oblique: Font_Face_ID,
	fallbacks: [dynamic]Font_Face_ID,
}

// Text_System_Fallback_Request describes one grapheme cluster that shaping
// could not satisfy. `cluster` is borrowed for the duration of the call.
Text_System_Fallback_Request :: struct {
	// .UI or .Monospace; Display text resolves through the .UI stack.
	role:       Font_Role,
	cluster:    string,
	// The cluster asks for emoji presentation.
	wants_color: bool,
	// A loaded face already covers the cluster, so only a color face improves it.
	covered:    bool,
}

// Text_System_Fallback_Resolver is the host-owned platform font resolver. It
// runs synchronously on the shaping thread, must not shape text or re-enter the
// text engine beyond registering faces with `engine`, and returns the number of
// faces it added. A cluster is asked about once. `engine` is the one doing the
// shaping and `ctx` is the pointer the host supplied when arming the resolver.
Text_System_Fallback_Resolver :: #type proc(
	ctx: rawptr,
	engine: ^Text_Engine,
	request: Text_System_Fallback_Request,
) -> int

// Text_System_Fallback_Release frees the resolver context with the engine.
Text_System_Fallback_Release :: #type proc(ctx: rawptr)

// The record of clusters already asked about is bounded; it is cleared when
// full, which costs the resolver a repeated lookup and nothing else.
TEXT_SYSTEM_FALLBACK_MEMO_LIMIT :: 8192

Text_Font_Source :: enum u8 {
	Primary,
	Fallback,
}

// Glyph_Resource_Key is the CPU-side identity of one rasterized glyph. It is
// deliberately independent of an SDL_GPU texture pointer: GPU residency can
// be recreated after device loss or page retirement without changing the
// logical glyph resource identity.
Glyph_Resource_Key :: struct {
	font_generation: u64,
	font_face:      Font_Face_ID,
	font:           Font_Role,
	font_source:    Text_Font_Source,
	font_weight_bits: u32,
	italic:         bool,
	glyph_id:        runa.Glyph_ID,
	size_bits:       u32,
	subpixel_bucket: u8,
	hint:            bool,
	is_color:        bool,
}

Text_Glyph :: struct {
	glyph_id:       runa.Glyph_ID,
	font_face:      Font_Face_ID,
	font_source:    Text_Font_Source,
	cluster_start:  int,
	cluster_end:    int,
	x, y:           f32,
	x_advance:      f32,
	y_advance:      f32,
	x_offset:       f32,
	y_offset:       f32,
	line_index:     int,
	level:          u8,
	// Control whitespace keeps layout/editor geometry but is skipped by raster.
	control_advance: bool,
	font_weight: f32,
	italic: bool,
}

Text_Source_Kind :: enum {
	Text,
	Tab,
	Control,
	Line_Break,
}

Text_Source_Span :: struct {
	output_start, output_end: int,
	source_start, source_end: int,
	kind: Text_Source_Kind,
}

TEXT_TAB_WIDTH_SPACES :: 4

Text_Line :: struct {
	glyph_start: int,
	glyph_end:   int,
	byte_start:  int,
	byte_end:    int,
	x, y:        f32,
	width:       f32,
	height:      f32,
	baseline:    f32,
}

Text_Affinity :: enum {
	Leading,
	Trailing,
}

// Text_Position uses the application's byte-addressed string model while
// affinity disambiguates a boundary shared by adjacent visual runs or lines.
// Callers should only construct positions at grapheme boundaries; the public
// helpers normalize arbitrary byte offsets before using them.
Text_Position :: struct {
	byte:     int,
	affinity: Text_Affinity,
}

// Text_Command is the platform-neutral editing vocabulary. Hosts translate
// their key and modifier events into these semantic operations; the runtime
// owns the word and grapheme rules behind them.
Text_Command :: enum {
	Move_Left,
	Move_Right,
	Move_Word_Left,
	Move_Word_Right,
	Delete_Backward,
	Delete_Forward,
	Delete_Word_Backward,
	Delete_Word_Forward,
	// Delete to the start or end of the logical line. At a line edge they take
	// the adjacent line break, so repeating them keeps making progress.
	Delete_Line_Backward,
	Delete_Line_Forward,
}

Text_Caret_Geometry :: struct {
	position:   Text_Position,
	line_index: int,
	rect:       Rect,
	valid:      bool,
}

Text_Selection_Rect :: struct {
	line_index: int,
	rect:       Rect,
}

Text_Caret_Point :: struct {
	position:   Text_Position,
	line_index: int,
	x:          f32,
}

// Text_Run is an Alicorn-owned logical typography product. It copies all
// placement data out of Runa's paragraph lines; in particular it never retains
// Runa's non-owning Paragraph_Glyph.font pointer or a physical atlas slot.
// Physical glyph residency is resolved later by the platform renderer for its
// actual DPI and raster policy.
Text_Run :: struct {
	value:          string,
	source_value:   string,
	source_value_override: bool,
	glyphs:         [dynamic]Text_Glyph,
	lines:          [dynamic]Text_Line,
	width:          f32,
	height:         f32,
	size:           f32,
	max_width:      f32,
	font_generation: u64,
	font:           Font_Role,
	font_source:    Text_Font_Source,
	// Normalized requested weight, independent of face-axis clamping. This is
	// retained input identity; each shaped Text_Glyph stores its resolved weight.
	font_weight:    f32,
	style_hash:     u64,
	overflow:       Text_Overflow,
	ligatures_disabled: bool,
	allocator:      mem.Allocator,
}

new_text_engine :: proc(name := "unconfigured", available := false, allocator := context.allocator) -> Text_Engine {
	return Text_Engine{
		allocator=allocator,
		name=owned_with_allocator(name, allocator), available=available,
		cache=runa.cache_make(allocator), cache_initialized=true,
		atlas=runa.atlas_make(1024, 1024, allocator), atlas_initialized=true,
		glyphs=make(map[Glyph_Resource_Key]runa.Atlas_Slot, allocator=allocator),
		font_files=make(map[Font_File_ID]^Text_Font_File, allocator=allocator),
		font_file_order=make([dynamic]Font_File_ID, 0, 4, allocator),
		font_faces=make(map[Font_Face_ID]^Text_Font_Face, allocator=allocator),
		font_face_order=make([dynamic]Font_Face_ID, 0, 8, allocator),
		font_face_ids_by_pointer=make(map[rawptr]Font_Face_ID, allocator=allocator),
	fallback_faces_by_role={
		Text_Font_Fallback_List{ids=make([dynamic]Font_Face_ID, 0, 4, allocator)},
		Text_Font_Fallback_List{ids=make([dynamic]Font_Face_ID, 0, 4, allocator)},
		Text_Font_Fallback_List{ids=make([dynamic]Font_Face_ID, 0, 4, allocator)},
	},
	font_families=make([dynamic]Text_Font_Family, 0, 4, allocator),
		system_fallback_asked=make(map[u64]bool, allocator=allocator),
		font_rejection_notes=make([dynamic]Font_Rejection_Note, 0, 0, allocator),
		platform_fallback_ranks={
			make([dynamic]u8, 0, 4, allocator),
			make([dynamic]u8, 0, 4, allocator),
			make([dynamic]u8, 0, 4, allocator),
		},
		next_font_file_id=1,
		next_font_face_id=1,
	}
}

text_engine_allocate_font_file_id :: proc(engine: ^Text_Engine) -> Font_File_ID {
	if engine == nil || engine.next_font_file_id == 0 { return 0 }
	id := Font_File_ID(engine.next_font_file_id)
	engine.next_font_file_id += 1
	return id
}

text_engine_allocate_font_face_id :: proc(engine: ^Text_Engine) -> Font_Face_ID {
	if engine == nil || engine.next_font_face_id == 0 { return 0 }
	id := Font_Face_ID(engine.next_font_face_id)
	engine.next_font_face_id += 1
	return id
}

// text_engine_font_file_load_bytes retains one bounded, deduplicated copy of
// an SFNT/TTC file. The input remains application-owned and can be discarded
// after this call. The backing bytes live until Runtime destruction so every
// parsed collection face keeps a valid source buffer.
text_engine_font_file_load_bytes :: proc(engine: ^Text_Engine, data: []u8) -> Font_File_ID {
	id, _, _ := text_engine_font_file_register(engine, data)
	return id
}

// text_engine_font_file_register is the registration behind
// text_engine_font_file_load_bytes. rejected is set when the registry refused
// the bytes, and rejection then says why.
text_engine_font_file_register :: proc(engine: ^Text_Engine, data: []u8) -> (id: Font_File_ID, rejection: Font_Rejection, rejected: bool) {
	if engine == nil || len(data) == 0 { return }
	if len(data) > FONT_FACE_FILE_BYTE_LIMIT { return 0, .File_Too_Large, true }
	// Compare lengths, then memory. Hashing a multi-megabyte face byte by byte
	// cost several times more than reading it.
	for existing in engine.font_file_order {
		file, found := engine.font_files[existing]
		// A mapped file is not a match: bytes an application supplied stay in a
		// copy the registry owns.
		if found && file != nil && file.release == nil && len(file.data) == len(data) && mem.compare(file.data, data) == 0 {
			return existing, {}, false
		}
	}
	if len(data) > FONT_REGISTRY_BYTE_LIMIT-engine.font_file_bytes || len(engine.font_file_order) >= FONT_FILE_COUNT_LIMIT { return 0, .Registry_Full, true }
	if !text_font_bytes_parse(data, engine.allocator) { return 0, .Unsupported_Format, true }
	new_id := text_engine_allocate_font_file_id(engine)
	if new_id == 0 { return }
	copy_data := make([]u8, len(data), engine.allocator)
	if copy_data == nil { return }
	copy(copy_data, data)
	file := new(Text_Font_File, allocator=engine.allocator)
	if file == nil {
		delete(copy_data, engine.allocator)
		return
	}
	file^ = Text_Font_File{id=new_id, data=copy_data}
	engine.font_files[new_id] = file
	append(&engine.font_file_order, new_id)
	engine.font_file_bytes += len(copy_data)
	return new_id, {}, false
}

// text_engine_font_file_adopt registers bytes without copying them, for a host
// that maps an installed font file. The engine takes ownership: it calls release
// exactly once, before returning when it does not keep the bytes and otherwise
// when it is destroyed. The bytes must not change until then. source names the
// mapped file, so that a second mapping of it reuses the first.
text_engine_font_file_adopt :: proc(engine: ^Text_Engine, data: []u8, source: string, release: Font_Bytes_Release) -> (id: Font_File_ID, rejection: Font_Rejection, rejected: bool) {
	if release == nil { return }
	kept := false
	defer if !kept { release(data) }
	if engine == nil || len(data) == 0 { return }
	if len(data) > FONT_FACE_FILE_BYTE_LIMIT { return 0, .File_Too_Large, true }
	for existing in engine.font_file_order {
		file, found := engine.font_files[existing]
		if !found || file == nil { continue }
		if file.release != nil {
			if source != "" && file.source == source { return existing, {}, false }
		} else if len(file.data) == len(data) && mem.compare(file.data, data) == 0 {
			return existing, {}, false
		}
	}
	if len(data) > FONT_REGISTRY_MAPPED_BYTE_LIMIT-engine.font_mapped_bytes || len(engine.font_file_order) >= FONT_FILE_COUNT_LIMIT { return 0, .Registry_Full, true }
	if !text_font_bytes_parse(data, engine.allocator) { return 0, .Unsupported_Format, true }
	new_id := text_engine_allocate_font_file_id(engine)
	if new_id == 0 { return }
	file := new(Text_Font_File, allocator=engine.allocator)
	if file == nil { return }
	file^ = Text_Font_File{id=new_id, data=data, release=release, source=owned_with_allocator(source, engine.allocator)}
	engine.font_files[new_id] = file
	append(&engine.font_file_order, new_id)
	engine.font_mapped_bytes += len(data)
	engine.font_mapped_files += 1
	kept = true
	return new_id, {}, false
}

// Runa's face-count helper only reads the TTC header (and reports one face for
// any nonempty SFNT candidate). Parse face zero before retaining bytes so
// malformed or unsupported files cannot occupy the Runtime registry.
@(private)
text_font_bytes_parse :: proc(data: []u8, allocator: mem.Allocator) -> bool {
	if runa.font_num_faces(data) <= 0 { return false }
	probe, probe_err := runa.font_load_face(data, 0, allocator)
	if probe_err != .None { return false }
	runa.font_destroy(&probe)
	return true
}

// text_engine_reject_font counts a font that did not reach the registry. The
// note is traced by the Runtime that owns the engine.
text_engine_reject_font :: proc(engine: ^Text_Engine, rejection: Font_Rejection, detail: string) {
	if engine == nil { return }
	engine.font_rejections[rejection] += 1
	if len(engine.font_rejection_notes) >= FONT_REJECTION_NOTE_LIMIT { return }
	append(&engine.font_rejection_notes, Font_Rejection_Note{
		rejection=rejection, detail=owned_with_allocator(detail, engine.allocator),
	})
}

// text_engine_font_face_load registers a face from an owned file. The parsed
// Runa Font is allocated at a stable address because Runa's shape cache keys
// by Font pointer. Repeating the same file/index pair returns the same face ID.
text_engine_font_face_load :: proc(engine: ^Text_Engine, file_id: Font_File_ID, face_index: int) -> Font_Face_ID {
	if engine == nil { return 0 }
	file, file_found := engine.font_files[file_id]
	if !file_found || file == nil || face_index < 0 || face_index >= runa.font_num_faces(file.data) { return 0 }
	for id in engine.font_face_order {
		face, found := engine.font_faces[id]
		if found && face != nil && face.file == file_id && face.face_index == face_index { return id }
	}
	if len(engine.font_face_order) >= FONT_FACE_COUNT_LIMIT { return 0 }
	font, err := runa.font_load_face(file.data, face_index, engine.allocator)
	if err != .None { return 0 }
	id := text_engine_allocate_font_face_id(engine)
	if id == 0 {
		runa.font_destroy(&font)
		return 0
	}
	face := new(Text_Font_Face, allocator=engine.allocator)
	if face == nil {
		runa.font_destroy(&font)
		return 0
	}
	face^ = Text_Font_Face{
		id=id,
		file=file_id,
		face_index=face_index,
		font=font,
		weight_axis=text_engine_weight_axis_for_font(&font),
	}
	engine.font_faces[id] = face
	engine.font_face_ids_by_pointer[rawptr(&face.font)] = id
	append(&engine.font_face_order, id)
	return id
}

text_engine_font_face :: proc(engine: ^Text_Engine, id: Font_Face_ID) -> (face: ^Text_Font_Face, found: bool) {
	if engine == nil || id == 0 { return }
	face, found = engine.font_faces[id]
	return
}

text_font_role_index :: proc(role: Font_Role) -> int {
	switch role {
	case .UI: return 0
	case .Monospace: return 1
	case .Display: return 2
	}
	return 0
}

text_engine_font_family :: proc(engine: ^Text_Engine, id: Font_Family_ID) -> (family: ^Text_Font_Family, found: bool) {
	if engine == nil || id == 0 { return }
	index := int(u32(id))-1
	if index < 0 || index >= len(engine.font_families) { return }
	family = &engine.font_families[index]
	return family, family.id == id
}

text_engine_font_family_register :: proc(engine: ^Text_Engine, spec: Font_Family) -> Font_Family_ID {
	if engine == nil || spec.regular == 0 { return 0 }
	if _, found := text_engine_font_face(engine, spec.regular); !found { return 0 }
	for id in ([3]Font_Face_ID{spec.italic, spec.oblique, 0}) {
		if id == 0 { continue }
		if _, found := text_engine_font_face(engine, id); !found { return 0 }
		if id == spec.regular { return 0 }
	}
	if spec.italic != 0 && spec.italic == spec.oblique { return 0 }
	for fallback, i in spec.fallbacks {
		if fallback == 0 || fallback == spec.regular || fallback == spec.italic || fallback == spec.oblique { return 0 }
		if _, found := text_engine_font_face(engine, fallback); !found { return 0 }
		for previous in 0..<i { if spec.fallbacks[previous] == fallback { return 0 } }
	}
	for existing in engine.font_families {
		if existing.regular != spec.regular || existing.italic != spec.italic || existing.oblique != spec.oblique || len(existing.fallbacks) != len(spec.fallbacks) { continue }
		equal := true
		for i in 0..<len(spec.fallbacks) { if existing.fallbacks[i] != spec.fallbacks[i] { equal = false; break } }
		if equal { return existing.id }
	}
	if len(engine.font_families) >= 1024 { return 0 }
	fallbacks := make([dynamic]Font_Face_ID, 0, len(spec.fallbacks), engine.allocator)
	for id in spec.fallbacks { append(&fallbacks, id) }
	id := Font_Family_ID(len(engine.font_families)+1)
	append(&engine.font_families, Text_Font_Family{
		id=id, regular=spec.regular, italic=spec.italic, oblique=spec.oblique, fallbacks=fallbacks,
	})
	return id
}

text_engine_font_family_has :: proc(engine: ^Text_Engine, id: Font_Family_ID) -> bool {
	_, found := text_engine_font_family(engine, id)
	return found
}

text_engine_font_face_add_fallback :: proc(
	engine: ^Text_Engine,
	role: Font_Role,
	id: Font_Face_ID,
	prepend := false,
) -> bool {
	if engine == nil || id == 0 { return false }
	face, found := text_engine_font_face(engine, id)
	if !found || face == nil { return false }
	primary, primary_loaded := text_engine_font(engine, role)
	if primary_loaded && primary == &face.font { return false }
	fallback, fallback_loaded := text_engine_fallback_font(engine, role)
	if fallback_loaded && fallback == &face.font { return false }
	index := text_font_role_index(role)
	for prior in engine.fallback_faces_by_role[index].ids {
		if prior == id { return false }
	}
	ids := &engine.fallback_faces_by_role[index].ids
	append(ids, id)
	if prepend {
		for i := len(ids^)-1; i > 0; i -= 1 { ids^[i] = ids^[i-1] }
		ids^[0] = id
		engine.platform_fallback_start[index] += 1
	}
	engine.font_fallback_generation[index] += 1
	if engine.font_fallback_generation[index] == 0 { engine.font_fallback_generation[index] = 1 }
	if prepend {
		engine.font_preferred_fallback_generation[index] += 1
		if engine.font_preferred_fallback_generation[index] == 0 {
			engine.font_preferred_fallback_generation[index] = 1
		}
	}
	return true
}

text_engine_font_stack :: proc(engine: ^Text_Engine, role: Font_Role, allocator := context.temp_allocator, family_id := Font_Family_ID(0)) -> []^runa.Font {
	family: ^Text_Font_Family
	if family_id != 0 {
		found: bool
		family, found = text_engine_font_family(engine, family_id)
		if !found { return nil }
	}
	primary: ^runa.Font
	if family != nil {
		face, found := text_engine_font_face(engine, family.regular)
		if !found || face == nil { return nil }
		primary = &face.font
	} else {
		loaded: bool
		primary, loaded = text_engine_font(engine, role)
		if !loaded { return nil }
	}
	stack := make([dynamic]^runa.Font, 0, 4, allocator)
	append(&stack, primary)
	fallback_roles := [2]Font_Role{role, .UI}
	fallback_role_count := 1
	if role == .Display { fallback_role_count = 2 }
	if family != nil {
		for id in family.fallbacks {
			face, found := text_engine_font_face(engine, id)
			if !found || face == nil { continue }
			append(&stack, &face.font)
		}
	}
	for fallback_role in fallback_roles[:fallback_role_count] {
		for id in engine.fallback_faces_by_role[text_font_role_index(fallback_role)].ids {
			face, found := text_engine_font_face(engine, id)
			if !found || face == nil { continue }
			already_present := false
			for existing in stack { if existing == &face.font { already_present = true; break } }
			if !already_present { append(&stack, &face.font) }
		}
	}
	if fallback, fallback_loaded := text_engine_fallback_font(engine, role); fallback_loaded {
		already_present := false
		for existing in stack { if existing == fallback { already_present = true; break } }
		if !already_present { append(&stack, fallback) }
	}
	return stack[:]
}

// text_engine_font_face_add_platform_fallback registers a face the armed
// resolver chose. A lower rank is searched first, whatever order the faces
// arrived in, so shared codepoints resolve the same way however the text that
// needed them was ordered. It does not invalidate the application: the resolver
// calls it while shaping.
text_engine_font_face_add_platform_fallback :: proc(
	engine: ^Text_Engine,
	role: Font_Role,
	id: Font_Face_ID,
	rank: u8,
) -> bool {
	if engine == nil || !engine.system_fallback_armed || id == 0 { return false }
	face, found := text_engine_font_face(engine, id)
	if !found || face == nil { return false }
	primary, primary_loaded := text_engine_font(engine, role)
	if primary_loaded && primary == &face.font { return false }
	index := text_font_role_index(role)
	ids := &engine.fallback_faces_by_role[index].ids
	for prior in ids^ {
		if prior == id { return false }
	}
	ranks := &engine.platform_fallback_ranks[index]
	at := 0
	for at < len(ranks^) && ranks[at] <= rank { at += 1 }
	// Inserting ahead of a loaded face can change text that already resolved.
	reorders := at < len(ranks^)
	inject_at(ids, engine.platform_fallback_start[index]+at, id)
	inject_at(ranks, at, rank)
	engine.font_fallback_generation[index] += 1
	if engine.font_fallback_generation[index] == 0 { engine.font_fallback_generation[index] = 1 }
	if reorders {
		engine.font_preferred_fallback_generation[index] += 1
		if engine.font_preferred_fallback_generation[index] == 0 {
			engine.font_preferred_fallback_generation[index] = 1
		}
	}
	return true
}

// text_engine_arm_system_fallback_resolver resolves platform fallback faces as
// text needs them. The resolver runs on the shaping thread and the runtime
// records its cost; nothing is loaded or scheduled while idle. `release`, when
// given, runs once when the engine is destroyed or the resolver is replaced.
text_engine_arm_system_fallback_resolver :: proc(
	engine: ^Text_Engine,
	ctx: rawptr,
	resolver: Text_System_Fallback_Resolver,
	release: Text_System_Fallback_Release = nil,
) -> bool {
	if engine == nil || resolver == nil { return false }
	if engine.system_fallback_release != nil { engine.system_fallback_release(engine.system_fallback_context) }
	engine.system_fallback_resolver = resolver
	engine.system_fallback_release = release
	engine.system_fallback_context = ctx
	engine.system_fallback_armed = true
	clear(&engine.system_fallback_asked)
	for i in 0..<len(engine.fallback_faces_by_role) {
		engine.platform_fallback_start[i] = len(engine.fallback_faces_by_role[i].ids)
		clear(&engine.platform_fallback_ranks[i])
	}
	return true
}

@(private)
text_cluster_wants_color :: proc(cluster: string) -> bool {
	if strings.contains_rune(cluster, 0xFE0E) { return false }
	return strings.contains_rune(cluster, 0xFE0F) || runa.grapheme_has_default_emoji_presentation(cluster)
}

@(private)
text_value_may_want_color :: proc(value: string) -> bool {
	for i in 0..<len(value) {
		if value[i] < utf8.RUNE_SELF { continue }
		return strings.contains_rune(value, 0xFE0F) || runa.grapheme_has_default_emoji_presentation(value)
	}
	return false
}

@(private)
text_font_draws_cluster_in_color :: proc(font: ^runa.Font, cluster: string) -> bool {
	if runa.font_has_color_glyphs(font) { return true }
	base, _ := utf8.decode_rune_in_string(cluster)
	return runa.font_has_color_layers(font, runa.font_lookup_glyph(font, base))
}

// text_engine_request_system_fallbacks asks the armed resolver about every
// cluster of one shaped value that the stack cannot satisfy, and returns how
// many faces it added. The caller reshapes when that is not zero.
@(private)
text_engine_request_system_fallbacks :: proc(
	engine: ^Text_Engine,
	role: Font_Role,
	stack: []^runa.Font,
	value: string,
	unresolved: bool,
) -> (added: int) {
	if engine.system_fallback_resolver == nil { return }
	if !unresolved && !text_value_may_want_color(value) { return }
	request_role := Font_Role.UI if role == .Display else role
	started: time.Tick
	iter := runa.grapheme_iter_make(value)
	for {
		lo, hi, more := runa.grapheme_iter_next(&iter)
		if !more { break }
		cluster := value[lo:hi]
		first, _ := utf8.decode_rune_in_string(cluster)
		// Line and tab controls never draw, so no face is wanted for them.
		if unicode.is_control(first) || first == 0x2028 || first == 0x2029 { continue }
		wants_color := text_cluster_wants_color(cluster)
		covered, in_color := false, false
		for font in stack {
			if !runa.font_covers_grapheme(font, cluster) { continue }
			covered = true
			if !wants_color { break }
			if text_font_draws_cluster_in_color(font, cluster) {
				in_color = true
				break
			}
		}
		if covered && (!wants_color || in_color) { continue }
		key := hash_mix(hash_string(cluster), u64(request_role))
		if key in engine.system_fallback_asked { continue }
		if len(engine.system_fallback_asked) >= TEXT_SYSTEM_FALLBACK_MEMO_LIMIT { clear(&engine.system_fallback_asked) }
		engine.system_fallback_asked[key] = true
		if started == (time.Tick{}) { started = time.tick_now() }
		engine.system_fallback_requests += 1
		added += engine.system_fallback_resolver(engine.system_fallback_context, engine, Text_System_Fallback_Request{
			role=request_role, cluster=cluster, wants_color=wants_color, covered=covered,
		})
	}
	if started != (time.Tick{}) {
		elapsed := u64(time.duration_nanoseconds(time.tick_since(started)))
		engine.system_fallback_ns += elapsed
		engine.system_fallback_max_ns = max(engine.system_fallback_max_ns, elapsed)
	}
	if added > 0 {
		engine.system_fallback_faces += added
		if engine.system_fallback_fired_at == (time.Tick{}) { engine.system_fallback_fired_at = started }
	}
	return
}

text_engine_registered_font_file_count :: proc(engine: ^Text_Engine) -> int {
	if engine == nil { return 0 }
	return len(engine.font_file_order)
}

text_engine_registered_font_face_count :: proc(engine: ^Text_Engine) -> int {
	if engine == nil { return 0 }
	return len(engine.font_face_order)
}

text_engine_load_font :: proc(engine: ^Text_Engine, data: []u8) -> bool {
	return text_engine_load_font_role(engine, .UI, data)
}

text_engine_font :: proc(engine: ^Text_Engine, role: Font_Role) -> (font: ^runa.Font, loaded: bool) {
	if role == .Monospace && engine.monospace_font_loaded {
		return &engine.monospace_font, true
	}
	return &engine.font, engine.font_loaded
}

text_engine_italic_font :: proc(engine: ^Text_Engine, role: Font_Role, source: Text_Font_Source) -> (font: ^runa.Font, loaded: bool) {
	if source == .Fallback { return nil, false }
	if role == .Monospace {
		return &engine.monospace_italic_font, engine.monospace_italic_font_loaded
	}
	return &engine.italic_font, engine.italic_font_loaded
}

text_engine_font_is_italic :: proc(engine: ^Text_Engine, role: Font_Role, source: Text_Font_Source, font: ^runa.Font) -> bool {
	italic_font, loaded := text_engine_italic_font(engine, role, source)
	return loaded && font == italic_font
}

effective_font_weight :: proc(weight: f32) -> f32 {
	// Zero-initialized Text_Style values occur in older aggregate callers; keep
	// those equivalent to the documented regular default.
	if weight <= 0 { return FONT_WEIGHT_REGULAR }
	return weight
}

text_engine_weight_axis_for_font :: proc(font: ^runa.Font) -> Font_Weight_Axis {
	for axis in runa.font_axes(font) {
		if axis.tag == FONT_WEIGHT_AXIS_TAG {
			return Font_Weight_Axis{true, axis.tag, axis.min_value, axis.max_value}
		}
	}
	return {}
}

text_engine_weight_axis :: proc(engine: ^Text_Engine, role: Font_Role, source: Text_Font_Source) -> Font_Weight_Axis {
	if role == .Monospace {
		if source == .Fallback { return engine.monospace_fallback_font_weight_axis }
		return engine.monospace_font_weight_axis
	}
	if source == .Fallback { return engine.fallback_font_weight_axis }
	return engine.font_weight_axis
}

text_engine_apply_font_weight :: proc(font: ^runa.Font, axis: Font_Weight_Axis, weight: f32) -> bool {
	runa.font_reset_variations(font)
	if !axis.available { return false }
	resolved := effective_font_weight(weight)
	if resolved < axis.min_value { resolved = axis.min_value }
	if resolved > axis.max_value { resolved = axis.max_value }
	if runa.font_set_variation(font, axis.tag, resolved) != .None {
		runa.font_reset_variations(font)
		return false
	}
	return true
}

text_engine_fallback_font :: proc(engine: ^Text_Engine, role: Font_Role) -> (font: ^runa.Font, loaded: bool) {
	if role == .Monospace {
		return &engine.monospace_fallback_font, engine.monospace_fallback_font_loaded
	}
	return &engine.fallback_font, engine.fallback_font_loaded
}

text_engine_font_for_source :: proc(engine: ^Text_Engine, role: Font_Role, source: Text_Font_Source) -> (font: ^runa.Font, loaded: bool) {
	if source == .Fallback {
		if font, ok := text_engine_fallback_font(engine, role); ok { return font, true }
	}
	return text_engine_font(engine, role)
}

text_engine_font_for_glyph :: proc(engine: ^Text_Engine, role: Font_Role, source: Text_Font_Source, italic: bool) -> (font: ^runa.Font, loaded: bool) {
	if italic {
		if font, ok := text_engine_italic_font(engine, role, source); ok { return font, true }
	}
	return text_engine_font_for_source(engine, role, source)
}

text_engine_font_for_slant :: proc(
	engine: ^Text_Engine,
	role: Font_Role,
	source: Text_Font_Source,
	slant: Text_Slant,
	family_id: Font_Family_ID,
) -> (font: ^runa.Font, loaded: bool) {
	if family_id != 0 {
		family, found := text_engine_font_family(engine, family_id)
		if !found { return nil, false }
		face_id := family.italic if slant == .Italic else family.oblique if slant == .Oblique else family.regular
		if face_id == 0 { return nil, false }
		face, face_found := text_engine_font_face(engine, face_id)
		if face_found && face != nil { return &face.font, true }
		return nil, false
	}
	if slant == .Italic { return text_engine_italic_font(engine, role, source) }
	return nil, false
}

text_engine_resolve_font_weight_for_slant :: proc(
	engine: ^Text_Engine,
	role: Font_Role,
	source: Text_Font_Source,
	slant: Text_Slant,
	family_id: Font_Family_ID,
	weight: f32,
) -> f32 {
	if family_id != 0 {
		family, found := text_engine_font_family(engine, family_id)
		if !found || family == nil { return FONT_WEIGHT_REGULAR }
		face_id := family.regular
		if slant == .Italic && family.italic != 0 { face_id = family.italic }
		if slant == .Oblique && family.oblique != 0 { face_id = family.oblique }
		face, face_found := text_engine_font_face(engine, face_id)
		if !face_found || face == nil { return FONT_WEIGHT_REGULAR }
		return text_engine_resolve_font_weight_for_font(engine, role, &face.font, weight)
	}
	if font, loaded := text_engine_font_for_slant(engine, role, source, slant, family_id); loaded {
		return text_engine_resolve_font_weight_for_font(engine, role, font, weight)
	}
	return text_engine_resolve_font_weight(engine, role, source, slant == .Italic, weight)
}

text_run_style_hash :: proc(spans: []Text_Style_Span, family_id: Font_Family_ID, slant: Text_Slant) -> u64 {
	h := hash_mix(hash_text_style_spans(spans), u64(family_id))
	return hash_mix(h, u64(slant))
}

text_engine_font_source_for_font :: proc(engine: ^Text_Engine, role: Font_Role, font: ^runa.Font) -> Text_Font_Source {
	fallback, loaded := text_engine_fallback_font(engine, role)
	if loaded && font == fallback { return .Fallback }
	if engine != nil && font != nil {
		if _, found := engine.font_face_ids_by_pointer[rawptr(font)]; found { return .Fallback }
	}
	return .Primary
}

text_engine_font_face_id_for_font :: proc(engine: ^Text_Engine, role: Font_Role, font: ^runa.Font) -> Font_Face_ID {
	if engine == nil || font == nil { return 0 }
	identity_role := Font_Role.UI if role == .Display else role
	primary, primary_loaded := text_engine_font(engine, identity_role)
	if primary_loaded && font == primary { return engine.primary_face_ids[identity_role] }
	italic, italic_loaded := text_engine_italic_font(engine, identity_role, .Primary)
	if italic_loaded && font == italic { return engine.italic_face_ids[identity_role] }
	fallback, fallback_loaded := text_engine_fallback_font(engine, identity_role)
	if fallback_loaded && font == fallback { return engine.fallback_face_ids[identity_role] }
	if id, found := engine.font_face_ids_by_pointer[rawptr(font)]; found { return id }
	return 0
}

text_engine_role_weight_axis_for_font :: proc(engine: ^Text_Engine, role: Font_Role, font: ^runa.Font) -> Font_Weight_Axis {
	if engine != nil && font != nil {
		if id, found := engine.font_face_ids_by_pointer[rawptr(font)]; found {
			if face, face_found := text_engine_font_face(engine, id); face_found && face != nil { return face.weight_axis }
		}
	}
	source := text_engine_font_source_for_font(engine, role, font)
	italic := text_engine_font_is_italic(engine, role, source, font)
	return text_engine_weight_axis_for_glyph(engine, role, source, italic)
}

text_engine_font_for_face_id :: proc(
	engine: ^Text_Engine,
	id: Font_Face_ID,
) -> (font: ^runa.Font, axis: Font_Weight_Axis, role: Font_Role, source: Text_Font_Source, italic, loaded: bool) {
	if engine == nil || id == 0 { return }
	for candidate in ([3]Font_Role{Font_Role.UI, Font_Role.Monospace, Font_Role.Display}) {
		if id == engine.primary_face_ids[candidate] {
			font, loaded = text_engine_font(engine, candidate)
			axis, role, source = text_engine_weight_axis(engine, candidate, .Primary), candidate, .Primary
			return
		}
		if id == engine.italic_face_ids[candidate] {
			font, loaded = text_engine_italic_font(engine, candidate, .Primary)
			axis, role, source, italic = text_engine_weight_axis(engine, candidate, .Primary), candidate, .Primary, true
			return
		}
		if id == engine.fallback_face_ids[candidate] {
			font, loaded = text_engine_fallback_font(engine, candidate)
			axis, role, source = text_engine_weight_axis(engine, candidate, .Fallback), candidate, .Fallback
			return
		}
	}
	face, found := text_engine_font_face(engine, id)
	if found && face != nil {
		return &face.font, face.weight_axis, .UI, .Fallback, false, true
	}
	return
}

text_engine_weight_axis_for_glyph :: proc(engine: ^Text_Engine, role: Font_Role, source: Text_Font_Source, italic: bool) -> Font_Weight_Axis {
	if italic && source == .Primary {
		if role == .Monospace { return engine.monospace_italic_font_weight_axis }
		return engine.italic_font_weight_axis
	}
	return text_engine_weight_axis(engine, role, source)
}

text_engine_resolve_font_weight :: proc(engine: ^Text_Engine, role: Font_Role, source: Text_Font_Source, italic: bool, weight: f32) -> f32 {
	axis := text_engine_weight_axis_for_glyph(engine, role, source, italic)
	if !axis.available { return FONT_WEIGHT_REGULAR }
	resolved := effective_font_weight(weight)
	if resolved < axis.min_value { resolved = axis.min_value }
	if resolved > axis.max_value { resolved = axis.max_value }
	return resolved
}

text_engine_resolve_font_weight_for_font :: proc(engine: ^Text_Engine, role: Font_Role, font: ^runa.Font, weight: f32) -> f32 {
	axis := text_engine_role_weight_axis_for_font(engine, role, font)
	if !axis.available { return FONT_WEIGHT_REGULAR }
	resolved := effective_font_weight(weight)
	if resolved < axis.min_value { resolved = axis.min_value }
	if resolved > axis.max_value { resolved = axis.max_value }
	return resolved
}

text_engine_reset_font_resources :: proc(engine: ^Text_Engine) {
	if engine.cache_initialized { runa.cache_destroy(&engine.cache) }
	if engine.atlas_initialized { runa.atlas_destroy(&engine.atlas) }
	if engine.glyphs != nil { delete(engine.glyphs) }
	engine.cache = runa.cache_make(engine.allocator)
	engine.cache_initialized = true
	engine.atlas = runa.atlas_make(1024, 1024, engine.allocator)
	engine.atlas_initialized = true
	engine.glyphs = make(map[Glyph_Resource_Key]runa.Atlas_Slot, allocator=engine.allocator)
}

// text_engine_load_font_role installs a role-specific font. Replacing either
// font clears shared Runa caches and atlas slots before destroying the old
// font, so no cached shaping product can retain a dead font pointer.
text_engine_load_font_role :: proc(engine: ^Text_Engine, role: Font_Role, data: []u8) -> bool {
	if role == .Display || len(data) == 0 { return false }
	copy_data := make([]u8, len(data), engine.allocator)
	copy(copy_data, data)
	font, err := runa.font_load(copy_data, engine.allocator)
	if err != .None {
		delete(copy_data, engine.allocator)
		return false
	}
	weight_axis := text_engine_weight_axis_for_font(&font)
	text_engine_reset_font_resources(engine)
	#partial switch role {
	case .UI:
		if engine.italic_font_loaded {
			runa.font_destroy(&engine.italic_font)
			delete(engine.italic_font_data, engine.allocator)
			engine.italic_font = runa.Font{}
			engine.italic_font_data = nil
			engine.italic_font_loaded = false
		}
		if engine.font_loaded { runa.font_destroy(&engine.font) }
		delete(engine.font_data, engine.allocator)
		engine.font_data = copy_data
		engine.font = font
		engine.font_weight_axis = weight_axis
		engine.font_loaded = true
		engine.primary_face_ids[role] = text_engine_allocate_font_face_id(engine)
	case .Monospace:
		if engine.monospace_italic_font_loaded {
			runa.font_destroy(&engine.monospace_italic_font)
			delete(engine.monospace_italic_font_data, engine.allocator)
			engine.monospace_italic_font = runa.Font{}
			engine.monospace_italic_font_data = nil
			engine.monospace_italic_font_loaded = false
		}
		if engine.monospace_font_loaded { runa.font_destroy(&engine.monospace_font) }
		delete(engine.monospace_font_data, engine.allocator)
		engine.monospace_font_data = copy_data
		engine.monospace_font = font
		engine.monospace_font_weight_axis = weight_axis
		engine.monospace_font_loaded = true
		engine.primary_face_ids[role] = text_engine_allocate_font_face_id(engine)
	}
	engine.font_generation += 1
	engine.available = true
	return true
}

// text_engine_load_italic_font_role installs an authentic italic face matching
// a role. Italic is a separate face in the bundled Atkinson families, not a
// synthetic shear. A missing optional italic face leaves that text upright.
text_engine_load_italic_font_role :: proc(engine: ^Text_Engine, role: Font_Role, data: []u8) -> bool {
	if role == .Display || len(data) == 0 { return false }
	copy_data := make([]u8, len(data), engine.allocator)
	copy(copy_data, data)
	font, err := runa.font_load(copy_data, engine.allocator)
	if err != .None {
		delete(copy_data, engine.allocator)
		return false
	}
	weight_axis := text_engine_weight_axis_for_font(&font)
	text_engine_reset_font_resources(engine)
	#partial switch role {
	case .UI:
		if engine.italic_font_loaded { runa.font_destroy(&engine.italic_font) }
		delete(engine.italic_font_data, engine.allocator)
		engine.italic_font_data = copy_data
		engine.italic_font = font
		engine.italic_font_weight_axis = weight_axis
		engine.italic_font_loaded = true
		engine.italic_face_ids[role] = text_engine_allocate_font_face_id(engine)
	case .Monospace:
		if engine.monospace_italic_font_loaded { runa.font_destroy(&engine.monospace_italic_font) }
		delete(engine.monospace_italic_font_data, engine.allocator)
		engine.monospace_italic_font_data = copy_data
		engine.monospace_italic_font = font
		engine.monospace_italic_font_weight_axis = weight_axis
		engine.monospace_italic_font_loaded = true
		engine.italic_face_ids[role] = text_engine_allocate_font_face_id(engine)
	}
	engine.font_generation += 1
	engine.available = true
	return true
}

// text_engine_load_fallback_font_role installs a per-role fallback face.
// Fallbacks are deliberately separate from the bundled primary faces so apps
// can provide only the script coverage they need.
text_engine_load_fallback_font_role :: proc(engine: ^Text_Engine, role: Font_Role, data: []u8) -> bool {
	if role == .Display || len(data) == 0 { return false }
	copy_data := make([]u8, len(data), engine.allocator)
	copy(copy_data, data)
	font, err := runa.font_load(copy_data, engine.allocator)
	if err != .None {
		delete(copy_data, engine.allocator)
		return false
	}
	weight_axis := text_engine_weight_axis_for_font(&font)
	text_engine_reset_font_resources(engine)
	#partial switch role {
	case .UI:
		if engine.fallback_font_loaded { runa.font_destroy(&engine.fallback_font) }
		delete(engine.fallback_font_data, engine.allocator)
		engine.fallback_font_data = copy_data
		engine.fallback_font = font
		engine.fallback_font_weight_axis = weight_axis
		engine.fallback_font_loaded = true
		engine.fallback_face_ids[role] = text_engine_allocate_font_face_id(engine)
	case .Monospace:
		if engine.monospace_fallback_font_loaded { runa.font_destroy(&engine.monospace_fallback_font) }
		delete(engine.monospace_fallback_font_data, engine.allocator)
		engine.monospace_fallback_font_data = copy_data
		engine.monospace_fallback_font = font
		engine.monospace_fallback_font_weight_axis = weight_axis
		engine.monospace_fallback_font_loaded = true
		engine.fallback_face_ids[role] = text_engine_allocate_font_face_id(engine)
	}
	engine.font_generation += 1
	engine.available = true
	return true
}

text_engine_destroy :: proc(engine: ^Text_Engine) {
	if engine.system_fallback_release != nil { engine.system_fallback_release(engine.system_fallback_context) }
	delete(engine.system_fallback_asked)
	for note in engine.font_rejection_notes { if len(note.detail) > 0 { delete(note.detail, engine.allocator) } }
	delete(engine.font_rejection_notes)
	for ranks in engine.platform_fallback_ranks { delete(ranks) }
	if engine.cache_initialized {
		runa.cache_destroy(&engine.cache)
	}
	if engine.atlas_initialized {
		runa.atlas_destroy(&engine.atlas)
	}
	if engine.glyphs != nil {
		delete(engine.glyphs)
	}
	if engine.font_loaded {
		runa.font_destroy(&engine.font)
	}
	if engine.italic_font_loaded { runa.font_destroy(&engine.italic_font) }
	if engine.monospace_font_loaded {
		runa.font_destroy(&engine.monospace_font)
	}
	if engine.monospace_italic_font_loaded { runa.font_destroy(&engine.monospace_italic_font) }
	if engine.fallback_font_loaded {
		runa.font_destroy(&engine.fallback_font)
	}
	if engine.monospace_fallback_font_loaded {
		runa.font_destroy(&engine.monospace_fallback_font)
	}
	// Runa's shape cache retains Font pointers, so destroy all parsed registry
	// faces only after destroying the cache. Collection files stay alive until
	// every face that aliases their bytes has released its parsed tables.
	for id in engine.font_face_order {
		if face, found := engine.font_faces[id]; found && face != nil {
			runa.font_destroy(&face.font)
			free(face, allocator=engine.allocator)
		}
	}
	for id in engine.font_file_order {
		if file, found := engine.font_files[id]; found && file != nil {
			if file.release != nil {
				file.release(file.data)
				if len(file.source) > 0 { delete(file.source, engine.allocator) }
			} else {
				delete(file.data, engine.allocator)
			}
			free(file, allocator=engine.allocator)
		}
	}
	delete(engine.font_faces)
	delete(engine.font_face_order)
	delete(engine.font_face_ids_by_pointer)
	for &list in engine.fallback_faces_by_role { delete(list.ids) }
	for &family in engine.font_families { delete(family.fallbacks) }
	delete(engine.font_families)
	delete(engine.font_files)
	delete(engine.font_file_order)
	delete(engine.font_data, engine.allocator)
	delete(engine.italic_font_data, engine.allocator)
	delete(engine.fallback_font_data, engine.allocator)
	delete(engine.monospace_font_data, engine.allocator)
	delete(engine.monospace_italic_font_data, engine.allocator)
	delete(engine.monospace_fallback_font_data, engine.allocator)
	if len(engine.name) > 0 { delete(engine.name, engine.allocator) }
	engine^ = {}
}

text_engine_glyph :: proc(engine: ^Text_Engine, glyph_id: runa.Glyph_ID, size: f32, subpixel_bucket: u8 = 0, hint: bool = true, scratch_allocator := context.temp_allocator, font_role := Font_Role.UI, font_source := Text_Font_Source.Primary, font_weight: f32 = FONT_WEIGHT_REGULAR, italic := false, face_id: Font_Face_ID = 0) -> (slot: runa.Atlas_Slot, drawable, ok: bool) {
	font, loaded := text_engine_font_for_glyph(engine, font_role, font_source, italic)
	weight_axis := text_engine_weight_axis_for_glyph(engine, font_role, font_source, italic)
	resolved_face_id := text_engine_font_face_id_for_font(engine, font_role, font)
	resolved_role := font_role
	resolved_source := font_source
	resolved_italic := italic
	if face_id != 0 {
		resolved_font, resolved_axis, resolved_role_value, resolved_source_value, resolved_italic_value, resolved_loaded := text_engine_font_for_face_id(engine, face_id)
		font, weight_axis, resolved_role, resolved_source, resolved_italic, loaded = resolved_font, resolved_axis, resolved_role_value, resolved_source_value, resolved_italic_value, resolved_loaded
		resolved_face_id = face_id
	}
	if !loaded || size <= 0 { return }
	weight := effective_font_weight(font_weight)
	if weight_axis.available {
		if weight < weight_axis.min_value { weight = weight_axis.min_value }
		if weight > weight_axis.max_value { weight = weight_axis.max_value }
	} else {
		weight = FONT_WEIGHT_REGULAR
	}
	is_color := runa.font_has_color_layers(font, glyph_id)
	key := Glyph_Resource_Key{
		font_generation = engine.font_generation,
		font_face = resolved_face_id,
		font = resolved_role,
		font_source = resolved_source,
		font_weight_bits = transmute(u32)weight,
		italic = resolved_italic,
		glyph_id = glyph_id,
		size_bits = transmute(u32)size,
		subpixel_bucket = subpixel_bucket & 3,
		hint = hint,
		is_color = is_color,
	}
	if cached, found := engine.glyphs[key]; found {
		engine.glyph_cache_hits += 1
		return cached, cached.px_size[0] > 0 && cached.px_size[1] > 0, true
	}
	engine.glyph_cache_misses += 1
	err: runa.Error
	previous_temp_allocator := context.temp_allocator
	context.temp_allocator = scratch_allocator
	_ = text_engine_apply_font_weight(font, weight_axis, weight)
	defer { runa.font_reset_variations(font) }
	slot, err = runa.raster_glyph(font, glyph_id, size, key.subpixel_bucket, &engine.atlas, allocator=engine.allocator, hint=hint)
	context.temp_allocator = previous_temp_allocator
	if err != .None { return runa.Atlas_Slot{}, false, false }
	engine.glyphs[key] = slot
	engine.glyph_rasterizations += 1
	drawable = slot.px_size[0] > 0 && slot.px_size[1] > 0
	ok = true
	return
}

text_run_destroy :: proc(run: ^Text_Run) {
	if run.allocator.procedure != nil {
		if len(run.value) > 0 { delete(run.value, run.allocator) }
		if len(run.source_value) > 0 { delete(run.source_value, run.allocator) }
		delete(run.glyphs)
		delete(run.lines)
	} else {
		if len(run.value) > 0 { delete(run.value, context.allocator) }
		if len(run.source_value) > 0 { delete(run.source_value, context.allocator) }
		delete(run.glyphs)
		delete(run.lines)
	}
	run^ = {}
}

// text_cluster_ends_make maps the byte where a shaped cluster starts to the byte
// where the next one starts, or to the end of the text.
text_cluster_ends_make :: proc(lines: []runa.Line, value_length: int, allocator: mem.Allocator) -> []int {
	ends := make([]int, value_length+1, allocator)
	for line in lines {
		for glyph in line.glyphs {
			if start := int(glyph.cluster); start < len(ends) { ends[start] = 1 }
		}
	}
	next := value_length
	#reverse for &end, byte in ends {
		starts_cluster := end != 0
		end = next
		if starts_cluster { next = byte }
	}
	return ends
}

text_max_int :: proc(a, b: int) -> int {
	if a > b { return a }
	return b
}

text_min_int :: proc(a, b: int) -> int {
	if a < b { return a }
	return b
}

// text_normalize_controls keeps the application string untouched and gives
// Runa only printable text plus its supported line break. Tabs and remaining
// C0/C1 controls become non-rendering space advances; CR and CRLF normalize
// to one line break. Each output span remembers the source byte range so
// caret, selection, and hit testing continue to use the original string.
text_contains_control :: proc(value: string) -> bool {
	for i := 0; i < len(value); i += 1 {
		b := value[i]
		if b < 0x20 || b == 0x7f { return true }
		if b == 0xc2 && i+1 < len(value) && value[i+1] >= 0x80 && value[i+1] <= 0x9f { return true }
	}
	return false
}

text_normalize_controls :: proc(value: string, allocator := context.temp_allocator) -> (normalized: string, spans: [dynamic]Text_Source_Span) {
	if !text_contains_control(value) { return value, nil }
	builder := strings.builder_make(0, len(value), allocator)
	spans = make([dynamic]Text_Source_Span, 0, len(value), allocator)
	output_byte := 0
	for source_byte := 0; source_byte < len(value); {
		r, size := utf8.decode_rune_in_string(value[source_byte:])
		if size <= 0 { size = 1 }
		source_end := source_byte + size
		kind := Text_Source_Kind.Text
		output_size := size
		switch r {
		case '\r':
			if source_end < len(value) && value[source_end] == '\n' { source_end += 1 }
			strings.write_byte(&builder, '\n')
			kind = .Line_Break
			output_size = 1
		case '\n':
			strings.write_byte(&builder, '\n')
			kind = .Line_Break
			output_size = 1
		case '\t':
			strings.write_byte(&builder, ' ')
			kind = .Tab
			output_size = 1
		case:
			if unicode.is_control(r) {
				strings.write_byte(&builder, ' ')
				kind = .Control
				output_size = 1
			} else {
				strings.write_string(&builder, value[source_byte:source_end])
			}
		}
		append(&spans, Text_Source_Span{output_byte, output_byte+output_size, source_byte, source_end, kind})
		output_byte += output_size
		source_byte = source_end
	}
	normalized = strings.to_string(builder)
	return
}

// text_source_span_from returns the index of the first span that ends after
// output_byte. Spans follow each other in output order without gaps.
text_source_span_from :: proc(spans: []Text_Source_Span, output_byte: int) -> int {
	low, high := 0, len(spans)
	for low < high {
		middle := (low+high)/2
		if spans[middle].output_end <= output_byte { low = middle+1 } else { high = middle }
	}
	return low
}

text_source_span_at :: proc(spans: []Text_Source_Span, output_byte, source_length: int) -> Text_Source_Span {
	index := text_source_span_from(spans, output_byte)
	if index < len(spans) && output_byte >= spans[index].output_start { return spans[index] }
	return Text_Source_Span{output_byte, output_byte, source_length, source_length, .Text}
}

text_source_range_for_output :: proc(spans: []Text_Source_Span, output_start, output_end, source_length: int) -> (source_start, source_end: int, control_advance: bool, tab: bool) {
	if len(spans) == 0 {
		source_start = text_min_int(text_max_int(output_start, 0), source_length)
		source_end = text_min_int(text_max_int(output_end, source_start), source_length)
		return
	}
	source_start = source_length
	source_end = 0
	found := false
	for span in spans[text_source_span_from(spans, output_start):] {
		if span.output_start >= output_end { break }
		if !found || span.source_start < source_start { source_start = span.source_start }
		if !found || span.source_end > source_end { source_end = span.source_end }
		found = true
		if span.kind == .Tab { tab = true }
		if span.kind == .Tab || span.kind == .Control { control_advance = true }
	}
	if !found {
		span := text_source_span_at(spans, output_start, source_length)
		source_start, source_end = span.source_start, span.source_end
		control_advance = span.kind == .Tab || span.kind == .Control
		tab = span.kind == .Tab
	}
	return
}

text_style_source_to_output :: proc(source_spans: []Text_Source_Span, source_byte, source_length: int, trailing: bool) -> int {
	position := clamp(source_byte, 0, source_length)
	if len(source_spans) == 0 { return position }
	lo, hi := 0, len(source_spans)
	for lo < hi {
		mid := (lo+hi)/2
		if source_spans[mid].source_end < position { lo = mid+1 } else { hi = mid }
	}
	if lo >= len(source_spans) { return source_spans[len(source_spans)-1].output_end }
	span := source_spans[lo]
	if position <= span.source_start { return span.output_start }
	if position >= span.source_end { return span.output_end }
	if trailing { return span.output_end }
	return span.output_start
}

text_style_grapheme_bound :: proc(boundaries: []int, value_length, byte: int, trailing: bool) -> int {
	position := clamp(byte, 0, value_length)
	lo, hi := 0, len(boundaries)
	for lo < hi {
		mid := (lo+hi)/2
		if boundaries[mid] < position { lo = mid+1 } else { hi = mid }
	}
	if lo < len(boundaries) && boundaries[lo] == position { return position }
	if trailing {
		if lo < len(boundaries) { return boundaries[lo] }
		return value_length
	}
	if lo > 0 { return boundaries[lo-1] }
	return 0
}

text_style_tree_set :: proc(tree: []int, leaf_count, index, value: int) {
	position := leaf_count+index
	tree[position] = value
	for position /= 2; position > 0; position /= 2 {
		tree[position] = max(tree[position*2], tree[position*2+1])
	}
}

// Convert potentially nested application style ranges into ordered, disjoint
// Runa font spans. Start/end event chains and max-index trees preserve the
// documented last-setter-wins rule in O(bytes + spans log spans) work.
text_style_font_run_append :: proc(out: ^[dynamic]runa.Font_Style_Span, start, end: int, weight, base_weight: f32, slant: Text_Slant, style_face: ^runa.Font) {
	if start < 0 || start >= end || (slant == .Upright && weight == base_weight) { return }
	font := style_face
	if len(out^) > 0 {
		last := &out^[len(out^)-1]
		if last.end == start && last.font == font && last.variation_value == weight {
			last.end = end
			return
		}
	}
	append(out, runa.Font_Style_Span{
		start=start, end=end, font=font,
		variation_tag=FONT_WEIGHT_AXIS_TAG, variation_value=weight, variation_set=true,
	})
}

text_style_spans_for_run :: proc(
	engine: ^Text_Engine,
	value: string,
	source_spans: []Text_Source_Span,
	source_length: int,
	spans: []Text_Style_Span,
	font_role: Font_Role,
	font_source: Text_Font_Source,
	family_id: Font_Family_ID,
	base_slant: Text_Slant,
	base_weight: f32,
	scratch_allocator: mem.Allocator,
) -> [dynamic]runa.Font_Style_Span {
	result := make([dynamic]runa.Font_Style_Span, 0, min(len(spans), 16), scratch_allocator)
	if len(value) == 0 || (len(spans) == 0 && base_slant == .Upright) { return result }
	boundaries := make([dynamic]int, 0, len(value)+1, scratch_allocator)
	append(&boundaries, 0)
	iter := runa.grapheme_iter_make(value)
	for {
		_, end, found := runa.grapheme_iter_next(&iter)
		if !found { break }
		append(&boundaries, end)
	}
	if boundaries[len(boundaries)-1] != len(value) { append(&boundaries, len(value)) }
	defer { delete(boundaries) }

	byte_count := len(value)
	start_head := make([]int, byte_count+1, scratch_allocator)
	end_head := make([]int, byte_count+1, scratch_allocator)
	start_next := make([]int, len(spans), scratch_allocator)
	end_next := make([]int, len(spans), scratch_allocator)
	defer {
		delete(start_head, scratch_allocator)
		delete(end_head, scratch_allocator)
		delete(start_next, scratch_allocator)
		delete(end_next, scratch_allocator)
	}
	for i in 0..=byte_count { start_head[i], end_head[i] = -1, -1 }
	for i in 0..<len(spans) { start_next[i], end_next[i] = -1, -1 }
	leaf_count := 1
	for leaf_count < len(spans) { leaf_count *= 2 }
	weight_tree := make([]int, leaf_count*2, scratch_allocator)
	slant_tree := make([]int, leaf_count*2, scratch_allocator)
	defer {
		delete(weight_tree, scratch_allocator)
		delete(slant_tree, scratch_allocator)
	}
	for i in 0..<len(weight_tree) { weight_tree[i], slant_tree[i] = -1, -1 }
	for span, i in spans {
		if !text_style_span_has_effect(span) { continue }
		start := text_style_source_to_output(source_spans, span.start, source_length, false)
		end := text_style_source_to_output(source_spans, span.end, source_length, true)
		start = text_style_grapheme_bound(boundaries[:], byte_count, start, false)
		end = text_style_grapheme_bound(boundaries[:], byte_count, end, true)
		start, end = clamp(start, 0, byte_count), clamp(end, 0, byte_count)
		if start >= end { continue }
		start_next[i] = start_head[start]
		start_head[start] = i
		end_next[i] = end_head[end]
		end_head[end] = i
	}
	current_start := -1
	current_end := -1
	current_weight := base_weight
	current_slant := base_slant
	for position in 0..<byte_count {
		for index := end_head[position]; index >= 0; index = end_next[index] {
			span := spans[index]
			if span.font_weight_set { text_style_tree_set(weight_tree[:], leaf_count, index, -1) }
			if span.italic_set || span.slant_set { text_style_tree_set(slant_tree[:], leaf_count, index, -1) }
		}
		for index := start_head[position]; index >= 0; index = start_next[index] {
			span := spans[index]
			if span.font_weight_set { text_style_tree_set(weight_tree[:], leaf_count, index, index) }
			if span.italic_set || span.slant_set { text_style_tree_set(slant_tree[:], leaf_count, index, index) }
		}
		weight_index, slant_index := weight_tree[1], slant_tree[1]
		weight := base_weight
		if weight_index >= 0 { weight = effective_font_weight(spans[weight_index].font_weight) }
		slant := base_slant
		if slant_index >= 0 { slant = text_style_span_requested_slant(spans[slant_index]) }
		weight = text_engine_resolve_font_weight_for_slant(engine, font_role, font_source, slant, family_id, weight)
		boundary := position == 0 || weight != current_weight || slant != current_slant
		if boundary {
			style_face, style_face_loaded := text_engine_font_for_slant(engine, font_role, font_source, current_slant, family_id)
			if !style_face_loaded { style_face = nil }
			text_style_font_run_append(&result, current_start, position, current_weight, base_weight, current_slant, style_face)
			current_start, current_weight, current_slant = position, weight, slant
		}
		current_end = position+1
	}
	style_face, style_face_loaded := text_engine_font_for_slant(engine, font_role, font_source, current_slant, family_id)
	if !style_face_loaded { style_face = nil }
	text_style_font_run_append(&result, current_start, current_end, current_weight, base_weight, current_slant, style_face)
	return result
}

text_tab_advance :: proc(line_x, space_advance: f32) -> f32 {
	stop := space_advance * f32(TEXT_TAB_WIDTH_SPACES)
	if stop <= 0 { return space_advance }
	// Text advances are nonnegative in the visual line order returned by Runa.
	// Advance to the next stop even when the current pen is already on one.
	next_stop := f32(int(line_x / stop) + 1) * stop
	advance := next_stop - line_x
	if advance <= 0 { return stop }
	return advance
}

// text_lines_have_unresolved_fallback reports whether any shaped cluster
// remained uncovered by the current face stack. Runa keeps such clusters with
// the primary face and marks them, which is the precise signal that a
// platform fallback face could satisfy the run.
text_lines_have_unresolved_fallback :: proc(lines: []runa.Line) -> bool {
	for line in lines {
		for glyph in line.glyphs {
			if glyph.unresolved_fallback { return true }
		}
	}
	return false
}

// text_run_build shapes a complete paragraph and copies its logical geometry.
// The returned product is safe to retain after Runa destroys its temporary
// Line values. Coordinates are in the same logical units as the requested
// size. Physical glyph rasterization is deliberately deferred to the native
// renderer so a window can move between DPI scales without changing logical
// layout.
text_run_build :: proc(engine: ^Text_Engine, value: string, size: f32, max_width: f32 = 0, editable: bool = false, allocator := context.allocator, scratch_allocator := context.temp_allocator, font_role := Font_Role.UI, font_weight: f32 = FONT_WEIGHT_REGULAR, overflow := Text_Overflow.Wrap, text_style_spans: []Text_Style_Span = nil, family_id := Font_Family_ID(0), slant := Text_Slant.Upright) -> (run: Text_Run, ok: bool) {
	font_source := Text_Font_Source.Primary
	font_stack_storage := text_engine_font_stack(engine, font_role, scratch_allocator, family_id)
	if len(font_stack_storage) == 0 || size <= 0 { return }
	font := font_stack_storage[0]
	requested_font_weight := effective_font_weight(font_weight)
	resolved_font_weight := text_engine_resolve_font_weight_for_font(engine, font_role, font, requested_font_weight)
	features: []runa.Feature_Setting
	if editable {
		// Follow the code-editor convention: keep discretionary ligatures off
		// while editing so character boundaries stay visually explicit. This is
		// a presentation choice; current Runa versions preserve clusters after
		// ligature substitution for non-editable text.
		features = runa.NO_LIGATURES[:]
	}
	wrap_width := max_width if overflow == .Wrap else 0
	normalized_value, source_spans := text_normalize_controls(value, scratch_allocator)
	defer { delete(source_spans) }
	resolved_style_spans := text_style_spans_for_run(
		engine, normalized_value, source_spans[:], len(value), text_style_spans,
		font_role, font_source, family_id, slant, requested_font_weight, scratch_allocator,
	)
	defer { delete(resolved_style_spans) }
	opts := runa.Paragraph_Opts{size=size, direction=.Auto, align=.Start, max_width=wrap_width, features=features}
	opts.font_style_spans = resolved_style_spans[:]
	lines: []runa.Line
	// An armed resolver is asked for faces for the clusters this stack cannot
	// satisfy, then the run is shaped once more against the widened stack. A
	// host that loads platform faces eagerly leaves it unarmed and this loop
	// runs exactly once.
	for attempt in 0..=1 {
		_ = text_engine_apply_font_weight(font, text_engine_role_weight_axis_for_font(engine, font_role, font), resolved_font_weight)
		for candidate in font_stack_storage[1:] {
			candidate_weight := text_engine_resolve_font_weight_for_font(engine, font_role, candidate, font_weight)
			_ = text_engine_apply_font_weight(candidate, text_engine_role_weight_axis_for_font(engine, font_role, candidate), candidate_weight)
		}
		opts.fonts = runa.Font_Stack(font_stack_storage)
		previous_temp_allocator := context.temp_allocator
		context.temp_allocator = scratch_allocator
		err: runa.Error
		lines, err = runa.layout_paragraph(normalized_value, opts, &engine.cache, allocator=allocator)
		context.temp_allocator = previous_temp_allocator
		if err != .None { return }
		if attempt == 1 || text_engine_request_system_fallbacks(
			engine, font_role, font_stack_storage, normalized_value, text_lines_have_unresolved_fallback(lines),
		) == 0 { break }
		for i := 0; i < len(lines); i += 1 { runa.line_destroy(&lines[i], allocator) }
		delete(lines, allocator)
		for candidate in font_stack_storage { runa.font_reset_variations(candidate) }
		font_stack_storage = text_engine_font_stack(engine, font_role, scratch_allocator, family_id)
		if len(font_stack_storage) == 0 { return }
	}
	defer {
		for candidate in font_stack_storage { runa.font_reset_variations(candidate) }
	}
	defer {
		for i := 0; i < len(lines); i += 1 { runa.line_destroy(&lines[i], allocator) }
		delete(lines, allocator)
	}
	value_copy, clone_err := strings.clone(value, allocator)
	if clone_err != nil { return Text_Run{}, false }
	run.value = value_copy
	run.glyphs = make([dynamic]Text_Glyph, 0, 32, allocator)
	run.lines = make([dynamic]Text_Line, 0, 4, allocator)
	run.size = size
	run.max_width = max_width
	run.font_generation = text_run_font_generation_key(engine, font_role, false)
	run.font = font_role
	run.font_source = font_source
	run.font_weight = requested_font_weight
	run.style_hash = text_run_style_hash(text_style_spans, family_id, slant)
	run.overflow = overflow
	run.ligatures_disabled = editable
	run.allocator = allocator
	// A ligature may collapse several source graphemes into one shaping
	// cluster. The next distinct shaped cluster therefore defines its source
	// range; this is more useful for caret/selection geometry than assuming
	// that every glyph maps one-to-one to a grapheme.
	cluster_ends := text_cluster_ends_make(lines, len(normalized_value), scratch_allocator)
	run_has_unresolved_fallback := false
	for line in lines {
		for glyph in line.glyphs {
			if glyph.unresolved_fallback { run_has_unresolved_fallback = true }
		}
	}

	// The primary face owns every line's height and baseline. Runa reports the
	// tallest face in the paragraph, so one fallback glyph would otherwise move
	// the text around it. Fallback ink may leave the line box: node_text_cut
	// reports ink its box cuts, and text_lines_separate keeps lines apart.
	metrics_scale := size/f32(font.units_per_em)
	line_height := (font.ascent-font.descent+font.line_gap)*metrics_scale
	line_baseline := font.ascent*metrics_scale
	line_y: f32 = 0
	for line, line_index in lines {
		line_glyph_start := len(run.glyphs)
		line_byte_start := len(value)
		line_byte_end := 0
		pen_x: f32 = 0
		for glyph in line.glyphs {
			output_start := int(glyph.cluster)
			output_end := cluster_ends[min(output_start, len(normalized_value))]
			cluster_start, cluster_end, control_advance, tab := text_source_range_for_output(source_spans[:], output_start, output_end, len(value))
			glyph_weight := resolved_font_weight
			if glyph.style_span >= 0 && glyph.style_span < len(resolved_style_spans) {
				glyph_style := resolved_style_spans[glyph.style_span]
				if glyph_style.variation_set && glyph_style.variation_tag == FONT_WEIGHT_AXIS_TAG {
					glyph_weight = effective_font_weight(glyph_style.variation_value)
				}
			}
			glyph_font_source := text_engine_font_source_for_font(engine, font_role, glyph.font)
			glyph_face_id := text_engine_font_face_id_for_font(engine, font_role, glyph.font)
			glyph_italic := text_engine_font_is_italic(engine, font_role, glyph_font_source, glyph.font)
			glyph_weight = text_engine_resolve_font_weight_for_font(engine, font_role, glyph.font, glyph_weight)
			// Keep the run-level field compatible as a fallback-participation
			// summary; rasterization uses the source stored on each glyph.
			if glyph_font_source == .Fallback { run.font_source = .Fallback }
			if cluster_start < line_byte_start { line_byte_start = cluster_start }
			if cluster_end > line_byte_end { line_byte_end = cluster_end }
			advance := glyph.x_advance
			if tab { advance = text_tab_advance(pen_x, glyph.x_advance) }
			append(&run.glyphs, Text_Glyph{
				glyph_id=glyph.glyph_id,
				font_face=glyph_face_id,
				font_source=glyph_font_source,
				cluster_start=cluster_start,
				cluster_end=cluster_end,
				x=pen_x + glyph.x_offset,
				// Font offsets point up; layout y points down.
				y=line_y + line_baseline - glyph.y_offset,
				x_advance=advance,
				y_advance=glyph.y_advance,
				x_offset=glyph.x_offset,
				y_offset=glyph.y_offset,
				line_index=line_index,
				level=glyph.level,
				control_advance=control_advance,
				font_weight=glyph_weight,
				italic=glyph_italic,
			})
			pen_x += advance
		}
		if len(line.glyphs) == 0 {
			if line_index == 0 { line_byte_start = 0 }
			else if line_index > 0 { line_byte_start = run.lines[line_index-1].byte_end }
			line_byte_end = line_byte_start
		}
		line_width := line.width
		if pen_x > line.width { line_width = pen_x }
		if line_width > run.width { run.width = line_width }
		append(&run.lines, Text_Line{
			glyph_start=line_glyph_start,
			glyph_end=len(run.glyphs),
			byte_start=line_byte_start,
			byte_end=line_byte_end,
			x=0,
			y=line_y,
			width=line_width,
			height=line_height,
			baseline=line_baseline,
		})
		line_y += line_height
	}
	run.height = line_y
	if run.font_source == .Fallback && len(run.lines) > 1 {
		text_lines_separate(engine, &run, scratch_allocator)
	}
	if len(run.lines) > 0 {
		// Include hard-break bytes and trailing source bytes in the line ranges
		// so a caret can still be placed on an empty or terminal line.
		run.lines[0].byte_start = 0
		for i := 0; i+1 < len(run.lines); i += 1 {
			if run.lines[i].byte_end < run.lines[i+1].byte_start {
				run.lines[i].byte_end = run.lines[i+1].byte_start
			}
		}
		run.lines[len(run.lines)-1].byte_end = len(value)
	}
	delete(cluster_ends, scratch_allocator)
	run.font_generation = text_run_font_generation_key(engine, font_role, run_has_unresolved_fallback)
	engine.shape_calls += 1
	ok = true
	return
}

// text_glyph_ink returns how far a glyph's outline reaches above and below its
// own origin, in the units of size. A glyph that draws nothing has no ink. A
// glyph without a readable outline, such as a bitmap emoji, is taken to fill
// its em box.
text_glyph_ink :: proc(engine: ^Text_Engine, face: Font_Face_ID, glyph_id: runa.Glyph_ID, size: f32, outline: ^runa.Outline) -> (ascent, descent: f32, inked: bool) {
	font, _, _, _, _, loaded := text_engine_font_for_face_id(engine, face)
	if loaded && font.units_per_em > 0 && runa.font_glyph_outline(font, glyph_id, outline) == .None {
		if len(outline.points) > 0 {
			scale := size/f32(font.units_per_em)
			return f32(outline.y_max)*scale, -f32(outline.y_min)*scale, true
		}
		if !runa.font_has_color_glyphs(font) { return }
	}
	return size*0.8, size*0.2, true
}

// text_lines_separate moves lines apart where fallback ink would run into the
// next line, as stacked Burmese or fully marked Arabic can. The space is added
// below the upper line, so no baseline moves within its own line and a
// paragraph whose ink fits keeps the primary face's even spacing.
text_lines_separate :: proc(engine: ^Text_Engine, run: ^Text_Run, scratch_allocator: mem.Allocator) {
	Glyph_Key :: struct { face: Font_Face_ID, glyph: runa.Glyph_ID }
	Ink :: struct { ascent, descent: f32, inked: bool }
	outline: runa.Outline
	outline.points = make(type_of(outline.points), scratch_allocator)
	outline.contour_ends = make(type_of(outline.contour_ends), scratch_allocator)
	seen := make(map[Glyph_Key]Ink, 64, scratch_allocator)
	defer {
		delete(outline.points)
		delete(outline.contour_ends)
		delete(seen)
	}
	y: f32
	below := -run.size
	below_is_fallback := false
	for &line, index in run.lines {
		// How far ink passes this line's top and bottom; negative leaves room.
		above, next_below := -run.size, -run.size
		has_fallback := false
		for glyph in run.glyphs[line.glyph_start:line.glyph_end] {
			if glyph.control_advance { continue }
			if glyph.font_source == .Fallback { has_fallback = true }
			key := Glyph_Key{glyph.font_face, glyph.glyph_id}
			ink, known := seen[key]
			if !known {
				ink.ascent, ink.descent, ink.inked = text_glyph_ink(engine, key.face, key.glyph, run.size, &outline)
				seen[key] = ink
			}
			if !ink.inked { continue }
			from_top := glyph.y-line.y
			above = max(above, ink.ascent-from_top)
			next_below = max(next_below, from_top+ink.descent-line.height)
		}
		if index > 0 && (has_fallback || below_is_fallback) {
			if extra := above+below; extra > 0 {
				run.lines[index-1].height += extra
				y += extra
			}
		}
		below, below_is_fallback = next_below, has_fallback
		if y > line.y {
			for &glyph in run.glyphs[line.glyph_start:line.glyph_end] { glyph.y += y-line.y }
			line.y = y
		}
		y += line.height
	}
	run.height = y
}

text_ellipsis_candidate :: proc(value: string, prefix_end: int, allocator: mem.Allocator) -> string {
	ELLIPSIS := "…"
	bytes := make([]u8, prefix_end+len(ELLIPSIS), allocator=allocator)
	copy(bytes[:prefix_end], value[:prefix_end])
	copy(bytes[prefix_end:], ELLIPSIS)
	return string(bytes)
}

text_style_spans_prefix :: proc(spans: []Text_Style_Span, prefix_end: int, allocator: mem.Allocator) -> [dynamic]Text_Style_Span {
	result := make([dynamic]Text_Style_Span, 0, min(len(spans), 16), allocator)
	for span in spans {
		if span.start >= prefix_end { continue }
		clipped := span
		clipped.start = max(span.start, 0)
		clipped.end = min(span.end, prefix_end)
		if clipped.start < clipped.end && text_style_span_has_effect(clipped) { append(&result, clipped) }
	}
	return result
}

text_ellipsis_candidate_fits :: proc(
	engine: ^Text_Engine,
	value: string,
	prefix_end: int,
	max_width, size: f32,
	font_role: Font_Role,
	font_weight: f32,
	scratch_allocator: mem.Allocator,
	editable: bool = false,
	text_style_spans: []Text_Style_Span = nil,
	family_id := Font_Family_ID(0),
	slant := Text_Slant.Upright,
) -> bool {
	candidate := text_ellipsis_candidate(value, prefix_end, scratch_allocator)
	defer { delete(candidate, scratch_allocator) }
	candidate_styles := text_style_spans_prefix(text_style_spans, prefix_end, scratch_allocator)
	defer { delete(candidate_styles) }
	run, ok := text_run_build(
		engine, candidate, size,
		editable=editable,
		allocator=scratch_allocator,
		scratch_allocator=scratch_allocator,
		font_role=font_role,
		font_weight=font_weight,
		overflow=.Clip,
		text_style_spans=candidate_styles[:],
		family_id=family_id,
		slant=slant,
	)
	if !ok { return false }
	fits := run.width <= max_width
	text_run_destroy(&run)
	return fits
}

text_run_build_with_overflow :: proc(
	engine: ^Text_Engine,
	value: string,
	size: f32,
	max_width: f32,
	allocator, scratch_allocator: mem.Allocator,
	font_role: Font_Role,
	font_weight: f32,
	overflow: Text_Overflow,
	editable: bool = false,
	text_style_spans: []Text_Style_Span = nil,
	family_id := Font_Family_ID(0),
	slant := Text_Slant.Upright,
) -> (run: Text_Run, ok: bool) {
	if overflow != .Ellipsis {
		return text_run_build(
			engine, value, size, max_width,
			editable=editable,
			allocator=allocator,
			scratch_allocator=scratch_allocator,
			font_role=font_role,
			font_weight=font_weight,
			overflow=overflow,
			text_style_spans=text_style_spans,
			family_id=family_id,
			slant=slant,
		)
	}

	// A single-line label treats a hard line break as omitted trailing content.
	line_end := len(value)
	for i in 0..<len(value) {
		if value[i] == '\n' || value[i] == '\r' {
			line_end = i
			break
		}
	}
	line_value := value[:line_end]
	line_styles := text_style_spans_prefix(text_style_spans, line_end, scratch_allocator)
	defer { delete(line_styles) }
	full, full_ok := text_run_build(
		engine, line_value, size, max_width,
		editable=editable,
		allocator=allocator,
		scratch_allocator=scratch_allocator,
		font_role=font_role,
		font_weight=font_weight,
		overflow=.Clip,
		text_style_spans=line_styles[:],
		family_id=family_id,
		slant=slant,
	)
	if !full_ok { return }
	if line_end == len(value) && (max_width <= 0 || full.width <= max_width) {
		full.overflow = .Ellipsis
		full.style_hash = text_run_style_hash(text_style_spans, family_id, slant)
		return full, true
	}
	text_run_destroy(&full)

	ends := make([dynamic]int, 0, len(line_value)+1, scratch_allocator)
	defer { delete(ends) }
	append(&ends, 0)
	iter := runa.grapheme_iter_make(line_value)
	for {
		_, hi, found := runa.grapheme_iter_next(&iter)
		if !found { break }
		append(&ends, hi)
	}

	// Fit the longest grapheme-safe prefix plus an ellipsis. Shaping candidate
	// prefixes, rather than clipping glyphs by x-coordinate, keeps ligatures,
	// combining marks and emoji clusters intact.
	best := 0
	low := 0
	high := len(ends)
	for high-low > 1 {
		mid := (low+high)/2
		if text_ellipsis_candidate_fits(
			engine, line_value, ends[mid], max_width, size,
			font_role, font_weight, scratch_allocator, editable,
			line_styles[:],
			family_id,
			slant,
		) {
			best = mid
			low = mid
		} else {
			high = mid
		}
	}

	display_value := text_ellipsis_candidate(line_value, ends[best], scratch_allocator)
	defer { delete(display_value, scratch_allocator) }
	run, ok = text_run_build(
		engine, display_value, size, max_width,
		editable=editable,
		allocator=allocator,
		scratch_allocator=scratch_allocator,
		font_role=font_role,
		font_weight=font_weight,
		overflow=.Clip,
		text_style_spans=line_styles[:],
		family_id=family_id,
		slant=slant,
	)
	if !ok { return }
	run.overflow = .Ellipsis
	run.style_hash = text_run_style_hash(text_style_spans, family_id, slant)
	source_copy, err := strings.clone(value, allocator)
	if err != nil {
		text_run_destroy(&run)
		return Text_Run{}, false
	}
	run.source_value = source_copy
	run.source_value_override = true
	return run, true
}

TEXT_RUN_FALLBACK_GENERATION_BITS :: 8
TEXT_RUN_FALLBACK_GENERATION_MASK :: (u64(1) << TEXT_RUN_FALLBACK_GENERATION_BITS) - 1
TEXT_RUN_PREFERRED_GENERATION_BITS :: 8
TEXT_RUN_PREFERRED_GENERATION_MASK :: (u64(1) << TEXT_RUN_PREFERRED_GENERATION_BITS) - 1
TEXT_RUN_PREFERRED_GENERATION_SHIFT :: TEXT_RUN_FALLBACK_GENERATION_BITS
TEXT_RUN_FONT_GENERATION_SHIFT :: TEXT_RUN_FALLBACK_GENERATION_BITS + TEXT_RUN_PREFERRED_GENERATION_BITS
TEXT_RUN_FONT_GENERATION_MASK :: max(u64) >> TEXT_RUN_FONT_GENERATION_SHIFT

text_run_font_generation_key :: proc(engine: ^Text_Engine, role: Font_Role, unresolved_fallback: bool) -> u64 {
	if engine == nil { return 0 }
	role_index := text_font_role_index(role)
	primary_generation := engine.font_generation & TEXT_RUN_FONT_GENERATION_MASK
	key := primary_generation << TEXT_RUN_FONT_GENERATION_SHIFT
	preferred_generation := engine.font_preferred_fallback_generation[role_index]
	fallback_generation := engine.font_fallback_generation[role_index]
	if role == .Display {
		// .Display uses its local fallback additions and inherits the same host
		// fallback stack as .UI, so either stack's edits affect this run.
		ui_index := text_font_role_index(.UI)
		preferred_generation += engine.font_preferred_fallback_generation[ui_index]
		fallback_generation += engine.font_fallback_generation[ui_index]
	}
	preferred_generation &= TEXT_RUN_PREFERRED_GENERATION_MASK
	key |= preferred_generation << TEXT_RUN_PREFERRED_GENERATION_SHIFT
	if unresolved_fallback {
		// A Runtime can register at most 32 distinct faces, so the low byte can
		// encode this bounded fallback epoch plus a nonzero unresolved marker.
		key |= (fallback_generation & TEXT_RUN_FALLBACK_GENERATION_MASK) + 1
	}
	return key
}

text_run_font_generation_matches :: proc(run: ^Text_Run, engine: ^Text_Engine) -> bool {
	if run == nil || engine == nil { return false }
	unresolved := run.font_generation & TEXT_RUN_FALLBACK_GENERATION_MASK != 0
	return run.font_generation == text_run_font_generation_key(engine, run.font, unresolved)
}

text_run_fallback_refresh_needed :: proc(run: ^Text_Run, engine: ^Text_Engine) -> bool {
	return run != nil && engine != nil &&
		run.font_generation & TEXT_RUN_FALLBACK_GENERATION_MASK != 0 &&
		!text_run_font_generation_matches(run, engine)
}

// prepare_text_run_node materializes the platform-neutral text product when
// measure_node supplies the real retained constraints. A node owns this
// product for its retained lifetime; the native renderer only resolves it to
// physical glyph residency after logical layout.
prepare_text_run_node :: proc(rt: ^Runtime, node: ^Node, max_width: f32 = -1, force_unbounded := false) -> bool {
	if !node_has_text_product(node.kind, node.button_presentation) || !node.active { return false }
	text_value := node.text
	if node.kind == .Button || node.kind == .Checkbox || node.kind == .Slider { text_value = node.label }
	text_overflow := node.text_style.overflow
	if node.kind == .Text_Field { text_overflow = .Wrap }
	// Runtime editing can update Node.text before the next application
	// description is emitted. Never allow a logically valid-looking retained
	// run for a different source value to reach layout or a native renderer.
	if node.text_run_valid && node.text_run.overflow == text_overflow &&
		((node.text_run.source_value_override && node.text_run.source_value != text_value) ||
		 (!node.text_run.source_value_override && node.text_run.value != text_value)) {
		text_run_destroy(&node.text_run)
		node.text_run_valid = false
		node.text_run_generation += 1
		node.text_run_handle_generation = 0
	}
	family_id := style_theme_font_family(rt, node.style_environment.theme, node.font)
	role_loaded := false
	if family_id != 0 {
		family, found := text_engine_font_family(&rt.text_engine, family_id)
		if found && family != nil {
			_, role_loaded = text_engine_font_face(&rt.text_engine, family.regular)
		}
	} else {
		_, role_loaded = text_engine_font(&rt.text_engine, node.font)
	}
	if !role_loaded {
		if node.text_run_valid {
			text_run_destroy(&node.text_run)
			node.text_run_valid = false
			node.text_run_handle_generation = 0
		}
		return false
	}
	requested_width := max_width
	font_weight := effective_font_weight(node.text_style.font_weight)
	slant := node.text_style.slant
	requested_size := text_style_requested_size(node.text_style, node.style_environment)
	style_hash := text_run_style_hash(node.text_style_spans[:], family_id, slant)
	if requested_width < 0 {
		// For auto-width text, the parent layout pass owns the real wrapping
		// constraint. Once that pass has produced a valid run, do not rebuild it
		// here with the temporary unconstrained value on every root wake.
		if !force_unbounded && node.style.width <= 0 && node.text_run_valid &&
			node.text_run.size == requested_size &&
			text_run_font_generation_matches(&node.text_run, &rt.text_engine) &&
			!text_run_fallback_refresh_needed(&node.text_run, &rt.text_engine) &&
			node.text_run.font_weight == font_weight &&
			node.text_run.style_hash == style_hash &&
			node.text_run.overflow == text_overflow {
			return false
		}
		requested_width = 0
		if node.style.width > 0 { requested_width = node.style.width }
	}
	if node.text_run_valid &&
		node.text_run.size == requested_size &&
		text_run_font_generation_matches(&node.text_run, &rt.text_engine) &&
		!text_run_fallback_refresh_needed(&node.text_run, &rt.text_engine) &&
		node.text_run.max_width == requested_width &&
		node.text_run.font_weight == font_weight &&
		node.text_run.style_hash == style_hash &&
		node.text_run.overflow == text_overflow {
		return false
	}
	if node.text_run_valid {
		text_run_destroy(&node.text_run)
		node.text_run_valid = false
		node.text_run_handle_generation = 0
	}
	run, built := text_run_build_with_overflow(
		&rt.text_engine, text_value, requested_size, requested_width,
		rt.persistent_allocator, rt.scratch_allocator,
		node.font, font_weight, text_overflow, editable=node.kind == .Text_Field,
		text_style_spans=node.text_style_spans[:],
		family_id=family_id,
		slant=slant,
	)
	if built {
		node.text_run = run
		node.text_run_valid = true
		node.text_run_generation += 1
		node.text_run_handle_generation = paint_next_resource_generation(rt)
		return true
	}
	return false
}

runa_cache_size :: proc(engine: ^Text_Engine) -> int {
	if !engine.font_loaded && !engine.monospace_font_loaded { return 0 }
	return runa.cache_size(&engine.cache)
}

// These are the text abstraction's editing boundaries. The runtime stores
// byte offsets because strings are byte-addressed, but callers cannot create
// a caret inside an extended grapheme cluster.
grapheme_floor_boundary :: proc(value: string, byte_index: int) -> int {
	if byte_index <= 0 { return 0 }
	if byte_index >= len(value) { return len(value) }
	last := 0
	it := runa.grapheme_iter_make(value)
	for {
		lo, hi, ok := runa.grapheme_iter_next(&it)
		if !ok { break }
		if byte_index < hi { return lo }
		last = hi
	}
	return last
}

grapheme_ceil_boundary :: proc(value: string, byte_index: int) -> int {
	if byte_index <= 0 { return 0 }
	if byte_index >= len(value) { return len(value) }
	it := runa.grapheme_iter_make(value)
	for {
		lo, hi, ok := runa.grapheme_iter_next(&it)
		if !ok { break }
		if byte_index <= lo { return lo }
		if byte_index < hi { return hi }
	}
	return len(value)
}

text_position_normalize :: proc(run: ^Text_Run, position: Text_Position) -> Text_Position {
	if run == nil { return Text_Position{} }
	byte := position.byte
	if byte < 0 { byte = 0 }
	if byte > len(run.value) { byte = len(run.value) }
	return Text_Position{grapheme_floor_boundary(run.value, byte), position.affinity}
}

text_run_line_for_byte :: proc(run: ^Text_Run, position: Text_Position) -> int {
	if run == nil || len(run.lines) == 0 { return -1 }
	normalized := text_position_normalize(run, position)
	for line, i in run.lines {
		if normalized.byte < line.byte_end { return i }
		if normalized.byte == line.byte_end {
			if normalized.affinity == .Trailing || i == len(run.lines)-1 { return i }
			if normalized.byte < run.lines[i+1].byte_end { return i+1 }
			return i
		}
	}
	return len(run.lines)-1
}

text_run_line_for_y :: proc(run: ^Text_Run, y: f32) -> int {
	if run == nil || len(run.lines) == 0 { return -1 }
	for line, i in run.lines {
		if y < line.y + line.height { return i }
	}
	return len(run.lines)-1
}

text_glyph_boundary_x :: proc(glyph: Text_Glyph, byte: int) -> f32 {
	start, end := glyph.cluster_start, glyph.cluster_end
	if end <= start || byte <= start {
		if glyph.level % 2 == 1 { return glyph.x + glyph.x_advance }
		return glyph.x
	}
	if byte >= end {
		if glyph.level % 2 == 1 { return glyph.x }
		return glyph.x + glyph.x_advance
	}
	ratio := f32(byte-start) / f32(end-start)
	if glyph.level % 2 == 1 { ratio = 1-ratio }
	return glyph.x + glyph.x_advance*ratio
}

// append_text_caret_point keeps the first point given for each position. seen
// holds the affinities already added for each byte of the run's text.
append_text_caret_point :: proc(points: ^[dynamic]Text_Caret_Point, seen: []bit_set[Text_Affinity; u8], point: Text_Caret_Point) {
	known := &seen[point.position.byte]
	if point.position.affinity in known^ { return }
	known^ += {point.position.affinity}
	append(points, point)
}

append_glyph_caret_points :: proc(run: ^Text_Run, line_index: int, glyph: Text_Glyph, points: ^[dynamic]Text_Caret_Point, seen: []bit_set[Text_Affinity; u8]) {
	start, end := glyph.cluster_start, glyph.cluster_end
	if start < 0 { start = 0 }
	if end > len(run.value) { end = len(run.value) }
	if end < start { end = start }
	if start == end {
		append_text_caret_point(points, seen, Text_Caret_Point{Text_Position{start, .Leading}, line_index, glyph.x})
		append_text_caret_point(points, seen, Text_Caret_Point{Text_Position{start, .Trailing}, line_index, glyph.x})
		return
	}
	append_text_caret_point(points, seen, Text_Caret_Point{
		Text_Position{start, .Leading},
		line_index,
		text_glyph_boundary_x(glyph, start),
	})

	// Use grapheme boundaries inside a shaping cluster as caret candidates.
	// When a ligature has one visual glyph for several graphemes, the internal
	// positions use deterministic interpolation across that glyph's advance.
	it := runa.grapheme_iter_make(run.value[start:end])
	for {
		_, local_end, ok := runa.grapheme_iter_next(&it)
		if !ok { break }
		byte := start + local_end
		x := text_glyph_boundary_x(glyph, byte)
		if byte == start {
			append_text_caret_point(points, seen, Text_Caret_Point{Text_Position{byte, .Leading}, line_index, x})
		} else if byte == end {
			append_text_caret_point(points, seen, Text_Caret_Point{Text_Position{byte, .Trailing}, line_index, x})
		} else {
			append_text_caret_point(points, seen, Text_Caret_Point{Text_Position{byte, .Leading}, line_index, x})
			append_text_caret_point(points, seen, Text_Caret_Point{Text_Position{byte, .Trailing}, line_index, x})
		}
	}
}

text_run_line_caret_points :: proc(run: ^Text_Run, line_index: int, points: ^[dynamic]Text_Caret_Point) {
	if run == nil || line_index < 0 || line_index >= len(run.lines) { return }
	line := run.lines[line_index]
	seen := make([]bit_set[Text_Affinity; u8], len(run.value)+1, points.allocator)
	defer delete(seen, points.allocator)
	for i := line.glyph_start; i < line.glyph_end; i += 1 {
		append_glyph_caret_points(run, line_index, run.glyphs[i], points, seen)
	}
	// Glyph-derived points carry bidi-aware edges. Add line endpoints only as
	// fallbacks for empty lines or source boundaries not represented by a glyph.
	append_text_caret_point(points, seen, Text_Caret_Point{Text_Position{line.byte_start, .Leading}, line_index, line.x})
	append_text_caret_point(points, seen, Text_Caret_Point{Text_Position{line.byte_end, .Trailing}, line_index, line.width})
}

text_run_position_x :: proc(run: ^Text_Run, line_index: int, position: Text_Position, scratch_allocator := context.temp_allocator) -> (x: f32, found: bool) {
	if run == nil || line_index < 0 || line_index >= len(run.lines) { return }
	points := make([dynamic]Text_Caret_Point, 0, 32, scratch_allocator)
	text_run_line_caret_points(run, line_index, &points)
	normalized := text_position_normalize(run, position)
	for point in points {
		if point.position == normalized {
			return point.x, true
		}
	}
	// A line can contain a hard break with no drawable glyph. Its source byte
	// range still has a deterministic caret at the line origin.
	line := run.lines[line_index]
	if normalized.byte <= line.byte_start { return line.x, true }
	if normalized.byte >= line.byte_end { return line.width, true }
	return line.x, false
}

text_run_caret_geometry :: proc(run: ^Text_Run, position: Text_Position, scratch_allocator := context.temp_allocator) -> Text_Caret_Geometry {
	if run == nil || len(run.lines) == 0 { return Text_Caret_Geometry{} }
	normalized := text_position_normalize(run, position)
	line_index := text_run_line_for_byte(run, normalized)
	x, found := text_run_position_x(run, line_index, normalized, scratch_allocator)
	if !found { return Text_Caret_Geometry{} }
	line := run.lines[line_index]
	return Text_Caret_Geometry{
		position=normalized,
		line_index=line_index,
		rect=Rect{x, line.y, 1, line.height},
		valid=true,
	}
}

text_run_hit_test :: proc(run: ^Text_Run, x, y: f32, scratch_allocator := context.temp_allocator) -> Text_Position {
	if run == nil || len(run.lines) == 0 { return Text_Position{} }
	line_index := text_run_line_for_y(run, y)
	points := make([dynamic]Text_Caret_Point, 0, 32, scratch_allocator)
	text_run_line_caret_points(run, line_index, &points)
	if len(points) == 0 { return Text_Position{run.lines[line_index].byte_start, .Leading} }
	best := points[0]
	distance := best.x-x
	if distance < 0 { distance = -distance }
	for point in points[1:] {
		candidate := point.x-x
		if candidate < 0 { candidate = -candidate }
		if candidate < distance {
			best = point
			distance = candidate
		}
	}
	return text_position_normalize(run, best.position)
}

text_run_extreme_caret_point :: proc(points: []Text_Caret_Point, want_min: bool) -> (point: Text_Caret_Point, found: bool) {
	if len(points) == 0 { return }
	point = points[0]
	found = true
	for candidate in points[1:] {
		if (want_min && candidate.x < point.x) || (!want_min && candidate.x > point.x) {
			point = candidate
		}
	}
	return
}

text_run_selection_rects :: proc(
	run: ^Text_Run,
	start, end: Text_Position,
	allocator := context.allocator,
	scratch_allocator := context.temp_allocator,
	single_line_background_height: f32 = 0,
) -> [dynamic]Text_Selection_Rect {
	result := make([dynamic]Text_Selection_Rect, 0, 4, allocator)
	if run == nil || len(run.lines) == 0 { return result }
	normalized_start := text_position_normalize(run, start)
	normalized_end := text_position_normalize(run, end)
	low, high := normalized_start.byte, normalized_end.byte
	if low > high { low, high = high, low }
	if low == high { return result }
	for line, line_index in run.lines {
		if high <= line.byte_start || low >= line.byte_end { continue }
		line_start := text_max_int(low, line.byte_start)
		line_end := text_min_int(high, line.byte_end)
		left: f32 = line.x
		right := line.width
		if line_start > line.byte_start {
			left, _ = text_run_position_x(run, line_index, Text_Position{line_start, .Leading}, scratch_allocator)
		}
		if line_end < line.byte_end {
			right, _ = text_run_position_x(run, line_index, Text_Position{line_end, .Trailing}, scratch_allocator)
		}
		if right < left { left, right = right, left }
		if right > left {
			rect := Rect{left, line.y, right-left, line.height}
			if len(run.lines) == 1 && single_line_background_height > rect.h {
				rect.y = 0
				rect.h = single_line_background_height
			}
			append(&result, Text_Selection_Rect{line_index, rect})
		}
	}
	return result
}

text_move_logical :: proc(value: string, position: Text_Position, delta: int) -> Text_Position {
	normalized := Text_Position{grapheme_floor_boundary(value, position.byte), position.affinity}
	if delta == 0 { return normalized }
	byte := normalized.byte
	steps := delta
	if steps < 0 {
		for steps < 0 {
			byte = grapheme_floor_boundary(value, byte-1)
			steps += 1
		}
	} else {
		for steps > 0 {
			byte = grapheme_ceil_boundary(value, byte+1)
			steps -= 1
		}
	}
	return Text_Position{grapheme_floor_boundary(value, byte), .Leading}
}

text_word_range :: struct {
	start, end: int,
}

// text_word_ranges uses Runa's UAX #29 word iterator rather than code-point
// heuristics. Runa emits separator runs as ranges too, which lets command
// movement skip punctuation and whitespace while retaining Unicode behavior.
text_word_ranges :: proc(value: string, scratch_allocator := context.temp_allocator) -> [dynamic]text_word_range {
	ranges := make([dynamic]text_word_range, 0, 16, scratch_allocator)
	it := runa.word_iter_make(value)
	for {
		start, end, ok := runa.word_iter_next(&it)
		if !ok { break }
		append(&ranges, text_word_range{start, end})
	}
	return ranges
}

// Runa intentionally returns every UAX word segment, including whitespace
// and punctuation. Those non-word segments are separators for editor-style
// Ctrl+arrow semantics. The ASCII test covers the host keyboard vocabulary;
// non-ASCII segments remain word-like so scripts, combining text, and emoji
// are never split by a byte-level shortcut.
text_word_range_is_separator :: proc(value: string, range: text_word_range) -> bool {
	if range.end <= range.start { return true }
	for i := range.start; i < range.end; {
		r, size := utf8.decode_rune_in_string(value[i:])
		if size <= 0 { return true }
		if unicode.is_letter(r) || unicode.is_digit(r) || unicode.is_combining(r) || r == '_' {
			return false
		}
		if !unicode.is_space(r) && !unicode.is_punct(r) && r >= 0x80 && !unicode.is_control(r) {
			// Keep non-ASCII symbols (notably emoji) as navigable word
			// units; Runa's grapheme iterator still protects their extent.
			return false
		}
		i += size
	}
	return true
}

text_move_word :: proc(value: string, position: Text_Position, delta: int, scratch_allocator := context.temp_allocator) -> Text_Position {
	normalized := Text_Position{grapheme_floor_boundary(value, position.byte), position.affinity}
	if delta == 0 || len(value) == 0 { return normalized }
	ranges := text_word_ranges(value, scratch_allocator)
	byte := normalized.byte
	steps := delta
	for steps < 0 {
		if byte <= 0 { break }
		candidate := -1
		for range, i in ranges {
			if byte <= range.start { break }
			candidate = i
			if byte <= range.end { break }
		}
		if candidate < 0 { byte = 0; break }
		// Ctrl/Option-Left lands at the beginning of the current word when
		// the caret is inside it or at its trailing edge. At a word's
		// leading edge, it skips separators and lands at the prior word.
		if byte == ranges[candidate].start { candidate -= 1 }
		for candidate >= 0 && text_word_range_is_separator(value, ranges[candidate]) {
			candidate -= 1
		}
		byte = 0 if candidate < 0 else ranges[candidate].start
		steps += 1
	}
	for steps > 0 {
		if byte >= len(value) { break }
		candidate := -1
		for range, i in ranges {
			if byte < range.end {
				candidate = i
				break
			}
		}
		if candidate < 0 { byte = len(value); break }
		// Ctrl/Option-Right lands at the beginning of the next word. Skip
		// the current word (or the separator containing the caret), then
		// skip all separator ranges before the next word.
		if !text_word_range_is_separator(value, ranges[candidate]) {
			candidate += 1
		}
		for candidate < len(ranges) && text_word_range_is_separator(value, ranges[candidate]) {
			candidate += 1
		}
		byte = len(value) if candidate >= len(ranges) else ranges[candidate].start
		steps -= 1
	}
	return Text_Position{grapheme_floor_boundary(value, byte), .Leading}
}

text_run_move_visual :: proc(run: ^Text_Run, position: Text_Position, direction: int, scratch_allocator := context.temp_allocator) -> Text_Position {
	if run == nil || direction == 0 || len(run.lines) == 0 { return text_position_normalize(run, position) }
	normalized := text_position_normalize(run, position)
	line_index := text_run_line_for_byte(run, normalized)
	points := make([dynamic]Text_Caret_Point, 0, 32, scratch_allocator)
	text_run_line_caret_points(run, line_index, &points)
	origin_x, found := text_run_position_x(run, line_index, normalized, scratch_allocator)
	if !found || len(points) == 0 { return normalized }
	chosen := normalized
	chosen_x := origin_x
	has_choice := false
	for point in points {
		if point.position == normalized { continue }
		if direction < 0 && point.x < origin_x-0.001 {
			if !has_choice || point.x > chosen_x {
				chosen, chosen_x, has_choice = point.position, point.x, true
			}
		} else if direction > 0 && point.x > origin_x+0.001 {
			if !has_choice || point.x < chosen_x {
				chosen, chosen_x, has_choice = point.position, point.x, true
			}
		}
	}
	if has_choice { return text_position_normalize(run, chosen) }
	if direction < 0 && line_index > 0 {
		previous := make([dynamic]Text_Caret_Point, 0, 32, scratch_allocator)
		text_run_line_caret_points(run, line_index-1, &previous)
		if point, ok := text_run_extreme_caret_point(previous[:], false); ok { return point.position }
	} else if direction > 0 && line_index+1 < len(run.lines) {
		next := make([dynamic]Text_Caret_Point, 0, 32, scratch_allocator)
		text_run_line_caret_points(run, line_index+1, &next)
		if point, ok := text_run_extreme_caret_point(next[:], true); ok { return point.position }
	}
	return normalized
}

text_layout :: proc(engine: ^Text_Engine, value: string, size: f32, max_width: f32 = 0, scratch_allocator := context.temp_allocator, font_role := Font_Role.UI, font_weight: f32 = FONT_WEIGHT_REGULAR) -> (width, height: f32, glyphs: int, ok: bool) {
	font_source := Text_Font_Source.Primary
	font_stack_storage := text_engine_font_stack(engine, font_role, scratch_allocator)
	if len(font_stack_storage) == 0 || size <= 0 { return }
	font := font_stack_storage[0]
	resolved_font_weight := text_engine_resolve_font_weight(engine, font_role, font_source, false, font_weight)
	_ = text_engine_apply_font_weight(font, text_engine_weight_axis(engine, font_role, font_source), resolved_font_weight)
	for candidate in font_stack_storage[1:] {
		candidate_weight := text_engine_resolve_font_weight_for_font(engine, font_role, candidate, font_weight)
		_ = text_engine_apply_font_weight(candidate, text_engine_role_weight_axis_for_font(engine, font_role, candidate), candidate_weight)
	}
	defer {
		for candidate in font_stack_storage { runa.font_reset_variations(candidate) }
	}
	stack := runa.Font_Stack(font_stack_storage)
	opts := runa.Paragraph_Opts{fonts=stack, size=size, direction=.Auto, align=.Start, max_width=max_width}
	normalized_value, source_spans := text_normalize_controls(value, scratch_allocator)
	defer { delete(source_spans) }
	previous_temp_allocator := context.temp_allocator
	context.temp_allocator = scratch_allocator
	lines, err := runa.layout_paragraph(normalized_value, opts, &engine.cache, allocator=engine.allocator)
	context.temp_allocator = previous_temp_allocator
	if err != .None { return }
	defer {
		for i := 0; i < len(lines); i += 1 { runa.line_destroy(&lines[i], engine.allocator) }
		delete(lines, engine.allocator)
	}
	for line in lines {
		line_width := line.width
		pen_x: f32 = 0
		for glyph in line.glyphs {
			advance := glyph.x_advance
			span := text_source_span_at(source_spans[:], int(glyph.cluster), len(value))
			if span.kind == .Tab { advance = text_tab_advance(pen_x, glyph.x_advance) }
			pen_x += advance
		}
		if pen_x > line_width { line_width = pen_x }
		if line_width > width { width = line_width }
		height += line.height
		glyphs += len(line.glyphs)
	}
	ok = true
	return
}

text_shape :: proc(engine: ^Text_Engine, value: string, changed: bool, scratch_allocator := context.temp_allocator) {
	if !engine.font_loaded {
		if engine.available {
			if changed { engine.shaped_runs += 1 } else { engine.cache_hits += 1 }
		}
		return
	}
	_, _, _, ok := text_layout(engine, value, 16, scratch_allocator=scratch_allocator)
	if !ok { return }
	if changed { engine.shaped_runs += 1 } else { engine.cache_hits += 1 }
}
