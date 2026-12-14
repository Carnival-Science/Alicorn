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
import "core:os"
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

// Fallback_Candidate is one face that may be needed. A file candidate names a
// path, or a procedure that finds one on first use. A sample candidate (Windows)
// is mapped by the platform's own fallback service.
Fallback_Candidate :: struct {
	rank:          u8,
	roles:         bit_set[alicorn.Font_Role],
	general:       bool,
	preferred_han: bool,
	color:         bool,
	path:          string,
	find_path:     proc() -> string,
	sample:        string,
	locale:        string,

	status:        Fallback_Status,
	face:          alicorn.Font_Face_ID,
	// Coverage of a file candidate, kept so later clusters can be ruled out
	// without reading the file again.
	ranges:        [dynamic][2]rune,
	probed:        bool,
	// Bytes read by a probe that matched, held until the face is registered.
	data:          []u8,
	// Platform handle of a sample candidate's mapped font.
	native:        rawptr,
}

// The state holds no Runtime pointer: the engine that is shaping is passed to
// each resolution.
Fallback_State :: struct {
	allocator:  mem.Allocator,
	candidates: [dynamic]Fallback_Candidate,
}

// arm_system_fallbacks makes the runtime resolve this platform's fallback faces
// as text needs them. load_default_fonts does this; call it directly only when
// installing the primary faces another way.
arm_system_fallbacks :: proc(rt: ^alicorn.Runtime) -> bool {
	if rt == nil { return false }
	return arm_fallback_candidates(rt, platform_fallback_candidates(context.temp_allocator))
}

// arm_fallback_candidates arms per-need resolution over an explicit candidate
// list, given in rank order. The list and its strings are copied.
arm_fallback_candidates :: proc(rt: ^alicorn.Runtime, candidates: []Fallback_Candidate) -> bool {
	if rt == nil { return false }
	allocator := rt.text_engine.allocator
	state := new(Fallback_State, allocator=allocator)
	state.allocator = allocator
	state.candidates = make([dynamic]Fallback_Candidate, 0, len(candidates), allocator)
	for candidate in candidates {
		owned := candidate
		owned.path = strings.clone(candidate.path, allocator)
		owned.sample = strings.clone(candidate.sample, allocator)
		owned.locale = strings.clone(candidate.locale, allocator)
		owned.ranges = make([dynamic][2]rune, 0, 0, allocator)
		append(&state.candidates, owned)
	}
	return alicorn.text_engine_arm_system_fallback_resolver(
		&rt.text_engine, rawptr(state), resolve_system_fallback, release_system_fallbacks,
	)
}

