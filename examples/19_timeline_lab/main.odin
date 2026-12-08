package main

// 19 · Timeline Lab is a small native editing surface for evaluating real
// scroll input. It deliberately leaves momentum, event delivery, fractional
// offsets, and nested handoff to Alicorn and the OS.

import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import webgpu "alicorn:ui/webgpu"

TRACK_COUNT              :: 100_000
TRACK_ROW_HEIGHT         :: f32(58)
TRACK_PARAMETER_WIDTH    :: f32(340)
TIMELINE_SECONDS         :: f32(1800) // 30 minutes
TIMELINE_SAMPLE_SECONDS  :: f32(2)
PLAYHEAD_SECONDS         :: f32(286)
// Fits a 1440 × 900 laptop desktop without being pushed off screen.
WINDOW_WIDTH             :: 1280
WINDOW_HEIGHT            :: 800
TIMELINE_CONTENT_HEIGHT  :: f32(224)
CANVAS_CONTENT_WIDTH     :: f32(10_000)
CANVAS_CONTENT_HEIGHT    :: f32(6_500)
TRACE_CAPACITY           :: 2048
MAX_TRACK_SCROLL_REGIONS :: 32

INK       :: alicorn.Color{0.91, 0.94, 0.97, 1}
MUTED     :: alicorn.Color{0.56, 0.62, 0.69, 1}
DIM       :: alicorn.Color{0.35, 0.41, 0.48, 1}
ACCENT    :: alicorn.Color{0.27, 0.82, 0.78, 1}
AMBER     :: alicorn.Color{0.96, 0.69, 0.35, 1}
BG        :: alicorn.Color{0.055, 0.067, 0.083, 1}
PANEL     :: alicorn.Color{0.092, 0.11, 0.132, 1}
PANEL_ALT :: alicorn.Color{0.115, 0.136, 0.16, 1}
TRACKS_BG :: alicorn.Color{0.075, 0.09, 0.108, 1}
GRID      :: alicorn.Color{0.20, 0.24, 0.28, 1}
TRACK_NAMES :: [8]string{"Kick", "Snare", "Bass", "Keys", "Vox", "Room", "FX", "Print"}
PARAMETER_NAMES :: [5]string{"GAIN", "PAN", "SEND", "TONE", "AUX"}

Trace_Region :: enum u8 { None, Track_List, Track_Control, Timeline, Canvas }
Trace_Axis   :: enum u8 { None, Horizontal, Vertical, Both }
Trace_Kind   :: enum u8 { Scroll, Zoom }

Trace_Record :: struct {
	event_time_ns: u64,
	frame_ready_ns: u64,
	frame_ready_after_event_ns: u64,
	raw_delta_x, raw_delta_y: f32,
	pointer_x, pointer_y: f32,
	offset_before_x, offset_before_y: f32,
	offset_after_x, offset_after_y: f32,
	target: alicorn.Node_ID,
	region: Trace_Region,
	secondary_region: Trace_Region,
	axis: Trace_Axis,
	secondary_axis: Trace_Axis,
	kind: Trace_Kind,
}

App :: struct {
	zoom: f32,
	described_zoom: f32,
	axis_lock: bool,
	trace_enabled: bool,
	trace_origin: time.Tick,
	trace_records: [TRACE_CAPACITY]Trace_Record,
	trace_count: int,
	trace_dropped: u64,
	trace_frame_start: int,
	trace_frame_pending: bool,
	export_status: string,

	track_list_id: alicorn.Node_ID,
	timeline_id: alicorn.Node_ID,
	canvas_id: alicorn.Node_ID,
	playhead_id: alicorn.Node_ID,
	track_control_ids: [MAX_TRACK_SCROLL_REGIONS]alicorn.Node_ID,
	track_control_count: int,

	zoom_anchor_pending: bool,
	zoom_anchor_seconds: f32,
	zoom_anchor_local_x: f32,
}

