#+build windows

package caret_blink_host

import alicorn "alicorn:runtime"
import win "core:sys/windows"

foreign import user32_caret "system:User32.lib"
foreign user32_caret {
	GetCaretBlinkTime :: proc "system" () -> win.UINT ---
}

// apply reads the Windows user preference, including the explicit disabled
// value, for each Runtime hosted by Alicorn.
apply :: proc(rt: ^alicorn.Runtime) {
	apply_cycle_ms(rt, u32(GetCaretBlinkTime()))
}
