#+build !js

package sdl3_host

import alicorn "alicorn:runtime"
import presentation_host "alicorn:host/presentation"
import caret_blink_host "alicorn:host/caret_blink"
import sdl3_clipboard "alicorn:host/sdl3/clipboard"
import sdl3_cursor "alicorn:host/sdl3/cursor"
import sdl3_dialogs "alicorn:host/sdl3/dialogs"
import sdl3_file_drag "alicorn:host/sdl3/file_drag"
import host_menus "alicorn:host/menus"
import sdl_appearance "alicorn:host/sdl3/appearance"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:time"
import "vendor:sdl3"
import "vendor:wgpu"
import sdl_accessibility "alicorn:host/sdl3/accessibility"

SDL3_WebGPU_Application_Result :: enum {
	Ok,
	Invalid_Input,
	Window_Failure,
	Runtime_Failure,
	Presenter_Failure,
}

SDL3_WebGPU_Application_Event_Result :: enum {
	Ignored,
	Handled,
	Wake,
	Close_Requested,
	// Close_Deferred means the application returned Defer from on_close_requested.
	// The surface stays alive and the application closes later through its quit
	// service.
	Close_Deferred,
	Failure,
}

SDL3_WebGPU_Application_Step :: struct {
	status: alicorn.Hosted_Runtime_Status,
	presentation: presentation_host.Hosted_Surface_Result,
	has_more_work: bool,
	next_wake_ns: u64,
	// Live-frame instrumentation. timing is the presenter's sample for the
	// frame this step presented (valid when has_timing). post_present_ns is the
	// host-owned work this step performed after the presentation call (text
	// input sync and accessibility projection), which the presenter sample
	// cannot see. Read-only seams; they never affect frame policy.
	timing:          presentation_host.Hosted_Surface_Timing_Sample,
	has_timing:      bool,
	post_present_ns: u64,
}

SDL3_WebGPU_Text_Input_State :: struct {
	active: bool,
	owner: alicorn.Node_ID,
	composition_owner: alicorn.Node_ID,
	window_focused: bool,
	last_area: alicorn.Text_Input_Area,
	last_area_valid: bool,
	content_inset_top: f32,
}

// SDL3_WebGPU_Application joins an SDL-owned window/event identity, one
// Hosted_Runtime, and the shared WebGPU surface presenter. Adapter, device,
// queue, and surface creation remain the embedding host's responsibility.
// Methods run on the SDL owner thread. The owner must keep this value and the
// borrowed WGPU objects alive until destroy returns true.
SDL3_WebGPU_Application :: struct {
	hosted: alicorn.Hosted_Runtime,
	presenter: presentation_host.Hosted_Surface_Presenter,
	dialog_bridge: ^sdl3_dialogs.Native_Dialog_Bridge,
	menu_service: host_menus.Menu_Service,
	menu_adapter: host_menus.Native_Menu_Adapter,
	accessibility_host: sdl_accessibility.Native_Accessibility_Host,
	host_waker: sdl_accessibility.Native_Host_Event_Waker,
	// appearance_monitor shares alicorn:host/sdl3/appearance with the
	// reference SDL_GPU host. Its notifications post this application's wake
	// event; the event loop rereads the snapshot and updates Hosted_Runtime.
	appearance_monitor: sdl_appearance.Monitor,
	window: ^sdl3.Window,
	window_id: sdl3.WindowID,
	wake_event_type: sdl3.EventType,
	pointer_buttons: Pointer_Button_State,
	modifiers: sdl3.Keymod,
	text_input: SDL3_WebGPU_Text_Input_State,
	// dpi_scale is the application-facing display/text scale (SDL's
	// GetWindowDisplayScale), matching the reference SDL_GPU host's build
	// callback. It is not necessarily the drawable-to-logical ratio:
	// pixel_density carries that ratio and presentation derives its own
	// independent X/Y scales from the drawable and window metrics.
	dpi_scale: f32,
	pixel_density: f32,
	display_scale: f32,
	clear_color: wgpu.Color,
	last_logical_width, last_logical_height: int,
	last_pixel_width, last_pixel_height: int,
	next_wake_ns: u64,
	visible: bool,
	// occluded records that SDL reported the window fully occluded. macOS sends
	// occlusion/exposure instead of a minimize/restore pair when a window leaves
	// and re-enters the visible set, so reactivation must republish the retained
	// display even when no shown/restored event arrives.
	occluded: bool,
	initialized: bool,
	// Set when a failed init had already started the application's callbacks,
	// so on_stop has run for it.
	callbacks_started: bool,
	cursor: sdl3_cursor.State,
	accessibility_ready: bool,
	presenter_device_lost: bool,
	chrome_redraw_pending: bool,
	// diagnostics_secondary marks a secondary window that only forwards a
	// capture request and records pointer samples into the secondary timeline.
	// The primary window owns the HUD, bounds overlay and main recorder.
	diagnostics_secondary: bool,
	// step_in_progress serializes ordinary and modal-loop presentation. A
	// Windows modal move loop can dispatch a live-resize tick from inside a GPU
	// call that pumps messages; that nested tick must not start a second
	// description while the outer one is running.
	step_in_progress: bool,
	// bindings is the application's borrowed Binding_Table, re-applied when a
	// rebind request reaches the next safe point.
	bindings: alicorn.Binding_Table,
	rebind_pending: bool,
	diagnostics: ^SDL3_Diagnostics,
	// Last resize adoption attribution. resize_total_ns is the whole
	// sdl3_webgpu_application_resize call; the parts split window measurement,
	// visibility reconciliation, presenter resize/configure and chrome sync so a
	// live-resize outlier can be assigned to a stage instead of the aggregate
	// adopt_ns. Read-only instrumentation for the per-frame trace seam.
	resize_total_ns:          u64,
	resize_metrics_ns:        u64,
	resize_visibility_ns:     u64,
	resize_presenter_ns:      u64,
	resize_configure_ns:      u64,
	resize_sync_chrome_ns:    u64,
}

@(private)
sdl3_webgpu_application_now :: proc(_data: rawptr) -> u64 {
	return u64(sdl3.GetTicksNS())
}

@(private)
sdl3_webgpu_application_elapsed_since :: proc(start: time.Tick) -> u64 {
	ns := time.duration_nanoseconds(time.tick_diff(start, time.tick_now()))
	if ns <= 0 { return 0 }
	return u64(ns)
}

@(private)
sdl3_webgpu_application_post_wake :: proc(data: rawptr) -> bool {
	application := cast(^SDL3_WebGPU_Application)data
	if application == nil || !application.initialized || application.wake_event_type == {} { return false }
	event := sdl3.Event{type=application.wake_event_type}
	return sdl3.PushEvent(&event)
}

@(private)
sdl3_webgpu_application_wake :: proc(data: rawptr) {
	_ = sdl3_webgpu_application_post_wake(data)
}

@(private)
sdl3_webgpu_application_dialog_wake :: proc(data: rawptr) {
	_ = sdl3_webgpu_application_post_wake(data)
}

@(private)
sdl3_webgpu_application_appearance_wake :: proc(data: rawptr) -> bool {
	return sdl3_webgpu_application_post_wake(data)
}

@(private)
sdl3_webgpu_application_dialog_callback :: proc(
	data: rawptr,
	_rt: ^alicorn.Runtime,
	result: ^alicorn.File_Dialog_Result,
) {
	application := cast(^SDL3_WebGPU_Application)data
	if application == nil || !application.initialized { return }
	_ = alicorn.hosted_runtime_dialog(&application.hosted, result)
}

