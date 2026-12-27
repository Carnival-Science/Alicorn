package alicorn_sdl_gpu

import "core:fmt"
import "base:runtime"
import "core:c"
import "core:time"
import alicorn "../../runtime"
import live_resize "alicorn:host/sdl3/live_resize"
import "vendor:sdl3"

Window_Metrics :: struct {
	logical_width:  int,
	logical_height: int,
	// window_logical_height is the full SDL client area. logical_height is the
	// application viewport after host-owned chrome has been reserved.
	window_logical_height: int,
	pixel_width:    int,
	pixel_height:   int,
	pixel_density:  f32,
	display_scale:  f32,
}

Native_Content_Transform :: struct {
	window_height: f32,
	app_height:    f32,
	inset_top:     f32,
}

native_content_transform_make :: proc(window_height, inset_top: f32) -> Native_Content_Transform {
	clamped_height := max(window_height, 0)
	clamped_inset := clamp(inset_top, 0, clamped_height)
	app_height := max(clamped_height-clamped_inset, min(clamped_height, 1))
	return Native_Content_Transform{
		window_height=clamped_height,
		app_height=app_height,
		inset_top=clamped_inset,
	}
}

native_application_point_from_window :: proc(transform: Native_Content_Transform, x, y: f32) -> (f32, f32, bool) {
	if y < transform.inset_top || y >= transform.window_height { return x, 0, false }
	return x, y-transform.inset_top, true
}

native_application_rect_to_window :: proc(transform: Native_Content_Transform, rect: alicorn.Rect) -> alicorn.Rect {
	result := rect
	result.y += transform.inset_top
	return result
}

read_window_metrics :: proc(window: ^sdl3.Window, metrics: ^Window_Metrics, content_inset_top: f32 = 0) -> bool {
	logical_width, logical_height: c.int
	pixel_width, pixel_height: c.int
	if !sdl3.GetWindowSize(window, &logical_width, &logical_height) {
		return false
	}
	if !sdl3.GetWindowSizeInPixels(window, &pixel_width, &pixel_height) {
		return false
	}
	transform := native_content_transform_make(f32(logical_height), content_inset_top)
	metrics^ = Window_Metrics{
		logical_width = int(logical_width),
		logical_height = int(transform.app_height),
		window_logical_height = int(logical_height),
		pixel_width = int(pixel_width),
		pixel_height = int(pixel_height),
		pixel_density = sdl3.GetWindowPixelDensity(window),
		display_scale = sdl3.GetWindowDisplayScale(window),
	}
	return metrics.logical_width > 0 && metrics.logical_height > 0 &&
		metrics.pixel_width > 0 && metrics.pixel_height > 0 &&
		metrics.pixel_density > 0 && metrics.display_scale > 0
}

// native_window_metrics_apply publishes one coherent SDL measurement to the
// retained viewport and device-grid presentation. Keeping the logical and
// drawable dimensions from the same read avoids stretching a resized window
// with a new swapchain size and an old layout viewport.
native_window_metrics_apply :: proc(
	rt: ^alicorn.Runtime,
	metrics: ^Window_Metrics,
	current: Window_Metrics,
	reason := "SDL host window metrics changed",
) -> bool {
	if metrics == nil { return false }
	previous := metrics^
	logical_changed := previous.logical_width != current.logical_width ||
		previous.logical_height != current.logical_height
	window_height_changed := previous.window_logical_height != current.window_logical_height
	metadata_scale_changed := previous.pixel_density != current.pixel_density ||
		previous.display_scale != current.display_scale
	old_scale_x := f32(previous.pixel_width)/f32(max(previous.logical_width, 1))
	old_scale_y := f32(previous.pixel_height)/f32(max(previous.window_logical_height, 1))
	new_scale_x := f32(current.pixel_width)/f32(max(current.logical_width, 1))
	new_scale_y := f32(current.pixel_height)/f32(max(current.window_logical_height, 1))
	metrics^ = current
	if rt != nil {
		_ = alicorn.runtime_set_display_scale(rt, current.display_scale)
		if logical_changed {
			rt.viewport.w = f32(current.logical_width)
			rt.viewport.h = f32(current.logical_height)
			alicorn.invalidate_window(rt, reason)
		} else if metadata_scale_changed {
			// Application descriptions receive display_scale and may size GPU
			// surfaces from it, so a monitor/DPI transition needs a fresh build.
			alicorn.invalidate_window(rt, "SDL display scale changed")
		}
		if new_scale_x > 0 && new_scale_y > 0 {
			_ = alicorn.set_presentation_scale(rt, new_scale_x, new_scale_y)
		}
	}
	return logical_changed || window_height_changed || metadata_scale_changed ||
		old_scale_x != new_scale_x || old_scale_y != new_scale_y
}