// platform_fallback_candidates lists this platform's faces in rank order.
platform_fallback_candidates :: proc(allocator := context.temp_allocator) -> []Fallback_Candidate {
	list := make([dynamic]Fallback_Candidate, 0, 16, allocator)
	when ODIN_OS == .Windows {
		windows_fallback_candidates(&list)
	} else when ODIN_OS == .Darwin {
		append(&list,
			Fallback_Candidate{rank=0, roles={.UI}, general=true, path=ui_fallback_font_path()},
			Fallback_Candidate{rank=0, roles={.Monospace}, general=true, path=monospace_fallback_font_path()},
		)
	} else when ODIN_OS == .Linux {
		// Fontconfig is queried on first need, not during startup.
		append(&list,
			Fallback_Candidate{rank=0, roles={.UI}, general=true, find_path=ui_fallback_font_path},
			Fallback_Candidate{rank=0, roles={.Monospace}, general=true, find_path=monospace_fallback_font_path},
		)
	}
	return list[:]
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
		delete(candidate.ranges)
		delete(candidate.data, allocator)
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

@(private)
fallback_ranges_cover :: proc(ranges: [][2]rune, cluster: string) -> bool {
	for r in cluster {
		if runa.font_coverage_ignorable(r) { continue }
		_, found := slice.binary_search_by(ranges, r, proc(span: [2]rune, r: rune) -> slice.Ordering {
			if span[1] < r { return .Less }
			if span[0] > r { return .Greater }
			return .Equal
		})
		if !found { return false }
	}
	return true
}

// fallback_probe_file reads a face once to learn its coverage. The bytes are
// kept only when the face covers the cluster that prompted the probe.
@(private)
fallback_probe_file :: proc(state: ^Fallback_State, candidate: ^Fallback_Candidate, cluster: string) {
	allocator := state.allocator
	candidate.probed = true
	if candidate.path == "" && candidate.find_path != nil {
		candidate.path = strings.clone(candidate.find_path(), allocator)
	}
	data, err := os.read_entire_file_from_path(candidate.path, allocator)
	if err != nil {
		candidate.status = .Unavailable
		return
	}
	font, font_err := runa.font_load(data, allocator)
	if font_err != .None {
		delete(data, allocator)
		candidate.status = .Unavailable
		return
	}
	runa.font_cmap_ranges(&font, &candidate.ranges)
	runa.font_destroy(&font)
	slice.sort_by(candidate.ranges[:], proc(a, b: [2]rune) -> bool { return a[0] < b[0] })
	if fallback_ranges_cover(candidate.ranges[:], cluster) {
		candidate.data = data
	} else {
		delete(data, allocator)
	}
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
		when ODIN_OS == .Windows { return windows_fallback_covers(candidate, cluster) }
		else { return false }
	}
	if !candidate.probed { fallback_probe_file(state, candidate, cluster) }
	return candidate.status == .Unprobed && fallback_ranges_cover(candidate.ranges[:], cluster)
}

// fallback_load registers a candidate's face with the engine and returns the
// number of faces that joined a stack (zero or one).
@(private)
fallback_load :: proc(state: ^Fallback_State, engine: ^alicorn.Text_Engine, candidate: ^Fallback_Candidate) -> int {
	if candidate.status != .Unprobed { return 0 }
	allocator := state.allocator
	file: alicorn.Font_File_ID
	face_index := 0
	if candidate.sample != "" {
		when ODIN_OS == .Windows {
			data, index, ok := windows_fallback_bytes(candidate)
			if ok {
				file = alicorn.text_engine_font_file_load_bytes(engine, data)
				face_index = index
				delete(data, context.temp_allocator)
			}
		}
	} else {
		if candidate.data == nil {
			if candidate.path == "" && candidate.find_path != nil {
				candidate.path = strings.clone(candidate.find_path(), allocator)
			}
			data, err := os.read_entire_file_from_path(candidate.path, allocator)
			if err == nil { candidate.data = data }
		}
		if candidate.data != nil {
			file = alicorn.text_engine_font_file_load_bytes(engine, candidate.data)
			delete(candidate.data, allocator)
			candidate.data = nil
		}
	}
	face := alicorn.text_engine_font_face_load(engine, file, face_index) if file != 0 else 0
	if face == 0 {
		candidate.status = .Unavailable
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
	// An emoji-style cluster looks for a color face first, and settles for any
	// covering face only when nothing covers it at all.
	for color_only in ([2]bool{true, false}) {
		if color_only && !request.wants_color { continue }
		if !color_only && request.covered { break }
		for &candidate in state.candidates {
			if request.role not_in candidate.roles || (color_only && !candidate.color) { continue }
			if candidate.general && fallback_role_slot_filled(engine, request.role) { continue }
			if !fallback_covers(state, engine, &candidate, request.cluster) { continue }
			// Already in the stack: an earlier cluster of this run needed it.
			if candidate.status == .Loaded { return }
			han := fallback_cluster_is_han(request.cluster)
			for &first in state.candidates {
				if first.rank >= candidate.rank { break }
				wanted := (first.general && first.roles & candidate.roles != {} && fallback_general_wanted(engine, first.roles)) ||
					(han && first.preferred_han)
				if wanted { added += fallback_load(state, engine, &first) }
			}
			added += fallback_load(state, engine, &candidate)
			// A face that could not be read or parsed leaves the search open.
			if candidate.status == .Loaded { return }
		}
	}
	return
}