app_default :: proc() -> App {
	return App{zoom=4.0, described_zoom=4.0, axis_lock=true, trace_origin=time.tick_now()}
}

trace_region_name :: proc(region: Trace_Region) -> string {
	switch region {
	case .Track_List: return "track-list"
	case .Track_Control: return "track-control"
	case .Timeline: return "timeline"
	case .Canvas: return "canvas"
	case .None: return "none"
	}
	return "none"
}

trace_axis_name :: proc(axis: Trace_Axis) -> string {
	switch axis {
	case .Horizontal: return "horizontal"
	case .Vertical: return "vertical"
	case .Both: return "both"
	case .None: return "none"
	}
	return "none"
}

lab_max :: proc(a, b: f32) -> f32 { return a if a > b else b }
lab_min :: proc(a, b: f32) -> f32 { return a if a < b else b }
lab_clamp :: proc(value, low, high: f32) -> f32 { return lab_min(lab_max(value, low), high) }

trace_region_for_id :: proc(app: ^App, id: alicorn.Node_ID) -> Trace_Region {
	if id == app.track_list_id { return .Track_List }
	if id == app.timeline_id { return .Timeline }
	if id == app.canvas_id { return .Canvas }
	for index in 0..<app.track_control_count {
		if id == app.track_control_ids[index] { return .Track_Control }
	}
	return .None
}

trace_offsets :: proc(rt: ^alicorn.Runtime, id: alicorn.Node_ID) -> (x, y: f32) {
	if id == 0 { return }
	state := alicorn.scroll_region_state(rt, id)
	return state.offset_x, state.offset_y
}

// The runtime's monotonic time is cached and only moves when the host sets it,
// so the trace reads its own clock.
trace_now_ns :: proc(app: ^App) -> u64 {
	return u64(time.duration_nanoseconds(time.tick_since(app.trace_origin)))
}

trace_append :: proc(app: ^App, record: Trace_Record) {
	if app.trace_count >= TRACE_CAPACITY {
		app.trace_dropped += 1
		return
	}
	if !app.trace_frame_pending {
		app.trace_frame_start = app.trace_count
		app.trace_frame_pending = true
	}
	app.trace_records[app.trace_count] = record
	app.trace_count += 1
}

