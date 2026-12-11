package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

trial_new_app :: proc() -> App {
 label, ok := ui.text_buffer("Marshlight — Session 04")
 assert(ok)
 return App{label=label, enabled={true,false,false,true}}
}

trial_key_adapter :: proc(state: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
 return handle_key(cast(^App)state, rt, key)
}

trial_wake_adapter :: proc(state: rawptr, rt: ^alicorn.Runtime) { _ = state; _ = rt }

trial_start :: proc(app: ^App) { start_catalog(app, {}) }
trial_stop :: proc(app: ^App) { if app.worker != nil { stop_catalog(app) } }
