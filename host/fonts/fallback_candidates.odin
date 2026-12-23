#+build !js

// Per-need platform fallback resolution.
//
// Each platform describes its fallback faces as a short, ordered list of
// candidates. Nothing is read until shaping finds a grapheme cluster that the
// loaded faces cannot satisfy; then only the first candidate that covers it is
// loaded. A candidate's position in the list is its rank in the font stack, so
// the face chosen for a shared codepoint does not depend on which text happened
// to arrive first.
//
// Two faces are loaded ahead of the one a cluster asked for, to keep that true:
// the role's general face, and, for Han text, the face with the user's
// preferred Han glyph forms.
package alicorn_host_fonts

import "core:mem"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import alicorn "../../runtime"
import runa "../../third_party/Runa"

Fallback_Status :: enum u8 {
	Unprobed,
	Loaded,
	Unavailable,
}

// Fallback_Query describes a face for a platform that looks fonts up (Fontconfig
// on Linux) instead of naming a file.
Fallback_Query :: struct {
	family:     cstring,
	language:   cstring,
	codepoints: []rune,
}

// The languages whose ideograph forms differ. A user's first one is preferred.
Fallback_CJK :: enum u8 {
	Japanese,
	Simplified_Chinese,
	Traditional_Chinese,
	Korean,
}

// The blocks each script's face is consulted for. A cluster that starts outside
// them never reads that face.
@(private, rodata)
FALLBACK_HAN_RANGES := [?][2]rune{
	{0x2460, 0x24FF}, {0x2E80, 0x2FFF}, {0x3000, 0x9FFF}, {0xF900, 0xFAFF}, {0xFE10, 0xFE1F},
	{0xFE30, 0xFE4F}, {0xFF00, 0xFFEF}, {0x1AFF0, 0x1B16F}, {0x1F200, 0x1F2FF}, {0x20000, 0x3FFFF},
}

// Korean text adds the Hangul blocks to the ideograph ones.
@(private, rodata)
FALLBACK_KOREAN_RANGES := [?][2]rune{
	{0x1100, 0x11FF}, {0x2460, 0x24FF}, {0x2E80, 0x2FFF}, {0x3000, 0x9FFF}, {0xA960, 0xA97F},
	{0xAC00, 0xD7FF}, {0xF900, 0xFAFF}, {0xFE10, 0xFE1F}, {0xFE30, 0xFE4F}, {0xFF00, 0xFFEF},
	{0x1AFF0, 0x1B16F}, {0x1F200, 0x1F2FF}, {0x20000, 0x3FFFF},
}

@(private, rodata)
FALLBACK_ARABIC_RANGES := [?][2]rune{
	{0x0600, 0x06FF}, {0x0750, 0x077F}, {0x0870, 0x08FF}, {0xFB50, 0xFDFF}, {0xFE70, 0xFEFE},
}

// A color face is also consulted for any cluster that asks for color.
@(private, rodata)
FALLBACK_SYMBOL_RANGES := [?][2]rune{{0x2000, 0x2BFF}, {0x1F000, 0x1FAFF}}

// Fallback_Candidate is one face that may be needed. A file candidate names a
// path, or a procedure that finds one on first use. A sample candidate (Windows)
// is mapped by the platform's own fallback service.
Fallback_Candidate :: struct {
	rank:          u8,
	roles:         bit_set[alicorn.Font_Role],
	general:       bool,
	preferred_han: bool,
	// Loaded ahead of any later face a Chinese, Japanese or Korean cluster needs.
	leads_cjk:     bool,
	color:         bool,
	path:          string,
	face_index:    int,
	find:          proc(query: Fallback_Query, allocator: mem.Allocator) -> (path: string, face_index: int),
	query:         Fallback_Query,
	// Blocks this face is consulted for. Empty means any cluster.
	serves:        [][2]rune,
	sample:        string,
	locale:        string,

	status:        Fallback_Status,
	face:          alicorn.Font_Face_ID,
	// Coverage of a file candidate, kept so later clusters can be ruled out
	// without reading the file again.
	ranges:        [dynamic][2]rune,
	probed:        bool,
	// The file a probe matched, held until the face is registered.
	bytes:         Font_Bytes,
	// Platform handle of a sample candidate's mapped font, or why there is none.
	native:        rawptr,
	rejection:     alicorn.Font_Rejection,
}

