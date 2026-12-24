#+build !js

package webgpu_descriptor_stress

// Issue #292 P1 stress fixture. Runs real-GPU workloads through the ordinary
// ui/webgpu.run path (so the default restricted-backend + 16,384
// maxNonSamplerBindings config applies) and checks that no WebGPU validation
// or descriptor-exhaustion errors occur:
//
//   --mode=images     many retained RGBA images (one texture/view/bind group each)
//   --mode=churn      repeated image create/destroy batches with GPU completion
//   --mode=fonts      large multi-size glyph sets that grow the text atlas pages
//   --mode=windows    repeated secondary-window open/present/close cycles
//   --mode=capacity   direct wgpu check that the configured descriptor capacity
//                     accepts 16,384 non-sampler entries with margin
//
// Run with tools/validate_webgpu_descriptor_stress.ps1.

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:unicode/utf8"
import alicorn "alicorn:runtime"
import host "alicorn:host/sdl3"
import "vendor:wgpu"
import ui "alicorn:ui"
import webgpu "alicorn:ui/webgpu"

Stress_Mode :: enum {
	Images,
	Churn,
	Fonts,
	Windows,
	Capacity,
}

STRESS_IMAGE_COUNT :: 2048
STRESS_IMAGE_ROWS :: 32
STRESS_IMAGE_COLUMNS :: 64
STRESS_CHURN_BASE :: 256
STRESS_CHURN_BATCH :: 128
STRESS_CHURN_BATCHES :: 32
STRESS_CHILD_IMAGES :: 128
STRESS_CHILD_FRAMES :: 4
STRESS_WINDOW_CYCLES :: 6

Stress_Child :: struct {
	primary: ^Stress_App,
	active: bool,
	stopped: bool,
	failed: bool,
	rt: ^alicorn.Runtime,
	images: [STRESS_CHILD_IMAGES]alicorn.Image_Handle,
	image_count: int,
	frames: int,
	quit: alicorn.Hosted_Quit_Service,
	windows: ui.UI_Window_Service,
	allocator: mem.Allocator,
}

Stress_App :: struct {
	mode: Stress_Mode,
	allocator: mem.Allocator,
	rt: ^alicorn.Runtime,
	quit: alicorn.Hosted_Quit_Service,
	windows: ui.UI_Window_Service,
	base_images: [dynamic]alicorn.Image_Handle,
	churn_images: [dynamic]alicorn.Image_Handle,
	churn_per_batch: int,
	churn_batches: int,
	churn_created: int,
	rendered_frames: int,
	churn_step: int,
	font_phase: int,
	font_text: string,
	font_chunks: [dynamic]string,
	font_rune_count: int,
	atlas_pages_start: int,
	cycles_started: int,
	cycle_target: int,
	windows_reported: bool,
	finished: bool,
	failed: bool,
	child: Stress_Child,
}

stress_make_image :: proc(
	rt: ^alicorn.Runtime,
	width, height: int,
	seed: u32,
	allocator: mem.Allocator,
) -> (alicorn.Image_Handle, bool) {
	if rt == nil || width <= 0 || height <= 0 { return {}, false }
	pixels := make([]u8, width*height*4, allocator)
	if pixels == nil { return {}, false }
	for index in 0..<width*height {
		value := seed*37 + u32(index)*13
		pixels[index*4+0] = u8(value & 0xff)
		pixels[index*4+1] = u8((value >> 8) + 64)
		pixels[index*4+2] = u8((value >> 4) + 128)
		pixels[index*4+3] = 255
	}
	decoded := alicorn.Image_Decoded{width=width, height=height, rgba8=pixels, allocator=allocator}
	handle, err := alicorn.image_adopt_decoded(rt, &decoded)
	if err != .None {
		alicorn.image_decoded_destroy(&decoded)
		return {}, false
	}
	return handle, true
}

stress_atlas_page_count :: proc(rt: ^alicorn.Runtime) -> int {
	if rt == nil { return 0 }
	return len(rt.text_engine.atlas.pages_alpha) + len(rt.text_engine.atlas.pages_color)
}

