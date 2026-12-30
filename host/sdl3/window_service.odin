#+build !js

package sdl3_host

import "core:c"
import "core:strings"
import alicorn "alicorn:runtime"
import host_menus "alicorn:host/menus"
import presentation_host "alicorn:host/presentation"
import "vendor:sdl3"
import "vendor:wgpu"
import "vendor:wgpu/sdl3glue"

SDL3_WebGPU_Secondary_Window :: struct {
	application: SDL3_WebGPU_Application,
	window: ^sdl3.Window,
	surface: wgpu.Surface,
	configuration: wgpu.SurfaceConfiguration,
	quit_requested: bool,
}

@(private)
sdl3_webgpu_window_child_request_quit :: proc(data: rawptr) {
	child := cast(^SDL3_WebGPU_Secondary_Window)data
	if child != nil { child.quit_requested = true }
}

// The first ui.run_webgpu window service intentionally supports one secondary
// window. It shares the primary device and queue while retaining independent
// surface, runtime, input, and presentation state.
SDL3_WebGPU_Window_Manager :: struct {
	instance: wgpu.Instance,
	adapter: wgpu.Adapter,
	device: wgpu.Device,
	queue: wgpu.Queue,
	primary_window: ^sdl3.Window,
	primary: ^SDL3_WebGPU_Application, // set once its callbacks have started
	child: ^SDL3_WebGPU_Secondary_Window,
	pending: bool,
	creating: bool,
	pending_close: bool,
	pending_description: alicorn.Hosted_Window_Description,
	pending_title: string,
	// diagnostics is the primary run's diagnostic host. The child forwards
	// F12 capture requests and its pointer samples into the secondary timeline.
	diagnostics: ^SDL3_Diagnostics,
}

@(private)
sdl3_webgpu_window_runtime :: proc(application: ^SDL3_WebGPU_Application) -> ^alicorn.Runtime {
	if application == nil { return nil }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	return rt if status == .Ok else nil
}

// sdl3_webgpu_windows_update shows each window what the other changed.
@(private)
sdl3_webgpu_windows_update :: proc(manager: ^SDL3_WebGPU_Window_Manager) {
	if manager.child == nil || manager.pending_close { return }
	_ = alicorn.application_windows_update({
		sdl3_webgpu_window_runtime(manager.primary), sdl3_webgpu_window_runtime(&manager.child.application),
	})
}

sdl3_webgpu_window_service :: proc(manager: ^SDL3_WebGPU_Window_Manager) -> alicorn.Hosted_Window_Service {
	if manager == nil { return {} }
	return {
		data=rawptr(manager),
		open=sdl3_webgpu_window_open,
		close=sdl3_webgpu_window_close_request,
		set_always_on_top=sdl3_webgpu_window_set_always_on_top,
		set_title=sdl3_webgpu_window_set_title,
		set_primary_always_on_top=sdl3_webgpu_window_set_primary_always_on_top,
	}
}

@(private)
sdl3_webgpu_window_open :: proc(data: rawptr, description: alicorn.Hosted_Window_Description) -> bool {
	manager := cast(^SDL3_WebGPU_Window_Manager)data
	if manager == nil || manager.instance == nil || manager.adapter == nil || manager.device == nil ||
	   manager.queue == nil || manager.primary_window == nil || manager.child != nil || manager.pending || manager.creating ||
	   description.config.render == nil {
		return false
	}
	title := description.title
	if title == "" { title = "Alicorn tool window" }
	owned_title, err := strings.clone(title, context.allocator)
	if err != nil { return false }
	manager.pending_description = description
	manager.pending_description.title = owned_title
	manager.pending_title = owned_title
	manager.pending = true
	return true
}

@(private)
sdl3_webgpu_window_close_request :: proc(data: rawptr) {
	manager := cast(^SDL3_WebGPU_Window_Manager)data
	if manager == nil { return }
	// A close request while an open is pending lets the deferred creation run
	// and then tear the child down through its normal on_start/on_stop
	// lifecycle, matching the reference secondary-window host.
	manager.pending_close = true
}

@(private)
sdl3_webgpu_window_set_always_on_top :: proc(data: rawptr, always_on_top: bool) -> bool {
	manager := cast(^SDL3_WebGPU_Window_Manager)data
	if manager == nil || manager.child == nil { return false }
	return sdl3_window_set_always_on_top(manager.child.window, always_on_top)
}

