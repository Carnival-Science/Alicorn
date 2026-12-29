#+build !js

package sdl3_host

import "core:testing"

// Destroying or releasing a device reports it lost once more. When that report
// arrives late it names a device the host has already replaced.
@(test)
test_sdl3_webgpu_run_ignores_a_loss_reported_for_a_released_device :: proc(t: ^testing.T) {
	state: SDL3_WebGPU_Run_State
	released := rawptr(uintptr(state.device_generation))
	sdl3_webgpu_run_release_device_handles(&state, true)
	current := rawptr(uintptr(state.device_generation))
	testing.expect(t, released != current, "a release retires the device's generation")

	sdl3_webgpu_run_device_lost_callback(nil, .Destroyed, {}, rawptr(&state), released)
	sdl3_webgpu_run_device_lost_callback(nil, .Unknown, {}, rawptr(&state), released)
	testing.expect(t, !state.device_lost && !state.recovery_active && !state.recovery_terminal_failure,
		"the replacement device is not affected")

	sdl3_webgpu_run_device_lost_callback(nil, .Unknown, {}, rawptr(&state), current)
	testing.expect(t, state.device_lost && state.recovery_active && state.recovery_draining,
		"the current device's loss starts recovery")
	testing.expect(t, !state.recovery_terminal_failure)
}
