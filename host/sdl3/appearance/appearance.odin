package sdl3_appearance

// Shared SDL3 host appearance-preference detection.
//
// Both Alicorn SDL3 hosts consume this package: the reference SDL_GPU host
// (native/sdl_gpu) and the hosted SDL3/WebGPU host (host/sdl3). Platform
// adapters in appearance_{windows,darwin,other}.odin read the user's native
// accessibility preferences and coalesce notifications into one host wake;
// the event loop later rereads the snapshot and passes it to the Runtime via
// style_root_accessibility_observation_set (directly or through
// hosted_runtime_set_appearance). Light/dark comes from SDL's cached system
// theme so every platform keeps its existing behavior.

import alicorn "alicorn:runtime"
import "core:sync"
import "vendor:sdl3"

Appearance_Field :: alicorn.Accessibility_Appearance_Field
Appearance_Known_Fields :: alicorn.Accessibility_Appearance_Known_Fields

// Snapshot distinguishes unsupported/failed native queries from a known false
// preference. Unknown values never erase the last known value or the Alicorn
// default.
Snapshot :: struct {
	preferences:      alicorn.Accessibility_Appearance_Preferences,
	known:            Appearance_Known_Fields,
	text_scale:       f32,
	text_scale_known: bool,
}

// Wake_Proc posts the owning host's event-loop wake. Both hosts pass a
// procedure that pushes an SDL user event for their own event/application
// identity; the appearance layer never owns the loop.
Wake_Proc :: #type proc(data: rawptr) -> bool

Monitor :: struct {
	wake:            Wake_Proc,
	wake_data:       rawptr,
	platform_data:   rawptr,
	snapshot:        Snapshot,
	refresh_pending: u32,
	wake_queued:     u32,
	active:          u32,
}

snapshot_merge :: proc(
	previous: Snapshot,
	observed: Snapshot,
) -> (merged: Snapshot, appearance_changed: bool) {
	merged = previous
	for field in Appearance_Field {
		if field not_in observed.known { continue }
		merged.known += {field}
		switch field {
		case .Increased_Contrast:
			merged.preferences.increased_contrast = observed.preferences.increased_contrast
		case .Reduce_Motion:
			merged.preferences.reduce_motion = observed.preferences.reduce_motion
		case .Reduce_Transparency:
			merged.preferences.reduce_transparency = observed.preferences.reduce_transparency
		case .Differentiate_Without_Color:
			merged.preferences.differentiate_without_color = observed.preferences.differentiate_without_color
		}
	}
	if observed.text_scale_known {
		merged.text_scale = observed.text_scale
		merged.text_scale_known = true
	}
	appearance_changed = merged.preferences != previous.preferences ||
		merged.text_scale != previous.text_scale || merged.text_scale_known != previous.text_scale_known
	return
}

// snapshot_observation converts one merged snapshot into the normalized host
// observation. color_scheme is Unknown so the Runtime setter preserves the
// separately reported light/dark value.
snapshot_observation :: proc(snapshot: Snapshot) -> alicorn.Accessibility_Appearance_Observation {
	return alicorn.Accessibility_Appearance_Observation{
		preferences=snapshot.preferences,
		known=snapshot.known,
		text_scale=snapshot.text_scale,
		text_scale_known=snapshot.text_scale_known,
	}
}

// observation_merge_snapshot layers a platform snapshot over a caller-provided
// observation while preserving the caller's color scheme and any fields the
// platform could not report.
observation_merge_snapshot :: proc(
	previous: alicorn.Accessibility_Appearance_Observation,
	observed: Snapshot,
) -> alicorn.Accessibility_Appearance_Observation {
	merged := previous
	prior := Snapshot{
		preferences=previous.preferences,
		known=previous.known,
		text_scale=previous.text_scale,
		text_scale_known=previous.text_scale_known,
	}
	next, _ := snapshot_merge(prior, observed)
	merged.preferences = next.preferences
	merged.known = next.known
	merged.text_scale = next.text_scale
	merged.text_scale_known = next.text_scale_known
	return merged
}