// native_live_resize_redraw runs one bounded live frame. Dispatch ordering and
// re-entrancy are owned by the shared live-resize core; this host only supplies
// the frame. The core may invoke it twice when an exposure arrives during a
// present, matching the reference host's bounded two-pass cleanup.
native_live_resize_redraw :: proc(state: ^Native_Live_Resize_State) {
	if state == nil || !state.active { return }
	native_live_resize_redraw_once(state)
}

native_live_resize_redraw_once :: proc(state: ^Native_Live_Resize_State) {
	if state == nil || !state.active { return }
	frame_start := time.now()
	state.last_frame = {}
	build_before := state.timing.application_build_ns
	native_host_scratch_reset(state.host_scratch)

	current_metrics: Window_Metrics
	inset_top := f32(0)
	if state.native_menu != nil { inset_top = state.native_menu.content_inset_top }
	when ODIN_OS == .Darwin {
		if state.native_menu != nil { _ = native_darwin_titlebar_refresh(state.native_menu) }
	}
	if !read_window_metrics(state.window, &current_metrics, inset_top) { return }
	cause_scope := alicorn.cause_begin(state.rt, .Host_Event, "SDL live resize expose")
	defer alicorn.cause_end(state.rt, cause_scope)
	cause := cause_scope.cause
	old_metrics := state.metrics^
	logical_changed := current_metrics.logical_width != old_metrics.logical_width ||
	                   current_metrics.logical_height != old_metrics.logical_height
	old_scale_x := f32(old_metrics.pixel_width)/f32(max(old_metrics.logical_width, 1))
	old_scale_y := f32(old_metrics.pixel_height)/f32(max(old_metrics.window_logical_height, 1))
	new_scale_x := f32(current_metrics.pixel_width)/f32(max(current_metrics.logical_width, 1))
	new_scale_y := f32(current_metrics.pixel_height)/f32(max(current_metrics.window_logical_height, 1))
	scale_changed := current_metrics.pixel_density != old_metrics.pixel_density ||
	                 current_metrics.display_scale != old_metrics.display_scale ||
	                 new_scale_x != old_scale_x || new_scale_y != old_scale_y
	metadata_scale_changed := current_metrics.pixel_density != old_metrics.pixel_density ||
	                          current_metrics.display_scale != old_metrics.display_scale
	state.metrics^ = current_metrics
	if scale_changed { _ = alicorn.set_presentation_scale(state.rt, new_scale_x, new_scale_y) }
	if logical_changed {
		state.rt.viewport.w = f32(current_metrics.logical_width)
		state.rt.viewport.h = f32(current_metrics.logical_height)
		alicorn.invalidate_window(state.rt, "SDL live-resize logical size changed")
	} else if metadata_scale_changed {
		// A window can cross a monitor boundary mid-drag without changing its
		// logical size. Application descriptions receive display_scale and may
		// size GPU surfaces from it, so they need the same rebuild that the
		// ordinary event path performs.
		alicorn.invalidate_window(state.rt, "SDL display scale changed")
	}
	inspector_enabled := state.inspector != nil && state.inspector.enabled
	if state.rt.invalidated && (!inspector_enabled || !state.rt.hard_error) {
		stabilization := native_application_build_until_stable(state.application, state.rt, state.metrics, state.timing, stop_on_hard_error=inspector_enabled)
		if !stabilization.stable { return }
	}
	if state.motion_scheduler_state != nil {
		window_flags := sdl3.GetWindowFlags(state.window)
		motion_update := native_live_resize_motion_advance(
			state.motion_scheduler_state,
			state.rt,
			state.timing,
			native_motion_window_renderable_for_window(state.window, window_flags),
			u64(sdl3.GetTicksNS()),
			window_flags,
			state.window_id,
			native_motion_window_native_minimized(state.window),
			state.motion_breadcrumbs,
		)
		if motion_update.status != .Ok { fail("retained motion sampling during live resize failed") }
	}
	inspector_summary := native_inspector_host_summary(
		state.timing, state.rt, state.timing.frames, state.motion_scheduler_state,
	)
	native_inspector_update(state.inspector, state.rt,
		alicorn.Rect{0, 0, f32(current_metrics.logical_width), f32(current_metrics.logical_height)}, &inspector_summary)
	if state.text_input_state != nil {
		state.text_input_state.content_inset_top = inset_top
		state.text_input_state.suspended = native_inspector_keyboard_owns_input(state.inspector) ||
			(state.inspector != nil && state.inspector.suppress_text_until_drain)
	sync_text_input_focus(
		state.window, state.rt, state.text_input_state, state.application,
		state.text_input_coordinator, allow_native_transition=false,
	)
	}
	if (!inspector_enabled || !state.rt.hard_error) && alicorn.presentation_needs_frame(state.rt) {
		if native_motion_clock_set_current_time(state.rt) != .Ok {
			fail("primary live-resize retained-paint motion clock update failed")
		}
		presentation_ui, ready := alicorn.begin_presentation_frame(state.rt)
		if ready { alicorn.end_presentation_frame(&presentation_ui) }
	}
	when ODIN_OS == .Darwin { native_darwin_titlebar_sync_layout(state.native_menu) }

	application_submission_pending := alicorn.frame_needs_submission(state.rt)
	inspector_submission_pending := native_inspector_submission_pending(state.inspector)
	if len(state.in_flight^) >= 2 {
		if !wait_and_retire_oldest(
			state.device, state.in_flight,
			state.query_before_wait_true, state.query_after_wait_true, state.wait_count,
			state.timing, state.completed_submission_serial,
		) {
			return
		}
		if state.retained_effects != nil && state.completed_submission_serial != nil {
			native_retained_effects_note_completed(state.retained_effects, state.completed_submission_serial^)
		}
		if state.retired != nil { state.retired^ += 1 }
	}
	command := sdl3.AcquireGPUCommandBuffer(state.device)
	if command == nil { return }
	swapchain: ^sdl3.GPUTexture
	swap_w, swap_h: sdl3.Uint32
	acquire_start := time.now()
	acquired := sdl3.AcquireGPUSwapchainTexture(command, state.window, &swapchain, &swap_w, &swap_h)
	acquire_ns := u64(time.duration_nanoseconds(time.since(acquire_start)))
	state.rt.stats.surface_acquire_wait_ns += acquire_ns
	if !acquired {
		_ = sdl3.CancelGPUCommandBuffer(command)
		return
	}
	if swapchain == nil || swap_w == 0 || swap_h == 0 {
		_ = sdl3.CancelGPUCommandBuffer(command)
		return
	}
	state.metrics.pixel_width = int(swap_w)
	state.metrics.pixel_height = int(swap_h)
	scale_x := f32(swap_w)/f32(state.metrics.logical_width)
	scale_y := f32(swap_h)/f32(state.metrics.window_logical_height)
	_ = alicorn.set_presentation_scale(state.rt, scale_x, scale_y)
	preview_time := u64(sdl3.GetTicksNS())
	preview := native_devtools_make_sample(
		state.devtools_cursor, state.rt, state.timing, state.text_events,
		cause, preview_time, host_wakes=1,
	)
	preview.gpu_submissions += 1
	renderer_metrics_before := native_devtools_renderer_metrics_capture(
		state.text_renderer, state.surface_renderer, state.solid_renderer,
	)
	encode_start := time.now()
	hud_vertex_reserve := 0
	if state.devtools_hud != nil && state.devtools_hud.visible {
		hud_vertex_reserve = NATIVE_DEVTOOLS_HUD_RESERVE_VERTICES
	}
	if !draw_display_list(
		command, swapchain, swap_w, swap_h,
		state.text_renderer, state.surface_renderer, state.solid_renderer, state.rt.display[:],
		scale_x, scale_y,
		debug_bounds=state.debug_bounds,
		content_inset_top=inset_top,
		native_menu=state.native_menu,
		reserve_solid_vertices=hud_vertex_reserve,
		scratch_allocator=state.host_scratch.allocator,
		retained_effects=state.retained_effects,
	) {
		_ = sdl3.CancelGPUCommandBuffer(command)
		if state.retained_effects != nil { native_retained_effects_abort(state.retained_effects) }
		fail("SDL live-resize display-list draw failed")
	}
	encode_elapsed := u64(time.duration_nanoseconds(time.since(encode_start)))
	if application_submission_pending { state.timing.application_gpu_encode_ns += encode_elapsed }
	else if inspector_submission_pending { state.timing.inspector_encode_ns += encode_elapsed }
	else if state.native_menu != nil && state.native_menu.chrome_redraw_pending {
		state.timing.native_chrome_encode_ns += encode_elapsed
	}
	else { state.timing.devtools_hud_encode_ns += encode_elapsed }
	hud_start := time.now()
	if !native_devtools_hud_render(
		state.devtools_hud, state.solid_renderer, command, swapchain, swap_w, swap_h,
		scale_x, scale_y,
		state.devtools_recorder, u64(sdl3.GetTicksNS()), preview,
		preview_valid=state.devtools_hud != nil && state.devtools_hud.visible,
		last_invalidation=state.rt.last_invalidation_reason,
	) {
		_ = sdl3.CancelGPUCommandBuffer(command)
		fail("Alicorn DevTools live-resize HUD draw failed")
	}
	if !application_submission_pending {
		native_devtools_renderer_metrics_restore(
			state.text_renderer, state.surface_renderer, state.solid_renderer,
			renderer_metrics_before,
		)
	}
	if state.devtools_hud != nil && state.devtools_hud.visible {
		state.timing.devtools_hud_encode_ns += u64(time.duration_nanoseconds(time.since(hud_start)))
	}
	inspector_start := time.now()
	if !native_inspector_render(state.inspector, state.surface_renderer, command, swapchain, swap_w, swap_h,
		scale_x, scale_y, content_inset_top=inset_top, scratch_allocator=state.host_scratch.allocator) {
		_ = sdl3.CancelGPUCommandBuffer(command)
		fail("Alicorn visual inspector live-resize draw failed")
	}
	if native_inspector_visible(state.inspector) {
		state.timing.inspector_encode_ns += u64(time.duration_nanoseconds(time.since(inspector_start)))
	}
	native_timing_accumulate(&state.timing.gpu_encode_ns, &state.timing.gpu_encode_max_ns,
		u64(time.duration_nanoseconds(time.since(encode_start))))
	submit_start := time.now()
	fence := sdl3.SubmitGPUCommandBufferAndAcquireFence(command)
	submit_ns := u64(time.duration_nanoseconds(time.since(submit_start)))
	native_timing_accumulate(&state.timing.gpu_submit_ns, &state.timing.gpu_submit_max_ns,
		submit_ns)
	if fence == nil { fail("SDL live-resize frame submission failed") }
	flight := Native_In_Flight{fence=fence}
	flight.serial = state.timing.gpu_submissions+1
	append(state.in_flight, flight)
	native_text_commit_submission(state.text_renderer)
	native_surface_commit_submission(state.surface_renderer)
	native_solid_commit_submission(state.solid_renderer)
	if state.retained_effects != nil {
		native_retained_effects_commit(state.retained_effects, flight.serial)
		if state.effect_retry_deadline_ns != nil {
			if state.retained_effects.retry_pending {
				state.effect_retry_deadline_ns^ = native_retained_effect_retry_deadline_after(u64(sdl3.GetTicksNS()))
			} else {
				state.effect_retry_deadline_ns^ = 0
			}
		}
	}
	native_inspector_submission_succeeded(state.inspector)
	if native_inspector_visible(state.inspector) { state.timing.inspector_submissions += 1 }
	if application_submission_pending {
		alicorn.gpu_surface_frame_consumed(state.rt)
		alicorn.frame_submission_succeeded(state.rt)
		state.rt.stats.gpu_submits += 1
	}
	if state.submitted != nil { state.submitted^ += 1 }
	state.timing.gpu_submissions += 1
	if application_submission_pending {
		post_submit_summary := native_inspector_host_summary(
			state.timing, state.rt, state.timing.frames, state.motion_scheduler_state,
		)
		native_inspector_update(state.inspector, state.rt,
			alicorn.Rect{0, 0, f32(current_metrics.logical_width), f32(current_metrics.logical_height)}, &post_submit_summary)
	}
	if state.max_in_flight != nil && len(state.in_flight^) > state.max_in_flight^ {
		state.max_in_flight^ = len(state.in_flight^)
	}
	frame_ns := u64(time.duration_nanoseconds(time.since(frame_start)))
	native_timing_add_frame(state.timing, frame_ns)
	state.last_frame = Native_Live_Frame_Sample{
		valid=true,
		build_ns=state.timing.application_build_ns-build_before,
		acquire_ns=acquire_ns,
		encode_ns=encode_elapsed,
		submit_ns=submit_ns,
		frame_ns=frame_ns,
	}
	if state.devtools_recorder != nil && state.devtools_cursor != nil && state.text_events != nil {
		native_devtools_record_wake(
			state.devtools_recorder, state.devtools_cursor, state.rt, state.timing, state.text_events,
			cause, u64(sdl3.GetTicksNS()), 1,
		)
	}
}

