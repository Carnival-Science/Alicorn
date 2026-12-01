package main

// The application shell: a compact sidebar, the treatment picker, and one
// scroll region per section. Narrow windows replace the sidebar with a top bar.

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

GALLERY_COMPACT_SHELL_WIDTH :: f32(720)
GALLERY_TWO_COLUMN_CONTENT_WIDTH :: f32(760)
GALLERY_NAV_GAP :: f32(2)

GALLERY_THEME_KEY_PALETTE_DEFAULT :: u64(10)
GALLERY_THEME_KEY_PALETTE_CUSTOM :: u64(11)

gallery_compact_shell :: proc(ctx: ^ui.UI) -> bool {
	return ctx.runtime.viewport.w < GALLERY_COMPACT_SHELL_WIDTH
}

gallery_content_width :: proc(app: ^App, ctx: ^ui.UI) -> f32 {
	spec := gallery_spec(app)
	nav := spec.nav_width+1
	padding := spec.page_padding
	if gallery_compact_shell(ctx) {
		nav = 0
		padding = min(padding, 14)
	}
	return ctx.runtime.viewport.w-nav-2*padding
}

gallery_theme_choice_key :: proc(choice: Theme_Choice) -> u64 {
	switch choice {
	case .Ember: return 1
	case .Paper: return 2
	case .Hardware: return 3
	case .Default: return GALLERY_THEME_KEY_PALETTE_DEFAULT
	case .Custom: return GALLERY_THEME_KEY_PALETTE_CUSTOM
	}
	return 1
}

gallery_theme_picker_select :: proc(app: ^App, ctx: ^ui.UI, width: f32) {
	treatments := [3]alicorn.Select_Option{
		{key=1, label="Ember"},
		{key=2, label="Paper"},
		{key=3, label="Hardware"},
	}
	palettes := [2]alicorn.Select_Option{
		{key=GALLERY_THEME_KEY_PALETTE_DEFAULT, label="Runtime default"},
		{key=GALLERY_THEME_KEY_PALETTE_CUSTOM, label="theme.json", disabled=app.registered_theme == 0},
	}
	groups := [2]alicorn.Select_Group{
		{label="Treatments", options=treatments[:]},
		{label="Palettes", options=palettes[:]},
	}
	spec := gallery_spec(app)
	choice := alicorn.select_control_grouped(ctx, "gallery-treatment", "Appearance", groups[:],
		gallery_theme_choice_key(app.theme_choice), style=ui.layout_style(width=width, height=spec.button_height))
	if choice.changed {
		switch choice.selected_key {
		case 1: gallery_choose_theme(app, ctx, .Ember)
		case 2: gallery_choose_theme(app, ctx, .Paper)
		case 3: gallery_choose_theme(app, ctx, .Hardware)
		case GALLERY_THEME_KEY_PALETTE_DEFAULT: gallery_choose_theme(app, ctx, .Default)
		case GALLERY_THEME_KEY_PALETTE_CUSTOM: gallery_choose_theme(app, ctx, .Custom)
		}
	}
}

gallery_wordmark :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	treatment := gallery_treatment(app)
	size := f32(22)
	weight := alicorn.FONT_WEIGHT_SEMIBOLD
	font := alicorn.Font_Role.UI
	switch treatment {
	case .Ember:
	case .Paper:
		size = 26
		weight = 380
	case .Hardware:
		size = 15
		weight = alicorn.FONT_WEIGHT_BOLD
		font = .Monospace
	}
	ui.text(ctx, gallery_label_text(spec, "Alicorn"), key="gallery-wordmark", size=size, font=font,
		text_style=alicorn.Text_Style{font_weight=weight})
}

