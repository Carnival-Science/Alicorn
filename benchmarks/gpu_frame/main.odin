package main

// Native SDL_GPU presentation cost of Scratchpad-shaped interactions (issues
// #168, #169 and #171). The scene is driven headlessly through testui and its
// retained display list is rendered through the production draw_display_list
// into an offscreen target, so there is no window, swapchain or vsync in the
// measurement. tools/bench_gpu_frame.py adds GPU execution time on macOS.
//
// "dense" is 150 visible text rows with a moving selection. "mixed" interleaves
// text, rounded and clipped surfaces, icons, images and custom geometry so that
// pixel parity covers every run kind. "grid_one" and "grid_all" change one or
// all of --primitives panels. "meters" updates two waveforms and their meters,
// and "tab_motion" slides an indicator over dense text, both without a
// description.
//
// "damage_floor" is the least a damage-region repaint could cost (issue #170):
// the smallest surface drawn over a persistent frame, then a full-target blit.
//
// --gpu-batch estimates GPU execution time where no GPU trace is available: it
// records the last frame many times into one command buffer and reports the
// slope of submit-to-fence time against the number of copies.
//
// --recreate=N destroys and recreates the device and renderers N times and
// fails unless the same display list renders the same pixels afterwards.
//
// A run fails if its scene did not realize the workload it is named for.
//
//   gpu_frame --interaction=unchanged|typing|selection|scroll|tabs|resize|theme|
//                           dense|mixed|grid_one|grid_all|meters|tab_motion|damage_floor
//             [--scale=2] [--frames=120] [--primitives=1000] [--driver=NAME]
//             [--gpu-batch] [--recreate=N] [--readback=PATH]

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

Scene_Kind :: enum { Scratchpad, Dense, Mixed, Grid, Meters, Tab_Motion }

App :: struct {
	kind: Scene_Kind,
	scene: scratchpad.Scene,
	rows: [DENSE_COLUMNS*DENSE_ROWS]string,
	selected: int,
	image: alicorn.Image_Handle,
	geometry: [4]alicorn.Node_ID,
	primitives, epoch: int,
	waveforms, meters: [DECK_COUNT]alicorn.Node_ID,
	indicator: alicorn.Node_ID,
	motion_owner: alicorn.Motion_Owner_Handle,
	alternate_theme: alicorn.Style_Theme_ID,
}

render :: proc(app: ^App, ctx: ^alicorn.UI) {
	switch app.kind {
	case .Scratchpad: scratchpad.scene_describe(&app.scene, ctx)
	case .Dense: describe_dense(app, ctx)
	case .Mixed: describe_mixed(app, ctx)
	case .Grid: describe_grid(app, ctx)
	case .Meters: describe_meters(app, ctx)
	case .Tab_Motion: describe_tab_motion(app, ctx)
	}
}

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

os_exit_failure :: proc() -> ! { os.exit(1) }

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

has_argument :: proc(name: string) -> bool {
	for arg in os.args[1:] {
		if arg == name { return true }
	}
	return false
}

Renderers :: struct {
	device: ^sdl3.GPUDevice,
	text: host.Native_Text_Renderer,
	surface: host.Native_Surface_Renderer,
	solid: host.Native_Solid_Renderer,
	target, presented: ^sdl3.GPUTexture,
	width, height: sdl3.Uint32,
}

renderers_make :: proc(r: ^Renderers, rt: ^alicorn.Runtime, driver: cstring, scale: f32) {
	r.device = sdl3.CreateGPUDevice({.SPIRV, .DXIL, .MSL}, false, driver)
	if r.device == nil { fail("SDL_CreateGPUDevice") }
	text_ok, surface_ok, solid_ok: bool
	r.text, text_ok = host.native_text_make(r.device, FORMAT, rt)
	r.surface, surface_ok = host.native_surface_make(r.device, FORMAT, rt)
	r.solid, solid_ok = host.native_solid_make(r.device, FORMAT, rt)
	if !text_ok || !surface_ok || !solid_ok { fail("renderer creation") }
	r.width = sdl3.Uint32(f32(scratchpad.SCRATCHPAD_WIDTH)*scale)
	r.height = sdl3.Uint32(f32(scratchpad.SCRATCHPAD_HEIGHT)*scale)
	info := sdl3.GPUTextureCreateInfo{
		type=.D2, format=FORMAT, usage={.COLOR_TARGET, .SAMPLER}, width=r.width, height=r.height,
		layer_count_or_depth=1, num_levels=1, sample_count=._1,
	}
	r.target = sdl3.CreateGPUTexture(r.device, info)
	// Stands in for the swapchain when damage_floor blits its persistent frame.
	r.presented = sdl3.CreateGPUTexture(r.device, info)
	if r.target == nil || r.presented == nil { fail("target") }
}