@(private)
sdl3_webgpu_application_menu_command :: proc(
	data: rawptr,
	_rt: ^alicorn.Runtime,
	command: alicorn.Action_ID,
) {
	application := cast(^SDL3_WebGPU_Application)data
	if application == nil || !application.initialized { return }
	_ = alicorn.hosted_runtime_menu_command(&application.hosted, command)
}

@(private)
sdl3_webgpu_application_chrome_redraw :: proc(data: rawptr) {
	application := cast(^SDL3_WebGPU_Application)data
	if application == nil || !application.initialized { return }
	application.chrome_redraw_pending = true
	if application.hosted.state != nil {
		_ = alicorn.hosted_runtime_request_presentation(&application.hosted, "host chrome paint changed")
	}
	_ = sdl3_webgpu_application_post_wake(application)
}

@(private)
sdl3_webgpu_application_chrome_paint :: proc(
	data: rawptr,
	_rt: ^alicorn.Runtime,
	width, height: f32,
	allocator: mem.Allocator,
) -> []alicorn.Paint_Command {
	application := cast(^SDL3_WebGPU_Application)data
	if application == nil || !application.initialized { return nil }
	return host_menus.native_menu_adapter_chrome_paint(
		&application.menu_adapter, width, height, allocator,
	)
}

@(private)
sdl3_webgpu_application_sync_chrome :: proc(
	application: ^SDL3_WebGPU_Application,
	allow_style_mask_change := true,
) {
	if application == nil || !application.initialized { return }
	host_menus.native_menu_adapter_set_high_contrast(
		&application.menu_adapter,
		application.appearance_monitor.snapshot.preferences.increased_contrast,
		request_redraw=false,
	)
	host_menus.native_menu_adapter_sync_chrome(&application.menu_adapter, allow_style_mask_change)
}

// sdl3_webgpu_application_pre_present refreshes host chrome after the Runtime
// description and before frame encoding, matching the native host's ordering.
@(private)
sdl3_webgpu_application_pre_present :: proc(data: rawptr) {
	application := cast(^SDL3_WebGPU_Application)data
	if application == nil || !application.initialized { return }
	sdl3_webgpu_application_sync_chrome(application)
	application.chrome_redraw_pending = false
	if !sdl3_webgpu_application_sync_text_input(application) {
		// A failed platform text-area update must not corrupt presentation;
		// the next focus sync retries it.
	}
}

@(private)
sdl3_webgpu_application_content_inset :: proc(application: ^SDL3_WebGPU_Application) -> f32 {
	if application == nil || application.hosted.state == nil { return 0 }
	inset, status := alicorn.hosted_runtime_content_inset(&application.hosted)
	if status != .Ok { return 0 }
	return inset
}

// sdl3_webgpu_application_dispatch_menus delivers commands queued by native
// menu callbacks on the owner thread. Call it at an event-loop safe point after
// handling input, mirroring the SDL_GPU host's pending-menu dispatch.
sdl3_webgpu_application_dispatch_menus :: proc(application: ^SDL3_WebGPU_Application) {
	if application == nil || !application.initialized { return }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return }
	for {
		command, found := host_menus.native_menu_adapter_take_pending(&application.menu_adapter)
		if !found { break }
		_ = host_menus.menu_service_dispatch_command(&application.menu_service, rt, command)
	}
	// A menu refresh requested by input, description, or the menu commands
	// above is applied here. The run loop calls this after every frame and
	// before it next blocks, so no refresh waits for unrelated input.
	_ = sdl3_webgpu_application_apply_rebind(application)
}

// sdl3_webgpu_application_request_rebind resets the hosted binding resolver
// immediately, so a key transition later in the same event batch can never
// complete a chord armed under the old table, and defers only the native menu
// refresh to the next safe point.
@(private)
sdl3_webgpu_application_request_rebind :: proc(data: rawptr) {
	application := cast(^SDL3_WebGPU_Application)data
	if application == nil { return }
	if application.hosted.state != nil {
		_ = alicorn.hosted_runtime_bindings_update(&application.hosted, application.bindings)
	}
	application.rebind_pending = true
}

// sdl3_webgpu_application_apply_rebind refreshes native menu accelerators for
// one pending rebind request from the borrowed descriptions.
sdl3_webgpu_application_apply_rebind :: proc(application: ^SDL3_WebGPU_Application) -> bool {
	if application == nil || !application.initialized || !application.rebind_pending { return false }
	application.rebind_pending = false
	if application.menu_adapter.platform_data != nil &&
	   !host_menus.native_menu_adapter_refresh_accelerators(&application.menu_adapter) {
		fmt.println("menus", "native accelerator refresh after rebind was incomplete")
	}
	return true
}

// sdl3_webgpu_application_dispatch_dialogs delivers completed native dialogs on
// the owner thread. Call it at an event-loop safe point after handling input.
sdl3_webgpu_application_dispatch_dialogs :: proc(application: ^SDL3_WebGPU_Application) {
	if application == nil || !application.initialized || application.dialog_bridge == nil { return }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return }
	sdl3_dialogs.native_dialog_dispatch(
		application.dialog_bridge,
		sdl3_webgpu_application_dialog_callback,
		rawptr(application),
		rt,
	)
}

@(private)
sdl3_webgpu_application_window_metrics :: proc(
	window: ^sdl3.Window,
) -> (logical_width, logical_height, pixel_width, pixel_height: int, ok: bool) {
	if window == nil { return }
	logical_w, logical_h: i32
	pixel_w, pixel_h: i32
	if !sdl3.GetWindowSize(window, &logical_w, &logical_h) ||
	   !sdl3.GetWindowSizeInPixels(window, &pixel_w, &pixel_h) {
		return
	}
	if logical_w < 0 || logical_h < 0 || pixel_w < 0 || pixel_h < 0 { return }
	return int(logical_w), int(logical_h), int(pixel_w), int(pixel_h), true
}

// sdl3_webgpu_application_window_scales reads the two SDL scale inputs
// separately. pixel_density is the framebuffer-pixels-to-window-points ratio
// used for presentation; display_scale is the monitor's content scale and is
// what the application description receives, matching native/sdl_gpu's
// Application.build contract. A platform that reports zero falls back to the
// drawable ratio so a suspended or not-yet-shown window still has a coherent
// scale.
sdl3_webgpu_application_window_scales :: proc(
	window: ^sdl3.Window,
	logical_width, pixel_width: int,
) -> (pixel_density, display_scale: f32) {
	if window != nil {
		pixel_density = sdl3.GetWindowPixelDensity(window)
		display_scale = sdl3.GetWindowDisplayScale(window)
	}
	if !(pixel_density > 0) || math.is_nan(pixel_density) || math.is_inf(pixel_density) {
		pixel_density = 1
		if logical_width > 0 && pixel_width > 0 {
			pixel_density = f32(pixel_width)/f32(logical_width)
		}
	}
	if !(display_scale > 0) || math.is_nan(display_scale) || math.is_inf(display_scale) {
		display_scale = pixel_density
	}
	return
}

// Call before creating an SDL window when using the native WebGPU host.
// AccessKit's Windows and macOS adapters install platform window integration
// that must be prepared before the window is first shown or focused.
sdl3_webgpu_prepare_accessibility_platform :: proc() -> bool {
	return sdl_accessibility.native_accessibility_prepare_platform()
}

