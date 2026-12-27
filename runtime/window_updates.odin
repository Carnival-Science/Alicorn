package alicorn

// Windows that show the same application state (#317).
//
// Every window has its own Runtime, and state is ordinary Odin data, so a
// Runtime cannot tell which other windows show what a handler changed. A host
// that owns several windows of one application describes all of them after
// application code may have changed something in any one:
//
//	step each window, then
//	application_windows_update({primary, child})
//
// What counts as such a change is input delivered to a description, an
// application callback the update policies cover, and invalidate_root or
// invalidate_region called outside a description. Resizing, focus, hover, scrolling, motion and
// carets do not count: they belong to one window.
//
// Being described for another window's change is not itself a change, so two
// windows cannot keep each other awake. A window that ends up looking the same
// has nothing to draw and skips presentation.

// application_change_note records that application code may have changed state.
@(private)
application_change_note :: proc(rt: ^Runtime) { rt.application_changes += 1 }

// application_windows_changed notes a change the application made without one of
// its windows, such as in on_stop or on_open_failed. Every other window is told
// at the next application_windows_update.
application_windows_changed :: proc(rt: ^Runtime) {
	if rt == nil { return }
	application_change_note(rt)
	if !rt.invalidated { invalidate_window(rt, "another window of the application opened or closed") }
}

// application_windows_update asks every window to be described once if another
// window's application code ran since the last call. Pass all windows of one
// application, and no window of a different one; nil entries are skipped. Call it
// after stepping a window and before waiting. It returns whether any window now
// needs a description it did not already need.
application_windows_update :: proc(windows: []^Runtime) -> (requested: bool) {
	changed: ^Runtime
	several := false
	for rt in windows {
		if rt == nil || rt.application_changes == rt.application_changes_shared { continue }
		rt.application_changes_shared = rt.application_changes
		several ||= changed != nil
		changed = rt
	}
	if changed == nil { return false }
	for rt in windows {
		if rt == nil || rt.invalidated || (rt == changed && !several) { continue }
		invalidate_window(rt, "another window changed application state")
		requested = true
	}
	return
}
