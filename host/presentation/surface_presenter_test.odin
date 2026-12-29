#+build !js

package presentation_host

import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import "vendor:wgpu"

@(test)
test_input_timing_keeps_earliest_event_age :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime({0, 0, 100, 100})
	defer alicorn.destroy_runtime(&rt)
	buffer: hosted_surface_timing_buffer
	state := hosted_surface_presenter_state{runtime=&rt, timing_enabled=true, timing=&buffer}
	presenter := Hosted_Surface_Presenter{state=rawptr(&state)}
	hosted_surface_presenter_note_input(&presenter, 50_000_000, 1027)
	first := buffer.pending_input_since
	testing.expect(t, buffer.pending_input)
	testing.expect(t, time.duration_nanoseconds(time.tick_diff(first, time.tick_now())) >= 50_000_000)
	hosted_surface_presenter_note_input(&presenter, 0, 1027)
	testing.expect(t, buffer.pending_input_since == first, "newer input must not replace the earliest marker")
	hosted_surface_presenter_note_input(&presenter, 100_000_000, 1027)
	testing.expect(t, time.tick_diff(buffer.pending_input_since, first) > 0, "an older coalesced event must replace the marker")
	testing.expect(t, buffer.pending_first_id == 1 && buffer.pending_last_id == 3 && buffer.pending_count == 3)
	testing.expect(t, buffer.pending_input_kind == 1027)
	hosted_surface_presenter_note_input(&presenter, 0, 1024)
	testing.expect(t, buffer.pending_input_kind == 0, "mixed batches cannot be classified as a wheel event")
	hosted_surface_timing_clear_input(&buffer)
	hosted_surface_presenter_note_input(&presenter, 0)
	testing.expect(t, buffer.pending_first_id == 5 && buffer.pending_last_id == 5 && buffer.pending_count == 1)
	testing.expect(t, buffer.pending_input_qpc == 0, "unknown event times cannot be correlated")
	hosted_surface_timing_clear_input(&buffer)
	hosted_surface_presenter_note_input(&presenter, 0, 1027, true)
	when ODIN_OS == .Windows {
		testing.expect(t, buffer.pending_input_qpc > 0, "valid Windows events have a QPC timestamp")
	}
}

@(test)
test_hosted_surface_presenter_rejects_uninitialized_operations :: proc(t: ^testing.T) {
	presenter: Hosted_Surface_Presenter

	step, result := hosted_surface_presenter_step(&presenter, 1)
	testing.expect(t, step.status == .Closed)
	testing.expect(t, result == .Invalid_Input)
	testing.expect(t, !hosted_surface_presenter_has_in_flight(&presenter))
	testing.expect(t, hosted_surface_presenter_resize(&presenter, 640, 480, 640, 480, 1) == .Invalid_Input)
	testing.expect(t, hosted_surface_presenter_set_visible(&presenter, false) == .Invalid_Input)
	testing.expect(t, hosted_surface_presenter_request_repaint(&presenter) == .Invalid_Input)
	_, _, _, visibility_ok := hosted_surface_presenter_visibility(&presenter)
	testing.expect(t, !visibility_ok)
	_, diagnostics_ok := hosted_surface_presenter_diagnostics(&presenter)
	testing.expect(t, !diagnostics_ok, "an uninitialized presenter has no retirement diagnostics")
	testing.expect(t, hosted_surface_presenter_destroy(&presenter))
}

@(test)
test_hosted_surface_timing_ring_drains_oldest_first :: proc(t: ^testing.T) {
	buffer: hosted_surface_timing_buffer
	hosted_surface_timing_record(&buffer, Hosted_Surface_Timing_Sample{display_revision=11})
	hosted_surface_timing_record(&buffer, Hosted_Surface_Timing_Sample{display_revision=12})

	output: [2]Hosted_Surface_Timing_Sample
	count := hosted_surface_timing_take(&buffer, output[:1])
	testing.expect_value(t, count, 1)
	testing.expect_value(t, output[0].display_revision, 11)
	count = hosted_surface_timing_take(&buffer, output[:])
	testing.expect_value(t, count, 1)
	testing.expect_value(t, output[0].display_revision, 12)
	testing.expect_value(t, buffer.count, 0)
}

@(test)
test_hosted_surface_timing_ring_bounds_and_overwrites_oldest :: proc(t: ^testing.T) {
	buffer: hosted_surface_timing_buffer
	for i in 0..<(HOSTED_SURFACE_TIMING_SAMPLE_CAPACITY + 3) {
		hosted_surface_timing_record(&buffer, Hosted_Surface_Timing_Sample{display_revision=u64(i+1)})
	}
	testing.expect_value(t, buffer.count, HOSTED_SURFACE_TIMING_SAMPLE_CAPACITY)
	testing.expect_value(t, buffer.overwritten, 3)

	output: [HOSTED_SURFACE_TIMING_SAMPLE_CAPACITY]Hosted_Surface_Timing_Sample
	count := hosted_surface_timing_take(&buffer, output[:])
	testing.expect_value(t, count, HOSTED_SURFACE_TIMING_SAMPLE_CAPACITY)
	testing.expect_value(t, output[0].display_revision, 4)
	testing.expect_value(t, output[count-1].display_revision, u64(HOSTED_SURFACE_TIMING_SAMPLE_CAPACITY+3))
	testing.expect_value(t, buffer.count, 0)
}

@(test)
test_hosted_surface_is_reconfigured_only_for_a_new_size :: proc(t: ^testing.T) {
	configuration := wgpu.SurfaceConfiguration{width=640, height=480}
	testing.expect(t, hosted_surface_configured_at(configuration, 640, 480),
		"SDL's second event for one resize must not replace the swapchain again")
	testing.expect(t, !hosted_surface_configured_at(configuration, 641, 480))
	testing.expect(t, !hosted_surface_configured_at(configuration, 640, 481))
	testing.expect(t, !hosted_surface_configured_at({}, 0, 0))
}