@(private)
sdl3_webgpu_application_accessibility_collect_counters :: proc(
	application: ^SDL3_WebGPU_Application,
	rt: ^alicorn.Runtime,
) {
	if application == nil || rt == nil || !application.accessibility_ready { return }
	counters := sdl_accessibility.native_accessibility_take_counters(&application.accessibility_host)
	rt.stats.accessibility_activation_wakes += counters.activation_wakes
	rt.stats.accessibility_updates_submitted += counters.updates_submitted
	rt.stats.accessibility_requests_received += counters.actions_received
	rt.stats.accessibility_requests_dropped += counters.actions_dropped
}

@(private)
sdl3_webgpu_application_accessibility_sync :: proc(
	application: ^SDL3_WebGPU_Application,
	rt: ^alicorn.Runtime,
) {
	if application == nil || rt == nil || !application.accessibility_ready { return }
	lw, lh, pw, ph, ok := sdl3_webgpu_application_window_metrics(application.window)
	if !ok || lw <= 0 || lh <= 0 || pw <= 0 || ph <= 0 { return }
	sdl_accessibility.native_accessibility_sync(
		&application.accessibility_host,
		rt,
		sdl3_webgpu_application_content_inset(application),
		f32(pw)/f32(lw),
		f32(ph)/f32(lh),
	)
	sdl3_webgpu_application_accessibility_collect_counters(application, rt)
}

@(private)
sdl3_webgpu_application_accessibility_drain_actions :: proc(
	application: ^SDL3_WebGPU_Application,
	rt: ^alicorn.Runtime,
) {
	if application == nil || rt == nil || !application.accessibility_ready { return }
	sdl_accessibility.native_accessibility_drain_actions(&application.accessibility_host, rt)
	sdl3_webgpu_application_accessibility_collect_counters(application, rt)
}

// The SDL wake event is shared by application workers and the AccessKit adapter.
// Actions drain first so one on_wake call serves a worker result and any
// application-owned semantic request that arrive in the same turn.
@(private)
sdl3_webgpu_application_handle_wake :: proc(application: ^SDL3_WebGPU_Application) -> alicorn.Hosted_Runtime_Status {
	// Apply a pending native appearance notification before application wake
	// callbacks run beside the reference SDL_GPU host's event-loop ordering.
	_ = sdl3_webgpu_application_refresh_appearance(application)
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return status }
	sdl3_webgpu_application_accessibility_drain_actions(application, rt)
	if status = alicorn.hosted_runtime_deliver_wake(&application.hosted); status != .Ok { return status }
	return alicorn.hosted_runtime_deliver_semantic_requests(&application.hosted)
}

