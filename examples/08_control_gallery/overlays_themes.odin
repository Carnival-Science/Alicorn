package main

// Overlays, commands, motion, and themes. The modal, context menu, and tooltip
// are described after the ordinary root; motion is paint-only; theme selection
// is a scoped Style_Environment with one optional live-reloaded custom theme.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

gallery_color_role_row :: proc(ctx: ^ui.UI, captions: []Color_Role_Caption) {
	if len(captions) == 0 { return }
	available_width := ctx.runtime.viewport.w-72
	if available_width < 76 { available_width = 76 }
	items_per_row := clamp(int((available_width+8)/84), 1, len(captions))
	for start := 0; start < len(captions); start += items_per_row {
		end := min(start+items_per_row, len(captions))
		row_key := u64(int(captions[start].role))+8000
		if ui.row(ctx, key=ui.key_u64(row_key), gap=8, align=.Center) {
			for caption in captions[start:end] {
				if ui.column(ctx, key=ui.key_u64(u64(int(caption.role))+4000), width=76, gap=3,
					label=caption.label) {
					_ = ui.box(ctx, key=ui.key_u64(u64(int(caption.role))+5000), width=76, height=18,
						fill=alicorn.style_color(ctx, caption.role), radius=3,
						stroke=ui.border(1, alicorn.style_color(ctx, .Border)))
					ui.text(ctx, caption.label, key=ui.key_u64(u64(int(caption.role))+6000), size=9,
						decorative=true, color=alicorn.style_color(ctx, .Muted_Text))
				}
			}
		}
	}
}

gallery_motion_demo :: proc(app: ^App, ctx: ^ui.UI) {
	labels := [3]string{"Library", "Editor", "Settings"}
	button_width := f32(96) if ctx.runtime.viewport.w < 520 else 112
	if ui.row(ctx, gap=8, align=.Center) {
		for label, index in labels {
			if ui.button(
				ctx,
				label,
				key=ui.key_u64(u64(index+1)),
				width=button_width,
				height=32,
				state=alicorn.Button_State{selected=app.motion_choice == index},
			) {
				app.motion_choice = index
			}
		}
	}
	if ui.row(ctx, height=4, gap=0, label="gallery-motion-track") {
		indicator := alicorn.container_begin(
			ctx,
			.Container,
			label="decorative motion indicator",
			key="gallery-motion-indicator",
			style=ui.layout_style(.Row, width=button_width, height=4),
			color=alicorn.style_color(ctx, .Accent),
		)
		if indicator != 0 {
			target_x := f64(app.motion_choice)*f64(button_width+8)
			status := ui.motion(
				ctx,
				indicator,
				ui.Motion_Target{translation=ui.Motion_Vector2{target_x, 0}, has_translation=true},
			)
			if status != .Ok {
				ui.text(ctx, fmt.tprintf("Motion target rejected: %v", status), size=11)
			}
			alicorn.container_end(ctx)
		}
	}
}

gallery_theme_picker :: proc(app: ^App, ctx: ^ui.UI) {
	compact := ctx.runtime.viewport.w < 520
	rows := 1 if !compact else 2
	for row_index in 0..<rows {
		if ui.row(ctx, key=ui.key_u64(u64(0x25A0+row_index)), gap=8, align=.Center) {
			start := row_index*2 if compact else 0
			end := start+2 if compact else 4
			for index in start..<end {
				switch index {
				case 0:
					if ui.button(ctx, "Ember", key="theme-ember", width=72, height=30,
						state=alicorn.Button_State{selected=app.theme_choice == .Ember}) {
						gallery_choose_theme(app, ctx, .Ember)
					}
				case 1:
					if ui.button(ctx, "Default", key="theme-default", width=74, height=30,
						state=alicorn.Button_State{selected=app.theme_choice == .Default}) {
						gallery_choose_theme(app, ctx, .Default)
					}
				case 2:
					if ui.button(ctx, "Paper", key="theme-light", width=72, height=30,
						state=alicorn.Button_State{
							selected=app.theme_choice == .Light,
							disabled=app.light_theme == 0,
						}) {
						gallery_choose_theme(app, ctx, .Light)
					}
				case 3:
					if ui.button(ctx, "Custom JSON", key="theme-custom", width=108, height=30,
						state=alicorn.Button_State{
							selected=app.theme_choice == .Custom,
							disabled=app.registered_theme == 0,
						}) {
						gallery_choose_theme(app, ctx, .Custom)
					}
				}
			}
		}
	}
	if ui.button(ctx, "Reload theme.json", key="theme-reload", width=150, height=30,
		state=alicorn.Button_State{disabled=app.compiling}, variant=.Primary) {
		app.theme_choice_explicit = false
		gallery_start_compile(app)
	}
	status := gallery_theme_status_text(app)
	if len(status) == 0 { status = "Custom theme is loading." }
	ui.text(ctx, status, size=11, color=alicorn.style_color(ctx, .Muted_Text))
}

