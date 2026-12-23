#+build !js

package sdl3_input

import alicorn "alicorn:runtime"
import "vendor:sdl3"

// Pointer_Button_State preserves the logical button selected on pointer-down
// until the matching physical release, even if modifier keys change mid-press.
Pointer_Button_State :: struct {
	logical_by_physical: [8]int,
}

pointer_button_state_clear :: proc(state: ^Pointer_Button_State) {
	if state != nil { state^ = {} }
}

input_modifier_is_set :: proc(modifiers, mask: sdl3.Keymod) -> bool {
	return modifiers&mask != sdl3.Keymod{}
}

pointer_modifiers_from_sdl :: proc(modifiers: sdl3.Keymod) -> alicorn.Input_Modifiers {
	return alicorn.Input_Modifiers{
		shift=input_modifier_is_set(modifiers, sdl3.KMOD_SHIFT),
		control=input_modifier_is_set(modifiers, sdl3.KMOD_CTRL),
		alt=input_modifier_is_set(modifiers, sdl3.KMOD_ALT),
		super=input_modifier_is_set(modifiers, sdl3.KMOD_GUI),
	}
}

text_primary_modifier_from_sdl :: proc(modifiers: sdl3.Keymod) -> bool {
	when ODIN_OS == .Darwin {
		return input_modifier_is_set(modifiers, sdl3.KMOD_GUI)
	} else {
		return input_modifier_is_set(modifiers, sdl3.KMOD_CTRL)
	}
}

// menu_modifiers_from_sdl converts SDL modifier state into the runtime's
// platform-neutral menu shortcut vocabulary. Primary is Ctrl on Windows/Linux
// and Command on macOS; Super is the Windows key on Windows/Linux and Control
// on macOS. Shortcut matching requires an exact set, so this conversion is
// shared by every SDL3 host rather than re-derived at each accelerator site.
menu_modifiers_from_sdl :: proc(modifiers: sdl3.Keymod) -> alicorn.Menu_Modifiers {
	result: alicorn.Menu_Modifiers
	if text_primary_modifier_from_sdl(modifiers) { result += {.Primary} }
	if input_modifier_is_set(modifiers, sdl3.KMOD_SHIFT) { result += {.Shift} }
	if input_modifier_is_set(modifiers, sdl3.KMOD_ALT) { result += {.Alt} }
	when ODIN_OS == .Darwin {
		if input_modifier_is_set(modifiers, sdl3.KMOD_CTRL) { result += {.Super} }
	} else {
		if input_modifier_is_set(modifiers, sdl3.KMOD_GUI) { result += {.Super} }
	}
	return result
}

text_word_modifier_from_sdl :: proc(modifiers: sdl3.Keymod) -> bool {
	when ODIN_OS == .Darwin {
		return input_modifier_is_set(modifiers, sdl3.KMOD_ALT)
	} else {
		return input_modifier_is_set(modifiers, sdl3.KMOD_CTRL)
	}
}

text_line_modifier_from_sdl :: proc(modifiers: sdl3.Keymod) -> bool {
	when ODIN_OS == .Darwin {
		return input_modifier_is_set(modifiers, sdl3.KMOD_GUI)
	} else {
		return false
	}
}

text_document_modifier_from_sdl :: proc(modifiers: sdl3.Keymod) -> bool {
	when ODIN_OS == .Darwin {
		return text_primary_modifier_from_sdl(modifiers)
	} else {
		return input_modifier_is_set(modifiers, sdl3.KMOD_CTRL)
	}
}

text_key_event_from_sdl :: proc(
	key: sdl3.Keycode,
	modifiers: sdl3.Keymod,
) -> (event: alicorn.Application_Text_Key_Event, mapped: bool) {
	spec, _ := key_spec_from_sdl(key)
	return alicorn.application_text_key_from_spec(spec, pointer_modifiers_from_sdl(modifiers))
}

pointer_button_from_sdl :: proc(button: int, modifiers: alicorn.Input_Modifiers) -> int {
	when ODIN_OS == .Darwin {
		// Cocoa's conventional context-click gesture is Control + primary click.
		// Preserve the modifier snapshot, but expose the gesture as secondary so
		// applications can use one portable context-menu path.
		if button == alicorn.POINTER_BUTTON_PRIMARY && modifiers.control {
			return alicorn.POINTER_BUTTON_SECONDARY
		}
	}
	switch button {
	case sdl3.BUTTON_X1: return alicorn.POINTER_BUTTON_BACK
	case sdl3.BUTTON_X2: return alicorn.POINTER_BUTTON_FORWARD
	}
	return button
}

