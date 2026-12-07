package main

import alicorn "alicorn:runtime"

// Condition B did not add a host-level modifier binding workaround.
audio_accept_bindings :: proc() -> alicorn.Binding_Table {
	return {}
}

audio_accept_command :: proc(app: ^Audio_App, rt: ^alicorn.Runtime, command: alicorn.Action_ID) {
	_ = app
	_ = rt
	_ = command
}
