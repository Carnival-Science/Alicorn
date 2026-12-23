package web_host

import "core:strings"
import alicorn "alicorn:runtime"

// Browser_Key_Event is the small KeyboardEvent projection needed for Alicorn
// command mapping. Browser DOM events remain owned by the web host; Runtime
// consumes only the platform-neutral results below.
Browser_Key_Event :: struct {
	// code is the physical key; key is the layout's character, borrowed for
	// the event.
	code, key: string,
	control, shift, alt, meta: bool,
}

Browser_Platform :: enum { Windows, MacOS, Linux, Other }

Browser_Wheel_Mode :: enum { Pixels, Lines, Pages }

web_keypress_is_text :: proc(event: Browser_Key_Event, key: string, composing: bool) -> bool {
	// Preserve Alt/Option and Ctrl+Alt keyboard layouts such as AltGr when the
	// browser reports an actual text value. Ctrl-only and Meta chords remain
	// application/browser shortcuts.
	if composing || (event.control && !event.alt) || event.meta || len(key) == 0 { return false }
	if key == "Dead" || key == "Process" || key == "Unidentified" { return false }
	switch event.code {
	case "Enter", "NumpadEnter", "Tab", "Backspace", "Delete", "Escape":
		return false
	}
	return true
}

// browser_utf16_offset_to_character_index converts DOM selection offsets into
// Alicorn's Unicode-scalar character indexes. DOM text controls count UTF-16
// code units; Hosted_Runtime text composition counts UTF-8 characters. When a
// position falls inside a surrogate pair, callers choose whether to round it
// toward the start or end of that scalar.
browser_utf16_offset_to_character_index :: proc(value: string, utf16_offset: int, round_up := false) -> int {
	if utf16_offset <= 0 { return 0 }
	byte_offset := 0
	unit_offset := 0
	character_index := 0
	for byte_offset < len(value) {
		first := value[byte_offset]
		byte_count := 1
		utf16_units := 1
		switch {
		case first < 0x80:
			byte_count = 1
		case first & 0xE0 == 0xC0:
			byte_count = 2
		case first & 0xF0 == 0xE0:
			byte_count = 3
		case first & 0xF8 == 0xF0:
			byte_count = 4
			utf16_units = 2
		}
		if byte_offset+byte_count > len(value) { byte_count = len(value)-byte_offset }
		if unit_offset == utf16_offset { return character_index }
		if unit_offset+utf16_units > utf16_offset {
			return character_index + (1 if round_up else 0)
		}
		unit_offset += utf16_units
		byte_offset += max(byte_count, 1)
		character_index += 1
		if unit_offset == utf16_offset { return character_index }
	}
	return character_index
}

// web_scroll_event converts DOM wheel values to Alicorn's line-like deltas.
// Pixel deltas are normalized to a 24 CSS-pixel step; page deltas are scaled
// by the canvas height. DOM wheel signs describe scrolling direction, while
// Alicorn's signs describe content movement, so both axes are inverted.
web_scroll_event :: proc(
	delta_x, delta_y: f64,
	mode: Browser_Wheel_Mode,
	viewport_height: f32,
	x, y: f32,
	modifiers: alicorn.Input_Modifiers = {},
) -> alicorn.Scroll_Event {
	scale: f32 = 1.0 / 24.0
	switch mode {
	case .Lines:
		scale = 1
	case .Pages:
		scale = max(viewport_height, 24) / 24
	case .Pixels:
	}
	resolved_x := -f32(delta_x) * scale
	resolved_y := -f32(delta_y) * scale
	return alicorn.Scroll_Event{
		delta_x=resolved_x,
		delta_y=resolved_y,
		ticks_x=int(resolved_x),
		ticks_y=int(resolved_y),
		x=x,
		y=y,
		modifiers=modifiers,
	}
}

web_key_primary_modifier :: proc(event: Browser_Key_Event, platform: Browser_Platform) -> bool {
	return event.meta if platform == .MacOS else event.control
}