stress_build_font_text :: proc(allocator: mem.Allocator) -> (string, bool) {
	builder: strings.Builder
	strings.builder_init(&builder, allocator=allocator)
	defer strings.builder_destroy(&builder)
	write_codepoints := proc(builder: ^strings.Builder, first, last: int) {
		for codepoint in first..=last {
			strings.write_rune(builder, rune(codepoint))
		}
	}
	write_codepoints(&builder, 33, 126)
	write_codepoints(&builder, 161, 255)
	write_codepoints(&builder, 0x391, 0x3c9)
	text, err := strings.clone(strings.to_string(builder), allocator)
	if err != nil { return "", false }
	return text, true
}

stress_image_rows_render :: proc(
	app: ^Stress_App,
	ctx: ^ui.UI,
	handles: []alicorn.Image_Handle,
	key_base: u64,
) {
	images_per_row := STRESS_IMAGE_COLUMNS
	rows := (len(handles)+images_per_row-1)/images_per_row
	for row in 0..<rows {
		if alicorn.container_begin(
			ctx, .Container,
			label="stress-image-row",
			key=ui.key_u64(key_base+u64(row)),
			style=ui.layout_style(.Row, width=-1, height=8, gap=0),
		) == 0 { return }
		row_start := row*images_per_row
		row_end := min(row_start+images_per_row, len(handles))
		for index in row_start..<row_end {
			ui.image(
				ctx,
				handles[index],
				key=ui.key_u64(key_base+10_000+u64(index)),
				style=ui.layout_style(width=8, height=8),
			)
		}
		alicorn.container_end(ctx)
	}
}

stress_images_scene_render :: proc(app: ^Stress_App, ctx: ^ui.UI) {
	if app.rt == nil { app.rt = ctx.runtime }
	if alicorn.container_begin(
		ctx, .Root,
		label="stress-images-root",
		key="stress-images-root",
		style=ui.layout_style(.Column, grow=1, gap=0, clip=true),
		color=alicorn.Color{0.02, 0.03, 0.05, 1},
	) == 0 { return }
	stress_image_rows_render(app, ctx, app.base_images[:], 0)
	if len(app.churn_images) > 0 {
		stress_image_rows_render(app, ctx, app.churn_images[:], 20_000)
	}
	alicorn.container_end(ctx)
}

stress_churn_scene_render :: proc(app: ^Stress_App, ctx: ^ui.UI) {
	stress_images_scene_render(app, ctx)
}

stress_fonts_scene_render :: proc(app: ^Stress_App, ctx: ^ui.UI) {
	if app.rt == nil { app.rt = ctx.runtime }
	if alicorn.container_begin(
		ctx, .Root,
		label="stress-fonts-root",
		key="stress-fonts-root",
		style=ui.layout_style(.Column, grow=1, gap=0),
		color=alicorn.Color{0.02, 0.03, 0.05, 1},
	) == 0 { return }
	if len(app.font_chunks) > 0 {
		chunk_index := min(app.font_phase, len(app.font_chunks)-1)
		ui.text(
			ctx,
			app.font_chunks[chunk_index],
			key="stress-font-chunk",
			size=240,
			style=ui.layout_style(width=1000, height=400),
			decorative=true,
			color=alicorn.Color{0.9, 0.92, 0.96, 1},
		)
	}
	alicorn.container_end(ctx)
}

stress_primary_render :: proc(app: ^Stress_App, ctx: ^ui.UI) {
	switch app.mode {
	case .Images: stress_images_scene_render(app, ctx)
	case .Churn: stress_churn_scene_render(app, ctx)
	case .Fonts: stress_fonts_scene_render(app, ctx)
	case .Windows: stress_windows_scene_render(app, ctx)
	case .Capacity:
	}
}

