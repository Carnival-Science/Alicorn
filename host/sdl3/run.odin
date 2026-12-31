#+build !js

package sdl3_host

import "core:c"
import "core:fmt"
import "core:os"
import "core:sort"
import "core:strconv"
import "core:strings"
import "core:time"
import "base:runtime"
import alicorn "alicorn:runtime"
import diag "alicorn:host/diagnostics"
import presentation_host "alicorn:host/presentation"
import host_menus "alicorn:host/menus"
import host_stale_check "alicorn:host/stale_check"
import "vendor:sdl3"
import "vendor:wgpu"
import "vendor:wgpu/sdl3glue"

SDL3_WebGPU_Run_Result :: enum {
	Ok,
	Invalid_Input,
	SDL_Failure,
	WebGPU_Failure,
	Runtime_Failure,
	Presenter_Failure,
	Event_Failure,
	Device_Lost,
	Smoke_Timeout,
}

SDL3_WEBGPU_DEVICE_LOSS_POLL_INTERVAL_NS :: u64(250_000_000)
SDL3_WEBGPU_DEVICE_REQUEST_DIAGNOSTIC_NS :: u64(5_000_000_000)
// A slow adapter request is the first visible sign of the Windows D3D12
// startup stall: wgpu-hal probes every DXGI adapter with D3D12CreateDevice
// (including an unused integrated GPU) before choosing one, and under disk
// pressure the driver DLL loads for the unused adapter can take seconds. Name
// the pending operation early so a launch log identifies what blocked.
SDL3_WEBGPU_ADAPTER_REQUEST_DIAGNOSTIC_NS :: u64(2_000_000_000)

SDL3_WebGPU_Run_State :: struct {
	instance: wgpu.Instance,
	surface: wgpu.Surface,
	adapter: wgpu.Adapter,
	device: wgpu.Device,
	queue: wgpu.Queue,
	configuration: wgpu.SurfaceConfiguration,
	recovery_policy: presentation_host.WebGPU_Recovery_Policy,
	memory_config: alicorn.WebGPU_Memory_Config,
	power_preference: wgpu.PowerPreference,
	backend_candidates: [4]wgpu.BackendType,
	backend_candidate_count: int,
	backend_candidate_index: int,
	application: ^SDL3_WebGPU_Application,
	windows: ^SDL3_WebGPU_Window_Manager,
	adapter_complete: bool,
	device_complete: bool,
	adapter_pending: bool,
	device_pending: bool,
	device_request_future: wgpu.Future,
	adapter_request_started_ns: u64,
	adapter_request_slow_reported: bool,
	device_request_started_ns: u64,
	device_request_slow_reported: bool,
	device_lost_callback_pending: bool,
	fallback_requested: bool,
	failed: bool,
	closing: bool,
	device_lost: bool,
	// Goes up before a device is released. Its loss callback carries the value it
	// was requested with, so a late report cannot condemn the replacement.
	device_generation: u64,
	device_loss_reported: bool,
	recovery_active: bool,
	recovery_draining: bool,
	recovery_terminal_failure: bool,
	last_now_ns: u64,
	adapter_status: wgpu.RequestAdapterStatus,
	device_status: wgpu.RequestDeviceStatus,
	device_loss_reason: wgpu.DeviceLostReason,
	width_px: u32,
	height_px: u32,
	next_wgpu_poll_ns: u64,
	// Issue #292 startup attribution. All fields are monotonic elapsed
	// nanoseconds from the host entry origin, captured only for reporting.
	startup_origin: time.Tick,
	startup_origin_unix_ns: u64,
	startup_sdl_init_ns: u64,
	startup_window_create_ns: u64,
	startup_instance_create_ns: u64,
	startup_surface_create_ns: u64,
	startup_adapter_request_ns: u64,
	startup_adapter_ready_ns: u64,
	startup_device_request_ns: u64,
	startup_device_ready_ns: u64,
	startup_adapter_details_ns: u64,
	startup_application_init_ns: u64,
	startup_window_shown_ns: u64,
	startup_first_present_ns: u64,
	startup_first_input_ready_ns: u64,
	startup_first_interactive_ns: u64,
}

@(private)
sdl3_webgpu_startup_elapsed_ns :: proc(state: ^SDL3_WebGPU_Run_State) -> u64 {
	if state == nil { return 0 }
	return u64(time.duration_nanoseconds(time.tick_since(state.startup_origin)))
}

@(private)
sdl3_webgpu_startup_note_interactive :: proc(state: ^SDL3_WebGPU_Run_State) {
	if state == nil { return }
	if state.startup_first_interactive_ns == 0 &&
	   state.startup_first_present_ns != 0 && state.startup_first_input_ready_ns != 0 {
		state.startup_first_interactive_ns = sdl3_webgpu_startup_elapsed_ns(state)
	}
}

@(private)
sdl3_webgpu_run_adapter_callback :: proc "c" (
	status: wgpu.RequestAdapterStatus,
	adapter: wgpu.Adapter,
	message: wgpu.StringView,
	userdata1, _userdata2: rawptr,
) {
	state := cast(^SDL3_WebGPU_Run_State)userdata1
	if state == nil { return }
	context = runtime.default_context()
	state.adapter_pending = false
	state.adapter_complete = true
	state.adapter_status = status
	if status != .Success || adapter == nil {
		fmt.printf("[alicorn-webgpu] adapter callback status=%v adapter_present=%v message=%s\n", status, adapter != nil, message)
		if adapter != nil { wgpu.AdapterRelease(adapter) }
		if state.backend_candidate_index+1 < state.backend_candidate_count {
			state.backend_candidate_index += 1
			state.adapter_complete = false
			state.fallback_requested = true
			fmt.printf("[alicorn-webgpu] adapter fallback backend=%v\n",
				state.backend_candidates[state.backend_candidate_index])
			return
		}
		state.failed = true
		return
	}
	state.adapter = adapter
	if state.startup_adapter_ready_ns == 0 {
		state.startup_adapter_ready_ns = sdl3_webgpu_startup_elapsed_ns(state)
	}
	if state.windows != nil { state.windows.adapter = adapter }

	caps, caps_status := wgpu.SurfaceGetCapabilities(state.surface, adapter)
	if caps_status != .Success || caps.formatCount == 0 || caps.alphaModeCount == 0 {
		fmt.printf("[alicorn-webgpu] surface capabilities failed status=%v formats=%d alpha_modes=%d\n",
			caps_status, caps.formatCount, caps.alphaModeCount)
		if caps_status == .Success { wgpu.SurfaceCapabilitiesFreeMembers(caps) }
		state.failed = true
		return
	}
	state.configuration.format = caps.formats[0]
	if selected, selected_ok := presentation_host.hosted_presentation_format(caps.formats[:caps.formatCount]); selected_ok {
		state.configuration.format = selected
	}
	state.configuration.alphaMode = caps.alphaModes[0]
	for i in 0..<int(caps.alphaModeCount) {
		if caps.alphaModes[i] == .Opaque {
			state.configuration.alphaMode = .Opaque
			break
		}
	}
	wgpu.SurfaceCapabilitiesFreeMembers(caps)

	sdl3_webgpu_run_request_device(state)
}

// SDL's Windows backend converts the remaining nanosecond timeout to a Win32
// millisecond wait by truncating it. Once a deadline is a fraction of a
// millisecond away, the OS wait becomes zero milliseconds and the host
// re-enters its loop for the last fraction of every sampling interval. One
// millisecond of slack keeps deadline waits event-driven with a bounded late
// wake. This mirrors native/sdl_gpu's
// native_event_wait_windows_timeout_ms, which exists for the same reason.
@(private)
sdl3_webgpu_run_wait_timeout_ms :: proc(timeout_ms: int) -> int {
	when ODIN_OS == .Windows {
		if timeout_ms > 0 && timeout_ms < 0x7fff_ffff { return timeout_ms+1 }
	}
	return timeout_ms
}

@(private)
sdl3_webgpu_run_request_device :: proc(state: ^SDL3_WebGPU_Run_State) {
	if state == nil || state.adapter == nil { return }
	state.device_complete = false
	state.device_pending = true
	state.device_lost_callback_pending = true
	state.device_request_started_ns = u64(sdl3.GetTicksNS())
	state.device_request_slow_reported = false
	if state.startup_device_request_ns == 0 {
		state.startup_device_request_ns = sdl3_webgpu_startup_elapsed_ns(state)
	}
	device_limits := sdl3_webgpu_run_device_limits(state.memory_config)
	sdl3_webgpu_run_link_device_limits(&device_limits)
	device_descriptor := wgpu.DeviceDescriptor{
		label = "Alicorn native WebGPU device",
		requiredLimits = &device_limits.limits,
		deviceLostCallbackInfo = {
			mode = .AllowProcessEvents,
			callback = sdl3_webgpu_run_device_lost_callback,
			userdata1 = rawptr(state),
			userdata2 = rawptr(uintptr(state.device_generation)),
		},
		uncapturedErrorCallbackInfo = {
			callback = sdl3_webgpu_run_uncaptured_error_callback,
			userdata1 = rawptr(state),
		},
	}
	fmt.println("[alicorn-webgpu] device request begin")
	state.device_request_future = wgpu.AdapterRequestDevice(state.adapter, &device_descriptor, {
		mode = .AllowProcessEvents,
		callback = sdl3_webgpu_run_device_callback,
		userdata1 = rawptr(state),
	})
	fmt.printf("[alicorn-webgpu] device request returned future=%d\n", state.device_request_future.id)
}

