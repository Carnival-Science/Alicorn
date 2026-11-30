// Optional deterministic Unicode color-emoji fallback. Applications opt in by
// importing alicorn:emoji and calling load_twemoji_fallback from their Runtime
// initialization callback. Keeping the embedded font in this separate package
// prevents default Alicorn hosts from carrying its binary or runtime memory.
package alicorn_emoji

import alicorn "../runtime"

TWEMOJI_VERSION :: "17.0.3"
TWEMOJI_FONT_SHA256 :: "1a04f7bd9bd74434797e61b48b6e00f07740dd98458d9d6f8927a039bc17688c"
TWEMOJI_FONT_DATA :: #load("../assets/fonts/emoji/Twemoji-17.0.3.ttf")

// load_twemoji_fallback registers the bundled Twemoji face ahead of existing
// fallbacks for UI and monospace text. The font file and parsed face are shared
// by both roles through Runtime's deduplicating registry. The operation is
// safe to repeat and may run before or after a host installs its default fonts.
// The input Unicode strings remain unchanged; this only supplies glyphs.
load_twemoji_fallback :: proc(rt: ^alicorn.Runtime) -> bool {
	if rt == nil { return false }
	file := alicorn.font_file_load_bytes(rt, TWEMOJI_FONT_DATA)
	if file == 0 { return false }
	face_id := alicorn.font_face_load(rt, file, 0)
	if face_id == 0 { return false }

	roles: [2]alicorn.Font_Role = {.UI, .Monospace}
	for role in roles {
		if alicorn.font_face_has_fallback(rt, role, face_id) { continue }
		if !alicorn.font_face_add_fallback(rt, role, face_id, prepend=true) { return false }
	}
	return alicorn.font_face_has_fallback(rt, .UI, face_id) &&
		alicorn.font_face_has_fallback(rt, .Monospace, face_id)
}
