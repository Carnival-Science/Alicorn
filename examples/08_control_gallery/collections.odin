package main

// Collections: a virtualized file browser, a sortable preset grid, closable
// document tabs, drag-to-arrange, and a plain scroll region. Selection,
// ordering, sorting, and tab lifecycle are all application-owned.

import "core:fmt"
import "core:slice"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Grid_Sort :: struct {
	column: int,
	descending: bool,
}

Preset_Row :: struct {
	name: string,
	waveform: string,
	frequency: f32,
	gain: f32,
}

GALLERY_PRESETS := [6]Preset_Row{
	{"Warm pad", "Harmonic", 220, 0.62},
	{"Sub bass", "Sine", 110, 0.90},
	{"Lead square", "Square", 880, 0.55},
	{"Glass bell", "Sine", 1320, 0.40},
	{"Reed", "Triangle", 440, 0.70},
	{"Pulse arp", "Square", 660, 0.48},
}
GALLERY_GRID_COLUMNS := [4]string{"Preset", "Waveform", "Frequency", "Gain"}

gallery_doc_open_position :: proc(app: ^App, doc_index: int) -> int {
	position := 0
	for doc, index in app.docs {
		if !doc.open { continue }
		if index == doc_index { return position }
		position += 1
	}
	return -1
}

gallery_doc_at_open_position :: proc(app: ^App, position: int) -> int {
	current := 0
	for doc, index in app.docs {
		if !doc.open { continue }
		if current == position { return index }
		current += 1
	}
	return -1
}

gallery_toggle_active_doc_dirty :: proc(app: ^App) {
	if app.active_doc < 0 || app.active_doc >= len(app.docs) { return }
	app.docs[app.active_doc].dirty = !app.docs[app.active_doc].dirty
}

gallery_close_doc :: proc(app: ^App, doc_index: int) {
	if doc_index < 0 || doc_index >= len(app.docs) { return }
	app.docs[doc_index].open = false
	if app.active_doc != doc_index { return }
	app.active_doc = -1
	for doc, index in app.docs {
		if doc.open { app.active_doc = index; break }
	}
}

gallery_reopen_docs :: proc(app: ^App) {
	for index in 0..<len(app.docs) { app.docs[index].open = true }
	if app.active_doc < 0 { app.active_doc = 0 }
}

gallery_document_tabs :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	items: [3]alicorn.Tab_Bar_Item
	count := 0
	for doc, index in app.docs {
		if !doc.open { continue }
		items[count] = alicorn.Tab_Bar_Item{
			key=ui.key_u64(u64(index+1)),
			label=doc.title,
			selected=index == app.active_doc,
			closable=true,
			dirty=doc.dirty,
			tooltip="Close with the tab's close button",
		}
		count += 1
	}
	if count == 0 {
		gallery_caption(ctx, spec, "All documents are closed.", key="empty")
	} else if ui.column(ctx, key="gallery-document-preview") {
		paper := alicorn.style_color(ctx, .Editor_Background)
		result := alicorn.tab_bar(
			ctx,
			"gallery-document-tabs",
			items[:count],
			options=alicorn.Tab_Bar_Options{
				min_tab_width=112, max_tab_width=168, height=spec.button_height+2, gap=2, presentation=.Compact,
				appearance=.Connected, close_policy=.Selected_Or_Hover,
				selected_fill=paper,
				selected_text=alicorn.style_color(ctx, .Text), selected_fill_set=true,
			},
			style=ui.layout_style(.Row, height=spec.button_height+2, clip=true),
		)
		if result.action == .Select {
			doc_index := gallery_doc_at_open_position(app, result.item_index)
			if doc_index >= 0 { app.active_doc = doc_index }
		} else if result.action == .Close {
			doc_index := gallery_doc_at_open_position(app, result.item_index)
			gallery_close_doc(app, doc_index)
		}
		if app.active_doc >= 0 {
			snippets := [3][3]string{
				{`ui.run(&app, render,`, `    title="Control Gallery",`, `    on_after_frame=gallery_after_frame)`},
				{`{`, `  "extends": "alicorn.base",`, `  "colors": { "accent": "#E2AE84" } }`},
				{`# Control Gallery`, ``, `The Signal Workbench opens first.`},
			}
			if ui.panel(ctx, key="document-body", padding=12, gap=2, fill=paper,
				corner_radii={top_right=spec.control_radius, bottom_right=spec.control_radius, bottom_left=spec.control_radius},
				label="Selected document preview") {
				for line, index in snippets[app.active_doc] {
					ui.text(ctx, line, key=ui.key_u64(u64(index+1)), font=.Monospace, size=12, decorative=index > 0)
				}
			}
		}
	}
	if ui.row(ctx, key="document-actions", gap=6, align=.Center) {
		if ui.button(ctx, "Toggle modified", key="doc-toggle-dirty", height=spec.button_height-4, width=150, variant=.Quiet) {
			gallery_toggle_active_doc_dirty(app)
		}
		if ui.button(ctx, "Reopen all", key="doc-reopen", height=spec.button_height-4, width=104, variant=.Quiet) {
			gallery_reopen_docs(app)
		}
	}
}