trace_scroll_capture :: proc(
	app: ^App,
	rt: ^alicorn.Runtime,
	event: alicorn.Scroll_Event,
	target: alicorn.Node_ID,
) -> bool {
	if app == nil || rt == nil || target == 0 { return false }
	event_time_ns := trace_now_ns(app)

	if (event.modifiers.control || event.modifiers.super) && app.timeline_id != 0 {
		state := alicorn.scroll_region_state(rt, app.timeline_id)
		if state.id != 0 && alicorn.rect_contains(state.viewport_bounds, event.x, event.y) {
			before_x, before_y := state.offset_x, state.offset_y
			old_zoom := lab_max(app.described_zoom, 0.1)
			local_x := lab_clamp(event.x-state.viewport_bounds.x, 0, state.viewport_width)
			anchor_seconds := (state.offset_x+local_x)/old_zoom
			factor := lab_clamp(1-event.delta_y*0.055, 0.5, 1.5)
			new_zoom := lab_clamp(app.zoom*factor, 0.65, 18)
			if new_zoom != app.zoom {
				app.zoom = new_zoom
				app.zoom_anchor_pending = true
				app.zoom_anchor_seconds = anchor_seconds
				app.zoom_anchor_local_x = local_x
				alicorn.invalidate_root(rt, "timeline zoom around pointer")
				if app.trace_enabled {
					trace_append(app, Trace_Record{
						event_time_ns=event_time_ns,
						raw_delta_x=event.delta_x, raw_delta_y=event.delta_y,
						pointer_x=event.x, pointer_y=event.y,
						offset_before_x=before_x, offset_before_y=before_y,
						offset_after_x=before_x, offset_after_y=before_y,
						target=target, region=.Timeline, axis=.None, kind=.Zoom,
					})
				}
				return true
			}
		}
	}

	// With tracing disabled, let the normal host/runtime path handle the event
	// without an extra query or a second routing layer.
	if !app.trace_enabled { return false }

	ids: [3+MAX_TRACK_SCROLL_REGIONS]alicorn.Node_ID
	ids[0] = app.track_list_id
	ids[1] = app.timeline_id
	ids[2] = app.canvas_id
	for index in 0..<app.track_control_count { ids[3+index] = app.track_control_ids[index] }
	before_x: [3+MAX_TRACK_SCROLL_REGIONS]f32
	before_y: [3+MAX_TRACK_SCROLL_REGIONS]f32
	for index in 0..<(3+app.track_control_count) {
		before_x[index], before_y[index] = trace_offsets(rt, ids[index])
	}

	handled := alicorn.process_scroll(rt, event)
	region := trace_region_for_id(app, target)
	axis := Trace_Axis.None
	chosen, secondary := -1, -1
	// Record a nested recipient and any parent that also consumed a perpendicular
	// component of diagonal motion. The runtime remains the routing authority.
	order: [3+MAX_TRACK_SCROLL_REGIONS]int
	order_count := 0
	for index in 3..<(3+app.track_control_count) { order[order_count] = index; order_count += 1 }
	for index in 0..<3 { order[order_count] = index; order_count += 1 }
	for ordered in 0..<order_count {
		index := order[ordered]
		after_x, after_y := trace_offsets(rt, ids[index])
		if after_x != before_x[index] || after_y != before_y[index] {
			if chosen < 0 {
				chosen = index
				if after_x != before_x[index] && after_y != before_y[index] { axis = .Both }
				else if after_x != before_x[index] { axis = .Horizontal }
				else { axis = .Vertical }
			} else {
				secondary = index
			}
		}
	}
	if chosen >= 0 {
		region = trace_region_for_id(app, ids[chosen])
	}
	region2 := Trace_Region.None
	axis2 := Trace_Axis.None
	if secondary >= 0 {
		region2 = trace_region_for_id(app, ids[secondary])
		after_x2, after_y2 := trace_offsets(rt, ids[secondary])
		if after_x2 != before_x[secondary] && after_y2 != before_y[secondary] { axis2 = .Both }
		else if after_x2 != before_x[secondary] { axis2 = .Horizontal }
		else { axis2 = .Vertical }
	}
	after_x, after_y := trace_offsets(rt, ids[chosen] if chosen >= 0 else target)
	start_x, start_y := after_x, after_y
	if chosen >= 0 {
		start_x, start_y = before_x[chosen], before_y[chosen]
	}
	trace_append(app, Trace_Record{
		event_time_ns=event_time_ns,
		raw_delta_x=event.delta_x, raw_delta_y=event.delta_y,
		pointer_x=event.x, pointer_y=event.y,
		offset_before_x=start_x, offset_before_y=start_y,
		offset_after_x=after_x, offset_after_y=after_y,
		target=target, region=region, secondary_region=region2,
		axis=axis, secondary_axis=axis2, kind=.Scroll,
	})
	_ = handled
	return true
}

scroll_capture :: proc(app: ^App, rt: ^alicorn.Runtime, event: alicorn.Scroll_Event, target: alicorn.Node_ID) -> bool {
	return trace_scroll_capture(app, rt, event, target)
}

after_frame :: proc(app: ^App, rt: ^alicorn.Runtime) {
	if app == nil || rt == nil { return }
	frame_ready_ns := trace_now_ns(app)
	if app.trace_frame_pending {
		for index in app.trace_frame_start..<app.trace_count {
			record := &app.trace_records[index]
			// An event that moved nothing schedules no frame; leave its timing
			// zero so an unrelated later frame is not read as its latency.
			if record.kind == .Scroll && record.axis == .None { continue }
			record.frame_ready_ns = frame_ready_ns
			if frame_ready_ns >= record.event_time_ns {
				record.frame_ready_after_event_ns = frame_ready_ns-record.event_time_ns
			}
		}
		app.trace_frame_pending = false
	}
	if app.zoom_anchor_pending {
		state := alicorn.scroll_region_state(rt, app.timeline_id)
		if state.id != 0 && state.viewport_width > 0 {
			target_x := app.zoom_anchor_seconds*app.zoom-app.zoom_anchor_local_x
			_ = alicorn.scroll_region_set_offset_x(rt, app.timeline_id, target_x, "timeline zoom anchor correction")
		}
		app.zoom_anchor_pending = false
	}
}