// Initialize around an SDL window and WebGPU surface created by the caller.
// The host callback is replaced with an SDL user event so worker and queue
// completion wakes enter the normal event loop without polling.
sdl3_webgpu_application_init :: proc(
	application: ^SDL3_WebGPU_Application,
	hosted_config: alicorn.Hosted_Runtime_Config,
	window: ^sdl3.Window,
	surface: wgpu.Surface,
	device: wgpu.Device,
	queue: wgpu.Queue,
	configuration: wgpu.SurfaceConfiguration,
	clear_color: wgpu.Color = {0.04, 0.06, 0.08, 1},
) -> SDL3_WebGPU_Application_Result {
	if application == nil || application.initialized || hosted_config.render == nil ||
	   window == nil || surface == nil || device == nil || queue == nil ||
	   configuration.format == .Undefined || configuration.width == 0 || configuration.height == 0 {
		return .Invalid_Input
	}
	logical_width, logical_height, pixel_width, pixel_height, metrics_ok := sdl3_webgpu_application_window_metrics(window)
	if !metrics_ok || logical_width == 0 || logical_height == 0 || pixel_width == 0 || pixel_height == 0 {
		return .Window_Failure
	}
	if valid, reason := host_menus.menu_chrome_config_validate(
		hosted_config.window_decorations,
		hosted_config.window_chrome_height,
		hosted_config.window_chrome_metrics,
		hosted_config.window_chrome_layout,
	); !valid {
		fmt.eprintln("[alicorn-webgpu] invalid window chrome configuration:", reason)
		return .Invalid_Input
	}
	pixel_density, display_scale := sdl3_webgpu_application_window_scales(window, logical_width, pixel_width)
	wake_event := sdl3.EventType(sdl3.RegisterEvents(1))
	if wake_event == {} { return .Window_Failure }
	application^ = SDL3_WebGPU_Application{
		window=window,
		window_id=sdl3.GetWindowID(window),
		wake_event_type=wake_event,
		modifiers=sdl3.GetModState(),
		text_input=SDL3_WebGPU_Text_Input_State{
			window_focused=sdl3.GetKeyboardFocus() == window,
		},
		dpi_scale=display_scale,
		pixel_density=pixel_density,
		display_scale=display_scale,
		clear_color=clear_color,
		last_logical_width=logical_width,
		last_logical_height=logical_height,
		last_pixel_width=pixel_width,
		last_pixel_height=pixel_height,
		visible=true,
		initialized=true,
	}
	if application.window_id == 0 { application^ = {}; return .Window_Failure }
	application.dialog_bridge = sdl3_dialogs.native_dialog_bridge_make(
		window,
		sdl3_dialogs.Dialog_Waker{
			data=rawptr(application),
			wake=sdl3_webgpu_application_dialog_wake,
		},
	)
	if application.dialog_bridge == nil { application^ = {}; return .Window_Failure }
	menu_command: host_menus.Menu_Command_Proc
	if hosted_config.on_menu_command != nil {
		// Accelerators must not be consumed when the application installed no
		// command callback; this matches the SDL_GPU host's try-shortcut gate.
		menu_command = sdl3_webgpu_application_menu_command
	}
	host_menus.menu_service_init(
		&application.menu_service,
		hosted_config.menus,
		hosted_config.menu_presentation,
		rawptr(application),
		menu_command,
	)
	chrome_config := host_menus.Menu_Chrome_Config{
		decorations=hosted_config.window_decorations,
		title=string(sdl3.GetWindowTitle(window)),
		chrome_height=hosted_config.window_chrome_height,
		menu_presentation=hosted_config.menu_presentation,
		metrics=hosted_config.window_chrome_metrics,
		layout=hosted_config.window_chrome_layout,
		appearance=hosted_config.window_chrome_appearance,
		callback_state=hosted_config.state,
		request_redraw=sdl3_webgpu_application_chrome_redraw,
		request_redraw_data=rawptr(application),
	}
	if !host_menus.native_menu_adapter_prepare(
		&application.menu_adapter, window, &application.menu_service, chrome_config,
	) {
		host_menus.native_menu_adapter_destroy(&application.menu_adapter)
		sdl3_dialogs.native_dialog_bridge_release(application.dialog_bridge)
		application^ = {}
		return .Runtime_Failure
	}
	// Attaching a Win32 menu bar changes the client area. Re-read metrics so the
	// initial retained viewport matches the post-menu geometry.
	if measured_width, measured_height, measured_pixel_width, measured_pixel_height, measured_ok :=
	   sdl3_webgpu_application_window_metrics(window);
	   measured_ok && measured_width > 0 && measured_height > 0 &&
	   measured_pixel_width > 0 && measured_pixel_height > 0 {
		logical_width, logical_height = measured_width, measured_height
		pixel_width, pixel_height = measured_pixel_width, measured_pixel_height
		pixel_density, display_scale = sdl3_webgpu_application_window_scales(
			window, logical_width, pixel_width,
		)
		application.last_logical_width, application.last_logical_height = logical_width, logical_height
		application.last_pixel_width, application.last_pixel_height = pixel_width, pixel_height
		application.pixel_density = pixel_density
		application.display_scale = display_scale
		application.dpi_scale = display_scale
	}
	config := hosted_config
	config.logical_width, config.logical_height = logical_width, logical_height
	config.pixel_width, config.pixel_height = pixel_width, pixel_height
	config.dpi_scale = application.display_scale
	config.post_wake_data = rawptr(application)
	config.post_wake = sdl3_webgpu_application_post_wake
	config.chrome_paint = sdl3_webgpu_application_chrome_paint
	config.chrome_paint_data = rawptr(application)
	config.host_services.dialogs = sdl3_dialogs.dialog_service(application.dialog_bridge)
	if config.host_services.clipboard.get_text == nil {
		config.host_services.clipboard = sdl3_clipboard.SDL3ClipboardService()
	}
	config.host_services.file_drag = sdl3_file_drag.service()
	config.host_services.rebind = alicorn.Hosted_Rebind_Service{
		data=rawptr(application),
		request=sdl3_webgpu_application_request_rebind,
	}
	application.bindings = hosted_config.bindings
	if config.monotonic_now == nil {
		config.monotonic_now = sdl3_webgpu_application_now
	}
	// Read the shared platform snapshot before the runtime starts so
	// on_initialize and the first description see every supported preference.
	_ = sdl_appearance.monitor_init(
		&application.appearance_monitor,
		window,
		sdl3_webgpu_application_appearance_wake,
		rawptr(application),
		nil,
	)
	config.appearance = sdl_appearance.observation_merge_snapshot(
		hosted_config.appearance,
		application.appearance_monitor.snapshot,
	)
	if scheme := sdl_appearance.color_scheme_from_sdl(sdl3.GetSystemTheme()); scheme != .Unknown {
		config.appearance.color_scheme = scheme
	}
	if alicorn.hosted_runtime_init(&application.hosted, config) != .Ok {
		sdl_appearance.monitor_destroy(&application.appearance_monitor)
		sdl3_dialogs.native_dialog_bridge_release(application.dialog_bridge)
		application^ = {}
		return .Runtime_Failure
	}
	if rt, status := alicorn.hosted_runtime_borrow(&application.hosted); status == .Ok {
		caret_blink_host.apply(rt)
	}
	application.menu_adapter.hosted = &application.hosted
	host_menus.native_menu_adapter_set_high_contrast(
		&application.menu_adapter,
		application.appearance_monitor.snapshot.preferences.increased_contrast,
		request_redraw=false,
	)
	if !host_menus.native_menu_adapter_activate_chrome(&application.menu_adapter) {
		sdl_appearance.monitor_destroy(&application.appearance_monitor)
		_ = alicorn.hosted_runtime_destroy(&application.hosted)
		host_menus.native_menu_adapter_destroy(&application.menu_adapter)
		sdl3_dialogs.native_dialog_bridge_release(application.dialog_bridge)
		application^ = {callbacks_started=true}
		return .Runtime_Failure
	}
	when ODIN_OS == .Windows || ODIN_OS == .Darwin || ODIN_OS == .Linux {
		application.host_waker = sdl_accessibility.Native_Host_Event_Waker{
			event_type=wake_event,
			active=true,
		}
		if sdl_accessibility.native_accessibility_host_init(
			&application.accessibility_host,
			&application.host_waker,
		) {
			application.accessibility_ready = true
			if sdl_accessibility.native_accessibility_adapter_init(&application.accessibility_host, window) {
				if rt, status := alicorn.hosted_runtime_borrow(&application.hosted); status == .Ok {
					sdl3_webgpu_application_accessibility_sync(application, rt)
				}
			} else {
				fmt.println("accessibility", "WebGPU host adapter initialization failed; native semantics are unavailable")
				sdl_accessibility.native_accessibility_host_destroy(&application.accessibility_host)
				application.accessibility_ready = false
			}
		} else {
			fmt.println("accessibility", "WebGPU host queue initialization failed; native semantics are unavailable")
			application.host_waker.active = false
		}
	}
	if result := sdl3_webgpu_application_attach_presenter(
		application, surface, device, queue, configuration,
	); result != .Ok {
		sdl_appearance.monitor_destroy(&application.appearance_monitor)
		if application.accessibility_ready {
			sdl_accessibility.native_accessibility_host_destroy(&application.accessibility_host)
			application.accessibility_ready = false
		}
		_ = alicorn.hosted_runtime_destroy(&application.hosted)
		host_menus.native_menu_adapter_destroy(&application.menu_adapter)
		sdl3_dialogs.native_dialog_bridge_release(application.dialog_bridge)
		application^ = {callbacks_started=true}
		return .Presenter_Failure
	}
	application.initialized = true
	return .Ok
}

// Attach or reattach the device-bound presenter while keeping the same
// Hosted_Runtime, SDL input state, and native text-input owner. After loss,
// callers must first mark and detach the old presenter once its queue callbacks
// have drained.
sdl3_webgpu_application_attach_presenter :: proc(
	application: ^SDL3_WebGPU_Application,
	surface: wgpu.Surface,
	device: wgpu.Device,
	queue: wgpu.Queue,
	configuration: wgpu.SurfaceConfiguration,
) -> SDL3_WebGPU_Application_Result {
	if application == nil || !application.initialized || application.hosted.state == nil ||
	   surface == nil || device == nil || queue == nil || configuration.format == .Undefined ||
	   application.presenter.state != nil {
		return .Invalid_Input
	}
	logical_width, logical_height, pixel_width, pixel_height, metrics_ok :=
		sdl3_webgpu_application_window_metrics(application.window)
	if !metrics_ok { return .Window_Failure }
	if logical_width > 0 && logical_height > 0 && pixel_width > 0 && pixel_height > 0 {
		pixel_density, display_scale := sdl3_webgpu_application_window_scales(
			application.window, logical_width, pixel_width,
		)
		application.last_logical_width, application.last_logical_height = logical_width, logical_height
		application.last_pixel_width, application.last_pixel_height = pixel_width, pixel_height
		application.pixel_density = pixel_density
		application.display_scale = display_scale
		application.dpi_scale = display_scale
	}
	if application.last_logical_width <= 0 || application.last_logical_height <= 0 ||
	   application.last_pixel_width <= 0 || application.last_pixel_height <= 0 {
		return .Window_Failure
	}
	surface_configuration := configuration
	surface_configuration.width = u32(application.last_pixel_width)
	surface_configuration.height = u32(application.last_pixel_height)
	if result := presentation_host.hosted_surface_presenter_init(
		&application.presenter,
		&application.hosted,
		surface,
		device,
		queue,
		surface_configuration,
		application.last_logical_width,
		application.last_logical_height,
		application.dpi_scale,
		rawptr(application),
		sdl3_webgpu_application_wake,
		application.clear_color,
	); result != .Ok {
		return .Presenter_Failure
	}
	application.presenter_device_lost = false
	renderable := application.visible && logical_width > 0 && logical_height > 0 &&
		pixel_width > 0 && pixel_height > 0
	if alicorn.hosted_runtime_set_renderable(&application.hosted, renderable) != .Ok {
		_ = presentation_host.hosted_surface_presenter_destroy(&application.presenter)
		return .Presenter_Failure
	}
	if logical_width == 0 || logical_height == 0 || pixel_width == 0 || pixel_height == 0 {
		resize_result := presentation_host.hosted_surface_presenter_resize(
			&application.presenter,
			logical_width,
			logical_height,
			pixel_width,
			pixel_height,
			application.dpi_scale,
		)
		if resize_result != .Suspended {
			_ = presentation_host.hosted_surface_presenter_destroy(&application.presenter)
			return .Presenter_Failure
		}
	}
	if !application.visible {
		if presentation_host.hosted_surface_presenter_set_visible(&application.presenter, false) != .Ok {
			_ = presentation_host.hosted_surface_presenter_destroy(&application.presenter)
			return .Presenter_Failure
		}
	}
	return .Ok
}