@(private)
sdl3_webgpu_window_set_primary_always_on_top :: proc(data: rawptr, always_on_top: bool) -> bool {
	manager := cast(^SDL3_WebGPU_Window_Manager)data
	return manager != nil && sdl3_window_set_always_on_top(manager.primary_window, always_on_top)
}

@(private)
sdl3_window_set_always_on_top :: proc(window: ^sdl3.Window, always_on_top: bool) -> bool {
	if window == nil { return false }
	if (.ALWAYS_ON_TOP in sdl3.GetWindowFlags(window)) == always_on_top { return true }
	return sdl3.SetWindowAlwaysOnTop(window, always_on_top)
}

@(private)
sdl3_webgpu_window_set_title :: proc(data: rawptr, title: string) -> bool {
	manager := cast(^SDL3_WebGPU_Window_Manager)data
	if manager == nil || manager.child == nil || manager.child.window == nil { return false }
	title_cstring, err := strings.clone_to_cstring(title, context.allocator)
	if err != nil { return false }
	defer delete(title_cstring, context.allocator)
	if !sdl3.SetWindowTitle(manager.child.window, title_cstring) { return false }
	_ = host_menus.native_menu_adapter_set_title(&manager.child.application.menu_adapter, title)
	return true
}

@(private)
sdl3_webgpu_window_clear_pending :: proc(manager: ^SDL3_WebGPU_Window_Manager) {
	if manager == nil { return }
	if len(manager.pending_title) > 0 { delete(manager.pending_title, context.allocator) }
	manager.pending_title = ""
	manager.pending_description = {}
	manager.pending = false
}

@(private)
sdl3_webgpu_window_creation_failed :: proc(manager: ^SDL3_WebGPU_Window_Manager) {
	if manager == nil { return }
	if manager.pending_description.on_open_failed != nil {
		manager.pending_description.on_open_failed(manager.pending_description.config.state)
	}
	sdl3_webgpu_window_clear_pending(manager)
}

@(private)
sdl3_webgpu_window_surface_configuration :: proc(
	manager: ^SDL3_WebGPU_Window_Manager,
	surface: wgpu.Surface,
	width, height: int,
	primary: wgpu.SurfaceConfiguration,
) -> (configuration: wgpu.SurfaceConfiguration, ok: bool) {
	capabilities, status := wgpu.SurfaceGetCapabilities(surface, manager.adapter)
	if status != .Success || capabilities.formatCount == 0 || capabilities.alphaModeCount == 0 ||
	   capabilities.presentModeCount == 0 ||
	   (capabilities.usages & wgpu.TextureUsageFlags{.RenderAttachment}) == {} {
		if status == .Success { wgpu.SurfaceCapabilitiesFreeMembers(capabilities) }
		return
	}
	defer wgpu.SurfaceCapabilitiesFreeMembers(capabilities)
	configuration = primary
	configuration.device = manager.device
	configuration.width = u32(width)
	configuration.height = u32(height)
	format_found := false
	for i in 0..<int(capabilities.formatCount) {
		if capabilities.formats[i] == primary.format {
			configuration.format = primary.format
			format_found = true
			break
		}
	}
	if !format_found {
		configuration.format = capabilities.formats[0]
		if selected, selected_ok := presentation_host.hosted_presentation_format(
			capabilities.formats[:capabilities.formatCount],
		); selected_ok {
			configuration.format = selected
		}
	}
	present_found := false
	for i in 0..<int(capabilities.presentModeCount) {
		if capabilities.presentModes[i] == primary.presentMode {
			configuration.presentMode = primary.presentMode
			present_found = true
			break
		}
	}
	if !present_found {
		configuration.presentMode = capabilities.presentModes[0]
		for i in 0..<int(capabilities.presentModeCount) {
			if capabilities.presentModes[i] == .Fifo {
				configuration.presentMode = .Fifo
				break
			}
		}
	}
	alpha_found := false
	for i in 0..<int(capabilities.alphaModeCount) {
		if capabilities.alphaModes[i] == primary.alphaMode {
			configuration.alphaMode = primary.alphaMode
			alpha_found = true
			break
		}
	}
	if !alpha_found {
		configuration.alphaMode = capabilities.alphaModes[0]
		for i in 0..<int(capabilities.alphaModeCount) {
			if capabilities.alphaModes[i] == .Opaque {
				configuration.alphaMode = .Opaque
				break
			}
		}
	}
	return configuration, true
}