@(private)
sdl3_webgpu_run_request_adapter_attempt :: proc(state: ^SDL3_WebGPU_Run_State) {
	if state == nil || state.instance == nil || state.surface == nil || state.backend_candidate_count <= 0 ||
	   state.backend_candidate_index < 0 || state.backend_candidate_index >= state.backend_candidate_count {
		return
	}
	state.failed = false
	state.adapter_complete = false
	state.device_complete = false
	state.adapter_pending = true
	state.adapter_request_started_ns = u64(sdl3.GetTicksNS())
	state.adapter_request_slow_reported = false
	if state.startup_adapter_request_ns == 0 {
		state.startup_adapter_request_ns = sdl3_webgpu_startup_elapsed_ns(state)
	}
	backend := state.backend_candidates[state.backend_candidate_index]
	_ = wgpu.InstanceRequestAdapter(state.instance, &wgpu.RequestAdapterOptions{
		compatibleSurface = state.surface,
		powerPreference = state.power_preference,
		backendType = backend,
	}, {
		mode = .AllowProcessEvents,
		callback = sdl3_webgpu_run_adapter_callback,
		userdata1 = rawptr(state),
	})
}

// sdl3_webgpu_run_rebuild_instance_for_fallback releases the primary-only
// instance and creates a fresh instance for the next backend candidate. Surfaces
// are recreated because they belong to the instance; secondary-window surfaces
// are recreated when a recovery attempt falls back.
@(private)
sdl3_webgpu_run_rebuild_instance_for_fallback :: proc(
	state: ^SDL3_WebGPU_Run_State,
	primary_window: ^sdl3.Window,
	window_manager: ^SDL3_WebGPU_Window_Manager,
) -> bool {
	if state == nil || primary_window == nil || state.backend_candidate_index < 0 ||
	   state.backend_candidate_index >= state.backend_candidate_count {
		return false
	}
	backend := state.backend_candidates[state.backend_candidate_index]
	if state.surface != nil {
		wgpu.SurfaceUnconfigure(state.surface)
		wgpu.SurfaceRelease(state.surface)
		state.surface = nil
	}
	if window_manager != nil && window_manager.child != nil {
		child := window_manager.child
		if child.surface != nil {
			wgpu.SurfaceUnconfigure(child.surface)
			wgpu.SurfaceRelease(child.surface)
			child.surface = nil
		}
	}
	if state.instance != nil {
		wgpu.InstanceRelease(state.instance)
		state.instance = nil
	}
	instance_backends := sdl3_webgpu_run_instance_backends_for_candidate(backend)
	instance_extras := sdl3_webgpu_run_instance_extras(instance_backends)
	instance_descriptor := wgpu.InstanceDescriptor{nextInChain=&instance_extras.chain}
	fmt.printf("[alicorn-webgpu] fallback instance backend=%v enabled_backends=%v\n", backend, instance_backends)
	state.instance = wgpu.CreateInstance(&instance_descriptor)
	if state.instance == nil { return false }
	if window_manager != nil { window_manager.instance = state.instance }
	state.surface = sdl3glue.GetSurface(state.instance, primary_window)
	if state.surface == nil { return false }
	if window_manager != nil && window_manager.child != nil {
		if !sdl3_webgpu_window_recreate_surface_after_device_loss(window_manager) { return false }
	}
	return true
}

@(private)
sdl3_webgpu_run_request_adapter :: proc(state: ^SDL3_WebGPU_Run_State, recovery: bool) -> bool {
	if state == nil || state.instance == nil || state.surface == nil || state.adapter_pending || state.device_pending {
		return false
	}
	if recovery && !presentation_host.webgpu_recovery_attempt_begin(&state.recovery_policy, state.last_now_ns) {
		return false
	}
	state.backend_candidate_index = 0
	if recovery && sdl3_webgpu_run_test_fail_recovery_attempt() {
		state.adapter_complete = true
		state.failed = true
		return true
	}
	sdl3_webgpu_run_request_adapter_attempt(state)
	return true
}

@(private)
sdl3_webgpu_run_device_callback :: proc "c" (
	status: wgpu.RequestDeviceStatus,
	device: wgpu.Device,
	message: wgpu.StringView,
	userdata1, _userdata2: rawptr,
) {
	state := cast(^SDL3_WebGPU_Run_State)userdata1
	if state == nil { return }
	context = runtime.default_context()
	state.device_pending = false
	state.device_complete = true
	state.device_status = status
	fmt.printf("[alicorn-webgpu] device callback status=%v device_present=%v message=%s\n", status, device != nil, message)
	if status != .Success || device == nil {
		if device != nil {
			state.device = device
			state.recovery_terminal_failure = true
		} else {
			state.device_lost_callback_pending = false
		}
		state.failed = true
		return
	}
	state.device = device
	if state.startup_device_ready_ns == 0 {
		state.startup_device_ready_ns = sdl3_webgpu_startup_elapsed_ns(state)
	}
	state.queue = wgpu.DeviceGetQueue(device)
	if state.queue == nil {
		state.failed = true
		state.recovery_terminal_failure = true
		return
	}
	state.configuration.device = device
	if state.windows != nil {
		state.windows.device = device
		state.windows.queue = state.queue
	}
}

@(private)
sdl3_webgpu_run_device_lost_callback :: proc "c" (
	_device: ^wgpu.Device,
	reason: wgpu.DeviceLostReason,
	_message: wgpu.StringView,
	userdata1, userdata2: rawptr,
) {
	state := cast(^SDL3_WebGPU_Run_State)userdata1
	if state == nil || state.closing || u64(uintptr(userdata2)) != state.device_generation { return }
	context = runtime.default_context()
	sdl3_webgpu_run_test_trace_loss(reason, _message)
	state.device_lost = true
	state.device_loss_reported = true
	state.device_loss_reason = reason
	state.device_lost_callback_pending = false
	if state.application != nil {
		sdl3_webgpu_application_mark_device_lost(state.application)
	}
	sdl3_webgpu_window_mark_device_lost(state.windows)
	if !presentation_host.webgpu_device_loss_should_recover(reason) {
		if !state.closing { state.recovery_terminal_failure = true }
		return
	}
	if !state.recovery_active {
		presentation_host.webgpu_recovery_begin(&state.recovery_policy, state.last_now_ns)
	}
	state.recovery_active = true
	state.recovery_draining = true
}

@(private)
sdl3_webgpu_run_uncaptured_error_callback :: proc "c" (
	_device: ^wgpu.Device,
	error_type: wgpu.ErrorType,
	message: wgpu.StringView,
	userdata1, _userdata2: rawptr,
) {
	state := cast(^SDL3_WebGPU_Run_State)userdata1
	if state == nil { return }
	context = runtime.default_context()
	// The DeviceLost callback owns recovery. This callback replaces wgpu-native's
	// default panic handler while preserving an actionable diagnostic.
	fmt.printf("[alicorn-webgpu] uncaptured device error type=%v message=%s\n", error_type, message)
}

@(private)
sdl3_webgpu_run_requested_backend :: proc() -> (backend: wgpu.BackendType, valid: bool) {
	return sdl3_webgpu_run_requested_backend_from_args(os.args)
}

@(private)
sdl3_webgpu_run_timing_requested :: proc() -> bool {
	for argument in os.args {
		if argument == "--timings" { return true }
	}
	return false
}

SDL3_WEBGPU_SMOKE_TIMEOUT_NS :: u64(15_000_000_000)
// Matches the SDL_GPU host's bounded smoke exit: the application keeps its
// ordinary event loop for three seconds so worker results can be adopted and
// asserted before shutdown. --smoke-hold-ms extends the idle hold past that.
SDL3_WEBGPU_SMOKE_MIN_NS :: u64(3_000_000_000)

// sdl3_webgpu_run_smoke_timeout_reason names the first smoke success condition
// that is still unmet. results counts the primary window's presentation
// attempts by outcome, which separates a window the system would not let draw
// (Hidden, Suspended) from GPU work that never finished.
@(private)
sdl3_webgpu_run_smoke_timeout_reason :: proc(
	recovering, did_present, child_complete, hold_complete, in_flight: bool,
	results: [presentation_host.Hosted_Surface_Result]u64,
	allocator := context.temp_allocator,
) -> string {
	if recovering { return "the WebGPU device was lost and not yet recovered" }
	if !did_present {
		builder := strings.builder_make(allocator)
		strings.write_string(&builder, "no frame was presented; attempts by result:")
		attempted := false
		for count, result in results {
			if count == 0 { continue }
			attempted = true
			fmt.sbprintf(&builder, " %v=%d", result, count)
		}
		if !attempted { strings.write_string(&builder, " none") }
		if results[.Hidden] > 0 || results[.Suspended] > 0 {
			strings.write_string(&builder,
				". The window was not visible to the system: check that it is not fully covered or on " +
				"another Space, and that the display is awake and unlocked")
		}
		return strings.to_string(builder)
	}
	if !child_complete { return "the secondary window had not presented a frame with its GPU work finished" }
	if !hold_complete { return "--smoke-hold-ms had not elapsed since the last presented frame" }
	if in_flight { return "a frame was presented, but submitted GPU work never finished" }
	return "every condition was met only after the deadline"
}

// sdl3_webgpu_run_smoke_hold_ns reads an optional idle hold for bounded smoke
// runs. When nonzero, --smoke exits only after the last presented frame has
// been idle for that long, so a benchmark can observe an idle window instead of
// stopping on the first presented frame.
@(private)
sdl3_webgpu_run_smoke_hold_ns :: proc() -> u64 {
	for argument in os.args {
		if !strings.has_prefix(argument, "--smoke-hold-ms=") { continue }
		value := strings.trim_prefix(argument, "--smoke-hold-ms=")
		milliseconds, ok := strconv.parse_u64(value)
		if !ok || milliseconds > 60_000 { return 0 }
		return milliseconds * 1_000_000
	}
	return 0
}

