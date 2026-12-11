#+build js

package main

import ui "alicorn:ui"

start :: proc(a: ^App, waker: ui.Application_Waker) {
 // This deterministic catalog is small enough to prepare on the browser owner thread.
 for i in 1..=1000 { append(&a.cues, Cue{id=i}) }
 a.completed = true
 a.ready = true
}

wake :: proc(a: ^App, ctx: ui.Application_Context) {}
stop :: proc(a: ^App) { delete(a.cues) }