// A loss invalidates the old presenter immediately. Its Runtime and input
// bridges remain live for reattachment to a replacement device.
sdl3_webgpu_application_mark_device_lost :: proc(application: ^SDL3_WebGPU_Application) {
	if application == nil || !application.initialized { return }
	application.presenter_device_lost = true
	presentation_host.hosted_surface_presenter_mark_device_lost(&application.presenter)
	_ = alicorn.hosted_runtime_set_renderable(&application.hosted, false)
}

sdl3_webgpu_application_detach_lost_presenter :: proc(
	application: ^SDL3_WebGPU_Application,
) -> bool {
	if application == nil || !application.initialized { return true }
	if !application.presenter_device_lost { return false }
	return presentation_host.hosted_surface_presenter_destroy_after_device_loss(&application.presenter)
}

sdl3_webgpu_application_pointer :: proc(
	application: ^SDL3_WebGPU_Application,
	event: alicorn.Pointer_Event,
) -> alicorn.Hosted_Runtime_Status {
	if application == nil || !application.initialized { return .Closed }
	_, status := alicorn.hosted_runtime_pointer(&application.hosted, event)
	if status == .Ok && (event.kind == .Move || event.kind == .Down || event.kind == .Up) {
		_ = sdl3_cursor.apply(&application.cursor, alicorn.hosted_runtime_pointer_cursor(&application.hosted))
	}
	return status
}

// sdl3_webgpu_application_apply_metrics adopts one coherent window measurement.
// A real per-monitor DPI transition arrives here as a new drawable size and
// display scale at the same logical size; tests and transition harnesses use
// the same entry point to inject that measurement without a second monitor.
// sync_chrome re-reads the native chrome band after the new scale is published
// so the inset and application viewport update in the same adoption.
sdl3_webgpu_application_apply_metrics :: proc(
	application: ^SDL3_WebGPU_Application,
	logical_width, logical_height, pixel_width, pixel_height: int,
	pixel_density, display_scale: f32,
	sync_chrome := true,
	allow_style_mask_change := true,
	reconfigure := false,
) -> presentation_host.Hosted_Surface_Result {
	if application == nil || !application.initialized ||
	   logical_width < 0 || logical_height < 0 || pixel_width < 0 || pixel_height < 0 {
		return .Invalid_Input
	}
	density := pixel_density
	scale := display_scale
	if !(density > 0) || math.is_nan(density) || math.is_inf(density) {
		density = 1
		if logical_width > 0 && pixel_width > 0 {
			density = f32(pixel_width)/f32(logical_width)
		}
	}
	if !(scale > 0) || math.is_nan(scale) || math.is_inf(scale) {
		scale = density
	}
	application.pixel_density = density
	application.display_scale = scale
	application.dpi_scale = scale
	if logical_width > 0 && logical_height > 0 && pixel_width > 0 && pixel_height > 0 {
		application.last_logical_width, application.last_logical_height = logical_width, logical_height
		application.last_pixel_width, application.last_pixel_height = pixel_width, pixel_height
	}
	application.resize_presenter_ns = 0
	application.resize_configure_ns = 0
	application.resize_sync_chrome_ns = 0
	if application.presenter.state == nil || application.presenter_device_lost {
		if alicorn.hosted_runtime_resize(
			&application.hosted, logical_width, logical_height, pixel_width, pixel_height, scale,
		) != .Ok {
			return .Invalid_Input
		}
		renderable := !application.presenter_device_lost && application.visible &&
			logical_width > 0 && logical_height > 0 && pixel_width > 0 && pixel_height > 0
		if alicorn.hosted_runtime_set_renderable(&application.hosted, renderable) != .Ok {
			return .Invalid_Input
		}
		if sync_chrome {
			sync_start := time.tick_now()
			sdl3_webgpu_application_sync_chrome(application, allow_style_mask_change)
			application.resize_sync_chrome_ns = sdl3_webgpu_application_elapsed_since(sync_start)
		}
		if renderable { return .Ok }
		return .Suspended
	}
	configure_before: u64
	if stats, stats_ok := presentation_host.hosted_surface_presenter_configuration_stats(&application.presenter); stats_ok {
		configure_before = stats.total_ns
	}
	presenter_start := time.tick_now()
	result := presentation_host.hosted_surface_presenter_resize(
		&application.presenter, logical_width, logical_height, pixel_width, pixel_height, scale,
		reconfigure=reconfigure,
	)
	application.resize_presenter_ns = sdl3_webgpu_application_elapsed_since(presenter_start)
	if stats, stats_ok := presentation_host.hosted_surface_presenter_configuration_stats(&application.presenter); stats_ok {
		application.resize_configure_ns = stats.total_ns-configure_before
	}
	if sync_chrome && (result == .Ok || result == .Suspended) {
		sync_start := time.tick_now()
		sdl3_webgpu_application_sync_chrome(application, allow_style_mask_change)
		application.resize_sync_chrome_ns = sdl3_webgpu_application_elapsed_since(sync_start)
	}
	return result
}

sdl3_webgpu_application_resize :: proc(
	application: ^SDL3_WebGPU_Application,
	allow_style_mask_change := true,
	reconfigure := false,
) -> presentation_host.Hosted_Surface_Result {
	if application == nil || !application.initialized { return .Invalid_Input }
	total_start := time.tick_now()
	metrics_start := time.tick_now()
	lw, lh, pw, ph, ok := sdl3_webgpu_application_window_metrics(application.window)
	if !ok { return .Invalid_Input }
	pixel_density, display_scale := sdl3_webgpu_application_window_scales(application.window, lw, pw)
	application.resize_metrics_ns = sdl3_webgpu_application_elapsed_since(metrics_start)
	// Adopt the window's current availability before the presenter re-applies it.
	// A resize is itself proof that the window is interactive again: macOS
	// reports exposure rather than restore for a window that re-enters the
	// visible set, so without this a latched "hidden" would keep every drag
	// black even though the window is being resized.
	visibility_start := time.tick_now()
	_, visibility_ok := sdl3_webgpu_application_reconcile_visibility(application)
	application.resize_visibility_ns = sdl3_webgpu_application_elapsed_since(visibility_start)
	if !visibility_ok { return .Invalid_Input }
	result := sdl3_webgpu_application_apply_metrics(
		application, lw, lh, pw, ph, pixel_density, display_scale,
		allow_style_mask_change=allow_style_mask_change,
		reconfigure=reconfigure,
	)
	application.resize_total_ns = sdl3_webgpu_application_elapsed_since(total_start)
	return result
}