// sdl3_webgpu_run_idle_validation_ns reads the native host's bounded idle
// validation argument. --idle-validation-seconds=2 is the default for package
// smoke tests and scripted example runs; it exits cleanly after the delay even
// when no input arrives. --idle-proof-seconds is the legacy spelling.
@(private)
sdl3_webgpu_run_idle_validation_ns :: proc() -> u64 {
	for argument in os.args {
		prefix := "--idle-validation-seconds="
		if strings.has_prefix(argument, "--idle-proof-seconds=") {
			prefix = "--idle-proof-seconds="
		}
		if !strings.has_prefix(argument, prefix) { continue }
		seconds, ok := strconv.parse_u64(strings.trim_prefix(argument, prefix))
		if !ok || seconds == 0 || seconds > 3600 { return 0 }
		return seconds * 1_000_000_000
	}
	return 0
}

@(private)
sdl3_webgpu_run_loss_injection_requested :: proc() -> bool {
	for argument in os.args {
		if argument == "--test-simulate-unexpected-device-loss" { return true }
	}
	return false
}

// sdl3_webgpu_run_test_loss_count repeats either device-loss injection. Losses
// are at least SDL3_WEBGPU_TEST_LOSS_FRAME_GAP presented frames apart, so each
// one hits a device whose resources are uploaded again.
SDL3_WEBGPU_TEST_LOSS_FRAME_GAP :: u64(30)

@(private)
sdl3_webgpu_run_test_loss_count :: proc() -> int {
	for argument in os.args {
		if !strings.has_prefix(argument, "--test-device-loss-count=") { continue }
		count, ok := strconv.parse_int(strings.trim_prefix(argument, "--test-device-loss-count="))
		if ok && count > 0 { return count }
	}
	return 1
}

// --test-device-loss-needs-secondary holds each loss until the secondary window
// is open and has presented on the current device, so both presenters lose it.
@(private)
sdl3_webgpu_run_test_loss_needs_secondary :: proc() -> bool {
	for argument in os.args {
		if argument == "--test-device-loss-needs-secondary" { return true }
	}
	return false
}

// sdl3_webgpu_run_live_resize_trace_requested enables one line per frame the
// modal move/size loop presents. The scripted drag fixture parses those lines to
// prove frames land during a drag; it is a test seam, not a product feature.
@(private)
sdl3_webgpu_run_live_resize_trace_requested :: proc() -> bool {
	for argument in os.args {
		if argument == "--test-live-resize-trace" { return true }
	}
	return false
}

// sdl3_webgpu_run_diagnostics_test_requested enables a deterministic host
// self-test for the shared diagnostics wiring. It invokes the same F10/F11/F12
// handlers the window dispatches, so automated validation does not depend on
// window focus or synthetic input. It is a test seam, not a product feature.
@(private)
sdl3_webgpu_run_diagnostics_test_requested :: proc() -> bool {
	for argument in os.args {
		if argument == "--test-diagnostics-sequence" { return true }
	}
	return false
}

// sdl3_webgpu_run_encode_failure_test_requested injects one presentation-
// boundary encode failure after the first frame. The host must then still write
// a diagnostics bundle (retained state, pending commands, counters) before it
// reports the failure.
@(private)
sdl3_webgpu_run_encode_failure_test_requested :: proc() -> bool {
	for argument in os.args {
		if argument == "--test-diagnostics-present-failure" { return true }
	}
	return false
}

@(private)
sdl3_webgpu_run_timing_percentiles :: proc(samples: []u64) -> (p50, p95, p99: u64) {
	if len(samples) == 0 { return }
	sort.quick_sort(samples)
	return samples[int(0.50*f64(len(samples)-1))],
		samples[int(0.95*f64(len(samples)-1))],
		samples[int(0.99*f64(len(samples)-1))]
}

@(private)
sdl3_webgpu_run_report_timing :: proc(application: ^SDL3_WebGPU_Application) {
	if application == nil { return }
	samples: [presentation_host.HOSTED_SURFACE_TIMING_SAMPLE_CAPACITY]presentation_host.Hosted_Surface_Timing_Sample
	count := presentation_host.hosted_surface_presenter_take_timing_samples(
		&application.presenter, samples[:],
	)
	overwritten := presentation_host.hosted_surface_presenter_timing_overwritten(&application.presenter)
	runtime_step, acquire, encode, submit, present, step_to_present: [presentation_host.HOSTED_SURFACE_TIMING_SAMPLE_CAPACITY]u64
	input_to_submit: [presentation_host.HOSTED_SURFACE_TIMING_SAMPLE_CAPACITY]u64
	input_count := 0
	for i in 0..<count {
		sample := samples[i]
		runtime_step[i] = sample.runtime_step_ns
		acquire[i] = sample.surface_acquire_ns
		encode[i] = sample.renderer_encode_ns
		submit[i] = sample.queue_submit_ns
		present[i] = sample.surface_present_ns
		step_to_present[i] = sample.step_to_present_ns
		if sample.input_to_submit_ns != 0 {
			input_to_submit[input_count] = sample.input_to_submit_ns
			input_count += 1
		}
		if sample.input_count > 0 {
			fmt.printf("[alicorn-input-batch] first=%d last=%d count=%d kind=%d submission=%d revision=%d input_to_submit_ns=%d input_qpc=%d present_start_qpc=%d present_end_qpc=%d qpc_frequency=%d\n",
				sample.input_first_id, sample.input_last_id, sample.input_count, sample.input_kind,
				sample.submission_serial, sample.display_revision, sample.input_to_submit_ns,
				sample.input_qpc, sample.present_start_qpc, sample.present_end_qpc, sample.qpc_frequency)
		}
	}
	runtime_p50, runtime_p95, runtime_p99 := sdl3_webgpu_run_timing_percentiles(runtime_step[:count])
	acquire_p50, acquire_p95, acquire_p99 := sdl3_webgpu_run_timing_percentiles(acquire[:count])
	encode_p50, encode_p95, encode_p99 := sdl3_webgpu_run_timing_percentiles(encode[:count])
	submit_p50, submit_p95, submit_p99 := sdl3_webgpu_run_timing_percentiles(submit[:count])
	present_p50, present_p95, present_p99 := sdl3_webgpu_run_timing_percentiles(present[:count])
	whole_p50, whole_p95, whole_p99 := sdl3_webgpu_run_timing_percentiles(step_to_present[:count])
	input_p50, input_p95, input_p99 := sdl3_webgpu_run_timing_percentiles(input_to_submit[:input_count])
	fmt.printf("[alicorn-webgpu-timing] samples=%d overwritten=%d metric=CPU_wall_time_not_GPU_execution_or_scanout\n", count, overwritten)
	fmt.printf("[alicorn-webgpu-timing] runtime_step_ns_p50=%d runtime_step_ns_p95=%d runtime_step_ns_p99=%d surface_acquire_ns_p50=%d surface_acquire_ns_p95=%d surface_acquire_ns_p99=%d renderer_encode_ns_p50=%d renderer_encode_ns_p95=%d renderer_encode_ns_p99=%d\n",
		runtime_p50, runtime_p95, runtime_p99, acquire_p50, acquire_p95, acquire_p99,
		encode_p50, encode_p95, encode_p99)
	fmt.printf("[alicorn-webgpu-timing] queue_submit_ns_p50=%d queue_submit_ns_p95=%d queue_submit_ns_p99=%d surface_present_call_ns_p50=%d surface_present_call_ns_p95=%d surface_present_call_ns_p99=%d step_to_present_ns_p50=%d step_to_present_ns_p95=%d step_to_present_ns_p99=%d input_samples=%d input_to_submit_ns_p50=%d input_to_submit_ns_p95=%d input_to_submit_ns_p99=%d\n",
		submit_p50, submit_p95, submit_p99, present_p50, present_p95, present_p99,
		whole_p50, whole_p95, whole_p99, input_count, input_p50, input_p95, input_p99)
}

// sdl3_webgpu_run_report_workload prints retained-work counters and host loop
// activity once at exit. The renderer snapshot is read after the last
// submission, so it adds no work to the measured frame path.
@(private)
sdl3_webgpu_run_report_workload :: proc(
	application: ^SDL3_WebGPU_Application,
	presentations, wake_events, steps, no_frame_steps, zero_timeout_iterations: u64,
	idle_after_last_present_ns: u64,
) {
	if application == nil { return }
	fmt.printf(
		"[alicorn-webgpu-workload] frames_presented=%d wake_events=%d steps=%d no_frame_steps=%d zero_timeout_iterations=%d idle_after_last_present_ns=%d\n",
		presentations, wake_events, steps, no_frame_steps, zero_timeout_iterations,
		idle_after_last_present_ns,
	)
	stats, ok := presentation_host.hosted_surface_presenter_renderer_stats(&application.presenter)
	if !ok { return }
	fmt.printf(
		"[alicorn-webgpu-workload] prepared_commands=%d solid_mesh_rebuilds=%d solid_vertex_uploads=%d solid_vertex_upload_bytes=%d solid_transform_uploads=%d solid_transform_upload_bytes=%d solid_viewport_uploads=%d\n",
		stats.prepared_commands,
		stats.solid.mesh_rebuilds, stats.solid.vertex_uploads, stats.solid.vertex_upload_bytes,
		stats.solid.transform_uploads, stats.solid.transform_upload_bytes, stats.solid.viewport_uploads,
	)
	fmt.printf(
		"[alicorn-webgpu-workload] text_mesh_rebuilds=%d text_vertex_uploads=%d text_vertex_upload_bytes=%d text_transform_uploads=%d text_viewport_uploads=%d text_atlas_uploads=%d text_atlas_upload_bytes=%d\n",
		stats.text.mesh_rebuilds, stats.text.vertex_uploads, stats.text.vertex_upload_bytes,
		stats.text.transform_uploads, stats.text.viewport_uploads,
		stats.text.atlas_uploads, stats.text.atlas_upload_bytes,
	)
	fmt.printf(
		"[alicorn-webgpu-workload] icon_mesh_rebuilds=%d icon_mesh_cache_hits=%d icon_vertex_uploads=%d icon_vertex_upload_bytes=%d icon_atlas_uploads=%d icon_atlas_upload_bytes=%d image_mesh_rebuilds=%d image_vertex_uploads=%d image_texture_uploads=%d image_texture_upload_bytes=%d\n",
		stats.icons.mesh_rebuilds, stats.icons.mesh_cache_hits, stats.icons.vertex_uploads,
		stats.icons.vertex_upload_bytes, stats.icons.atlas_uploads, stats.icons.atlas_upload_bytes,
		stats.images.mesh_rebuilds, stats.images.vertex_uploads,
		stats.images.texture_uploads, stats.images.texture_upload_bytes,
	)
	fmt.printf(
		"[alicorn-webgpu-workload] surface_mesh_rebuilds=%d surface_mesh_cache_hits=%d surface_vertex_uploads=%d surface_vertex_upload_bytes=%d surface_instance_uploads=%d surface_instance_cache_hits=%d surface_viewport_uploads=%d\n",
		stats.surfaces.mesh_rebuilds, stats.surfaces.mesh_cache_hits,
		stats.surfaces.vertex_uploads, stats.surfaces.vertex_upload_bytes,
		stats.surfaces.instance_uploads, stats.surfaces.instance_cache_hits,
		stats.surfaces.viewport_uploads,
	)
}

