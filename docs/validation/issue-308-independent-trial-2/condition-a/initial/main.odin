package main

import "core:fmt"
import "core:sync"
import "core:thread"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Cue :: struct { id: int, label: string }
App :: struct {
 label: ui.Text_Buffer,
 enabled: [4]bool,
 reverse: bool,
 mode: int,
 menu_open, confirm_open: bool,
 opener: alicorn.Node_ID,
 cues: [dynamic]Cue,
 ready: bool,
 mutex: sync.Mutex,
 worker: thread.Thread,
 waker: ui.Application_Waker,
 completed: bool,
}

rundown_names :: [4]string{"Opening ambience", "Wind pass", "Footsteps", "Closing call"}
reset :: proc(a: ^App) {
 _ = ui.text_buffer_set(&a.label, "Marshlight — Session 04")
 a.enabled = {true, false, false, true}
}

rundown_row :: proc(a: ^App, ctx: ^ui.UI, id: int) {
 if ui.key_scope(ctx, ui.key_u64(u64(id+1))) {
  ui.checkbox(ctx, rundown_names[id], &a.enabled[id])
 }
}

rundown :: proc(a: ^App, ctx: ^ui.UI) {
 card, ok := ui.panel_begin(ctx, key="rundown-card", padding=14, gap=10)
 defer ui.panel_end(ctx, card)
 if !ok { return }
 ui.text(ctx, "Rundown", size=18)
 if ui.row(ctx, key="rundown-tools", gap=8) {
  if ui.button(ctx, "Reverse rundown", key="reverse-rundown") { a.reverse = !a.reverse }
 }
 if ui.column(ctx, key="rundown-rows", gap=4) {
  for i in 0..<4 { idx := i; if a.reverse { idx = 3-i }; rundown_row(a, ctx, idx) }
 }
}

render :: proc(a: ^App, ctx: ^ui.UI) {
 if ui.column(ctx, padding=22, gap=12) {
  ui.text(ctx, "Field Session Cueboard", size=26)
  _ = ui.text_field(ctx, "Session label", &a.label, key="session-label", height=36)
  rundown(a, ctx)
  if ui.row(ctx, gap=8) {
   owner, activated := alicorn.button_ex(ctx, "Actions", key="actions", style=ui.layout_style(width=110, height=34))
   if activated { a.opener=owner; a.menu_open=true; _ = alicorn.context_menu_open_for_focused(ctx.runtime) }
   if ui.button(ctx, "Stereo", key="mode-stereo", state=alicorn.Button_State{selected=a.mode==0}) { a.mode=0 }
   if ui.button(ctx, "Mid-side", key="mode-ms", state=alicorn.Button_State{selected=a.mode==1}) { a.mode=1 }
   if ui.button(ctx, "Mono", key="mode-mono", state=alicorn.Button_State{selected=a.mode==2}) { a.mode=2 }
  }
  ui.text(ctx, "Monitoring", size=16)
  if a.ready { ui.text(ctx, "Library ready: 1000 takes", key="library-ready") } else { ui.text(ctx, "Preparing cue library…", key="library-pending") }
  if list, ok := ui.virtual_list(ctx, 1000, 28, key="cue-library", height=260, grow=1, label="Cue library", focusable=true); ok {
   for i in list.first..<list.last {
    if ui.row(ctx, key=ui.key_u64(u64(i+1)), height=28) { ui.text(ctx, fmt.tprintf("Take %04d", i+1)) }
   }
  }
 }
 if a.menu_open {
  if alicorn.context_menu_begin(ctx, "actions-menu", width=200) {
   alicorn.context_menu_item(ctx, alicorn.Action_ID(1), "Reset rundown")
   action := alicorn.context_menu_end(ctx)
   if action == 1 { a.menu_open=false; a.confirm_open=true }
  }
 }
 if a.confirm_open && alicorn.modal_overlay_begin(ctx, "reset-confirm", style=ui.layout_style(.Column, align=.Center, justify=.Center)) != 0 {
  if ui.panel(ctx, width=360, height=150, padding=18, gap=12) {
   _ = alicorn.semantic_description(ctx, .Dialog, "Reset rundown confirmation")
   ui.text(ctx, "Restore the session label and rundown defaults?")
   if ui.row(ctx, gap=8) {
    if ui.button(ctx, "Confirm", key="confirm-reset") { reset(a); a.confirm_open=false }
    if ui.button(ctx, "Cancel", key="cancel-reset") { a.confirm_open=false }
   }
  }
  alicorn.modal_overlay_end(ctx)
 }
}

prepare :: proc(p: rawptr) {
 a := cast(^App)p
 sync.mutex_lock(&a.mutex)
 for i in 0..<1000 { append(&a.cues, Cue{i+1, fmt.tprintf("Take %04d", i+1)}) }
 a.completed=true
 sync.mutex_unlock(&a.mutex)
 ui.wake(a.waker)
}
start :: proc(a: ^App, w: ui.Application_Waker) { a.waker=w; a.worker=thread.create(prepare, rawptr(a)); thread.start(&a.worker) }
wake :: proc(a: ^App, ctx: ui.Application_Context) {
 _ = ctx
 sync.mutex_lock(&a.mutex); done:=a.completed; sync.mutex_unlock(&a.mutex)
 if done { a.ready=true }
}
stop :: proc(a: ^App) { thread.join(&a.worker); delete(a.cues) }

main :: proc() {
 label, ok := ui.text_buffer("Marshlight — Session 04"); if !ok { return }
 app := App{label=label, enabled={true,false,false,true}}
 defer ui.text_buffer_destroy(&app.label)
 ui.run(&app, render, title="Field Session Cueboard", width=760, height=740, on_start=start, on_wake=wake, on_stop=stop)
}
