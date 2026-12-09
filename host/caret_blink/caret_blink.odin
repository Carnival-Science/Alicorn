package caret_blink_host

import alicorn "alicorn:runtime"

WIN32_CARET_BLINK_INFINITE :: u32(0xFFFFFFFF)

// apply_cycle_ms maps GetCaretBlinkTime's value into the Runtime's half-period
// contract. Windows returns INFINITE when caret blinking is disabled.
apply_cycle_ms :: proc(rt: ^alicorn.Runtime, cycle_ms: u32) {
	if rt == nil { return }
	if cycle_ms == WIN32_CARET_BLINK_INFINITE {
		alicorn.text_caret_blink_configure(rt, 0, false)
	} else if cycle_ms != 0 {
		alicorn.text_caret_blink_configure(rt, u64(cycle_ms) * 1_000_000, true)
	}
}