renderers_destroy :: proc(r: ^Renderers) {
	sdl3.ReleaseGPUTexture(r.device, r.target)
	sdl3.ReleaseGPUTexture(r.device, r.presented)
	host.native_solid_destroy(&r.solid)
	host.native_surface_destroy(&r.surface)
	host.native_text_destroy(&r.text)
	sdl3.DestroyGPUDevice(r.device)
	r^ = {}
}

// Records one frame of the display list into command.
encode_frame :: proc(r: ^Renderers, command: ^sdl3.GPUCommandBuffer, drawn: []alicorn.Paint_Command,
	scale: f32, clear, blit: bool) {
	if !host.draw_display_list(command, r.target, r.width, r.height, &r.text, &r.surface, &r.solid,
		drawn, scale, scale, clear_background=clear) {
		fail("draw_display_list")
	}
	if blit {
		sdl3.BlitGPUTexture(command, sdl3.GPUBlitInfo{
			source={texture=r.target, w=r.width, h=r.height},
			destination={texture=r.presented, w=r.width, h=r.height},
			load_op=.DONT_CARE, filter=.NEAREST,
		})
	}
}

// Submits and waits, returning the time from submit to a signaled fence.
submit_and_wait :: proc(r: ^Renderers, command: ^sdl3.GPUCommandBuffer) -> i64 {
	started := time.tick_now()
	fence := sdl3.SubmitGPUCommandBufferAndAcquireFence(command)
	if fence == nil { fail("submit") }
	fences := [1]^sdl3.GPUFence{fence}
	if !sdl3.WaitForGPUFences(r.device, true, &fences[0], 1) { fail("fence") }
	elapsed := time.duration_nanoseconds(time.tick_since(started))
	sdl3.ReleaseGPUFence(r.device, fence)
	host.native_text_commit_submission(&r.text)
	host.native_surface_commit_submission(&r.surface)
	host.native_solid_commit_submission(&r.solid)
	return elapsed
}

GPU_BATCH_SMALL :: 16
GPU_BATCH_LARGE :: 64
GPU_BATCH_REPEATS :: 15

// Median GPU time of one more copy of the frame, from the difference between
// two batch sizes, which cancels the submission and fence latency.
gpu_frame_estimate :: proc(r: ^Renderers, drawn: []alicorn.Paint_Command, scale: f32, clear, blit: bool) -> i64 {
	sizes := [2]int{GPU_BATCH_SMALL, GPU_BATCH_LARGE}
	times: [2][GPU_BATCH_REPEATS]i64
	// The first round only warms clocks and buffer pools.
	for round in -1..<GPU_BATCH_REPEATS {
		for size, at in sizes {
			command := sdl3.AcquireGPUCommandBuffer(r.device)
			if command == nil { fail("command buffer") }
			for _ in 0..<size { encode_frame(r, command, drawn, scale, clear, blit) }
			elapsed := submit_and_wait(r, command)
			if round >= 0 { times[at][round] = elapsed }
		}
		free_all(context.temp_allocator)
	}
	return (percentile(times[1][:], 0.50)-percentile(times[0][:], 0.50))/(GPU_BATCH_LARGE-GPU_BATCH_SMALL)
}

// The caller owns the returned RGBA pixels of the target.
read_target :: proc(r: ^Renderers) -> []u8 {
	size := r.width*r.height*4
	download := sdl3.CreateGPUTransferBuffer(r.device, {usage=.DOWNLOAD, size=size})
	if download == nil { fail("readback buffer") }
	defer sdl3.ReleaseGPUTransferBuffer(r.device, download)
	command := sdl3.AcquireGPUCommandBuffer(r.device)
	copy_pass := sdl3.BeginGPUCopyPass(command)
	sdl3.DownloadFromGPUTexture(copy_pass, {texture=r.target, w=r.width, h=r.height, d=1},
		{transfer_buffer=download, pixels_per_row=r.width, rows_per_layer=r.height})
	sdl3.EndGPUCopyPass(copy_pass)
	fence := sdl3.SubmitGPUCommandBufferAndAcquireFence(command)
	fences := [1]^sdl3.GPUFence{fence}
	if !sdl3.WaitForGPUFences(r.device, true, &fences[0], 1) { fail("readback fence") }
	sdl3.ReleaseGPUFence(r.device, fence)
	mapped := sdl3.MapGPUTransferBuffer(r.device, download, false)
	if mapped == nil { fail("readback map") }
	pixels := make([]u8, size)
	copy(pixels, (cast([^]u8)mapped)[:size])
	sdl3.UnmapGPUTransferBuffer(r.device, download)
	return pixels
}