@(private)
sdl3_webgpu_run_dispatch_event :: proc(
	application: ^SDL3_WebGPU_Application,
	event: sdl3.Event,
) -> SDL3_WebGPU_Application_Event_Result {
	if application == nil { return .Failure }
	input_event := false
	#partial switch event.type {
	case .KEY_DOWN, .KEY_UP, .TEXT_INPUT, .TEXT_EDITING, .MOUSE_MOTION,
	     .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP, .MOUSE_WHEEL:
		input_event = true
	case:
	}
	result := sdl3_webgpu_application_handle_event(application, event)
	if input_event && result == .Handled {
		timestamp := event_input_timestamp_ns(event)
		now := u64(sdl3.GetTicksNS())
		age: u64
		valid_timestamp := timestamp != 0 && timestamp <= now
		if valid_timestamp { age = now-timestamp }
		presentation_host.hosted_surface_presenter_note_input(&application.presenter, age, u32(event.type), valid_timestamp)
	}
	return result
}

@(private)
sdl3_webgpu_run_application_has_pending_work :: proc(application: ^SDL3_WebGPU_Application) -> bool {
	if application == nil || !application.initialized { return false }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return false }
	return rt.invalidated || alicorn.frame_needs_submission(rt)
}

// sdl3_webgpu_run_description_requested reports work that arrived after this
// turn's step: dialog results, menu commands and events drained by the pump. The
// loop must describe it now rather than wait for the next event. A window whose
// presenter is gone cannot step, so its request must not keep the loop awake.
@(private)
sdl3_webgpu_run_description_requested :: proc(application: ^SDL3_WebGPU_Application) -> bool {
	if application == nil || !application.initialized ||
	   application.presenter.state == nil || application.presenter_device_lost { return false }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	return status == .Ok && rt.invalidated
}

@(private)
sdl3_webgpu_run_release_state :: proc(state: ^SDL3_WebGPU_Run_State) {
	if state == nil { return }
	state.closing = true
	if state.surface != nil {
		wgpu.SurfaceUnconfigure(state.surface)
		wgpu.SurfaceRelease(state.surface)
		state.surface = nil
	}
	sdl3_webgpu_run_release_device_handles(state, !state.device_lost)
	if state.instance != nil {
		wgpu.InstanceRelease(state.instance)
		state.instance = nil
	}
}

@(private)
sdl3_webgpu_run_destroy_windows :: proc(data: rawptr) {
	state := cast(^SDL3_WebGPU_Run_State)data
	if state == nil || state.windows == nil { return }
	sdl3_webgpu_window_manager_destroy(
		state.windows, state.instance, state.device, state.device_lost,
	)
}

@(private)
sdl3_webgpu_run_release_device_handles :: proc(state: ^SDL3_WebGPU_Run_State, destroy_device: bool) {
	if state == nil { return }
	// wgpu-native can report this device destroyed or lost while it is released.
	state.device_generation += 1
	if state.queue != nil {
		wgpu.QueueRelease(state.queue)
		state.queue = nil
	}
	if state.device != nil {
		if destroy_device && !state.device_lost { wgpu.DeviceDestroy(state.device) }
		if !state.device_lost {
			_ = wgpu.DevicePoll(state.device, true)
			if state.instance != nil { wgpu.InstanceProcessEvents(state.instance) }
		}
		wgpu.DeviceRelease(state.device)
		state.device = nil
	}
	if state.adapter != nil {
		wgpu.AdapterRelease(state.adapter)
		state.adapter = nil
	}
}

@(private)
sdl3_webgpu_run_destroy_application :: proc(
	application: ^SDL3_WebGPU_Application,
	state: ^SDL3_WebGPU_Run_State,
) {
	if application == nil || !application.initialized { return }
	for !sdl3_webgpu_application_destroy(application) {
		if sdl3_webgpu_application_has_in_flight(application) && state.device != nil {
			// Blocking is restricted to shutdown, after new submissions stop, so
			// the nonblocking presenter can retire its final queue serial safely.
			_ = wgpu.DevicePoll(state.device, true)
			if state.instance != nil { wgpu.InstanceProcessEvents(state.instance) }
		} else {
			event: sdl3.Event
			_ = sdl3.WaitEventTimeout(&event, 1)
		}
	}
}

@(private)
sdl3_webgpu_run_recovery_step :: proc(
	state: ^SDL3_WebGPU_Run_State,
	application: ^SDL3_WebGPU_Application,
	now_ns: u64,
) -> bool {
	if state == nil || !state.recovery_active { return false }
	state.last_now_ns = now_ns
	if state.recovery_terminal_failure { return true }
	if state.fallback_requested {
		state.fallback_requested = false
		state.adapter = nil
		if state.windows == nil || state.windows.primary_window == nil { return true }
		if !sdl3_webgpu_run_rebuild_instance_for_fallback(state, state.windows.primary_window, state.windows) {
			return true
		}
		sdl3_webgpu_run_request_adapter_attempt(state)
		return false
	}

	if state.recovery_draining {
		// Do not retire the old device or start another request while a bootstrap
		// callback or submitted-frame completion still refers to the old state.
		if state.adapter_pending || state.device_pending { return false }
		if application != nil && application.initialized && application.presenter_device_lost &&
		   !sdl3_webgpu_application_detach_lost_presenter(application) {
			return false
		}
		if !sdl3_webgpu_window_detach_lost_presenter(state.windows) { return false }
		// Surface configurations are device-bound. Recreate native WebGPU
		// surfaces as well as presenters so a replacement device cannot acquire
		// a stale swapchain texture owned by the lost device.
		if state.surface != nil {
			wgpu.SurfaceUnconfigure(state.surface)
			wgpu.SurfaceRelease(state.surface)
			state.surface = nil
		}
		if state.windows == nil || state.windows.primary_window == nil || state.instance == nil {
			state.recovery_terminal_failure = true
			return true
		}
		state.surface = sdl3glue.GetSurface(state.instance, state.windows.primary_window)
		if state.surface == nil || !sdl3_webgpu_window_recreate_surface_after_device_loss(state.windows) {
			state.recovery_terminal_failure = true
			return true
		}
		sdl3_webgpu_run_release_device_handles(state, false)
		sdl3_webgpu_run_test_report_lifetime(state, application, "released")
		state.device_lost = false
		state.device_loss_reason = {}
		state.recovery_draining = false
		if state.recovery_policy.attempt_pending {
			if !presentation_host.webgpu_recovery_attempt_failed(&state.recovery_policy, now_ns) {
				state.recovery_active = false
				return true
			}
		} else {
			state.recovery_policy.retry_at_ns = now_ns
		}
	}

	if state.failed {
		if state.recovery_terminal_failure { return true }
		sdl3_webgpu_run_release_device_handles(state, !state.device_lost)
		state.failed = false
		if !presentation_host.webgpu_recovery_attempt_failed(&state.recovery_policy, now_ns) {
			state.recovery_active = false
			return true
		}
		return false
	}

	if state.device != nil && state.queue != nil && !state.adapter_pending && !state.device_pending {
		if state.device_lost {
			state.recovery_draining = true
			return false
		}
		if application == nil || !application.initialized {
			state.recovery_terminal_failure = true
			return true
		}
		if result := sdl3_webgpu_application_attach_presenter(
			application,
			state.surface,
			state.device,
			state.queue,
			state.configuration,
		); result != .Ok {
			fmt.eprintln("[alicorn-webgpu] presenter reattach failed", result)
			state.recovery_terminal_failure = true
			return true
		}
		if state.windows != nil {
			state.windows.device = state.device
			state.windows.queue = state.queue
			if !sdl3_webgpu_window_attach_presenter(state.windows, state.configuration) {
				fmt.eprintln("[alicorn-webgpu] secondary presenter reattach failed")
				state.recovery_terminal_failure = true
				return true
			}
		}
		state.recovery_active = false
		state.device_lost = false
		presentation_host.webgpu_recovery_succeed(&state.recovery_policy)
		sdl3_webgpu_run_test_trace("replacement device and presenters reattached")
		sdl3_webgpu_run_test_trace_motion(application, "after-recovery-reattach")
		fmt.println("[alicorn-webgpu] WebGPU device recovered; retained application state preserved")
		return false
	}

	if presentation_host.webgpu_recovery_attempt_due(&state.recovery_policy, now_ns) {
		if !sdl3_webgpu_run_request_adapter(state, true) {
			state.recovery_terminal_failure = true
			return true
		}
		fmt.printf("[alicorn-webgpu] recovery attempt %d/%d started\n",
			state.recovery_policy.attempts,
			presentation_host.WEBGPU_RECOVERY_MAX_ATTEMPTS,
		)
	}
	return false
}

