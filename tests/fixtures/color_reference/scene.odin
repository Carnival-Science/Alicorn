// The colors a renderer must put on screen, as one retained scene that the
// SDL_GPU and WebGPU readback tests share.
//
// Expected values are written out as the 8-bit codes a person would read with a
// color picker. None is computed from Alicorn's own color procedures.
package color_reference

import alicorn "../../../runtime"
import theme "../../../theme"
import "core:fmt"

SIZE :: 128
BAND_HEIGHT :: 14

// One code of rounding is allowed: 50% of 255 is 127.5, and GPUs differ on it.
TOLERANCE :: 1

Band :: enum {
	Literal,
	Theme_File,
	Default_Theme,
	Half_White_Over_Black,
	Fully_Transparent,
	Image,
	Gradient_Middle,
	Translucent_Theme_File,
}

@(rodata)
expected := [Band][3]u8{
	.Literal                = {0xC3, 0x93, 0x5B},
	.Theme_File             = {0xC3, 0x93, 0x5B},
	.Default_Theme          = {0x0E, 0x11, 0x17},
	.Half_White_Over_Black  = {0x80, 0x80, 0x80},
	.Fully_Transparent      = {0xC3, 0x93, 0x5B},
	.Image                  = {0xC3, 0x93, 0x5B},
	.Gradient_Middle        = {0x80, 0x80, 0x80},
	// #4E7696 at 82% over black.
	.Translucent_Theme_File = {0x40, 0x61, 0x7B},
}

// The same color as the literal, as a theme author writes it.
THEME_JSON :: `{"schema":1,"contract":"0.2","extends":"alicorn.base","tokens":{
	"app.brass":{"$type":"color","$value":{"colorSpace":"srgb","components":[0.764705882,0.576470588,0.356862745]}},
	"app.wash":{"$type":"color","$value":{"colorSpace":"srgb","components":[0.305882353,0.462745098,0.588235294],"alpha":0.82}},
	"app.black":{"$type":"color","$value":{"colorSpace":"srgb","components":[0,0,0]}},
	"app.white":{"$type":"color","$value":{"colorSpace":"srgb","components":[1,1,1]}}
},"roles":{"core":{"accent":"{app.brass}","selection":"{app.wash}","surface":"{app.black}","text":"{app.white}"}}}`

// A one-pixel QOI image of the same color.
@(rodata)
brass_qoi := [27]u8{
	'q', 'o', 'i', 'f', 0, 0, 0, 1, 0, 0, 0, 1, 4, 0,
	0xFF, 0xC3, 0x93, 0x5B, 0xFF,
	0, 0, 0, 0, 0, 0, 0, 1,
}

build :: proc(rt: ^alicorn.Runtime) -> bool {
	registered := theme.theme_json_register(rt, THEME_JSON, "color-reference.json")
	defer theme.theme_json_register_result_destroy(&registered)
	if registered.theme_id == 0 { return false }
	image, image_error := alicorn.image_load_bytes(rt, brass_qoi[:])
	if image_error != .None { return false }

	alicorn.invalidate_root(rt, "color reference scene")
	ui, active := alicorn.begin_frame(rt)
	if !active { return false }
	alicorn.container_begin(&ui, .Root, key="root",
		style=alicorn.layout_style(.Column, width=SIZE, height=SIZE, align=.Start), color={0, 0, 0, 1})
	brass := alicorn.color_rgb(0xC3935B)
	for kind in Band {
		role := alicorn.Style_Color_Role.Window_Background
		fill := alicorn.NO_BACKGROUND_COLOR
		gradient := alicorn.SURFACE_GRADIENT_DISABLED
		environment := alicorn.Style_Environment{theme=registered.theme_id}
		switch kind {
		case .Literal, .Fully_Transparent: fill = brass
		case .Theme_File:                  role = .Accent
		case .Translucent_Theme_File:      role = .Selection
		case .Default_Theme:               environment.theme = alicorn.DEFAULT_STYLE_THEME_ID
		case .Half_White_Over_Black:       fill = {1, 1, 1, 0.5}
		case .Gradient_Middle:
			role = .Surface
			gradient = alicorn.surface_gradient_to(alicorn.surface_core_color_role(.Text), .Horizontal)
		case .Image:
			_ = alicorn.image(&ui, image, key="image", style=alicorn.layout_style(width=SIZE, height=BAND_HEIGHT))
			continue
		}
		scope := alicorn.style_environment_push(&ui, environment)
		alicorn.surface_begin(&ui, alicorn.surface_core_color_role(role), key=fmt.tprint(kind),
			style=alicorn.layout_style(.Column, width=SIZE, height=BAND_HEIGHT), fill=fill, gradient=gradient)
		if kind == .Fully_Transparent {
			alicorn.surface_begin(&ui, alicorn.surface_core_color_role(.Surface), key="clear",
				style=alicorn.layout_style(.Column, width=SIZE, height=BAND_HEIGHT), fill={1, 0, 0, 0})
			alicorn.surface_end(&ui)
		}
		alicorn.surface_end(&ui)
		alicorn.style_environment_pop(&ui, scope)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return true
}

// check_pixels compares the middle of every band of an RGBA8 readback taken at
// scale 1, and prints what differs.
check_pixels :: proc(backend: string, pixels: []u8, stride: int) -> (failed: int) {
	for want, kind in expected {
		offset := (int(kind)*BAND_HEIGHT + BAND_HEIGHT/2)*stride + SIZE/2*4
		got := [3]u8{pixels[offset], pixels[offset+1], pixels[offset+2]}
		ok := true
		for channel in 0..<3 {
			if abs(int(got[channel])-int(want[channel])) > TOLERANCE { ok = false }
		}
		if !ok { failed += 1 }
		fmt.printfln("color_reference %s %v got #%02X%02X%02X expected #%02X%02X%02X %s", backend, kind,
			got.r, got.g, got.b, want.r, want.g, want.b, "ok" if ok else "FAIL")
	}
	return
}