zoom_around :: proc(app: ^App, rt: ^alicorn.Runtime, new_zoom, local_x: f32) {
	if app == nil || rt == nil || app.timeline_id == 0 { return }
	state := alicorn.scroll_region_state(rt, app.timeline_id)
	if state.id == 0 { return }
	old_zoom := lab_max(app.described_zoom, 0.1)
	anchor_x := lab_clamp(local_x, 0, state.viewport_width)
	app.zoom_anchor_seconds = (state.offset_x+anchor_x)/old_zoom
	app.zoom_anchor_local_x = anchor_x
	app.zoom = lab_clamp(new_zoom, 0.65, 18)
	app.zoom_anchor_pending = true
	alicorn.invalidate_root(rt, "timeline zoom control")
}

export_trace :: proc(app: ^App) -> bool {
	builder, err := strings.builder_make()
	if err != nil { return false }
	defer strings.builder_destroy(&builder)
	fmt.sbprintf(&builder,
		"# Alicorn Timeline Lab scroll trace\n# Scroll_Event has no source phase or device timestamp; event_time_ns is a monotonic clock read at callback entry, counted from app start.\n# frame_ready is sampled by on_after_frame before native presentation; it is not a GPU/display completion timestamp.\n# dropped_records=%d\n",
		app.trace_dropped,
	)
	fmt.sbprintf(&builder,
		"event_time_ns\tframe_ready_ns\tframe_ready_after_event_ns\tkind\ttarget_id\treceiving_region\tsecondary_region\tselected_axis\tsecondary_axis\traw_dx\traw_dy\tpointer_x\tpointer_y\toffset_before_x\toffset_before_y\toffset_after_x\toffset_after_y\n",
	)
	for index in 0..<app.trace_count {
		record := app.trace_records[index]
		kind := "scroll" if record.kind == .Scroll else "zoom"
		fmt.sbprintf(&builder,
			"%d\t%d\t%d\t%s\t%d\t%s\t%s\t%s\t%s\t%.4f\t%.4f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\n",
			record.event_time_ns, record.frame_ready_ns, record.frame_ready_after_event_ns,
			kind, record.target, trace_region_name(record.region), trace_region_name(record.secondary_region),
			trace_axis_name(record.axis), trace_axis_name(record.secondary_axis),
			record.raw_delta_x, record.raw_delta_y,
			record.pointer_x, record.pointer_y,
			record.offset_before_x, record.offset_before_y,
			record.offset_after_x, record.offset_after_y,
		)
	}
	return os.write_entire_file("timeline-lab-scroll.tsv", strings.to_string(builder)) == nil
}

draw_box_at :: proc(
	ctx: ^ui.UI,
	x, y, width, height: f32,
	color: alicorn.Color,
	key: u64,
	radius: f32 = 0,
) -> alicorn.Node_ID {
	id := ui.box(ctx, key=ui.key_u64(key), width=width, height=height, fill=color, radius=radius)
	if id != 0 { _ = alicorn.position_child(ctx, id, alicorn.positioned(x, y)) }
	return id
}

draw_text_at :: proc(
	ctx: ^ui.UI,
	text: string,
	x, y: f32,
	color: alicorn.Color,
	key: u64,
	size: f32 = 11,
) {
	_ = ui.positioned_text(ctx, text, x, y, key=ui.key_u64(key), size=size, color=color, decorative=true)
}

