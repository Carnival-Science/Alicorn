package main

// Browser fixture for the preferences host/web reports (#310). The page has no
// preference script. tools/test_web_appearance.js changes real browser settings
// and reads what the application saw from the accessibility tree.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

App :: struct {
	light:       alicorn.Style_Theme_ID,
	initialized: alicorn.Color_Scheme,
	first:       alicorn.Color_Scheme,
	renders:     int,
}

app: App

initialize :: proc(state: ^App, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	state.initialized = alicorn.system_color_scheme(rt)
	light := alicorn.DEFAULT_STYLE_THEME
	light.colors[int(alicorn.Style_Color_Role.Window_Background)] = ui.rgb(0xF6F4EF)
	light.colors[int(alicorn.Style_Color_Role.Surface)] = ui.rgb(0xFFFFFF)
	light.colors[int(alicorn.Style_Color_Role.Text)] = ui.rgb(0x1C1B19)
	state.light = alicorn.style_theme_register(rt, light)
}

render :: proc(state: ^App, ctx: ^ui.UI) {
	state.renders += 1
	scheme := ui.system_color_scheme(ctx)
	if state.renders == 1 { state.first = scheme }
	theme := state.light if scheme == .Light else alicorn.DEFAULT_STYLE_THEME_ID
	scope := alicorn.style_environment_push(ctx, {theme=theme})
	defer alicorn.style_environment_pop(ctx, scope)

	preferences := ui.accessibility_preferences(ctx)
	observed := alicorn.style_root_accessibility_observation_get(ctx.runtime)
	if ui.panel(ctx, grow=1, padding=20, gap=10) {
		ui.text(ctx, fmt.tprintf("scheme=[%v]", scheme))
		ui.text(ctx, fmt.tprintf("initialized=[%v]", state.initialized))
		ui.text(ctx, fmt.tprintf("first=[%v]", state.first))
		ui.text(ctx, fmt.tprintf("contrast=[%v]", preferences.increased_contrast))
		ui.text(ctx, fmt.tprintf("motion=[%v]", preferences.reduce_motion))
		ui.text(ctx, fmt.tprintf("transparency=[%v]", preferences.reduce_transparency))
		ui.text(ctx, fmt.tprintf("known=[%d]", transmute(u8)observed.known))
		ui.text(ctx, fmt.tprintf("scale=[%.2f]", alicorn.style_environment_snapshot(ctx.runtime).text_scale))
		ui.text(ctx, fmt.tprintf("renders=[%d]", state.renders))
	}
}

main :: proc() {
	ui.run(
		&app,
		ui.Program(App){
			render=render, on_initialize=initialize,
		},
		title="Alicorn appearance fixture",
	)
}
