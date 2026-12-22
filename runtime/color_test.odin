#+build !js
package alicorn

import "core:testing"

@(test)
test_color_constructors_agree :: proc(t: ^testing.T) {
	brass := color_rgb(0xC3935B)
	testing.expect_value(t, color_rgba8(195, 147, 91), brass)
	testing.expect_value(t, color_to_rgba8(brass), [4]u8{195, 147, 91, 255})
	testing.expect_value(t, color_to_rgba8(color_rgba8(1, 2, 3, 128)), [4]u8{1, 2, 3, 128})
	testing.expect_value(t, color_to_rgba8({-1, 2, 0.5, 1}), [4]u8{0, 255, 128, 255})
	// Every 8-bit code survives the trip through float channels.
	for code in 0..<256 {
		value := u8(code)
		if color_to_rgba8(color_rgba8(value, value, value, value)) != ([4]u8{value, value, value, value}) {
			testing.expectf(t, false, "code %d did not round-trip", code)
		}
	}
}

@(test)
test_color_linear_conversion_uses_the_srgb_curve_and_leaves_alpha_alone :: proc(t: ^testing.T) {
	middle := color_to_linear({0.5, 0.02, 1, 0.5})
	testing.expect(t, abs(middle.r-0.21404114) < 0.000001, "0.5 encoded is about 21% light")
	testing.expect(t, abs(middle.g-0.02/12.92) < 0.000001, "the curve is straight near black")
	testing.expect(t, middle.b == 1 && middle.a == 0.5, "white and alpha must not change")
	for code in 0..<256 {
		value := u8(code)
		if color_to_rgba8(color_from_linear(color_to_linear(color_rgba8(value, value, value)))).r != value {
			testing.expectf(t, false, "code %d changed in linear light and back", code)
		}
	}
}

@(test)
test_color_over_matches_source_over_blending :: proc(t: ^testing.T) {
	black, white := Color{0, 0, 0, 1}, Color{1, 1, 1, 1}
	testing.expect_value(t, color_over({1, 1, 1, 0.5}, black), Color{0.5, 0.5, 0.5, 1})
	testing.expect_value(t, color_over({1, 0, 0, 0}, white), white)
	testing.expect_value(t, color_over(white, {1, 0, 0, 0}), white)
	testing.expect_value(t, color_over({1, 0, 0, 0}, {0, 1, 0, 0}), Color{})
}

@(test)
test_color_contrast_counts_transparency :: proc(t: ^testing.T) {
	black, white := Color{0, 0, 0, 1}, Color{1, 1, 1, 1}
	testing.expect(t, abs(color_contrast_ratio(black, white)-21) < 0.001, "black on white is 21:1")
	testing.expect(t, abs(color_contrast_ratio(white, black)-21) < 0.001, "contrast does not depend on order")
	testing.expect_value(t, color_contrast_ratio(white, white), 1)
	// WebAIM's worked example: #767676 is the lightest grey that passes 4.5:1.
	testing.expect(t, abs(color_contrast_ratio(color_rgb(0x767676), white)-4.54) < 0.01, "#767676 on white is 4.54:1")
	faint := color_contrast_ratio({0, 0, 0, 0.1}, white)
	testing.expect(t, faint > 1 && faint < 1.3, "10% black on white must not count as black")
	testing.expect(t, color_is_dark(color_rgb(0x0E1117)) && !color_is_dark(color_rgb(0xC3935B)), "dark means white reads better")
}
