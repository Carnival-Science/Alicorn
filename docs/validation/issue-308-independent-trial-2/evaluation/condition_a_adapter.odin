package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import testui "alicorn:testui"

trial_new_app :: proc() -> App {
 label, ok := ui.text_buffer("Marshlight — Session 04")
 assert(ok)
 return App{label=label, enabled={true,false,false,true}}
}

trial_key_adapter :: proc(state: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
 return monitor_key(cast(^App)state, rt, key)
}

trial_wake_adapter :: proc(state: rawptr, rt: ^alicorn.Runtime) {
 wake(cast(^App)state, ui.Application_Context(rt))
}

trial_start :: proc(app: ^App) { start(app, {}) }
trial_stop :: proc(app: ^App) { if app.worker != nil { stop(app) } }