sdl3_webgpu_application_set_visible :: proc(
	application: ^SDL3_WebGPU_Application,
	visible: bool,
) -> presentation_host.Hosted_Surface_Result {
	if application == nil || !application.initialized { return .Invalid_Input }
	application.visible = visible
	if application.presenter.state == nil || application.presenter_device_lost {
		lw, lh, pw, ph, ok := sdl3_webgpu_application_window_metrics(application.window)
		if !ok {
			// A hidden, minimized, or not-yet-shown window may not report metrics.
			// Falling back to the last coherent measurement keeps a visibility
			// event from aborting the host when the drawable is unreadable.
			lw, lh = application.last_logical_width, application.last_logical_height
			pw, ph = application.last_pixel_width, application.last_pixel_height
		}
		renderable := !application.presenter_device_lost && visible &&
			lw > 0 && lh > 0 && pw > 0 && ph > 0
		if alicorn.hosted_runtime_set_renderable(&application.hosted, renderable) != .Ok {
			return .Invalid_Input
		}
		return .Ok
	}
	return presentation_host.hosted_surface_presenter_set_visible(&application.presenter, visible)
}

// sdl3_webgpu_window_flags_renderable mirrors the reference SDL_GPU host's
// availability rule (native/sdl_gpu/scheduling.odin): a hidden, minimized, or
// occluded window cannot present.
sdl3_webgpu_window_flags_renderable :: proc(flags: sdl3.WindowFlags) -> bool {
	unavailable := sdl3.WindowFlags{.HIDDEN, .MINIMIZED, .OCCLUDED}
	return (flags & unavailable) == sdl3.WindowFlags{}
}

// sdl3_webgpu_application_window_renderable derives presentation availability
// from the live SDL window flags, exactly like the reference SDL_GPU host
// (native/sdl_gpu/scheduling.odin). known is false when no window is attached,
// which lets callers keep a latched flag for callers such as headless tests.
sdl3_webgpu_application_window_renderable :: proc(
	application: ^SDL3_WebGPU_Application,
) -> (renderable, known: bool) {
	if application == nil || application.window == nil { return false, false }
	return sdl3_webgpu_window_flags_renderable(sdl3.GetWindowFlags(application.window)), true
}

// sdl3_webgpu_application_reconcile_visibility re-derives the latched
// visibility from the window instead of trusting an event pair. macOS orders a
// window out of the visible set with an occlusion notification and reports only
// exposure when it returns, so a surface suspended by one hidden/occluded event
// would otherwise stay non-renderable forever and every later resize would
// re-apply the stale value.
sdl3_webgpu_application_reconcile_visibility :: proc(
	application: ^SDL3_WebGPU_Application,
) -> (changed: bool, ok: bool) {
	if application == nil || !application.initialized { return false, false }
	renderable, known := sdl3_webgpu_application_window_renderable(application)
	if !known { return false, true }
	if renderable == application.visible { return false, true }
	result := sdl3_webgpu_application_set_visible(application, renderable)
	if result != .Ok && result != .Suspended { return false, false }
	return true, true
}

// sdl3_webgpu_application_request_repaint republishes the retained display
// without rebuilding the application description. It exists for host-owned
// drawable invalidation: a settled hosted surface reports no frame, so nothing
// would repaint a window the compositor emptied.
sdl3_webgpu_application_request_repaint :: proc(
	application: ^SDL3_WebGPU_Application,
) -> bool {
	if application == nil || !application.initialized { return false }
	if application.presenter.state != nil && !application.presenter_device_lost {
		result := presentation_host.hosted_surface_presenter_request_repaint(&application.presenter)
		return result == .Ok || result == .Suspended
	}
	return alicorn.hosted_runtime_request_presentation(
		&application.hosted, "host surface needs retained repaint",
	) == .Ok
}

// sdl3_webgpu_application_note_exposed handles a platform exposure. The window
// is interactive again, and the drawable the compositor returns may be empty,
// so re-adopt its size and request one retained frame even when the application
// has no pending work.
sdl3_webgpu_application_note_exposed :: proc(
	application: ^SDL3_WebGPU_Application,
) -> bool {
	if application == nil || !application.initialized { return false }
	renderable, known := sdl3_webgpu_application_window_renderable(application)
	if known && !renderable { return true }
	application.occluded = false
	if !application.visible {
		result := sdl3_webgpu_application_set_visible(application, true)
		if result != .Ok && result != .Suspended { return false }
	}
	if application.presenter.state != nil && !application.presenter_device_lost &&
	   !application.step_in_progress {
		// macOS can replace the drawable across occlusion at the same size, so
		// reconfigure there before the repaint. Elsewhere every resize is also an
		// exposure, and acquisition reports a stale swapchain. A nested live-resize
		// tick already adopted its geometry, so it only repaints.
		result := sdl3_webgpu_application_resize(application, reconfigure=ODIN_OS == .Darwin)
		if result != .Ok && result != .Suspended { return false }
	}
	return sdl3_webgpu_application_request_repaint(application)
}

// sdl3_webgpu_application_note_exposed_logged keeps a transient repaint failure
// from aborting the host. The window is already interactive; the next resize,
// exposure, or application change republishes again.
@(private)
sdl3_webgpu_application_note_exposed_logged :: proc(application: ^SDL3_WebGPU_Application) {
	if sdl3_webgpu_application_note_exposed(application) { return }
	visible := false
	if application != nil { visible = application.visible }
	fmt.eprintln(
		"[alicorn-webgpu] window exposure could not republish the retained display",
		"visible", visible,
	)
}

// sdl3_webgpu_application_step is one ordinary host-loop turn. The live-resize
// paths use sdl3_webgpu_application_live_step instead so a modal move/size loop
// cannot re-enter presentation while an ordinary step is already running.
sdl3_webgpu_application_step :: proc(
	application: ^SDL3_WebGPU_Application,
	now_ns: u64,
) -> SDL3_WebGPU_Application_Step {
	if application == nil || !application.initialized {
		return {status=.Closed, presentation=.Invalid_Input}
	}
	if application.step_in_progress { return {status=.Ok, presentation=.No_Frame} }
	application.step_in_progress = true
	defer application.step_in_progress = false
	return sdl3_webgpu_application_present(application, now_ns, live=false)
}

// sdl3_webgpu_application_live_step performs one bounded presentation
// opportunity for a live resize/move: geometry is re-read by the caller, the
// surface is already configured, and the Runtime is asked for the current
// description plus retained motion. Application ticks and scheduled wakes are
// left to the next ordinary host-loop turn.
sdl3_webgpu_application_live_step :: proc(
	application: ^SDL3_WebGPU_Application,
	now_ns: u64,
) -> SDL3_WebGPU_Application_Step {
	if application == nil || !application.initialized {
		return {status=.Closed, presentation=.Invalid_Input}
	}
	if application.step_in_progress { return {status=.Ok, presentation=.No_Frame} }
	application.step_in_progress = true
	defer application.step_in_progress = false
	return sdl3_webgpu_application_present(application, now_ns, live=true)
}

