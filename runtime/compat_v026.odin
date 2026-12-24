package alicorn

// Spellings from v0.2.6, kept for one release so an upgrade compiles before its
// call sites move. They are planned for removal in v0.2.8. See
// docs/migrations/v0.2.7.md.

@(deprecated="use color_mix")
style_color_mix :: proc(from, to: Color, amount: f32) -> Color {
	return color_mix(from, to, amount)
}

@(deprecated="use color_luminance")
style_color_luminance :: proc(color: Color) -> f32 {
	return color_luminance(color)
}

// Like v0.2.6, this ignores the foreground's alpha. color_contrast_ratio counts
// it, so the two differ for a translucent foreground.
@(deprecated="use color_contrast_ratio")
style_color_contrast_ratio :: proc(foreground, background: Color) -> f32 {
	opaque := foreground
	opaque.a = 1
	return color_contrast_ratio(opaque, background)
}
