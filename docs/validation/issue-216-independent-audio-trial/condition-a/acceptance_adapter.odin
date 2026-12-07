package main

import alicorn "alicorn:runtime"

// The shared acceptance harness uses the modifier-aware command binding API
// only where the authored implementation has chosen that public workaround.
audio_accept_bindings :: proc() -> alicorn.Binding_Table {
	return AUDIO_BINDINGS
}

audio_accept_command :: proc(app: ^Audio_App, rt: ^alicorn.Runtime, command: alicorn.Action_ID) {
	audio_on_command(app, rt, command)
}