// Notification callbacks only mark a refresh and queue one host-only wake.
// Platform queries and Runtime mutation happen later on the event loop.
monitor_request_refresh :: proc(monitor: ^Monitor) {
	if monitor == nil || sync.atomic_load(&monitor.active) == 0 { return }
	sync.atomic_store(&monitor.refresh_pending, 1)
	if monitor.wake != nil && sync.atomic_exchange(&monitor.wake_queued, 1) == 0 {
		if !monitor.wake(monitor.wake_data) {
			sync.atomic_store(&monitor.wake_queued, 0)
		}
	}
}

monitor_pending :: proc(monitor: ^Monitor) -> bool {
	return monitor != nil && sync.atomic_load(&monitor.refresh_pending) != 0
}

monitor_take_pending :: proc(monitor: ^Monitor) -> bool {
	if monitor == nil { return false }
	sync.atomic_store(&monitor.wake_queued, 0)
	return sync.atomic_exchange(&monitor.refresh_pending, 0) != 0
}

monitor_merge_snapshot :: proc(
	monitor: ^Monitor,
	observed: Snapshot,
) -> alicorn.Accessibility_Appearance_Observation {
	if monitor == nil { return snapshot_observation(observed) }
	next, _ := snapshot_merge(monitor.snapshot, observed)
	monitor.snapshot = next
	return snapshot_observation(next)
}

monitor_apply_snapshot :: proc(
	monitor: ^Monitor,
	rt: ^alicorn.Runtime,
	observed: Snapshot,
) -> bool {
	if monitor == nil { return false }
	next, _ := snapshot_merge(monitor.snapshot, observed)
	monitor.snapshot = next
	if rt != nil {
		return alicorn.style_root_accessibility_observation_set(rt, snapshot_observation(next))
	}
	return false
}

// monitor_take_pending_snapshot consumes a queued notification and rereads the
// platform. ready is false when nothing was pending or the monitor is inactive.
monitor_take_pending_snapshot :: proc(monitor: ^Monitor) -> (observed: Snapshot, ready: bool) {
	if monitor == nil || sync.atomic_load(&monitor.active) == 0 || !monitor_take_pending(monitor) {
		return {}, false
	}
	return platform_snapshot_read(monitor), true
}

// monitor_refresh applies one pending platform reread to rt. Hosts that update
// through another API (the hosted runtime's hosted_runtime_set_appearance) can
// take the pending snapshot, merge it with monitor_merge_snapshot, and deliver
// the resulting observation through their own entry point.
monitor_refresh :: proc(monitor: ^Monitor, rt: ^alicorn.Runtime) -> bool {
	observed, ready := monitor_take_pending_snapshot(monitor)
	if !ready { return false }
	return monitor_apply_snapshot(monitor, rt, observed)
}

color_scheme_from_sdl :: proc(theme: sdl3.SystemTheme) -> alicorn.Color_Scheme {
	switch theme {
	case .LIGHT: return .Light
	case .DARK: return .Dark
	case .UNKNOWN: return .Unknown
	}
	return .Unknown
}

// color_scheme_refresh adopts SDL's cached system theme. SDL posts
// SYSTEM_THEME_CHANGED, which wakes the loop, but that event belongs to no
// window; reading the cached value after every pump keeps each window current
// without routing it. An unchanged value does no work.
color_scheme_refresh :: proc(rt: ^alicorn.Runtime, theme: sdl3.SystemTheme) -> bool {
	if rt == nil { return false }
	observation := alicorn.style_root_accessibility_observation_get(rt)
	scheme := color_scheme_from_sdl(theme)
	if scheme == .Unknown || scheme == observation.color_scheme { return false }
	observation.color_scheme = scheme
	return alicorn.style_root_accessibility_observation_set(rt, observation)
}
