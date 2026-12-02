package main

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

FILTER_NAMESPACE :: u64(0x45564E5446494C54)

Filter_Option :: struct {
	key:      u64,
	label:    string,
	events:   int,
	disabled: bool,
}

Filter_Value :: struct {
	key:     u64,
	checked: bool,
}

Filter_State :: struct {
	values: [4]Filter_Value,
}

Filter_Recipe :: struct {
	panel_fill: alicorn.Color,
	panel_radius: f32,
	padding: f32,
	row_height: f32,
	text_scale: f32,
	theme: alicorn.Style_Theme_ID,
}

App :: struct {
	options: [4]Filter_Option,
	state: Filter_State,
	order: [4]int,
	recipe: Filter_Recipe,
}

filter_id :: proc(instance, key: u64) -> alicorn.Semantic_ID {
	if instance == 0 || instance > 0xffffffff || key == 0 || key > 0xffffffff { return {} }
	return alicorn.Semantic_ID{namespace=FILTER_NAMESPACE, value=(instance << 32) | key}
}

filter_group_id :: proc(instance: u64) -> alicorn.Semantic_ID {
	if instance == 0 || instance > 0xffffffff { return {} }
	return alicorn.Semantic_ID{namespace=FILTER_NAMESPACE, value=instance << 32}
}

filter_value :: proc(state: ^Filter_State, key: u64) -> ^Filter_Value {
	for value, index in state.values {
		if value.key == key { return &state.values[index] }
	}
	return nil
}

filter_checked_count :: proc(state: ^Filter_State) -> int {
	count := 0
	for value in state.values { if value.checked { count += 1 } }
	return count
}

recipe_default :: proc(theme: alicorn.Style_Theme_ID) -> Filter_Recipe {
	return Filter_Recipe{
		panel_fill=alicorn.Color{0.99, 0.985, 0.96, 1},
		panel_radius=9,
		padding=8,
		row_height=36,
		text_scale=1,
		theme=theme,
	}
}

app_default :: proc() -> App {
	return App{
		options={
			{key=11, label="Open", events=12},
			{key=22, label="Warnings", events=3},
			{key=33, label="Failures", events=2},
			{key=44, label="Trace", events=0, disabled=true},
		},
		state=Filter_State{values={
			{key=11, checked=true}, {key=22}, {key=33, checked=true}, {key=44},
		}},
		order={0, 1, 2, 3},
		recipe=recipe_default(0),
	}
}

initialize :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app_initialize(cast(^App)data, rt)
}

app_initialize :: proc(app: ^App, rt: ^alicorn.Runtime) {
	theme := alicorn.DEFAULT_STYLE_THEME
	theme.colors[alicorn.Style_Color_Role.Window_Background] = alicorn.Color{0.91, 0.92, 0.89, 1}
	theme.colors[alicorn.Style_Color_Role.Surface] = alicorn.Color{0.99, 0.985, 0.96, 1}
	theme.colors[alicorn.Style_Color_Role.Subtle_Surface] = alicorn.Color{0.94, 0.95, 0.92, 1}
	theme.colors[alicorn.Style_Color_Role.Editor_Background] = alicorn.Color{0.99, 0.985, 0.96, 1}
	theme.colors[alicorn.Style_Color_Role.Text] = alicorn.Color{0.12, 0.15, 0.14, 1}
	theme.colors[alicorn.Style_Color_Role.Muted_Text] = alicorn.Color{0.37, 0.42, 0.39, 1}
	theme.colors[alicorn.Style_Color_Role.Accent] = alicorn.Color{0.17, 0.39, 0.34, 1}
	theme.colors[alicorn.Style_Color_Role.Accent_Hover] = alicorn.Color{0.12, 0.31, 0.27, 1}
	theme.colors[alicorn.Style_Color_Role.Accent_Pressed] = alicorn.Color{0.08, 0.24, 0.21, 1}
	theme.colors[alicorn.Style_Color_Role.Accent_Text] = alicorn.Color{0.99, 0.985, 0.96, 1}
	theme.colors[alicorn.Style_Color_Role.Focus] = alicorn.Color{0.12, 0.36, 0.65, 1}
	theme.colors[alicorn.Style_Color_Role.Semantic_Focus] = alicorn.Color{0.08, 0.24, 0.21, 1}
	theme.colors[alicorn.Style_Color_Role.Border] = alicorn.Color{0.55, 0.61, 0.56, 1}
	theme.colors[alicorn.Style_Color_Role.Danger] = alicorn.Color{0.60, 0.20, 0.16, 1}
	theme.colors[alicorn.Style_Color_Role.Success] = alicorn.Color{0.17, 0.39, 0.34, 1}
	theme.colors[alicorn.Style_Color_Role.Scrollbar_Track] = alicorn.Color{0.91, 0.92, 0.89, 1}
	theme.colors[alicorn.Style_Color_Role.Scrollbar_Thumb] = alicorn.Color{0.37, 0.42, 0.39, 1}
	theme.checkbox_recipe.box.selected.surface_role = .Accent
	theme.checkbox_recipe.box.selected.surface_mix = 0.82
	theme.checkbox_recipe.checkmark.selected.text_role = .Accent_Text
	theme.checkbox_recipe.checkmark.selected.text_mix = 1
	theme.checkbox_recipe.focus_role = .Focus
	app.recipe.theme = alicorn.style_theme_register(rt, theme)
}

