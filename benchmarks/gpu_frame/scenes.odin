package main

// Scenes beyond the shared Scratchpad one, each reporting why it did not
// realize the workload it is named for (see check_workload).

import "core:fmt"
import "core:math"
import alicorn "alicorn:runtime"
import scratchpad "alicorn:benchmarks/scratchpad_scene"
import ui "alicorn:ui"

DENSE_COLUMNS :: 3
DENSE_ROWS :: 50
IMAGE_SIZE :: 32

// 60 cells per row keeps 3,000 primitives inside the 960x640 viewport.
GRID_COLUMNS :: 60
GRID_CELL_WIDTH :: 16
GRID_CELL_HEIGHT :: 12
GRID_MAX_PRIMITIVES :: GRID_COLUMNS*(scratchpad.SCRATCHPAD_HEIGHT/GRID_CELL_HEIGHT)

// Two decks, as a DJ or audio application would draw them: one waveform and one
// stereo meter pair each, all updated every frame without a description.
DECK_COUNT :: 2
WAVEFORM_WIDTH :: 880
WAVEFORM_HEIGHT :: 120
WAVEFORM_COLUMNS :: 880
METER_WIDTH :: 40
METER_BARS :: 32

TAB_MOTION_STRIDE :: 120
TAB_MOTION_RETARGET_FRAMES :: 30
FRAME_NS :: i64(16_666_667)

describe_dense :: proc(app: ^App, ctx: ^alicorn.UI) {
	if ui.row(ctx, height=-1, grow=1, gap=6, padding=4, label="dense") {
		for column in 0..<DENSE_COLUMNS {
			if ui.column(ctx, key=ui.key_u64(u64(column)), height=-1, grow=1, clip=true) {
				for row in 0..<DENSE_ROWS {
					index := column*DENSE_ROWS+row
					fill := alicorn.style_color(ctx, .Subtle_Surface) if index == app.selected else alicorn.style_color(ctx, .Surface)
					if ui.panel(ctx, key=ui.key_u64(u64(1000+index)), height=12, fill=fill) {
						ui.text(ctx, app.rows[index], size=10, font=.Monospace, decorative=true)
					}
				}
			}
		}
	}
}

describe_mixed :: proc(app: ^App, ctx: ^alicorn.UI) {
	if ui.column(ctx, height=-1, grow=1, gap=6, padding=8, label="mixed") {
		for band in 0..<len(app.geometry) {
			if ui.row(ctx, key=ui.key_u64(u64(band)), height=64, gap=8, align=.Center, clip=true) {
				_ = alicorn.icon(ctx, .Check, key=ui.key_u64(1), size=20)
				_ = alicorn.image(ctx, app.image, "swatch", key=ui.key_u64(2),
					style=alicorn.layout_style(width=48, height=48))
				// A text row taller than its clip, between an image and geometry.
				if ui.column(ctx, key=ui.key_u64(3), width=180, height=28, clip=true) {
					ui.text(ctx, app.rows[band], size=14, decorative=true)
					ui.text(ctx, app.rows[band+1], size=14, decorative=true)
					ui.text(ctx, app.rows[band+2], size=14, decorative=true)
				}
				app.geometry[band] = alicorn.gpu_geometry_surface(ctx, mixed_surface_keys[band],
					alicorn.layout_style(width=160, height=48), 1)
				_ = alicorn.icon(ctx, .Check, key=ui.key_u64(4), size=32)
				if ui.panel(ctx, key=ui.key_u64(5), width=120, height=40, radius=10, padding=6,
					fill=alicorn.style_color(ctx, .Subtle_Surface),
					stroke=ui.border(1, alicorn.style_color(ctx, .Border))) {
					ui.text(ctx, app.rows[app.selected], size=11, decorative=true)
				}
				_ = alicorn.image(ctx, app.image, "swatch again", key=ui.key_u64(6),
					style=alicorn.layout_style(width=32, height=32))
			}
		}
	}
}

mixed_surface_keys := [4]string{"geometry-0", "geometry-1", "geometry-2", "geometry-3"}

