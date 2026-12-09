#+build !js

package sdl3_cursor

import alicorn "alicorn:runtime"
import "vendor:sdl3"

// SDL cursors and SDL_GetCursor/SDL_SetCursor are process-wide. Each SDL3
// application keeps only a registration bit; cursor handles and current SDL
// state belong to this shared manager, not to an individual window.
State :: struct {
	registered: bool,
}

Manager :: struct {
	cursors: [alicorn.Cursor_Kind]^sdl3.Cursor,
	users:   int,
}

manager: Manager

system_cursor :: proc(kind: alicorn.Cursor_Kind) -> sdl3.SystemCursor {
	switch kind {
	case .Default: return .DEFAULT
	case .Text: return .TEXT
	case .Resize_Horizontal: return .EW_RESIZE
	case .Resize_Vertical: return .NS_RESIZE
	}
	return .DEFAULT
}

// cursor_should_apply compares against SDL's actual process-wide selection.
// A per-window cached kind is incorrect: another window may have changed the
// global cursor since this window last received input.
cursor_should_apply :: proc(current, desired: ^sdl3.Cursor) -> bool {
	return desired != nil && current != desired
}

init :: proc(state: ^State) {
	if state == nil || state.registered { return }
	state.registered = true
	manager.users += 1
}

// apply sets kind for the SDL process. It reports whether SDL's active cursor
// changed. The caller must invoke this on SDL's owner thread.
apply :: proc(state: ^State, kind: alicorn.Cursor_Kind) -> bool {
	if state == nil { return false }
	init(state)
	if manager.cursors[kind] == nil {
		manager.cursors[kind] = sdl3.CreateSystemCursor(system_cursor(kind))
	}
	desired := manager.cursors[kind]
	if !cursor_should_apply(sdl3.GetCursor(), desired) { return false }
	return sdl3.SetCursor(desired)
}

// update applies rt's pointer cursor only while window is under the mouse.
update :: proc(state: ^State, rt: ^alicorn.Runtime, window: ^sdl3.Window) -> bool {
	if state == nil || rt == nil || window == nil || sdl3.GetMouseFocus() != window { return false }
	return apply(state, alicorn.pointer_cursor(rt))
}

destroy :: proc(state: ^State) {
	if state == nil || !state.registered { return }
	state.registered = false
	manager.users -= 1
	if manager.users <= 0 {
		manager.users = 0
		current := sdl3.GetCursor()
		for cursor in manager.cursors {
			if cursor != nil && cursor == current {
				_ = sdl3.SetCursor(nil)
				break
			}
		}
		for cursor in manager.cursors {
			if cursor != nil { sdl3.DestroyCursor(cursor) }
		}
		manager = {}
	}
	state^ = {}
}
