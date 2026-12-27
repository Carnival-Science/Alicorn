package alicorn_sdl_gpu

// The reference SDL_GPU host is a thin consumer of the shared SDL3 appearance
// detection in alicorn:host/sdl3/appearance. The old native_* names stay as
// aliases so this host's event loop and tests keep their established call
// sites; platform queries live in the shared package only.

import sdl_appearance "alicorn:host/sdl3/appearance"
import caret_blink_host "alicorn:host/caret_blink"
import "vendor:sdl3"
import alicorn "../../runtime"

Native_Appearance_Field :: sdl_appearance.Appearance_Field
Native_Appearance_Known_Fields :: sdl_appearance.Appearance_Known_Fields
Native_Appearance_Snapshot :: sdl_appearance.Snapshot
Native_Appearance_Monitor :: sdl_appearance.Monitor

native_appearance_snapshot_merge :: sdl_appearance.snapshot_merge
native_appearance_monitor_request_refresh :: sdl_appearance.monitor_request_refresh
native_appearance_monitor_pending :: sdl_appearance.monitor_pending
native_appearance_monitor_take_pending :: sdl_appearance.monitor_take_pending
native_appearance_monitor_apply_snapshot :: sdl_appearance.monitor_apply_snapshot
native_color_scheme_from_sdl :: sdl_appearance.color_scheme_from_sdl
native_color_scheme_refresh :: sdl_appearance.color_scheme_refresh

// native_caret_blink_apply adapts the platform's text insertion point blink
// alongside the appearance monitor's lifetime, as this host always did.
native_caret_blink_apply :: proc(rt: ^alicorn.Runtime) {
	caret_blink_host.apply(rt)
	when ODIN_OS == .Darwin {
		alicorn.text_caret_blink_configure(rt, 500_000_000, true)
	}
}

@(private)
native_appearance_monitor_wake :: proc(data: rawptr) -> bool {
	return native_host_event_wake(cast(^Native_Host_Event_Waker)data)
}

native_appearance_monitor_init :: proc(
	monitor: ^Native_Appearance_Monitor,
	window: ^sdl3.Window,
	host_waker: ^Native_Host_Event_Waker,
	rt: ^alicorn.Runtime,
) -> bool {
	native_caret_blink_apply(rt)
	return sdl_appearance.monitor_init(
		monitor,
		window,
		native_appearance_monitor_wake,
		rawptr(host_waker),
		rt,
	)
}

native_appearance_monitor_refresh :: proc(
	monitor: ^Native_Appearance_Monitor,
	rt: ^alicorn.Runtime,
) -> bool {
	return sdl_appearance.monitor_refresh(monitor, rt)
}

native_appearance_monitor_destroy :: sdl_appearance.monitor_destroy
