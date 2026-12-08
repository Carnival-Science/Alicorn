package main

// Native SDL_GPU presentation cost of Scratchpad-shaped interactions (issues
// #168, #169 and #171). The scene is driven headlessly through testui and its
// retained display list is rendered through the production draw_display_list
// into an offscreen target, so there is no window, swapchain or vsync in the
// measurement. tools/bench_gpu_frame.py adds GPU execution time on macOS.
//
// "dense" is 150 visible text rows with a moving selection. "mixed" interleaves
// text, rounded and clipped surfaces, icons, images and custom geometry so that
// pixel parity covers every run kind.
//
// "damage_floor" is the least a damage-region repaint could cost (issue #170):
// the smallest surface drawn over a persistent frame, then a full-target blit.
//
// A run fails if its scene did not realize the workload it is named for.
//
//   gpu_frame --interaction=unchanged|typing|selection|scroll|tabs|dense|mixed|damage_floor
//             [--scale=2] [--frames=120] [--readback=PATH]

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import alicorn "alicorn:runtime"
import scratchpad "alicorn:benchmarks/scratchpad_scene"
import host "alicorn:native/sdl_gpu"
import "alicorn:testui"
import ui "alicorn:ui"
import "vendor:sdl3"

WARMUP :: 8
FORMAT :: sdl3.GPUTextureFormat.R8G8B8A8_UNORM

DENSE_COLUMNS :: 3
DENSE_ROWS :: 50
IMAGE_SIZE :: 32

Scene_Kind :: enum { Scratchpad, Dense, Mixed }

App :: struct {
	kind: Scene_Kind,
	scene: scratchpad.Scene,
	rows: [DENSE_COLUMNS*DENSE_ROWS]string,
	selected: int,
	image: alicorn.Image_Handle,
	geometry: [4]alicorn.Node_ID,
}

render :: proc(app: ^App, ctx: ^alicorn.UI) {
	switch app.kind {
	case .Scratchpad: scratchpad.scene_describe(&app.scene, ctx)
	case .Dense: describe_dense(app, ctx)
	case .Mixed: describe_mixed(app, ctx)
	}
}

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

initialize :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	_ = scratchpad.register_theme(&app.scene, rt)
	pixels := make([]u8, IMAGE_SIZE*IMAGE_SIZE*4)
	for y in 0..<IMAGE_SIZE {
		for x in 0..<IMAGE_SIZE {
			at := (y*IMAGE_SIZE+x)*4
			pixels[at], pixels[at+1], pixels[at+2], pixels[at+3] = u8(x*8), u8(y*8), 160, 255
		}
	}
	decoded := alicorn.Image_Decoded{IMAGE_SIZE, IMAGE_SIZE, pixels, context.allocator}
	app.image, _ = alicorn.image_adopt_decoded(rt, &decoded)
}

argument :: proc(prefix, fallback: string) -> string {
	for arg in os.args[1:] {
		if strings.has_prefix(arg, prefix) { return arg[len(prefix):] }
	}
	return fallback
}

fail :: proc(message: string) -> ! {
	fmt.eprintln("gpu_frame", "FAIL", message, sdl3.GetError())
	os.exit(1)
}

// Cumulative CPU counters the renderers already keep.
Stage_Counters :: struct {
	text_fingerprint_ns, text_rebuild_ns, text_rebuilds, text_upload_bytes: u64,
	solid_build_ns, solid_visibility_ns, solid_expand_ns, solid_upload_bytes: u64,
	solid_draw_calls, atlas_upload_bytes: u64,
}

stage_counters :: proc(text: ^host.Native_Text_Renderer, solid: ^host.Native_Solid_Renderer) -> Stage_Counters {
	return {
		text.fingerprint_ns, text.mesh_rebuild_ns, text.mesh_rebuilds, text.vertex_upload_bytes,
		solid.build_ns, solid.visibility_ns, solid.expand_ns, solid.vertex_upload_bytes,
		solid.draw_calls+solid.shadow_draw_calls, text.atlas_upload_bytes,
	}
}

