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
 monitoring_ids: [3]alicorn.Node_ID,
 menu_open, confirm_open: bool,
 opener: alicorn.Node_ID,
 cues: [dynamic]Cue,
 ready: bool,
 mutex: sync.Mutex,
 worker: ^thread.Thread,
 waker: ui.Application_Waker,
 completed: bool,
}

rundown_names :: [4]string{"Opening ambience", "Wind pass", "Footsteps", "Closing call"}
rundown_order :: [4]int{2, 3, 1, 0}
reset :: proc(a: ^App) {
 _ = ui.text_buffer_set(&a.label, "Marshlight — Session 04")
 a.enabled = {true, false, false, true}
}

rundown_row :: proc(a: ^App, ctx: ^ui.UI, id: int) {
 if ui.key_scope(ctx, ui.key_u64(u64(id+1))) {
  names := rundown_names
  ui.checkbox(ctx, names[id], &a.enabled[id])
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
  order := rundown_order
  for i in 0..<4 { pos := i; if a.reverse { pos = 3-i }; rundown_row(a, ctx, order[pos]) }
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
  }
  ui.text(ctx, "Monitoring", size=16)
  if ui.row(ctx, key="monitoring-options", gap=4) {
   labels := [3]string{"Stereo", "Mid-side", "Mono"}
   keys := [3]string{"mode-stereo", "mode-ms", "mode-mono"}
   for i in 0..<3 {
    id, clicked := alicorn.button_begin(ctx, labels[i], key=keys[i], style=ui.layout_style(width=124, height=36), state=alicorn.Button_State{selected=a.mode==i}, variant=.Primary)
    a.monitoring_ids[i] = id
    if clicked { a.mode=i }
    alicorn.button_end(ctx)
   }
  }
  cue_catalog_status(ctx, a.ready, len(a.cues))
  if list, ok := ui.virtual_list(ctx, 1000, 28, key="cue-library", height=138, grow=1, label="Cue library", focusable=true); ok {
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

monitor_key_action :: proc(mode: int, key: alicorn.Application_Key) -> (next: int, handled: bool) {
 next = mode
 if key == .Home { return 0, true }
 if key == .End { return 2, true }
 return
}

monitor_key :: proc(a: ^App, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
 focused := alicorn.focused_node(rt)
 owns_focus := false
 for id in a.monitoring_ids { if id != 0 && focused == id { owns_focus = true } }
 if !owns_focus { return false }
 next, handled := monitor_key_action(a.mode, key)
 if handled { a.mode=next }
 return handled
}

prepare :: proc(t: ^thread.Thread) {
 a := cast(^App)t.data
 sync.mutex_lock(&a.mutex)
 for i in 0..<1000 { append(&a.cues, Cue{i+1, fmt.tprintf("Take %04d", i+1)}) }
 a.completed=true
 sync.mutex_unlock(&a.mutex)
 ui.wake(a.waker)
}
start :: proc(a: ^App, w: ui.Application_Waker) { a.waker=w; a.worker=thread.create(prepare); a.worker.data=rawptr(a); thread.start(a.worker) }
wake :: proc(a: ^App, ctx: ui.Application_Context) {
 _ = ctx
 sync.mutex_lock(&a.mutex); done:=a.completed; sync.mutex_unlock(&a.mutex)
 if done { a.ready=true }
}
stop :: proc(a: ^App) { if a.worker != nil { thread.destroy(a.worker); a.worker=nil }; delete(a.cues) }

main :: proc() {
 label, ok := ui.text_buffer("Marshlight — Session 04"); if !ok { return }
 app := App{label=label, enabled={true,false,false,true}}
 defer ui.text_buffer_destroy(&app.label)
 ui.run(&app, render, title="Field Session Cueboard", width=430, height=540, on_start=start, on_wake=wake, on_stop=stop, on_key=monitor_key)
}
