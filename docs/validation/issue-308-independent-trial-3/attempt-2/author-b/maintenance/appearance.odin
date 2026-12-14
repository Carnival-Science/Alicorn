package main

import rt "alicorn:runtime"
import ui "alicorn:ui"

initialize :: proc(app: ^App, runtime: ^rt.Runtime) {
	light := rt.DEFAULT_STYLE_THEME
	light.colors = {
		ui.rgb(0xEFE8DC), // Window_Background
		ui.rgb(0xFFF9EF), // Surface
		ui.rgb(0xF3E9DB), // Subtle_Surface
		ui.rgb(0xFFFCF6), // Editor_Background
		ui.rgb(0x30251D), // Text
		ui.rgb(0x675647), // Muted_Text
		ui.rgb(0x8B482D), // Accent
		ui.rgb(0x793E25), // Accent_Hover
		ui.rgb(0x66341F), // Accent_Pressed
		ui.rgb(0xFFFAF0), // Accent_Text
		ui.rgb(0xEACAB4), // Selection
		ui.rgb(0x2F6256), // Focus
		ui.rgb(0x2F6256), // Semantic_Focus
		ui.rgb(0xB1A08C), // Border
		ui.rgb(0x963729), // Danger
		ui.rgb(0x376054), // Success
		ui.rgb(0xF3E9DB), // Scrollbar_Track
		ui.rgb(0xA3927E), // Scrollbar_Thumb
	}
	dark := rt.DEFAULT_STYLE_THEME
	dark.colors = {
		ui.rgb(0x211E1B), // Window_Background
		ui.rgb(0x2C2723), // Surface
		ui.rgb(0x362E28), // Subtle_Surface
		ui.rgb(0x241F1C), // Editor_Background
		ui.rgb(0xF4E9DB), // Text
		ui.rgb(0xC1B1A1), // Muted_Text
		ui.rgb(0xE4A584), // Accent
		ui.rgb(0xF1B393), // Accent_Hover
		ui.rgb(0xCD9173), // Accent_Pressed
		ui.rgb(0x2C1C13), // Accent_Text
		ui.rgb(0x684533), // Selection
		ui.rgb(0xA5D3BE), // Focus
		ui.rgb(0xA5D3BE), // Semantic_Focus
		ui.rgb(0x756558), // Border
		ui.rgb(0xECA293), // Danger
		ui.rgb(0xA5D3BE), // Success
		ui.rgb(0x362E28), // Scrollbar_Track
		ui.rgb(0x89766A), // Scrollbar_Thumb
	}
	app.light_theme = rt.style_theme_register(runtime, light)
	app.dark_theme = rt.style_theme_register(runtime, dark)
	if app.large_text {
		observation := rt.style_root_accessibility_observation_get(runtime)
		observation.text_scale = 1.5
		observation.text_scale_known = true
		_ = rt.style_root_accessibility_observation_set(runtime, observation)
	}
}

appearance :: proc(app: ^App, ctx: ^ui.UI) -> rt.Style_Environment_Scope {
	theme := app.dark_theme if ui.system_color_scheme(ctx) == .Dark else app.light_theme
	return rt.style_environment_push(ctx, {theme=theme})
}