// The state holds no Runtime pointer: the engine that is shaping is passed to
// each resolution.
Fallback_State :: struct {
	allocator:  mem.Allocator,
	candidates: [dynamic]Fallback_Candidate,
	// Lists the candidates on the first resolution, so that whatever a platform
	// has to ask about the user's languages is not asked during startup.
	list:       proc(allocator: mem.Allocator) -> []Fallback_Candidate,
}

// arm_system_fallbacks makes the runtime resolve this platform's fallback faces
// as text needs them. load_default_fonts does this; call it directly only when
// installing the primary faces another way.
arm_system_fallbacks :: proc(rt: ^alicorn.Runtime) -> bool {
	if rt == nil { return false }
	return arm_fallback_state(rt, platform_fallback_candidates)
}

// arm_fallback_candidates arms per-need resolution over an explicit candidate
// list, given in rank order. The list and its strings are copied.
arm_fallback_candidates :: proc(rt: ^alicorn.Runtime, candidates: []Fallback_Candidate) -> bool {
	if rt == nil || !arm_fallback_state(rt, nil) { return false }
	fallback_add((^Fallback_State)(rt.text_engine.system_fallback_context), candidates)
	return true
}

@(private)
arm_fallback_state :: proc(rt: ^alicorn.Runtime, list: proc(allocator: mem.Allocator) -> []Fallback_Candidate) -> bool {
	allocator := rt.text_engine.allocator
	state := new(Fallback_State, allocator=allocator)
	state.allocator = allocator
	state.candidates = make([dynamic]Fallback_Candidate, 0, 0, allocator)
	state.list = list
	return alicorn.text_engine_arm_system_fallback_resolver(
		&rt.text_engine, rawptr(state), resolve_system_fallback, release_system_fallbacks,
	)
}

@(private)
fallback_add :: proc(state: ^Fallback_State, candidates: []Fallback_Candidate) {
	allocator := state.allocator
	reserve(&state.candidates, len(state.candidates)+len(candidates))
	for candidate in candidates {
		owned := candidate
		owned.path = strings.clone(candidate.path, allocator)
		owned.sample = strings.clone(candidate.sample, allocator)
		owned.locale = strings.clone(candidate.locale, allocator)
		owned.serves = slice.clone(candidate.serves, allocator)
		// A query is read long after the procedure that listed it has returned.
		owned.query.codepoints = slice.clone(candidate.query.codepoints, allocator)
		owned.ranges = make([dynamic][2]rune, 0, 0, allocator)
		append(&state.candidates, owned)
	}
}

@(private)
fallback_list_once :: proc(state: ^Fallback_State) {
	if state.list == nil { return }
	list := state.list
	state.list = nil
	candidates := list(state.allocator)
	defer delete(candidates, state.allocator)
	fallback_add(state, candidates)
}

// platform_fallback_candidates lists this platform's faces in rank order.
platform_fallback_candidates :: proc(allocator: mem.Allocator) -> []Fallback_Candidate {
	list := make([dynamic]Fallback_Candidate, 0, 16, allocator)
	when ODIN_OS == .Windows {
		windows_fallback_candidates(&list)
	} else when ODIN_OS == .Darwin {
		languages := darwin_preferred_languages(allocator)
		defer {
			for language in languages { delete(language, allocator) }
			delete(languages, allocator)
		}
		darwin_fallback_candidates(&list, languages)
	} else when ODIN_OS == .Linux {
		languages := linux_preferred_languages(allocator)
		defer {
			for language in languages { delete(language, allocator) }
			delete(languages, allocator)
		}
		linux_fallback_candidates(&list, languages)
	}
	return list[:]
}

