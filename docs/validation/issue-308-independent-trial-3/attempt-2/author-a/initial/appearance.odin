package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Alicorn's default theme is dark. Register a light one and choose between them
// from the user's setting. The same code runs on native and in the browser, and a
// change describes the application again. Text size, contrast and reduced motion
// need no code here: the host applies them.
appearance_initialize :: proc(state: ^App, rt: ^alicorn.Runtime) {
	light := alicorn.DEFAULT_STYLE_THEME
	light.colors = {
		ui.rgb(0xECE8DF), // Window_Background
		ui.rgb(0xFBF9F4), // Surface
		ui.rgb(0xEFEBE2), // Subtle_Surface
		ui.rgb(0xFFFFFF), // Editor_Background
		ui.rgb(0x252420), // Text
		ui.rgb(0x625E55), // Muted_Text
		ui.rgb(0x2F6690), // Accent
		ui.rgb(0x28587D), // Accent_Hover
		ui.rgb(0x214A69), // Accent_Pressed
		ui.rgb(0xFFFFFF), // Accent_Text
		ui.rgb(0xBFD9EC), // Selection
		ui.rgb(0x1B5E8C), // Focus
		ui.rgb(0x1B5E8C), // Semantic_Focus
		ui.rgb(0x8B8577), // Border
		ui.rgb(0xA3302B), // Danger
		ui.rgb(0x2C6E55), // Success
		ui.rgb(0xEFEBE2), // Scrollbar_Track
		ui.rgb(0x8B8577), // Scrollbar_Thumb
	}
	state.light_theme = alicorn.style_theme_register(rt, light)
}

appearance_theme :: proc(state: ^App, ctx: ^ui.UI) -> alicorn.Style_Theme_ID {
	if ui.system_color_scheme(ctx) == .Light && state.light_theme != 0 { return state.light_theme }
	return alicorn.DEFAULT_STYLE_THEME_ID
}

appearance_push :: proc(state: ^App, ctx: ^ui.UI) -> alicorn.Style_Environment_Scope {
	return alicorn.style_environment_push(ctx, {theme=appearance_theme(state, ctx)})
}

// Keep fixed-height controls and archive rows readable when their glyphs grow.
control_height :: proc(ctx: ^ui.UI, base: f32) -> f32 {
	observation := alicorn.style_root_accessibility_observation_get(ctx.runtime)
	return base*max(1, observation.text_scale)
}