// Sum of every command's clipped bounds over the target area. Bounds include
// pixels a command does not shade, so this is an upper estimate of overdraw.
bounds_coverage :: proc(display: []alicorn.Paint_Command, width, height: f32) -> f32 {
	total := f32(0)
	for command in display {
		x0 := max(command.bounds.x+command.translation[0], command.clip.x, 0)
		y0 := max(command.bounds.y+command.translation[1], command.clip.y, 0)
		x1 := min(command.bounds.x+command.translation[0]+command.bounds.w, command.clip.x+command.clip.w, width)
		y1 := min(command.bounds.y+command.translation[1]+command.bounds.h, command.clip.y+command.clip.h, height)
		if x1 > x0 && y1 > y0 { total += (x1-x0)*(y1-y0) }
	}
	return total/(width*height)
}

smallest_surface :: proc(display: []alicorn.Paint_Command) -> int {
	found, area := -1, f32(0)
	for command, index in display {
		kind, _ := host.native_paint_run(display, index)
		size := command.bounds.w*command.bounds.h
		if kind == .Surface && size > 0 && (found < 0 || size < area) { found, area = index, size }
	}
	return found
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
		geometry := scratchpad.visible_count(rt, alicorn.paint_command_is_geometry)
		icons := scratchpad.visible_count(rt, alicorn.paint_command_is_icon)
		images := scratchpad.visible_count(rt, alicorn.paint_command_is_image)
		text := scratchpad.visible_count(rt, alicorn.paint_command_is_text)
		bands := len(app.geometry)
		if geometry != bands || icons != 2*bands || images != 2*bands || text < 2*bands {
			reason = fmt.tprintf("mixed painted geometry %v icons %v images %v text %v", geometry, icons, images, text)
		}
	}
	if reason != "" {
		fmt.eprintln("gpu_frame", "FAIL", "workload", reason)
		os.exit(1)
	}
}

percentile :: proc(values: []i64, fraction: f64) -> i64 {
	slice.sort(values)
	return values[int(fraction*f64(len(values)-1))]
}