stress_windows_scene_render :: proc(app: ^Stress_App, ctx: ^ui.UI) {
	if app.rt == nil { app.rt = ctx.runtime }
	if alicorn.container_begin(
		ctx, .Root,
		label="stress-windows-root",
		key="stress-windows-root",
		style=ui.layout_style(.Column, grow=1, padding=16),
		color=alicorn.Color{0.02, 0.03, 0.05, 1},
	) == 0 { return }
	ui.text(
		ctx,
		fmt.tprintf("Secondary window stress cycles: %d / %d", app.cycles_started, app.cycle_target),
		key=ui.key_u64(40_000),
		size=18,
		decorative=true,
	)
	alicorn.container_end(ctx)
}

stress_child_render :: proc(child: ^Stress_Child, ctx: ^ui.UI) {
	if child.rt == nil { child.rt = ctx.runtime }
	child.frames += 1
	if alicorn.container_begin(
		ctx, .Root,
		label="stress-child-root",
		key="stress-child-root",
		style=ui.layout_style(.Column, grow=1, gap=0, clip=true),
		color=alicorn.Color{0.03, 0.04, 0.06, 1},
	) == 0 { return }
	for row in 0..<STRESS_CHILD_IMAGES/STRESS_IMAGE_COLUMNS {
		if alicorn.container_begin(
			ctx, .Container,
			label="stress-child-image-row",
			key=ui.key_u64(50_000+u64(row)),
			style=ui.layout_style(.Row, width=-1, height=8, gap=0),
		) == 0 { return }
		for column in 0..<STRESS_IMAGE_COLUMNS {
			index := row*STRESS_IMAGE_COLUMNS+column
			if index >= child.image_count { break }
			ui.image(
				ctx,
				child.images[index],
				key=ui.key_u64(60_000+u64(index)),
				style=ui.layout_style(width=8, height=8),
			)
		}
		alicorn.container_end(ctx)
	}
	alicorn.container_end(ctx)
}

stress_child_initialize :: proc(child: ^Stress_Child, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	if child == nil || rt == nil { return }
	child.rt = rt
	for index in 0..<STRESS_CHILD_IMAGES {
		handle, ok := stress_make_image(rt, 16, 16, u32(1000+index), child.allocator)
		if !ok { child.failed = true; return }
		child.images[index] = handle
		child.image_count += 1
	}
}

stress_child_services :: proc(child: ^Stress_Child, services: ui.UI_Host_Services) {
	if child == nil { return }
	child.quit = services.quit
	child.windows = services.windows
}

stress_child_after_frame :: proc(child: ^Stress_Child, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	if child == nil || child.failed { return }
	if child.frames >= STRESS_CHILD_FRAMES {
		ui.ui_quit_request(child.quit)
		return
	}
	alicorn.invalidate_root(rt, "descriptor stress child frame")
}

stress_child_stop :: proc(child: ^Stress_Child) {
	if child == nil { return }
	child.stopped = true
	child.active = false
}

stress_child_open_failed :: proc(child: ^Stress_Child) {
	if child == nil { return }
	child.failed = true
	child.stopped = true
	child.active = false
}

stress_services :: proc(app: ^Stress_App, services: ui.UI_Host_Services) {
	if app == nil { return }
	app.quit = services.quit
	app.windows = services.windows
}

stress_initialize :: proc(app: ^Stress_App, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	if app == nil || rt == nil { return }
	app.rt = rt
	app.atlas_pages_start = stress_atlas_page_count(rt)
	switch app.mode {
	case .Images:
		for index in 0..<STRESS_IMAGE_COUNT {
			handle, ok := stress_make_image(rt, 16, 16, u32(index), app.allocator)
			if !ok { app.failed = true; return }
			append(&app.base_images, handle)
		}
	case .Churn:
		for index in 0..<STRESS_CHURN_BASE {
			handle, ok := stress_make_image(rt, 16, 16, u32(index), app.allocator)
			if !ok { app.failed = true; return }
			append(&app.base_images, handle)
		}
		stress_churn_next_batch(app, rt)
	case .Fonts:
	case .Windows:
	case .Capacity:
	}
}