filter_bar :: proc(
	ctx: ^ui.UI,
	label: string,
	options: []Filter_Option,
	state: ^Filter_State,
	order: []int,
	recipe: Filter_Recipe,
	key: ui.UI_Key,
	instance: u64,
) -> (changed: bool) {
	if ctx == nil || state == nil || len(options) != len(order) || recipe.theme == 0 ||
		filter_group_id(instance).namespace == 0 { return }
	if ui.panel(ctx, key=key, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT,
		padding=recipe.padding, gap=3, fill=recipe.panel_fill, radius=recipe.panel_radius,
		label="event-filter-bar") {
		_ = alicorn.semantic_describe_as(ctx, filter_group_id(instance), .Group, label,
			description="Choose one or more event categories.",
			value=fmt.tprintf("%d filters checked", filter_checked_count(state)))
		for position, _ in order {
			option_index := order[position]
			if option_index < 0 || option_index >= len(options) { continue }
			option := options[option_index]
			value := filter_value(state, option.key)
			if value == nil { continue }
			if ui.row(ctx, key=ui.key_u64(option.key), width=-1, height=recipe.row_height,
				gap=8, align=.Center, label="event-filter-option") {
				row_changed := ui.checkbox(ctx, option.label, &value.checked,
					key=ui.key_u64(1), height=recipe.row_height-2, grow=1, disabled=option.disabled)
				_ = alicorn.semantic_bind(ctx, filter_id(instance, option.key))
				description := fmt.tprintf("%d events", option.events)
				if option.disabled { description = "Unavailable" }
				_ = alicorn.semantic_augment(ctx, description=description)
				ui.text(ctx, fmt.tprintf("%02d", option.events), key=ui.key_u64(2),
					size=12, color=alicorn.style_color(ctx, .Muted_Text), decorative=true)
				changed = changed || row_changed
			}
		}
	}
	return
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	environment := alicorn.Style_Environment{theme=app.recipe.theme, text_scale=app.recipe.text_scale}
	scope := alicorn.style_environment_push(ctx, environment)
	if ui.panel(ctx, key=ui.key_u64(1), grow=1, padding=16, gap=8,
		fill=alicorn.Color{0.91, 0.92, 0.89, 1}, label="event-filter-demo") {
		ui.text(ctx, "Activity", key=ui.key_u64(2), size=24, color=alicorn.Color{0.12, 0.15, 0.14, 1})
		ui.text(ctx, "Select which events appear in the timeline.", key=ui.key_u64(3),
			color=alicorn.Color{0.24, 0.27, 0.25, 1})
		_ = filter_bar(ctx, "Event filters", app.options[:], &app.state,
			app.order[:], app.recipe, ui.key_u64(4), 1)
		alicorn.surface_end(ctx)
	}
	alicorn.style_environment_pop(ctx, scope)
}

test_build :: proc(data: rawptr, rt: ^alicorn.Runtime, width, height: int, _scale: f32) -> alicorn.Node_ID {
	app := cast(^App)data
	ctx, should_build := alicorn.begin_frame(rt)
	if !should_build { return 0 }
	root := alicorn.container_begin(&ctx, .Root, key="filter-test-root",
		style=alicorn.layout_style(.Column, width=f32(width), height=f32(height)))
	render(app, &ctx)
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return root
}

main :: proc() {
	app := app_default()
	ui.run(&app, render, title="Alicorn · Event Filters", width=720, height=540,
		on_initialize=app_initialize)
}
