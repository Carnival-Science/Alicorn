#+build windows
package alicorn

import "core:sys/windows"

foreign import scaling_kernel32 "system:Kernel32.lib"

@(default_calling_convention="system")
foreign scaling_kernel32 {
	QueryThreadCycleTime :: proc(thread: windows.HANDLE, cycles: ^u64) -> windows.BOOL ---
}

// scaling_clock counts what this thread executed. Time spent waiting for a
// processor while other tests or programs run does not count.
scaling_clock :: proc() -> (cycles: u64) {
	QueryThreadCycleTime(windows.GetCurrentThread(), &cycles)
	return
}
