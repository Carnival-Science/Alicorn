package web_host

import alicorn "alicorn:runtime"

// browser_appearance_observation decodes the preferences webgpu_ui_host.js
// reports. color_scheme is 0 unknown, 1 light, 2 dark. Bit n of known and values
// is Accessibility_Appearance_Field(n); a field the browser does not support is
// absent from known. text_scale is the browser's default text size relative to
// 16 CSS pixels, or 0 when it could not be measured.
browser_appearance_observation :: proc(
	color_scheme, known, values: u32,
	text_scale: f32,
) -> (observation: alicorn.Accessibility_Appearance_Observation) {
	switch color_scheme {
	case 1: observation.color_scheme = .Light
	case 2: observation.color_scheme = .Dark
	}
	for field in alicorn.Accessibility_Appearance_Field {
		if known & (1 << u32(field)) == 0 { continue }
		observation.known += {field}
		on := values & (1 << u32(field)) != 0
		switch field {
		case .Increased_Contrast: observation.preferences.increased_contrast = on
		case .Reduce_Motion: observation.preferences.reduce_motion = on
		case .Reduce_Transparency: observation.preferences.reduce_transparency = on
		case .Differentiate_Without_Color: observation.preferences.differentiate_without_color = on
		}
	}
	if text_scale > 0 {
		observation.text_scale = text_scale
		observation.text_scale_known = true
	}
	return
}
