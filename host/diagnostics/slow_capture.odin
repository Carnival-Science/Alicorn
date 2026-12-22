package diagnostics

// One capture per run bounds overhead and disk use even if every frame is slow.
// The deadline also completes capture when the application becomes idle.
SLOW_CAPTURE_AFTER_SAMPLES :: 8
SLOW_CAPTURE_WAIT_NS :: 250_000_000

Slow_Capture :: struct {
	triggered, ready: bool,
	trigger_sequence, trigger_ns, elapsed_ns, threshold_ns, deadline_ns: u64,
}

slow_capture_observe :: proc(
	state: ^Slow_Capture, recorder: ^Recorder, threshold_ns, elapsed_ns, now_ns: u64,
	presented: bool,
) -> bool {
	if state == nil || recorder == nil || threshold_ns == 0 || state.ready { return false }
	if !state.triggered {
		if !presented || elapsed_ns < threshold_ns { return false }
		state^ = Slow_Capture{
			triggered=true, trigger_sequence=recorder.sequence, trigger_ns=now_ns,
			elapsed_ns=elapsed_ns, threshold_ns=threshold_ns, deadline_ns=now_ns+SLOW_CAPTURE_WAIT_NS,
		}
		return false
	}
	if recorder.sequence-state.trigger_sequence >= SLOW_CAPTURE_AFTER_SAMPLES || now_ns >= state.deadline_ns {
		state.ready = true
		return true
	}
	return false
}