// A flat grid of app.primitives panels. grid_one recolors one of them per
// frame, grid_all recolors every one, and both describe the whole grid.
describe_grid :: proc(app: ^App, ctx: ^alicorn.UI) {
	if ui.column(ctx, height=-1, grow=1, label="grid") {
		for first := 0; first < app.primitives; first += GRID_COLUMNS {
			if ui.row(ctx, key=ui.key_u64(u64(first)), height=GRID_CELL_HEIGHT) {
				for index in first..<min(first+GRID_COLUMNS, app.primitives) {
					shade := f32((index+app.epoch)%7)/10
					fill := alicorn.Color{0.15+shade, 0.2, 0.3, 1}
					if index == app.selected { fill = {0.95, 0.65, 0.2, 1} }
					if ui.panel(ctx, key=ui.key_u64(u64(index)), width=GRID_CELL_WIDTH-1,
						height=GRID_CELL_HEIGHT-1, fill=fill) {}
				}
			}
		}
	}
}

describe_meters :: proc(app: ^App, ctx: ^alicorn.UI) {
	if ui.column(ctx, height=-1, grow=1, gap=12, padding=8, label="meters") {
		for deck in 0..<DECK_COUNT {
			if ui.column(ctx, key=ui.key_u64(u64(deck)), gap=4) {
				ui.text(ctx, app.rows[deck], size=12, decorative=true)
				if ui.row(ctx, gap=8, height=WAVEFORM_HEIGHT) {
					app.waveforms[deck] = alicorn.gpu_geometry_surface(ctx, waveform_keys[deck],
						alicorn.layout_style(width=WAVEFORM_WIDTH, height=WAVEFORM_HEIGHT), 1)
					app.meters[deck] = alicorn.gpu_geometry_surface(ctx, meter_keys[deck],
						alicorn.layout_style(width=METER_WIDTH, height=WAVEFORM_HEIGHT), 1)
				}
			}
		}
	}
}

waveform_keys := [DECK_COUNT]string{"waveform-a", "waveform-b"}
meter_keys := [DECK_COUNT]string{"meter-a", "meter-b"}

// Scrolls both waveforms by one column and moves both meters.
update_meters :: proc(app: ^App, rt: ^alicorn.Runtime, frame: int) -> bool {
	segments: [WAVEFORM_COLUMNS+1]alicorn.GPU_Surface_Line_Segment
	rectangles: [2*METER_BARS]alicorn.GPU_Surface_Filled_Rectangle
	for deck in 0..<DECK_COUNT {
		for column in 0..<WAVEFORM_COLUMNS {
			phase := f32(column+frame+deck*97)
			level := 0.15+0.8*abs(math.sin(phase*0.071)*math.sin(phase*0.013))
			half := level*WAVEFORM_HEIGHT/2
			x := f32(column)+0.5
			segments[column] = {start={x, WAVEFORM_HEIGHT/2-half}, end={x, WAVEFORM_HEIGHT/2+half},
				thickness=1, color={0.3, 0.8, 0.75, 1}}
		}
		segments[WAVEFORM_COLUMNS] = {start={WAVEFORM_WIDTH/2, 0}, end={WAVEFORM_WIDTH/2, WAVEFORM_HEIGHT},
			thickness=2, color={1, 1, 1, 1}}
		if !alicorn.gpu_surface_update_geometry(rt, app.waveforms[deck], segments[:], nil) { return false }

		count := 0
		for channel in 0..<2 {
			lit := (frame*(3+channel)+deck*11) % METER_BARS
			for bar in 0..<METER_BARS {
				color := alicorn.Color{0.25, 0.85, 0.35, 1} if bar <= lit else alicorn.Color{0.12, 0.15, 0.18, 1}
				step := f32(WAVEFORM_HEIGHT)/METER_BARS
				rectangles[count] = {bounds={f32(channel)*20+2, WAVEFORM_HEIGHT-f32(bar+1)*step, 16, step-1}, color=color}
				count += 1
			}
		}
		if !alicorn.gpu_surface_update_geometry_with_rectangles(rt, app.meters[deck], rectangles[:count], nil, nil) {
			return false
		}
	}
	return true
}