gallery_reorder_list :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	for item, index in app.order {
		item_id := alicorn.Semantic_ID{namespace=GALLERY_DRAG_NAMESPACE, value=item.id}
		owner, activated := alicorn.button_begin(
			ctx,
			item.label,
			key=ui.key_u64(item.id),
			style=ui.layout_style(.Row, width=-1, height=spec.button_height),
			state=alicorn.Button_State{selected=index == app.selected_order},
			content_style=alicorn.button_content_style(.Start, .Center, padding_x=10),
			variant=.Toolbar,
		)
		if owner == 0 { continue }
		_ = alicorn.semantic_bind(ctx, item_id)
		_ = alicorn.drag_source(ctx, GALLERY_DRAG_TYPE, item_id, .Label)
		_ = alicorn.drop_target(ctx, GALLERY_DRAG_TYPE, item_id, .Between_Vertical)
		if activated { app.selected_order = index }
		alicorn.button_end(ctx)
	}
}

gallery_file_size :: proc(record_id: int) -> string {
	kib := 180 + (record_id*7919)%2400
	return fmt.tprintf("%d.%d MB", kib/1000, (kib%1000)/100)
}

gallery_record_label :: proc(app: ^App, record_id: int) -> string {
	if app != nil && app.renamed_record && record_id == app.selected_record {
		return fmt.tprintf("take_%03d_final.wav", record_id+1)
	}
	return fmt.tprintf("take_%03d.wav", record_id+1)
}

gallery_virtual_records :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	if list, ok := ui.virtual_list(
		ctx,
		app.record_count,
		GALLERY_ROW_HEIGHT,
		key="gallery-records",
		width=-1,
		height=252,
		grow=0,
		label=fmt.tprintf("%d recordings", app.record_count),
		focusable=true,
	); ok {
		for position in list.first..<list.last {
			record_id := app.record_ids[position]
			label := gallery_record_label(app, record_id)
			owner, activated := alicorn.button_begin(
				ctx, label, key=ui.key_u64(u64(record_id+1)),
				style=ui.layout_style(.Row, width=-1, height=GALLERY_ROW_HEIGHT, padding=0, gap=8, align=.Center),
				state=alicorn.Button_State{selected=record_id == app.selected_record},
				presentation=.Custom,
			)
			if owner == 0 { continue }
			if activated { app.selected_record = record_id }
			gallery_row_paint(app, ctx, owner, record_id == app.selected_record, GALLERY_ROW_HEIGHT)
			_ = gallery_space(ctx, key="lead", width=4, height=1)
			_ = ui.icon(ctx, .File, key="icon", size=14, color_role=.Muted_Text)
			ui.text(ctx, label, key="name", size=spec.body_size-1, decorative=true,
				style=ui.layout_style(.Row, grow=1), text_style=alicorn.Text_Style{overflow=.Ellipsis})
			ui.text(ctx, gallery_file_size(record_id), key="size", size=spec.caption_size, font=.Monospace,
				decorative=true, color=alicorn.style_color(ctx, .Muted_Text))
			_ = gallery_space(ctx, key="trail", width=8, height=1)
			alicorn.button_end(ctx)
		}
	}
}

gallery_scroll_lines :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	region := alicorn.scroll_region_begin(
		ctx,
		key="gallery-scroll-region",
		viewport_height=118,
		content_height_auto=true,
		line_height=22,
		style=ui.layout_style(.Column, height=118, clip=true),
		label="Session log",
		axes=.Vertical,
		focusable=true,
	)
	if region.id == 0 { return }
	events := [5]string{"armed track", "buffer flushed", "take committed", "meter reset", "clip normalized"}
	if ui.column(ctx, gap=0, label="gallery-scroll-content") {
		for line in 0..<22 {
			ui.text(
				ctx,
				fmt.tprintf("00:%02d.%03d  %s", line*3/2, (line*137)%1000, events[line%len(events)]),
				key=ui.key_u64(u64(900+line)),
				size=spec.caption_size+1,
				font=.Monospace,
				style=ui.layout_style(height=22),
				decorative=true,
				color=alicorn.style_color(ctx, .Muted_Text),
			)
		}
	}
	alicorn.scroll_region_end(ctx)
}

gallery_preset_less :: proc(app: ^App, a, b: Preset_Row) -> bool {
	less := false
	switch app.grid_sort.column {
	case 0: less = a.name < b.name
	case 1: less = a.waveform < b.waveform || (a.waveform == b.waveform && a.name < b.name)
	case 2: less = a.frequency < b.frequency
	case 3: less = a.gain < b.gain
	}
	return less
}