gallery_style_source_name :: proc(source: Gallery_Style_Source) -> string {
	switch source {
	case .Runtime_Theme_Token: return "Runtime theme token"
	case .Button_Recipe: return "Button recipe"
	case .Control_Metric: return "Control metric"
	case .Application_Text_Style: return "Application Text_Style"
	case .Application_Layout_Style: return "Application Layout_Style"
	}
	return "unknown"
}

gallery_typed_style_preview :: proc(app: ^App, ctx: ^ui.UI) {
	if app.registered_theme == 0 { return }
	scope := alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=app.registered_theme})
	preview_region, reused := alicorn.region_begin(
		ctx,
		"gallery-typed-style-preview",
		app.typed_style_generation,
		style=ui.layout_style(.Column, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=8),
	)
	if preview_region != 0 && !reused {
		if ui.panel(ctx, key="gallery-typed-style-sample", padding=app.typed_style_active.padding,
			gap=8, fill=alicorn.style_color(ctx, .Surface), radius=8,
			stroke=ui.border(1, alicorn.style_color(ctx, .Border)), label="Typed style preview") {
			ui.text(ctx, "Application-owned typography and layout", size=app.typed_style_active.font_size,
				color=alicorn.style_color(ctx, .Muted_Text))
			_ = ui.button(
				ctx,
				"Hover, focus, or press this Button",
				key="typed-style-preview-button",
				variant=.Primary,
				text_style=alicorn.Text_Style{font_size=app.typed_style_active.font_size, overflow=.Ellipsis},
			)
			ui.text(ctx, fmt.tprintf("Button metric %.0f px · panel padding %.0f px", app.typed_style_active.button_height, app.typed_style_active.padding),
				size=11, color=alicorn.style_color(ctx, .Muted_Text))
		}
	}
	alicorn.region_end(ctx, preview_region, reused, 0)
	if scope.active { alicorn.style_environment_pop(ctx, scope) }
}

