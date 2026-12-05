package main

// Treatments. Ember, Paper, and Hardware are three complete appearances over
// the same application state. Each one is an ordinary registered Style_Theme
// (palette, Button/Slider/Checkbox recipes, control metrics, motion policy)
// plus a typed Treatment_Spec that the gallery's own Odin helpers read for
// typography, density, corner treatment, control anatomy, and materials.
//
// Nothing here is a styling framework. The spec is a plain struct passed to
// plain procedures; copy the parts you need.

import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

GALLERY_ROLE_NAMESPACE :: "app.gallery"

// Display families are optional Gallery assets; ordinary applications do not
// embed these fonts unless they choose to use them.
GALLERY_NEWSREADER_REGULAR :: #load("assets/fonts/newsreader/Newsreader-Variable.ttf")
GALLERY_NEWSREADER_ITALIC :: #load("assets/fonts/newsreader/Newsreader-Italic-Variable.ttf")
GALLERY_HARDWARE_REGULAR :: #load("../../assets/fonts/AtkinsonHyperlegibleMono-Variable.ttf")
GALLERY_HARDWARE_ITALIC :: #load("../../assets/fonts/AtkinsonHyperlegibleMono-Italic-Variable.ttf")

Treatment :: enum u8 { Ember, Paper, Hardware }

// Indicator anatomy differs per treatment: the selected navigation item,
// selection marks, and meter heads use a bar, an underline, or an LED.
Indicator_Anatomy :: enum u8 { Bar, Underline, Led }

// Knob anatomy: Ember draws a value arc around a recessed face, Paper draws a
// hairline ring with a single ink dot, Hardware draws a raised skirt with a
// machined pointer and a separate LED value ring.
Knob_Anatomy :: enum u8 { Value_Arc, Hairline_Dot, Skirted_Pointer }

Treatment_Spec :: struct {
	name, summary: string,

	// Display is theme-bound: Ember inherits the default UI face, Paper uses
	// Newsreader, and Hardware uses an authentic monospace family.
	title_size, heading_size, body_size, label_size, caption_size: f32,
	title_weight, heading_weight, label_weight: f32,
	title_font, label_font, caption_font, numeric_font: alicorn.Font_Role,
	caption_slant: alicorn.Text_Slant,
	uppercase_labels: bool,

	// Density and corners.
	page_padding, section_gap, panel_padding, panel_gap: f32,
	nav_width, nav_item_height: f32,
	panel_radius, control_radius, plot_radius: f32,
	panel_stroke: f32,

	// Controls.
	knob_size, knob_track: f32,
	knob: Knob_Anatomy,
	indicator: Indicator_Anatomy,
	meter_width: f32,
	trace_thickness: f32,
	button_height: f32,

	// Surfaces. Hardware uses analytic relief; Ember uses a quiet vertical
	// gradient; Paper is flat with a hairline.
	panel_gradient: bool,
	panel_material: alicorn.Material_ID,
	panel_height: f32,
	well_material: alicorn.Material_ID,
	well_height: f32,
}

Gallery_Roles :: struct {
	panel_top, panel_bottom: alicorn.Style_Extension_Color_Role_ID,
	plot, grid, trace, trace_fill: alicorn.Style_Extension_Color_Role_ID,
	meter_low, meter_high, meter_track: alicorn.Style_Extension_Color_Role_ID,
	knob_face, knob_rim, knob_track: alicorn.Style_Extension_Color_Role_ID,
	led_on, led_off: alicorn.Style_Extension_Color_Role_ID,
	pad, pad_grid: alicorn.Style_Extension_Color_Role_ID,
	gradient_start, gradient_end, arc, ring: alicorn.Style_Extension_Color_Role_ID,
}