pointer_event_from_sdl :: proc(
	event: sdl3.Event,
	modifiers: sdl3.Keymod,
	button_state: ^Pointer_Button_State = nil,
) -> (value: alicorn.Pointer_Event, ok: bool) {
	// SDL mouse coordinates are window-logical coordinates. They are passed
	// through unchanged; only the compositor converts logical geometry to pixels.
	neutral_modifiers := pointer_modifiers_from_sdl(modifiers)
	if event.type == .WINDOW_FOCUS_LOST {
		// SDL may not deliver the matching button-up after focus/capture is lost.
		pointer_button_state_clear(button_state)
	}
	if event.type == .MOUSE_MOTION {
		return alicorn.Pointer_Event{
			kind=.Move,
			x=event.motion.x,
			y=event.motion.y,
			modifiers=neutral_modifiers,
		}, true
	}
	if event.type == .MOUSE_BUTTON_DOWN {
		physical_button := int(event.button.button)
		button := pointer_button_from_sdl(physical_button, neutral_modifiers)
		if button_state != nil && physical_button > 0 && physical_button < len(button_state.logical_by_physical) {
			button_state.logical_by_physical[physical_button] = button
		}
		return alicorn.Pointer_Event{
			kind=.Down,
			x=event.button.x,
			y=event.button.y,
			button=button,
			modifiers=neutral_modifiers,
			click_count=event.button.clicks,
		}, true
	}
	if event.type == .MOUSE_BUTTON_UP {
		physical_button := int(event.button.button)
		button := pointer_button_from_sdl(physical_button, neutral_modifiers)
		if button_state != nil && physical_button > 0 && physical_button < len(button_state.logical_by_physical) {
			if logical_button := button_state.logical_by_physical[physical_button]; logical_button != 0 {
				button = logical_button
			}
			button_state.logical_by_physical[physical_button] = 0
		}
		return alicorn.Pointer_Event{
			kind=.Up,
			x=event.button.x,
			y=event.button.y,
			button=button,
			modifiers=neutral_modifiers,
			click_count=event.button.clicks,
		}, true
	}
	return alicorn.Pointer_Event{}, false
}

pointer_modifier_state_update :: proc(modifiers: ^sdl3.Keymod, event: sdl3.Event) {
	if modifiers == nil { return }
	if event.type == .KEY_DOWN || event.type == .KEY_UP {
		modifiers^ = event.key.mod
	} else if event.type == .WINDOW_FOCUS_LOST {
		modifiers^ = {}
	} else if event.type == .WINDOW_FOCUS_GAINED {
		modifiers^ = sdl3.GetModState()
	}
}

focused_control_key_from_sdl :: proc(key: sdl3.Keycode) -> (mapped: alicorn.Application_Key, ok: bool) {
	switch key {
	case sdl3.K_SPACE: return .Toggle, true
	case sdl3.K_RETURN, sdl3.K_KP_ENTER: return .Return, true
	case sdl3.K_LEFT: return .Left, true
	case sdl3.K_DOWN: return .Down, true
	case sdl3.K_RIGHT: return .Right, true
	case sdl3.K_UP: return .Up, true
	case sdl3.K_PAGEUP: return .Page_Up, true
	case sdl3.K_PAGEDOWN: return .Page_Down, true
	case sdl3.K_HOME: return .Home, true
	case sdl3.K_END: return .End, true
	case: return {}, false
	}
}

context_menu_key_from_sdl :: proc(key: sdl3.Keycode) -> alicorn.Context_Menu_Key {
	switch key {
	case sdl3.K_UP: return .Up
	case sdl3.K_DOWN: return .Down
	case sdl3.K_HOME: return .Home
	case sdl3.K_END: return .End
	case sdl3.K_RETURN, sdl3.K_KP_ENTER, sdl3.K_SPACE: return .Activate
	case sdl3.K_ESCAPE: return .Cancel
	case: return .Other
	}
}

// application_key_from_sdl maps the common native shortcuts shared by SDL3
// hosts. Navigation and Space are translated even while a text owner is
// focused; the shared runtime policy decides whether they preempt the text
// owner. Character-ambiguous convenience commands remain gated here so ordinary
// typing cannot be mistaken for a command.
application_key_from_sdl :: proc(
	key: sdl3.Keycode,
	modifiers: sdl3.Keymod,
	text_input_focused := false,
) -> (mapped: alicorn.Application_Key, ok: bool) {
	spec, _ := key_spec_from_sdl(key)
	// The keypad and the shifted plus key zoom like their main-row twins.
	switch key {
	case sdl3.K_PLUS, sdl3.K_KP_PLUS: spec = .Equal
	case sdl3.K_KP_MINUS: spec = .Minus
	case sdl3.K_KP_0: spec = .Zero
	}
	return alicorn.application_key_from_spec(spec, pointer_modifiers_from_sdl(modifiers), text_input_focused)
}

scroll_event_from_sdl :: proc(wheel: sdl3.MouseWheelEvent, modifiers: alicorn.Input_Modifiers) -> alicorn.Scroll_Event {
	// SDL X is positive toward the right of the document; Alicorn's deltas
	// describe content motion (positive right/down), so only X needs negating.
	// SDL Y already matches. Natural scrolling is already encoded in the values:
	// do not apply FLIPPED again.
	return alicorn.Scroll_Event{
		delta_x=-wheel.x,
		delta_y=wheel.y,
		ticks_x=-int(wheel.integer_x),
		ticks_y=int(wheel.integer_y),
		x=wheel.mouse_x,
		y=wheel.mouse_y,
		modifiers=modifiers,
	}
}