gallery_typed_style_editor :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, key=alicorn.key_string("themes-typed-style"), padding=12, gap=8,
		stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Typed style candidate") {
		gallery_card_title(ctx, "Typed style candidate · experimental")
		ui.text(ctx, "Runtime theme values and application description values are staged together, then adopted after this frame.",
			size=11, color=alicorn.style_color(ctx, .Muted_Text))

		if !app.active_output.ok {
			ui.text(ctx, "Waiting for the first valid theme.json candidate.", size=12,
				color=alicorn.style_color(ctx, .Muted_Text))
		} else {
			color_names := [4]string{"Ocean", "Coral", "Plum", "Moss"}
			color_values := [4]alicorn.Color{
				{0.30, 0.56, 0.82, 1},
				{0.82, 0.34, 0.25, 1},
				{0.58, 0.36, 0.78, 1},
				{0.25, 0.59, 0.43, 1},
			}
			ui.text(ctx, "Primary Button fill · Runtime theme token", size=11)
			items_per_row := 2 if ctx.runtime.viewport.w < 520 else len(color_values)
			for start := 0; start < len(color_values); start += items_per_row {
				end := min(start+items_per_row, len(color_values))
				if ui.row(ctx, key=ui.key_u64(u64(0x2540+start)), gap=6, align=.Center) {
					for index in start..<end {
						color := color_values[index]
						if ui.button(ctx, color_names[index], key=ui.key_u64(u64(0x2520+index)), width=76, height=28,
							state=alicorn.Button_State{selected=app.typed_style_draft.fill == color}, variant=.Toolbar) {
							app.typed_style_draft.fill = color
						}
						_ = ui.box(ctx, key=ui.key_u64(u64(0x2530+index)), width=18, height=18, fill=color,
							radius=4, stroke=ui.border(1, alicorn.style_color(ctx, .Border)))
					}
				}
			}
			_ = ui.slider_f32(ctx, "Primary Button radius", &app.typed_style_draft.radius, 0, 16,
				step=1, key="typed-style-radius", width=-1, height=36)
			_ = ui.slider_f32(ctx, "Button preferred height", &app.typed_style_draft.button_height, 32, 48,
				step=2, key="typed-style-button-height", width=-1, height=36)
			_ = ui.slider_f32(ctx, "Preview font size", &app.typed_style_draft.font_size, 10, 24,
				step=1, key="typed-style-font-size", width=-1, height=36)
			_ = ui.slider_f32(ctx, "Preview panel padding", &app.typed_style_draft.padding, 4, 24,
				step=2, key="typed-style-padding", width=-1, height=36)
			_ = ui.slider_f32(ctx, "Primary hover duration (ms)", &app.typed_style_draft.hover_duration_ms, 0, 500,
				step=30, key="typed-style-duration", width=-1, height=36)

			if ui.row(ctx, gap=8, align=.Center) {
				if ui.button(ctx, "Apply candidate", key="typed-style-apply", width=140, height=30,
					state=alicorn.Button_State{disabled=!app.active_output.ok}, variant=.Primary) {
					_ = gallery_typed_style_stage(app)
				}
				if ui.button(ctx, "Reset draft", key="typed-style-reset", width=100, height=30, variant=.Quiet) {
					app.typed_style_draft = app.typed_style_active
				}
				ui.text(ctx, fmt.tprintf("Generation %d", app.typed_style_generation), size=11,
					color=alicorn.style_color(ctx, .Muted_Text))
			}

			gallery_typed_style_preview(app, ctx)

			inspection := app.typed_style_inspection
			ui.text(ctx, "Passive after-frame snapshot; diagnostic text refreshes on an application description, not each paint-only frame.",
				size=10, color=alicorn.style_color(ctx, .Muted_Text))
			if inspection.valid && inspection.target.family == .Button {
				resolved, resolved_ok := inspection.target.payload.(alicorn.Button_Resolved_Style)
				if resolved_ok {
					ui.text(ctx, fmt.tprintf("Resolved fill target: rgba(%.2f, %.2f, %.2f, %.2f) · source %s",
						resolved.surface.r, resolved.surface.g, resolved.surface.b, resolved.surface.a,
						gallery_style_source_name(app.typed_style_provenance.fill)), size=11)
					ui.text(ctx, fmt.tprintf("Resolved radius target: %.1f · source %s",
						resolved.shape.corner_radius, gallery_style_source_name(app.typed_style_provenance.radius)), size=11)
				}
				if inspection.presented.has_surface_fill {
					presented := inspection.presented.surface_fill
					ui.text(ctx, fmt.tprintf("Retained presentation sample: rgba(%.2f, %.2f, %.2f, %.2f) · cache %v",
						presented.r, presented.g, presented.b, presented.a, inspection.cache_state), size=11)
				}
				if inspection.transition.valid {
					transition := inspection.transition
					state := "settled"
					if transition.surface_active { state = "active" }
					ui.text(ctx, fmt.tprintf("Hover fill transition: %s · %d ms · response %v · easing %v",
						state, transition.surface_duration_ns/1_000_000, transition.surface_response,
						transition.surface_easing), size=11)
				}
			}
			ui.text(ctx, fmt.tprintf("Radius: %s · height: %s · hover: %s · font: %s · padding: %s",
				gallery_style_source_name(app.typed_style_provenance.radius),
				gallery_style_source_name(app.typed_style_provenance.button_height),
				gallery_style_source_name(app.typed_style_provenance.hover_duration),
				gallery_style_source_name(app.typed_style_provenance.font_size),
				gallery_style_source_name(app.typed_style_provenance.padding)), size=10,
				color=alicorn.style_color(ctx, .Muted_Text))
			ui.text(ctx, fmt.tprintf("Adoption %.2f ms · describe %d · reconcile %d · measure %d · shape %d · layout %d · paint %d · compose %d",
				app.typed_style_last_adoption_ms,
				app.typed_style_stage_counters.descriptions,
				app.typed_style_stage_counters.reconcile_nodes,
				app.typed_style_stage_counters.measure_requests,
				app.typed_style_stage_counters.text_shapes,
				app.typed_style_stage_counters.layout_nodes,
				app.typed_style_stage_counters.paint_nodes,
				app.typed_style_stage_counters.composition_nodes), size=10,
				color=alicorn.style_color(ctx, .Muted_Text))
		}
	}
}