// gallery_nav_item draws one section entry. The Button owner keeps focus,
// activation, and the accessible name; every visible part is ordinary
// retained paint tagged with a named visual part.
gallery_nav_item :: proc(app: ^App, ctx: ^ui.UI, index: int, title: string) {
	spec := gallery_spec(app)
	treatment := gallery_treatment(app)
	selected := int(app.section) == index
	height := spec.nav_item_height
	owner, activated := alicorn.button_begin(
		ctx, title, key=ui.key_u64(u64(index+1)),
		style=ui.layout_style(.Row, width=-1, height=height, align=.Center),
		state=alicorn.Button_State{selected=selected},
		presentation=.Custom,
	)
	if owner == 0 { return }
	defer alicorn.button_end(ctx)
	if activated { gallery_set_section(app, ctx.runtime, Section(index)) }

	shape := gallery_panel_shape(spec.control_radius)
	hover := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Subtle_Surface), key="hover",
		style=ui.layout_style(height=height), shape=shape, label="navigation hover")
	if hover != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, hover, alicorn.positioned(0, 0, width_mode=.Fill_Available))
		_ = alicorn.visual_part_attach(ctx, hover, owner, alicorn.visual_part_core(.Overlay), .Owner_Hovered)
	}
	if selected && treatment != .Paper {
		material := spec.well_material if treatment == .Hardware else alicorn.MATERIAL_FLAT
		depth := spec.well_height if treatment == .Hardware else 0
		role := alicorn.surface_core_color_role(.Editor_Background if treatment == .Hardware else .Subtle_Surface)
		face := alicorn.surface_begin(ctx, role, key="selected", style=ui.layout_style(height=height),
			shape=shape, material=material, physical_height=depth, label="navigation selection")
		if face != 0 {
			alicorn.surface_end(ctx)
			_ = alicorn.position_child(ctx, face, alicorn.positioned(0, 0, width_mode=.Fill_Available))
			_ = alicorn.visual_part_attach(ctx, face, owner, alicorn.visual_part_core(.Surface))
		}
	}
	if treatment == .Hardware {
		led := alicorn.surface_begin(ctx, gallery_role(app, .Led_Off), key="led-off",
			style=ui.layout_style(width=6, height=6), shape=alicorn.surface_shape_circle(), label="navigation lamp")
		if led != 0 {
			alicorn.surface_end(ctx)
			_ = alicorn.position_child(ctx, led, alicorn.positioned(12, (height-6)*0.5))
		}
	}
	focus := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Window_Background), key="focus",
		style=ui.layout_style(height=height), shape=shape, fill=alicorn.Color{0, 0, 0, 0},
		stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Focus), width=1.5}, stroke_placement=.Inside,
		label="navigation focus ring")
	if focus != 0 {
		alicorn.surface_end(ctx)
		_ = alicorn.position_child(ctx, focus, alicorn.positioned(0, 0, width_mode=.Fill_Available))
		_ = alicorn.visual_part_attach(ctx, focus, owner, alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
	}

	inset := gallery_nav_label_inset(treatment)
	color := alicorn.style_color(ctx, .Muted_Text)
	weight := spec.label_weight
	if selected {
		color = alicorn.style_color(ctx, .Accent if treatment == .Ember else .Text)
		weight = alicorn.FONT_WEIGHT_SEMIBOLD if treatment != .Paper else alicorn.FONT_WEIGHT_MEDIUM
	}
	label := ui.positioned_text(ctx, gallery_label_text(spec, title), inset, height*0.5, key="label",
		size=spec.body_size if treatment != .Hardware else spec.label_size+1,
		font=spec.label_font, color=color, vertical=.Middle, max_width=spec.nav_width-inset-36,
		text_style=alicorn.Text_Style{font_weight=weight, overflow=.Ellipsis})
	_ = alicorn.visual_part_attach(ctx, label, owner, alicorn.visual_part_extension_id(GALLERY_ROLE_NAMESPACE, "nav-label"))
}

gallery_nav_label_inset :: proc(treatment: Treatment) -> f32 {
	switch treatment {
	case .Ember: return 14
	case .Paper: return 10
	case .Hardware: return 28
	}
	return 14
}

// One indicator serves the whole list. Its retained translation follows the
// selected index, so switching sections moves paint only.
gallery_nav_indicator :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	treatment := gallery_treatment(app)
	height := spec.nav_item_height
	width, mark_height, x, y: f32
	role := gallery_role(app, .Trace)
	shape := alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=1.5}
	switch treatment {
	case .Ember:
		width, mark_height, x, y = 3, height-16, 0, 8
	case .Paper:
		width, mark_height, x, y = 18, 2, gallery_nav_label_inset(.Paper), height-7
		shape = alicorn.Surface_Shape{kind=.Rectangle}
	case .Hardware:
		width, mark_height, x, y = 6, 6, 12, (height-6)*0.5
		shape = alicorn.surface_shape_circle()
		role = gallery_role(app, .Led_On)
	}
	indicator := alicorn.surface_begin(ctx, role, key="gallery-nav-indicator",
		style=ui.layout_style(width=width, height=mark_height), shape=shape, label="selected section indicator")
	if indicator == 0 { return }
	alicorn.surface_end(ctx)
	_ = alicorn.position_child(ctx, indicator, alicorn.positioned(x, y))
	target := f64(int(app.section))*f64(height+GALLERY_NAV_GAP)
	_ = ui.motion(ctx, indicator, ui.Motion_Target{translation={0, target}, has_translation=true})
}

