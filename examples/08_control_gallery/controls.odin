package main

// Controls: the ordinary form vocabulary. Each control adopts user input into
// application-owned state; validation, formatting, and error presentation remain
// application decisions.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

GALLERY_OUTPUT_GAIN_STEP :: f32(0.05)

gallery_output_gain_dial :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, key="controls-output-gain-control",
		width=alicorn.LAYOUT_SIZE_FIT_CONTENT,
		height=alicorn.LAYOUT_SIZE_FIT_CONTENT,
		align=.Center,
		gap=5,
	) {
		owner, _ := alicorn.button_begin(
			ctx,
			fmt.tprintf("Output gain, %.0f percent", app.gain*100),
			key="controls-output-gain",
			style=ui.layout_style(.Column, width=76, height=76, align=.Center, justify=.Center),
			presentation=.Custom,
			pointer_hit_shape=.Circle,
		)
		if owner != 0 {
			_ = ui.interaction_scope(ctx, owner, rawptr(app), ui.Interaction_Scope_Options{
				keys={.Left, .Right, .Up, .Down, .Home, .End},
				pointers={.Primary_Down},
				semantic_actions={.Increment, .Decrement, .Set_Value},
			})
			for {
				event, found := ui.interaction_event_next(ctx, owner)
				if !found { break }
				if event.kind == .Key {
					#partial switch event.key {
					case .Left, .Down: app.gain -= GALLERY_OUTPUT_GAIN_STEP
					case .Right, .Up: app.gain += GALLERY_OUTPUT_GAIN_STEP
					case .Home: app.gain = 0
					case .End: app.gain = 1
					}
					continue
				}
				switch event.pointer.kind {
				case .Down:
					if ui.pointer_capture_begin(ctx, owner) {
						bounds := ctx.runtime.nodes[owner].bounds
						fraction := 1-(event.pointer.y-bounds.y)/max(bounds.h, 1)
						app.gain = clamp(fraction, 0, 1)
						app.gain_dragging = true
						app.gain_drag_start_y = event.pointer.y
						app.gain_drag_start_value = app.gain
					}
				case .Move:
					if app.gain_dragging {
						app.gain = clamp(
							app.gain_drag_start_value+(app.gain_drag_start_y-event.pointer.y)/120,
							0,
						1,
						)
					}
				case .Up, .Cancel:
					app.gain_dragging = false
				}
			}
			for {
				request, found := ui.interaction_semantic_action_next(ctx, owner)
				if !found { break }
				#partial switch request.action {
				case .Increment: app.gain += GALLERY_OUTPUT_GAIN_STEP
				case .Decrement: app.gain -= GALLERY_OUTPUT_GAIN_STEP
				case .Set_Value: app.gain = f32(request.numeric_value)
				}
			}
			app.gain = clamp(app.gain, 0, 1)
			_ = alicorn.semantic_description(
				ctx,
				.Slider,
				"Output gain",
				"Custom rotary gain control. Use arrow keys or drag vertically; assistive technology can adjust or set the value.",
				value=fmt.tprintf("%.0f percent", app.gain*100),
				actions={.Focus},
			)
			_ = alicorn.semantic_numeric_range(ctx, f64(app.gain), 0, 1, f64(GALLERY_OUTPUT_GAIN_STEP))

			tracks := [1]alicorn.Grid_Track{alicorn.grid_fraction(1)}
			if alicorn.grid_begin(ctx, "controls-output-gain-art", tracks[:], tracks[:],
				style=ui.layout_style(.Column, width=76, height=76)) != 0 {
				track := alicorn.surface_begin(
					ctx,
					alicorn.surface_core_color_role(.Border),
					key="controls-output-gain-track",
					style=ui.layout_style(width=-1, height=-1),
					shape=alicorn.surface_shape_arc(2.36, 6.20, radius=0.43),
					fill=alicorn.Color{0, 0, 0, 0},
					stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Border), width=5},
					label="gain dial track",
				)
				if track != 0 {
					_ = alicorn.grid_cell(ctx, track, 0, 0)
					alicorn.surface_end(ctx)
				}
				if app.gain > 0 {
					progress := alicorn.surface_begin(
						ctx,
						alicorn.surface_core_color_role(.Accent),
						key="controls-output-gain-progress",
						style=ui.layout_style(width=-1, height=-1),
						shape=alicorn.surface_shape_arc(2.36, 2.36+3.84*app.gain, radius=0.43),
						fill=alicorn.Color{0, 0, 0, 0},
						stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Accent), width=5},
						label="gain dial value",
					)
					if progress != 0 {
						_ = alicorn.grid_cell(ctx, progress, 0, 0)
						alicorn.surface_end(ctx)
					}
				}
				face := alicorn.surface_begin(
					ctx,
					alicorn.surface_core_color_role(.Surface),
					key="controls-output-gain-face",
					style=ui.layout_style(.Column, width=50, height=50, align=.Center, justify=.Center),
					shape=alicorn.surface_shape_circle(),
					stroke=alicorn.Paint_Stroke{color=alicorn.style_color(ctx, .Border), width=1},
					label="output gain dial face",
				)
				if face != 0 {
					_ = alicorn.grid_cell(ctx, face, 0, 0, align_x=.Center, align_y=.Center)
					_ = alicorn.visual_part_attach(ctx, face, owner,
						alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
					ui.text(ctx, fmt.tprintf("%.0f%%", app.gain*100), size=14,
						text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
					alicorn.surface_end(ctx)
				}
				alicorn.grid_end(ctx)
			}
			alicorn.button_end(ctx)
		}
		ui.text(ctx, "OUTPUT", size=11, color=alicorn.style_color(ctx, .Muted_Text), decorative=true)
	}
}