gallery_accent_demo :: proc(ctx: ^ui.UI) {
	compact := ctx.runtime.viewport.w < 520
	if compact {
		if ui.column(ctx, gap=8) {
			if ui.row(ctx, key="themes-accent-controls", gap=12, align=.Center) {
				gallery_accent_demo_controls(ctx)
			}
			ui.text(ctx, "A subtree-local accent override; no theme registration is needed.",
				key="themes-accent-description",
				size=11, color=alicorn.style_color(ctx, .Muted_Text),
				text_style=alicorn.Text_Style{overflow=.Wrap})
		}
	} else if ui.row(ctx, gap=12, align=.Center) {
		gallery_accent_demo_controls(ctx)
		ui.text(ctx, "A subtree-local accent override; no theme registration is needed.",
			key="themes-accent-description",
			size=11, color=alicorn.style_color(ctx, .Muted_Text))
	}
}

gallery_accent_demo_controls :: proc(ctx: ^ui.UI) {
	scope := alicorn.style_environment_push(ctx, alicorn.Style_Environment{
		accent=alicorn.style_accent(ui.rgb(0xE07A3F)),
	})
	_ = ui.button(ctx, "Scoped accent", key="accent-demo-button", width=140, height=30, variant=.Primary)
	_ = ui.box(ctx, key="accent-demo-swatch", width=30, height=18,
		fill=alicorn.style_color(ctx, .Accent), radius=4)
	if scope.active { alicorn.style_environment_pop(ctx, scope) }
}