// fallback_cjk_order ranks the ideograph faces for a user's language list, given
// as BCP 47 tags or POSIX locale names. Languages it names come first, in order.
fallback_cjk_order :: proc(languages: []string) -> (order: [len(Fallback_CJK)]Fallback_CJK) {
	seen: bit_set[Fallback_CJK]
	count := 0
	for tag in languages {
		script, found := fallback_cjk_language(tag)
		if !found || script in seen { continue }
		order[count] = script
		seen += {script}
		count += 1
	}
	for script in Fallback_CJK {
		if script in seen { continue }
		order[count] = script
		count += 1
	}
	return
}

@(private)
fallback_cjk_language :: proc(tag: string) -> (script: Fallback_CJK, found: bool) {
	primary := tag
	rest := ""
	if end := strings.index_any(tag, "-_."); end >= 0 {
		primary, rest = tag[:end], tag[end+1:]
	}
	switch primary {
	case "ja":
		return .Japanese, true
	case "ko":
		return .Korean, true
	case "zh":
		if strings.contains(rest, "Hans") { return .Simplified_Chinese, true }
		for marker in ([?]string{"Hant", "TW", "HK", "MO"}) {
			if strings.contains(rest, marker) { return .Traditional_Chinese, true }
		}
		return .Simplified_Chinese, true
	}
	return .Japanese, false
}

@(private)
release_system_fallbacks :: proc(ctx: rawptr) {
	state := (^Fallback_State)(ctx)
	allocator := state.allocator
	for &candidate in state.candidates {
		when ODIN_OS == .Windows { windows_fallback_release(&candidate) }
		delete(candidate.path, allocator)
		delete(candidate.sample, allocator)
		delete(candidate.locale, allocator)
		delete(candidate.serves, allocator)
		delete(candidate.query.codepoints, allocator)
		delete(candidate.ranges)
		close_font_bytes(&candidate.bytes, allocator)
	}
	delete(state.candidates)
	free(state, allocator=allocator)
}

// A general face is not wanted when the application, or an eager load, already
// filled that role's own fallback slot.
@(private)
fallback_role_slot_filled :: proc(engine: ^alicorn.Text_Engine, role: alicorn.Font_Role) -> bool {
	if engine.application_fallback_font[role] { return true }
	_, loaded := alicorn.text_engine_fallback_font(engine, role)
	return loaded
}

// A general face has nothing to do once every role it serves has its own.
@(private)
fallback_general_wanted :: proc(engine: ^alicorn.Text_Engine, roles: bit_set[alicorn.Font_Role]) -> bool {
	for role in alicorn.Font_Role {
		if role in roles && !fallback_role_slot_filled(engine, role) { return true }
	}
	return false
}

@(private)
fallback_cluster_is_han :: proc(cluster: string) -> bool {
	r, _ := utf8.decode_rune_in_string(cluster)
	switch r {
	case 0x2E80..=0x2FDF, 0x3000..=0x303F, 0x3400..=0x4DBF, 0x4E00..=0x9FFF,
	     0xF900..=0xFAFF, 0xFF00..=0xFF65, 0x20000..=0x3FFFF:
		return true
	}
	return false
}

// fallback_serves reports whether a cluster is one this face is consulted for.
@(private)
fallback_serves :: proc(candidate: ^Fallback_Candidate, cluster: string, wants_color: bool) -> bool {
	if len(candidate.serves) == 0 || (candidate.color && wants_color) { return true }
	base, _ := utf8.decode_rune_in_string(cluster)
	return fallback_in_ranges(candidate.serves, base)
}

@(private)
fallback_in_ranges :: proc(ranges: [][2]rune, r: rune) -> bool {
	_, found := slice.binary_search_by(ranges, r, proc(span: [2]rune, r: rune) -> slice.Ordering {
		if span[1] < r { return .Less }
		if span[0] > r { return .Greater }
		return .Equal
	})
	return found
}

@(private)
fallback_cluster_is_cjk :: proc(cluster: string) -> bool {
	r, _ := utf8.decode_rune_in_string(cluster)
	return fallback_in_ranges(FALLBACK_KOREAN_RANGES[:], r)
}