timeline_sample_level :: proc(index: int) -> f32 {
	x := f32(index)
	a := abs(math.sin(x*0.173)*0.48 + math.sin(x*0.071+1.1)*0.28 + math.sin(x*0.017+0.4)*0.17)
	return lab_clamp(0.12+a, 0.12, 0.94)
}

render_track_parameters :: proc(app: ^App, ctx: ^ui.UI, track_index: int) {
	parameter_names := PARAMETER_NAMES
	region := alicorn.scroll_region_begin(
		ctx,
		key=ui.key_string("track-parameter-strip"),
		content_height=28,
		content_width=TRACK_PARAMETER_WIDTH,
		viewport_width=112,
		style=ui.layout_style(.Row, width=112, height=28, clip=true),
		color=alicorn.Color{0.07, 0.085, 0.102, 1},
		label=fmt.tprintf("Track %05d parameter strip", track_index+1),
		axes=.Horizontal,
		axis_behavior=.Free,
		scrollbars=.Hidden,
	)
	if region.id == 0 { return }
	if app.track_control_count < MAX_TRACK_SCROLL_REGIONS {
		app.track_control_ids[app.track_control_count] = region.id
		app.track_control_count += 1
	}
	content := alicorn.container_begin(
		ctx, .Container, label="track-parameter-content", key=ui.key_string("parameter-content"),
		style=ui.layout_style(.Row, width=TRACK_PARAMETER_WIDTH, height=28, clip=true),
	)
	if content != 0 {
		for knob in 0..<5 {
			knob_x := f32(knob)*64+8
			_ = draw_box_at(ctx, knob_x, 5, 42, 18,
				PANEL_ALT, u64(700+knob), radius=5)
			draw_text_at(ctx, parameter_names[knob],
				knob_x+4, 7, MUTED, u64(720+knob), 8)
		}
		alicorn.container_end(ctx)
	}
	alicorn.scroll_region_end(ctx)
}

render_track_row :: proc(app: ^App, ctx: ^ui.UI, index: int) {
	track_names := TRACK_NAMES
	if ui.key_scope(ctx, ui.key_u64(u64(index+1))) {
		fill := alicorn.Color{0.104, 0.124, 0.148, 1} if index%2 == 0 else alicorn.Color{0.088, 0.106, 0.128, 1}
		if ui.panel(ctx, key=ui.key_string("track-row"), height=TRACK_ROW_HEIGHT-4, padding=5, fill=fill,
			label=fmt.tprintf("Track %05d", index+1)) {
			if ui.row(ctx, gap=8, align=.Center) {
				ui.text(ctx, fmt.tprintf("%05d", index+1), style=ui.layout_style(width=50, height=28),
					size=11, color=MUTED, decorative=true)
				ui.text(ctx, track_names[index%8],
					style=ui.layout_style(width=54, height=28), size=12, color=INK, decorative=true)
				render_track_parameters(app, ctx, index)
			}
		}
	}
}

render_track_list :: proc(app: ^App, ctx: ^ui.UI) {
	ui.text(ctx, "TRACKS", size=11, color=MUTED)
	ui.text(ctx, "100,000 stable rows · nested parameter strips", size=10, color=DIM)
	list := alicorn.virtual_list_begin(
		ctx,
		TRACK_COUNT,
		TRACK_ROW_HEIGHT,
		key=ui.key_string("timeline-track-list"),
		style=ui.layout_style(.Column, grow=1, clip=true),
		color=TRACKS_BG,
		label="Timeline tracks, 100000 items",
		axes=.Vertical,
		axis_behavior=.Auto_Lock,
		scrollbars=.Auto,
	)
	app.track_list_id = list.scroll.id
	app.track_control_count = 0
	for index := list.first; index < list.last; index += 1 {
		render_track_row(app, ctx, index)
	}
	alicorn.virtual_list_end(ctx, list)
}