gallery_overlays_section :: proc(app: ^App, ctx: ^ui.UI) {
	gallery_section_intro(
		ctx,
		"Overlays & commands",
		"Application-owned modal state, delayed tooltips, notices, a context menu, and native View/Help menu integration.",
	)

	if gallery_section_columns(ctx) {
		if ui.column(ctx, grow=gallery_section_column_grow(ctx), gap=12) {
			if ui.panel(ctx, key=alicorn.key_string("overlays-modal"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Modal surface") {
				gallery_card_title(ctx, "Modal surface")
				ui.text(ctx, "The overlay paints above the workspace and confines pointer, wheel, and tab focus until removed.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
				opener, clicked := alicorn.button_ex(
					ctx,
					"Open confirmation dialog",
					key="open-dialog",
					style=ui.layout_style(width=220, height=32),
					variant=.Primary,
				)
				if clicked {
					app.dialog_opener = opener
					app.dialog_open = true
					alicorn.context_menu_close(ctx.runtime)
				}
			}

			if ui.panel(ctx, key=alicorn.key_string("overlays-context"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Context menu") {
				gallery_card_title(ctx, "Context menu · single level")
				ui.text(ctx, "The button opens a menu anchored to the focused control; the runtime restores focus when it closes.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
				if alicorn.context_menu_is_open(ctx.runtime) {
					ui.text(ctx, "Context menu is open.", size=12, color=alicorn.style_color(ctx, .Accent))
				}
				if ui.button(ctx, "Open context menu", key="open-context-menu", width=190, height=30) {
					if !alicorn.context_menu_open_for_focused(ctx.runtime) {
						gallery_command_status_set(app, "Context menu could not anchor to a focused control.")
					}
				}
				command_status := gallery_command_status_text(app)
				if len(command_status) == 0 {
					command_status = "Choose a menu item; the app receives an Action_ID."
				}
				ui.text(ctx, command_status, size=11,
					color=alicorn.style_color(ctx, .Muted_Text))
			}

			if ui.panel(ctx, key=alicorn.key_string("overlays-notice"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Notices") {
				gallery_card_title(ctx, "Notices · independent overlay")
				ui.text(ctx, "Persistent notices remain until the application dismisses them; errors announce assertively.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
				if ui.row(ctx, gap=8) {
					if ui.button(ctx, "Show status notice", key="post-notice", width=160, height=30) {
						app.pending_notice = true
					}
					if ui.button(ctx, "Dismiss notices", key="dismiss-notice", width=140, height=30, variant=.Quiet) {
						app.pending_notice_dismiss = true
					}
				}
			}
		}

		if ui.column(ctx, grow=gallery_section_column_grow(ctx), gap=12) {
			if ui.panel(ctx, key=alicorn.key_string("overlays-tooltip"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Tooltip") {
				gallery_card_title(ctx, "Delayed tooltip")
				_ = ui.button(ctx, "Hover for help", key="tooltip-target", width=160, height=30)
				_ = alicorn.tooltip(ctx, "Tooltips wait for a one-shot hover deadline and never take focus.", 350)
				ui.text(ctx, "The popup is pointer-transparent and dismisses on press, keyboard input, or focus loss.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
			}

			if ui.panel(ctx, key=alicorn.key_string("overlays-menu"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Native menu") {
				gallery_card_title(ctx, "Native View and Help menus")
				ui.text(ctx, "View · sections with Primary+1 … Primary+7 shortcuts", size=12)
				ui.text(ctx, "View · Reload theme.json with Primary+R", size=12)
				ui.text(ctx, "Help · About posts the persistent notice from the app", size=12)
				ui.text(ctx, "Menu labels and structure are snapshotted by the host; app-owned Action_State is read when the menu opens.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
			}

			if ui.panel(ctx, key=alicorn.key_string("overlays-limits"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Overlay boundaries") {
				gallery_card_title(ctx, "Overlay boundaries")
				ui.text(ctx, "• Modals require application-owned dismissal and focus restoration.", size=12)
				ui.text(ctx, "• Context menus are single-level: no submenu, checkmark, or embedded widgets.", size=12)
				ui.text(ctx, "• Notices retain at most four entries and deduplicate stable IDs.", size=12)
				ui.text(ctx, "• Select popups paint above notices and own pointer input where they overlap.", size=12)
				ui.text(ctx, "• Native dialogs, file drop, and clipboard remain host services outside this example.", size=12)
			}
		}
	}
}

gallery_motion_themes :: proc(app: ^App, ctx: ^ui.UI) {
	gallery_section_intro(
		ctx,
		"Motion & themes",
		"Try retained motion, switch palettes, and preview changes to the JSON theme.",
	)

	if gallery_section_columns(ctx) {
		if ui.column(ctx, grow=gallery_section_column_grow(ctx), gap=12) {
			if ui.panel(ctx, key=alicorn.key_string("themes-motion"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Retained motion") {
				gallery_card_title(ctx, "Retained motion · decorative indicator")
				gallery_motion_demo(app, ctx)
				ui.text(ctx, "Click a tab: only the decorative marker retargets. Layout, hit geometry, and semantics stay authoritative.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
				ui.text(ctx, "Reduced-motion policy is a theme input; the native host imports supported system preferences.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
			}

			if ui.panel(ctx, key=alicorn.key_string("themes-choice"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Theme variants") {
				gallery_card_title(ctx, "Theme variants · scoped Style_Environment")
				gallery_theme_picker(app, ctx)
				ui.text(ctx, "Ember and Paper are registered in code. A worker compiles the Custom JSON palette.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
				ui.text(ctx, "Theme changes invalidate paint only when colors change; metric changes request a new description.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
			}

			if ui.panel(ctx, key=alicorn.key_string("themes-accent"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Scoped accent") {
				gallery_card_title(ctx, "Scoped accent override")
				gallery_accent_demo(ctx)
			}
		}

		if ui.column(ctx, grow=gallery_section_column_grow(ctx), gap=12) {
			if ui.panel(ctx, key=alicorn.key_string("themes-palette"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Semantic color palette") {
				gallery_card_title(ctx, "Semantic color palette · active theme")
				gallery_color_role_row(ctx, GALLERY_COLOR_ROLES[0:6])
				gallery_color_role_row(ctx, GALLERY_COLOR_ROLES[6:12])
				gallery_color_role_row(ctx, GALLERY_COLOR_ROLES[12:18])
				ui.text(ctx, "Controls resolve roles through the active recipe; the inspector records the chosen token and source.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
			}
			gallery_typed_style_editor(app, ctx)

			if ui.panel(ctx, key=alicorn.key_string("themes-live"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Live JSON reload") {
				gallery_card_title(ctx, "Live JSON reload · experimental")
				ui.text(ctx, "Edit examples/08_control_gallery/theme.json, then choose Reload theme.json or press Primary+R.",
					size=12)
				ui.text(ctx, "Color values may change. Token names, role bindings, lengths, recipes, and materials must stay fixed.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
				ui.text(ctx, "Invalid JSON or an incompatible candidate leaves the last good palette active; status appears above.",
					size=11, color=alicorn.style_color(ctx, .Muted_Text))
			}

			if ui.panel(ctx, key=alicorn.key_string("themes-limits"), padding=12, gap=8, stroke=ui.border(1, alicorn.style_color(ctx, .Border)), radius=8, label="Theme boundaries") {
				gallery_card_title(ctx, "Theme boundaries")
				ui.text(ctx, "• Theme IDs remain stable; candidate replacement prepares owned values before adoption between frames.", size=12)
				ui.text(ctx, "• Extension roles are component-owned; core roles receive contrast and transparency adaptation.", size=12)
				ui.text(ctx, "• JSON reload edits color values only; typed Gallery controls separately edit a Button recipe and metric.", size=12)
				ui.text(ctx, "• Font size and padding stay application-owned; there is no automatic watcher or multi-window synchronization.", size=12)
			}
		}
	}
}

gallery_restore_dialog_focus :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	if app == nil || app.dialog_opener == 0 { return }
	if alicorn.focus(rt, app.dialog_opener) {
		app.dialog_focus_restore_attempts = 0
		return
	}
	// The description that consumed Escape still contains the modal subtree.
	// Retry once after the invalidated root has been described without it.
	if app.dialog_focus_restore_attempts == 0 {
		app.dialog_focus_restore_attempts = 1
		_ = alicorn.interaction_after_frame_register(rt, state, gallery_restore_dialog_focus)
	}
}

gallery_close_dialog :: proc(app: ^App, ctx: ^ui.UI, message: string) {
	app.dialog_open = false
	app.dialog_focus_restore_attempts = 0
	gallery_command_status_set(app, message)
	_ = ui.after_frame(ctx, rawptr(app), gallery_restore_dialog_focus)
	alicorn.invalidate_root(ctx.runtime, "gallery dialog dismissed")
}

gallery_delete_selected_record :: proc(app: ^App, ctx: ^ui.UI) {
	if app == nil || ctx == nil { return }
	if app.record_count <= 0 {
		gallery_close_dialog(app, ctx, "There are no records left to delete.")
		return
	}
	deleted_position := -1
	for record_id, position in app.record_ids[:app.record_count] {
		if record_id == app.selected_record {
			deleted_position = position
			break
		}
	}
	if deleted_position < 0 { deleted_position = app.record_count-1 }
	deleted_record := app.record_ids[deleted_position]
	for position in deleted_position..<app.record_count-1 {
		app.record_ids[position] = app.record_ids[position+1]
	}
	app.record_count -= 1
	if app.record_count > 0 {
		app.selected_record = app.record_ids[min(deleted_position, app.record_count-1)]
	} else {
		app.selected_record = 0
	}
	app.renamed_record = false
	gallery_close_dialog(app, ctx, fmt.tprintf("Deleted record %03d from the collection.", deleted_record+1))
}

gallery_context_menu_overlay :: proc(app: ^App, ctx: ^ui.UI) {
	if !alicorn.context_menu_is_open(ctx.runtime) { return }
	if !alicorn.context_menu_begin(ctx, "gallery-context-menu", width=232) { return }
	theme_id := gallery_active_theme(app)
	theme_scope := alicorn.Style_Environment_Scope{}
	if theme_id != 0 {
		theme_scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=theme_id})
	}
	alicorn.context_menu_item(ctx, GALLERY_ACTION_RENAME, "Rename record")
	alicorn.context_menu_item(ctx, GALLERY_ACTION_DUPLICATE, "Duplicate record")
	alicorn.context_menu_separator(ctx)
	alicorn.context_menu_item(ctx, GALLERY_ACTION_DELETE, "Delete record", enabled=false)
	if theme_scope.active { alicorn.style_environment_pop(ctx, theme_scope) }
	action := alicorn.context_menu_end(ctx)
	if action != 0 {
		gallery_apply_command(app, action)
		alicorn.invalidate_root(ctx.runtime, "gallery context command adopted")
	}
}

gallery_dialog_overlay :: proc(app: ^App, ctx: ^ui.UI) {
	overlay := alicorn.modal_overlay_begin(
		ctx,
		"gallery-modal",
		style=ui.layout_style(.Column, align=.Center, justify=.Center),
		backdrop_color=alicorn.Color{0.01, 0.02, 0.04, 0.74},
	)
	if overlay == 0 { return }
	theme_id := gallery_active_theme(app)
	theme_scope := alicorn.Style_Environment_Scope{}
	if theme_id != 0 {
		theme_scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=theme_id})
	}
	_ = alicorn.interaction_scope_register(ctx.runtime, overlay, rawptr(app), alicorn.Interaction_Scope_Options{
		keys={.Escape},
		modal=true,
	})
	for {
		event, found := alicorn.interaction_event_next(ctx.runtime, overlay)
		if !found { break }
		if event.kind == .Key && event.key == .Escape {
			gallery_close_dialog(app, ctx, "Cancelled the modal with Escape and restored focus.")
		}
	}
	if ui.panel(ctx, width=440, height=218, padding=22, gap=12,
		fill=alicorn.style_color(ctx, .Surface),
		stroke=ui.border(1, alicorn.style_color(ctx, .Border)),
		radius=10,
		label="Confirmation dialog",
	) {
		_ = alicorn.semantic_description(
			ctx,
			.Dialog,
			"Confirm record deletion",
			"A modal confirmation with destructive and cancel actions.",
		)
		gallery_card_title(ctx, "Confirm record deletion")
		ui.text(ctx, fmt.tprintf("Record %03d will be removed from the virtual list. This action cannot be undone for this session.", app.selected_record+1),
			size=12, color=alicorn.style_color(ctx, .Muted_Text))
		if ui.row(ctx, gap=8, align=.Center) {
			if ui.button(ctx, "Cancel", key="dialog-cancel", width=110, height=32, variant=.Quiet) {
				gallery_close_dialog(app, ctx, "Cancelled the modal and restored focus.")
			}
			if ui.button(ctx, "Delete", key="dialog-delete", width=110, height=32, variant=.Danger) {
				gallery_delete_selected_record(app, ctx)
			}
			ui.text(ctx, "Escape also dismisses.", size=11,
				color=alicorn.style_color(ctx, .Muted_Text))
		}
	}
	if theme_scope.active { alicorn.style_environment_pop(ctx, theme_scope) }
	alicorn.modal_overlay_end(ctx)
}

gallery_render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if app == nil || ctx == nil { return }
	if app.kit_dialog_state.open {
		gallery_alikit_dialog_overlay(app, ctx)
		return
	}
	if app.dialog_open {
		gallery_dialog_overlay(app, ctx)
		return
	}
	gallery_context_menu_overlay(app, ctx)
}
