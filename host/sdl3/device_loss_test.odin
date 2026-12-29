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

// Ten loss/release cycles in one process must keep the generations distinct and
// leave the replacement device unaffected by late callbacks from every earlier
// generation. This is the host-state loop regression for repeated device loss.
@(test)
test_sdl3_webgpu_run_tracks_loss_across_repeated_generations :: proc(t: ^testing.T) {
	state: SDL3_WebGPU_Run_State
	for cycle in 0..<10 {
		generation := state.device_generation
		active := rawptr(uintptr(generation))
		sdl3_webgpu_run_device_lost_callback(nil, .Unknown, {}, rawptr(&state), active)
		if !testing.expectf(t, state.device_lost && state.recovery_active && state.recovery_draining,
			"cycle %d: the current device's loss must start recovery", cycle) { return }
		// A duplicate report while recovery is draining stays in the same state.
		sdl3_webgpu_run_device_lost_callback(nil, .Unknown, {}, rawptr(&state), active)
		if !testing.expectf(t, state.device_lost && state.recovery_active && state.recovery_draining,
			"cycle %d: a duplicate report changed recovery state", cycle) { return }

		// Releasing the old device retires its generation.
		sdl3_webgpu_run_release_device_handles(&state, false)
		if !testing.expectf(t, state.device_generation == generation+1,
			"cycle %d: release did not retire generation %d", cycle, generation) { return }

		// Recovery clears the loss state; late reports for the old device must
		// not mark the replacement lost or start another recovery.
		state.device_lost = false
		state.device_loss_reason = {}
		state.recovery_active = false
		state.recovery_draining = false
		state.recovery_policy = {}
		sdl3_webgpu_run_device_lost_callback(nil, .Destroyed, {}, rawptr(&state), active)
		sdl3_webgpu_run_device_lost_callback(nil, .Unknown, {}, rawptr(&state), active)
		if !testing.expectf(t, !state.device_lost && !state.recovery_active && !state.recovery_terminal_failure,
			"cycle %d: a late report from generation %d affected the replacement", cycle, generation) { return }
	}
}
