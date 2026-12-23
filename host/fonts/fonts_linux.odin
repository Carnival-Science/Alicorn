#+build linux

package alicorn_host_fonts

import "core:c"
import "core:dynlib"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"

Fontconfig_Symbols :: struct {
	init:                  proc "c" () -> int `dynlib:"FcInit"`,
	charset_create:        proc "c" () -> rawptr `dynlib:"FcCharSetCreate"`,
	charset_destroy:       proc "c" (charset: rawptr) `dynlib:"FcCharSetDestroy"`,
	charset_add_char:      proc "c" (charset: rawptr, codepoint: u32) -> int `dynlib:"FcCharSetAddChar"`,
	pattern_create:        proc "c" () -> rawptr `dynlib:"FcPatternCreate"`,
	pattern_destroy:       proc "c" (pattern: rawptr) `dynlib:"FcPatternDestroy"`,
	pattern_add_string:    proc "c" (pattern: rawptr, object, value: cstring) -> int `dynlib:"FcPatternAddString"`,
	pattern_add_charset:   proc "c" (pattern: rawptr, object: cstring, charset: rawptr) -> int `dynlib:"FcPatternAddCharSet"`,
	config_substitute:     proc "c" (config, pattern: rawptr, kind: int) -> int `dynlib:"FcConfigSubstitute"`,
	default_substitute:    proc "c" (pattern: rawptr) `dynlib:"FcDefaultSubstitute"`,
	font_match:            proc "c" (config, pattern: rawptr, result: ^int) -> rawptr `dynlib:"FcFontMatch"`,
	pattern_get_string:    proc "c" (pattern: rawptr, object: cstring, index: int, value: ^cstring) -> int `dynlib:"FcPatternGetString"`,
	pattern_get_integer:   proc "c" (pattern: rawptr, object: cstring, index: c.int, value: ^c.int) -> c.int `dynlib:"FcPatternGetInteger"`,
	_handle:               dynlib.Library,
}

fontconfig_symbols: Fontconfig_Symbols
fontconfig_initialized: bool

fontconfig_initialize :: proc() -> bool {
	if fontconfig_initialized {
		return fontconfig_symbols._handle != nil && fontconfig_symbols.init != nil &&
			fontconfig_symbols.charset_create != nil && fontconfig_symbols.charset_destroy != nil &&
			fontconfig_symbols.charset_add_char != nil && fontconfig_symbols.pattern_create != nil &&
			fontconfig_symbols.pattern_destroy != nil && fontconfig_symbols.pattern_add_string != nil &&
			fontconfig_symbols.pattern_add_charset != nil && fontconfig_symbols.config_substitute != nil &&
			fontconfig_symbols.default_substitute != nil && fontconfig_symbols.font_match != nil &&
			fontconfig_symbols.pattern_get_string != nil && fontconfig_symbols.pattern_get_integer != nil
	}
	fontconfig_initialized = true

	for library_path in ([?]string{"libfontconfig.so.1", "libfontconfig.so"}) {
		count, loaded := dynlib.initialize_symbols(&fontconfig_symbols, library_path, "", "_handle")
		if !loaded || count < 13 {
			if fontconfig_symbols._handle != nil {
				_ = dynlib.unload_library(fontconfig_symbols._handle)
				fontconfig_symbols = {}
			}
			continue
		}
		if fontconfig_symbols.init() == 0 { return false }
		return true
	}
	return false
}

fontconfig_match_with_library :: proc(family, language: cstring, codepoints: []rune, allocator: mem.Allocator) -> (file: string, face_index: int) {
	pattern := fontconfig_symbols.pattern_create()
	if pattern == nil { return }
	defer fontconfig_symbols.pattern_destroy(pattern)
	charset := fontconfig_symbols.charset_create()
	if charset == nil { return }
	defer fontconfig_symbols.charset_destroy(charset)

	if fontconfig_symbols.pattern_add_string(pattern, "family", family) == 0 { return }
	if language != nil && fontconfig_symbols.pattern_add_string(pattern, "lang", language) == 0 { return }
	for codepoint in codepoints {
		if fontconfig_symbols.charset_add_char(charset, u32(codepoint)) == 0 { return }
	}
	if fontconfig_symbols.pattern_add_charset(pattern, "charset", charset) == 0 { return }
	if fontconfig_symbols.config_substitute(nil, pattern, 0) == 0 { return }
	fontconfig_symbols.default_substitute(pattern)

	result: int
	match := fontconfig_symbols.font_match(nil, pattern, &result)
	if match == nil || result != 0 {
		if match != nil { fontconfig_symbols.pattern_destroy(match) }
		return
	}
	defer fontconfig_symbols.pattern_destroy(match)
	path: cstring
	if fontconfig_symbols.pattern_get_string(match, "file", 0, &path) != 0 || path == nil { return }
	resolved, err := strings.clone(string(path), allocator)
	if err != nil || resolved == "" || !os.exists(resolved) {
		if len(resolved) > 0 { delete(resolved, allocator) }
		return
	}
	index: c.int
	if fontconfig_symbols.pattern_get_integer(match, "index", 0, &index) != 0 { index = 0 }
	// The high bits select a variable instance; the low bits are the face.
	return resolved, int(index) & 0xFFFF
}

