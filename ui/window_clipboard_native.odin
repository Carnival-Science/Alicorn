#+build !js
package ui

import alicorn "alicorn:runtime"
import sdl3_clipboard "alicorn:host/sdl3/clipboard"

@(private)
Window_Clipboard_Backend :: sdl3_clipboard.UI_Clipboard_Backend

// window_bind_clipboard gives a secondary window the same renderer-neutral
// clipboard contract ui.run gives the primary window.
@(private)
window_bind_clipboard :: proc(
	backend: ^Window_Clipboard_Backend,
	ui_services: ^alicorn.Application_Host_Services,
	services: alicorn.Hosted_Host_Services,
) {
	backend.service = services.clipboard
	ui_services.clipboard = sdl3_clipboard.UI_Clipboard_Service(backend)
}