stress_churn_next_batch :: proc(app: ^Stress_App, rt: ^alicorn.Runtime) {
	for handle in app.churn_images {
		if !alicorn.image_release(rt, handle) { app.failed = true }
	}
	clear(&app.churn_images)
	for index in 0..<app.churn_per_batch {
		seed := u32(10_000+app.churn_created+index)
		handle, ok := stress_make_image(rt, 16, 16, seed, app.allocator)
		if !ok { app.failed = true; return }
		append(&app.churn_images, handle)
	}
	app.churn_created += app.churn_per_batch
	app.churn_batches += 1
}

stress_after_frame :: proc(app: ^Stress_App, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	if app == nil || rt == nil || app.finished { return }
	app.rendered_frames += 1
	switch app.mode {
	case .Images:
		if app.rendered_frames >= 3 {
			app.finished = true
			ok := !app.failed && len(app.base_images) == STRESS_IMAGE_COUNT
			fmt.printf(
				"[webgpu-descriptor-stress] images %s retained_images=%d frames=%d\n",
				"PASS" if ok else "FAIL",
				len(app.base_images),
				app.rendered_frames,
			)
			ui.ui_quit_request(app.quit)
		} else {
			alicorn.invalidate_root(rt, "descriptor stress images frame")
		}
	case .Churn:
		if app.churn_step >= app.rendered_frames { return }
		app.churn_step = app.rendered_frames
		if app.churn_batches >= STRESS_CHURN_BATCHES || app.failed {
			app.finished = true
			ok := !app.failed && app.churn_created >= STRESS_CHURN_BATCHES*STRESS_CHURN_BATCH
			fmt.printf(
				"[webgpu-descriptor-stress] churn %s batches=%d created=%d live=%d frames=%d\n",
				"PASS" if ok else "FAIL",
				app.churn_batches,
				app.churn_created,
				len(app.churn_images),
				app.rendered_frames,
			)
			ui.ui_quit_request(app.quit)
			return
		}
		stress_churn_next_batch(app, rt)
		if app.failed {
			app.finished = true
			ui.ui_quit_request(app.quit)
			return
		}
		alicorn.invalidate_root(rt, "descriptor stress churn batch")
	case .Fonts:
		if app.font_phase >= len(app.font_chunks)-1 {
			app.finished = true
			pages := stress_atlas_page_count(rt)
			ok := !app.failed && pages > app.atlas_pages_start
			fmt.printf(
				"[webgpu-descriptor-stress] fonts %s atlas_pages_start=%d atlas_pages_end=%d chunks=%d glyphs=%d\n",
				"PASS" if ok else "FAIL",
				app.atlas_pages_start,
				pages,
				len(app.font_chunks),
				app.font_rune_count,
			)
			ui.ui_quit_request(app.quit)
		} else {
			app.font_phase += 1
			alicorn.invalidate_root(rt, "descriptor stress font phase")
		}
	case .Windows:
		if app.windows_reported { return }
		if app.child.active {
			alicorn.invalidate_root(rt, "descriptor stress child window poll")
			return
		}
		if app.child.failed || app.failed {
			app.finished = true
			app.windows_reported = true
			fmt.printf("[webgpu-descriptor-stress] windows FAIL child_failure=true cycles=%d\n", app.cycles_started)
			ui.ui_quit_request(app.quit)
			return
		}
		if app.cycles_started >= app.cycle_target {
			app.finished = true
			app.windows_reported = true
			ok := app.cycles_started == app.cycle_target && !app.failed
			fmt.printf(
				"[webgpu-descriptor-stress] windows %s cycles=%d child_images=%d child_frames=%d\n",
				"PASS" if ok else "FAIL",
				app.cycles_started,
				STRESS_CHILD_IMAGES,
				STRESS_CHILD_FRAMES,
			)
			ui.ui_quit_request(app.quit)
			return
		}
		stress_open_child(app)
		alicorn.invalidate_root(rt, "descriptor stress next child window")
	case .Capacity:
	}
}

