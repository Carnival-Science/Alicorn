package main

import "core:fmt"
import "core:os"
import "core:time"
import alicorn "alicorn:runtime"

layout_settings_dialog_section :: proc(ui: ^alicorn.UI, index: int, title, body: string) {
	alicorn.container_begin(ui, .Container, key=alicorn.key_pair(u64(index+1), 0x2652),
		style=alicorn.layout_style(.Column, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, padding=12, gap=7))
	_ = alicorn.text(ui, title, key=alicorn.key_pair(u64(index+1), 0x2653),
		style=alicorn.layout_style(.Row, height=24))
	_ = alicorn.text(ui, body, key=alicorn.key_pair(u64(index+1), 0x2655),
		style=alicorn.layout_style(.Row, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT),
		text_style=alicorn.Text_Style{overflow=.Wrap})
	alicorn.container_begin(ui, .Container, key=alicorn.key_pair(u64(index+1), 0x2654),
		style=alicorn.layout_style(.Row, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, gap=8, align=.Center))
	_ = alicorn.text(ui, "Preference", key=alicorn.key_pair(u64(index+1), 0x2656),
		style=alicorn.layout_style(.Row, width=128, height=24))
	_ = alicorn.text(ui, "Default", key=alicorn.key_pair(u64(index+1), 0x2657),
		style=alicorn.layout_style(.Row, grow=1, height=24))
	alicorn.container_end(ui)
	alicorn.container_end(ui)
}

layout_settings_dialog_describe :: proc(rt: ^alicorn.Runtime, buffer: ^alicorn.Text_Field_Buffer) {
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, key=alicorn.key_string("phase2a-settings-root"),
		style=alicorn.layout_style(.Column, width=rt.viewport.w, height=rt.viewport.h))
	alicorn.container_end(&ui)
	panel_width := min(1440, max(rt.viewport.w-48, 1))
	panel_height := min(1040, max(rt.viewport.h-48, 1))
	_ = alicorn.modal_overlay_begin(&ui, alicorn.key_string("phase2a-settings-overlay"),
		style=alicorn.layout_style(.Column, width=-1, height=-1, grow=1, align=.Center, justify=.Center))
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("phase2a-settings-dialog"),
		style=alicorn.layout_style(.Column, width=panel_width, height=panel_height, padding=18, gap=10, clip=true))
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("phase2a-settings-header"),
		style=alicorn.layout_style(.Row, width=-1, height=44, align=.Center))
	_ = alicorn.text(&ui, "Settings", key=alicorn.key_string("phase2a-settings-title"),
		style=alicorn.layout_style(.Row, grow=1, height=30))
	_ = alicorn.text(&ui, "Done", key=alicorn.key_string("phase2a-settings-done"),
		style=alicorn.layout_style(.Row, width=72, height=32))
	alicorn.container_end(&ui)
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("phase2a-settings-body"),
		style=alicorn.layout_style(.Column, width=-1, grow=1, gap=10, clip=true))
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("phase2a-settings-category"),
		style=alicorn.layout_style(.Row, width=-1, height=44, gap=8))
	categories := [4]string{"Appearance", "Editor", "Workspace", "Accessibility"}
	for index in 0..<len(categories) {
		category := categories[index]
		_ = alicorn.button(&ui, category, key=alicorn.key_pair(u64(index+1), 0x2658),
			style=alicorn.layout_style(.Row, grow=1, height=44))
	}
	alicorn.container_end(&ui)
	scroll_height := max(panel_height-208, 180)
	scroll := alicorn.scroll_region_begin(&ui, key=alicorn.key_string("phase2a-settings-scroll"),
		content_height=920, line_height=32,
		style=alicorn.layout_style(.Column, width=-1, height=scroll_height, clip=true),
		label="settings-scroll", axes=.Vertical, scrollbars=.Always)
	alicorn.container_begin(&ui, .Virtual_List, key=alicorn.key_string("phase2a-settings-form"),
		style=alicorn.layout_style(.Column, width=-1, height=920, gap=10),
		scroll_offset_y=scroll.offset_y, layout_scroll_offset_y=scroll.offset_y)
	_ = alicorn.text(&ui, "Editor preferences", key=alicorn.key_string("phase2a-settings-page-title"),
		style=alicorn.layout_style(.Row, height=30))
	_ = alicorn.text(&ui,
		"Configure editing, navigation, recovery, and display behavior. Larger text is enabled for this compact-window measurement.",
		key=alicorn.key_string("phase2a-settings-intro"),
		style=alicorn.layout_style(.Row, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT),
		text_style=alicorn.Text_Style{overflow=.Wrap})
	layout_settings_dialog_section(&ui, 0, "Typography", "Use the selected editor font and enlarged text for document content and controls.")
	layout_settings_dialog_section(&ui, 1, "Editing", "Preserve selections and indentation while wrapping long lines in narrow editor columns.")
	layout_settings_dialog_section(&ui, 2, "Navigation", "Keep keyboard focus visible when moving through nested panels and long settings groups.")
	layout_settings_dialog_section(&ui, 3, "Recovery", "Save drafts periodically and restore the last known good document state after interruption.")
	layout_settings_dialog_section(&ui, 4, "Display", "Use compact spacing where possible while keeping controls readable at increased text scale.")
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("phase2a-settings-filter-row"),
		style=alicorn.layout_style(.Row, width=-1, height=44, gap=8))
	_ = alicorn.text(&ui, "Find a preference", key=alicorn.key_string("phase2a-settings-filter-label"),
		style=alicorn.layout_style(.Row, width=128, height=24))
	_ = alicorn.text_field_controlled(&ui, buffer, key=alicorn.key_string("phase2a-settings-filter"),
		style=alicorn.layout_style(.Row, grow=1, min_width=48), text_style=alicorn.Text_Style{overflow=.Wrap})
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.scroll_region_end(&ui)
	alicorn.container_end(&ui)
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("phase2a-settings-footer"),
		style=alicorn.layout_style(.Row, width=-1, height=44, gap=12, align=.Center))
	_ = alicorn.text(&ui, "Changes apply immediately", key=alicorn.key_string("phase2a-settings-footer-note"),
		style=alicorn.layout_style(.Row, grow=1, height=24))
	_ = alicorn.button(&ui, "Done", key=alicorn.key_string("phase2a-settings-footer-done"),
		style=alicorn.layout_style(.Row, width=96, height=44))
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.modal_overlay_end(&ui)
	alicorn.end_frame(&ui)
}