// web_key_spec maps DOM KeyboardEvent.code into Alicorn's host-neutral binding
// vocabulary. KeyboardEvent.code is layout-independent, matching the physical
// intent of a user-configured shortcut.
web_key_spec :: proc(code: string) -> (spec: alicorn.Key_Spec, mapped: bool) {
	switch code {
	case "KeyA": return .A, true
	case "KeyB": return .B, true
	case "KeyC": return .C, true
	case "KeyD": return .D, true
	case "KeyE": return .E, true
	case "KeyF": return .F, true
	case "KeyG": return .G, true
	case "KeyH": return .H, true
	case "KeyI": return .I, true
	case "KeyJ": return .J, true
	case "KeyK": return .K, true
	case "KeyL": return .L, true
	case "KeyM": return .M, true
	case "KeyN": return .N, true
	case "KeyO": return .O, true
	case "KeyP": return .P, true
	case "KeyQ": return .Q, true
	case "KeyR": return .R, true
	case "KeyS": return .S, true
	case "KeyT": return .T, true
	case "KeyU": return .U, true
	case "KeyV": return .V, true
	case "KeyW": return .W, true
	case "KeyX": return .X, true
	case "KeyY": return .Y, true
	case "KeyZ": return .Z, true
	case "Digit0", "Numpad0": return .Zero, true
	case "Digit1", "Numpad1": return .One, true
	case "Digit2", "Numpad2": return .Two, true
	case "Digit3", "Numpad3": return .Three, true
	case "Digit4", "Numpad4": return .Four, true
	case "Digit5", "Numpad5": return .Five, true
	case "Digit6", "Numpad6": return .Six, true
	case "Digit7", "Numpad7": return .Seven, true
	case "Digit8", "Numpad8": return .Eight, true
	case "Digit9", "Numpad9": return .Nine, true
	case "F1": return .F1, true
	case "F2": return .F2, true
	case "F3": return .F3, true
	case "F4": return .F4, true
	case "F5": return .F5, true
	case "F6": return .F6, true
	case "F7": return .F7, true
	case "F8": return .F8, true
	case "F9": return .F9, true
	case "F10": return .F10, true
	case "F11": return .F11, true
	case "F12": return .F12, true
	case "ArrowLeft": return .Left, true
	case "ArrowRight": return .Right, true
	case "ArrowUp": return .Up, true
	case "ArrowDown": return .Down, true
	case "PageUp": return .Page_Up, true
	case "PageDown": return .Page_Down, true
	case "Home": return .Home, true
	case "End": return .End, true
	case "Insert": return .Insert, true
	case "Space": return .Space, true
	case "Enter", "NumpadEnter": return .Return, true
	case "Escape": return .Escape, true
	case "Tab": return .Tab, true
	case "Backspace": return .Backspace, true
	case "Delete": return .Delete, true
	case "Minus", "NumpadSubtract": return .Minus, true
	case "Equal", "NumpadAdd": return .Equal, true
	case "BracketLeft": return .Left_Bracket, true
	case "BracketRight": return .Right_Bracket, true
	case "Backslash": return .Backslash, true
	case "Semicolon": return .Semicolon, true
	case "Quote": return .Apostrophe, true
	case "Comma": return .Comma, true
	case "Period": return .Period, true
	case "Slash": return .Slash, true
	case "Backquote": return .Grave, true
	}
	return .Unknown, false
}

web_key_modifiers :: proc(event: Browser_Key_Event, platform: Browser_Platform) -> alicorn.Key_Modifiers {
	modifiers: alicorn.Key_Modifiers
	if event.shift { modifiers += {.Shift} }
	if event.alt { modifiers += {.Alt} }
	if platform == .MacOS {
		if event.control { modifiers += {.Super} }
		if event.meta { modifiers += {.Primary} }
	} else {
		if event.control { modifiers += {.Primary} }
		if event.meta { modifiers += {.Super} }
	}
	return modifiers
}

// web_key_event produces the same Key_Event the native host produces. The
// caller attaches the optional Application_Key bridge after mapping.
web_key_event :: proc(
	event: Browser_Key_Event,
	platform: Browser_Platform,
	text_input_focused: bool,
	composition_active: bool,
	repeat := false,
) -> alicorn.Key_Event {
	key, _ := web_key_spec(event.code)
	modifiers := web_key_modifiers(event, platform)
	return alicorn.Key_Event{
		key=key,
		modifiers=modifiers,
		input_modifiers=alicorn.Input_Modifiers{
			shift=event.shift,
			control=event.control,
			alt=event.alt,
			super=event.meta,
		},
		repeat=repeat,
		composition_active=composition_active,
		text_input_focused=text_input_focused,
		produces_text=alicorn.key_event_produces_text(key, modifiers) && !composition_active,
	}
}