// The dense text scene under a tab-indicator that slides by retained motion
// alone: after the first description nothing is described again.
describe_tab_motion :: proc(app: ^App, ctx: ^alicorn.UI) {
	if ui.row(ctx, height=6, label="indicator-track") {
		app.indicator = alicorn.container_begin(ctx, .Container, label="tab-indicator",
			color=alicorn.Color{0.12, 0.78, 0.82, 1}, style=alicorn.layout_style(.Row, width=104, height=4))
		alicorn.container_end(ctx)
	}
	describe_dense(app, ctx)
}

tab_motion_retarget :: proc(app: ^App, rt: ^alicorn.Runtime, tab: int, at: alicorn.Motion_Time) -> bool {
	config := alicorn.Motion_Config{omega=14, position_tolerance=0.001, velocity_tolerance=0.01}
	return alicorn.motion_target_translation(rt, app.motion_owner,
		alicorn.Motion_Vector2{f64(tab*TAB_MOTION_STRIDE), 0}, config, .Settle, at) == .Ok
}

// Same colors as the default theme, lightened, with the Scratchpad scene's
// extension roles, so switching between the two repaints everything.
register_alternate_theme :: proc(app: ^App, rt: ^alicorn.Runtime) -> bool {
	theme := alicorn.DEFAULT_STYLE_THEME
	for &color in theme.colors {
		color.r, color.g, color.b = 1-color.r, 1-color.g, 1-color.b
	}
	theme.color_tokens = {
		alicorn.Color{0.70, 0.83, 0.96, 1},
		alicorn.Color{0.76, 0.92, 0.98, 1},
	}
	theme.extension_color_roles = {
		alicorn.Style_Extension_Color_Role_Binding{app.scene.roles.accent_start, alicorn.Style_Color_Token_ID(1)},
		alicorn.Style_Extension_Color_Role_Binding{app.scene.roles.accent_end, alicorn.Style_Color_Token_ID(2)},
	}
	app.alternate_theme = alicorn.style_theme_register(rt, theme)
	return app.alternate_theme != 0
}

geometry_surface_count :: proc(rt: ^alicorn.Runtime) -> int {
	return scratchpad.visible_count(rt, alicorn.paint_command_is_geometry)
}

check_workload :: proc(app: ^App, rt: ^alicorn.Runtime) {
	reason := ""
	switch app.kind {
	case .Scratchpad:
		reason = scratchpad.scene_check(&app.scene, rt)
	case .Dense:
		if painted := scratchpad.visible_count(rt, alicorn.paint_command_is_text); painted != len(app.rows) {
			reason = fmt.tprintf("dense painted %v of %v rows", painted, len(app.rows))
		}
	case .Mixed:
		geometry := geometry_surface_count(rt)
		icons := scratchpad.visible_count(rt, alicorn.paint_command_is_icon)
		images := scratchpad.visible_count(rt, alicorn.paint_command_is_image)
		text := scratchpad.visible_count(rt, alicorn.paint_command_is_text)
		bands := len(app.geometry)
		if geometry != bands || icons != 2*bands || images != 2*bands || text < 2*bands {
			reason = fmt.tprintf("mixed painted geometry %v icons %v images %v text %v", geometry, icons, images, text)
		}
	case .Grid:
		any_command :: proc(command: alicorn.Paint_Command) -> bool { return true }
		if painted := scratchpad.visible_count(rt, any_command); painted < app.primitives {
			reason = fmt.tprintf("grid painted %v of %v primitives", painted, app.primitives)
		}
	case .Meters:
		if painted := geometry_surface_count(rt); painted != 2*DECK_COUNT {
			reason = fmt.tprintf("meters painted %v of %v surfaces", painted, 2*DECK_COUNT)
		}
	case .Tab_Motion:
		if painted := scratchpad.visible_count(rt, alicorn.paint_command_is_text); painted < len(app.rows)-DENSE_COLUMNS {
			reason = fmt.tprintf("tab motion painted %v text rows", painted)
		}
	}
	if reason != "" {
		fmt.eprintln("gpu_frame", "FAIL", "workload", reason)
		os_exit_failure()
	}
}
