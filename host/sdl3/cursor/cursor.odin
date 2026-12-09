#+build !js

package sdl3_cursor

import alicorn "alicorn:runtime"
import "vendor:sdl3"

// Applies the runtime's pointer cursor to an SDL window. SDL system cursors are
// created lazily, once per kind, and applied only when the kind changes while
// the window has mouse focus (SDL cursors are process-wide).

State :: struct {
	cursors: [alicorn.Cursor_Kind]^sdl3.Cursor,
	applied: alicorn.Cursor_Kind,
	known:   bool,
}

system_cursor :: proc(kind: alicorn.Cursor_Kind) -> sdl3.SystemCursor {
	switch kind {
	case .Default: return .DEFAULT
	case .Text: return .TEXT
	case .Resize_Horizontal: return .EW_RESIZE
	case .Resize_Vertical: return .NS_RESIZE
	}
	return .DEFAULT
}

// apply shows kind. It reports whether the cursor changed.
apply :: proc(state: ^State, kind: alicorn.Cursor_Kind) -> bool {
	if state == nil || (state.known && state.applied == kind) { return false }
	if state.cursors[kind] == nil { state.cursors[kind] = sdl3.CreateSystemCursor(system_cursor(kind)) }
	if state.cursors[kind] == nil { return false }
	_ = sdl3.SetCursor(state.cursors[kind])
	state.applied, state.known = kind, true
	return true
}

// update applies rt's pointer cursor if window is the one under the mouse.
update :: proc(state: ^State, rt: ^alicorn.Runtime, window: ^sdl3.Window) -> bool {
	if state == nil || rt == nil || window == nil || sdl3.GetMouseFocus() != window { return false }
	return apply(state, alicorn.pointer_cursor(rt))
}

destroy :: proc(state: ^State) {
	if state == nil { return }
	_ = sdl3.SetCursor(nil)
	for cursor in state.cursors { if cursor != nil { sdl3.DestroyCursor(cursor) } }
	state^ = {}
}
