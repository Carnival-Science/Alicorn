#+build !windows

package diagnostics

calibrate_clock :: proc(host_now: proc() -> u64) -> Clock_Calibration { return {} }