gallery_sidebar :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	pad := f32(14) if gallery_treatment(app) != .Paper else 18
	if ui.column(ctx, key="gallery-sidebar", width=spec.nav_width, height=-1, grow=0, padding=pad, gap=0, label="Sections") {
		if ui.row(ctx, key="gallery-header", height=58, align=.Center) {
			_ = gallery_space(ctx, width=4, height=1)
			gallery_wordmark(app, ctx)
		}
		_ = gallery_space(ctx, height=10)
		if alicorn.container_begin(ctx, .Container, key="gallery-nav",
			style=ui.layout_style(.Column, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=GALLERY_NAV_GAP)) != 0 {
			for title, index in GALLERY_SECTION_TITLES {
				gallery_nav_item(app, ctx, index, title)
			}
			gallery_nav_indicator(app, ctx)
			alicorn.container_end(ctx)
		}
		_ = gallery_space(ctx, grow=1)
		_ = gallery_rule(ctx)
		_ = gallery_space(ctx, height=12)
		gallery_theme_picker_select(app, ctx, -1)
	}
	_ = gallery_rule(ctx, vertical=true)
}

gallery_top_bar :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if ui.row(ctx, key="gallery-header", height=48, gap=8, align=.Center, padding=0) {
		_ = gallery_space(ctx, width=6, height=1)
		if ctx.runtime.viewport.w >= 460 { gallery_wordmark(app, ctx) }
		options: [GALLERY_SECTION_COUNT]alicorn.Select_Option
		for title, index in GALLERY_SECTION_TITLES {
			options[index] = alicorn.Select_Option{key=u64(index+1), label=title}
		}
		choice := alicorn.select_control(ctx, "gallery-section-select", "Section", options[:],
			u64(int(app.section)+1), style=ui.layout_style(width=-1, height=spec.button_height, grow=1))
		if choice.changed && choice.selected_key > 0 && choice.selected_key <= GALLERY_SECTION_COUNT {
			gallery_set_section(app, ctx.runtime, Section(choice.selected_key-1))
		}
		gallery_theme_picker_select(app, ctx, 128)
		_ = gallery_space(ctx, width=6, height=1)
	}
	_ = gallery_rule(ctx)
}

gallery_section_content :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.key_scope(ctx, u64(int(app.section)+1)) {
		switch app.section {
		case .Workbench: gallery_workbench(app, ctx)
		case .Controls: gallery_controls(app, ctx)
		case .Collections: gallery_collections(app, ctx)
		case .Surfaces: gallery_layout(app, ctx)
		case .Overlays: gallery_overlays_section(app, ctx)
		case .Motion: gallery_motion_themes(app, ctx)
		case .AliKit: gallery_alikit_components(app, ctx)
		case .Count:
		}
	}
}

gallery_style_environment :: proc(app: ^App, ctx: ^ui.UI) -> alicorn.Style_Environment {
	environment := alicorn.Style_Environment{theme=gallery_active_theme(app), text_scale=app.text_scale}
	if app.reduce_motion {
		preferences := ctx.runtime.style_environment.accessibility
		preferences.reduce_motion = true
		environment.accessibility = preferences
		environment.accessibility_set = true
	}
	return environment
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	environment := gallery_style_environment(app, ctx)
	scope := alicorn.Style_Environment_Scope{}
	if environment.theme != 0 || environment.accessibility_set || environment.text_scale > 0 {
		scope = alicorn.style_environment_push(ctx, environment)
	}
	spec := gallery_spec(app)
	compact := gallery_compact_shell(ctx)
	direction := alicorn.Layout_Direction.Column if compact else .Row
	if alicorn.container_begin(ctx, .Container, key="gallery-shell", label="Control Gallery",
		color=alicorn.style_color(ctx, .Window_Background),
		style=ui.layout_style(direction, grow=1, clip=true)) != 0 {
		if compact { gallery_top_bar(app, ctx) } else { gallery_sidebar(app, ctx) }
		region := alicorn.scroll_region_begin(ctx, key=ui.key_u64(u64(int(app.section)+1)),
			content_height_auto=true, line_height=28,
			style=ui.layout_style(.Column, grow=1, clip=true),
			label=GALLERY_SECTION_TITLES[int(app.section)], axes=.Vertical, focusable=true)
		if region.id != 0 {
			padding := spec.page_padding if !compact else min(spec.page_padding, 14)
			if ui.column(ctx, key="gallery-page", gap=spec.section_gap, padding=padding, label="gallery-section") {
				gallery_section_content(app, ctx)
			}
			alicorn.scroll_region_end(ctx)
		}
		alicorn.container_end(ctx)
	}
	if scope.active { alicorn.style_environment_pop(ctx, scope) }
}
