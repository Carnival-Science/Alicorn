package web_host

import alicorn "alicorn:runtime"

// browser_pointer_button_from_mouse translates the DOM `MouseEvent.button`
// index into Alicorn's platform-neutral pointer button number. The auxclick
// indices 3 and 4 describe the back and forward navigation buttons; the
// browser host forwards them through the ordinary pointer path so applications
// own any navigation behavior.
browser_pointer_button_from_mouse :: proc(button: int) -> int {
	switch button {
	case 0: return alicorn.POINTER_BUTTON_PRIMARY
	case 1: return alicorn.POINTER_BUTTON_MIDDLE
	case 2: return alicorn.POINTER_BUTTON_SECONDARY
	case 3: return alicorn.POINTER_BUTTON_BACK
	case 4: return alicorn.POINTER_BUTTON_FORWARD
	}
	return 0
}

// DOM pointer events carry no click count, and the host suppresses the mouse
// events that would, so it counts the sequence itself.
BROWSER_MULTI_CLICK_SECONDS :: 0.5
BROWSER_MULTI_CLICK_SLOP :: 4 // CSS pixels

Browser_Click_Sequence :: struct {
	count: u8,
	button: int,
	x, y: f32,
	seconds: f64,
}

// browser_click_sequence_press returns 1 for a single click, 2 for a double and
// 3 for a triple. Further quick clicks stay at 3.
browser_click_sequence_press :: proc(sequence: ^Browser_Click_Sequence, button: int, x, y: f32, seconds: f64) -> u8 {
	continues := sequence.count > 0 && button == sequence.button &&
		seconds >= sequence.seconds && seconds-sequence.seconds <= BROWSER_MULTI_CLICK_SECONDS &&
		abs(x-sequence.x) <= BROWSER_MULTI_CLICK_SLOP && abs(y-sequence.y) <= BROWSER_MULTI_CLICK_SLOP
	count := min(sequence.count+1, 3) if continues else u8(1)
	sequence^ = Browser_Click_Sequence{count=count, button=button, x=x, y=y, seconds=seconds}
	return count
}

// browser_click_sequence_move ends the sequence once a held pointer drags, so
// the click after a drag selection starts over.
browser_click_sequence_move :: proc(sequence: ^Browser_Click_Sequence, x, y: f32) {
	if abs(x-sequence.x) > BROWSER_MULTI_CLICK_SLOP || abs(y-sequence.y) > BROWSER_MULTI_CLICK_SLOP {
		sequence.count = 0
	}
}
