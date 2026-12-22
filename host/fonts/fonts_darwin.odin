#+build darwin

// macOS fallback faces. They are fixed system files rather than a CoreText
// query, so the list costs nothing until text needs a face.
//
// PingFang stores its outlines in a format the shaper cannot read, and Apple
// Color Emoji is a bitmap font larger than the registry accepts, so neither is
// listed. Chinese uses Hiragino Sans GB; color emoji is available through
// alicorn:emoji. Together these faces stay within the registry's byte limit.
package alicorn_host_fonts

import CF "core:sys/darwin/CoreFoundation"

DARWIN_JAPANESE_FONT :: "/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc"
DARWIN_CHINESE_FONT  :: "/System/Library/Fonts/Hiragino Sans GB.ttc"
DARWIN_KOREAN_FONT   :: "/System/Library/Fonts/Supplemental/AppleGothic.ttf"
DARWIN_ARABIC_FONT   :: "/System/Library/Fonts/SFArabic.ttf"

// darwin_preferred_languages returns the user's languages in preference order.
darwin_preferred_languages :: proc(allocator := context.temp_allocator) -> []string {
	array := CF.LocaleCopyPreferredLanguages()
	if array == nil { return nil }
	defer CF.Release(CF.TypeRef(array))
	count := int(CF.ArrayGetCount(array))
	languages := make([dynamic]string, 0, count, allocator)
	for i in 0..<count {
		value := (CF.StringRef)(CF.ArrayGetValueAtIndex(array, CF.Index(i)))
		if value == nil { continue }
		if language, ok := CF.StringCopyToOdinString(value, allocator); ok { append(&languages, language) }
	}
	return languages[:]
}

darwin_fallback_candidates :: proc(list: ^[dynamic]Fallback_Candidate, languages: []string) {
	append(list,
		Fallback_Candidate{rank=0, roles={.UI}, general=true, path=ui_fallback_font_path()},
		Fallback_Candidate{rank=0, roles={.Monospace}, general=true, path=monospace_fallback_font_path()},
	)
	rank := u8(1)
	chinese_listed := false
	for script in fallback_cjk_order(languages) {
		path := DARWIN_JAPANESE_FONT
		serves := FALLBACK_HAN_RANGES[:]
		switch script {
		case .Japanese:
		case .Simplified_Chinese, .Traditional_Chinese:
			// One face serves both.
			if chinese_listed { continue }
			chinese_listed = true
			path = DARWIN_CHINESE_FONT
		case .Korean:
			path = DARWIN_KOREAN_FONT
			serves = FALLBACK_KOREAN_RANGES[:]
		}
		append(list, Fallback_Candidate{
			rank=rank, roles={.UI, .Monospace}, leads_cjk=rank == 1, path=path, serves=serves,
		})
		rank += 1
	}
	append(list, Fallback_Candidate{
		rank=rank, roles={.UI, .Monospace}, path=DARWIN_ARABIC_FONT, serves=FALLBACK_ARABIC_RANGES[:],
	})
}