// Creates a pending child at a main-loop safe point. Failures before runtime
// callbacks begin notify on_open_failed; once initialization begins, normal
// on_stop ownership applies if setup has to unwind.
sdl3_webgpu_window_create_pending :: proc(
	manager: ^SDL3_WebGPU_Window_Manager,
	primary_configuration: wgpu.SurfaceConfiguration,
	clear_color: wgpu.Color,
) -> bool {
	if manager == nil || !manager.pending || manager.device == nil { return true }
	// on_start or on_open_failed may have changed what the primary shows.
	defer alicorn.application_windows_changed(sdl3_webgpu_window_runtime(manager.primary))
	description := manager.pending_description
	title := manager.pending_title
	width := description.width if description.width > 0 else 640
	height := description.height if description.height > 0 else 480
	title_cstring, title_error := strings.clone_to_cstring(title, context.allocator)
	if title_error != nil {
		sdl3_webgpu_window_creation_failed(manager)
		return false
	}
	defer delete(title_cstring, context.allocator)
	flags := sdl3.WindowFlags{.HIDDEN, .RESIZABLE, .HIGH_PIXEL_DENSITY}
	if description.always_on_top { flags += {.ALWAYS_ON_TOP} }
	window := sdl3.CreateWindow(title_cstring, c.int(width), c.int(height), flags)
	if window == nil {
		sdl3_webgpu_window_creation_failed(manager)
		return false
	}
	surface := sdl3glue.GetSurface(manager.instance, window)
	if surface == nil {
		sdl3.DestroyWindow(window)
		sdl3_webgpu_window_creation_failed(manager)
		return false
	}
	lw, lh, pw, ph, metrics_ok := sdl3_webgpu_application_window_metrics(window)
	if !metrics_ok || lw <= 0 || lh <= 0 || pw <= 0 || ph <= 0 {
		wgpu.SurfaceRelease(surface)
		sdl3.DestroyWindow(window)
		sdl3_webgpu_window_creation_failed(manager)
		return false
	}
	configuration, config_ok := sdl3_webgpu_window_surface_configuration(
		manager, surface, pw, ph, primary_configuration,
	)
	if !config_ok {
		wgpu.SurfaceRelease(surface)
		sdl3.DestroyWindow(window)
		sdl3_webgpu_window_creation_failed(manager)
		return false
	}
	child := new(SDL3_WebGPU_Secondary_Window, allocator=context.allocator)
	if child == nil {
		wgpu.SurfaceRelease(surface)
		sdl3.DestroyWindow(window)
		sdl3_webgpu_window_creation_failed(manager)
		return false
	}
	child.window = window
	child.surface = surface
	child.configuration = configuration
	child_config := description.config
	when ODIN_OS == .Darwin {
		// AppKit's main menu is process-global, so these menus are never shown.
		// They still say which shortcuts and menu bar commands are this window's.
		child_config.menu_presentation = .Labels
	}
	child_config.logical_width, child_config.logical_height = lw, lh
	child_config.pixel_width, child_config.pixel_height = pw, ph
	_, child_display_scale := sdl3_webgpu_application_window_scales(
		window, lw, pw,
	)
	child_config.dpi_scale = child_display_scale
	child_config.host_services.windows = sdl3_webgpu_window_service(manager)
	child_config.host_services.quit = alicorn.Hosted_Quit_Service{
		data=rawptr(child),
		request=sdl3_webgpu_window_child_request_quit,
	}
	manager.creating = true
	sdl3_webgpu_window_clear_pending(manager)
	manager.child = child
	if result := sdl3_webgpu_application_init(
		&child.application, child_config, window, surface,
		manager.device, manager.queue, configuration, clear_color,
	); result != .Ok {
		manager.creating = false
		manager.child = nil
		// Exactly one of on_stop and on_open_failed reaches the application:
		// a failure after callbacks started has already run on_stop.
		if !child.application.callbacks_started && description.on_open_failed != nil {
			description.on_open_failed(description.config.state)
		}
		if child.application.presenter.state != nil {
			for !sdl3_webgpu_application_destroy(&child.application) {
				_ = wgpu.DevicePoll(manager.device, true)
				wgpu.InstanceProcessEvents(manager.instance)
			}
		}
		wgpu.SurfaceUnconfigure(surface)
		wgpu.SurfaceRelease(surface)
		sdl3.DestroyWindow(window)
		free(child, context.allocator)
		return false
	}
	if manager.diagnostics != nil {
		child.application.diagnostics = manager.diagnostics
		child.application.diagnostics_secondary = true
	}
	manager.creating = false
	if !sdl3.ShowWindow(window) || !sdl3.RaiseWindow(window) {
		manager.pending_close = true
		return false
	}
	sdl3_webgpu_window_clear_pending(manager)
	return true
}