fontconfig_match_with_command :: proc(family, language: cstring, codepoints: []rune, allocator: mem.Allocator) -> (file: string, face_index: int) {
	// NixOS may expose Fontconfig through fc-match's own store RPATH without
	// putting libfontconfig.so on the host executable's loader path.
	query_builder, builder_err := strings.builder_make(allocator=allocator)
	if builder_err != nil { return }
	defer strings.builder_destroy(&query_builder)
	strings.write_string(&query_builder, string(family))
	if language != nil {
		strings.write_string(&query_builder, ":lang=")
		strings.write_string(&query_builder, string(language))
	}
	strings.write_string(&query_builder, ":charset=")
	for codepoint, index in codepoints {
		if index > 0 { strings.write_byte(&query_builder, ' ') }
		strings.write_uint(&query_builder, uint(codepoint), 16)
	}
	query := strings.to_string(query_builder)
	command := [?]string{"fc-match", "-f", "%{index}\n%{file}", query}
	state, stdout, stderr, err := os.process_exec(
		os.Process_Desc{command=command[:]},
		allocator,
	)
	defer delete(stdout, allocator)
	defer delete(stderr, allocator)
	if err != nil || !state.success { return }
	output := string(stdout)
	newline := strings.index_byte(output, '\n')
	if newline < 0 { return }
	index, _ := strconv.parse_int(output[:newline])
	path := strings.trim_space(output[newline+1:])
	if path == "" || !os.exists(path) { return }
	resolved, clone_err := strings.clone(path, allocator)
	if clone_err != nil { return }
	return resolved, index & 0xFFFF
}

// fontconfig_match returns the best installed face for a family, language and
// set of codepoints. The returned path is owned by allocator.
fontconfig_match :: proc(family, language: cstring, codepoints: []rune, allocator: mem.Allocator) -> (file: string, face_index: int) {
	if len(codepoints) == 0 { return }
	if fontconfig_initialize() {
		file, face_index = fontconfig_match_with_library(family, language, codepoints, allocator)
		if file != "" { return }
	}
	return fontconfig_match_with_command(family, language, codepoints, allocator)
}

fontconfig_find_font :: proc(family: cstring, codepoints: []rune, allocator := context.allocator) -> string {
	path, _ := fontconfig_match(family, nil, codepoints, allocator)
	return path
}

linux_find_fallback :: proc(query: Fallback_Query, allocator: mem.Allocator) -> (path: string, face_index: int) {
	return fontconfig_match(query.family, query.language, query.codepoints, allocator)
}

linux_preferred_languages :: proc(allocator := context.allocator) -> []string {
	languages := make([dynamic]string, 0, 4, allocator)
	for name in ([?]string{"LC_ALL", "LC_CTYPE", "LANG"}) {
		if value, found := os.lookup_env(name, allocator); found {
			if value != "" { append(&languages, value) } else { delete(value, allocator) }
		}
	}
	return languages[:]
}

// Fontconfig is queried only when text first needs a face, after this returns, so
// every query's codepoints are static data.
linux_fallback_candidates :: proc(list: ^[dynamic]Fallback_Candidate, languages: []string) {
	append(list,
		Fallback_Candidate{rank=0, roles={.UI}, general=true, find=linux_find_fallback,
			query={family="sans-serif", codepoints=LINUX_ARROW_SAMPLE[:]}},
		Fallback_Candidate{rank=0, roles={.Monospace}, general=true, find=linux_find_fallback,
			query={family="monospace", codepoints=LINUX_ARROW_SAMPLE[:]}},
	)
	rank := u8(1)
	for script in fallback_cjk_order(languages) {
		candidate := Fallback_Candidate{rank=rank, roles={.UI, .Monospace}, leads_cjk=rank == 1,
			find=linux_find_fallback, serves=FALLBACK_HAN_RANGES[:]}
		switch script {
		case .Japanese:
			candidate.query = {family="sans-serif", language="ja", codepoints=LINUX_JAPANESE_SAMPLE[:]}
		case .Simplified_Chinese:
			candidate.query = {family="sans-serif", language="zh-cn", codepoints=LINUX_SIMPLIFIED_SAMPLE[:]}
		case .Traditional_Chinese:
			candidate.query = {family="sans-serif", language="zh-tw", codepoints=LINUX_TRADITIONAL_SAMPLE[:]}
		case .Korean:
			candidate.query = {family="sans-serif", language="ko", codepoints=LINUX_KOREAN_SAMPLE[:]}
			candidate.serves = FALLBACK_KOREAN_RANGES[:]
		}
		append(list, candidate)
		rank += 1
	}
	append(list, Fallback_Candidate{rank=rank, roles={.UI, .Monospace}, find=linux_find_fallback,
		serves=FALLBACK_ARABIC_RANGES[:],
		query={family="sans-serif", language="ar", codepoints=LINUX_ARABIC_SAMPLE[:]}})
	// Only COLR and outline faces can be drawn. A CBDT face fails to load and the
	// next family is tried.
	for family, index in ([?]cstring{"emoji", "Twemoji Mozilla", "Noto Emoji", "Symbola"}) {
		append(list, Fallback_Candidate{rank=rank+1+u8(index), roles={.UI, .Monospace}, color=index < 2,
			find=linux_find_fallback, serves=FALLBACK_SYMBOL_RANGES[:],
			query={family=family, codepoints=LINUX_EMOJI_SAMPLE[:]}})
	}
}

@(private, rodata)
LINUX_ARROW_SAMPLE := [?]rune{'↑', '↓', '→', '←', '×', '—'}
@(private, rodata)
LINUX_JAPANESE_SAMPLE := [?]rune{'あ'}
@(private, rodata)
LINUX_SIMPLIFIED_SAMPLE := [?]rune{'简'}
@(private, rodata)
LINUX_TRADITIONAL_SAMPLE := [?]rune{'體'}
@(private, rodata)
LINUX_KOREAN_SAMPLE := [?]rune{'한'}
@(private, rodata)
LINUX_ARABIC_SAMPLE := [?]rune{'س'}
@(private, rodata)
LINUX_EMOJI_SAMPLE := [?]rune{'😀'}