gallery_roles_make :: proc() -> Gallery_Roles {
	id :: alicorn.style_extension_color_role_id
	return Gallery_Roles{
		panel_top=id(GALLERY_ROLE_NAMESPACE, "panel.top"),
		panel_bottom=id(GALLERY_ROLE_NAMESPACE, "panel.bottom"),
		plot=id(GALLERY_ROLE_NAMESPACE, "plot"),
		grid=id(GALLERY_ROLE_NAMESPACE, "plot.grid"),
		trace=id(GALLERY_ROLE_NAMESPACE, "plot.trace"),
		trace_fill=id(GALLERY_ROLE_NAMESPACE, "plot.trace-fill"),
		meter_low=id(GALLERY_ROLE_NAMESPACE, "meter.low"),
		meter_high=id(GALLERY_ROLE_NAMESPACE, "meter.high"),
		meter_track=id(GALLERY_ROLE_NAMESPACE, "meter.track"),
		knob_face=id(GALLERY_ROLE_NAMESPACE, "knob.face"),
		knob_rim=id(GALLERY_ROLE_NAMESPACE, "knob.rim"),
		knob_track=id(GALLERY_ROLE_NAMESPACE, "knob.track"),
		led_on=id(GALLERY_ROLE_NAMESPACE, "led.on"),
		led_off=id(GALLERY_ROLE_NAMESPACE, "led.off"),
		pad=id(GALLERY_ROLE_NAMESPACE, "pad"),
		pad_grid=id(GALLERY_ROLE_NAMESPACE, "pad.grid"),
		gradient_start=id(GALLERY_ROLE_NAMESPACE, "gradient.start"),
		gradient_end=id(GALLERY_ROLE_NAMESPACE, "gradient.end"),
		arc=id(GALLERY_ROLE_NAMESPACE, "arc"),
		ring=id(GALLERY_ROLE_NAMESPACE, "ring"),
	}
}

// The order of each palette matches Gallery_Roles above.
GALLERY_ROLE_COUNT :: 20

Treatment_Palette :: struct {
	core: [alicorn.STYLE_COLOR_ROLE_COUNT]u32,
	extension: [GALLERY_ROLE_COUNT]u32,
}

EMBER_PALETTE :: Treatment_Palette{
	core={
		0x181614, 0x221F1D, 0x2B2725, 0x121110, // window, surface, subtle, editor
		0xF2E9DF, 0xA2968C, 0xE2AE84, 0xECBE97, 0xCF9A70, 0x24160D, // text, muted, accent…
		0x5B4334, 0xF4CFA9, 0xF4CFA9, 0x37322F, 0xD06A5F, 0x8FB79A,
		0x221F1D, 0x564D47,
	},
	extension={
		0x262220, 0x1F1C1A, // panel top/bottom
		0x131211, 0x2A2624, 0xE7B089, 0x3A2A20, // plot, grid, trace, trace fill
		0x9DB49A, 0xE2AE84, 0x2B2725, // meter low/high/track
		0x2E2A27, 0x46403C, 0x3A3431, // knob face, rim, track
		0xE2AE84, 0x3A332F, // led on/off
		0x131211, 0x26221F, // pad, pad grid
		0x5C3B2A, 0xE2AE84, 0xE2AE84, 0x9DB49A, // gradient start/end, arc, ring
	},
}

PAPER_PALETTE :: Treatment_Palette{
	core={
		0xF3F0E8, 0xFCFBF7, 0xEBE7DD, 0xFFFFFF,
		0x1D1C1A, 0x6C685F, 0x3B6584, 0x325873, 0x284A61, 0xFFFFFF,
		0xD3DEE6, 0x2C5876, 0x2C5876, 0xD8D3C8, 0xA43F2E, 0x3E6E52,
		0xEBE7DD, 0xB7B1A6,
	},
	extension={
		0xFCFBF7, 0xFCFBF7,
		0xFFFFFF, 0xE9E5DC, 0x2C5876, 0xE4ECF1,
		0x3B6584, 0xA43F2E, 0xE9E5DC,
		0xF3F0E8, 0xCFC9BD, 0xE6E1D7,
		0x3B6584, 0xD8D3C8,
		0xFFFFFF, 0xEDE9E1,
		0xD7E2EA, 0x3B6584, 0x3B6584, 0x1D1C1A,
	},
}

