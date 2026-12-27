#+build linux

package sdl3_appearance

import "core:sync"
import sdl3 "vendor:sdl3"
import alicorn "alicorn:runtime"

// Linux has no native preference monitor here. Light/dark still comes from
// SDL's cached system theme through color_scheme_refresh; everything else
// keeps the default appearance inputs. A desktop that reports more through
// SDL can be added here without changing either host.

platform_snapshot_read :: proc(monitor: ^Monitor) -> Snapshot {
	_ = monitor
	return {}
}

monitor_init :: proc(
	monitor: ^Monitor,
	window: ^sdl3.Window,
	wake: Wake_Proc,
	wake_data: rawptr,
	rt: ^alicorn.Runtime,
) -> bool {
	_ = window
	_ = rt
	if monitor != nil {
		monitor.wake = nil
		monitor.wake_data = nil
		sync.atomic_store(&monitor.active, 1)
	}
	return false
}

monitor_destroy :: proc(monitor: ^Monitor) {
	if monitor == nil { return }
	sync.atomic_store(&monitor.active, 0)
	monitor.wake = nil
	monitor.wake_data = nil
	monitor.platform_data = nil
}