gallery_controls :: proc(app: ^App, ctx: ^ui.UI) {
	gallery_section_intro(
		ctx,
		"Controls",
		"A controlled text field with application validation, pointer-bound checkbox and slider, and a select popup with a disabled option.",
	)

	if gallery_section_columns(ctx) {
		if ui.column(ctx, grow=gallery_section_column_grow(ctx), gap=12) {
			if ui.panel(ctx, key=alicorn.key_string("controls-profile"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Profile form") {
				gallery_card_title(ctx, "Profile form")
				ui.text(
					ctx,
					"ui.text_field emits a visible label and binds the same label to the field's accessible name.",
					size=11,
					color=alicorn.style_color(ctx, .Muted_Text),
				)
				_ = ui.text_field(ctx, "Display name", &app.name, key="gallery-name", width=-1, height=34)
				if app.name_invalid {
					_ = alicorn.semantic_augment(
						ctx,
						description="Display name is required before the sample can be saved.",
						states_add=alicorn.semantic_states_add({}, .Invalid),
					)
				}
				if ui.row(ctx, gap=8, align=.Center) {
					if ui.button(ctx, "Validate", key="controls-validate", width=100, height=30, variant=.Primary) {
						app.name_invalid = len(app.name.text) == 0
					}
					if ui.button(ctx, "Reset", key="controls-reset", width=88, height=30, variant=.Quiet) {
						_ = ui.text_buffer_set(&app.name, "Alicorn")
						app.name_invalid = false
					}
					if app.name_invalid {
						ui.text(ctx, "Name is required", size=12, color=alicorn.style_color(ctx, .Danger))
					} else {
						ui.text(ctx, fmt.tprintf("Stored: %s", app.name.text), size=12,
							color=alicorn.style_color(ctx, .Muted_Text))
					}
				}
				ui.checkbox(ctx, "Email me about updates", &app.notifications)
				_ = ui.checkbox(ctx, "Disabled option", &app.notifications, key="controls-disabled-check",
					disabled=true)
			}

			if ui.panel(ctx, key=alicorn.key_string("controls-status"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Application-owned values") {
				gallery_card_title(ctx, "Application-owned values")
				ui.text(ctx, fmt.tprintf("Name: %s", app.name.text), size=12)
				ui.text(ctx, fmt.tprintf("Notifications: %s", "on" if app.notifications else "off"), size=12)
				ui.text(ctx, fmt.tprintf("Gain: %.0f%% · Density key: %d", app.gain*100, app.density_key), size=12)
				ui.text(
					ctx,
					"Nothing here is stored by Alicorn. Controls report changes; the app struct is the source of truth.",
					size=11,
					color=alicorn.style_color(ctx, .Muted_Text),
				)
			}
		}

		if ui.column(ctx, grow=gallery_section_column_grow(ctx), gap=12) {
			if ui.panel(ctx, key=alicorn.key_string("controls-values"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Ranged and discrete values") {
				gallery_card_title(ctx, "Ranged and discrete values")
				_ = ui.slider_f32(ctx, "Gain", &app.gain, 0, 1, step=0.05, key="controls-gain",
					width=-1, height=40)
				// Add a human-readable value immediately after the slider while
				// preserving its numeric range and step for assistive technology.
				_ = alicorn.semantic_range_value_text(ctx, fmt.tprintf("%.0f percent", app.gain*100))
				ui.text(ctx, fmt.tprintf("Gain value: %.0f%%", app.gain*100), size=12,
					color=alicorn.style_color(ctx, .Muted_Text))
				if ui.panel(ctx, key="controls-semantic-adjustment", padding=12, gap=8,
					align=.Center,
					fill=alicorn.style_color(ctx, .Subtle_Surface),
					radius=8,
					label="Content-sized semantic adjustment",
					sizing=ui.sizing(width=ui.fit_content(), max_width=ui.logical(360)),
				) {
					gallery_card_title(ctx, "Custom output gain")
					gallery_output_gain_dial(app, ctx)
					ui.text(ctx, "Tab to focus · arrows adjust · drag vertically · screen readers can set a value.",
						size=11, color=alicorn.style_color(ctx, .Muted_Text))
				}

				ui.text(ctx, "Density", size=12)
				options := [4]alicorn.Select_Option{
					{key=1, label="Compact"},
					{key=2, label="Comfortable"},
					{key=3, label="Spacious"},
					{key=4, label="Custom theme only", disabled=true},
				}
				choice := alicorn.select_control(
					ctx,
					"controls-density",
					"Density",
					options[:],
					app.density_key,
					style=ui.layout_style(width=-1, height=36),
				)
				if choice.changed { app.density_key = choice.selected_key }
				ui.text(
					ctx,
					"Select owns its anchored listbox, type-ahead, keyboard navigation, dismissal, and focus restoration.",
					size=11,
					color=alicorn.style_color(ctx, .Muted_Text),
				)
			}

			if ui.panel(ctx, key=alicorn.key_string("controls-keyboard"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Keyboard and focus") {
				gallery_card_title(ctx, "Keyboard and focus")
				ui.text(ctx, "• Tab / Shift+Tab traverse focusable controls", size=12)
				ui.text(ctx, "• Space toggles a checkbox and activates a button", size=12)
				ui.text(ctx, "• Arrow keys move a focused slider; Home/End jump to bounds", size=12)
				ui.text(ctx, "• The select popup handles Up/Down, Home/End, type-ahead, Enter, Escape, and Tab", size=12)
				ui.text(ctx, "• Text fields use the native text-input, IME, and selection path", size=12)
				ui.text(
					ctx,
					"Focus paint is separate from semantic focus. The inspector (F9) shows both retained state and causes.",
					size=11,
					color=alicorn.style_color(ctx, .Muted_Text),
				)
			}

			if ui.panel(ctx, key=alicorn.key_string("controls-limits"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Behavior limits") {
				gallery_card_title(ctx, "Behavior limits")
				ui.text(ctx, "• ui.checkbox and ui.slider_f32 adopt changes directly; use runtime value-returning controls when a proposed value must be transformed first.", size=12)
				ui.text(ctx, "• Validation is app-owned. This sample adds the Invalid semantic state only after Validate is pressed.", size=12)
				ui.text(ctx, "• The disabled option is skipped by pointer and keyboard selection.", size=12)
				ui.text(ctx, "• There is no mask, password, or multi-line field in this release.", size=12)
			}
		}
	}
}