HARDWARE_PALETTE :: Treatment_Palette{
	core={
		0x272824, 0x393A33, 0x44453D, 0x1B1C19,
		0xE6E4D6, 0xC2C0AD /* muted: 5.5:1 on the panel face */, 0xB3C88A, 0xC1D59B, 0x9BB074, 0x1B2010,
		0x56603F, 0xD9E7A9, 0xD9E7A9, 0x55564A, 0xD9775D, 0xB3C88A,
		0x2E2F29, 0x6A6B5C,
	},
	extension={
		0x41423A, 0x34352F,
		0x181915, 0x2B2D26, 0xB9CF8C, 0x2E3524,
		0xB3C88A, 0xE0A15A, 0x22231F,
		0x2A2B26, 0x55574C, 0x1F201C,
		0xC4DC8E, 0x4C4E42,
		0x1C1D19, 0x2C2E27,
		0x485236, 0xB3C88A, 0xE0A15A, 0xB3C88A,
	},
}

TREATMENT_COUNT :: len(Treatment)

gallery_treatment_spec :: proc(treatment: Treatment, materials: [3]alicorn.Material_ID) -> Treatment_Spec {
	switch treatment {
	case .Ember:
		return Treatment_Spec{
			name="Ember", summary="Warm, professional",
			title_size=24, heading_size=15, body_size=13, label_size=12, caption_size=11,
			title_weight=alicorn.FONT_WEIGHT_SEMIBOLD, heading_weight=alicorn.FONT_WEIGHT_SEMIBOLD,
			label_weight=alicorn.FONT_WEIGHT_MEDIUM,
			title_font=.Display, label_font=.UI, caption_font=.Display, numeric_font=.Monospace,
			caption_slant=.Upright,
			page_padding=22, section_gap=14, panel_padding=16, panel_gap=12,
			nav_width=184, nav_item_height=36,
			panel_radius=10, control_radius=6, plot_radius=8, panel_stroke=1,
			knob_size=64, knob_track=3, knob=.Value_Arc, indicator=.Bar,
			meter_width=12, trace_thickness=2, button_height=32,
			panel_gradient=true, panel_material=alicorn.MATERIAL_FLAT, panel_height=0,
			well_material=materials[0], well_height=-0.5,
		}
	case .Paper:
		return Treatment_Spec{
			name="Paper", summary="Editorial, minimal",
			title_size=30, heading_size=13, body_size=14, label_size=12, caption_size=11,
			title_weight=380, heading_weight=alicorn.FONT_WEIGHT_MEDIUM,
			label_weight=alicorn.FONT_WEIGHT_REGULAR,
			title_font=.Display, label_font=.UI, caption_font=.Display, numeric_font=.UI,
			caption_slant=.Italic,
			page_padding=32, section_gap=24, panel_padding=22, panel_gap=16,
			nav_width=196, nav_item_height=34,
			panel_radius=2, control_radius=2, plot_radius=0, panel_stroke=1,
			knob_size=58, knob_track=1, knob=.Hairline_Dot, indicator=.Underline,
			meter_width=4, trace_thickness=1.4, button_height=30,
			panel_gradient=false, panel_material=alicorn.MATERIAL_FLAT, panel_height=0,
			well_material=alicorn.MATERIAL_FLAT, well_height=0,
		}
	case .Hardware:
		return Treatment_Spec{
			name="Hardware", summary="Tactile, dimensional",
			// Monospace caps read small: Hardware's secondary text is one step
			// larger than its proportional-font metrics would suggest.
			title_size=20, heading_size=12, body_size=13, label_size=11, caption_size=11,
			title_weight=alicorn.FONT_WEIGHT_BOLD, heading_weight=alicorn.FONT_WEIGHT_BOLD,
			label_weight=alicorn.FONT_WEIGHT_SEMIBOLD,
			title_font=.Display, label_font=.Monospace, caption_font=.Display, numeric_font=.Monospace,
			caption_slant=.Italic, uppercase_labels=true,
			page_padding=16, section_gap=10, panel_padding=12, panel_gap=10,
			nav_width=188, nav_item_height=32,
			panel_radius=6, control_radius=4, plot_radius=4, panel_stroke=1,
			knob_size=70, knob_track=4, knob=.Skirted_Pointer, indicator=.Led,
			meter_width=16, trace_thickness=2.2, button_height=34,
			panel_gradient=true, panel_material=materials[1], panel_height=0.6,
			well_material=materials[2], well_height=-0.8,
		}
	}
	return {}
}