@(private)
fallback_ranges_cover :: proc(ranges: [][2]rune, cluster: string) -> bool {
	for r in cluster {
		if runa.font_coverage_ignorable(r) { continue }
		if !fallback_in_ranges(ranges, r) { return false }
	}
	return true
}

// fallback_find_path asks the platform where a looked-up face is, once.
@(private)
fallback_find_path :: proc(state: ^Fallback_State, candidate: ^Fallback_Candidate) {
	if candidate.path != "" || candidate.find == nil { return }
	path, face_index := candidate.find(candidate.query, state.allocator)
	candidate.path = path
	candidate.face_index = face_index
}

// fallback_probe_file opens a face once to learn its coverage. It stays open
// only when the face covers the cluster that prompted the probe.
@(private)
fallback_probe_file :: proc(state: ^Fallback_State, engine: ^alicorn.Text_Engine, candidate: ^Fallback_Candidate, cluster: string) {
	allocator := state.allocator
	candidate.probed = true
	fallback_find_path(state, candidate)
	// Two queries can find the same file. One that could not be used is not read again.
	for other in state.candidates {
		if other.status == .Unavailable && other.path == candidate.path && other.face_index == candidate.face_index {
			candidate.status = .Unavailable
			return
		}
	}
	bytes, ok := open_font_bytes(candidate.path, allocator)
	if !ok {
		fallback_reject(engine, candidate, .Unavailable)
		return
	}
	data := bytes.data
	font, font_err := runa.font_load_face(data, candidate.face_index, allocator)
	// A bitmap color face keeps placeholder outlines that would draw as boxes.
	if font_err == .None {
		inventory, _ := runa.font_color_table_inventory(data, candidate.face_index, allocator)
		if inventory.has_sbix && !inventory.has_colr {
			runa.font_destroy(&font)
			font_err = .Unsupported_Format
		}
	}
	if font_err != .None {
		close_font_bytes(&bytes, allocator)
		fallback_reject(engine, candidate, .Unsupported_Format)
		return
	}
	runa.font_cmap_ranges(&font, &candidate.ranges)
	runa.font_destroy(&font)
	slice.sort_by(candidate.ranges[:], proc(a, b: [2]rune) -> bool { return a[0] < b[0] })
	if fallback_ranges_cover(candidate.ranges[:], cluster) {
		candidate.bytes = bytes
	} else {
		close_font_bytes(&bytes, allocator)
	}
}

// An unavailable candidate is not tried again, so each is reported once.
@(private)
fallback_reject :: proc(engine: ^alicorn.Text_Engine, candidate: ^Fallback_Candidate, rejection: alicorn.Font_Rejection) {
	candidate.status = .Unavailable
	alicorn.text_engine_reject_font(engine, rejection, candidate.path if candidate.path != "" else candidate.locale)
}

@(private)
fallback_covers :: proc(
	state: ^Fallback_State,
	engine: ^alicorn.Text_Engine,
	candidate: ^Fallback_Candidate,
	cluster: string,
) -> bool {
	switch candidate.status {
	case .Unavailable:
		return false
	case .Loaded:
		face, found := alicorn.text_engine_font_face(engine, candidate.face)
		return found && runa.font_covers_grapheme(&face.font, cluster)
	case .Unprobed:
	}
	if candidate.sample != "" {
		when ODIN_OS == .Windows {
			covers := windows_fallback_covers(candidate, cluster)
			if candidate.status == .Unavailable { fallback_reject(engine, candidate, candidate.rejection) }
			return covers
		}
		else { return false }
	}
	if !candidate.probed { fallback_probe_file(state, engine, candidate, cluster) }
	return candidate.status == .Unprobed && fallback_ranges_cover(candidate.ranges[:], cluster)
}

