package theme

import alicorn "alicorn:runtime"

// Kept from v0.2.6 for one release; removal is planned in v0.2.8.
@(deprecated="use alicorn.color_to_linear")
theme_json_srgb_to_linear :: proc(encoded: f64) -> f32 {
	return alicorn.color_to_linear({f32(encoded), 0, 0, 1}).r
}
