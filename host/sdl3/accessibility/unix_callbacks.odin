#+build linux

package sdl3_accessibility

import "core:sync"

// AccessKit C 0.23.1 ships the AT-SPI (Unix) adapter in the same static
// library the pinned odin-accesskit package links. The binding currently
// declares only the Windows and macOS adapters, so expose the small Unix
// adapter boundary here without adding another semantic projection.
Unix_Deactivation_Handler :: proc "c" (userdata: rawptr)

foreign import accesskit_unix "accesskit_c:libaccesskit.a"
foreign accesskit_unix {
	accesskit_unix_adapter_new :: proc "c" (
		activation_handler: Unix_Activation_Handler,
		activation_userdata: rawptr,
		action_handler: Unix_Action_Handler,
		action_userdata: rawptr,
		deactivation_handler: Unix_Deactivation_Handler,
		deactivation_userdata: rawptr,
	) -> rawptr ---
	accesskit_unix_adapter_free :: proc "c" (adapter: rawptr) ---
	accesskit_unix_adapter_update_if_active :: proc "c" (
		adapter: rawptr,
		update_factory: Unix_Update_Factory,
		update_factory_userdata: rawptr,
	) ---
	accesskit_unix_adapter_set_root_window_bounds :: proc "c" (
		adapter: rawptr,
		outer, inner: Native_Accessibility_Window_Rect,
	) ---
	accesskit_unix_adapter_update_window_focus_state :: proc "c" (
		adapter: rawptr,
		is_focused: bool,
	) ---
}

Unix_Activation_Handler :: #type proc "c" (userdata: rawptr) -> rawptr
Unix_Action_Handler :: #type proc "c" (request: rawptr, userdata: rawptr)
Unix_Update_Factory :: #type proc "c" (userdata: rawptr) -> rawptr

// AccessKit's Unix adapter removes an adapter asynchronously on its D-Bus
// thread. Callback userdata therefore cannot be a host pointer: a callback
// could arrive after the window host is destroyed. Handlers receive a stable
// numeric registration ID instead, and shutdown removes the mapping before
// releasing the host. The fixed registry keeps this bounded and allocation-free.
UNIX_CALLBACK_SLOTS :: 64

Unix_Callback_Entry :: struct {
	id:        u64,
	host:      rawptr,
	in_flight: int,
	removing:  bool,
}

unix_callback_entries: [UNIX_CALLBACK_SLOTS]Unix_Callback_Entry
unix_callback_next_id: u64
unix_callback_mutex: sync.Mutex
unix_callback_condition: sync.Cond

unix_callback_id :: proc(userdata: rawptr) -> u64 {
	return u64(uintptr(userdata))
}

unix_callback_register :: proc(host_raw: rawptr) -> u64 {
	if host_raw == nil { return 0 }
	sync.mutex_lock(&unix_callback_mutex)
	defer sync.mutex_unlock(&unix_callback_mutex)
	for &entry in unix_callback_entries {
		if entry.id != 0 || entry.removing { continue }
		unix_callback_next_id += 1
		if unix_callback_next_id == 0 { unix_callback_next_id = 1 }
		entry.id = unix_callback_next_id
		entry.host = host_raw
		entry.in_flight = 0
		entry.removing = false
		return entry.id
	}
	return 0
}

unix_callback_acquire :: proc(id: u64) -> (host: ^Native_Accessibility_Host, ok: bool) {
	if id == 0 { return nil, false }
	sync.mutex_lock(&unix_callback_mutex)
	defer sync.mutex_unlock(&unix_callback_mutex)
	for &entry in unix_callback_entries {
		if entry.id != id || entry.removing || entry.host == nil { continue }
		entry.in_flight += 1
		return cast(^Native_Accessibility_Host)entry.host, true
	}
	return nil, false
}

unix_callback_release :: proc(id: u64) {
	if id == 0 { return }
	sync.mutex_lock(&unix_callback_mutex)
	defer sync.mutex_unlock(&unix_callback_mutex)
	for &entry in unix_callback_entries {
		if entry.id != id { continue }
		if entry.in_flight > 0 { entry.in_flight -= 1 }
		if entry.removing && entry.in_flight == 0 {
			sync.cond_broadcast(&unix_callback_condition)
		}
		return
	}
}

unix_callback_unregister :: proc(id: u64) {
	if id == 0 { return }
	sync.mutex_lock(&unix_callback_mutex)
	defer sync.mutex_unlock(&unix_callback_mutex)
	for &entry in unix_callback_entries {
		if entry.id != id { continue }
		entry.removing = true
		entry.host = nil
		// Publish the closed-admission state before waiting for active callbacks
		// so observers can synchronize with the start of teardown.
		sync.cond_broadcast(&unix_callback_condition)
		for entry.in_flight > 0 {
			sync.cond_wait(&unix_callback_condition, &unix_callback_mutex)
		}
		entry = {}
		return
	}
}

native_accessibility_unix_callback_host :: proc(userdata: rawptr) -> (host: ^Native_Accessibility_Host, id: u64, ok: bool) {
	id = unix_callback_id(userdata)
	host, ok = unix_callback_acquire(id)
	return
}

native_accessibility_unix_adapter_create :: proc(host: ^Native_Accessibility_Host) -> bool {
	if host == nil || host.adapter != nil || host.unix_callback_id != 0 { return false }
	id := unix_callback_register(rawptr(host))
	if id == 0 { return false }
	userdata := rawptr(uintptr(id))
	adapter := accesskit_unix_adapter_new(
		native_accessibility_activation_callback, userdata,
		native_accessibility_action_callback, userdata,
		native_accessibility_deactivation_callback, userdata,
	)
	if adapter == nil {
		unix_callback_unregister(id)
		return false
	}
	host.unix_callback_id = id
	host.adapter = adapter
	return true
}

native_accessibility_unix_adapter_destroy :: proc(host: ^Native_Accessibility_Host) {
	if host == nil { return }
	id := host.unix_callback_id
	if id != 0 {
		host.unix_callback_id = 0
		unix_callback_unregister(id)
	}
	if host.adapter != nil {
		accesskit_unix_adapter_free(host.adapter)
		host.adapter = nil
	}
}