stress_open_child :: proc(app: ^Stress_App) -> bool {
	if app == nil || app.windows.open == nil { app.failed = true; return false }
	app.child = Stress_Child{
		primary=app,
		active=true,
		allocator=app.allocator,
	}
	app.cycles_started += 1
	ok := ui.open_window(
		TODO_OWNER,
		&app.child,
		ui.Program(Stress_Child){
			render=stress_child_render, on_initialize=stress_child_initialize, on_services=stress_child_services, on_stop=stress_child_stop, on_open_failed=stress_child_open_failed, on_after_frame=stress_child_after_frame,
		},
		title="Alicorn descriptor stress child",
		width=640,
		height=360,
		allocator=app.allocator,
	)
	if !ok {
		app.child.active = false
		app.failed = true
	}
	return ok
}

stress_stop :: proc(app: ^Stress_App) {
	if app == nil { return }
	if app.rt != nil {
		for handle in app.churn_images {
			_ = alicorn.image_release(app.rt, handle)
		}
		for handle in app.base_images {
			_ = alicorn.image_release(app.rt, handle)
		}
	}
	delete(app.churn_images)
	delete(app.base_images)
	delete(app.font_chunks)
	if len(app.font_text) > 0 { delete(app.font_text, app.allocator) }
}

stress_run_app :: proc(mode: Stress_Mode, cycles: int) -> int {
	allocator := context.allocator
	app := new(Stress_App, allocator)
	if app == nil { return 1 }
	defer free(app, allocator)
	app.mode = mode
	app.allocator = allocator
	app.churn_per_batch = STRESS_CHURN_BATCH
	app.cycle_target = cycles if cycles > 0 else STRESS_WINDOW_CYCLES
	if mode == .Fonts {
		text, ok := stress_build_font_text(allocator)
		if !ok {
			fmt.eprintln("[webgpu-descriptor-stress] could not build font stress string")
			return 1
		}
		app.font_text = text
		app.font_rune_count = utf8.rune_count_in_string(text)
		starts := make([dynamic]int, 0, app.font_rune_count+1, allocator)
		defer delete(starts)
		for _, byte_index in text { append(&starts, byte_index) }
		append(&starts, len(text))
		for index := 0; index < app.font_rune_count; index += 5 {
			end := min(index+5, app.font_rune_count)
			append(&app.font_chunks, text[starts[index]:starts[end]])
		}
	}
	webgpu.run(
		app,
		ui.Program(Stress_App){
			render=stress_primary_render, on_initialize=stress_initialize, on_services=stress_services, on_after_frame=stress_after_frame, on_stop=stress_stop,
		},
		title="Alicorn WebGPU descriptor stress",
		width=960,
		height=640,
	)
	return 0 if !app.failed else 1
}

Capacity_Status :: struct {
	adapter_done, device_done, failed: bool,
	adapter: wgpu.Adapter,
	device: wgpu.Device,
	queue: wgpu.Queue,
	errors: int,
	error_type: wgpu.ErrorType,
	error_message: string,
}

capacity_state: Capacity_Status

capacity_on_adapter :: proc "c" (
	status: wgpu.RequestAdapterStatus,
	adapter: wgpu.Adapter,
	message: wgpu.StringView,
	_userdata1, _userdata2: rawptr,
) {
	context = runtime.default_context()
	capacity_state.adapter_done = true
	capacity_state.adapter = adapter
	if status != .Success || adapter == nil {
		fmt.eprintln("[webgpu-descriptor-stress] capacity adapter failed", status, message)
		capacity_state.failed = true
	}
}

capacity_on_device :: proc "c" (
	status: wgpu.RequestDeviceStatus,
	device: wgpu.Device,
	message: wgpu.StringView,
	_userdata1, _userdata2: rawptr,
) {
	context = runtime.default_context()
	capacity_state.device_done = true
	capacity_state.device = device
	if status != .Success || device == nil {
		fmt.eprintln("[webgpu-descriptor-stress] capacity device failed", status, message)
		capacity_state.failed = true
	}
}

capacity_on_uncaptured_error :: proc "c" (
	_device: ^wgpu.Device,
	error_type: wgpu.ErrorType,
	message: wgpu.StringView,
	_userdata1, _userdata2: rawptr,
) {
	context = runtime.default_context()
	capacity_state.errors += 1
	capacity_state.error_type = error_type
	fmt.printf("[webgpu-descriptor-stress] capacity uncaptured error type=%v message=%s\n", error_type, message)
}