render_timeline :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, key=ui.key_string("timeline-panel"), height=314, padding=12, gap=8,
		fill=PANEL, clip=true, label="Horizontal audio timeline") {
		if ui.row(ctx, height=34, gap=8, align=.Center) {
			ui.text(ctx, "ARRANGEMENT", size=11, color=MUTED)
			if ui.button(ctx, "−", key=ui.key_string("timeline-zoom-out"), width=30, height=28) {
				state := alicorn.scroll_region_state(ctx.runtime, app.timeline_id)
				zoom_around(app, ctx.runtime, app.zoom/1.25, state.viewport_width*0.5)
			}
			if ui.button(ctx, "+", key=ui.key_string("timeline-zoom-in"), width=30, height=28) {
				state := alicorn.scroll_region_state(ctx.runtime, app.timeline_id)
				zoom_around(app, ctx.runtime, app.zoom*1.25, state.viewport_width*0.5)
			}
			ui.text(ctx, fmt.tprintf("%.2f px/s", app.zoom), size=10, color=ACCENT)
			ui.text(ctx, "Ctrl/Cmd + scroll to zoom at pointer", size=10, color=DIM)
		}

		content_width := TIMELINE_SECONDS*app.zoom
		app.described_zoom = app.zoom
		scroll := alicorn.scroll_region_begin(
			ctx,
			key=ui.key_string("timeline-horizontal-scroll"),
			content_width=content_width,
			content_height=TIMELINE_CONTENT_HEIGHT,
			line_width=32,
			style=ui.layout_style(.Column, height=248, clip=true),
			color=BG,
			label="30 minute horizontally scrolling arrangement timeline",
			axes=.Horizontal,
			axis_behavior=.Free,
			scrollbars=.Auto,
			focusable=true,
		)
		app.timeline_id = scroll.id
		content := alicorn.container_begin(
			ctx, .Container, key=ui.key_string("timeline-content"), label="timeline-content",
			style=ui.layout_style(.Column, width=content_width, height=TIMELINE_CONTENT_HEIGHT, clip=true),
			color=BG,
		)
		if content != 0 {
			visible_width := lab_max(scroll.viewport_width, alicorn.viewport_bounds(ctx.runtime).w)
			visible_start := lab_max(scroll.offset_x, 0)
			visible_end := lab_min(visible_start+visible_width+64, content_width)
			// Two arrangement lanes stay fixed-height while waveform bars and
			// ruler marks are realized only around the current viewport.
			_ = draw_box_at(ctx, visible_start, 36, visible_end-visible_start, 70,
				alicorn.Color{0.13, 0.17, 0.20, 1}, 10, radius=6)
			_ = draw_box_at(ctx, visible_start, 126, visible_end-visible_start, 70,
				alicorn.Color{0.12, 0.15, 0.18, 1}, 11, radius=6)
			first_tick := int(lab_max(math.floor(visible_start/(app.zoom*30)), 0))
			last_tick := int(math.ceil(visible_end/(app.zoom*30)))
			for tick := first_tick; tick <= last_tick; tick += 1 {
				x := f32(tick)*30*app.zoom
				_ = draw_box_at(ctx, x, 22, 1, 184, GRID, u64(1000+tick))
				draw_text_at(ctx, fmt.tprintf("%02d:%02d", (tick*30)/60, (tick*30)%60),
					x+5, 5, MUTED, u64(2000+tick), 9)
			}
			draw_text_at(ctx, "DRUM BUS", visible_start+8, 40, INK, 3000, 9)
			draw_text_at(ctx, "HARMONICS", visible_start+8, 130, INK, 3001, 9)
			step_px := TIMELINE_SAMPLE_SECONDS*app.zoom
			first_sample := int(lab_max(math.floor((visible_start-16)/step_px), 0))
			last_sample := int(math.ceil(visible_end/step_px))
			for sample := first_sample; sample <= last_sample; sample += 1 {
				x := f32(sample)*step_px
				amp := timeline_sample_level(sample)
				h1 := 6+amp*39
				h2 := 5+timeline_sample_level(sample+173)*32
				_ = draw_box_at(ctx, x, 74-h1*0.5, 3, h1,
					alicorn.Color{0.25, 0.79, 0.75, 0.88}, u64(4000+sample), radius=1)
				_ = draw_box_at(ctx, x, 164-h2*0.5, 3, h2,
					alicorn.Color{0.69, 0.55, 0.91, 0.82}, u64(6000+sample), radius=1)
			}
			playhead_x := PLAYHEAD_SECONDS*app.zoom
			app.playhead_id = draw_box_at(ctx, playhead_x, 18, 1.5, 190, AMBER, 8000)
			alicorn.container_end(ctx)
		}
		alicorn.scroll_region_end(ctx)
	}
}