// Exposure dispatch, slot identity, and re-entrancy are owned by the shared
// live-resize core (host/sdl3/live_resize). The reference host only supplies
// the frame through native_live_resize_slot_render.

print_window_metrics :: proc(label: string, metrics: Window_Metrics) {
	fmt.println(
		"window_metrics", label,
		"logical", metrics.logical_width, "x", metrics.logical_height,
		"pixels", metrics.pixel_width, "x", metrics.pixel_height,
		"pixel_density", metrics.pixel_density,
		"display_scale", metrics.display_scale,
	)
}

// SDL's live-resize dispatch runs while the platform's interactive sizing loop
// has control. The shared core owns when a frame runs; this state keeps the host
// references and the reference renderer's own live-resize telemetry.
// Native_Live_Frame_Sample is the reference-side counterpart of the hosted
// presenter's per-frame timing sample. build_ns is application description
// work, acquire_ns is SDL's swapchain acquire (including any internal swapchain
// resize), and encode/submit are the renderer's own command-buffer stages.
Native_Live_Frame_Sample :: struct {
	valid:      bool,
	build_ns:   u64,
	acquire_ns: u64,
	encode_ns:  u64,
	submit_ns:  u64,
	frame_ns:   u64,
}

Native_Live_Resize_State :: struct {
	active: bool,
	window: ^sdl3.Window,
	window_id: sdl3.WindowID,
	secondary_manager: ^Native_Secondary_Window_Manager,
	text_input_coordinator: ^Native_Text_Input_Coordinator,
	device: ^sdl3.GPUDevice,
	retained_effects: ^Native_Retained_Effects,
	completed_submission_serial: ^u64,
	effect_retry_deadline_ns: ^u64,
	rt: ^alicorn.Runtime,
	application: ^Application,
	metrics: ^Window_Metrics,
	text_renderer: ^Native_Text_Renderer,
	surface_renderer: ^Native_Surface_Renderer,
	solid_renderer: ^Native_Solid_Renderer,
	text_input_state: ^Native_Text_Input_State,
	timing: ^Native_Host_Timing,
	host_scratch: ^Native_Host_Scratch,
	in_flight: ^[dynamic; 3]Native_In_Flight,
	retired: ^int,
	max_in_flight: ^int,
	query_before_wait_true: ^int,
	query_after_wait_true: ^int,
	wait_count: ^int,
	submitted: ^int,
	motion_scheduler_state: ^Native_Motion_Scheduler_State,
	motion_breadcrumbs: ^Native_Breadcrumb_Recorder,
	// core owns the event watch, Windows modal-loop hook, per-window timer,
	// re-entrancy guards, and the shared live-resize counters.
	core: live_resize.Core,
	// Stage D slice 5 per-frame trace. The reference host has no explicit
	// swapchain reconfigure call: SDL performs any swapchain resize inside
	// SDL_AcquireGPUSwapchainTexture, so acquire_ns is the comparable
	// surface-reconfiguration cost on this path.
	trace: bool,
	last_frame: Native_Live_Frame_Sample,
	last_present_ns: u64,
	// Reference-renderer motion/submission accounting stays here.
	live_resize_motion_samples: u64,
	live_resize_gpu_submissions: u64,
	windows_move_motion_samples: u64,
	windows_move_gpu_submissions: u64,
	windows_move_primary_motion_samples: u64,
	windows_move_primary_gpu_submissions: u64,
	windows_move_secondary_motion_samples: u64,
	windows_move_secondary_gpu_submissions: u64,
	text_events: ^Native_Text_Event_Telemetry,
	devtools_recorder: ^Native_Flight_Recorder,
	devtools_cursor: ^Native_DevTools_Cursor,
	devtools_hud: ^Native_DevTools_HUD,
	inspector: ^Native_Inspector_Overlay,
	native_menu: ^Native_Menu_Runtime,
	debug_bounds: bool,
}

configure_platform_activation :: proc() {
	when ODIN_OS == .Darwin {
		// A bare executable launched from a terminal can create a visible SDL
		// window without becoming the active macOS application. That leaves the
		// retained UI looking healthy while keyboard and mouse events continue to
		// go to the launching application. Make the host's foreground policy
		// explicit before SDL initializes its Cocoa application object.
		if !sdl3.SetHint(sdl3.HINT_MAC_BACKGROUND_APP, "0") {
			fail("SDL_MAC_BACKGROUND_APP hint could not be set")
		}
		if !sdl3.SetHint(sdl3.HINT_WINDOW_ACTIVATE_WHEN_SHOWN, "1") {
			fail("SDL_WINDOW_ACTIVATE_WHEN_SHOWN hint could not be set")
		}
		if !sdl3.SetHint(sdl3.HINT_WINDOW_ACTIVATE_WHEN_RAISED, "1") {
			fail("SDL_WINDOW_ACTIVATE_WHEN_RAISED hint could not be set")
		}
	}
}