gallery_treatment_palette :: proc(treatment: Treatment) -> Treatment_Palette {
	switch treatment {
	case .Ember: return EMBER_PALETTE
	case .Paper: return PAPER_PALETTE
	case .Hardware: return HARDWARE_PALETTE
	}
	return EMBER_PALETTE
}

// gallery_treatment_theme builds a complete Style_Theme. The returned slices
// point at caller storage; style_theme_register copies them.
gallery_treatment_theme :: proc(
	treatment: Treatment,
	roles: Gallery_Roles,
	materials: [3]alicorn.Material_ID,
	display_families: [Treatment]alicorn.Font_Family_ID,
	tokens: ^[GALLERY_ROLE_COUNT]alicorn.Color,
	bindings: ^[GALLERY_ROLE_COUNT]alicorn.Style_Extension_Color_Role_Binding,
) -> alicorn.Style_Theme {
	palette := gallery_treatment_palette(treatment)
	spec := gallery_treatment_spec(treatment, materials)
	result := alicorn.DEFAULT_STYLE_THEME
	result.font_families[.Display] = display_families[treatment]
	for hex, role in palette.core { result.colors[role] = ui.rgb(hex) }

	role_ids := [GALLERY_ROLE_COUNT]alicorn.Style_Extension_Color_Role_ID{
		roles.panel_top, roles.panel_bottom,
		roles.plot, roles.grid, roles.trace, roles.trace_fill,
		roles.meter_low, roles.meter_high, roles.meter_track,
		roles.knob_face, roles.knob_rim, roles.knob_track,
		roles.led_on, roles.led_off,
		roles.pad, roles.pad_grid,
		roles.gradient_start, roles.gradient_end, roles.arc, roles.ring,
	}
	for hex, index in palette.extension {
		tokens[index] = ui.rgb(hex)
		bindings[index] = alicorn.Style_Extension_Color_Role_Binding{role_ids[index], alicorn.Style_Color_Token_ID(index+1)}
	}
	result.color_tokens = tokens[:]
	result.extension_color_roles = bindings[:]

	// Control metrics follow the treatment's density.
	result.control_metrics = alicorn.DEFAULT_CONTROL_METRICS
	result.control_metrics.button.preferred_height = spec.button_height
	result.control_metrics.text_field.preferred_height = spec.button_height
	result.control_metrics.slider.preferred_height = 36 if treatment == .Hardware else 32

	// Motion policy: Ember settles smoothly, Paper is crisp and fades under
	// Reduced Motion, Hardware is weighty.
	result.motion_policy = alicorn.DEFAULT_MOTION_THEME_POLICY
	switch treatment {
	case .Ember:
		result.motion_policy.translation.omega = 16
	case .Paper:
		result.motion_policy.translation.omega = 28
		result.motion_policy.reduced_motion = .Opacity_Fade
	case .Hardware:
		result.motion_policy.translation.omega = 11
	}

	// Button recipes: corner treatment, selected anatomy, relief, and the
	// state-transition response all differ.
	variants := [5]alicorn.Button_Variant{.Default, .Primary, .Toolbar, .Quiet, .Danger}
	for variant in variants {
		recipe := &result.button_recipes.recipes[int(variant)]
		recipe.defined = true
		recipe.shape = alicorn.surface_shape_uniform_corner_radius(spec.control_radius)
		switch treatment {
		case .Ember:
			recipe.state_transitions.hovered.surface = alicorn.Style_Transition{duration=160*time.Millisecond, easing=.Ease}
			recipe.state_transitions.pressed.surface = alicorn.Style_Transition{duration=90*time.Millisecond, easing=.Ease}
			recipe.state_transitions.selected.surface = alicorn.Style_Transition{duration=200*time.Millisecond, easing=.Ease}
		case .Paper:
			// Ink responds immediately; only selection fades.
			recipe.state_transitions.hovered.surface = alicorn.Style_Transition{response=.Immediate}
			recipe.state_transitions.selected.surface = alicorn.Style_Transition{duration=120*time.Millisecond, easing=.Linear}
			if variant == .Toolbar {
				recipe.selected_indicator = .Underline
				recipe.selected_indicator_role = .Accent
			}
		case .Hardware:
			recipe.rest_surface = alicorn.Button_Surface_Treatment{defined=true, material=materials[1], physical_height=0.6}
			recipe.pressed_surface = alicorn.Button_Surface_Treatment{defined=true, material=materials[1], physical_height=-0.4}
			recipe.state_visuals.pressed = alicorn.Button_State_Visual{
				translation=alicorn.Motion_Vector2{0, 1}, has_translation=true,
			}
			recipe.state_transitions.pressed.translation = alicorn.Style_Transition{
				response=.Spring,
				spring=alicorn.Motion_Config{omega=34, position_tolerance=0.01, velocity_tolerance=0.05},
			}
			recipe.state_transitions.hovered.surface = alicorn.Style_Transition{duration=80*time.Millisecond, easing=.Linear}
		}
	}
	return result
}

