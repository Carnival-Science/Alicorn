package main

// Copyable parts shared by every page: treatment-aware panels, type roles,
// and color lookups. Each helper is an ordinary procedure over public APIs.

import "core:strings"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Gallery_Color names the namespaced extension roles registered by each
// treatment theme. Runtime-default and JSON palettes do not register them, so
// lookups fall back to a core role there.
Gallery_Color :: enum u8 {
	Panel_Top, Panel_Bottom,
	Plot, Grid, Trace, Trace_Fill,
	Meter_Low, Meter_High, Meter_Track,
	Knob_Face, Knob_Rim, Knob_Track,
	Led_On, Led_Off,
	Pad, Pad_Grid,
	Gradient_Start, Gradient_End, Arc, Ring,
}

GALLERY_COLOR_FALLBACK := [Gallery_Color]alicorn.Style_Color_Role{
	.Panel_Top = .Surface, .Panel_Bottom = .Surface,
	.Plot = .Editor_Background, .Grid = .Border, .Trace = .Accent, .Trace_Fill = .Selection,
	.Meter_Low = .Success, .Meter_High = .Accent, .Meter_Track = .Subtle_Surface,
	.Knob_Face = .Subtle_Surface, .Knob_Rim = .Border, .Knob_Track = .Subtle_Surface,
	.Led_On = .Accent, .Led_Off = .Border,
	.Pad = .Editor_Background, .Pad_Grid = .Border,
	.Gradient_Start = .Selection, .Gradient_End = .Accent, .Arc = .Accent, .Ring = .Success,
}

gallery_has_treatment_roles :: proc(app: ^App) -> bool {
	if app.preview_active { return true }
	return app.theme_choice == .Ember || app.theme_choice == .Paper || app.theme_choice == .Hardware
}

gallery_role_id :: proc(app: ^App, color: Gallery_Color) -> alicorn.Style_Extension_Color_Role_ID {
	roles := app.roles
	switch color {
	case .Panel_Top: return roles.panel_top
	case .Panel_Bottom: return roles.panel_bottom
	case .Plot: return roles.plot
	case .Grid: return roles.grid
	case .Trace: return roles.trace
	case .Trace_Fill: return roles.trace_fill
	case .Meter_Low: return roles.meter_low
	case .Meter_High: return roles.meter_high
	case .Meter_Track: return roles.meter_track
	case .Knob_Face: return roles.knob_face
	case .Knob_Rim: return roles.knob_rim
	case .Knob_Track: return roles.knob_track
	case .Led_On: return roles.led_on
	case .Led_Off: return roles.led_off
	case .Pad: return roles.pad
	case .Pad_Grid: return roles.pad_grid
	case .Gradient_Start: return roles.gradient_start
	case .Gradient_End: return roles.gradient_end
	case .Arc: return roles.arc
	case .Ring: return roles.ring
	}
	return 0
}

// gallery_role resolves a semantic surface role for the active scope.
gallery_role :: proc(app: ^App, color: Gallery_Color) -> alicorn.Semantic_Surface_Color_Role {
	if gallery_has_treatment_roles(app) {
		return alicorn.surface_extension_color_role(gallery_role_id(app, color))
	}
	return alicorn.surface_core_color_role(GALLERY_COLOR_FALLBACK[color])
}

// gallery_color returns a concrete color for retained geometry, which takes
// explicit colors rather than roles.
gallery_color :: proc(app: ^App, ctx: ^ui.UI, color: Gallery_Color) -> alicorn.Color {
	if gallery_has_treatment_roles(app) {
		palette := gallery_treatment_palette(gallery_treatment(app))
		return ui.rgb(palette.extension[int(color)])
	}
	return alicorn.style_color(ctx, GALLERY_COLOR_FALLBACK[color])
}

gallery_label_text :: proc(spec: Treatment_Spec, value: string) -> string {
	if spec.uppercase_labels { return strings.to_upper(value, context.temp_allocator) }
	return value
}

gallery_title :: proc(ctx: ^ui.UI, spec: Treatment_Spec, value: string, key: alicorn.UI_Key = alicorn.UI_Unkeyed{}) -> alicorn.Node_ID {
	return ui.text(ctx, value, key=key, size=spec.title_size,
		font=spec.title_font,
		text_style=alicorn.Text_Style{font_weight=spec.title_weight, overflow=.Ellipsis})
}

gallery_heading :: proc(ctx: ^ui.UI, spec: Treatment_Spec, value: string, key: alicorn.UI_Key = alicorn.UI_Unkeyed{}) -> alicorn.Node_ID {
	color := alicorn.style_color(ctx, .Text)
	if spec.uppercase_labels { color = alicorn.style_color(ctx, .Muted_Text) }
	return ui.text(ctx, gallery_label_text(spec, value), key=key, size=spec.heading_size,
		font=spec.label_font, color=color,
		text_style=alicorn.Text_Style{font_weight=spec.heading_weight, overflow=.Ellipsis})
}

