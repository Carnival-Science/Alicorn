#+build !js

package web_host

import "core:testing"
import alicorn "alicorn:runtime"

@(test)
test_browser_appearance_keeps_unsupported_preferences_unknown :: proc(t: ^testing.T) {
	// Contrast supported and off, motion supported and on; a stray value bit for
	// an unsupported field must not become a preference.
	observed := browser_appearance_observation(2, 0b0011, 0b0110, 1.25)
	testing.expect_value(t, observed.color_scheme, alicorn.Color_Scheme.Dark)
	testing.expect_value(t, observed.known, alicorn.Accessibility_Appearance_Known_Fields{.Increased_Contrast, .Reduce_Motion})
	testing.expect_value(t, observed.preferences, alicorn.Accessibility_Appearance_Preferences{reduce_motion=true})
	testing.expect(t, observed.text_scale_known && observed.text_scale == 1.25, "a measured text size is known")

	empty := browser_appearance_observation(0, 0, 0, 0)
	testing.expect_value(t, empty, alicorn.Accessibility_Appearance_Observation{})
	testing.expect_value(t, browser_appearance_observation(1, 0, 0, 0).color_scheme, alicorn.Color_Scheme.Light)
}