// fallback_load registers a candidate's face with the engine and returns the
// number of faces that joined a stack (zero or one).
@(private)
fallback_load :: proc(state: ^Fallback_State, engine: ^alicorn.Text_Engine, candidate: ^Fallback_Candidate) -> int {
	if candidate.status != .Unprobed { return 0 }
	allocator := state.allocator
	file: alicorn.Font_File_ID
	face_index := candidate.face_index
	rejection := alicorn.Font_Rejection.Unavailable
	rejected := false
	if candidate.sample != "" {
		when ODIN_OS == .Windows {
			bytes, index, read_rejection, ok := windows_fallback_bytes(candidate, allocator)
			rejection = read_rejection
			if ok {
				file, rejection, rejected = register_font_bytes(engine, &bytes, allocator)
				face_index = index
			}
		}
	} else {
		if candidate.bytes.data == nil {
			fallback_find_path(state, candidate)
			bytes, ok := open_font_bytes(candidate.path, allocator)
			if ok { candidate.bytes = bytes }
		}
		if candidate.bytes.data != nil {
			file, rejection, rejected = register_font_bytes(engine, &candidate.bytes, allocator)
		}
	}
	face := alicorn.text_engine_font_face_load(engine, file, face_index) if file != 0 else 0
	if face == 0 {
		if file != 0 && !rejected {
			full := alicorn.text_engine_registered_font_face_count(engine) >= alicorn.FONT_FACE_COUNT_LIMIT
			rejection = .Registry_Full if full else .Unsupported_Format
		}
		fallback_reject(engine, candidate, rejection)
		return 0
	}
	candidate.face = face
	candidate.status = .Loaded
	added := false
	for role in candidate.roles {
		if candidate.general && fallback_role_slot_filled(engine, role) { continue }
		if alicorn.text_engine_font_face_add_platform_fallback(engine, role, face, candidate.rank) { added = true }
	}
	return 1 if added else 0
}

@(private)
resolve_system_fallback :: proc(
	ctx: rawptr,
	engine: ^alicorn.Text_Engine,
	request: alicorn.Text_System_Fallback_Request,
) -> (added: int) {
	state := (^Fallback_State)(ctx)
	fallback_list_once(state)
	// An emoji-style cluster looks for a color face first, and settles for any
	// covering face only when nothing covers it at all.
	for color_only in ([2]bool{true, false}) {
		if color_only && !request.wants_color { continue }
		if !color_only && request.covered { break }
		for &candidate in state.candidates {
			if request.role not_in candidate.roles || (color_only && !candidate.color) { continue }
			if candidate.general && fallback_role_slot_filled(engine, request.role) { continue }
			if !fallback_serves(&candidate, request.cluster, request.wants_color) { continue }
			if !fallback_covers(state, engine, &candidate, request.cluster) { continue }
			// Already in the stack: an earlier cluster of this run needed it.
			if candidate.status == .Loaded { return }
			han := fallback_cluster_is_han(request.cluster)
			cjk := fallback_cluster_is_cjk(request.cluster)
			for &first in state.candidates {
				if first.rank >= candidate.rank { break }
				wanted := (first.general && first.roles & candidate.roles != {} && fallback_general_wanted(engine, first.roles)) ||
					(han && first.preferred_han) || (cjk && first.leads_cjk)
				if !wanted { continue }
				added += fallback_load(state, engine, &first)
				// A face loaded ahead that covers the cluster draws it, so the later
				// one is not needed yet. A pan-CJK font covers Hangul this way.
				if !color_only && first.status == .Loaded && request.role in first.roles &&
				   fallback_covers(state, engine, &first, request.cluster) {
					close_font_bytes(&candidate.bytes, state.allocator)
					return
				}
			}
			added += fallback_load(state, engine, &candidate)
			// A face that could not be read or parsed leaves the search open.
			if candidate.status == .Loaded { return }
		}
	}
	return
}

// load_all_fallback_candidates reads every listed face now, arming the list first
// when the runtime is not already resolving per need.
@(private)
load_all_fallback_candidates :: proc(rt: ^alicorn.Runtime) -> (added: int) {
	engine := &rt.text_engine
	if engine.system_fallback_resolver != resolve_system_fallback && !arm_system_fallbacks(rt) { return }
	state := (^Fallback_State)(engine.system_fallback_context)
	fallback_list_once(state)
	for &candidate in state.candidates {
		if candidate.general && !fallback_general_wanted(engine, candidate.roles) { continue }
		added += fallback_load(state, engine, &candidate)
	}
	return
}
