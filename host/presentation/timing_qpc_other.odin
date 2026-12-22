#+build !windows
package presentation_host

hosted_timing_qpc :: proc() -> (counter, frequency: u64) { return 0, 0 }