gallery_display_family_register :: proc(rt: ^alicorn.Runtime, regular_data, italic_data: []u8) -> alicorn.Font_Family_ID {
	regular_file := alicorn.font_file_load_bytes(rt, regular_data)
	italic_file := alicorn.font_file_load_bytes(rt, italic_data)
	if regular_file == 0 || italic_file == 0 { return 0 }
	regular := alicorn.font_face_load(rt, regular_file, 0)
	italic := alicorn.font_face_load(rt, italic_file, 0)
	if regular == 0 || italic == 0 { return 0 }
	return alicorn.font_family_register(rt, alicorn.Font_Family{regular=regular, italic=italic})
}

gallery_register_treatments :: proc(app: ^App, rt: ^alicorn.Runtime) {
	app.roles = gallery_roles_make()
	font_bytes_before := rt.text_engine.font_file_bytes
	font_faces_before := len(rt.text_engine.font_faces)
	retained_bytes_before := rt.allocation_stats.persistent_requested_bytes_live
	app.display_families[.Paper] = gallery_display_family_register(rt, GALLERY_NEWSREADER_REGULAR, GALLERY_NEWSREADER_ITALIC)
	app.newsreader_source_bytes = rt.text_engine.font_file_bytes-font_bytes_before
	app.newsreader_registered_faces = len(rt.text_engine.font_faces)-font_faces_before
	app.newsreader_retained_bytes = rt.allocation_stats.persistent_requested_bytes_live-retained_bytes_before
	app.display_families[.Hardware] = gallery_display_family_register(rt, GALLERY_HARDWARE_REGULAR, GALLERY_HARDWARE_ITALIC)
	app.materials[0] = alicorn.style_material_register(rt, alicorn.Style_Material{
		kind=.Analytic_Relief, bevel_width=1, bevel_strength=0.10, inner_shadow_strength=0.35,
	})
	app.materials[1] = alicorn.style_material_register(rt, alicorn.Style_Material{
		kind=.Analytic_Relief, bevel_width=1.5, bevel_strength=0.22,
		outer_shadow_strength=0.35, outer_shadow_radius=6,
	})
	app.materials[2] = alicorn.style_material_register(rt, alicorn.Style_Material{
		kind=.Analytic_Relief, bevel_width=1.5, bevel_strength=0.18, inner_shadow_strength=0.6,
	})
	for treatment in Treatment {
		tokens: [GALLERY_ROLE_COUNT]alicorn.Color
		bindings: [GALLERY_ROLE_COUNT]alicorn.Style_Extension_Color_Role_Binding
		theme_value := gallery_treatment_theme(treatment, app.roles, app.materials, app.display_families, &tokens, &bindings)
		app.treatment_themes[treatment] = alicorn.style_theme_register(rt, theme_value)
	}
}

// The active treatment drives the gallery's own layout values. The Default and
// Custom palettes reuse Ember's metrics because they only replace colors.
gallery_treatment :: proc(app: ^App) -> Treatment {
	if app.preview_active { return app.preview_treatment }
	switch app.theme_choice {
	case .Paper: return .Paper
	case .Hardware: return .Hardware
	case .Ember, .Default, .Custom: return .Ember
	}
	return .Ember
}

gallery_spec :: proc(app: ^App) -> Treatment_Spec {
	spec := gallery_treatment_spec(gallery_treatment(app), app.materials)
	// The sidebar widens with enlarged text so section names stay whole.
	if app.text_scale > 1 { spec.nav_width *= min(app.text_scale, 1.35) }
	return spec
}
