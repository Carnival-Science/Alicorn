package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

LIGHT_WINDOW :: 0xF1ECE4
DARK_WINDOW :: 0x1E1C19

initialize :: proc(state: ^App, rt: ^alicorn.Runtime) {
	apply_text_scale(state, rt)
	Role :: alicorn.Style_Color_Role
	light := alicorn.DEFAULT_STYLE_THEME
	light.colors[int(Role.Window_Background)] = ui.rgb(LIGHT_WINDOW)
	light.colors[int(Role.Surface)] = ui.rgb(0xFFFCF6)
	light.colors[int(Role.Subtle_Surface)] = ui.rgb(0xF3EDE2)
	light.colors[int(Role.Editor_Background)] = ui.rgb(0xFAF5EC)
	light.colors[int(Role.Text)] = ui.rgb(0x29241E)
	light.colors[int(Role.Muted_Text)] = ui.rgb(0x605950)
	light.colors[int(Role.Border)] = ui.rgb(0xB8AB9D)
	light.colors[int(Role.Scrollbar_Track)] = light.colors[int(Role.Subtle_Surface)]
	light.colors[int(Role.Scrollbar_Thumb)] = ui.rgb(0x807367)
	light.colors[int(Role.Accent)] = ui.rgb(0x356458)
	light.colors[int(Role.Accent_Hover)] = ui.rgb(0x407669)
	light.colors[int(Role.Accent_Pressed)] = ui.rgb(0x2C564B)
	light.colors[int(Role.Selection)] = ui.rgb(0xC6E0D7)
	light.colors[int(Role.Danger)] = ui.rgb(0x952E2A)
	light.colors[int(Role.Focus)] = ui.rgb(0x1A6758)
	light.colors[int(Role.Semantic_Focus)] = light.colors[int(Role.Focus)]
	state.themes[0] = alicorn.style_theme_register(rt, light)

	dark := alicorn.DEFAULT_STYLE_THEME
	dark.colors[int(Role.Window_Background)] = ui.rgb(DARK_WINDOW)
	dark.colors[int(Role.Surface)] = ui.rgb(0x2B2824)
	dark.colors[int(Role.Subtle_Surface)] = ui.rgb(0x35302A)
	dark.colors[int(Role.Editor_Background)] = ui.rgb(0x22201C)
	dark.colors[int(Role.Text)] = ui.rgb(0xF4EDE2)
	dark.colors[int(Role.Muted_Text)] = ui.rgb(0xC4B7A9)
	dark.colors[int(Role.Border)] = ui.rgb(0x675C50)
	dark.colors[int(Role.Scrollbar_Track)] = dark.colors[int(Role.Subtle_Surface)]
	dark.colors[int(Role.Scrollbar_Thumb)] = ui.rgb(0x918172)
	dark.colors[int(Role.Accent)] = ui.rgb(0x547C6E)
	dark.colors[int(Role.Accent_Hover)] = ui.rgb(0x658F81)
	dark.colors[int(Role.Accent_Pressed)] = ui.rgb(0x456C60)
	dark.colors[int(Role.Selection)] = ui.rgb(0x3B6155)
	dark.colors[int(Role.Danger)] = ui.rgb(0xF28B84)
	dark.colors[int(Role.Focus)] = ui.rgb(0xA5D8C8)
	dark.colors[int(Role.Semantic_Focus)] = dark.colors[int(Role.Focus)]
	state.themes[1] = alicorn.style_theme_register(rt, dark)
}

window_color :: proc(state: ^App) -> alicorn.Color {
	return ui.rgb(DARK_WINDOW if state.dark else LIGHT_WINDOW)
}

use_appearance :: proc(state: ^App, ctx: ^ui.UI) -> alicorn.Style_Environment_Scope {
	return alicorn.style_environment_push(ctx, {theme=state.themes[int(state.dark)]})
}

apply_text_scale :: proc(state: ^App, rt: ^alicorn.Runtime) {
	if state.text_scale > 0 {
		_ = alicorn.style_root_accessibility_observation_set(rt,
			{text_scale=state.text_scale, text_scale_known=true})
	}
}
