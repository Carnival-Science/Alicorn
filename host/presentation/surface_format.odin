package presentation_host

import "vendor:wgpu"

// hosted_presentation_format selects the swapchain format for the hosted WebGPU
// stack from an adapter's surface capabilities.
//
// Alicorn colors are already sRGB-encoded (see docs/themes.md, "Color and length
// runtime contract"), so the target must store them unchanged. An sRGB target
// would encode them again and lighten the whole application. Both hosts
// therefore use a plain UNORM format.
//
// An adapter that offers only sRGB formats still gets a working window, with
// that lightening.
hosted_presentation_format :: proc(formats: []wgpu.TextureFormat) -> (format: wgpu.TextureFormat, ok: bool) {
	if len(formats) == 0 { return {}, false }
	fallback: wgpu.TextureFormat
	have_fallback := false
	for candidate in formats {
		#partial switch candidate {
		case .BGRA8Unorm, .RGBA8Unorm:
			return candidate, true
		case .BGRA8UnormSrgb, .RGBA8UnormSrgb:
			if !have_fallback {
				fallback = candidate
				have_fallback = true
			}
		case:
		}
	}
	if have_fallback { return fallback, true }
	return formats[0], true
}
