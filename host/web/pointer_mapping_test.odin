#+build !js

package web_host

import "core:testing"
import alicorn "alicorn:runtime"

@(test)
test_browser_pointer_buttons_include_back_and_forward :: proc(t: ^testing.T) {
	cases := [6]struct { dom, expected: int }{
		{0, alicorn.POINTER_BUTTON_PRIMARY},
		{1, alicorn.POINTER_BUTTON_MIDDLE},
		{2, alicorn.POINTER_BUTTON_SECONDARY},
		{3, alicorn.POINTER_BUTTON_BACK},
		{4, alicorn.POINTER_BUTTON_FORWARD},
		{5, 0},
	}
	for c in cases {
		testing.expect(t, browser_pointer_button_from_mouse(c.dom) == c.expected,
			"a DOM mouse-button index should map to the documented Alicorn pointer button")
	}
	testing.expect(t, browser_pointer_button_from_mouse(3) == alicorn.POINTER_BUTTON_BACK &&
		browser_pointer_button_from_mouse(4) == alicorn.POINTER_BUTTON_FORWARD,
		"browser auxclick buttons 3/4 must surface as back/forward, not as primary-like clicks")
}

@(test)
test_browser_click_sequence_counts_and_resets :: proc(t: ^testing.T) {
	sequence: Browser_Click_Sequence
	primary := alicorn.POINTER_BUTTON_PRIMARY
	testing.expect_value(t, browser_click_sequence_press(&sequence, primary, 10, 10, 1.0), 1)
	testing.expect_value(t, browser_click_sequence_press(&sequence, primary, 12, 11, 1.2), 2)
	testing.expect_value(t, browser_click_sequence_press(&sequence, primary, 12, 11, 1.4), 3)
	testing.expect_value(t, browser_click_sequence_press(&sequence, primary, 12, 11, 1.6), 3)
	testing.expect_value(t, browser_click_sequence_press(&sequence, primary, 12, 11, 2.5), 1) // too late
	testing.expect_value(t, browser_click_sequence_press(&sequence, primary, 40, 11, 2.6), 1) // too far
	testing.expect_value(t, browser_click_sequence_press(&sequence, alicorn.POINTER_BUTTON_SECONDARY, 40, 11, 2.7), 1)
	_ = browser_click_sequence_press(&sequence, primary, 40, 11, 3.0)
	browser_click_sequence_move(&sequence, 90, 11) // drag selection
	testing.expect_value(t, browser_click_sequence_press(&sequence, primary, 40, 11, 3.1), 1)
}
