package alicorn

import "core:math"

// Color is what every Alicorn API, theme, and renderer exchanges: sRGB-encoded
// red, green and blue in [0,1], with straight (not premultiplied) alpha.
//
// The channels are the numbers a designer reads in Figma or CSS, divided by
// 255. They reach the screen unchanged, and mixing, gradients, transparency and
// blur all work on them as they are, the way CSS and design tools do by default.
// Only luminance needs light rather than code values; it decodes for itself.
// Alpha is a plain fraction and never has a transfer function applied.
Color :: struct {
	r, g, b, a: f32,
}

// Linear_Color holds linear-light sRGB channels, for math that models light.
// It is a separate type so that one cannot be painted by mistake: convert back
// with color_from_linear first.
Linear_Color :: struct {
	r, g, b, a: f32,
}

// color_rgb reads 0xRRGGBB as an opaque color.
color_rgb :: proc "contextless" (hex: u32) -> Color {
	return color_rgba8(u8(hex >> 16), u8(hex >> 8), u8(hex))
}

// color_rgba8 reads 8-bit channels, opaque unless alpha is given.
color_rgba8 :: proc "contextless" (r, g, b: u8, a: u8 = 255) -> Color {
	return Color{f32(r)/255, f32(g)/255, f32(b)/255, f32(a)/255}
}

// color_to_rgba8 rounds to the nearest 8-bit code, as an 8-bit target does.
color_to_rgba8 :: proc "contextless" (color: Color) -> [4]u8 {
	channel :: proc "contextless" (value: f32) -> u8 {
		return u8(clamp(value, 0, 1)*255 + 0.5)
	}
	return {channel(color.r), channel(color.g), channel(color.b), channel(color.a)}
}

color_to_linear :: proc "contextless" (color: Color) -> Linear_Color {
	return Linear_Color{
		srgb_channel_to_linear(color.r),
		srgb_channel_to_linear(color.g),
		srgb_channel_to_linear(color.b),
		color.a,
	}
}

color_from_linear :: proc "contextless" (color: Linear_Color) -> Color {
	return Color{
		srgb_channel_from_linear(color.r),
		srgb_channel_from_linear(color.g),
		srgb_channel_from_linear(color.b),
		color.a,
	}
}

srgb_channel_to_linear :: proc "contextless" (encoded: f32) -> f32 {
	value := clamp(encoded, 0, 1)
	if value <= 0.04045 { return value / 12.92 }
	return f32(math.pow((f64(value) + 0.055) / 1.055, 2.4))
}

srgb_channel_from_linear :: proc "contextless" (linear: f32) -> f32 {
	value := clamp(linear, 0, 1)
	if value <= 0.0031308 { return value * 12.92 }
	return f32(1.055*math.pow(f64(value), 1.0/2.4) - 0.055)
}

// color_mix moves every channel, alpha included, by amount from one color to
// the other.
color_mix :: proc "contextless" (from, to: Color, amount: f32) -> Color {
	mix := clamp(amount, 0, 1)
	if mix == 0 { return from }
	if mix == 1 { return to }
	return Color{
		from.r + (to.r-from.r)*mix,
		from.g + (to.g-from.g)*mix,
		from.b + (to.b-from.b)*mix,
		from.a + (to.a-from.a)*mix,
	}
}

// color_over is the color seen when foreground is painted on background. It
// matches the renderers' source-over blending.
color_over :: proc "contextless" (foreground, background: Color) -> Color {
	under := background.a * (1-foreground.a)
	alpha := foreground.a + under
	if alpha <= 0 { return {} }
	return Color{
		(foreground.r*foreground.a + background.r*under) / alpha,
		(foreground.g*foreground.a + background.g*under) / alpha,
		(foreground.b*foreground.a + background.b*under) / alpha,
		alpha,
	}
}

// color_luminance is WCAG relative luminance: 0 for black, 1 for white. It
// ignores alpha; flatten a translucent color with color_over first.
color_luminance :: proc "contextless" (color: Color) -> f32 {
	linear := color_to_linear(color)
	return 0.2126*linear.r + 0.7152*linear.g + 0.0722*linear.b
}

// color_contrast_ratio is the WCAG contrast, from 1 to 21, of foreground as it
// appears on an opaque background. A translucent foreground is flattened onto
// the background first, so its alpha counts.
color_contrast_ratio :: proc "contextless" (foreground, background: Color) -> f32 {
	seen := foreground
	if seen.a < 1 { seen = color_over(foreground, background) }
	first := color_luminance(seen)
	second := color_luminance(background)
	return (max(first, second) + 0.05) / (min(first, second) + 0.05)
}

// color_is_dark reports whether white reads better than black on this color.
color_is_dark :: proc "contextless" (color: Color) -> bool {
	return color_contrast_ratio(Color{1, 1, 1, 1}, color) > color_contrast_ratio(Color{0, 0, 0, 1}, color)
}