gallery_label :: proc(ctx: ^ui.UI, spec: Treatment_Spec, value: string, key: alicorn.UI_Key = alicorn.UI_Unkeyed{},
	decorative := false, color_role := alicorn.Style_Color_Role.Text) -> alicorn.Node_ID {
	return ui.text(ctx, gallery_label_text(spec, value), key=key, size=spec.label_size,
		font=spec.label_font, color=alicorn.style_color(ctx, color_role), decorative=decorative,
		text_style=alicorn.Text_Style{font_weight=spec.label_weight, overflow=.Ellipsis})
}

gallery_caption :: proc(ctx: ^ui.UI, spec: Treatment_Spec, value: string, key: alicorn.UI_Key = alicorn.UI_Unkeyed{}) -> alicorn.Node_ID {
	return ui.text(ctx, value, key=key, size=spec.caption_size, font=spec.caption_font,
		color=alicorn.style_color(ctx, .Muted_Text),
		text_style=alicorn.Text_Style{slant=spec.caption_slant, overflow=.Wrap})
}

gallery_value :: proc(ctx: ^ui.UI, spec: Treatment_Spec, value: string, key: alicorn.UI_Key = alicorn.UI_Unkeyed{},
	decorative := true) -> alicorn.Node_ID {
	return ui.text(ctx, value, key=key, size=spec.label_size, font=spec.numeric_font, decorative=decorative,
		color=alicorn.style_color(ctx, .Muted_Text), text_style=alicorn.Text_Style{overflow=.Ellipsis})
}

gallery_panel_shape :: proc(radius: f32) -> alicorn.Surface_Shape {
	if radius <= 0 { return alicorn.Surface_Shape{kind=.Rectangle} }
	return alicorn.surface_shape_uniform_corner_radius(radius)
}

gallery_panel_end :: proc(
	app: ^App, ctx: ^ui.UI, key: string, label: string,
	width, height, grow: f32, direction: alicorn.Layout_Direction,
	gap, padding: f32, align: alicorn.Align, clip: bool, min_height: f32, max_width: f32,
	opened: bool,
) {
	if opened { alicorn.surface_end(ctx) }
}

// gallery_panel is the one container used for every grouped region. Ember
// paints a quiet vertical gradient, Paper a flat sheet with a hairline, and
// Hardware a raised analytic-relief plate.
@(deferred_in_out=gallery_panel_end)
gallery_panel :: proc(
	app: ^App, ctx: ^ui.UI, key: string, label: string,
	width: f32 = -1, height: f32 = alicorn.LAYOUT_SIZE_FIT_CONTENT, grow: f32 = 0,
	direction := alicorn.Layout_Direction.Column,
	gap: f32 = -1, padding: f32 = -1, align := alicorn.Align.Stretch, clip := false, min_height: f32 = 0,
	max_width: f32 = -1,
) -> bool {
	spec := gallery_spec(app)
	gradient := alicorn.SURFACE_GRADIENT_DISABLED
	if spec.panel_gradient {
		gradient = alicorn.surface_gradient_to(gallery_role(app, .Panel_Bottom))
	}
	return alicorn.surface_begin(
		ctx,
		gallery_role(app, .Panel_Top),
		key=key,
		style=ui.layout_style(direction, width=width, height=height, grow=grow,
			padding=spec.panel_padding if padding < 0 else padding,
			gap=spec.panel_gap if gap < 0 else gap, align=align, clip=clip, min_height=min_height, max_width=max_width),
		shape=gallery_panel_shape(spec.panel_radius),
		material=spec.panel_material,
		physical_height=spec.panel_height,
		label=label,
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Border), width=spec.panel_stroke},
		stroke_placement=.Inside,
		gradient=gradient,
	) != 0
}

gallery_well_end :: proc(app: ^App, ctx: ^ui.UI, key: string, label: string, width, height: f32, color: Gallery_Color, opened: bool) {
	if opened { alicorn.surface_end(ctx) }
}

// gallery_well is a recessed region (plots, pads, meters). Hardware and Ember
// use an inset relief material; Paper uses a white sheet with a hairline.
@(deferred_in_out=gallery_well_end)
gallery_well :: proc(app: ^App, ctx: ^ui.UI, key: string, label: string, width: f32 = -1, height: f32 = -1,
	color := Gallery_Color.Plot) -> bool {
	spec := gallery_spec(app)
	return alicorn.surface_begin(
		ctx,
		gallery_role(app, color),
		key=key,
		style=ui.layout_style(.Column, width=width, height=height, clip=true),
		shape=gallery_panel_shape(spec.plot_radius),
		material=spec.well_material,
		physical_height=spec.well_height,
		label=label,
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Border), width=1},
		stroke_placement=.Inside,
	) != 0
}