draw_once :: proc(r: ^Renderers, drawn: []alicorn.Paint_Command, scale: f32) {
	command := sdl3.AcquireGPUCommandBuffer(r.device)
	if command == nil { fail("command buffer") }
	encode_frame(r, command, drawn, scale, true, false)
	_ = submit_and_wait(r, command)
}

// One application turn, driven directly so that testui's own observation work
// is not measured: describe if invalidated, otherwise present retained changes.
run_turn :: proc(handle: ^testui.Test_Handle(App), at: alicorn.Motion_Time) {
	rt := handle.runtime
	for _ in 0..<testui.MAX_DESCRIPTIONS_PER_TURN {
		_ = alicorn.motion_clock_set_time(rt, at)
		if rt.invalidated {
			if !testui.describe_once(handle) { fail("description") }
		} else if alicorn.presentation_needs_frame(rt) {
			ctx, ready := alicorn.begin_presentation_frame(rt)
			if ready { alicorn.end_presentation_frame(&ctx) }
		}
		if !rt.invalidated && !alicorn.presentation_needs_frame(rt) { return }
	}
	fail("turn did not stabilize")
}

apply_interaction :: proc(app: ^App, rt: ^alicorn.Runtime, name: string, index: int, at: alicorn.Motion_Time) {
	switch name {
	case "unchanged", "damage_floor":
		return
	case "dense", "mixed":
		app.selected = index % len(app.rows)
		alicorn.invalidate_root(rt, "move selection")
	case "grid_one":
		app.selected = (index*37) % app.primitives
		alicorn.invalidate_root(rt, "change one primitive")
	case "grid_all":
		app.epoch = index
		alicorn.invalidate_root(rt, "change every primitive")
	case "meters":
		if !update_meters(app, rt, index) { fail("meter payload") }
	case "tab_motion":
		if index % TAB_MOTION_RETARGET_FRAMES == 0 {
			if !tab_motion_retarget(app, rt, (index/TAB_MOTION_RETARGET_FRAMES)%7, at) { fail("retarget") }
		}
		if alicorn.motion_tick(rt, at).status != .Ok { fail("motion tick") }
	case "theme":
		app.scene.theme, app.alternate_theme = app.alternate_theme, app.scene.theme
		alicorn.invalidate_root(rt, "switch theme")
	case:
		if !scratchpad.scene_apply_step(&app.scene, rt, u64(index)) { fail("interaction did not apply") }
	}
}

