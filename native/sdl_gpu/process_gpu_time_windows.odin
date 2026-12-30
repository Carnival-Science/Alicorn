package alicorn_sdl_gpu

// The GPU time Windows has charged to this process, for validation fixtures.
// SDL_GPU has no timestamp queries. The graphics scheduler counts how long each
// engine ran a process's work and publishes it as a performance counter, which
// is the figure Task Manager shows. It has no waiting or CPU time in it.

import "core:fmt"
import "core:os"
import win "core:sys/windows"

foreign import pdh "system:pdh.lib"

@(private="file")
Pdh_Raw_Counter :: struct {
	status: win.DWORD,
	time: win.FILETIME,
	first, second: i64,
	multi: win.DWORD,
}

@(private="file")
Pdh_Raw_Item :: struct {
	name: win.LPCWSTR,
	value: Pdh_Raw_Counter,
}

@(private="file", default_calling_convention="system")
foreign pdh {
	PdhOpenQueryW :: proc(source: win.LPCWSTR, user: uintptr, query: ^win.HANDLE) -> win.LONG ---
	PdhAddEnglishCounterW :: proc(query: win.HANDLE, path: win.LPCWSTR, user: uintptr, counter: ^win.HANDLE) -> win.LONG ---
	PdhCollectQueryData :: proc(query: win.HANDLE) -> win.LONG ---
	PdhGetRawCounterArrayW :: proc(counter: win.HANDLE, size, count: ^win.DWORD, items: [^]Pdh_Raw_Item) -> win.LONG ---
	PdhCloseQuery :: proc(query: win.HANDLE) -> win.LONG ---
}

@(private="file")
PDH_MORE_DATA :: win.LONG(-2147481646) // 0x800007D2

// process_gpu_time_ns is the running total over all engines, or ok=false where
// the counter does not exist (before Windows 10 1709, or without a GPU driver
// that supports it).
process_gpu_time_ns :: proc() -> (ns: i64, ok: bool) {
	query, counter: win.HANDLE
	if PdhOpenQueryW(nil, 0, &query) != 0 { return }
	defer PdhCloseQuery(query)
	path := fmt.tprintf("\\GPU Engine(pid_%d_*)\\Running Time", os.get_pid())
	if PdhAddEnglishCounterW(query, win.utf8_to_wstring(path), 0, &counter) != 0 { return }
	if PdhCollectQueryData(query) != 0 { return }
	size, count: win.DWORD
	if PdhGetRawCounterArrayW(counter, &size, &count, nil) != PDH_MORE_DATA { return }
	buffer := make([]u64, int(size)/8+1, context.temp_allocator)
	items := cast([^]Pdh_Raw_Item)raw_data(buffer)
	if PdhGetRawCounterArrayW(counter, &size, &count, items) != 0 { return }
	// The counter is in units of 100 ns.
	for item in items[:count] { ns += item.value.first*100 }
	return ns, count > 0
}
