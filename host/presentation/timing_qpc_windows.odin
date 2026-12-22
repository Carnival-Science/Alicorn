package presentation_host

import win "core:sys/windows"

hosted_timing_qpc :: proc() -> (counter, frequency: u64) {
	value, rate: win.LARGE_INTEGER
	if !win.QueryPerformanceCounter(&value) || !win.QueryPerformanceFrequency(&rate) { return }
	if value > 0 && rate > 0 { return u64(value), u64(rate) }
	return
}