capacity_on_device_lost :: proc "c" (
	_device: ^wgpu.Device,
	reason: wgpu.DeviceLostReason,
	message: wgpu.StringView,
	_userdata1, _userdata2: rawptr,
) {
	context = runtime.default_context()
	fmt.printf("[webgpu-descriptor-stress] capacity device lost reason=%v message=%s\n", reason, message)
}

stress_run_capacity :: proc(max_bindings_override: u32, requested_per_instance: u32, requested_instances: int) -> int {
	instances := requested_instances
	if instances < 1 { instances = 1 }
	per_instance := requested_per_instance
	if per_instance == 0 { per_instance = 1024 }
	config := alicorn.WebGPU_Memory_Config{max_bindings=max_bindings_override}
	limit := alicorn.webgpu_memory_config_max_bindings(config)
	created_total := 0
	for instance_index in 0..<instances {
		capacity_state = {}
		plan, plan_ok := host.sdl3_webgpu_run_backend_plan(.Default, .D3D12) // instance restricted to DX12
		if !plan_ok || plan.candidate_count == 0 { return 1 }
		extras := host.sdl3_webgpu_run_instance_extras(plan.instance_backends)
		instance_descriptor := wgpu.InstanceDescriptor{nextInChain=&extras.chain}
		instance := wgpu.CreateInstance(&instance_descriptor)
		if instance == nil { fmt.eprintln("capacity: instance failed"); return 1 }
		defer wgpu.InstanceRelease(instance)
		enumerated := wgpu.InstanceEnumerateAdapters(instance)
		for adapter, adapter_index in enumerated {
			if info, info_status := wgpu.AdapterGetInfo(adapter); info_status == .Success {
				fmt.printf(
					"[webgpu-descriptor-stress] capacity enumerated=%d backend=%v type=%v device=%s\n",
					adapter_index,
					info.backendType,
					info.adapterType,
					info.device,
				)
				wgpu.AdapterInfoFreeMembers(info)
			}
			wgpu.AdapterRelease(adapter)
		}
		delete(enumerated)
		_ = wgpu.InstanceRequestAdapter(
			instance,
			&wgpu.RequestAdapterOptions{
				powerPreference=.HighPerformance,
				backendType=plan.candidates[0],
			},
			{callback=capacity_on_adapter},
		)
		for !capacity_state.adapter_done && !capacity_state.failed {
			wgpu.InstanceProcessEvents(instance)
		}
		if capacity_state.failed || capacity_state.adapter == nil { return 1 }
		device_limits := host.sdl3_webgpu_run_device_limits(config)
		host.sdl3_webgpu_run_link_device_limits(&device_limits)
		_ = wgpu.AdapterRequestDevice(
			capacity_state.adapter,
			&wgpu.DeviceDescriptor{
				label="Alicorn descriptor capacity stress device",
				requiredLimits=&device_limits.limits,
				uncapturedErrorCallbackInfo={
					callback=capacity_on_uncaptured_error,
				},
				deviceLostCallbackInfo={
					mode=.AllowProcessEvents,
					callback=capacity_on_device_lost,
				},
			},
			{callback=capacity_on_device},
		)
		for !capacity_state.device_done && !capacity_state.failed {
			wgpu.InstanceProcessEvents(instance)
		}
		if capacity_state.failed || capacity_state.device == nil { return 1 }
		queue := wgpu.DeviceGetQueue(capacity_state.device)
		if queue == nil { fmt.eprintln("capacity: queue failed"); return 1 }
		buffer := wgpu.DeviceCreateBuffer(
			capacity_state.device,
			&wgpu.BufferDescriptor{
				label="Alicorn descriptor capacity stress buffer",
				usage={.Uniform},
				size=256,
			},
		)
		if buffer == nil { fmt.eprintln("capacity: buffer failed"); return 1 }
		entry := wgpu.BindGroupLayoutEntry{
			binding=0,
			visibility={.Fragment},
			buffer={type=.Uniform, minBindingSize=16},
		}
		layout := wgpu.DeviceCreateBindGroupLayout(
			capacity_state.device,
			&wgpu.BindGroupLayoutDescriptor{
				label="Alicorn descriptor capacity stress layout",
				entryCount=1,
				entries=&entry,
			},
		)
		if layout == nil { fmt.eprintln("capacity: layout failed"); return 1 }
		bind_entries := [1]wgpu.BindGroupEntry{{binding=0, buffer=buffer, offset=0, size=16}}
		handles := make([dynamic]wgpu.BindGroup, 0, int(per_instance), context.allocator)
		defer delete(handles)
		failed_at := u32(0)
		for index in u32(0)..<per_instance {
			bind_group := wgpu.DeviceCreateBindGroup(
				capacity_state.device,
				&wgpu.BindGroupDescriptor{
					label="Alicorn descriptor capacity stress bind group",
					layout=layout,
					entryCount=1,
					entries=&bind_entries[0],
				},
			)
			if bind_group == nil || capacity_state.errors > 0 {
				failed_at = index
				break
			}
			append(&handles, bind_group)
		}
		fmt.printf(
			"[webgpu-descriptor-stress] capacity instance=%d configured=%d requested=%d created=%d errors=%d\n",
			instance_index,
			limit,
			per_instance,
			len(handles),
			capacity_state.errors,
		)
		if failed_at != 0 || len(handles) != int(per_instance) || capacity_state.errors > 0 {
			capacity_state.failed = true
		}
		for handle in handles { wgpu.BindGroupRelease(handle) }
		wgpu.BindGroupLayoutRelease(layout)
		wgpu.BufferRelease(buffer)
		wgpu.QueueRelease(queue)
		wgpu.DeviceRelease(capacity_state.device)
		wgpu.AdapterRelease(capacity_state.adapter)
		if capacity_state.failed { return 1 }
		created_total += len(handles)
	}
	ok := created_total == int(per_instance)*instances
	fmt.printf(
		"[webgpu-descriptor-stress] capacity %s configured=%d per_instance=%d instances=%d created_total=%d\n",
		"PASS" if ok else "FAIL",
		limit,
		per_instance,
		instances,
		created_total,
	)
	return 0 if ok else 1
}

