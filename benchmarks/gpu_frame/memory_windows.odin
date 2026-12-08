package main

import win32 "core:sys/windows"
import "vendor:directx/dxgi"

// Process memory and this process's video memory, read from Windows and DXGI.
// Video memory is what the driver attributes to the process, summed over
// adapters, so it includes driver-owned allocations the renderer never made.
process_memory :: proc() -> (memory: Process_Memory) {
	counters: win32.PROCESS_MEMORY_COUNTERS_EX
	counters.cb = size_of(counters)
	if win32.GetProcessMemoryInfo(win32.GetCurrentProcess(),
		cast(^win32.PROCESS_MEMORY_COUNTERS)&counters, size_of(counters)) {
		memory.private_bytes = u64(counters.PrivateUsage)
		memory.working_set_bytes = u64(counters.WorkingSetSize)
	}

	factory: ^dxgi.IFactory1
	if dxgi.CreateDXGIFactory1(dxgi.IFactory1_UUID, cast(^rawptr)&factory) < 0 { return }
	defer factory->Release()
	for index := u32(0); ; index += 1 {
		adapter: ^dxgi.IAdapter1
		if factory->EnumAdapters1(index, &adapter) < 0 { break }
		defer adapter->Release()
		adapter3: ^dxgi.IAdapter3
		if adapter->QueryInterface(dxgi.IAdapter3_UUID, cast(^rawptr)&adapter3) < 0 { continue }
		defer adapter3->Release()
		info: dxgi.QUERY_VIDEO_MEMORY_INFO
		if adapter3->QueryVideoMemoryInfo(0, .LOCAL, &info) >= 0 { memory.gpu_local_bytes += info.CurrentUsage }
		if adapter3->QueryVideoMemoryInfo(0, .NON_LOCAL, &info) >= 0 { memory.gpu_shared_bytes += info.CurrentUsage }
	}
	return
}