// gallery_columns lays children out in a row on wide windows and a column on
// narrow ones. The key is stable so tests can find the responsive group.
gallery_columns_end :: proc(ctx: ^ui.UI, key: string, wide: bool, gap: f32, stretch: bool, opened: bool) {
	if opened { alicorn.container_end(ctx) }
}

@(deferred_in_out=gallery_columns_end)
gallery_columns :: proc(ctx: ^ui.UI, key: string, wide: bool, gap: f32, stretch := false) -> bool {
	direction := alicorn.Layout_Direction.Row if wide else .Column
	align := alicorn.Align.Start if wide && !stretch else .Stretch
	return alicorn.container_begin(ctx, .Container, key=key,
		style=ui.layout_style(direction, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=gap, align=align)) != 0
}

// gallery_page_header places the page title, an optional one-line subtitle,
// and leaves the trailing area to the caller through the returned row.
gallery_page_title :: proc(app: ^App, ctx: ^ui.UI, title, subtitle: string) {
	spec := gallery_spec(app)
	if ui.column(ctx, grow=1, gap=4 if app.theme_choice != .Paper else 6) {
		gallery_title(ctx, spec, title)
		if len(subtitle) > 0 {
			ui.text(ctx, subtitle, size=spec.body_size, color=alicorn.style_color(ctx, .Muted_Text),
				text_style=alicorn.Text_Style{overflow=.Ellipsis})
		}
	}
}

gallery_wide :: proc(app: ^App, ctx: ^ui.UI) -> bool {
	return gallery_content_width(app, ctx) >= GALLERY_TWO_COLUMN_CONTENT_WIDTH
}

// gallery_space reserves layout space; -1 stretches on that axis.
gallery_space :: proc(ctx: ^ui.UI, width: f32 = -1, height: f32 = -1, grow: f32 = 0,
	key: alicorn.UI_Key = alicorn.UI_Unkeyed{}, loc := #caller_location) -> alicorn.Node_ID {
	id := alicorn.container_begin(ctx, .Container, key=key, loc=loc,
		style=ui.layout_style(.Column, width=width, height=height, grow=grow))
	if id != 0 { alicorn.container_end(ctx) }
	return id
}

// gallery_rule draws a one-unit separator in the border color.
gallery_rule :: proc(ctx: ^ui.UI, vertical := false, key: alicorn.UI_Key = alicorn.UI_Unkeyed{}, loc := #caller_location) -> alicorn.Node_ID {
	id := alicorn.container_begin(ctx, .Container, key=key, loc=loc, color=alicorn.style_color(ctx, .Border),
		style=ui.layout_style(.Column, width=1 if vertical else -1, height=-1 if vertical else 1))
	if id != 0 { alicorn.container_end(ctx) }
	return id
}

// gallery_row_paint gives a custom-presentation Button owner a hover fill, a
// selected fill, and a keyboard focus ring, all as named visual parts.
gallery_row_paint :: proc(app: ^App, ctx: ^ui.UI, owner: alicorn.Node_ID, selected: bool, height: f32) {
	spec := gallery_spec(app)
	shape := gallery_panel_shape(spec.control_radius)
	hover := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Subtle_Surface), key="hover",
		style=ui.layout_style(height=height), shape=shape, label="row hover")
	if hover != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, hover, alicorn.positioned(0, 0, width_mode=.Fill_Available))
		_ = alicorn.visual_part_attach(ctx, hover, owner, alicorn.visual_part_core(.Overlay), .Owner_Hovered)
	}
	if selected {
		face := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Selection), key="selected",
			style=ui.layout_style(height=height), shape=shape, label="row selection")
		if face != 0 {
			alicorn.surface_end(ctx)
			_ = alicorn.position_child(ctx, face, alicorn.positioned(0, 0, width_mode=.Fill_Available))
			_ = alicorn.visual_part_attach(ctx, face, owner, alicorn.visual_part_core(.Selected_Indicator))
		}
	}
	focus := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Focus), key="focus",
		style=ui.layout_style(height=height), shape=shape, fill=alicorn.Color{0, 0, 0, 0},
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Focus), width=1.5}, stroke_placement=.Inside,
		label="row focus ring")
	if focus != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, focus, alicorn.positioned(0, 0, width_mode=.Fill_Available))
		_ = alicorn.visual_part_attach(ctx, focus, owner, alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
	}
}
