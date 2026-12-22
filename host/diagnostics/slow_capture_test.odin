package diagnostics

import "core:testing"
import "core:strings"

@(test)
test_slow_capture_bounds_and_latches :: proc(t: ^testing.T) {
	recorder: Recorder
	state: Slow_Capture
	record(&recorder, Sample{timestamp_ns=10})
	testing.expect(t, !slow_capture_observe(&state, &recorder, 0, 100, 10, true))
	testing.expect(t, !slow_capture_observe(&state, &recorder, 50, 100, 10, false))
	testing.expect(t, !slow_capture_observe(&state, &recorder, 50, 49, 10, true))
	testing.expect(t, !state.triggered)
	testing.expect(t, !slow_capture_observe(&state, &recorder, 50, 50, 10, true))
	testing.expect(t, state.triggered && state.trigger_sequence == 1)
	for i in 0..<SLOW_CAPTURE_AFTER_SAMPLES-1 {
		record(&recorder, Sample{timestamp_ns=u64(i+11)})
		testing.expect(t, !slow_capture_observe(&state, &recorder, 50, 0, 11, false))
	}
	record(&recorder, Sample{timestamp_ns=20})
	testing.expect(t, slow_capture_observe(&state, &recorder, 50, 0, 20, false))
	testing.expect(t, !slow_capture_observe(&state, &recorder, 50, 100, 30, true))
	state = {}
	_ = slow_capture_observe(&state, &recorder, 50, 100, 100, true)
	testing.expect(t, slow_capture_observe(&state, &recorder, 50, 0, 100+SLOW_CAPTURE_WAIT_NS, false))
}

@(test)
test_timeline_clock_calibration :: proc(t: ^testing.T) {
	recorder: Recorder
	json := timeline_json(&recorder, Clock_Calibration{host_ns=1000, counter=2000, frequency=10000000, uncertainty_ns=3})
	defer delete(json)
	testing.expect(t, strings.contains(json, `"domain": "windows_qpc"`))
	testing.expect(t, strings.contains(json, `"frequency": 10000000`))
	testing.expect(t, strings.contains(json, `"uncertainty_ns": 3`))
}

@(test)
test_slow_capture_options :: proc(t: ^testing.T) {
	options := parse_options([]string{"app", "--slow-frame-ms=24", "--slow-frame-dir=somewhere"})
	testing.expect(t, options.slow_frame_ns == 24_000_000)
	testing.expect(t, options.slow_frame_dir == "somewhere")
	testing.expect(t, !options.enabled, "slow capture alone does not enable timed or screenshot captures")
	invalid := parse_options([]string{"app", "--slow-frame-ms=-1", "--slow-frame-ms=60001"})
	testing.expect(t, invalid.slow_frame_ns == 0)
}
