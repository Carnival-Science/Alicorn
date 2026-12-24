#+build js wasm32
package ui

import alicorn "alicorn:runtime"

// A browser host has no secondary windows, so there is nothing to bind.
@(private)
Window_Clipboard_Backend :: struct {}

@(private)
window_bind_clipboard :: proc(
	_backend: ^Window_Clipboard_Backend,
	_ui_services: ^alicorn.Application_Host_Services,
	_services: alicorn.Hosted_Host_Services,
) {}