main :: proc() {
	name := argument("--interaction=", "unchanged")
	// "unchanged" re-presents one retained display list, as a host does for a
	// frame that changed no pixels.
	damage_floor := name == "damage_floor"
	unchanged := name == "unchanged" || damage_floor
	kind := Scene_Kind.Dense if name == "dense" else .Mixed if name == "mixed" else .Scratchpad
	interaction := scratchpad.Interaction.Idle
	if !unchanged && kind == .Scratchpad {
		parsed, ok := scratchpad.interaction_from_name(name)
		if !ok { fail("unknown interaction") }
		interaction = parsed
	}
	scale, scale_ok := strconv.parse_f32(argument("--scale=", "2"))
	frames, frames_ok := strconv.parse_int(argument("--frames=", "120"))
	if !scale_ok || !frames_ok || scale <= 0 || frames <= 0 { fail("bad --scale or --frames") }
	readback_path := argument("--readback=", "")

	app := App{kind=kind}
	for &row, index in app.rows {
		row = fmt.aprintf("%03d  state.values[%d] += delta * scale", index, index%17)
	}
	if !scratchpad.scene_init(&app.scene, interaction, context.allocator) { fail("scene init") }
	handle, status := testui.open(&app, render,
		width=scratchpad.SCRATCHPAD_WIDTH, height=scratchpad.SCRATCHPAD_HEIGHT,
		scale=scale, initialize=initialize)
	if status != .Ok { fail("scene did not stabilize") }
	defer testui.close(&handle)
	rt := handle.runtime
	if kind == .Scratchpad { _ = scratchpad.scene_focus_field(&app.scene, rt) }
	if kind == .Mixed {
		for id in app.geometry {
			rectangles := [2]alicorn.GPU_Surface_Filled_Rectangle{
				{bounds={0, 0, 160, 48}, color={0.1, 0.2, 0.3, 1}},
				{bounds={8, 8, 90, 20}, color={0.9, 0.6, 0.2, 0.7}},
			}
			// The second segment leaves the surface, exercising its scissor.
			segments := [2]alicorn.GPU_Surface_Line_Segment{
				{start={0, 24}, end={160, 40}, thickness=2, color={0.3, 0.9, 0.7, 1}},
				{start={100, -20}, end={200, 70}, thickness=4, color={1, 1, 1, 0.8}},
			}
			if !alicorn.gpu_surface_update_geometry_with_rectangles(rt, id, rectangles[:], segments[:], nil) {
				fail("geometry payload")
			}
		}
	}
	if testui.step(&handle, testui.Input{kind=.Time_Advance, delta_ns=16_000_000}) != .Ok { fail("focus turn") }

	if !sdl3.Init({.VIDEO}) { fail("SDL_Init") }
	defer sdl3.Quit()
	device := sdl3.CreateGPUDevice({.SPIRV, .DXIL, .MSL}, false, nil)
	if device == nil { fail("SDL_CreateGPUDevice") }
	defer sdl3.DestroyGPUDevice(device)
	text, text_ok := host.native_text_make(device, FORMAT, rt)
	surface, surface_ok := host.native_surface_make(device, FORMAT, rt)
	solid, solid_ok := host.native_solid_make(device, FORMAT, rt)
	if !text_ok || !surface_ok || !solid_ok { fail("renderer creation") }
	defer host.native_text_destroy(&text)
	defer host.native_surface_destroy(&surface)
	defer host.native_solid_destroy(&solid)

	width := sdl3.Uint32(f32(scratchpad.SCRATCHPAD_WIDTH)*scale)
	height := sdl3.Uint32(f32(scratchpad.SCRATCHPAD_HEIGHT)*scale)
	target := sdl3.CreateGPUTexture(device, sdl3.GPUTextureCreateInfo{
		type=.D2, format=FORMAT, usage={.COLOR_TARGET, .SAMPLER}, width=width, height=height,
		layer_count_or_depth=1, num_levels=1, sample_count=._1,
	})
	if target == nil { fail("target") }
	defer sdl3.ReleaseGPUTexture(device, target)
	// Stands in for the swapchain when damage_floor blits its persistent frame.
	presented := sdl3.CreateGPUTexture(device, sdl3.GPUTextureCreateInfo{
		type=.D2, format=FORMAT, usage={.COLOR_TARGET, .SAMPLER}, width=width, height=height,
		layer_count_or_depth=1, num_levels=1, sample_count=._1,
	})
	if presented == nil { fail("presented target") }
	defer sdl3.ReleaseGPUTexture(device, presented)

	encode := make([]i64, frames)
	completion := make([]i64, frames)
	commands, text_commands, runs := 0, 0, 0
	coverage := f32(0)
	before: Stage_Counters
	uploading, steady: [dynamic]i64
	for index in 0..<WARMUP+frames {
		if !unchanged {
			if kind == .Scratchpad {
				if !scratchpad.scene_apply_step(&app.scene, rt, u64(index)) { fail("interaction did not apply") }
			} else {
				app.selected = index % len(app.rows)
				alicorn.invalidate_root(rt, "move selection")
			}
			if testui.step(&handle, testui.Input{kind=.Time_Advance, delta_ns=16_000_000}) != .Ok { fail("turn") }
		}
		view, view_ok := alicorn.paint_display_list(rt)
		if !view_ok { fail("display list") }

		drawn := view.commands
		// The first frame fills the persistent target.
		repaint := damage_floor && index > 0
		if repaint {
			at := smallest_surface(view.commands)
			if at < 0 { fail("no surface to repaint") }
			drawn = view.commands[at:at+1]
		}
		if index == WARMUP {
			check_workload(&app, rt)
			before = stage_counters(&text, &solid)
		}

		command := sdl3.AcquireGPUCommandBuffer(device)
		if command == nil { fail("command buffer") }
		atlas_before := text.atlas_upload_bytes
		started := time.tick_now()
		if !host.draw_display_list(command, target, width, height, &text, &surface, &solid,
			drawn, scale, scale, clear_background=!repaint) {
			fail("draw_display_list")
		}
		if damage_floor {
			sdl3.BlitGPUTexture(command, sdl3.GPUBlitInfo{
				source={texture=target, w=width, h=height},
				destination={texture=presented, w=width, h=height},
				load_op=.DONT_CARE, filter=.NEAREST,
			})
		}
		encode_ns := time.duration_nanoseconds(time.tick_since(started))
		started = time.tick_now()
		fence := sdl3.SubmitGPUCommandBufferAndAcquireFence(command)
		if fence == nil { fail("submit") }
		fences := [1]^sdl3.GPUFence{fence}
		if !sdl3.WaitForGPUFences(device, true, &fences[0], 1) { fail("fence") }
		sdl3.ReleaseGPUFence(device, fence)
		host.native_text_commit_submission(&text)
		host.native_surface_commit_submission(&surface)
		host.native_solid_commit_submission(&solid)

		if index >= WARMUP {
			encode[index-WARMUP] = encode_ns
			append(&uploading if text.atlas_upload_bytes != atlas_before else &steady, encode_ns)
			completion[index-WARMUP] = time.duration_nanoseconds(time.tick_since(started))
		}
		commands = len(view.commands)
		coverage = bounds_coverage(view.commands, f32(scratchpad.SCRATCHPAD_WIDTH), f32(scratchpad.SCRATCHPAD_HEIGHT))
		text_commands, runs = 0, 0
		for start := 0; start < len(view.commands); {
			kind, end := host.native_paint_run(view.commands, start)
			if kind == .Text { text_commands += 1 }
			runs += 1
			start = end
		}
	}

	check_workload(&app, rt)
	after := stage_counters(&text, &solid)
	total: i64
	for value in encode { total += value }
	per_frame :: proc(after, before: u64, frames: int) -> u64 { return (after-before)/u64(frames) }

	if readback_path != "" {
		size := width*height*4
		download := sdl3.CreateGPUTransferBuffer(device, {usage=.DOWNLOAD, size=size})
		if download == nil { fail("readback buffer") }
		defer sdl3.ReleaseGPUTransferBuffer(device, download)
		command := sdl3.AcquireGPUCommandBuffer(device)
		copy_pass := sdl3.BeginGPUCopyPass(command)
		sdl3.DownloadFromGPUTexture(copy_pass, {texture=target, w=width, h=height, d=1},
			{transfer_buffer=download, pixels_per_row=width, rows_per_layer=height})
		sdl3.EndGPUCopyPass(copy_pass)
		fence := sdl3.SubmitGPUCommandBufferAndAcquireFence(command)
		fences := [1]^sdl3.GPUFence{fence}
		if !sdl3.WaitForGPUFences(device, true, &fences[0], 1) { fail("readback fence") }
		sdl3.ReleaseGPUFence(device, fence)
		mapped := sdl3.MapGPUTransferBuffer(device, download, false)
		if mapped == nil { fail("readback map") }
		if os.write_entire_file(readback_path, (cast([^]u8)mapped)[:size]) != nil { fail("readback write") }
		sdl3.UnmapGPUTransferBuffer(device, download)
	}

	fmt.println("gpu_frame", "interaction", name, "driver", sdl3.GetGPUDeviceDriver(device),
		"scale", scale, "frames", frames, "commands", commands, "text_commands", text_commands,
		"paint_runs", runs,
		"encode_p50_ns", percentile(encode, 0.50), "encode_p95_ns", percentile(encode, 0.95),
		"submit_to_fence_p50_ns", percentile(completion, 0.50),
		"submit_to_fence_p95_ns", percentile(completion, 0.95),
		"encode_mean_ns", total/i64(frames),
		"text_fingerprint_mean_ns", per_frame(after.text_fingerprint_ns, before.text_fingerprint_ns, frames),
		"text_rebuild_mean_ns", per_frame(after.text_rebuild_ns, before.text_rebuild_ns, frames),
		"text_rebuilds", after.text_rebuilds-before.text_rebuilds,
		"text_upload_bytes", per_frame(after.text_upload_bytes, before.text_upload_bytes, frames),
		"solid_build_mean_ns", per_frame(after.solid_build_ns, before.solid_build_ns, frames),
		"solid_visibility_mean_ns", per_frame(after.solid_visibility_ns, before.solid_visibility_ns, frames),
		"solid_expand_mean_ns", per_frame(after.solid_expand_ns, before.solid_expand_ns, frames),
		"solid_upload_bytes", per_frame(after.solid_upload_bytes, before.solid_upload_bytes, frames),
		"atlas_upload_bytes", per_frame(after.atlas_upload_bytes, before.atlas_upload_bytes, frames),
		"solid_draw_calls", per_frame(after.solid_draw_calls, before.solid_draw_calls, frames),
		"text_draw_calls", len(text.draws), "glyph_quads", len(text.vertices)/6,
		"bounds_coverage", coverage,
		"atlas_upload_frames", len(uploading),
		"encode_atlas_frames_p50_ns", percentile(uploading[:], 0.50) if len(uploading) > 0 else 0,
		"encode_other_frames_p50_ns", percentile(steady[:], 0.50) if len(steady) > 0 else 0)
}