layout_settings_dialog_benchmark :: proc(sample_count: int) {
	width_samples: [2][SAMPLES]i64
	last_metrics: [2]Layout_Bench_Metrics
	for sample in 0..<sample_count {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 800})
		rt.root_text_scale = 1.5
		if !alicorn.text_engine_load_font(&rt.text_engine, #load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")) {
			fmt.eprintln("settings layout benchmark could not load its fixture font")
			os.exit(1)
		}
		buffer, ok := alicorn.text_field_buffer_init("Find a preference", rt.persistent_allocator)
		if !ok { fmt.eprintln("settings layout benchmark text buffer allocation failed"); os.exit(1) }
		layout_settings_dialog_describe(&rt, &buffer)
		widths := [2]f32{520, 440}
		for resize_index in 0..<len(widths) {
			width := widths[resize_index]
			before := rt.stats
			started := time.now()
			rt.viewport = alicorn.Rect{0, 0, width, 800}
			alicorn.invalidate_root(&rt, "settings dialog timing resize")
			layout_settings_dialog_describe(&rt, &buffer)
			width_samples[resize_index][sample] = time.duration_nanoseconds(time.since(started))
			last_metrics[resize_index] = layout_bench_metrics(&rt, before)
		}
		alicorn.text_field_buffer_destroy(&buffer)
		alicorn.destroy_runtime(&rt)
	}
	for index in 0..<2 {
		layout_bench_sort(width_samples[index][:sample_count])
		width := 520 if index == 0 else 440
		fmt.println("LAYOUT_COMPOSITION_SETTINGS",
			"text_scale", 1.5,
			"width", width,
			"samples", sample_count,
			"resize_ns_p50", layout_bench_percentile(width_samples[index][:sample_count], 50),
			"resize_ns_p95", layout_bench_percentile(width_samples[index][:sample_count], 95),
			"measure", last_metrics[index].measure,
			"signature_nodes", last_metrics[index].signature_nodes,
			"signature_children", last_metrics[index].signature_children,
			"scope_checks", last_metrics[index].content_scope_checks)
	}
}