main :: proc() {
	allocations: Allocation_Counter
	context.allocator = counting_allocator(&allocations)

	name := argument("--interaction=", "unchanged")
	// "unchanged" re-presents one retained display list, as a host does for a
	// frame that changed no pixels.
	damage_floor := name == "damage_floor"
	kind := Scene_Kind.Scratchpad
	interaction := scratchpad.Interaction.Idle
	switch name {
	case "unchanged", "damage_floor", "theme":
	case "dense": kind = .Dense
	case "mixed": kind = .Mixed
	case "grid_one", "grid_all": kind = .Grid
	case "meters": kind = .Meters
	case "tab_motion": kind = .Tab_Motion
	case:
		parsed, ok := scratchpad.interaction_from_name(name)
		if !ok { fail("unknown interaction") }
		interaction = parsed
	}
	scale, scale_ok := strconv.parse_f32(argument("--scale=", "2"))
	frames, frames_ok := strconv.parse_int(argument("--frames=", "120"))
	if !scale_ok || !frames_ok || scale <= 0 || frames <= 0 { fail("bad --scale or --frames") }
	primitives, primitives_ok := strconv.parse_int(argument("--primitives=", "1000"))
	if !primitives_ok || primitives <= 0 || primitives > GRID_MAX_PRIMITIVES { fail("bad --primitives") }
	recreations, recreations_ok := strconv.parse_int(argument("--recreate=", "0"))
	if !recreations_ok || recreations < 0 { fail("bad --recreate") }
	readback_path := argument("--readback=", "")
	driver_name := argument("--driver=", "")
	driver: cstring = nil if driver_name == "" else strings.clone_to_cstring(driver_name)

	app := App{kind=kind, primitives=primitives}
	for &row, index in app.rows {
		row = fmt.aprintf("%03d  state.values[%d] += delta * scale", index, index%17)
	}
	if !scratchpad.scene_init(&app.scene, interaction, context.allocator) { fail("scene init") }
	handle, status := testui.open_host(&app, render,
		width=scratchpad.SCRATCHPAD_WIDTH, height=scratchpad.SCRATCHPAD_HEIGHT,
		scale=scale, initialize=initialize,
		// Measured turns keep the work the scenario asks for (see ordinary_path).
		interaction_update_policy=.Explicit)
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
	if kind == .Meters && !update_meters(&app, rt, 0) { fail("meter payload") }
	if name == "theme" && !register_alternate_theme(&app, rt) { fail("alternate theme") }
	at := alicorn.Motion_Time(FRAME_NS)
	run_turn(&handle, at)
	if kind == .Tab_Motion {
		owner, owner_status := alicorn.motion_owner_begin(rt, app.indicator)
		if owner_status != .Ok { fail("motion owner") }
		app.motion_owner = owner
	}

	if !sdl3.Init({.VIDEO}) { fail("SDL_Init") }
	defer sdl3.Quit()
	r: Renderers
	renderers_make(&r, rt, driver, scale)
	defer renderers_destroy(&r)

	samples := samples_make(frames)
	commands, text_commands, runs := 0, 0, 0
	coverage := f32(0)
	before: Stage_Counters
	uploading, steady: [dynamic]i64
	reserve(&uploading, frames)
	reserve(&steady, frames)
	turn_requests, turn_bytes, encode_requests, encode_bytes: u64
	described_before, shaped_before: u64
	for index in 0..<WARMUP+frames {
		at = alicorn.Motion_Time(i64(index+2)*FRAME_NS)
		if index == WARMUP {
			described_before = rt.stats.descriptions_emitted
			shaped_before = rt.stats.text_shape_requests
		}
		stages_before := rt.stats.stage_timings_ns
		requests_before, bytes_before := allocations.requests, allocations.bytes
		started := time.tick_now()
		apply_interaction(&app, rt, name, index, at)
		run_turn(&handle, at)
		turn_ns := time.duration_nanoseconds(time.tick_since(started))
		if index >= WARMUP {
			turn_requests += allocations.requests-requests_before
			turn_bytes += allocations.bytes-bytes_before
		}
		view, view_ok := alicorn.paint_display_list(rt)
		if !view_ok { fail("display list") }

		drawn := view.commands
		// The first frame fills the persistent target.
		repaint := damage_floor && index > 0
		if repaint {
			found := smallest_surface(view.commands)
			if found < 0 { fail("no surface to repaint") }
			drawn = view.commands[found:found+1]
		}
		if index == WARMUP {
			check_workload(&app, rt)
			before = stage_counters(&r.text, &r.solid)
		}

		command := sdl3.AcquireGPUCommandBuffer(r.device)
		if command == nil { fail("command buffer") }
		atlas_before := r.text.atlas_upload_bytes
		requests_before, bytes_before = allocations.requests, allocations.bytes
		started = time.tick_now()
		encode_frame(&r, command, drawn, scale, !repaint, damage_floor)
		encode_ns := time.duration_nanoseconds(time.tick_since(started))
		if index >= WARMUP {
			encode_requests += allocations.requests-requests_before
			encode_bytes += allocations.bytes-bytes_before
		}
		completion_ns := submit_and_wait(&r, command)
		alicorn.frame_submission_succeeded(rt)

		if index >= WARMUP {
			sample := index-WARMUP
			samples.encode[sample] = encode_ns
			samples.completion[sample] = completion_ns
			samples.turn[sample] = turn_ns
			samples.cpu[sample] = turn_ns+encode_ns
			for stage in REPORTED_STAGES {
				samples.stages[stage][sample] = i64(rt.stats.stage_timings_ns[stage]-stages_before[stage])
			}
			append(&uploading if r.text.atlas_upload_bytes != atlas_before else &steady, encode_ns)
		}
		commands = len(view.commands)
		coverage = bounds_coverage(view.commands, f32(scratchpad.SCRATCHPAD_WIDTH), f32(scratchpad.SCRATCHPAD_HEIGHT))
		text_commands, runs = 0, 0
		for start := 0; start < len(view.commands); {
			run, end := host.native_paint_run(view.commands, start)
			if run == .Text { text_commands += 1 }
			runs += 1
			start = end
		}
		free_all(context.temp_allocator)
	}

	check_workload(&app, rt)
	// Motion and surface payload updates must not describe or reshape anything.
	if (kind == .Meters || kind == .Tab_Motion) &&
	   (rt.stats.descriptions_emitted != described_before || rt.stats.text_shape_requests != shaped_before) {
		fail("a presentation-only interaction described or reshaped")
	}
	after := stage_counters(&r.text, &r.solid)
	memory := process_memory()
	text_draws, glyph_quads := len(r.text.draws), len(r.text.vertices)/6
	per_frame :: proc(after, before: u64, frames: int) -> u64 { return (after-before)/u64(frames) }
	driver_used := sdl3.GetGPUDeviceDriver(r.device)
	device_name := sdl3.GetStringProperty(sdl3.GetGPUDeviceProperties(r.device), sdl3.PROP_GPU_DEVICE_NAME_STRING, "unknown")
	device_label, _ := strings.replace_all(string(device_name), " ", "_")

	view, view_ok := alicorn.paint_display_list(rt)
	if !view_ok { fail("display list") }

	gpu_estimate := i64(0)
	if has_argument("--gpu-batch") {
		drawn := view.commands
		if damage_floor {
			found := smallest_surface(view.commands)
			drawn = view.commands[found:found+1]
		}
		gpu_estimate = gpu_frame_estimate(&r, drawn, scale, !damage_floor, damage_floor)
	}

	fmt.print("gpu_frame", "interaction", name, "driver", driver_used, "device", device_label,
		"scale", scale, "frames", frames, "primitives", primitives if kind == .Grid else 0,
		"commands", commands, "text_commands", text_commands, "paint_runs", runs)
	fmt.print("", "encode_mean_ns", mean(samples.encode))
	print_percentiles("encode", samples.encode)
	print_percentiles("submit_to_fence", samples.completion)
	print_percentiles("turn", samples.turn)
	print_percentiles("cpu", samples.cpu)
	for stage in REPORTED_STAGES {
		label := strings.to_lower(fmt.tprintf("%v", stage), context.temp_allocator)
		fmt.print("", fmt.tprintf("%s_p50_ns", label), percentile(samples.stages[stage], 0.50),
			fmt.tprintf("%s_p99_ns", label), percentile(samples.stages[stage], 0.99))
	}
	fmt.print("",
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
		"text_draw_calls", text_draws, "glyph_quads", glyph_quads,
		"bounds_coverage", coverage,
		"atlas_upload_frames", len(uploading),
		"encode_atlas_frames_p50_ns", percentile(uploading[:], 0.50) if len(uploading) > 0 else 0,
		"encode_other_frames_p50_ns", percentile(steady[:], 0.50) if len(steady) > 0 else 0)
	fmt.print("",
		"turn_alloc_requests", turn_requests/u64(frames), "turn_alloc_bytes", turn_bytes/u64(frames),
		"encode_alloc_requests", encode_requests/u64(frames), "encode_alloc_bytes", encode_bytes/u64(frames),
		"private_bytes", memory.private_bytes, "working_set_bytes", memory.working_set_bytes,
		"gpu_local_bytes", memory.gpu_local_bytes, "gpu_shared_bytes", memory.gpu_shared_bytes,
		"gpu_estimate_ns", gpu_estimate)

	if readback_path != "" {
		pixels := read_target(&r)
		defer delete(pixels)
		if os.write_entire_file(readback_path, pixels) != nil { fail("readback write") }
	}

	if recreations > 0 {
		// A full redraw of the final list before and after losing the device.
		draw_once(&r, view.commands, scale)
		expected := read_target(&r)
		defer delete(expected)
		create := make([]i64, recreations)
		first_frame := make([]i64, recreations)
		for round in 0..<recreations {
			renderers_destroy(&r)
			started := time.tick_now()
			renderers_make(&r, rt, driver, scale)
			create[round] = time.duration_nanoseconds(time.tick_since(started))
			started = time.tick_now()
			draw_once(&r, view.commands, scale)
			first_frame[round] = time.duration_nanoseconds(time.tick_since(started))
			actual := read_target(&r)
			defer delete(actual)
			if !slice.equal(expected, actual) { fail("pixels differ after device recreation") }
		}
		fmt.print("", "recreations", recreations,
			"recreate_p50_ns", percentile(create, 0.50), "recreate_first_frame_p50_ns", percentile(first_frame, 0.50))
	}
	fmt.println()
}