@(private)
sdl3_webgpu_application_present :: proc(
	application: ^SDL3_WebGPU_Application,
	now_ns: u64,
	live: bool,
) -> SDL3_WebGPU_Application_Step {
	if application.presenter.state == nil || application.presenter_device_lost {
		return {status=.Ok, presentation=.No_Frame}
	}
	step, presentation := presentation_host.hosted_surface_presenter_step_with_hook(
		&application.presenter,
		now_ns,
		rawptr(application),
		sdl3_webgpu_application_pre_present,
		live=live,
	)
	if step.status != .Ok { return {status=step.status, presentation=presentation} }
	post_present_start := time.tick_now()
	if !sdl3_webgpu_application_sync_text_input(application) {
		return {status=.Invalid_Argument, presentation=presentation}
	}
	if rt, runtime_status := alicorn.hosted_runtime_borrow(&application.hosted); runtime_status == .Ok {
		sdl3_webgpu_application_accessibility_sync(application, rt)
	}
	post_present_ns := u64(max(0, time.duration_nanoseconds(time.tick_diff(post_present_start, time.tick_now()))))
	application.next_wake_ns = step.next_wake_ns
	if presentation == .Retry_Later {
		retry_ns := now_ns + 16_666_667
		if application.next_wake_ns == 0 || retry_ns < application.next_wake_ns {
			application.next_wake_ns = retry_ns
		}
	}
	result := SDL3_WebGPU_Application_Step{
		status=step.status,
		presentation=presentation,
		has_more_work=step.has_more_work,
		next_wake_ns=application.next_wake_ns,
		post_present_ns=post_present_ns,
	}
	if presentation == .Ok {
		if sample, ok := presentation_host.hosted_surface_presenter_last_timing(&application.presenter); ok {
			result.timing = sample
			result.has_timing = true
		}
	}
	return result
}

sdl3_webgpu_application_has_in_flight :: proc(application: ^SDL3_WebGPU_Application) -> bool {
	return application != nil && application.initialized &&
		presentation_host.hosted_surface_presenter_has_in_flight(&application.presenter)
}

@(private)
sdl3_webgpu_application_request_close :: proc(
	application: ^SDL3_WebGPU_Application,
) -> SDL3_WebGPU_Application_Event_Result {
	result, status := alicorn.hosted_runtime_request_close(&application.hosted)
	if status != .Ok { return .Failure }
	return .Close_Deferred if result == .Defer else .Close_Requested
}

// sdl3_webgpu_application_apply_appearance_snapshot merges one platform
// snapshot into the shared monitor state and delivers the resulting normalized
// observation through hosted_runtime_set_appearance. Both renderers therefore
// end in the same Runtime preference surface.
sdl3_webgpu_application_apply_appearance_snapshot :: proc(
	application: ^SDL3_WebGPU_Application,
	snapshot: sdl_appearance.Snapshot,
) -> (changed: bool, status: alicorn.Hosted_Runtime_Status) {
	if application == nil || !application.initialized { return false, .Invalid_Argument }
	_ = sdl_appearance.monitor_merge_snapshot(&application.appearance_monitor, snapshot)
	host_menus.native_menu_adapter_set_high_contrast(
		&application.menu_adapter,
		application.appearance_monitor.snapshot.preferences.increased_contrast,
	)
	rt, borrow_status := alicorn.hosted_runtime_borrow(&application.hosted)
	if borrow_status != .Ok { return false, borrow_status }
	previous := alicorn.style_root_accessibility_observation_get(rt)
	observation := sdl_appearance.observation_merge_snapshot(previous, snapshot)
	return alicorn.hosted_runtime_set_appearance(&application.hosted, observation)
}

// sdl3_webgpu_application_refresh_appearance consumes one pending platform
// notification reread on the owner thread. It mirrors native/sdl_gpu's
// appearance monitor refresh at the hosted runtime boundary.
sdl3_webgpu_application_refresh_appearance :: proc(
	application: ^SDL3_WebGPU_Application,
) -> bool {
	if application == nil || !application.initialized ||
	   !sdl_appearance.monitor_pending(&application.appearance_monitor) {
		return false
	}
	observed, ready := sdl_appearance.monitor_take_pending_snapshot(&application.appearance_monitor)
	if !ready { return false }
	changed, status := sdl3_webgpu_application_apply_appearance_snapshot(application, observed)
	return status == .Ok && changed
}

// sdl3_webgpu_application_set_color_scheme replaces only the light/dark part of
// the runtime's preferences. Other platform preferences arrive through the
// shared appearance monitor.
@(private)
sdl3_webgpu_application_set_color_scheme :: proc(
	application: ^SDL3_WebGPU_Application,
	theme: sdl3.SystemTheme,
) -> alicorn.Hosted_Runtime_Status {
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return status }
	observation := alicorn.style_root_accessibility_observation_get(rt)
	observation.color_scheme = sdl_appearance.color_scheme_from_sdl(theme)
	_, status = alicorn.hosted_runtime_set_appearance(&application.hosted, observation)
	return status
}