@(private)
sdl3_webgpu_run_request_quit :: proc(data: rawptr) {
	if data != nil { (cast(^bool)data)^ = true }
}

// sdl3_webgpu_run owns the ordinary SDL3 window and WebGPU bootstrap while
// reusing the same Hosted_Runtime coordinator and WebGPU surface presenter as
// the feasibility fixture. It is an opt-in migration path; ui.run remains on
// the reference SDL_GPU backend until native acceptance is complete.
sdl3_webgpu_run :: proc(
	hosted_config: alicorn.Hosted_Runtime_Config,
	title: string = "Alicorn",
	width: int = 720,
	height: int = 480,
	smoke: bool = false,
	clear_color: wgpu.Color = {0.04, 0.06, 0.08, 1},
) -> SDL3_WebGPU_Run_Result {
	startup_origin_tick := time.tick_now()
	startup_origin_unix_ns := u64(time.time_to_unix_nano(time.now()))
	timing_report := sdl3_webgpu_run_timing_requested()
	if hosted_config.render == nil || width <= 0 || height <= 0 { return .Invalid_Input }
	requested_backend, backend_valid := sdl3_webgpu_run_requested_backend()
	if !backend_valid { return .Invalid_Input }
	memory_config, memory_valid := sdl3_webgpu_run_resolve_memory_config(
		os.args, hosted_config.webgpu_memory,
	)
	if !memory_valid { return .Invalid_Input }
	power_preference, power_valid := sdl3_webgpu_run_power_preference_from_args(os.args)
	if !power_valid { return .Invalid_Input }
	backend_plan, backend_plan_valid := sdl3_webgpu_run_backend_plan(
		memory_config.backend_policy, requested_backend,
	)
	if !backend_plan_valid { return .Invalid_Input }
	when ODIN_OS != .Darwin {
		// SDL drops the press that activates a window. Elsewhere than on macOS people
		// expect it to act, and a file is dragged out while another program is active.
		// An environment override wins, so a refusal here is not an error.
		_ = sdl3.SetHint(sdl3.HINT_MOUSE_FOCUS_CLICKTHROUGH, "1")
	}
	if !sdl3.SetHint(sdl3.HINT_IME_IMPLEMENTED_UI, "composition") { return .SDL_Failure }
	when ODIN_OS == .Darwin {
		if !sdl3.SetHint(sdl3.HINT_MAC_SCROLL_MOMENTUM, "1") &&
		   sdl3.GetHint(sdl3.HINT_MAC_SCROLL_MOMENTUM) == nil {
			return .SDL_Failure
		}
	}
	if !sdl3.Init({.VIDEO}) { return .SDL_Failure }
	defer sdl3.Quit()
	startup_sdl_init_ns := u64(time.duration_nanoseconds(time.tick_since(startup_origin_tick)))
	if !sdl3_webgpu_prepare_accessibility_platform() { return .SDL_Failure }

	title_cstring, title_error := strings.clone_to_cstring(title, context.allocator)
	if title_error != nil { return .Invalid_Input }
	defer delete(title_cstring, context.allocator)
	window := sdl3.CreateWindow(
		title_cstring,
		c.int(width),
		c.int(height),
		{.HIDDEN, .RESIZABLE, .HIGH_PIXEL_DENSITY},
	)
	if window == nil { return .SDL_Failure }
	defer sdl3.DestroyWindow(window)
	startup_window_create_ns := u64(time.duration_nanoseconds(time.tick_since(startup_origin_tick)))

	quit_requested := false
	state: SDL3_WebGPU_Run_State
	defer sdl3_webgpu_run_release_state(&state)
	state.startup_origin = startup_origin_tick
	state.startup_origin_unix_ns = startup_origin_unix_ns
	state.startup_sdl_init_ns = startup_sdl_init_ns
	state.startup_window_create_ns = startup_window_create_ns
	defer {
		if timing_report {
			fmt.printf(
				"[alicorn-webgpu-startup] startup_origin_unix_ns=%d sdl_init_ns=%d window_create_ns=%d instance_create_ns=%d surface_create_ns=%d adapter_request_ns=%d adapter_ready_ns=%d adapter_enumeration_ns=%d device_request_ns=%d device_ready_ns=%d device_creation_ns=%d adapter_details_ns=%d application_init_ns=%d window_shown_ns=%d first_present_ns=%d first_input_ready_ns=%d first_interactive_ns=%d\n",
				state.startup_origin_unix_ns,
				state.startup_sdl_init_ns,
				state.startup_window_create_ns,
				state.startup_instance_create_ns,
				state.startup_surface_create_ns,
				state.startup_adapter_request_ns,
				state.startup_adapter_ready_ns,
				state.startup_adapter_ready_ns-state.startup_adapter_request_ns if state.startup_adapter_ready_ns >= state.startup_adapter_request_ns else 0,
				state.startup_device_request_ns,
				state.startup_device_ready_ns,
				state.startup_device_ready_ns-state.startup_device_request_ns if state.startup_device_ready_ns >= state.startup_device_request_ns else 0,
				state.startup_adapter_details_ns,
				state.startup_application_init_ns,
				state.startup_window_shown_ns,
				state.startup_first_present_ns,
				state.startup_first_input_ready_ns,
				state.startup_first_interactive_ns,
			)
		}
	}
	window_manager: SDL3_WebGPU_Window_Manager
	window_manager.primary_window = window
	state.windows = &window_manager
	state.memory_config = memory_config
	state.power_preference = power_preference
	state.backend_candidates = backend_plan.candidates
	state.backend_candidate_count = backend_plan.candidate_count
	state.backend_candidate_index = 0
	instance_extras := sdl3_webgpu_run_instance_extras(backend_plan.instance_backends)
	instance_descriptor := wgpu.InstanceDescriptor{nextInChain=&instance_extras.chain}
	fmt.printf(
		"[alicorn-webgpu] instance backend_policy=%v enabled_backends=%v candidates=%d max_bindings=%d\n",
		memory_config.backend_policy,
		backend_plan.instance_backends,
		backend_plan.candidate_count,
		alicorn.webgpu_memory_config_max_bindings(memory_config),
	)
	state.instance = wgpu.CreateInstance(&instance_descriptor)
	if state.instance == nil { return .WebGPU_Failure }
	state.startup_instance_create_ns = sdl3_webgpu_startup_elapsed_ns(&state)
	window_manager.instance = state.instance
	state.surface = sdl3glue.GetSurface(state.instance, window)
	if state.surface == nil { return .WebGPU_Failure }
	state.startup_surface_create_ns = sdl3_webgpu_startup_elapsed_ns(&state)

	logical_width, logical_height, pixel_width, pixel_height, metrics_ok :=
		sdl3_webgpu_application_window_metrics(window)
	if !metrics_ok || logical_width <= 0 || logical_height <= 0 || pixel_width <= 0 || pixel_height <= 0 {
		return .SDL_Failure
	}
	state.width_px = u32(pixel_width)
	state.height_px = u32(pixel_height)
	state.configuration = wgpu.SurfaceConfiguration{
		usage = {.RenderAttachment},
		width = state.width_px,
		height = state.height_px,
		presentMode = .Fifo,
	}
	state.last_now_ns = u64(sdl3.GetTicksNS())
	if !sdl3_webgpu_run_request_adapter(&state, false) { return .WebGPU_Failure }
	for !state.adapter_complete || (state.adapter != nil && !state.device_complete) {
		wgpu.InstanceProcessEvents(state.instance)
		if state.fallback_requested {
			state.fallback_requested = false
			state.adapter = nil
			if !sdl3_webgpu_run_rebuild_instance_for_fallback(&state, window, &window_manager) {
				return .WebGPU_Failure
			}
			sdl3_webgpu_run_request_adapter_attempt(&state)
			continue
		}
		if state.device != nil { _ = wgpu.DevicePoll(state.device, false) }
		if state.adapter_pending && !state.adapter_request_slow_reported {
			elapsed_ns := u64(sdl3.GetTicksNS()) - state.adapter_request_started_ns
			if elapsed_ns >= SDL3_WEBGPU_ADAPTER_REQUEST_DIAGNOSTIC_NS {
				fmt.printf("[alicorn-webgpu] adapter request still pending elapsed_ms=%d backend=%v; D3D12 probes every DXGI adapter with D3D12CreateDevice before selecting one\n",
					elapsed_ns / 1_000_000,
					state.backend_candidates[state.backend_candidate_index] if state.backend_candidate_count > 0 else wgpu.BackendType.Undefined)
				state.adapter_request_slow_reported = true
			}
		}
		if state.device_pending && !state.device_request_slow_reported {
			elapsed_ns := u64(sdl3.GetTicksNS()) - state.device_request_started_ns
			if elapsed_ns >= SDL3_WEBGPU_DEVICE_REQUEST_DIAGNOSTIC_NS {
				fmt.printf("[alicorn-webgpu] device request still pending elapsed_ms=%d future=%d; continuing event processing\n",
					elapsed_ns / 1_000_000, state.device_request_future.id)
				state.device_request_slow_reported = true
			}
		}
	if state.failed {
		fmt.eprintln("[alicorn-webgpu] adapter/device initialization failed", state.adapter_status, state.device_status)
		return .WebGPU_Failure
	}
		event: sdl3.Event
		if sdl3.WaitEventTimeout(&event, 10) {
			if event.type == .QUIT || event.type == .WINDOW_CLOSE_REQUESTED {
				state.closing = true
			}
		}
	}
	if state.failed || state.adapter == nil || state.device == nil || state.queue == nil {
		return .WebGPU_Failure
	}
	if state.device_lost { return .Device_Lost }
	backend_name, backend_detail: string
	if info, info_status := wgpu.AdapterGetInfo(state.adapter); info_status == .Success {
		fmt.printf(
			"[alicorn-webgpu] adapter backend=%v type=%v vendor=%s architecture=%s device=%s description=%s\n",
			info.backendType,
			info.adapterType,
			info.vendor,
			info.architecture,
			info.device,
			info.description,
		)
		backend_name = fmt.aprintf("webgpu/%v", info.backendType)
		backend_detail = fmt.aprintf(
			"adapter_type=%v vendor=%s architecture=%s device=%s description=%s",
			info.adapterType, info.vendor, info.architecture, info.device, info.description,
		)
		wgpu.AdapterInfoFreeMembers(info)
	} else {
		fmt.printf("[alicorn-webgpu] adapter details unavailable status=%v\n", info_status)
		backend_name = "webgpu/unknown"
		backend_detail = "adapter details unavailable"
	}
	state.startup_adapter_details_ns = sdl3_webgpu_startup_elapsed_ns(&state)
	defer {
		delete(backend_name)
		delete(backend_detail)
	}

	application: SDL3_WebGPU_Application
	application_config := hosted_config
	application_config.host_services.windows = sdl3_webgpu_window_service(&window_manager)
	application_config.host_services.quit = alicorn.Hosted_Quit_Service{
		data=rawptr(&quit_requested),
		request=sdl3_webgpu_run_request_quit,
	}
	// Host diagnostics own the F10/F11/F12 behavior and their overlays. Installing
	// the paint provider on the shared hosted config gives every ui/webgpu.run
	// consumer the same overlays with no application-side opt-in.
	diagnostics: SDL3_Diagnostics
	application_config.diagnostics_paint = sdl3_diagnostics_paint
	application_config.diagnostics_paint_data = rawptr(&diagnostics)
	if result := sdl3_webgpu_application_init(
		&application,
		application_config,
		window,
		state.surface,
		state.device,
		state.queue,
		state.configuration,
		clear_color,
	); result != .Ok {
		sdl3_webgpu_window_manager_destroy(
			&window_manager, state.instance, state.device, state.device_lost,
		)
		if result == .Runtime_Failure { return .Runtime_Failure }
		return .Presenter_Failure
	}
	window_manager.primary = &application

	state.startup_application_init_ns = sdl3_webgpu_startup_elapsed_ns(&state)
	if !sdl3_diagnostics_init(&diagnostics, &application, backend_name, backend_detail) {
		_ = sdl3_webgpu_application_destroy(&application)
		sdl3_webgpu_window_manager_destroy(
			&window_manager, state.instance, state.device, state.device_lost,
		)
		return .Presenter_Failure
	}
	defer sdl3_diagnostics_destroy(&diagnostics)
	diagnostics.windows = &window_manager
	window_manager.diagnostics = &diagnostics
	state.application = &application
	defer sdl3_webgpu_run_destroy_application(&application, &state)
	defer sdl3_webgpu_run_destroy_windows(rawptr(&state))
	// The shared live-resize core owns the modal move/size loop hooks for the
	// primary window and the optional secondary window. It is installed after the
	// presenter exists and released before the application is destroyed.
	live_resize: SDL3_WebGPU_Live_Resize
	live_resize_installed := sdl3_webgpu_live_resize_install(
		&live_resize, &application, &window_manager, sdl3_webgpu_run_live_resize_trace_requested(),
	)
	if !live_resize_installed {
		fmt.eprintln(
			"[alicorn-webgpu] live resize hook unavailable; modal move/size rendering will wait for release",
		)
	}
	defer if live_resize_installed {
		sdl3_webgpu_live_resize_report(&live_resize)
		sdl3_webgpu_live_resize_release(&live_resize)
	}
	// The live-resize trace seam reads the presenter's per-frame sample, so the
	// sample ring must be active even when --timings was not requested. The
	// percentile report at exit stays tied to --timings.
	timing_enabled := timing_report || sdl3_webgpu_run_live_resize_trace_requested()
	smoke_hold_ns := sdl3_webgpu_run_smoke_hold_ns()
	validation_ns := sdl3_webgpu_run_idle_validation_ns()
	if timing_enabled {
		if !presentation_host.hosted_surface_presenter_set_timing_enabled(&application.presenter, true) {
			return .Presenter_Failure
		}
	}
	presentations: u64 = 0
	wake_events: u64 = 0
	steps: u64 = 0
	no_frame_steps: u64 = 0
	zero_timeout_iterations: u64 = 0
	last_present_ns: u64 = 0
	smoke_results: [presentation_host.Hosted_Surface_Result]u64
	defer {
		if timing_enabled {
			exit_ns := u64(sdl3.GetTicksNS())
			idle_ns: u64
			if last_present_ns != 0 && exit_ns >= last_present_ns {
				idle_ns = exit_ns-last_present_ns
			}
			sdl3_webgpu_run_report_workload(
				&application, presentations, wake_events, steps, no_frame_steps,
				zero_timeout_iterations, idle_ns,
			)
		}
	}
	defer {
		if timing_report { sdl3_webgpu_run_report_timing(&application) }
	}
	if state.closing { return .Ok }
	// A process started from a terminal or CI is often not activated, so its
	// window opens behind the front application. Fully covered, it can never
	// present and a smoke run times out. Keep it above other windows. A run with
	// --smoke-hold-ms stays an ordinary window, which occlusion checks rely on.
	// Only macOS hides a covered window from presentation. The window refuses
	// keyboard focus, so typing meanwhile stays in the front application
	// and cannot change the state a smoke run goes on to check.
	smoke_on_top := ODIN_OS == .Darwin && smoke && smoke_hold_ns == 0
	if smoke_on_top {
		_ = sdl3.SetWindowFocusable(window, false)
		_ = sdl3.SetWindowAlwaysOnTop(window, true)
	}
	if !sdl3.ShowWindow(window) { return .SDL_Failure }
	state.startup_window_shown_ns = sdl3_webgpu_startup_elapsed_ns(&state)

	started_ns := u64(sdl3.GetTicksNS())
	did_present := false
	child_did_present := false
	test_loss_count := sdl3_webgpu_run_test_loss_count()
	inject_losses_left := test_loss_count if sdl3_webgpu_run_loss_injection_requested() else 0
	d3d12_removals_left := test_loss_count if sdl3_webgpu_run_d3d12_removal_requested() else 0
	next_test_loss_at := u64(0)
	test_loss_needs_secondary := sdl3_webgpu_run_test_loss_needs_secondary()
	expect_post_recovery_present := false
	diagnostics_test_enabled := sdl3_webgpu_run_diagnostics_test_requested()
	diagnostics_test_step := 0
	fail_encode_after_present := sdl3_webgpu_run_encode_failure_test_requested()
	when host_stale_check.ENABLED {
		stale_check: host_stale_check.State
		host_stale_check.init(&stale_check)
		defer host_stale_check.finish(&stale_check)
		stale_check_primary, stale_check_child: host_stale_check.Window
	}
	for !quit_requested {
		now_ns := u64(sdl3.GetTicksNS())
		iteration_start_ns := now_ns
		host_wake := false
		state.last_now_ns = now_ns
		if validation_ns > 0 && now_ns >= started_ns+validation_ns { return .Ok }
		if diagnostics_test_enabled {
			for diagnostics_test_step < 7 &&
			      now_ns >= started_ns+u64(diagnostics_test_step+1)*400_000_000 {
				switch diagnostics_test_step {
				case 0:
					fmt.println("[alicorn-diagnostics-test] action=hud-on")
					_ = sdl3_diagnostics_key(&diagnostics, sdl3.K_F10, {}, false)
				case 1:
					fmt.println("[alicorn-diagnostics-test] action=bounds-on")
					_ = sdl3_diagnostics_key(&diagnostics, sdl3.K_F11, {}, false)
				case 2:
					fmt.println("[alicorn-diagnostics-test] action=capture-overlays")
					_ = sdl3_diagnostics_key(&diagnostics, sdl3.K_F12, {}, false)
				case 3:
					fmt.println("[alicorn-diagnostics-test] action=hud-off")
					_ = sdl3_diagnostics_key(&diagnostics, sdl3.K_F10, {}, false)
				case 4:
					fmt.println("[alicorn-diagnostics-test] action=bounds-off")
					_ = sdl3_diagnostics_key(&diagnostics, sdl3.K_F11, {}, false)
				case 5:
					fmt.println("[alicorn-diagnostics-test] action=capture-plain")
					_ = sdl3_diagnostics_key(&diagnostics, sdl3.K_F12, {}, false)
				case 6:
					fmt.println("[alicorn-diagnostics-test] action=quit")
					quit_requested = true
				}
				diagnostics_test_step += 1
			}
		}
		if window_manager.pending && !state.device_lost && !state.recovery_active {
			if !sdl3_webgpu_window_create_pending(
				&window_manager, state.configuration, clear_color,
			) {
				fmt.eprintln("[alicorn-webgpu] secondary window setup failed")
			}
			// The topmost primary would otherwise cover an ordinary child.
			if smoke_on_top && window_manager.child != nil {
				_ = sdl3.SetWindowAlwaysOnTop(window_manager.child.window, true)
			}
		}
		if window_manager.pending_close && window_manager.child != nil {
			_ = sdl3_webgpu_window_destroy(&window_manager)
		}
		// Republish slot identity and finish any modal-loop cleanup SDL's message
		// hook did not observe before this turn.
		sdl3_webgpu_live_resize_sync_windows(&live_resize)
		sdl3_webgpu_live_resize_reconcile(&live_resize)
		if window_manager.child == nil { child_did_present = false }
		if state.device_lost && !state.recovery_active {
			fmt.eprintln("[alicorn-webgpu] WebGPU device lost without recovery", state.device_loss_reason)
			return .Device_Lost
		}
		if state.recovery_active && sdl3_webgpu_run_recovery_step(&state, &application, now_ns) {
			fmt.eprintln("[alicorn-webgpu] WebGPU device recovery failed")
			return .Device_Lost
		}
		app_frame_pending_before_step := sdl3_webgpu_run_application_has_pending_work(&application)
		// Each step reads the clock itself. A runtime starts its monotonic clock
		// when it is created, and a live-resize tick advances it, so the time read
		// at the top of this turn can already be in a runtime's past after a window
		// was created above or pumped events from inside a step.
		step := sdl3_webgpu_application_step(&application, u64(sdl3.GetTicksNS()))
		if step.status != .Ok {
			_ = sdl3_diagnostics_capture(&diagnostics, "runtime step failed")
			return .Runtime_Failure
		}
		steps += 1
		smoke_results[step.presentation] += 1
		if step.presentation == .No_Frame { no_frame_steps += 1 }
		sdl3_webgpu_windows_update(&window_manager)
		child_step: SDL3_WebGPU_Application_Step
		child_stepped := window_manager.child != nil && !window_manager.pending_close
		if child_stepped {
			child_step = sdl3_webgpu_application_step(&window_manager.child.application, u64(sdl3.GetTicksNS()))
			if child_step.status != .Ok {
				_ = sdl3_diagnostics_capture(
					&diagnostics,
					fmt.tprintf("secondary runtime step failed: status=%v", child_step.status),
				)
				return .Runtime_Failure
			}
			#partial switch child_step.presentation {
			case .Ok:
				if smoke && timing_enabled && !child_did_present {
					fmt.println("[alicorn-webgpu] secondary window presented")
				}
				child_did_present = true
			case .Invalid_Input, .Resource_Failure, .Render_Failure,
			     .Surface_Acquire_Failure, .Present_Failure:
				// A loss discovered inside the child step owns recovery; do not
				// turn the expected presentation fallout into a host failure.
				if !(state.device_lost && state.recovery_active) {
					_ = sdl3_diagnostics_capture(
						&diagnostics,
						fmt.tprintf("secondary presentation failed: %v", child_step.presentation),
					)
					return .Presenter_Failure
				}
			case .Suspended, .Retry_Later, .No_Frame, .Reconfigure_Required, .Hidden:
			}
		}
		sdl3_webgpu_application_dispatch_dialogs(&application)
		when ODIN_OS == .Darwin {
			if child := window_manager.child; child != nil && child.application.initialized &&
			   sdl3.GetKeyboardFocus() == child.application.window {
				_ = host_menus.native_menu_adapter_hand_over(&application.menu_adapter, &child.application.menu_adapter)
			}
		}
		sdl3_webgpu_application_dispatch_menus(&application)
		if window_manager.child != nil {
			sdl3_webgpu_application_dispatch_dialogs(&window_manager.child.application)
			sdl3_webgpu_application_dispatch_menus(&window_manager.child.application)
		}
		sdl3_webgpu_windows_update(&window_manager)
		if quit_requested { return .Ok }
		if window_manager.child != nil && window_manager.child.quit_requested {
			window_manager.pending_close = true
		}
		#partial switch step.presentation {
		case .Ok:
			if state.startup_first_present_ns == 0 {
				state.startup_first_present_ns = sdl3_webgpu_startup_elapsed_ns(&state)
			}
			did_present = true
			presentations += 1
			last_present_ns = now_ns
			sdl3_webgpu_startup_note_interactive(&state)
			if fail_encode_after_present {
				fail_encode_after_present = false
				fmt.println(
					"[alicorn-webgpu] test injection: forcing the next presentation encode to fail; diagnostics capture must still write a bundle",
				)
				presentation_host.hosted_surface_presenter_fail_next_encode_for_test(&application.presenter)
				_ = alicorn.hosted_runtime_request_presentation(&application.hosted, "diagnostics encode-failure test")
			}
			if expect_post_recovery_present {
				expect_post_recovery_present = false
				sdl3_webgpu_run_test_trace("post-recovery frame presented")
			}
			test_loss_due := presentations >= next_test_loss_at &&
				(!test_loss_needs_secondary || child_did_present)
			if test_loss_due {
				next_test_loss_at = presentations+SDL3_WEBGPU_TEST_LOSS_FRAME_GAP
				sdl3_webgpu_run_test_report_lifetime(&state, &application, "in use")
			}
			if test_loss_due && inject_losses_left > 0 {
				inject_losses_left -= 1
				did_present = false
				child_did_present = false
				fmt.println(
					"[alicorn-webgpu] test injection: simulating an unexpected Unknown device-loss callback; not hardware-loss evidence",
				)
				sdl3_webgpu_run_device_lost_callback(
					&state.device,
					.Unknown,
					{},
					rawptr(&state),
					rawptr(uintptr(state.device_generation)),
				)
			}
			if test_loss_due && d3d12_removals_left > 0 {
				d3d12_removals_left -= 1
				did_present = false
				child_did_present = false
				expect_post_recovery_present = true
				fmt.println(
					"[alicorn-webgpu] test injection: removing the live D3D12 backend device with ID3D12Device5::RemoveDevice; harness-induced backend removal, not an OS or driver-initiated loss",
				)
				sdl3_webgpu_run_test_mark_removal_request()
				sdl3_webgpu_run_test_trace_motion(&application, "before-removal")
				if !sdl3_webgpu_run_remove_d3d12_device_for_testing(&state) {
					fmt.eprintln("[alicorn-webgpu] test injection: backend device removal failed")
					return .Device_Lost
				}
			}
		case .Invalid_Input, .Resource_Failure, .Render_Failure,
		     .Surface_Acquire_Failure, .Present_Failure:
			// Likewise for the primary presenter: if the backend loss surfaced
			// during this step, recovery (not the host loop) owns the outcome.
			if !(state.device_lost && state.recovery_active) {
				fmt.eprintln(
					"[alicorn-webgpu] primary presentation failed",
					"result", step.presentation,
					"steps", steps,
					"frames_presented", presentations,
					"device_lost", state.device_lost,
				)
				// Capture from retained runtime state, the pending command list,
				// and the renderer counters. The screenshot path renders offscreen,
				// so a presentation failure cannot block the investigation bundle.
				_ = sdl3_diagnostics_capture(
					&diagnostics,
					fmt.tprintf("primary presentation failed: %v", step.presentation),
				)
				return .Presenter_Failure
			}
		case .Suspended, .Retry_Later, .No_Frame, .Reconfigure_Required, .Hidden:
			// A minimized surface or temporary acquisition failure is retried
			// under the coordinator's bounded deadline.
		}

		child_smoke_complete := window_manager.child == nil || (
			child_did_present && !sdl3_webgpu_window_has_in_flight(&window_manager)
		)
		smoke_hold_complete := smoke_hold_ns == 0 || (
			last_present_ns != 0 && now_ns >= last_present_ns && now_ns-last_present_ns >= smoke_hold_ns
		)
		smoke_min_complete := now_ns-started_ns >= SDL3_WEBGPU_SMOKE_MIN_NS
		if smoke && !state.recovery_active && !state.device_lost && did_present && smoke_min_complete &&
		   child_smoke_complete && smoke_hold_complete && !sdl3_webgpu_application_has_in_flight(&application) {
			return .Ok
		}
		if smoke && now_ns-started_ns > SDL3_WEBGPU_SMOKE_TIMEOUT_NS {
			fmt.eprintln("[alicorn-webgpu] smoke run timed out after 15 s:", sdl3_webgpu_run_smoke_timeout_reason(
				state.recovery_active || state.device_lost, did_present, child_smoke_complete,
				smoke_hold_complete, sdl3_webgpu_application_has_in_flight(&application), smoke_results,
			))
			return .Smoke_Timeout
		}

		event: sdl3.Event
		event_pump_start := u64(sdl3.GetTicksNS())
		for sdl3.PollEvent(&event) {
			result := sdl3_webgpu_run_dispatch_event(&application, event)
			switch result {
			case .Close_Requested:
				return .Ok
			case .Close_Deferred, .Ignored:
			case .Handled:
				host_wake = true
			case .Failure:
				_ = sdl3_diagnostics_capture(&diagnostics, "event dispatch failed")
				return .Event_Failure
			case .Wake:
				wake_events += 1
				// Queue-completion and diagnostics wakes are host housekeeping,
				// not application activity. Only a wake that leaves retained work
				// pending counts as a host wake in the flight recorder.
				if sdl3_webgpu_run_application_has_pending_work(&application) { host_wake = true }
			}
			if window_manager.child != nil {
				child_result := sdl3_webgpu_run_dispatch_event(&window_manager.child.application, event)
				switch child_result {
				case .Close_Requested:
					window_manager.pending_close = true
				case .Close_Deferred, .Ignored, .Handled:
				case .Failure:
					_ = sdl3_diagnostics_capture(&diagnostics, "secondary event dispatch failed")
					return .Event_Failure
				case .Wake:
					wake_events += 1
				}
			}
		}
		sdl3_diagnostics_note_event_pump(&diagnostics, u64(sdl3.GetTicksNS())-event_pump_start)
		if state.startup_first_input_ready_ns == 0 {
			state.startup_first_input_ready_ns = sdl3_webgpu_startup_elapsed_ns(&state)
		}
		sdl3_webgpu_startup_note_interactive(&state)

		if window_manager.pending_close && window_manager.child != nil {
			_ = sdl3_webgpu_window_destroy(&window_manager)
		}
		in_flight := sdl3_webgpu_application_has_in_flight(&application) ||
			sdl3_webgpu_window_has_in_flight(&window_manager)
		next_wake_ns := step.next_wake_ns
		if child_stepped && child_step.next_wake_ns != 0 &&
		   (next_wake_ns == 0 || child_step.next_wake_ns < next_wake_ns) {
			next_wake_ns = child_step.next_wake_ns
		}
		maintenance_due := state.device_lost_callback_pending && now_ns >= state.next_wgpu_poll_ns
		if in_flight || state.adapter_pending || state.device_pending || maintenance_due {
			// Native completion and loss callbacks require explicit maintenance.
			// Keep queue polling tied to submissions; a bounded low-frequency wake
			// observes driver loss while an otherwise idle window is waiting.
			if state.device != nil { _ = wgpu.DevicePoll(state.device, false) }
			wgpu.InstanceProcessEvents(state.instance)
			if state.device_lost_callback_pending {
				state.next_wgpu_poll_ns = now_ns + SDL3_WEBGPU_DEVICE_LOSS_POLL_INTERVAL_NS
			}
		}
		if state.recovery_active && sdl3_webgpu_run_recovery_step(&state, &application, now_ns) {
			fmt.eprintln("[alicorn-webgpu] WebGPU device recovery failed")
			return .Device_Lost
		}
		if state.device_lost && !state.recovery_active { return .Device_Lost }

		sdl3_diagnostics_after_step(
			&diagnostics,
			&application,
			u64(sdl3.GetTicksNS()),
			iteration_start_ns,
			step.presentation == .Ok,
			host_wake,
			host_only_frame=step.presentation == .Ok && !app_frame_pending_before_step,
		)

		timeout_ms := -1
		if state.recovery_active && !state.recovery_draining &&
		   !state.adapter_pending && !state.device_pending {
			if state.recovery_policy.retry_at_ns <= now_ns {
				timeout_ms = 0
			} else {
				timeout_ms = int(min(u64(1000), (state.recovery_policy.retry_at_ns-now_ns+999_999)/1_000_000))
			}
		} else if window_manager.pending ||
		   (window_manager.pending_close && window_manager.child != nil) ||
		   step.has_more_work || (child_stepped && child_step.has_more_work) ||
		   sdl3_webgpu_run_description_requested(&application) ||
		   (window_manager.child != nil && sdl3_webgpu_run_description_requested(&window_manager.child.application)) {
			timeout_ms = 0
		} else if next_wake_ns != 0 {
			if next_wake_ns <= now_ns {
				timeout_ms = 0
			} else {
				timeout_ms = int(min(u64(1000), (next_wake_ns-now_ns+999_999)/1_000_000))
			}
		}
		if in_flight && (timeout_ms < 0 || timeout_ms > 16) { timeout_ms = 16 }
		if state.adapter_pending || state.device_pending {
			if timeout_ms < 0 || timeout_ms > 16 { timeout_ms = 16 }
		}
		if state.device_lost_callback_pending {
			until_poll := u64(0)
			if state.next_wgpu_poll_ns > now_ns { until_poll = state.next_wgpu_poll_ns - now_ns }
			poll_timeout := int(min(u64(1000), (until_poll+999_999)/1_000_000))
			if timeout_ms < 0 || poll_timeout < timeout_ms { timeout_ms = poll_timeout }
		}
		if diagnostics.hud.visible {
			// A new HUD sample or an overlay toggle requests one immediate frame;
			// otherwise wake once at the shared idle/counter-expiry deadline.
			if diagnostics.hud_redraw_pending {
				timeout_ms = 0
			} else if diagnostics.hud_deadline_ns != 0 {
				if diagnostics.hud_deadline_ns <= now_ns {
					timeout_ms = 0
				} else {
					hud_timeout := int(min(u64(1000), (diagnostics.hud_deadline_ns-now_ns+999_999)/1_000_000))
					if timeout_ms < 0 || hud_timeout < timeout_ms { timeout_ms = hud_timeout }
				}
			}
		}
		if diagnostics.slow_capture.triggered && !diagnostics.slow_capture.ready {
			deadline := diagnostics.slow_capture.deadline_ns
			remaining := u64(0) if deadline <= now_ns else deadline-now_ns
			slow_timeout := int(min(u64(1000), (remaining+999_999)/1_000_000))
			if timeout_ms < 0 || slow_timeout < timeout_ms { timeout_ms = slow_timeout }
		}
		// --capture-after: not left to the device-loss poll below, which wakes
		// an idle host for another reason.
		if remaining_ns, pending := diag.capture_automatic_wake(&diagnostics.options, diagnostics.started); pending {
			capture_timeout := int(min(u64(0x7fff_ffff), (remaining_ns+999_999)/1_000_000))
			if timeout_ms < 0 || capture_timeout < timeout_ms { timeout_ms = capture_timeout }
		}
		if smoke && smoke_hold_ns > 0 && last_present_ns != 0 && now_ns >= last_present_ns {
			remaining := smoke_hold_ns-(now_ns-last_present_ns)
			hold_timeout := int(min(u64(1000), (remaining+999_999)/1_000_000))
			if timeout_ms < 0 || hold_timeout < timeout_ms { timeout_ms = hold_timeout }
		}
		// Pre-wait boundary: apply any native menu refresh requested since the
		// last safe point so it never waits for unrelated input.
		_ = sdl3_webgpu_application_apply_rebind(&application)
		if window_manager.child != nil {
			_ = sdl3_webgpu_application_apply_rebind(&window_manager.child.application)
		}
		when host_stale_check.ENABLED {
			if window_manager.child == nil { stale_check_child = {} }
			if timeout_ms != 0 {
				check_ns := u64(sdl3.GetTicksNS())
				remaining_ns, redraw := sdl3_webgpu_stale_check_before_wait(
					&stale_check, &stale_check_primary, &application, check_ns,
				)
				if window_manager.child != nil && !window_manager.pending_close {
					child_remaining_ns, child_redraw := sdl3_webgpu_stale_check_before_wait(
						&stale_check, &stale_check_child, &window_manager.child.application, check_ns,
					)
					if child_remaining_ns != 0 && (remaining_ns == 0 || child_remaining_ns < remaining_ns) {
						remaining_ns = child_remaining_ns
					}
					redraw ||= child_redraw
				}
				if redraw {
					timeout_ms = 0
				} else if remaining_ns != 0 {
					check_timeout := int((remaining_ns+999_999)/1_000_000)
					if timeout_ms < 0 || check_timeout < timeout_ms { timeout_ms = check_timeout }
				}
			}
		}
		if smoke {
			deadline_ns := started_ns+SDL3_WEBGPU_SMOKE_TIMEOUT_NS
			if now_ns < deadline_ns {
				remaining_ns := deadline_ns-now_ns
				smoke_timeout_ms := int(min(u64(1000), (remaining_ns+999_999)/1_000_000))
				if timeout_ms < 0 || smoke_timeout_ms < timeout_ms { timeout_ms = smoke_timeout_ms }
			}
			min_deadline_ns := started_ns+SDL3_WEBGPU_SMOKE_MIN_NS
			if now_ns < min_deadline_ns {
				remaining_ns := min_deadline_ns-now_ns
				min_timeout_ms := int(min(u64(1000), (remaining_ns+999_999)/1_000_000))
				if timeout_ms < 0 || min_timeout_ms < timeout_ms { timeout_ms = min_timeout_ms }
			}
		}
		if validation_ns > 0 {
			deadline_ns := started_ns+validation_ns
			if now_ns >= deadline_ns { return .Ok }
			remaining_ns := deadline_ns-now_ns
			validation_timeout_ms := int(min(u64(1000), (remaining_ns+999_999)/1_000_000))
			if timeout_ms < 0 || validation_timeout_ms < timeout_ms { timeout_ms = validation_timeout_ms }
		}
		if timeout_ms > 0 { timeout_ms = sdl3_webgpu_run_wait_timeout_ms(timeout_ms) }
		if timeout_ms == 0 { zero_timeout_iterations += 1; continue }
		if timeout_ms < 0 {
			_ = sdl3.WaitEvent(&event)
		} else if sdl3.WaitEventTimeout(&event, sdl3.Sint32(timeout_ms)) {
			dispatch_start := u64(sdl3.GetTicksNS())
			result := sdl3_webgpu_run_dispatch_event(&application, event)
			switch result {
			case .Close_Requested:
				return .Ok
			case .Close_Deferred, .Ignored:
			case .Handled:
				host_wake = true
			case .Failure:
				_ = sdl3_diagnostics_capture(&diagnostics, "event dispatch failed")
				return .Event_Failure
			case .Wake:
				wake_events += 1
				if sdl3_webgpu_run_application_has_pending_work(&application) { host_wake = true }
			}
			if window_manager.child != nil {
			child_result := sdl3_webgpu_run_dispatch_event(&window_manager.child.application, event)
				switch child_result {
				case .Close_Requested:
					window_manager.pending_close = true
				case .Close_Deferred, .Ignored, .Handled:
				case .Failure:
					_ = sdl3_diagnostics_capture(&diagnostics, "secondary event dispatch failed")
					return .Event_Failure
				case .Wake:
					wake_events += 1
				}
			}
			sdl3_diagnostics_note_event_pump(&diagnostics, u64(sdl3.GetTicksNS())-dispatch_start)
		}
	}
	return .Ok
}
