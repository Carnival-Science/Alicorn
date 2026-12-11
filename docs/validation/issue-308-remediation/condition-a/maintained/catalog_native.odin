#+build !js

package main

import "core:sync"
import "core:thread"
import ui "alicorn:ui"

prepare :: proc(t: ^thread.Thread) {
 a := cast(^App)t.data
 sync.mutex_lock(&a.mutex)
 for i in 0..<1000 { append(&a.cues, Cue{i+1, ""}) }
 a.completed=true
 sync.mutex_unlock(&a.mutex)
 ui.wake(a.waker)
}
start :: proc(a: ^App, w: ui.Application_Waker) { a.waker=w; a.worker=thread.create(prepare); if a.worker != nil { a.worker.data=rawptr(a); thread.start(a.worker) } }
wake :: proc(a: ^App, ctx: ui.Application_Context) {
 _ = ctx
 sync.mutex_lock(&a.mutex); done:=a.completed; sync.mutex_unlock(&a.mutex)
 if done { a.ready=true }
}
stop :: proc(a: ^App) { if a.worker != nil { thread.destroy(a.worker); a.worker=nil }; delete(a.cues) }