render_canvas :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, key=ui.key_string("canvas-panel"), grow=1, height=-1, padding=12, gap=8,
		fill=PANEL, clip=true, label="Pannable two-dimensional session map") {
		if ui.row(ctx, height=34, gap=10, align=.Center) {
			ui.text(ctx, "SESSION MAP", size=11, color=MUTED)
			axis_text := "auto-lock" if app.axis_lock else "free axes"
			ui.text(ctx, fmt.tprintf("diagonal input: %s", axis_text), color=INK, size=10)
			ui.text(ctx, "10k × 6.5k units", size=10, color=DIM)
		}
		scroll := alicorn.scroll_region_begin(
			ctx,
			key=ui.key_string("session-map-scroll"),
			content_width=CANVAS_CONTENT_WIDTH,
			content_height=CANVAS_CONTENT_HEIGHT,
			line_width=24,
			line_height=24,
			style=ui.layout_style(.Column, grow=1, height=-1, clip=true),
			color=BG,
			label="Freely pannable 2D session map",
			axes=.Both,
			axis_behavior=.Auto_Lock if app.axis_lock else .Free,
			scrollbars=.Auto,
			focusable=true,
		)
		app.canvas_id = scroll.id
		content := alicorn.container_begin(
			ctx, .Container, key=ui.key_string("session-map-content"), label="session-map-content",
			style=ui.layout_style(.Column, width=CANVAS_CONTENT_WIDTH, height=CANVAS_CONTENT_HEIGHT, clip=true),
			color=BG,
		)
		if content != 0 {
			view := alicorn.viewport_bounds(ctx.runtime)
			visible_width := lab_max(scroll.viewport_width, view.w)
			visible_height := lab_max(scroll.viewport_height, view.h)
			start_x, start_y := lab_max(scroll.offset_x, 0), lab_max(scroll.offset_y, 0)
			end_x := lab_min(start_x+visible_width+220, CANVAS_CONTENT_WIDTH)
			end_y := lab_min(start_y+visible_height+220, CANVAS_CONTENT_HEIGHT)
			first_x := int(lab_max(math.floor(start_x/240), 0))
			last_x := int(math.ceil(end_x/240))
			first_y := int(lab_max(math.floor(start_y/190), 0))
			last_y := int(math.ceil(end_y/190))
			for gx := first_x; gx <= last_x; gx += 1 {
				x := f32(gx)*240
				_ = draw_box_at(ctx, x, start_y, 1, end_y-start_y, GRID, u64(10000+gx))
			}
			for gy := first_y; gy <= last_y; gy += 1 {
				y := f32(gy)*190
				_ = draw_box_at(ctx, start_x, y, end_x-start_x, 1, GRID, u64(12000+gy))
			}
			for gy := first_y; gy < last_y; gy += 1 {
				for gx := first_x; gx < last_x; gx += 1 {
					if (gx+gy)%3 != 0 { continue }
					x, y := f32(gx)*240+24, f32(gy)*190+24
					block_color := alicorn.Color{0.16, 0.27, 0.31, 1} if (gx+gy)%2 == 0 else alicorn.Color{0.23, 0.20, 0.32, 1}
					_ = draw_box_at(ctx, x, y, 132, 88, block_color, u64(20000+gy*100+gx), radius=7)
					draw_text_at(ctx, fmt.tprintf("REGION %02d.%02d", gy, gx), x+10, y+9,
						INK, u64(30000+gy*100+gx), 9)
					for bar in 0..<7 {
						bar_h := f32(8)+timeline_sample_level(gx*97+gy*211+bar*13)*34
						_ = draw_box_at(ctx, x+12+f32(bar)*15, y+36+(40-bar_h)*0.5,
							4, bar_h, ACCENT, u64(40000+gy*1000+gx*20+bar), radius=2)
					}
				}
			}
			alicorn.container_end(ctx)
		}
		alicorn.scroll_region_end(ctx)
	}
}