// web_application_key mirrors the native application shortcut vocabulary.
// A browser host should call it only after giving text composition and focused
// text editing their normal first-refusal path.
web_application_key :: proc(
	event: Browser_Key_Event,
	platform: Browser_Platform,
	menus_open := false,
) -> (key: alicorn.Application_Key, handled: bool) {
	primary := web_key_primary_modifier(event, platform)
	switch event.code {
	case "ArrowLeft": return .Left, true
	case "ArrowRight": return .Right, true
	case "ArrowUp": return .Up, true
	case "ArrowDown": return .Down, true
	case "PageUp": return .Page_Up, true
	case "PageDown": return .Page_Down, true
	case "Home": return .Home, true
	case "End": return .End, true
	case "Digit1", "Numpad1": return .Command_1, true
	case "Digit2", "Numpad2": return .Command_2, true
	case "Digit3", "Numpad3": return .Command_3, true
	case "Space": return .Toggle, true
	case "Escape": return .Escape, true
	case "Enter", "NumpadEnter": return .Return, true
	case "Tab":
		if event.control {
			return .Tab_Previous if event.shift else .Tab_Next, true
		}
	case "KeyP":
		if primary && event.shift && !menus_open { return .Open_Command_Palette, true }
	case "KeyF":
		if primary { return .Workspace_Search if event.shift else .Find, true }
		return .Fit_Selection, true
	case "F3": return .Find_Previous if event.shift else .Find_Next, true
	case "Equal", "NumpadAdd":
		if primary { return .Zoom_In, true }
	case "Minus", "NumpadSubtract":
		if primary { return .Zoom_Out, true }
	case "Digit0", "Numpad0":
		if primary { return .Zoom_Reset, true }
	case "F2": return .Workspace_Rename, true
	case "KeyO":
		if primary && !menus_open { return .Open_Repository, true }
	case "ContextMenu": return .Context_Menu, true
	case "F10":
		if event.shift { return .Context_Menu, true }
	}
	return {}, false
}

// web_editing_letter names the letter a shortcut refers to. A Latin layout
// supplies it directly, so AZERTY's A is A; other scripts fall back to the
// physical key, as browsers do for their own shortcuts.
web_editing_letter :: proc(event: Browser_Key_Event) -> u8 {
	if len(event.key) == 1 {
		switch event.key[0] {
		case 'a'..='z': return event.key[0]
		case 'A'..='Z': return event.key[0]-'A'+'a'
		}
	}
	if len(event.code) == 4 && event.code[:3] == "Key" && event.code[3] >= 'A' && event.code[3] <= 'Z' {
		return event.code[3]-'A'+'a'
	}
	return 0
}

// web_text_editing_chord maps Select All, clipboard and history shortcuts. They
// take the platform's primary modifier: Ctrl+Alt is AltGr, and Control on macOS
// is not the shortcut modifier. Shift turns Undo into Redo.
web_text_editing_chord :: proc(
	event: Browser_Key_Event,
	platform: Browser_Platform,
) -> (key: alicorn.Application_Text_Navigation_Key, found: bool) {
	if event.alt || (platform == .MacOS && event.control) || (platform != .MacOS && event.meta) { return }
	if platform != .MacOS && event.code == "Insert" && event.control != event.shift {
		return .Copy if event.control else .Paste, true
	}
	if !web_key_primary_modifier(event, platform) { return }
	letter := web_editing_letter(event)
	if letter == 'z' { return .Redo if event.shift else .Undo, true }
	if event.shift { return }
	switch letter {
	case 'y':
		if platform != .MacOS { return .Redo, true }
	case 'a': return .Select_All, true
	case 'c': return .Copy, true
	case 'x': return .Cut, true
	case 'v': return .Paste, true
	}
	return
}

