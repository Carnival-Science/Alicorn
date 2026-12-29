#+build !js

package sdl3_host

import "core:dynlib"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "vendor:sdl3"
import "vendor:wgpu"
import alicorn "alicorn:runtime"
import presentation_host "alicorn:host/presentation"

// ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE enables the induced-backend-removal
// rung of the device-loss ladder. It is a validation build define, never a
// product feature: default builds compile every hook below to a no-op, and no
// native-device access reaches a shipped binary. The test-only wgpu-native
// export is resolved by name at run time so the production WebGPU binding and
// its C surface stay untouched. The same define prints GPU object counts around
// each injected loss.
//
// Evidence: docs/validation/webgpu-native-backend-removal-windows-2026-11-19.md
ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE :: #config(ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE, false)

when ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE {
	@(private)
	device_removal_request_ns: u64
	@(private)
	device_removal_issued_ns: u64

	@(private)
	sdl3_webgpu_run_d3d12_removal_requested :: proc() -> bool {
		for argument in os.args {
			if argument == "--test-remove-d3d12-device" { return true }
		}
		return false
	}

	// sdl3_webgpu_run_remove_d3d12_device_for_testing reaches the native
	// ID3D12Device behind the wgpu device through the test-only wgpu-native
	// export, removes it, then submits an empty command buffer. The submit is
	// the operation that observes the removal, which is how a real driver loss
	// surfaces; wgpu-core loses the device there and the registered DeviceLost
	// callback takes over recovery.
	@(private)
	sdl3_webgpu_run_remove_d3d12_device_for_testing :: proc(state: ^SDL3_WebGPU_Run_State) -> bool {
		if state == nil || state.device == nil || state.queue == nil { return false }
		// Prefer the test-only export, which names the exact device. Without it,
		// for example with the shipped library, reach the same device through
		// D3D12's one-device-per-adapter rule.
		remove_d3d12_device: proc "c" (device: wgpu.Device) -> b32
		if library, loaded := dynlib.load_library("wgpu_native.dll"); loaded {
			// The module is already resident and stays loaded for the process
			// lifetime; the device, not the library, is what this probe discards.
			if symbol, found := dynlib.symbol_address(library, "wgpuDeviceRemoveD3D12ForTesting"); found {
				remove_d3d12_device = cast(proc "c" (device: wgpu.Device) -> b32)symbol
			}
		}
		device_removal_issued_ns = u64(sdl3.GetTicksNS())
		removed := false
		if remove_d3d12_device != nil {
			removed = bool(remove_d3d12_device(state.device))
		} else {
			removed = sdl3_webgpu_run_remove_adapter_d3d12_device(state.adapter)
		}
		fmt.printf(
			"[alicorn-webgpu] test removal: ID3D12Device5::RemoveDevice issued=%v elapsed_ns=%d\n",
			removed,
			device_removal_issued_ns-device_removal_request_ns,
		)
		if !removed { return false }

		encoder := wgpu.DeviceCreateCommandEncoder(state.device)
		if encoder == nil { return false }
		command_buffer := wgpu.CommandEncoderFinish(encoder)
		if command_buffer != nil {
			wgpu.QueueSubmit(state.queue, {command_buffer})
			wgpu.CommandBufferRelease(command_buffer)
		}
		wgpu.CommandEncoderRelease(encoder)
		return true
	}

	// sdl3_webgpu_run_test_report_lifetime counts what wgpu-native still holds a
	// handle to, so a run shows whether a lost device's objects were released. The
	// counts cover the whole instance: growth from one generation to the next is
	// what an earlier generation left behind.
	@(private)
	sdl3_webgpu_run_test_report_lifetime :: proc(
		state: ^SDL3_WebGPU_Run_State,
		application: ^SDL3_WebGPU_Application,
		label: string,
	) {
		if state == nil || state.instance == nil { return }
		if !sdl3_webgpu_run_d3d12_removal_requested() && !sdl3_webgpu_run_loss_injection_requested() { return }
		pending := u64(0)
		if application != nil && application.presenter.state != nil {
			if presenter, ok := presentation_host.hosted_surface_presenter_diagnostics(&application.presenter); ok {
				pending = presenter.pending_completions
			}
		}
		report := wgpu.GenerateReport(state.instance)
		hub := report.hub
		fmt.printf(
			"[alicorn-webgpu] test lifetime: %s generation=%d devices=%d queues=%d surfaces=%d textures=%d views=%d buffers=%d bind_groups=%d pipelines=%d pending_completions=%d private_mib=%d\n",
			label, state.device_generation,
			hub.devices.numKeptFromUser, hub.queues.numKeptFromUser, report.surfaces.numKeptFromUser,
			hub.textures.numKeptFromUser, hub.textureViews.numKeptFromUser, hub.buffers.numKeptFromUser,
			hub.bindGroups.numKeptFromUser, hub.renderPipelines.numKeptFromUser,
			pending, sdl3_webgpu_run_test_private_bytes()/(1024*1024),
		)
	}

	@(private)
	recovery_attempts_failed: int

	// --test-fail-recovery-attempts=N fails the first N adapter requests that
	// recovery makes, as a driver that is still resetting does.
	@(private)
	sdl3_webgpu_run_test_fail_recovery_attempt :: proc() -> bool {
		for argument in os.args {
			if !strings.has_prefix(argument, "--test-fail-recovery-attempts=") { continue }
			count, ok := strconv.parse_int(strings.trim_prefix(argument, "--test-fail-recovery-attempts="))
			if !ok || recovery_attempts_failed >= count { return false }
			recovery_attempts_failed += 1
			fmt.println("[alicorn-webgpu] test injection: failing this recovery attempt's adapter request")
			return true
		}
		return false
	}

	@(private)
	sdl3_webgpu_run_test_mark_removal_request :: proc() {
		device_removal_request_ns = u64(sdl3.GetTicksNS())
	}

	@(private)
	sdl3_webgpu_run_test_trace :: proc(label: string) {
		if device_removal_issued_ns == 0 { return }
		fmt.printf(
			"[alicorn-webgpu] test removal trace: %s elapsed_ns=%d\n",
			label,
			u64(sdl3.GetTicksNS())-device_removal_issued_ns,
		)
	}

	// The motion trace records retained owner counts at the induced loss and
	// after reattachment, so a validation run can prove motion was live through
	// the loss rather than inferring it from adjacent fixture prints.
	@(private)
	sdl3_webgpu_run_test_trace_motion :: proc(application: ^SDL3_WebGPU_Application, label: string) {
		if device_removal_request_ns == 0 { return }
		active_owners := 0
		active_properties := 0
		if application != nil {
			if rt, status := alicorn.hosted_runtime_borrow(&application.hosted); status == .Ok && rt != nil {
				activity := alicorn.motion_activity(rt)
				active_owners = activity.active_owners
				active_properties = activity.active_properties
			}
		}
		fmt.printf(
			"[alicorn-webgpu] test removal trace: motion %s active_owners=%d active_properties=%d elapsed_ns=%d\n",
			label,
			active_owners,
			active_properties,
			u64(sdl3.GetTicksNS())-device_removal_request_ns,
		)
	}

	@(private)
	sdl3_webgpu_run_test_trace_loss :: proc(
		reason: wgpu.DeviceLostReason,
		message: wgpu.StringView,
	) {
		if device_removal_issued_ns == 0 { return }
		fmt.printf(
			"[alicorn-webgpu] test removal trace: device-lost callback fired reason=%v message=%s elapsed_ns=%d\n",
			reason,
			message,
			u64(sdl3.GetTicksNS())-device_removal_issued_ns,
		)
	}
} else {
	@(private)
	sdl3_webgpu_run_d3d12_removal_requested :: proc() -> bool { return false }

	@(private)
	sdl3_webgpu_run_remove_d3d12_device_for_testing :: proc(_: ^SDL3_WebGPU_Run_State) -> bool {
		return false
	}

	@(private)
	sdl3_webgpu_run_test_report_lifetime :: proc(_: ^SDL3_WebGPU_Run_State, _: ^SDL3_WebGPU_Application, _: string) {}

	@(private)
	sdl3_webgpu_run_test_fail_recovery_attempt :: proc() -> bool { return false }

	@(private)
	sdl3_webgpu_run_test_mark_removal_request :: proc() {}

	@(private)
	sdl3_webgpu_run_test_trace :: proc(_: string) {}

	@(private)
	sdl3_webgpu_run_test_trace_motion :: proc(_: ^SDL3_WebGPU_Application, _: string) {}

	@(private)
	sdl3_webgpu_run_test_trace_loss :: proc(
		_: wgpu.DeviceLostReason,
		_: wgpu.StringView,
	) {}
}