parse_u32_arg :: proc(prefix: string, default: u32) -> u32 {
	for argument in os.args {
		if !strings.has_prefix(argument, prefix) { continue }
		if value, ok := strconv.parse_u64(strings.trim_prefix(argument, prefix)); ok && value <= u64(max(u32)) {
			return u32(value)
		}
	}
	return default
}

parse_mode :: proc() -> (mode: Stress_Mode, ok: bool) {
	for argument in os.args {
		if !strings.has_prefix(argument, "--mode=") { continue }
		switch strings.trim_prefix(argument, "--mode=") {
		case "images": return .Images, true
		case "churn": return .Churn, true
		case "fonts": return .Fonts, true
		case "windows": return .Windows, true
		case "capacity": return .Capacity, true
		case: return .Images, false
		}
	}
	return .Images, true
}

main :: proc() {
	mode, mode_ok := parse_mode()
	if !mode_ok {
		fmt.eprintln("[webgpu-descriptor-stress] unknown --mode (images|churn|fonts|windows|capacity)")
		os.exit(2)
	}
	cycles := int(parse_u32_arg("--cycles=", 0))
	if mode == .Capacity {
		override := parse_u32_arg("--wgpu-max-bindings=", 0)
		limit := alicorn.webgpu_memory_config_max_bindings(alicorn.WebGPU_Memory_Config{max_bindings=override})
		per_instance := parse_u32_arg("--per-instance=", 0)
		if per_instance == 0 {
			margin := u32(64)
			per_instance = limit if limit > margin else 1
			if limit > margin { per_instance = limit-margin }
		}
		instances := int(parse_u32_arg("--instances=", 1))
		os.exit(stress_run_capacity(override, per_instance, instances))
	}
	os.exit(stress_run_app(mode, cycles))
}
