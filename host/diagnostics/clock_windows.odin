#+build windows

package diagnostics

import win "core:sys/windows"

calibrate_clock :: proc(host_now: proc() -> u64) -> (clock: Clock_Calibration) {
	if host_now == nil { return }
	before, after, frequency: win.LARGE_INTEGER
	if !win.QueryPerformanceFrequency(&frequency) || frequency <= 0 { return }
	if !win.QueryPerformanceCounter(&before) { return }
	host_ns := host_now()
	if !win.QueryPerformanceCounter(&after) || before <= 0 || after < before { return }
	span := u64(after-before)
	return Clock_Calibration{
		host_ns=host_ns, counter=u64(before)+span/2, frequency=u64(frequency),
		uncertainty_ns=u64(u128(span)*1_000_000_000/u128(frequency)/2)+1,
	}
}
