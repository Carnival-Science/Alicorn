package alicorn_sdl_gpu

import sdl3_cursor "alicorn:host/sdl3/cursor"
import "core:fmt"
import "core:time"
import alicorn "../../runtime"
import "vendor:sdl3"
import host_bindings "alicorn:host/bindings"
import host_stale_check "alicorn:host/stale_check"
import diag "alicorn:host/diagnostics"

// run_application_loop is the reusable native shell. Application state is
// borrowed only through callbacks; retained runtime nodes do not store the
// pointer. SDL, render-pass scheduling, and GPU resource retirement remain
// host responsibilities.
run_application_loop :: proc(
	window: ^sdl3.Window,
	device: ^sdl3.GPUDevice,
	rt: ^alicorn.Runtime,
	text_renderer: ^Native_Text_Renderer,
	surface_renderer: ^Native_Surface_Renderer,
	solid_renderer: ^Native_Solid_Renderer,
	metrics: ^Window_Metrics,
	application: Application,
	smoke := false,
	manual_log := false,
	gpu_driver := "unknown",
	validation_timeout_seconds := 0,
	native_menu: ^Native_Menu_Runtime,
	startup: Native_Startup_Timing = {},
	startup_origin: time.Tick = {},
	fallback_probe := false,
	eager_system_fonts := false,
) {
	host_setup_start := time.tick_now()
	application_instance := application
	if native_menu == nil {
		fail("native menu bridge is required for application loop storage")
	}
	if rt != nil && metrics != nil && metrics.logical_width > 0 && metrics.window_logical_height > 0 {
		_ = alicorn.set_presentation_scale(
			rt,
			f32(metrics.pixel_width)/f32(metrics.logical_width),
			f32(metrics.pixel_height)/f32(metrics.window_logical_height),
		)
	}
	if native_menu != nil {
		native_menu.runtime = rt
	}
	when ODIN_OS == .Darwin { native_darwin_titlebar_deliver_metrics(native_menu) }
	quit_requested := false
	logical_resize_events := 0
	pixel_resize_events := 0
	scale_events := 0
	text_input_events := 0
	composition_events := 0
	text_events := Native_Text_Event_Telemetry{}
	devtools_recorder: Native_Flight_Recorder
	devtools_hud := Native_DevTools_HUD{}
	devtools_hud_redraw_pending := false
	devtools_hud_deadline_ns: u64 = 0
	in_flight: [dynamic; 3]Native_In_Flight
	completed_submission_serial: u64 = 0
	retained_effects := native_retained_effects_make(
		device,
		composite_format=sdl3.GetGPUSwapchainTextureFormat(device, window),
	)
	effect_retry_deadline_ns: u64 = 0
	retired := 0
	max_in_flight := 0
	query_before_wait_true := 0
	query_after_wait_true := 0
	wait_count := 0
	submitted := 0
	timing := Native_Host_Timing{}
	timing.startup = startup
	// Measurement-only first-fallback-frame probe. When enabled, the host
	// shapes one short run that requires platform fallback faces immediately
	// after the first application submission, so the deferred load's latency is
	// observed on the same path a first CJK/emoji text entry would take.
	fallback_probe_done := false
	fallback_probe_build_ns: u64 = 0
	fallback_probe_at_ns: u64 = 0
	fallback_probe_glyphs := 0
	fallback_probe_fallback_glyphs := 0
	fallback_probe_unresolved := false
	diagnostics := native_parse_diagnostics_options()
	slow_capture: Native_Slow_Capture
	defer native_slow_capture_stop(&slow_capture, &diagnostics, &devtools_recorder)
	breadcrumbs := native_breadcrumbs_start(diagnostics)
	defer native_breadcrumbs_release(breadcrumbs)
	inspector := &native_menu.inspector_storage
	if !native_inspector_init(inspector, device, sdl3.GetGPUSwapchainTextureFormat(device, window), rt.viewport) {
		fail("visual inspector initialization failed")
	}
	defer native_inspector_destroy(inspector)
	if native_menu != nil { native_menu.inspector = inspector }
	debug_bounds := diagnostics.debug_bounds
	host_scratch := native_host_scratch_make()
	defer native_host_scratch_destroy(&host_scratch)
	wake_event_id := sdl3.RegisterEvents(1)
	if wake_event_id == 0 { fail("SDL_RegisterEvents failed for application wakeups") }
	wake_state := Native_Application_Waker{event_type=sdl3.EventType(wake_event_id), active=true}
	application_waker := Application_Waker{data=rawptr(&wake_state), wake=native_application_wake}
	host_wake_event_id := sdl3.RegisterEvents(1)
	if host_wake_event_id == 0 { fail("SDL_RegisterEvents failed for host redraw wakeups") }
	host_wake_state := &native_menu.host_waker_storage
	host_wake_state^ = Native_Host_Event_Waker{event_type=sdl3.EventType(host_wake_event_id), active=true}
	appearance_monitor: Native_Appearance_Monitor
	when ODIN_OS == .Windows || ODIN_OS == .Darwin {
		if !native_appearance_monitor_init(&appearance_monitor, window, host_wake_state, rt) {
			fmt.println("appearance", "native preference notifications unavailable; using default appearance inputs")
		}
	}
	if native_menu != nil {
		native_menu_accessibility_appearance_changed(
			native_menu,
			appearance_monitor.snapshot.preferences.increased_contrast,
			request_redraw=false,
		)
	}
	accessibility_host: Native_Accessibility_Host
	accessibility_host_ready := false
	when ODIN_OS == .Windows || ODIN_OS == .Darwin || ODIN_OS == .Linux {
		accessibility_host_ready = native_accessibility_host_init(&accessibility_host, host_wake_state)
		if !accessibility_host_ready { fmt.println("accessibility", "host queue initialization failed; native accessibility is unavailable") }
	}
	defer native_accessibility_host_destroy(&accessibility_host)
	if native_menu != nil { native_menu.host_waker = host_wake_state }
	scheduler_state := Native_Scheduled_Wake_State{active=true}
	motion_scheduler := Native_Motion_Scheduler_State{}
	application_scheduler := Application_Scheduler{
		data=rawptr(&scheduler_state),
		schedule=native_application_schedule_after,
		cancel=native_application_cancel_scheduled,
		read_stats=native_application_scheduler_stats,
	}
	binding_service: host_bindings.Binding_Service
	host_bindings.binding_service_init(
		&binding_service,
		application_instance.bindings,
		rawptr(&application_instance),
		native_binding_dispatch,
	)
	rebind_state := Native_Rebind_State{
		bindings=&binding_service,
		application=&application_instance,
		menu=native_menu,
	}
	text_input_coordinator: Native_Text_Input_Coordinator
	secondary_windows := Native_Secondary_Window_Manager{
		device=device, primary_window=window, primary_runtime=rt,
		text_input_coordinator=&text_input_coordinator,
		diagnostics=breadcrumbs,
	}
	defer native_secondary_window_manager_destroy(&secondary_windows)
	dialog_bridge := native_dialog_bridge_make(window, application_waker, breadcrumbs)
	defer native_dialog_bridge_release(dialog_bridge)
	if application_instance.on_services != nil {
		application_instance.on_services(application_instance.state, Application_Services{
			dialogs=native_dialog_service(dialog_bridge),
			diagnostics=Application_Diagnostics{
				data=rawptr(breadcrumbs),
				record=native_breadcrumb_application_event,
			},
			clipboard=native_clipboard_service(),
			file_drag=native_file_drag_service(),
			scheduler=application_scheduler,
			motion_clock=native_motion_clock_service(),
			quit=Application_Quit_Request{data=rawptr(&quit_requested), request=native_application_request_quit},
			windows=Application_Window_Service{
				data=rawptr(&secondary_windows),
				open=native_secondary_window_open_request,
				close=native_secondary_window_close_request,
				set_always_on_top=native_secondary_window_set_always_on_top,
				set_title=native_secondary_window_set_title,
				set_primary_always_on_top=native_primary_window_set_always_on_top,
			},
			rebind=Application_Rebind_Request{data=rawptr(&rebind_state), request=native_application_request_rebind},
		})
	}
	if application_instance.on_start != nil {
		application_instance.on_start(application_instance.state, application_waker)
	}

	alicorn.text_field_clipboard_bind_native(rt, native_clipboard_service(), rawptr(&application_instance), native_text_clipboard_change)
	platform_text := ""
	start := time.now()
	window_flags := sdl3.GetWindowFlags(window)
	text_input_state := Native_Text_Input_State{window_focused=(window_flags & sdl3.WindowFlags{.INPUT_FOCUS}) != sdl3.WindowFlags{}}
	if native_menu != nil { text_input_state.content_inset_top = native_menu.content_inset_top }
	text_input_state.suspended = native_inspector_keyboard_owns_input(inspector)
	pointer_modifier_state := sdl3.GetModState()
	pointer_button_state := Native_Pointer_Button_State{}
	pointer_cursor_state: sdl3_cursor.State
	defer sdl3_cursor.destroy(&pointer_cursor_state)
	timing.startup.host_loop_setup_ns = u64(time.duration_nanoseconds(time.tick_since(host_setup_start)))
	alicorn.invalidate_window(rt, "SDL application initial frame")
	initial_build_start := time.tick_now()
	_ = native_application_build_until_stable(&application_instance, rt, metrics, &timing, stop_on_hard_error=inspector.enabled)
	timing.startup.build_initial_ns = u64(time.duration_nanoseconds(time.tick_since(initial_build_start)))
	when ODIN_OS == .Darwin { native_darwin_titlebar_sync_layout(native_menu) }
	when ODIN_OS == .Windows {
		if native_menu != nil {
			native_menu_sync_chrome_layout(native_menu)
			_ = native_menu_sync_chrome_appearance(native_menu, request_redraw=false)
		}
	}
	initial_summary := native_inspector_host_summary(&timing, rt, 0, &motion_scheduler)
	native_inspector_update(inspector, rt, rt.viewport, &initial_summary)
	devtools_cursor := native_devtools_cursor_init(rt, &timing, &text_events)
	sync_text_input_focus(window, rt, &text_input_state, &application_instance, &text_input_coordinator)
	when ODIN_OS == .Windows || ODIN_OS == .Darwin || ODIN_OS == .Linux {
		if accessibility_host_ready {
			if native_accessibility_adapter_init(&accessibility_host, window) {
				content_inset := f32(0)
				if native_menu != nil { content_inset = native_menu.content_inset_top }
				scale_x := f32(metrics.pixel_width)/f32(max(metrics.logical_width, 1))
				scale_y := f32(metrics.pixel_height)/f32(max(metrics.window_logical_height, 1))
				_ = native_accessibility_sync(&accessibility_host, rt, content_inset, scale_x, scale_y)
			} else {
				fmt.println("accessibility", "AccessKit native adapter initialization failed; continuing without platform semantics")
			}
		}
	}
	if !sdl3.ShowWindow(window) || !sdl3.RaiseWindow(window) { fail("SDL application window could not be shown after native host initialization") }
	timing.startup.window_shown_ns = native_startup_elapsed_ns(startup_origin)
	live_resize_state := Native_Live_Resize_State{
		active=true,
		window=window,
		window_id=sdl3.GetWindowID(window),
		secondary_manager=&secondary_windows,
		motion_scheduler_state=&motion_scheduler,
		motion_breadcrumbs=breadcrumbs,
		text_input_coordinator=&text_input_coordinator,
		device=device,
		retained_effects=&retained_effects,
		completed_submission_serial=&completed_submission_serial,
		effect_retry_deadline_ns=&effect_retry_deadline_ns,
		rt=rt,
		application=&application_instance,
		metrics=metrics,
		text_renderer=text_renderer,
		surface_renderer=surface_renderer,
		solid_renderer=solid_renderer,
		text_input_state=&text_input_state,
		timing=&timing,
		host_scratch=&host_scratch,
		in_flight=&in_flight,
		retired=&retired,
		max_in_flight=&max_in_flight,
		query_before_wait_true=&query_before_wait_true,
		query_after_wait_true=&query_after_wait_true,
		wait_count=&wait_count,
		submitted=&submitted,
		text_events=&text_events,
		devtools_recorder=&devtools_recorder,
		devtools_cursor=&devtools_cursor,
		devtools_hud=&devtools_hud,
		inspector=inspector,
		debug_bounds=debug_bounds,
		native_menu=native_menu,
		trace=native_live_resize_trace_requested(),
	}
	if !native_live_resize_install(&live_resize_state) {
		fail("SDL live-resize dispatch registration failed")
	}
	when ODIN_OS == .Windows {
		if !live_resize_state.core.windows_hook_installed {
			fmt.println("motion", "Windows live-move presentation hook unavailable")
		}
	}

	last_tick := time.now()
	last_focus_log := start
	wait_for_event := false
	when host_stale_check.ENABLED {
		stale_check: host_stale_check.State
		host_stale_check.init(&stale_check)
		defer host_stale_check.finish(&stale_check)
		stale_check_window: host_stale_check.Window
	}
	smoke_hold_ns := native_smoke_hold_ns()
	last_primary_submit: time.Tick
	last_primary_submit_set := false
	drag_autoscroll_deadline_ns: u64 = 0
	swapchain_retry_pending := false
	primary_drawable_unavailable := false
	last_user_interaction_ns: u64 = 0
	devtools_last_cause: alicorn.Cause_Context
	event_waits: u64 = 0
	event_wait_event_returns: u64 = 0
	event_wait_timeouts: u64 = 0
	event_wait_timeout_zero_ms: u64 = 0
	event_wait_timeout_one_ms: u64 = 0
	event_wait_timeout_two_plus_ms: u64 = 0
	event_wait_indefinite: u64 = 0
	event_wait_elapsed_ns: u64 = 0
	event_wait_elapsed_max_ns: u64 = 0
	event_wait_elapsed_under_100us: u64 = 0
	event_wait_elapsed_under_500us: u64 = 0
	event_wait_elapsed_under_1ms: u64 = 0
	event_wait_deadline_sources: [NATIVE_EVENT_WAIT_DEADLINE_SOURCE_COUNT]u64
	wake_events: u64 = 0
	for !quit_requested {
		// Resolver state was already reset when the rebind was requested. Native
		// menu refreshes requested by any callback of the previous iteration, for
		// either window, are applied here, before the host can block.
		_ = native_application_apply_rebinds_before_wait(&rebind_state, &secondary_windows)
		native_live_resize_reconcile(&live_resize_state)
		native_host_scratch_reset(&host_scratch)
		frame_start := time.now()
		event_start := time.now()
		wait_timed_out := false
		validation_timeout_expired := false
		smoke_timeout := false
		wait_timeout_ms: sdl3.Sint32 = -1
		wait_timeout_source: Native_Event_Wait_Deadline_Source = .None
		wait_timeout_source_output := &wait_timeout_source if diagnostics.enabled else nil
		if slow_capture.state.triggered && !slow_capture.state.ready &&
		   native_diagnostics_clock_now() >= slow_capture.state.deadline_ns {
			_ = diag.slow_capture_observe(&slow_capture.state, &devtools_recorder,
				diagnostics.slow_frame_ns, 0, native_diagnostics_clock_now(), false)
			native_slow_export_start(&slow_capture, &diagnostics, &devtools_recorder)
		}
		when host_stale_check.ENABLED {
			stale_check_remaining_ns := u64(0)
			if wait_for_event {
				stale_check_ran: bool
				stale_check_semantics := alicorn.semantic_revision(rt)
				stale_check_remaining_ns, stale_check_ran = native_stale_check_before_wait(
					&stale_check, &stale_check_window, &application_instance, rt, metrics, u64(sdl3.GetTicksNS()),
				)
				// The check repairs what it finds, so draw that before sleeping. Work
				// pending for another reason, such as a minimized window, still waits.
				// An accessibility-only repair draws nothing but still has to be sent.
				if stale_check_ran && (alicorn.semantic_revision(rt) != stale_check_semantics || rt.invalidated || alicorn.presentation_needs_frame(rt) || alicorn.frame_needs_submission(rt)) {
					wait_for_event = false
				}
			}
		}
		if wait_for_event {
			// A successful swapchain acquisition can still return no drawable while
			// the window is minimized or the swapchain is temporarily unavailable.
			// Keep the presentation revision pending, but sleep between retries and
			// let SDL events wake us as soon as the window can be presented again.
			if swapchain_retry_pending && native_motion_window_renderable_for_window(window, sdl3.GetWindowFlags(window)) {
				wait_timeout_ms = native_event_wait_timeout_min(wait_timeout_ms, 100,
					wait_timeout_source_output, .Swapchain_Retry)
			}
			if retained_effects.retry_pending && effect_retry_deadline_ns != 0 &&
			   !primary_drawable_unavailable && native_motion_window_renderable_for_window(window, sdl3.GetWindowFlags(window)) {
				effect_retry_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(effect_retry_deadline_ns, u64(sdl3.GetTicksNS())))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, effect_retry_timeout_ms, wait_timeout_source_output, .Retained_Effect_Retry,
				))
			}
			// Tick-driven applications still need their regular callback while a
			// drawable is unavailable. Wait only until the next tick rather than
			// turning the retry path into either a busy loop or an indefinite wait.
			if application_instance.on_tick != nil {
				elapsed_ns := time.duration_nanoseconds(time.since(last_tick))
				remaining_ns := i64(16_666_667) - elapsed_ns
				if remaining_ns < 0 { remaining_ns = 0 }
				tick_timeout_ms := sdl3.Sint32((remaining_ns + 999_999) / 1_000_000)
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, tick_timeout_ms, wait_timeout_source_output, .Primary_Tick,
				))
			}
			current_ns := u64(sdl3.GetTicksNS())
			if !primary_drawable_unavailable && native_motion_window_renderable_for_window(window, sdl3.GetWindowFlags(window)) {
				if motion_deadline, found := native_motion_scheduler_next_deadline(&motion_scheduler); found {
					motion_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(motion_deadline, current_ns))
					wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
						wait_timeout_ms, motion_timeout_ms, wait_timeout_source_output, .Primary_Motion,
					))
				}
			}
			if drag_autoscroll_deadline_ns != 0 {
				drag_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(drag_autoscroll_deadline_ns, current_ns))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, drag_timeout_ms, wait_timeout_source_output, .Drag_Autoscroll,
				))
			}
			if !primary_drawable_unavailable && native_motion_window_renderable_for_window(window, sdl3.GetWindowFlags(window)) {
				if caret_deadline := alicorn.caret_blink_next_deadline(rt, current_ns); caret_deadline != 0 {
					caret_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(caret_deadline, current_ns))
					wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
						wait_timeout_ms, caret_timeout_ms, wait_timeout_source_output, .Caret_Blink,
					))
				}
			}
			if tooltip_deadline := alicorn.tooltip_next_deadline(rt); tooltip_deadline != 0 {
				tooltip_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(tooltip_deadline, current_ns))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, tooltip_timeout_ms, wait_timeout_source_output, .Tooltip,
				))
			}
			if notice_deadline := alicorn.notice_next_deadline(rt); notice_deadline != 0 {
				notice_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(notice_deadline, current_ns))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, notice_timeout_ms, wait_timeout_source_output, .Notice,
				))
			}
			if next_deadline, found := scheduled_wake_next_deadline(&scheduler_state); found {
				scheduled_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(next_deadline, current_ns))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, scheduled_timeout_ms, wait_timeout_source_output, .Application_Scheduled,
				))
			}
			if binding_deadline, found := host_bindings.binding_service_deadline(&binding_service); found {
				binding_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(binding_deadline, current_ns))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, binding_timeout_ms, wait_timeout_source_output, .Binding_Chord,
				))
			}
			if slow_capture.state.triggered && !slow_capture.state.ready {
				slow_timeout := sdl3.Sint32(scheduled_wake_timeout_ms(slow_capture.state.deadline_ns, current_ns))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(wait_timeout_ms, slow_timeout, nil, .None))
			}
			when host_stale_check.ENABLED {
				if stale_check_remaining_ns != 0 {
					stale_timeout := sdl3.Sint32(scheduled_wake_timeout_ms(current_ns+stale_check_remaining_ns, current_ns))
					wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(wait_timeout_ms, stale_timeout, nil, .None))
				}
			}
			if devtools_hud.visible && devtools_hud_deadline_ns != 0 {
				hud_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(devtools_hud_deadline_ns, current_ns))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, hud_timeout_ms, wait_timeout_source_output, .Devtools_Hud,
				))
			}
			// Before the smoke and validation deadlines, which quit when the wait
			// they shortened times out.
			if remaining_ns, pending := diag.capture_automatic_wake(&diagnostics, start); pending {
				capture_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(current_ns+remaining_ns, current_ns))
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, capture_timeout_ms, wait_timeout_source_output, .Capture_After,
				))
			}
			if child := secondary_windows.child; child != nil && child.active {
				if !child.presentation_suspended && native_motion_window_renderable_for_window(child.window, sdl3.GetWindowFlags(child.window)) {
					if motion_deadline, found := native_motion_scheduler_next_deadline(&child.motion_scheduler); found {
						motion_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(motion_deadline, current_ns))
						wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
							wait_timeout_ms, motion_timeout_ms, wait_timeout_source_output, .Child_Motion,
						))
					}
				}
				if child.application.on_tick != nil {
					elapsed_ns := i64(current_ns-child.last_tick_ns)
					remaining_ns := i64(16_666_667)-elapsed_ns
					if remaining_ns < 0 { remaining_ns = 0 }
					child_tick_timeout_ms := sdl3.Sint32((remaining_ns+999_999)/1_000_000)
					wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
						wait_timeout_ms, child_tick_timeout_ms, wait_timeout_source_output, .Child_Tick,
					))
				}
				if child_deadline, found := scheduled_wake_next_deadline(&child.scheduler_state); found {
					child_schedule_timeout_ms := sdl3.Sint32(scheduled_wake_timeout_ms(child_deadline, current_ns))
					wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
						wait_timeout_ms, child_schedule_timeout_ms, wait_timeout_source_output, .Child_Scheduled,
					))
				}
				if child.runtime != nil {
					if child_tooltip_deadline := alicorn.tooltip_next_deadline(child.runtime); child_tooltip_deadline != 0 {
						child_timeout := sdl3.Sint32(scheduled_wake_timeout_ms(child_tooltip_deadline, current_ns))
						wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
							wait_timeout_ms, child_timeout, wait_timeout_source_output, .Child_Tooltip,
						))
					}
					if child_caret_deadline := alicorn.caret_blink_next_deadline(child.runtime, current_ns); child_caret_deadline != 0 {
						child_timeout := sdl3.Sint32(scheduled_wake_timeout_ms(child_caret_deadline, current_ns))
						wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
							wait_timeout_ms, child_timeout, wait_timeout_source_output, .Child_Caret_Blink,
						))
					}
					if child_notice_deadline := alicorn.notice_next_deadline(child.runtime); child_notice_deadline != 0 {
						child_timeout := sdl3.Sint32(scheduled_wake_timeout_ms(child_notice_deadline, current_ns))
						wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
							wait_timeout_ms, child_timeout, wait_timeout_source_output, .Child_Notice,
						))
					}
				}
			}
			if smoke {
				elapsed := time.duration_nanoseconds(time.since(start))
				remaining := i64(3_000_000_000) - elapsed
				if remaining <= 0 {
					quit_requested = true
					continue
				}
				smoke_timeout_ms := u64((remaining + 999_999) / 1_000_000)
				smoke_candidate_ms := sdl3.Sint32(min(smoke_timeout_ms, u64(0x7fff_ffff)))
				previous_timeout_ms := wait_timeout_ms
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, smoke_candidate_ms, wait_timeout_source_output, .Smoke_Exit,
				))
				if wait_timeout_ms != previous_timeout_ms {
					smoke_timeout = true
				}
			}
			if validation_timeout_seconds > 0 {
				elapsed := time.duration_nanoseconds(time.since(start))
				remaining := i64(validation_timeout_seconds)*1_000_000_000 - elapsed
				if remaining <= 0 {
					quit_requested = true
					continue
				}
				idle_timeout_ms := u64((remaining + 999_999) / 1_000_000)
				idle_candidate_ms := sdl3.Sint32(min(idle_timeout_ms, u64(0x7fff_ffff)))
				previous_timeout_ms := wait_timeout_ms
				wait_timeout_ms = sdl3.Sint32(native_event_wait_timeout_min(
					wait_timeout_ms, idle_candidate_ms, wait_timeout_source_output, .Validation_Exit,
				))
				if wait_timeout_ms != previous_timeout_ms {
					validation_timeout_expired = true
					smoke_timeout = false
				}
			}
			when ODIN_OS == .Windows {
				wait_timeout_ms = native_event_wait_windows_timeout_ms(wait_timeout_ms)
			}
			if diagnostics.enabled && wait_timeout_ms < 0 {
				primary_activity := alicorn.motion_activity(rt)
				if primary_activity.active_owners > 0 {
					primary_flags := sdl3.GetWindowFlags(window)
					native_breadcrumb_motion_window_state(
						breadcrumbs, "motion.window.wait_indefinite", sdl3.GetWindowID(window),
						primary_flags,
						!primary_drawable_unavailable && native_motion_window_renderable_for_window(window, primary_flags),
						native_motion_window_native_minimized(window), timing.gpu_submissions,
						&motion_scheduler, rt, primary_activity,
					)
				}
				if child := secondary_windows.child; child != nil && child.active && child.runtime != nil {
					child_activity := alicorn.motion_activity(child.runtime)
					if child_activity.active_owners > 0 {
						child_flags := sdl3.GetWindowFlags(child.window)
						native_breadcrumb_motion_window_state(
							secondary_windows.diagnostics, "motion.window.wait_indefinite", child.window_id,
							child_flags,
							!child.presentation_suspended && native_motion_window_renderable_for_window(child.window, child_flags),
							native_motion_window_native_minimized(child.window),
							child.timing.gpu_submissions, &child.motion_scheduler, child.runtime, child_activity,
						)
					}
				}
			}
			swapchain_retry_pending = false
			if diagnostics.enabled { event_wait_deadline_sources[int(wait_timeout_source)] += 1 }
		}
		work_start: time.Tick
		if diagnostics.slow_frame_ns != 0 { work_start = time.tick_now() }
		primary_presented_this_turn := false
		pump_events(
			window, rt, metrics, &quit_requested,
			&logical_resize_events, &pixel_resize_events, &scale_events,
			&text_input_events, &composition_events, &platform_text,
			manual_log=manual_log,
			application=&application_instance,
			diagnostics_capture_requested=&diagnostics.capture_requested,
			debug_bounds=&debug_bounds,
			telemetry=&text_events,
			wake_event=sdl3.EventType(wake_event_id),
			wake_event_enabled=true,
			application_waker=&wake_state,
			host_wake_event=sdl3.EventType(host_wake_event_id),
			host_wake_event_enabled=true,
			wait_for_event=wait_for_event,
			event_waits=&event_waits,
			event_wait_event_returns=&event_wait_event_returns if diagnostics.enabled else nil,
			event_wait_timeouts=&event_wait_timeouts if diagnostics.enabled else nil,
			event_wait_timeout_zero_ms=&event_wait_timeout_zero_ms if diagnostics.enabled else nil,
			event_wait_timeout_one_ms=&event_wait_timeout_one_ms if diagnostics.enabled else nil,
			event_wait_timeout_two_plus_ms=&event_wait_timeout_two_plus_ms if diagnostics.enabled else nil,
			event_wait_indefinite=&event_wait_indefinite if diagnostics.enabled else nil,
			event_wait_elapsed_ns=&event_wait_elapsed_ns if diagnostics.enabled else nil,
			event_wait_elapsed_max_ns=&event_wait_elapsed_max_ns if diagnostics.enabled else nil,
			event_wait_elapsed_under_100us=&event_wait_elapsed_under_100us if diagnostics.enabled else nil,
			event_wait_elapsed_under_500us=&event_wait_elapsed_under_500us if diagnostics.enabled else nil,
			event_wait_elapsed_under_1ms=&event_wait_elapsed_under_1ms if diagnostics.enabled else nil,
			wake_events=&wake_events,
			native_host_wake_events=&timing.native_host_wake_events,
			wait_timeout_ms=wait_timeout_ms,
			wait_timed_out=&wait_timed_out,
			native_menu=native_menu,
			last_user_interaction_ns=&last_user_interaction_ns,
			text_input_state=&text_input_state,
			text_input_coordinator=&text_input_coordinator,
			pointer_modifier_state=&pointer_modifier_state,
			pointer_button_state=&pointer_button_state,
			devtools_hud=&devtools_hud,
			devtools_hud_redraw_pending=&devtools_hud_redraw_pending,
			devtools_last_cause=&devtools_last_cause,
			inspector=inspector,
			accessibility=&accessibility_host,
			appearance_monitor=&appearance_monitor,
			flight_recorder=&devtools_recorder,
			secondary_manager=&secondary_windows,
			motion_scheduler_state=&motion_scheduler,
			motion_host_gpu_submissions=timing.gpu_submissions,
			motion_breadcrumbs=breadcrumbs,
			bindings=&binding_service,
		)
		// First completed primary-window event-pump iteration: the host has
		// drained OS input at least once for the now-shown window. This marker
		// does not wait for a user input event and is not an input-latency claim.
		if timing.startup.first_input_ready_ns == 0 {
			timing.startup.first_input_ready_ns = native_startup_elapsed_ns(startup_origin)
		}
		_ = native_application_apply_rebind(&rebind_state)
		_ = host_bindings.binding_service_timeout(
			&binding_service, rt, u64(sdl3.GetTicksNS()),
		)
		effect_retry_submission_pending := false
		retry_now_ns := u64(sdl3.GetTicksNS())
		if native_retained_effect_retry_is_due(effect_retry_deadline_ns, retry_now_ns) &&
		   !primary_drawable_unavailable && native_motion_window_renderable_for_window(window, sdl3.GetWindowFlags(window)) {
			effect_retry_deadline_ns = 0
			retired += native_poll_completed_fences(device, &in_flight, &completed_submission_serial)
			native_retained_effects_note_completed(&retained_effects, completed_submission_serial)
			target_serial := native_retained_effects_next_busy_serial(&retained_effects)
			for completed_submission_serial < target_serial {
				if len(in_flight) == 0 || in_flight[0].serial > target_serial {
					fail("retained effect cache references an untracked GPU submission")
				}
				if !wait_and_retire_oldest(
					device, &in_flight, &query_before_wait_true, &query_after_wait_true,
					&wait_count, &timing, &completed_submission_serial,
				) {
					fail("SDL retained-effect fence wait failed")
				}
				retired += 1
				native_retained_effects_note_completed(&retained_effects, completed_submission_serial)
			}
			effect_retry_submission_pending = true
		}
		_ = alicorn.tooltip_advance(rt, u64(sdl3.GetTicksNS()))
		_ = alicorn.notice_advance(rt, u64(sdl3.GetTicksNS()))
		_ = alicorn.caret_blink_advance(rt, u64(sdl3.GetTicksNS()))
		_ = sdl3_cursor.update(&pointer_cursor_state, rt, window)
		native_drag_autoscroll_update(rt, &drag_autoscroll_deadline_ns, u64(sdl3.GetTicksNS()))
		if native_menu != nil {
			if command, ok := native_menu_take_pending(native_menu); ok {
				native_menu_dispatch_command(native_menu, command)
			}
		}
		native_dialog_dispatch(dialog_bridge, &application_instance, rt)
		native_secondary_windows_update(&secondary_windows)
		if secondary_windows.pending_close && secondary_windows.child != nil {
			secondary_windows.pending_close = false
			native_secondary_window_destroy(&secondary_windows)
		}
		if secondary_windows.pending {
			if !native_secondary_window_create(&secondary_windows) {
				fmt.println("secondary_window", "open_failed", secondary_windows.create_failures)
			}
		}
		if secondary_windows.pending_close && secondary_windows.child != nil {
			secondary_windows.pending_close = false
			native_secondary_window_destroy(&secondary_windows)
		}
		if child := secondary_windows.child; child != nil && child.active {
			native_host_scratch_reset(&child.host_scratch)
			queued_events := len(child.event_queue)-child.event_queue_read
			if queued_events > 0 { child.presentation_suspended = false }
			pump_events(
				child.window, child.runtime, &child.metrics, &child.quit_requested,
				&child.logical_resize_events, &child.pixel_resize_events, &child.scale_events,
				&child.text_input_events, &child.composition_events, &child.platform_text,
				application=&child.application,
				wake_event=child.wake_state.event_type,
				wake_event_enabled=true,
				application_waker=&child.wake_state,
				host_wake_event=child.host_wake_state.event_type,
				host_wake_event_enabled=true,
				wait_for_event=false,
				native_host_wake_events=&child.timing.native_host_wake_events,
				last_user_interaction_ns=&child.last_user_interaction_ns,
				text_input_state=&child.text_input_state,
				text_input_coordinator=&text_input_coordinator,
				pointer_modifier_state=&child.pointer_modifier_state,
				pointer_button_state=&child.pointer_button_state,
				accessibility=&child.accessibility_host,
				native_menu=&child.native_menu,
				appearance_monitor=&child.appearance_monitor,
				secondary_child=child,
				replay_secondary_events=true,
				flight_recorder=&child.flight_recorder,
				diagnostics_capture_requested=&diagnostics.capture_requested,
				motion_scheduler_state=&child.motion_scheduler,
				motion_host_gpu_submissions=u64(child.timing.gpu_submissions),
				motion_breadcrumbs=secondary_windows.diagnostics,
			)
			_ = native_application_apply_rebind(&child.rebind)
			// The primary pump may defer child events through its bounded queue.
			// Refresh once at the child safe point as well, so rendering never
			// pairs a newly resized swapchain with stale child layout metrics.
			current_child_metrics: Window_Metrics
			if read_window_metrics(child.window, &current_child_metrics, child.native_menu.content_inset_top) {
				_ = native_window_metrics_apply(
					child.runtime, &child.metrics, current_child_metrics,
					"SDL secondary window content viewport changed",
				)
			}
			if command, ok := native_menu_take_pending(&child.native_menu); ok {
				native_menu_dispatch_command(&child.native_menu, command)
			}
			_ = alicorn.tooltip_advance(child.runtime, u64(sdl3.GetTicksNS()))
			_ = alicorn.notice_advance(child.runtime, u64(sdl3.GetTicksNS()))
			_ = alicorn.caret_blink_advance(child.runtime, u64(sdl3.GetTicksNS()))
			_ = sdl3_cursor.update(&pointer_cursor_state, child.runtime, child.window)
			native_drag_autoscroll_update(child.runtime, &child.drag_autoscroll_deadline_ns, u64(sdl3.GetTicksNS()))
			native_dialog_dispatch(child.dialog_bridge, &child.application, child.runtime)
			native_dispatch_scheduled_wakes(&child.application, child.runtime, &child.scheduler_state, child.last_user_interaction_ns, &child.timing)
			if child.application.on_tick != nil {
				now_ns := u64(sdl3.GetTicksNS())
				if now_ns-child.last_tick_ns >= 16_666_667 {
					tick_cause := alicorn.cause_begin(child.runtime, .Application, "secondary application tick")
					child.application.on_tick(child.application.state, child.runtime)
					alicorn.cause_end(child.runtime, tick_cause)
					child.last_tick_ns = now_ns
				}
			}
			if child.runtime.invalidated {
				_ = native_application_build_until_stable(&child.application, child.runtime, &child.metrics, &child.timing, host_label="native secondary window")
			}
			motion_now_ns := u64(sdl3.GetTicksNS())
			child_window_flags := sdl3.GetWindowFlags(child.window)
			motion_update := native_motion_scheduler_advance(
				&child.motion_scheduler,
				child.runtime,
				!child.presentation_suspended && native_motion_window_renderable_for_window(child.window, child_window_flags),
				motion_now_ns,
				child_window_flags,
				child.window_id,
				native_motion_window_native_minimized(child.window),
				u64(child.timing.gpu_submissions),
				secondary_windows.diagnostics,
			)
			if motion_update.status != .Ok { fail("secondary retained motion sampling failed") }
			native_motion_scheduler_sync_timing(&child.motion_scheduler, &child.timing, motion_update.active_owners)
			if child.native_menu.application != nil {
				application_frame_pending := alicorn.frame_needs_submission(child.runtime)
				when ODIN_OS == .Windows {
					_ = win32_menu_refresh_text_if_needed(&child.native_menu, child.runtime)
					// App-authored headers must re-resolve chrome regions after each
					// child description, exactly as the primary window does.
					if native_menu_chrome_take_stale(&child.native_menu) || application_frame_pending {
						native_menu_sync_chrome_layout(&child.native_menu)
					}
				}
				_ = native_menu_sync_chrome_appearance(&child.native_menu, request_redraw=!application_frame_pending)
			}
			if !child.runtime.invalidated && alicorn.presentation_needs_frame(child.runtime) {
				if native_motion_clock_set_current_time(child.runtime) != .Ok {
					fail("secondary retained-paint motion clock update failed")
				}
				presentation_ui, ready := alicorn.begin_presentation_frame(child.runtime)
				if ready { alicorn.end_presentation_frame(&presentation_ui) }
			}
			// Interaction paint can start a timed visual-state transition. The
			// pre-presentation scheduler pass could not see that new activity, so
			// arm its first deadline before the child window returns to idle wait.
			child_activity := alicorn.motion_activity(child.runtime)
			child_flags_after_paint := sdl3.GetWindowFlags(child.window)
			_ = native_motion_scheduler_prepare(
				&child.motion_scheduler,
				child_activity.active_owners,
				!child.presentation_suspended && native_motion_window_renderable_for_window(child.window, child_flags_after_paint),
				u64(sdl3.GetTicksNS()),
			)
			native_secondary_windows_update(&secondary_windows)
			sync_text_input_focus(
				child.window, child.runtime, &child.text_input_state, &child.application,
				&text_input_coordinator,
			)
			// After this turn's description, so an accessibility-only change is sent
			// even when there is nothing to draw.
			when ODIN_OS == .Windows || ODIN_OS == .Darwin || ODIN_OS == .Linux {
				if child.accessibility_ready {
					scale_x := f32(child.metrics.pixel_width)/f32(max(child.metrics.logical_width, 1))
					scale_y := f32(child.metrics.pixel_height)/f32(max(child.metrics.window_logical_height, 1))
					_ = native_accessibility_sync(
						&child.accessibility_host, child.runtime,
						child.native_menu.content_inset_top, scale_x, scale_y,
					)
					counters := native_accessibility_take_counters(&child.accessibility_host)
					child.runtime.stats.accessibility_activation_wakes += counters.activation_wakes
					child.runtime.stats.accessibility_updates_submitted += counters.updates_submitted
					child.runtime.stats.accessibility_requests_received += counters.actions_received
					child.runtime.stats.accessibility_requests_dropped += counters.actions_dropped
				}
			}
			if !native_secondary_window_render(&secondary_windows, child) {
				fail("secondary window GPU presentation failed")
			}
			if child.quit_requested { secondary_windows.pending_close = true }
		}
		if secondary_windows.pending_close {
			secondary_windows.pending_close = false
			native_secondary_window_destroy(&secondary_windows)
		}
		if secondary_windows.pending && secondary_windows.child == nil {
			if !native_secondary_window_create(&secondary_windows) {
				fmt.println("secondary_window", "open_failed", secondary_windows.create_failures)
			}
		}
		wait_for_event = false
		if !quit_requested {
			native_dispatch_scheduled_wakes(&application_instance, rt, &scheduler_state, last_user_interaction_ns, &timing)
		}
		if wait_timed_out && (validation_timeout_expired || smoke_timeout) {
			quit_requested = true
			continue
		}
		native_timing_accumulate(&timing.event_pump_ns, &timing.event_pump_max_ns, u64(time.duration_nanoseconds(time.since(event_start))) )
		if quit_requested { break }

		now := time.now()
		when ODIN_OS == .Darwin {
			if manual_log && time.duration_nanoseconds(time.since(last_focus_log)) >= 1_000_000_000 {
				focus := darwin_focus_state(window)
				fmt.println(
					"darwin_focus",
					"app_active", focus.app_active,
					"key_window", focus.key_window,
					"sdl_input_focus", focus.input_focus,
				)
				last_focus_log = now
			}
		}
		if smoke && time.duration_nanoseconds(time.since(start)) >= 3_000_000_000 {
			smoke_idle_complete := true
			if smoke_hold_ns > 0 && last_primary_submit_set {
				smoke_idle_complete = u64(time.duration_nanoseconds(time.tick_diff(last_primary_submit, time.tick_now()))) >= smoke_hold_ns
			}
			if smoke_idle_complete {
				quit_requested = true
				continue
			}
		}
		if application_instance.on_tick != nil && time.duration_nanoseconds(time.since(last_tick)) >= 16_666_667 {
			tick_start := time.now()
			timing.application_tick_calls += 1
			tick_cause := alicorn.cause_begin(rt, .Application, "application tick")
			devtools_last_cause = tick_cause.cause
			application_instance.on_tick(application_instance.state, rt)
			alicorn.cause_end(rt, tick_cause)
			native_timing_accumulate(&timing.application_tick_ns, &timing.application_tick_max_ns, u64(time.duration_nanoseconds(time.since(tick_start))) )
			last_tick = now
		}

		if rt.invalidated && (!inspector.enabled || !rt.hard_error) {
			_ = native_application_build_until_stable(&application_instance, rt, metrics, &timing, stop_on_hard_error=inspector.enabled)
		}
		// A callback can record a hard error without invalidating a description
		// (an unknown region key, for example); report it at this safe point too.
		alicorn.hard_error_flush(rt, "native window")
		motion_now_ns := u64(sdl3.GetTicksNS())
		primary_window_flags := sdl3.GetWindowFlags(window)
		motion_update := native_motion_scheduler_advance(
			&motion_scheduler,
			rt,
			!primary_drawable_unavailable && native_motion_window_renderable_for_window(window, primary_window_flags),
			motion_now_ns,
			primary_window_flags,
			sdl3.GetWindowID(window),
			native_motion_window_native_minimized(window),
			timing.gpu_submissions,
			breadcrumbs,
		)
		if motion_update.status != .Ok { fail("retained motion sampling failed") }
		native_motion_scheduler_sync_timing(&motion_scheduler, &timing, motion_update.active_owners)
		if !rt.invalidated && !native_inspector_visible(inspector) {
			if alicorn.drag_is_active(rt) { alicorn.drag_refresh_target(rt) }
			// A candidate scoped pointer capture can defer drag callbacks until
			// its description claims or declines the sequence. Drain that deferred
			// event here even when the built-in drag already reached its terminal
			// state during the same native event batch.
			_ = native_dispatch_drag_event(&application_instance, rt)
			if rt.invalidated {
				_ = native_application_build_until_stable(&application_instance, rt, metrics, &timing, stop_on_hard_error=inspector.enabled)
			}
		}
		// A focus or caret change can update the platform candidate anchor
		// without requiring a procedural description rebuild.
		sync_text_input_focus(window, rt, &text_input_state, &application_instance, &text_input_coordinator)

		// Interaction-only invalidation updates retained paint without asking the
		// application to rebuild its procedural description. Flush that retained
		// presentation before submitting the next GPU frame.
		if !rt.invalidated && (!inspector.enabled || !rt.hard_error) && alicorn.presentation_needs_frame(rt) {
			if native_motion_clock_set_current_time(rt) != .Ok {
				fail("primary retained-paint motion clock update failed")
			}
			presentation_ui, ready := alicorn.begin_presentation_frame(rt)
			if ready {
				alicorn.end_presentation_frame(&presentation_ui)
			}
		}
		// Hover transitions begin while retained interaction paint is flushed.
		// Refresh motion demand after that flush so a stationary pointer still
		// gets its first scheduled sample without an unrelated future event.
		primary_activity_after_paint := alicorn.motion_activity(rt)
		primary_flags_after_paint := sdl3.GetWindowFlags(window)
		_ = native_motion_scheduler_prepare(
			&motion_scheduler,
			primary_activity_after_paint.active_owners,
			!primary_drawable_unavailable && native_motion_window_renderable_for_window(window, primary_flags_after_paint),
			u64(sdl3.GetTicksNS()),
		)
		when ODIN_OS == .Darwin { native_darwin_titlebar_sync_layout(native_menu) }
		when ODIN_OS == .Windows {
			if native_menu != nil {
				_ = win32_menu_refresh_text_if_needed(native_menu, rt)
				application_frame_pending := alicorn.frame_needs_submission(rt)
				chrome_stale := native_menu_chrome_take_stale(native_menu) || application_frame_pending
				if chrome_stale { native_menu_sync_chrome_layout(native_menu) }
				if !native_menu.chrome_appearance_resolved || chrome_stale {
					_ = native_menu_sync_chrome_appearance(
						native_menu,
						request_redraw=!application_frame_pending,
					)
				}
			}
		}
		when ODIN_OS == .Windows || ODIN_OS == .Darwin || ODIN_OS == .Linux {
		if accessibility_host_ready {
			content_inset := f32(0)
			if native_menu != nil { content_inset = native_menu.content_inset_top }
			scale_x := f32(metrics.pixel_width)/f32(max(metrics.logical_width, 1))
			scale_y := f32(metrics.pixel_height)/f32(max(metrics.window_logical_height, 1))
			_ = native_accessibility_sync(&accessibility_host, rt, content_inset, scale_x, scale_y)
			accessibility_counters := native_accessibility_take_counters(&accessibility_host)
			rt.stats.accessibility_activation_wakes += accessibility_counters.activation_wakes
			rt.stats.accessibility_updates_submitted += accessibility_counters.updates_submitted
			rt.stats.accessibility_requests_received += accessibility_counters.actions_received
			rt.stats.accessibility_requests_dropped += accessibility_counters.actions_dropped
		}
		}

		inspector_summary := native_inspector_host_summary(&timing, rt, event_waits+wake_events, &motion_scheduler)
		native_inspector_update(inspector, rt, alicorn.Rect{0, 0, f32(metrics.logical_width), f32(metrics.logical_height)}, &inspector_summary)
		// A toolbar Close can be consumed during this description, after the
		// native pump has already drained. Resume its preserved app owner now.
		native_inspector_finish_input_pump(inspector, &text_input_state)
		sync_text_input_focus(window, rt, &text_input_state, &application_instance, &text_input_coordinator)
		application_submission_pending := alicorn.frame_needs_submission(rt)
		native_chrome_submission_pending := native_menu != nil && native_menu.chrome_redraw_pending
		inspector_submission_pending := native_inspector_submission_pending(inspector)
		devtools_cause := devtools_last_cause
		if devtools_cause.kind == .None { devtools_cause = rt.frame_cause }
		if rt.pending_work_seen { devtools_cause = rt.pending_work_cause if !rt.pending_work_mixed else alicorn.Cause_Context{} }
		if rt.submission_cause_seen {
			devtools_cause = rt.submission_cause if !rt.submission_cause_mixed else alicorn.Cause_Context{}
		}
		if devtools_cause.kind == .None { devtools_cause = alicorn.Cause_Context{kind=.Host_Event} }
		devtools_sample_time_ns := u64(sdl3.GetTicksNS())
		devtools_preview := native_devtools_make_sample(
			&devtools_cursor, rt, &timing, &text_events, devtools_cause, devtools_sample_time_ns, host_wakes=0,
		)
		if application_submission_pending { devtools_preview.gpu_submissions += 1 }
		if text_events.pending_input_timestamp > 0 && devtools_sample_time_ns >= text_events.pending_input_timestamp {
			// While a presentation is still being encoded, the HUD's IN~ value is
			// the elapsed lower bound. The finalized recorder sample below replaces
			// it with the exact input-to-submit duration.
			devtools_preview.input_to_submit_ns = devtools_sample_time_ns-text_events.pending_input_timestamp
		}
		devtools_hud_deadline_wake := wait_timed_out && devtools_hud.visible && devtools_hud_deadline_ns != 0 &&
			devtools_sample_time_ns >= devtools_hud_deadline_ns
		devtools_wake_observed := native_devtools_observed_wake(&devtools_cursor, devtools_preview, &timing, &text_events)
		if devtools_wake_observed && !devtools_hud_deadline_wake { devtools_preview.host_wakes = 1 }
		if devtools_hud.visible && (devtools_wake_observed || devtools_hud_deadline_wake) {
			devtools_hud_redraw_pending = true
		}
		if native_frame_submission_requested(
			application_submission_pending,
			native_chrome_submission_pending,
			devtools_hud_redraw_pending,
			inspector_submission_pending,
			effect_retry_submission_pending,
		) {
			if len(in_flight) >= 2 {
				if !wait_and_retire_oldest(device, &in_flight, &query_before_wait_true, &query_after_wait_true, &wait_count, &timing, &completed_submission_serial) {
					fail("SDL application fence retirement failed")
				}
				native_retained_effects_note_completed(&retained_effects, completed_submission_serial)
				retired += 1
			}
			encode_start := time.now()
			command := sdl3.AcquireGPUCommandBuffer(device)
			if command == nil { fail("SDL application command acquisition failed") }
			swapchain: ^sdl3.GPUTexture
			swap_w, swap_h: sdl3.Uint32
			acquire_start := time.tick_now()
			acquired := sdl3.AcquireGPUSwapchainTexture(command, window, &swapchain, &swap_w, &swap_h)
			rt.stats.surface_acquire_wait_ns += u64(time.duration_nanoseconds(time.tick_since(acquire_start)))
			if !acquired {
				_ = sdl3.CancelGPUCommandBuffer(command)
				fail("SDL application swapchain acquisition failed")
			}
			if swapchain == nil || swap_w == 0 || swap_h == 0 {
				_ = sdl3.CancelGPUCommandBuffer(command)
				swapchain_retry_pending = true
				primary_drawable_unavailable = true
				activity := alicorn.motion_activity(rt)
				suspend_now_ns := u64(sdl3.GetTicksNS())
				suspend_window_flags := sdl3.GetWindowFlags(window)
				suspend_native_minimized := native_motion_window_native_minimized(window)
				_ = native_motion_scheduler_prepare(&motion_scheduler, activity.active_owners, false, suspend_now_ns)
				native_motion_scheduler_record_suspension(
					&motion_scheduler, rt, activity, suspend_now_ns, suspend_window_flags,
					suspend_native_minimized, sdl3.GetWindowID(window), timing.gpu_submissions, false, breadcrumbs,
				)
				wait_for_event = true
				native_devtools_record_wake(&devtools_recorder, &devtools_cursor, rt, &timing, &text_events,
					devtools_cause, devtools_sample_time_ns, devtools_preview.host_wakes)
				devtools_last_cause = {}
				if devtools_hud.visible {
					devtools_hud_deadline_ns = native_devtools_hud_next_wake_ns(&devtools_recorder, u64(sdl3.GetTicksNS()))
				}
				continue
			}
			was_drawable_unavailable := primary_drawable_unavailable
			primary_drawable_unavailable = false
			if was_drawable_unavailable {
			if retained_effects.retry_pending { effect_retry_submission_pending = true }
				resume_motion_now_ns := u64(sdl3.GetTicksNS())
				resume_window_flags := sdl3.GetWindowFlags(window)
				resume_motion := native_motion_scheduler_advance(
					&motion_scheduler,
					rt,
					native_motion_window_renderable_for_window(window, resume_window_flags),
					resume_motion_now_ns,
					resume_window_flags,
					sdl3.GetWindowID(window),
					native_motion_window_native_minimized(window),
					timing.gpu_submissions,
					breadcrumbs,
				)
				if resume_motion.status != .Ok { fail("retained motion restore sampling failed") }
				native_motion_scheduler_sync_timing(&motion_scheduler, &timing, resume_motion.active_owners)
				if !rt.invalidated && alicorn.presentation_needs_frame(rt) {
					if native_motion_clock_set_current_time(rt) != .Ok {
						fail("primary retained-paint motion clock update after restore failed")
					}
					presentation_ui, ready := alicorn.begin_presentation_frame(rt)
					if ready { alicorn.end_presentation_frame(&presentation_ui) }
				}
				was_pending := application_submission_pending
				application_submission_pending = alicorn.frame_needs_submission(rt)
				if !was_pending && application_submission_pending { devtools_preview.gpu_submissions += 1 }
			}
			metrics.pixel_width = int(swap_w)
			metrics.pixel_height = int(swap_h)
			logical_to_pixel_x := f32(swap_w) / f32(metrics.logical_width)
			logical_to_pixel_y := f32(swap_h) / f32(metrics.window_logical_height)
			_ = alicorn.set_presentation_scale(rt, logical_to_pixel_x, logical_to_pixel_y)
			renderer_metrics_before := native_devtools_renderer_metrics_capture(text_renderer, surface_renderer, solid_renderer)
			hud_vertex_reserve := 0
			if devtools_hud.visible { hud_vertex_reserve = NATIVE_DEVTOOLS_HUD_RESERVE_VERTICES }
			content_inset_top := f32(0)
			if native_menu != nil { content_inset_top = native_menu.content_inset_top }
			if !draw_display_list(
				command, swapchain, swap_w, swap_h,
				text_renderer, surface_renderer, solid_renderer, rt.display[:],
				logical_to_pixel_x, logical_to_pixel_y,
				debug_bounds=debug_bounds,
				reserve_solid_vertices=hud_vertex_reserve,
				content_inset_top=content_inset_top,
				native_menu=native_menu,
				scratch_allocator=host_scratch.allocator,
				retained_effects=&retained_effects,
			) {
				_ = sdl3.CancelGPUCommandBuffer(command)
				native_retained_effects_abort(&retained_effects)
				fail("SDL application display-list draw failed")
			}
			application_encode_elapsed := u64(time.duration_nanoseconds(time.since(encode_start)))
			if application_submission_pending {
				timing.application_gpu_encode_ns += application_encode_elapsed
			} else if inspector_submission_pending {
				timing.inspector_encode_ns += application_encode_elapsed
			} else if native_chrome_submission_pending {
				timing.native_chrome_encode_ns += application_encode_elapsed
			} else {
				// A HUD-only wake redraws the swapchain's base scene too; attribute
				// those host-forced draw costs to DevTools, not app interaction.
				timing.devtools_hud_encode_ns += application_encode_elapsed
			}
			hud_encode_start := time.now()
			if !native_devtools_hud_render(
				&devtools_hud, solid_renderer, command, swapchain, swap_w, swap_h,
				f32(swap_w)/f32(metrics.logical_width), f32(swap_h)/f32(metrics.logical_height),
				&devtools_recorder, u64(sdl3.GetTicksNS()), devtools_preview,
				preview_valid=devtools_hud.visible,
				last_invalidation=rt.last_invalidation_reason,
			) {
				_ = sdl3.CancelGPUCommandBuffer(command)
				fail("Alicorn DevTools HUD draw failed")
			}
			if !application_submission_pending {
				native_devtools_renderer_metrics_restore(text_renderer, surface_renderer, solid_renderer, renderer_metrics_before)
			}
			hud_encode_elapsed := u64(time.duration_nanoseconds(time.since(hud_encode_start)))
			if devtools_hud.visible { timing.devtools_hud_encode_ns += hud_encode_elapsed }
			inspector_encode_start := time.now()
			if !native_inspector_render(inspector, surface_renderer, command, swapchain, swap_w, swap_h,
				logical_to_pixel_x, logical_to_pixel_y,
				content_inset_top=content_inset_top, scratch_allocator=host_scratch.allocator) {
				_ = sdl3.CancelGPUCommandBuffer(command)
				fail("Alicorn visual inspector draw failed")
			}
			if native_inspector_visible(inspector) {
				timing.inspector_encode_ns += u64(time.duration_nanoseconds(time.since(inspector_encode_start)))
			}
			total_encode_elapsed := u64(time.duration_nanoseconds(time.since(encode_start)))
			native_timing_accumulate(&timing.gpu_encode_ns, &timing.gpu_encode_max_ns, total_encode_elapsed)
			native_timing_add_sample(&timing.gpu_encode_samples, total_encode_elapsed)
			submit_start := time.now()
			fence := sdl3.SubmitGPUCommandBufferAndAcquireFence(command)
			submit_elapsed := u64(time.duration_nanoseconds(time.since(submit_start)))
			native_timing_accumulate(&timing.gpu_submit_ns, &timing.gpu_submit_max_ns, submit_elapsed)
			native_timing_add_sample(&timing.gpu_submit_samples, submit_elapsed)
			if fence == nil {
				fail("SDL application submission failed")
			}
			primary_presented_this_turn = application_submission_pending
			flight := Native_In_Flight{fence=fence}
			flight.serial = u64(submitted+1)
			append(&in_flight, flight)
			if application_submission_pending && timing.startup.first_application_submit_ns == 0 {
				// First successful GPU submission that consumes an application
				// frame, measured from the host startup origin. Fence completion,
				// scan-out and presentation completion are not observed here; this
				// is not time-to-first-visible-pixel.
				timing.startup.first_application_submit_ns = native_startup_elapsed_ns(startup_origin)
				// Keep the legacy field in sync so existing consumers see the same
				// startup-relative value rather than the old loop-relative one.
				timing.first_application_submit_ns = timing.startup.first_application_submit_ns
				if fallback_probe && !fallback_probe_done {
					fallback_probe_done = true
					probe_start := time.tick_now()
					probe_run, probe_ok := alicorn.text_run_build(
						&rt.text_engine,
						"日本語 🎉 →",
						16,
						allocator=context.allocator,
					)
					if probe_ok {
						fallback_probe_glyphs = len(probe_run.glyphs)
						for glyph in probe_run.glyphs {
							if glyph.font_source == .Fallback { fallback_probe_fallback_glyphs += 1 }
						}
						fallback_probe_unresolved =
							probe_run.font_generation & alicorn.TEXT_RUN_FALLBACK_GENERATION_MASK != 0
						alicorn.text_run_destroy(&probe_run)
					}
					fallback_probe_build_ns = u64(time.duration_nanoseconds(time.tick_since(probe_start)))
					fallback_probe_at_ns = native_startup_elapsed_ns(startup_origin)
				}
			}
			native_text_commit_submission(text_renderer)
			native_surface_commit_submission(surface_renderer)
			native_solid_commit_submission(solid_renderer)
			native_retained_effects_commit(&retained_effects, u64(submitted+1))
			if retained_effects.retry_pending && !primary_drawable_unavailable &&
			   native_motion_window_renderable_for_window(window, sdl3.GetWindowFlags(window)) {
				effect_retry_deadline_ns = native_retained_effect_retry_deadline_after(u64(sdl3.GetTicksNS()))
			} else {
				effect_retry_deadline_ns = 0
			}
			native_inspector_submission_succeeded(inspector)
			if native_inspector_visible(inspector) { timing.inspector_submissions += 1 }
			if application_submission_pending {
				alicorn.gpu_surface_frame_consumed(rt)
				// A retained frame remains pending until this successful submit
				// acknowledgement. A HUD-only redraw has no app revision to acknowledge.
				alicorn.frame_submission_succeeded(rt)
			}
			submitted += 1
			timing.gpu_submissions += 1
			last_primary_submit = time.tick_now()
			last_primary_submit_set = true
			if application_submission_pending {
				rt.stats.gpu_submits += 1
				native_note_input_submission(&text_events)
			}
			devtools_hud_redraw_pending = false
			if native_menu != nil { native_menu.chrome_redraw_pending = false }
			if len(in_flight) > max_in_flight { max_in_flight = len(in_flight) }
			// Refresh source submit/revision truth once after an app submit. The
			// resulting inspector-only submission never acknowledges the app,
			// so this follow-up converges and leaves an event-driven app asleep.
			if application_submission_pending {
				post_submit_summary := native_inspector_host_summary(&timing, rt, event_waits+wake_events, &motion_scheduler)
				native_inspector_update(inspector, rt, inspector.runtime.viewport, &post_submit_summary)
			}
		}
		native_secondary_windows_update(&secondary_windows)
		child_pending := secondary_windows.child != nil && native_secondary_window_has_work(&secondary_windows)
		child_ticks := secondary_windows.child != nil && secondary_windows.child.application.on_tick != nil
		if !child_pending && !native_application_has_pending_work(rt, suspend_hard_error=inspector.enabled) && !native_inspector_submission_pending(inspector) && !devtools_hud_redraw_pending &&
			!(native_menu != nil && native_menu.chrome_redraw_pending) {
			if application_instance.on_tick == nil && !child_ticks {
				// Event-driven apps wait for either input, a worker wake, or their
				// nearest scheduled deadline; there is no display-cadence tick.
				// A bounded smoke run adds its own final event-loop deadline.
				wait_for_event = true
			} else {
				sdl3.Delay(1)
			}
		}
		native_timing_add_frame(&timing, u64(time.duration_nanoseconds(time.since(frame_start))))
		scheduler_stats := scheduled_wake_read_stats(&scheduler_state)
		timing.frequent_wakes = scheduler_stats.frequent_wakes
		timing.opportunistic_wakes = scheduler_stats.opportunistic_wakes
		timing.scheduled_requests = scheduler_stats.scheduled
		timing.schedule_coalesces = scheduler_stats.coalesced
		timing.opportunistic_deferrals = scheduler_stats.opportunistic_deferrals
		timing.maximum_scheduled_lateness_ns = scheduler_stats.maximum_lateness_ns
		native_devtools_record_wake(&devtools_recorder, &devtools_cursor, rt, &timing, &text_events,
			devtools_cause, devtools_sample_time_ns, devtools_preview.host_wakes)
		if diagnostics.slow_frame_ns != 0 {
			if diag.slow_capture_observe(&slow_capture.state, &devtools_recorder, diagnostics.slow_frame_ns,
				u64(time.duration_nanoseconds(time.tick_since(work_start))), native_diagnostics_clock_now(), primary_presented_this_turn) {
				native_slow_export_start(&slow_capture, &diagnostics, &devtools_recorder)
			}
		}
		devtools_last_cause = {}
		devtools_hud_deadline_ns = 0
		if devtools_hud.visible {
			devtools_hud_deadline_ns = native_devtools_hud_next_wake_ns(&devtools_recorder, u64(sdl3.GetTicksNS()))
		}
		if native_write_diagnostics(&diagnostics, start, gpu_driver, metrics^, rt, text_renderer, surface_renderer, solid_renderer, &timing, &text_events, &devtools_recorder) {
			if timing.startup.first_diagnostics_ns == 0 {
				// Time from the startup origin to the first diagnostics bundle
				// being written, i.e. the historical post-submit marker.
				timing.startup.first_diagnostics_ns = native_startup_elapsed_ns(startup_origin)
			}
			windows_path := fmt.aprintf("%s/windows.json", diagnostics.last_capture_dir, allocator=context.allocator)
			defer delete(windows_path, context.allocator)
			if native_write_window_diagnostics(windows_path, window, metrics^, rt, native_menu, &secondary_windows) {
				fmt.println("alicorn_diagnostics", "windows", windows_path)
			} else {
				fmt.println("alicorn_diagnostics", "windows_failed", windows_path)
			}
			screenshot_path := fmt.aprintf("%s/screenshot.ppm", diagnostics.last_capture_dir, allocator=context.allocator)
			defer delete(screenshot_path, context.allocator)
			if native_capture_display_ppm(
				device, text_renderer, surface_renderer, solid_renderer, rt.display[:],
				sdl3.Uint32(metrics.pixel_width), sdl3.Uint32(metrics.pixel_height),
				f32(metrics.pixel_width) / f32(metrics.logical_width),
				f32(metrics.pixel_height) / f32(max(metrics.window_logical_height, 1)),
				screenshot_path,
				debug_bounds=debug_bounds,
				inspector=inspector,
				content_inset_top=native_menu.content_inset_top if native_menu != nil else 0,
				native_menu=native_menu,
				scratch_allocator=host_scratch.allocator,
			) {
				fmt.println("alicorn_diagnostics", "screenshot", screenshot_path)
			} else {
				fmt.println("alicorn_diagnostics", "screenshot_failed", screenshot_path)
			}
			if !native_capture_secondary_diagnostics(diagnostics.last_capture_dir, device, &secondary_windows, debug_bounds) {
				fmt.println("alicorn_diagnostics", "secondary_capture_failed", diagnostics.last_capture_dir)
			}
		}
	}

	native_live_resize_release(&live_resize_state)
	live_resize_state.active = false
	// Secondary workers and Runtime resources are retired before application-owned
	// shared state and the host-owned GPU device begin shutdown.
	if child := secondary_windows.child; child != nil {
		fmt.println(
			"secondary_window_shutdown_gpu_drain",
			"child_active", child.active,
			"primary_unretired_fences", len(in_flight),
			"device_wait", "SDL_WaitForGPUIdle",
		)
	}
	native_secondary_window_manager_destroy(&secondary_windows)
	native_accessibility_host_shutdown(&accessibility_host)
	if native_menu != nil { native_menu.inspector = nil }
	if !sdl3.WaitForGPUIdle(device) { fail("SDL application GPU idle wait failed") }
	native_retained_effects_destroy(&retained_effects, device_already_idle=true)
	native_dialog_bridge_shutdown(dialog_bridge)
	native_text_input_coordinator_relinquish(
		&text_input_coordinator, window, rt, &text_input_state, &application_instance,
		"application shutdown",
	)
	if application_instance.on_stop != nil {
		// Stop worker threads while the host-owned waker state is still alive.
		// The menu bridge keeps its storage alive through the callback, and the
		// waker is marked inactive immediately afterward.
		native_breadcrumb_event(breadcrumbs, "alicorn", "application.stop.begin")
		application_instance.on_stop(application_instance.state)
		native_breadcrumb_event(breadcrumbs, "alicorn", "application.stop.completed")
	}
	native_appearance_monitor_destroy(&appearance_monitor)
	scheduler_state.active = false
	for &pending in scheduler_state.pending { pending = false }
	wake_state.active = false
	host_wake_state.active = false
	if native_menu != nil { native_menu.host_waker = nil }
	for entry in in_flight {
		sdl3.ReleaseGPUFence(device, entry.fence)
		retired += 1
	}
	clear(&in_flight)
	native_breadcrumb_event(breadcrumbs, "alicorn", "session.ended")
	elapsed_ns := time.duration_nanoseconds(time.since(start))
	idle_after_last_submit_ns: u64 = 0
	if last_primary_submit_set {
		idle_ns := time.duration_nanoseconds(time.tick_diff(last_primary_submit, time.tick_now()))
		if idle_ns > 0 { idle_after_last_submit_ns = u64(idle_ns) }
	}
	deferred_font_faces := 0
	deferred_font_ns: u64 = 0
	deferred_font_max_ns: u64 = 0
	deferred_font_at_ns: u64 = 0
	if rt != nil {
		deferred_font_faces = rt.text_engine.system_fallback_faces
		deferred_font_ns = rt.text_engine.system_fallback_ns
		deferred_font_max_ns = rt.text_engine.system_fallback_max_ns
		deferred_font_at_ns = native_tick_elapsed_ns(startup_origin, rt.text_engine.system_fallback_fired_at)
	}
	deferred_font_before_first_submit :=
		deferred_font_at_ns > 0 &&
		timing.startup.first_application_submit_ns > 0 &&
		deferred_font_at_ns < timing.startup.first_application_submit_ns
	fmt.println(
		"SDL application PASS",
		"submissions", submitted,
		"primary_gpu_submissions", timing.gpu_submissions,
		"retired", retired,
		"max_frames_in_flight", max_in_flight,
		"wall_ns", elapsed_ns,
		"startup_origin_unix_ns", timing.startup.origin_unix_ns,
		"sdl_init_ns", timing.startup.sdl_init_ns,
		"window_create_ns", timing.startup.window_create_ns,
		"gpu_device_create_ns", timing.startup.gpu_device_create_ns,
		"gpu_claim_window_ns", timing.startup.gpu_claim_window_ns,
		"runtime_init_ns", timing.startup.runtime_init_ns,
		"host_loop_setup_ns", timing.startup.host_loop_setup_ns,
		"app_init_ns", timing.startup.app_init_ns,
		"app_init_requested_bytes", timing.startup.app_init_requested_bytes,
		"fonts_ns", timing.startup.fonts_ns,
		"fonts_requested_bytes", timing.startup.fonts_requested_bytes,
		"renderers_make_ns", timing.startup.renderers_make_ns,
		"text_renderer_make_ns", timing.startup.text_renderer_make_ns,
		"chrome_text_make_ns", timing.startup.chrome_text_make_ns,
		"surface_renderer_make_ns", timing.startup.surface_renderer_make_ns,
		"solid_renderer_make_ns", timing.startup.solid_renderer_make_ns,
		"build_initial_ns", timing.startup.build_initial_ns,
		"window_shown_ns", timing.startup.window_shown_ns,
		"first_input_ready_ns", timing.startup.first_input_ready_ns,
		"first_diagnostics_ns", timing.startup.first_diagnostics_ns,
		"deferred_system_font_faces", deferred_font_faces,
		// Eager loading on macOS and Linux also installs the resolver, so the
		// request decides which path this launch took.
		"deferred_system_fonts_enabled", int(!eager_system_fonts && rt != nil && rt.text_engine.system_fallback_armed),
		"deferred_system_font_ns", deferred_font_ns,
		"deferred_system_font_max_ns", deferred_font_max_ns,
		"deferred_system_font_at_ns", deferred_font_at_ns,
		"deferred_system_font_before_first_submit", int(deferred_font_before_first_submit),
		"fallback_probe_build_ns", fallback_probe_build_ns,
		"fallback_probe_at_ns", fallback_probe_at_ns,
		"fallback_probe_glyphs", fallback_probe_glyphs,
		"fallback_probe_fallback_glyphs", fallback_probe_fallback_glyphs,
		"fallback_probe_unresolved", int(fallback_probe_unresolved),
		"runtime_persistent_requested_live_bytes", runtime_live_bytes(rt),
		"idle_after_last_submit_ns", idle_after_last_submit_ns,
		"smoke_hold_ns", smoke_hold_ns,
		"application_build_samples", len(timing.build_samples),
		"application_build_p50_ns", native_timing_percentile(timing.build_samples[:], 0.50),
		"application_build_p95_ns", native_timing_percentile(timing.build_samples[:], 0.95),
		"application_build_p99_ns", native_timing_percentile(timing.build_samples[:], 0.99),
		"renderer_encode_ns_p50", native_timing_percentile(timing.gpu_encode_samples[:], 0.50),
		"renderer_encode_ns_p95", native_timing_percentile(timing.gpu_encode_samples[:], 0.95),
		"renderer_encode_ns_p99", native_timing_percentile(timing.gpu_encode_samples[:], 0.99),
		"queue_submit_ns_p50", native_timing_percentile(timing.gpu_submit_samples[:], 0.50),
		"queue_submit_ns_p95", native_timing_percentile(timing.gpu_submit_samples[:], 0.95),
		"queue_submit_ns_p99", native_timing_percentile(timing.gpu_submit_samples[:], 0.99),
		"motion_samples", timing.motion_samples,
		"motion_timer_wakes", timing.motion_timer_wakes,
		"motion_restore_samples", timing.motion_restore_samples,
		"motion_hidden_active_observations", timing.motion_hidden_active_observations,
		"motion_missed_intervals", timing.motion_missed_intervals,
		"motion_max_lateness_ns", timing.motion_max_lateness_ns,
		"motion_lateness_samples", motion_scheduler.stats.lateness_count,
		"motion_lateness_p50_ns", native_motion_lateness_percentile(&motion_scheduler, 0.50),
		"motion_lateness_p95_ns", native_motion_lateness_percentile(&motion_scheduler, 0.95),
		"motion_lateness_p99_ns", native_motion_lateness_percentile(&motion_scheduler, 0.99),
		"live_resize_expose_events", live_resize_state.core.counters.expose_events,
		"live_resize_motion_samples", live_resize_state.live_resize_motion_samples,
		"live_resize_gpu_submissions", live_resize_state.live_resize_gpu_submissions,
		"windows_move_enter_messages", live_resize_state.core.counters.move_enter_messages,
		"windows_move_exit_messages", live_resize_state.core.counters.move_exit_messages,
		"windows_move_timer_wakes", live_resize_state.core.counters.move_timer_wakes,
		"windows_move_position_messages", live_resize_state.core.counters.move_position_messages,
		"windows_move_position_changed_messages", live_resize_state.core.counters.move_position_changed_messages,
		"windows_move_redraws", live_resize_state.core.counters.move_redraws,
		"windows_move_motion_samples", live_resize_state.windows_move_motion_samples,
		"windows_move_gpu_submissions", live_resize_state.windows_move_gpu_submissions,
		"windows_move_primary_motion_samples", live_resize_state.windows_move_primary_motion_samples,
		"windows_move_primary_gpu_submissions", live_resize_state.windows_move_primary_gpu_submissions,
		"windows_move_secondary_motion_samples", live_resize_state.windows_move_secondary_motion_samples,
		"windows_move_secondary_gpu_submissions", live_resize_state.windows_move_secondary_gpu_submissions,
		"logical_resize_events", logical_resize_events,
		"pixel_resize_events", pixel_resize_events,
		"scale_events", scale_events,
		"text_input_events", text_input_events,
		"composition_events", composition_events,
		"text_change_dispatches", text_events.text_change_dispatches,
		"text_changes", text_events.text_changes,
		"text_edit_key_events", text_events.text_edit_key_events,
		"text_navigation_key_events", text_events.text_navigation_key_events,
		"text_selection_key_events", text_events.text_selection_key_events,
		"text_word_key_events", text_events.text_word_key_events,
		"events_per_pump_max", text_events.events_per_pump_max,
		"oldest_event_age_max_ns", text_events.oldest_event_age_max_ns,
		"input_to_submit_p95_ns", native_timing_percentile(text_events.input_to_submit_samples[:], 0.95),
		"input_to_submit_max_ns", text_events.input_to_submit_max_ns,
		"text_mesh_rebuilds", text_renderer.mesh_rebuilds,
		"text_mesh_cache_hits", text_renderer.mesh_cache_hits,
		"text_fingerprint_ns", text_renderer.fingerprint_ns,
		"text_fingerprint_bytes", text_renderer.fingerprint_bytes,
		"text_mesh_rebuild_ns", text_renderer.mesh_rebuild_ns,
		"text_vertex_uploads", text_renderer.vertex_uploads,
		"frame_p95_ns", native_timing_percentile(timing.frame_samples[:], 0.95),
		"gpu_encode_ns", timing.gpu_encode_ns,
		"inspector_encode_ns", timing.inspector_encode_ns,
		"inspector_submissions", timing.inspector_submissions,
		"gpu_submit_ns", timing.gpu_submit_ns,
		"fence_wait_ns", timing.fence_wait_ns,
		"application_tick_max_ns", timing.application_tick_max_ns,
		"first_application_submit_ns", timing.first_application_submit_ns,
		"application_build_ns", timing.application_build_ns,
		"application_build_max_ns", timing.application_build_max_ns,
		"application_stabilization_rebuilds", timing.application_stabilization_rebuilds,
		"application_stabilization_limit_hits", timing.application_stabilization_limit_hits,
		"event_waits", event_waits, "event_wait_event_returns", event_wait_event_returns,
		"event_wait_timeouts", event_wait_timeouts, "event_wait_timeout_zero_ms", event_wait_timeout_zero_ms,
		"event_wait_timeout_one_ms", event_wait_timeout_one_ms,
		"event_wait_timeout_two_plus_ms", event_wait_timeout_two_plus_ms,
		"event_wait_indefinite", event_wait_indefinite,
		"event_wait_elapsed_ns", event_wait_elapsed_ns,
		"event_wait_elapsed_max_ns", event_wait_elapsed_max_ns,
		"event_wait_elapsed_under_100us", event_wait_elapsed_under_100us,
		"event_wait_elapsed_under_500us", event_wait_elapsed_under_500us,
		"event_wait_elapsed_under_1ms", event_wait_elapsed_under_1ms,
		"wait_deadline_none", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.None)],
		"wait_deadline_swapchain_retry", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Swapchain_Retry)],
		"wait_deadline_primary_tick", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Primary_Tick)],
		"wait_deadline_primary_motion", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Primary_Motion)],
		"wait_deadline_drag_autoscroll", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Drag_Autoscroll)],
		"wait_deadline_tooltip", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Tooltip)],
		"wait_deadline_notice", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Notice)],
		"wait_deadline_application_scheduled", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Application_Scheduled)],
		"wait_deadline_devtools_hud", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Devtools_Hud)],
		"wait_deadline_child_motion", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Child_Motion)],
		"wait_deadline_child_tick", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Child_Tick)],
		"wait_deadline_child_scheduled", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Child_Scheduled)],
		"wait_deadline_child_tooltip", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Child_Tooltip)],
		"wait_deadline_child_notice", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Child_Notice)],
		"wait_deadline_smoke_exit", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Smoke_Exit)],
		"wait_deadline_validation_exit", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Validation_Exit)],
		"wait_deadline_capture_after", event_wait_deadline_sources[int(Native_Event_Wait_Deadline_Source.Capture_After)],
		"application_wake_events", wake_events,
		"native_host_wake_events", timing.native_host_wake_events,
		"native_chrome_encode_ns", timing.native_chrome_encode_ns,
		"gpu_encode_max_ns", timing.gpu_encode_max_ns,
		"fence_wait_max_ns", timing.fence_wait_max_ns,
		// Retained renderer work. Solid has no mesh fingerprint or transform
		// buffer on the SDL_GPU reference path, so its batches and vertex
		// uploads are the comparable rebuild/upload signal; zero transform
		// and byte counters are not reported for it.
		"solid_batches", solid_renderer.batches,
		"solid_vertex_uploads", solid_renderer.vertices_uploaded,
		"solid_vertex_upload_bytes", solid_renderer.vertex_upload_bytes,
		// Solid-stream attribution from issue #104 phase A. The SDL_GPU
		// reference path rebuilds the whole solid stream on every presented
		// frame; these counters separate visibility resolution, vertex
		// expansion, draw-call count, and buffer-growth stalls.
		"solid_build_calls", solid_renderer.build_calls,
		"solid_build_ns", solid_renderer.build_ns,
		"solid_build_p50_ns", native_timing_percentile(solid_renderer.build_samples[:solid_renderer.build_sample_count], 0.50),
		"solid_build_p95_ns", native_timing_percentile(solid_renderer.build_samples[:solid_renderer.build_sample_count], 0.95),
		"solid_build_p99_ns", native_timing_percentile(solid_renderer.build_samples[:solid_renderer.build_sample_count], 0.99),
		"solid_visibility_ns", solid_renderer.visibility_ns,
		"solid_expand_ns", solid_renderer.expand_ns,
		"solid_draw_calls", solid_renderer.draw_calls,
		"solid_commands_considered", solid_renderer.commands_considered,
		"solid_commands_visible", solid_renderer.commands_visible,
		"solid_vertex_capacity", solid_renderer.vertex_capacity,
		"solid_vertex_capacity_peak", solid_renderer.capacity.peak_capacity,
		"solid_vertex_growth_events", solid_renderer.capacity.growth_events,
		"solid_vertex_growth_ns", solid_renderer.capacity.growth_ns,
		"solid_device_idle_waits", solid_renderer.capacity.idle_waits,
		"solid_device_idle_ns", solid_renderer.capacity.idle_wait_ns,
		"text_vertex_capacity_peak", text_renderer.capacity.peak_capacity,
		"text_vertex_growth_events", text_renderer.capacity.growth_events,
		"text_vertex_growth_ns", text_renderer.capacity.growth_ns,
		"text_device_idle_waits", text_renderer.capacity.idle_waits,
		"text_device_idle_ns", text_renderer.capacity.idle_wait_ns,
		"icon_vertex_capacity_peak", solid_renderer.icons.capacity.peak_capacity,
		"icon_vertex_growth_events", solid_renderer.icons.capacity.growth_events,
		"icon_vertex_growth_ns", solid_renderer.icons.capacity.growth_ns,
		"icon_device_idle_waits", solid_renderer.icons.capacity.idle_waits,
		"icon_device_idle_ns", solid_renderer.icons.capacity.idle_wait_ns,
		"image_vertex_capacity_peak", solid_renderer.images.capacity.peak_capacity,
		"image_vertex_growth_events", solid_renderer.images.capacity.growth_events,
		"image_vertex_growth_ns", solid_renderer.images.capacity.growth_ns,
		"image_device_idle_waits", solid_renderer.images.capacity.idle_waits,
		"image_device_idle_ns", solid_renderer.images.capacity.idle_wait_ns,
		"text_vertex_upload_bytes", text_renderer.vertex_upload_bytes,
		"text_atlas_uploads", text_renderer.atlas_uploads,
		"text_atlas_upload_bytes", text_renderer.atlas_upload_bytes,
		"icon_mesh_rebuilds", solid_renderer.icons.mesh_rebuilds,
		"icon_mesh_cache_hits", solid_renderer.icons.mesh_cache_hits,
		"icon_vertex_uploads", solid_renderer.icons.vertices_uploaded,
		"icon_vertex_upload_bytes", solid_renderer.icons.vertex_upload_bytes,
		"icon_atlas_uploads", solid_renderer.icons.atlas_uploads,
		"icon_atlas_upload_bytes", solid_renderer.icons.atlas_upload_bytes,
		"image_vertex_uploads", solid_renderer.images.vertices_uploaded,
		"image_vertex_upload_bytes", solid_renderer.images.vertex_upload_bytes,
		"surface_vertex_uploads", surface_renderer.vertex_uploads,
		"surface_vertex_upload_bytes", surface_renderer.vertex_upload_bytes,
		"surface_encodes", surface_renderer.encodes,
		"application_stabilization_rebuilds", timing.application_stabilization_rebuilds,
		"application_stabilization_limit_hits", timing.application_stabilization_limit_hits,
	)
	// Host-declared eager resource budget plus the runtime's requested-byte
	// counters at exit. This is a separate line so the PASS schema stays stable.
	native_print_startup_attribution(rt)
}
