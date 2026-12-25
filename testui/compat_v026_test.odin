package testui

// The v0.2.6 spellings still compile and still answer as they did.

import "core:testing"
import alicorn "alicorn:runtime"

// Imported packages are compiled with their test files, so without this an
// application that captures itself would be warned about these on every build.
when ODIN_TEST {
@(test)
test_v026_color_and_menu_spellings_still_work :: proc(t: ^testing.T) {
	black, white := alicorn.Color{0, 0, 0, 1}, alicorn.Color{1, 1, 1, 1}
	testing.expect_value(t, alicorn.style_color_mix(black, white, 0.5), alicorn.color_mix(black, white, 0.5))
	testing.expect_value(t, alicorn.style_color_luminance(white), alicorn.color_luminance(white))
	faint := alicorn.Color{0, 0, 0, 0.1}
	testing.expect_value(t, alicorn.style_color_contrast_ratio(faint, white), alicorn.color_contrast_ratio(black, white))
	testing.expect_value(t, alicorn.menu_shortcut_label({key='S', modifiers={.Primary}}), "Ctrl+S")
}
}