// browser_platform_from_string classifies navigator.userAgentData.platform,
// navigator.platform or a user agent. Apple touch devices use Command with a
// hardware keyboard, so they follow macOS.
browser_platform_from_string :: proc(value: string) -> Browser_Platform {
	lower := strings.to_lower(value, context.allocator)
	defer delete(lower, context.allocator)
	if strings.contains(lower, "mac") || strings.contains(lower, "iphone") ||
	   strings.contains(lower, "ipad") || lower == "ios" {
		return .MacOS
	}
	if strings.contains(lower, "win") { return .Windows }
	if strings.contains(lower, "linux") || strings.contains(lower, "android") ||
	   strings.contains(lower, "cros") || strings.contains(lower, "chrome os") {
		return .Linux
	}
	return .Other
}

// web_text_navigation_key maps a browser keydown to Alicorn's semantic text
// editing vocabulary. The browser host supplies is_macos from its platform
// capability probe so word, line, and document shortcuts match native policy.
web_text_navigation_key :: proc(
	event: Browser_Key_Event,
	platform: Browser_Platform,
) -> (mapped: alicorn.Application_Text_Key_Event, ok: bool) {
	word := event.control
	line := false
	document := event.control
	is_macos := platform == .MacOS
	if is_macos {
		word = event.alt
		line = event.meta
		document = event.meta
	}
	if editing, found := web_text_editing_chord(event, platform); found {
		mapped = alicorn.Application_Text_Key_Event{
			key=editing, shift=event.shift, control=event.control, alt=event.alt, super=event.meta,
		}
		return mapped, true
	}
	switch event.code {
	case "ArrowLeft":
		if line { mapped.key = .Line_Start }
		else if word { mapped.key = .Word_Left }
		else { mapped.key = .Left }
	case "ArrowRight":
		if line { mapped.key = .Line_End }
		else if word { mapped.key = .Word_Right }
		else { mapped.key = .Right }
	case "Home": mapped.key = .Document_Start if document else .Home
	case "End": mapped.key = .Document_End if document else .End
	case "ArrowUp":
		if is_macos && document { mapped.key = .Document_Start }
		else { mapped.key = .Up }
	case "ArrowDown":
		if is_macos && document { mapped.key = .Document_End }
		else { mapped.key = .Down }
	case "PageUp": mapped.key = .Page_Up
	case "PageDown": mapped.key = .Page_Down
	case "Backspace":
		if line { mapped.key = .Delete_Line_Backward }
		else if word { mapped.key = .Delete_Word_Backward }
		else { mapped.key = .Backspace }
	case "Delete":
		if line { mapped.key = .Delete_Line_Forward }
		else if word { mapped.key = .Delete_Word_Forward }
		else { mapped.key = .Delete }
	case "Tab": mapped.key = .Tab
	case: return {}, false
	}
	mapped.shift = event.shift
	mapped.control = event.control
	mapped.alt = event.alt
	mapped.super = event.meta
	return mapped, true
}

Web_Input_Edit_Kind :: enum { Native, Insert, Insert_Line, Paste, Key }

Web_Input_Edit :: struct {
	kind: Web_Input_Edit_Kind,
	key: alicorn.Application_Text_Navigation_Key,
}

// web_input_edit maps a beforeinput type to the runtime's editing vocabulary.
// Keyboard editing keys are handled before the browser sees them; these arrive
// from the browser's own menus, drag and drop, and on-screen keyboards. An
// unlisted type keeps its native effect, which the host adopts afterwards.
web_input_edit :: proc(input_type: string) -> Web_Input_Edit {
	switch input_type {
	case "insertText": return {kind=.Insert}
	case "insertLineBreak", "insertParagraph": return {kind=.Insert_Line}
	case "insertFromPaste", "insertFromPasteAsQuotation", "insertFromDrop", "insertFromYank": return {kind=.Paste}
	case "historyUndo": return {kind=.Key, key=.Undo}
	case "historyRedo": return {kind=.Key, key=.Redo}
	case "deleteContentBackward": return {kind=.Key, key=.Backspace}
	case "deleteContentForward": return {kind=.Key, key=.Delete}
	case "deleteWordBackward": return {kind=.Key, key=.Delete_Word_Backward}
	case "deleteWordForward": return {kind=.Key, key=.Delete_Word_Forward}
	case "deleteSoftLineBackward", "deleteHardLineBackward": return {kind=.Key, key=.Delete_Line_Backward}
	case "deleteSoftLineForward", "deleteHardLineForward": return {kind=.Key, key=.Delete_Line_Forward}
	case "deleteByCut": return {kind=.Key, key=.Cut}
	}
	return {}
}