render_contents :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, key=ui.key_string("timeline-lab-shell"), grow=1, padding=14, gap=12,
		fill=BG, clip=true, label="Timeline Lab workspace") {
		if ui.panel(ctx, key=ui.key_string("timeline-lab-header"), height=74, padding=12, fill=PANEL, label="Timeline Lab") {
			if ui.row(ctx, grow=1, gap=18, align=.Center) {
				if ui.column(ctx, grow=1, gap=2) {
					ui.text(ctx, "TIMELINE LAB", size=18, color=INK)
					ui.text(ctx, "Native scroll feel · no synthetic inertia · deterministic session", size=10, color=MUTED)
				}
				ui.checkbox(ctx, "Auto-lock 2D axis", &app.axis_lock, key=ui.key_string("axis-lock"), height=30)
				ui.checkbox(ctx, "Capture trace", &app.trace_enabled, key=ui.key_string("trace-enabled"), height=30)
				if ui.button(ctx, "Export trace", key=ui.key_string("trace-export"), width=124, height=32) {
					app.export_status = "Trace saved to timeline-lab-scroll.tsv" if export_trace(app) else "Trace export failed"
				}
				if ui.button(ctx, "Clear", key=ui.key_string("trace-clear"), width=54, height=32) {
					app.trace_count = 0
					app.trace_dropped = 0
					app.trace_frame_pending = false
					app.export_status = "Trace cleared"
				}
			}
			if app.export_status != "" { ui.text(ctx, app.export_status, size=9, color=ACCENT) }
		}

		if ui.row(ctx, grow=1, gap=12, clip=true) {
			if ui.panel(ctx, key=ui.key_string("track-list-panel"), width=360, height=-1, grow=0, padding=12,
				gap=8, fill=PANEL, clip=true, label="Virtualized track list") {
				render_track_list(app, ctx)
			}
			if ui.column(ctx, grow=1, height=-1, gap=12, clip=true) {
				render_timeline(app, ctx)
				render_canvas(app, ctx)
			}
		}
	}
}

render_native :: proc(app: ^App, ctx: ^ui.UI) {
	render_contents(app, ctx)
}

render_webgpu :: proc(app: ^App, ctx: ^ui.UI) {
	if alicorn.container_begin(ctx, .Root, key=ui.key_string("timeline-lab-root"), label="Timeline Lab root",
		style=ui.layout_style(.Column, grow=1)) == 0 { return }
	render_contents(app, ctx)
	alicorn.container_end(ctx)
}

main :: proc() {
	app := app_default()
	use_webgpu := false
	trace_at_start := false
	for argument in os.args {
		if argument == "--renderer=webgpu" { use_webgpu = true }
		if argument == "--trace" { trace_at_start = true }
	}
	app.trace_enabled = trace_at_start
	if use_webgpu {
		webgpu.run(&app, render_webgpu, title="Alicorn · Timeline Lab", width=WINDOW_WIDTH, height=WINDOW_HEIGHT,
			on_scroll_capture=scroll_capture, on_after_frame=after_frame)
	} else {
		ui.run(&app, render_native, title="Alicorn · Timeline Lab", width=WINDOW_WIDTH, height=WINDOW_HEIGHT,
			on_scroll_capture=scroll_capture, on_after_frame=after_frame)
	}
}
