package main

// The same AliKit components compile for the native host and for the browser
// WebGPU host. This example deliberately contains no browser-side UI state.

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import kit_dialog "alikit:dialog"
import kit_notices "alikit:notices"
import kit_progress "alikit:progress"
import kit_radio "alikit:radio_group"
import kit_segmented "alikit:segmented"

VIEW_ITEMS := [3]kit_segmented.Item{
	{value=1, label="Waveform"},
	{value=2, label="Spectrum"},
	{value=3, label="Timeline"},
}

QUALITY_OPTIONS := [3]kit_radio.Option{
	{value=1, label="Fast", description="Low-latency preview"},
	{value=2, label="Balanced", description="Everyday rendering"},
	{value=3, label="Studio", description="Highest quality"},
}

App :: struct {
	view_state:     kit_segmented.State,
	view_value:     u64,
	quality_state:  kit_radio.State,
	quality_value:  u64,
	progress_state: kit_progress.State,
	progress_value: f32,
	notice_state:   kit_notices.State,
	notice_visible: bool,
	dialog_state:   kit_dialog.State,
	status:         string,
}

app: App

render_content :: proc(state: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, key=ui.key_string("browser-alikit-root"), padding=24, gap=14) {
		ui.text(ctx, "AliKit · shared WebGPU", size=25,
			text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
		ui.text(ctx, "Real AliKit controls, described in Odin and presented by the browser WebGPU host.",
			size=13, color=alicorn.style_color(ctx, .Muted_Text),
			text_style=alicorn.Text_Style{overflow=.Wrap})

		if ui.panel(ctx, key=ui.key_string("browser-alikit-selection"),
			width=-1, padding=16, gap=10, radius=10, label="AliKit selection controls") {
			ui.text(ctx, "Workspace view", size=16,
				text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
			if event := kit_segmented.control(
				ctx,
				&state.view_state,
				VIEW_ITEMS[:],
				state.view_value,
				kit_segmented.Options{
					accessible_label="Signal workspace view",
					width=280,
					height=38,
					corner_radius=9,
				},
				key=ui.key_string("browser-alikit-view"),
				instance_id=19001,
			); event.kind == .Selection_Proposed {
				state.view_value = event.value
			}
			ui.text(ctx, fmt.tprintf("Selected view: %s", view_name(state.view_value)),
				size=12, color=alicorn.style_color(ctx, .Muted_Text))

			ui.text(ctx, "Render quality", size=16,
				text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
			if event := kit_radio.radio_group(
				ctx,
				&state.quality_state,
				QUALITY_OPTIONS[:],
				state.quality_value,
				kit_radio.Options{
					accessible_label="Render quality",
					orientation=.Horizontal,
					item_height=36,
					item_min_width=76,
					item_gap=4,
					item_padding=6,
				},
				key=ui.key_string("browser-alikit-quality"),
				instance_id=19002,
			); event.kind == .Selection_Proposed {
				state.quality_value = event.value
			}
			ui.text(ctx, fmt.tprintf("Selected quality: %s", quality_name(state.quality_value)),
				size=12, color=alicorn.style_color(ctx, .Muted_Text))
		}

		if ui.panel(ctx, key=ui.key_string("browser-alikit-progress"),
			width=-1, padding=16, gap=10, radius=10, label="AliKit progress controls") {
			ui.text(ctx, "Mixdown render", size=16,
				text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
			kit_progress.progress(
				ctx,
				&state.progress_state,
				f64(state.progress_value),
				0,
				100,
				kit_progress.Options{
					accessible_label="Mixdown render progress",
					width=280,
					track_height=12,
					corner_radius=6,
				},
				key=ui.key_string("browser-alikit-progress-bar"),
				instance_id=19003,
			)
			_ = ui.slider_f32(ctx, "Progress value", &state.progress_value,
				0, 100, step=1, key=ui.key_string("browser-alikit-progress-slider"), height=32)
			if owner, activated := alicorn.button_ex(ctx, "Review export settings",
				key="browser-alikit-dialog-open",
				style=ui.layout_style(.Row, width=210, height=34), variant=.Primary); activated {
				_ = kit_dialog.open_from_node(&state.dialog_state, ctx.runtime, owner)
			}
		}

		if ui.panel(ctx, key=ui.key_string("browser-alikit-notice-panel"),
			width=-1, padding=16, gap=9, radius=10, label="AliKit notice example") {
			ui.text(ctx, "Notice card", size=16,
				text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD})
			if state.notice_visible {
				event := kit_notices.card(
					ctx,
					&state.notice_state,
					kit_notices.Item{
						key=19004,
						title="Mixdown ready",
						message="The preview is rendered and ready to review.",
						severity=.Success,
					},
					kit_notices.Options{width=320},
				)
				if event.kind == .Dismissed { state.notice_visible = false }
			} else {
				ui.text(ctx, "The notice was dismissed.", size=12,
					color=alicorn.style_color(ctx, .Muted_Text))
				if ui.button(ctx, "Restore notice", key=ui.key_string("browser-alikit-notice-restore"),
					width=132, height=32, variant=.Quiet) {
					state.notice_state = {}
					state.notice_visible = true
				}
			}
		}

		if state.status != "" {
			ui.text(ctx, state.status, size=12, color=alicorn.style_color(ctx, .Muted_Text))
		}
	}
}

// The browser host provides an implicit root, so its application callback can
// describe the shared content and modal overlay together.
render_browser :: proc(state: ^App, ctx: ^ui.UI) {
	render_content(state, ctx)
	show_dialog(state, ctx)
}

// The native entry uses the same renderer content behind an application-owned
// root because ui/webgpu.run preserves that authoring contract. Native modal
// overlays are described separately after the root, per the host contract.
render_native :: proc(state: ^App, ctx: ^ui.UI) {
	if alicorn.container_begin(
		ctx,
		.Root,
		label="browser-alikit-native-root",
		key="browser-alikit-native-root",
		style=ui.layout_style(.Column, grow=1),
	) == 0 {
		return
	}
	render_content(state, ctx)
	alicorn.container_end(ctx)
}

render_native_overlays :: proc(state: ^App, ctx: ^ui.UI) {
	show_dialog(state, ctx)
}

show_dialog :: proc(state: ^App, ctx: ^ui.UI) {
	visible, event := kit_dialog.begin(
		ctx,
		&state.dialog_state,
		"Export mixdown",
		kit_dialog.Options{
			description="Save these render settings as a reusable preset.",
			escape=.Cancel,
			backdrop=.Dismiss,
			focus=.Configured,
			focus_key=ui.key_string("browser-alikit-dialog-save"),
			focus_kind=.Button,
			width=340,
			max_height=380,
			padding=20,
			gap=12,
			action_gap=8,
		},
		key=ui.key_string("browser-alikit-dialog"),
		instance_id=19005,
	)
	if !visible {
		if event.kind == .Dismissed {
			state.status = "Export settings dialog dismissed."
		}
		return
	}
	kit_dialog.title(ctx, "Export mixdown")
	kit_dialog.description(ctx, "Your selected view and quality stay application-owned while the dialog is open.")
	if kit_dialog.content_begin(ctx, ui.key_string("browser-alikit-dialog-content")) {
		if ui.panel(ctx, key=ui.key_string("browser-alikit-dialog-summary"),
			width=-1, padding=12, gap=5, radius=8, fill=alicorn.style_color(ctx, .Subtle_Surface),
			label="Export summary") {
			ui.text(ctx, fmt.tprintf("%s · %s", view_name(state.view_value), quality_name(state.quality_value)), size=14)
			ui.text(ctx, fmt.tprintf("Render progress: %.0f%%", state.progress_value), size=12,
				color=alicorn.style_color(ctx, .Muted_Text))
		}
		kit_dialog.content_end(ctx)
	}
	if kit_dialog.action_row_begin(ctx, key=ui.key_string("browser-alikit-dialog-actions")) {
		if kit_dialog.action(ctx, &state.dialog_state, "Cancel", .Cancel,
			key=ui.key_string("browser-alikit-dialog-cancel"), width=96, height=34) {
			state.status = "Export cancelled."
			kit_dialog.dismiss(ctx, &state.dialog_state, .Action)
		}
		if kit_dialog.action(ctx, &state.dialog_state, "Save preset", .Primary,
			key=ui.key_string("browser-alikit-dialog-save"), width=116, height=34) {
			state.status = "Export preset saved for this session."
			kit_dialog.dismiss(ctx, &state.dialog_state, .Action)
		}
		kit_dialog.action_row_end(ctx)
	}
	kit_dialog.end(ctx, &state.dialog_state)
}

view_name :: proc(value: u64) -> string {
	switch value {
	case 2: return "Spectrum"
	case 3: return "Timeline"
	case:
		return "Waveform"
	}
}

quality_name :: proc(value: u64) -> string {
	switch value {
	case 2: return "Balanced"
	case 3: return "Studio"
	case:
		return "Fast"
	}
}