sdl3_webgpu_window_has_in_flight :: proc(manager: ^SDL3_WebGPU_Window_Manager) -> bool {
	return manager != nil && manager.child != nil &&
		sdl3_webgpu_application_has_in_flight(&manager.child.application)
}

sdl3_webgpu_window_mark_device_lost :: proc(manager: ^SDL3_WebGPU_Window_Manager) {
	if manager != nil && manager.child != nil {
		sdl3_webgpu_application_mark_device_lost(&manager.child.application)
	}
}

sdl3_webgpu_window_detach_lost_presenter :: proc(manager: ^SDL3_WebGPU_Window_Manager) -> bool {
	if manager == nil || manager.child == nil { return true }
	return sdl3_webgpu_application_detach_lost_presenter(&manager.child.application)
}

sdl3_webgpu_window_recreate_surface_after_device_loss :: proc(
	manager: ^SDL3_WebGPU_Window_Manager,
) -> bool {
	if manager == nil || manager.child == nil { return true }
	child := manager.child
	if child.surface != nil {
		wgpu.SurfaceUnconfigure(child.surface)
		wgpu.SurfaceRelease(child.surface)
		child.surface = nil
	}
	if child.window == nil || manager.instance == nil { return false }
	child.surface = sdl3glue.GetSurface(manager.instance, child.window)
	return child.surface != nil
}

sdl3_webgpu_window_attach_presenter :: proc(
	manager: ^SDL3_WebGPU_Window_Manager,
	configuration: wgpu.SurfaceConfiguration,
) -> bool {
	if manager == nil || manager.child == nil { return true }
	child := manager.child
	if child.surface == nil || manager.adapter == nil { return false }
	// A fallback backend or replacement adapter can expose different surface
	// formats or alpha modes; re-query capabilities instead of reusing the
	// creation-time configuration.
	if refreshed, ok := sdl3_webgpu_window_surface_configuration(
		manager, child.surface, int(child.configuration.width), int(child.configuration.height), configuration,
	); ok {
		child.configuration = refreshed
	}
	child_configuration := configuration
	child_configuration.format = child.configuration.format
	child_configuration.alphaMode = child.configuration.alphaMode
	child_configuration.width = child.configuration.width
	child_configuration.height = child.configuration.height
	return sdl3_webgpu_application_attach_presenter(
		&child.application, child.surface,
		manager.device, manager.queue, child_configuration,
	) == .Ok
}

// Destroy returns false while submitted queue work still references the child.
sdl3_webgpu_window_destroy :: proc(manager: ^SDL3_WebGPU_Window_Manager) -> bool {
	if manager == nil || manager.child == nil { return true }
	child := manager.child
	if !sdl3_webgpu_application_destroy(&child.application) { return false }
	if child.surface != nil {
		wgpu.SurfaceUnconfigure(child.surface)
		wgpu.SurfaceRelease(child.surface)
	}
	had_keyboard := child.window != nil && sdl3.GetKeyboardFocus() == child.window
	if child.window != nil { sdl3.DestroyWindow(child.window) }
	when ODIN_OS == .Darwin {
		// AppKit leaves the primary window without the keyboard, although it looks
		// active, and then spends the next press on activating it.
		if had_keyboard && manager.primary != nil && manager.primary.window != nil {
			_ = sdl3.RaiseWindow(manager.primary.window)
		}
	}
	free(child, context.allocator)
	manager.child = nil
	alicorn.application_windows_changed(sdl3_webgpu_window_runtime(manager.primary))
	manager.pending_close = false
	manager.creating = false
	return true
}

sdl3_webgpu_window_manager_destroy :: proc(
	manager: ^SDL3_WebGPU_Window_Manager,
	instance: wgpu.Instance,
	device: wgpu.Device,
	device_lost: bool,
) {
	if manager == nil { return }
	if manager.pending && manager.pending_description.on_open_failed != nil {
		manager.pending_description.on_open_failed(manager.pending_description.config.state)
	}
	sdl3_webgpu_window_clear_pending(manager)
	manager.pending_close = true
	for manager.child != nil {
		if sdl3_webgpu_window_destroy(manager) { break }
		if !device_lost && device != nil { _ = wgpu.DevicePoll(device, true) }
		if instance != nil { wgpu.InstanceProcessEvents(instance) }
		if device_lost || device == nil {
			event: sdl3.Event
			_ = sdl3.WaitEventTimeout(&event, 1)
		}
	}
}