// Route native input to the retained Runtime without exposing SDL types to it.
sdl3_webgpu_application_handle_event :: proc(
	application: ^SDL3_WebGPU_Application,
	event: sdl3.Event,
) -> SDL3_WebGPU_Application_Event_Result {
	if application == nil || !application.initialized { return .Failure }
	// Any event is a safe point to consume a pending appearance notification,
	// mirroring the reference host's post-pump check when a coalesced wake was
	// not delivered.
	if sdl_appearance.monitor_pending(&application.appearance_monitor) {
		_ = sdl3_webgpu_application_refresh_appearance(application)
	}
	if event.type == application.wake_event_type {
		if sdl3_webgpu_application_handle_wake(application) != .Ok { return .Failure }
		return .Wake
	}
	if event.type == .QUIT { return sdl3_webgpu_application_request_close(application) }
	if event.type == .SYSTEM_THEME_CHANGED {
		if sdl3_webgpu_application_set_color_scheme(application, sdl3.GetSystemTheme()) != .Ok { return .Failure }
		return .Handled
	}
	if event.type == .WINDOW_CLOSE_REQUESTED && event.window.windowID == application.window_id {
		return sdl3_webgpu_application_request_close(application)
	}
	event_window := event_window_id_from_sdl(event)
	if event_window != 0 && event_window != application.window_id { return .Ignored }
	if application.diagnostics != nil && !application.diagnostics_secondary {
		#partial switch event.type {
		case .KEY_DOWN, .KEY_UP, .TEXT_INPUT, .TEXT_EDITING, .MOUSE_MOTION, .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP, .MOUSE_WHEEL:
			application.diagnostics.telemetry.events_received_sequence += 1
			sdl3_diagnostics_note_input(application.diagnostics, event_input_timestamp_ns(event))
		case:
		}
	}
	when ODIN_OS == .Darwin {
		// Fullscreen transitions, safe-area changes and display changes alter
		// the content-title-bar geometry. Suppress style-mask mutation during
		// ENTER/LEAVE_FULLSCREEN so AppKit's transition is not cancelled.
		if event.type == .WINDOW_DISPLAY_CHANGED || event.type == .WINDOW_SAFE_AREA_CHANGED ||
		   event.type == .WINDOW_ENTER_FULLSCREEN || event.type == .WINDOW_LEAVE_FULLSCREEN {
			fullscreen_transition := event.type == .WINDOW_ENTER_FULLSCREEN || event.type == .WINDOW_LEAVE_FULLSCREEN
			result := sdl3_webgpu_application_resize(
				application,
				allow_style_mask_change=!fullscreen_transition,
			)
			if result != .Ok && result != .Suspended { return .Failure }
			return .Handled
		}
	}
	#partial switch event.type {
	case .DROP_FILE:
		if event.drop.data != nil {
			_ = alicorn.hosted_runtime_file_drop(&application.hosted, string(event.drop.data))
		}
		return .Handled
	case .WINDOW_MOVED:
		// A moved window draws nothing new, so no frame would report this.
		if application.accessibility_ready {
			sdl_accessibility.native_accessibility_window_bounds_update(&application.accessibility_host)
		}
		return .Ignored
	case .WINDOW_RESIZED, .WINDOW_PIXEL_SIZE_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED:
		result := sdl3_webgpu_application_resize(application)
		if result != .Ok && result != .Suspended { return .Failure }
		return .Handled
	case .WINDOW_HIDDEN, .WINDOW_MINIMIZED:
		application.occluded = false
		if sdl3_webgpu_application_set_visible(application, false) != .Ok { return .Failure }
		return .Handled
	case .WINDOW_SHOWN, .WINDOW_RESTORED:
		if sdl3_webgpu_application_set_visible(application, true) != .Ok { return .Failure }
		// A show/restore can also follow a compositor invalidation. Re-adopt the
		// drawable and republish once; the application may be settled.
		sdl3_webgpu_application_note_exposed_logged(application)
		return .Handled
	case .WINDOW_OCCLUDED:
		// macOS reports a fully covered or ordered-out window as occlusion. Stop
		// presenting and drop retained-motion deadlines; exposure republishes.
		application.occluded = true
		if sdl3_webgpu_application_set_visible(application, false) != .Ok { return .Failure }
		return .Handled
	case .WINDOW_EXPOSED:
		sdl3_webgpu_application_note_exposed_logged(application)
		return .Handled
	case .WINDOW_FOCUS_GAINED:
		application.text_input.window_focused = true
		application.modifiers = sdl3.GetModState()
		// Reactivation can be the only event after the platform emptied the
		// drawable. Re-derive visibility and republish when the window was
		// suspended or occluded, instead of trusting the last hidden event.
		was_occluded := application.occluded
		changed, visible_ok := sdl3_webgpu_application_reconcile_visibility(application)
		if !visible_ok {
			fmt.eprintln("[alicorn-webgpu] window visibility could not be re-derived on focus")
		} else if changed || was_occluded {
			sdl3_webgpu_application_note_exposed_logged(application)
		}
		if alicorn.hosted_runtime_focus_changed(&application.hosted, true) != .Ok { return .Failure }
		sdl_accessibility.native_accessibility_focus_changed(&application.accessibility_host, true)
		if !sdl3_webgpu_application_sync_text_input(application) { return .Failure }
		return .Handled
	case .WINDOW_FOCUS_LOST:
		application.text_input.window_focused = false
		// hosted_runtime_focus_changed sends the application-side composition
		// cancellation; clear the SDL tracker first to avoid a duplicate cancel.
		application.text_input.composition_owner = 0
		pointer_button_state_clear(&application.pointer_buttons)
		application.modifiers = {}
		host_menus.native_menu_adapter_cancel_gesture(&application.menu_adapter)
		if alicorn.hosted_runtime_focus_changed(&application.hosted, false) != .Ok { return .Failure }
		sdl_accessibility.native_accessibility_focus_changed(&application.accessibility_host, false)
		if !sdl3_webgpu_application_sync_text_input(application) { return .Failure }
		return .Handled
	case .KEY_DOWN, .KEY_UP:
		pointer_modifier_state_update(&application.modifiers, event)
		if event.type == .KEY_UP { return .Ignored }
		return sdl3_webgpu_application_key_down(application, event.key)
	case .TEXT_INPUT:
		return sdl3_webgpu_application_text_input(application, event.text)
	case .TEXT_EDITING:
		return sdl3_webgpu_application_text_editing(application, event.edit)
	case .MOUSE_MOTION, .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		value, ok := pointer_event_from_sdl(event, application.modifiers, &application.pointer_buttons)
		if !ok { return .Ignored }
		value.timestamp_ns = u64(sdl3.GetTicksNS())
		// macOS asks Cocoa's hit-test callback before queueing the matching SDL
		// pointer event, so the event point can predate or trail the native drag.
		// Reconcile it with the hit-test sample stream exactly as the SDL_GPU
		// reference host does.
		value = host_menus.native_menu_adapter_translate_pointer(&application.menu_adapter, value, event)
		if status := sdl3_webgpu_application_pointer(application, value); status != .Ok { return .Failure }
		if application.diagnostics != nil {
			if rt, status := alicorn.hosted_runtime_borrow(&application.hosted); status == .Ok {
				sdl3_diagnostics_note_pointer(
					application.diagnostics, rt, value, true, true,
					secondary=application.diagnostics_secondary,
				)
			}
		}
		if event.type == .MOUSE_BUTTON_DOWN && !sdl3_webgpu_application_sync_text_input(application) {
			return .Failure
		}
		return .Handled
	case .MOUSE_WHEEL:
		value := scroll_event_from_sdl(event.wheel, pointer_modifiers_from_sdl(application.modifiers))
		_, status := alicorn.hosted_runtime_scroll(&application.hosted, value)
		if status != .Ok { return .Failure }
		return .Handled
	case .WINDOW_HIT_TEST:
		// A drag region consumed by Cocoa still queues this event. Drain the
		// paired native sample so later client pointer events are not shifted.
		host_menus.native_menu_adapter_note_window_hit_test(&application.menu_adapter)
		return .Handled
	case:
		return .Ignored
	}
}

// Destroy is nonblocking. Keep pumping WGPU callbacks and retry after the
// completion wake while the presenter has submitted frames in flight.
sdl3_webgpu_application_destroy :: proc(application: ^SDL3_WebGPU_Application) -> bool {
	if application == nil { return false }
	if !application.initialized { return true }
	if application.presenter.state != nil {
		if application.presenter_device_lost {
			if !presentation_host.hosted_surface_presenter_destroy_after_device_loss(&application.presenter) {
				return false
			}
		} else if !presentation_host.hosted_surface_presenter_destroy(&application.presenter) {
			return false
		}
	}
	application.text_input.window_focused = false
	application.text_input.composition_owner = 0
	if alicorn.hosted_runtime_focus_changed(&application.hosted, false) != .Ok ||
		!sdl3_webgpu_application_sync_text_input(application) {
		return false
	}
	// hosted_runtime_destroy invokes the application on_stop callback. Borrowed
	// host services (dialogs, menus, appearance, accessibility) must remain
	// alive until it returns, matching the native host contract.
	if alicorn.hosted_runtime_destroy(&application.hosted) != .Ok { return false }
	sdl_appearance.monitor_destroy(&application.appearance_monitor)
	if application.accessibility_ready {
		sdl_accessibility.native_accessibility_focus_changed(&application.accessibility_host, false)
		sdl_accessibility.native_accessibility_host_destroy(&application.accessibility_host)
		application.accessibility_ready = false
	}
	if application.dialog_bridge != nil {
		sdl3_dialogs.native_dialog_bridge_shutdown(application.dialog_bridge)
	}
	host_menus.native_menu_adapter_destroy(&application.menu_adapter)
	sdl3_cursor.destroy(&application.cursor)
	if application.dialog_bridge != nil {
		sdl3_dialogs.native_dialog_bridge_release(application.dialog_bridge)
	}
	application^ = {}
	return true
}