gallery_preset_grid :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	rows := GALLERY_PRESETS
	context.user_ptr = app
	slice.sort_by(rows[:], proc(a, b: Preset_Row) -> bool {
		app := cast(^App)context.user_ptr
		if app.grid_sort.descending { return gallery_preset_less(app, b, a) }
		return gallery_preset_less(app, a, b)
	})
	columns := [4]alicorn.Grid_Track{alicorn.grid_fraction(1.6), alicorn.grid_fraction(1.2), alicorn.grid_fixed(96), alicorn.grid_fixed(64)}
	tracks: [len(GALLERY_PRESETS)+1]alicorn.Grid_Track
	tracks[0] = alicorn.grid_fixed(spec.button_height)
	for index in 1..<len(tracks) { tracks[index] = alicorn.grid_fixed(28) }
	if alicorn.grid_begin(ctx, "gallery-preset-grid", columns[:], tracks[:],
		style=ui.layout_style(.Column, width=-1, height=spec.button_height+28*len(GALLERY_PRESETS)),
		gap_x=8, gap_y=0, label="Presets") == 0 { return }
	for title, column in GALLERY_GRID_COLUMNS {
		sorted := app.grid_sort.column == column
		label := title
		if sorted { label = fmt.tprintf("%s %s", title, "↓" if app.grid_sort.descending else "↑") }
		header, clicked := alicorn.button_begin(ctx, label, key=ui.key_u64(u64(100+column)),
			style=ui.layout_style(.Row, width=-1, height=spec.button_height),
			content_style=alicorn.button_content_style(.Start if column < 2 else .End, .Center, padding_x=6),
			text_style=alicorn.Text_Style{font_size=spec.label_size+1, font_weight=alicorn.FONT_WEIGHT_SEMIBOLD, overflow=.Ellipsis},
			state=alicorn.Button_State{selected=sorted}, variant=.Quiet)
		if header == 0 { continue }
		_ = alicorn.semantic_augment(ctx, description=fmt.tprintf("Sort by %s", title))
		alicorn.button_end(ctx)
		if clicked {
			if sorted { app.grid_sort.descending = !app.grid_sort.descending } else { app.grid_sort = Grid_Sort{column=column} }
		}
		_ = alicorn.grid_cell(ctx, header, 0, column)
	}
	for row, index in rows {
		values := [4]string{row.name, row.waveform, fmt.tprintf("%.0f Hz", row.frequency), fmt.tprintf("%.2f", row.gain)}
		for value, column in values {
			cell := ui.text(ctx, value, key=ui.key_u64(u64(1000+index*10+column)), size=spec.body_size-1,
				font=.Monospace if column >= 2 else .UI,
				color=alicorn.style_color(ctx, .Text if column == 0 else .Muted_Text),
				style=ui.layout_style(.Row, width=-1, padding=6),
				text_style=alicorn.Text_Style{overflow=.Ellipsis})
			_ = alicorn.grid_cell(ctx, cell, index+1, column, align_x=.Start if column < 2 else .End, align_y=.Center)
		}
	}
	alicorn.grid_end(ctx)
}

gallery_collections :: proc(app: ^App, ctx: ^ui.UI) {
	spec := gallery_spec(app)
	gallery_page_title(app, ctx, "Collections", "Recordings, presets, and open documents.")
	wide := gallery_wide(app, ctx)
	if gallery_columns(ctx, "gallery-demo-columns", wide, spec.section_gap) {
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "collections-records", "Recordings") {
				if ui.row(ctx, key="title", align=.Center) {
					gallery_heading(ctx, spec, "Recordings")
					_ = gallery_space(ctx, height=1, grow=1)
					gallery_value(ctx, spec, fmt.tprintf("%d files", app.record_count), key="count")
				}
				gallery_virtual_records(app, ctx)
			}
			if gallery_panel(app, ctx, "collections-scroll", "Session log") {
				gallery_heading(ctx, spec, "Session log")
				gallery_scroll_lines(app, ctx)
			}
		}
		if ui.column(ctx, grow=1 if wide else 0, gap=spec.section_gap) {
			if gallery_panel(app, ctx, "collections-grid", "Presets") {
				gallery_heading(ctx, spec, "Presets")
				gallery_preset_grid(app, ctx)
			}
			if gallery_panel(app, ctx, "collections-documents", "Documents") {
				gallery_heading(ctx, spec, "Documents")
				gallery_document_tabs(app, ctx)
			}
			if gallery_panel(app, ctx, "collections-drag", "Signal chain") {
				gallery_heading(ctx, spec, "Signal chain")
				gallery_reorder_list(app, ctx)
				status := gallery_drag_status_text(app)
				if len(status) == 0 { status = "Drag a stage to reorder the chain." }
				gallery_caption(ctx, spec, status, key="status")
			}
		}
	}
}
