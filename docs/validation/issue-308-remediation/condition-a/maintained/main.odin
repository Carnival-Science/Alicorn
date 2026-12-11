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
 confirm_open: bool,
 opener: alicorn.Node_ID,
 cues: [dynamic]Cue,
 ready: bool,
 mutex: sync.Mutex,
 worker: ^thread.Thread,
 waker: ui.Application_Waker,
 completed: bool,
 pending_restore: bool,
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
 if ui.column(ctx, padding=12, gap=7, grow=1, clip=true) {
  ui.text(ctx, "Field Session Cueboard", size=22, text_style={overflow=.Wrap})
  _ = ui.text_field(ctx, "Session label", &a.label, key="session-label", height=34)
  if ui.row(ctx, gap=8) {
   opener, clicked := alicorn.button_ex(ctx, "Actions", key="actions", style=ui.layout_style(width=110, height=34))
   a.opener = opener
   if clicked { _ = ui.after_frame(ctx, a, open_actions_menu) }
  }
  cue_catalog_status(ctx, a.ready, len(a.cues) if a.ready else 0)
  details := alicorn.scroll_region_begin(ctx, key="cueboard-details", label="Cueboard details",
   content_height_auto=true, axes=.Vertical, focusable=true,
   style=ui.layout_style(.Column, grow=1, clip=true))
  if details.id != 0 {
   if ui.column(ctx, gap=7) {
    rundown(a, ctx)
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
    if list, ok := ui.virtual_list(ctx, 1000, 28, key="cue-library", height=138, label="Cue library", focusable=true); ok {
     for i in list.first..<list.last {
      if ui.row(ctx, key=ui.key_u64(u64(i+1)), height=28) { ui.text(ctx, fmt.tprintf("Take %04d", i+1)) }
     }
    }
   }
   alicorn.scroll_region_end(ctx)
  }
 }
}

open_actions_menu :: proc(data: rawptr, rt: ^alicorn.Runtime) {
 a := cast(^App)data
 if a.opener != 0 { _ = alicorn.focus(rt, a.opener) }
 _ = alicorn.context_menu_open_for_focused(rt)
}

render_overlays :: proc(a: ^App, ctx: ^ui.UI) {
 if alicorn.context_menu_begin(ctx, "actions-menu", width=200) {
  alicorn.context_menu_item(ctx, alicorn.Action_ID(1), "Reset rundown")
  if alicorn.context_menu_end(ctx) == 1 {
   a.confirm_open = true
   alicorn.invalidate_root(ctx.runtime, "confirm rundown reset")
  }
 }
 if a.confirm_open && alicorn.modal_overlay_begin(ctx, "reset-confirm", style=ui.layout_style(.Column, align=.Center, justify=.Center)) != 0 {
  if ui.panel(ctx, width=360, height=160, padding=14, gap=10) {
   _ = alicorn.semantic_description(ctx, .Dialog, "Reset rundown confirmation")
   ui.text(ctx, "Restore the session label and rundown defaults?")
   if ui.row(ctx, gap=8) {
    if ui.button(ctx, "Confirm", key="confirm-reset") { reset(a); dismiss_dialog(a, ctx) }
    if ui.button(ctx, "Cancel", key="cancel-reset") { dismiss_dialog(a, ctx) }
   }
  }
  alicorn.modal_overlay_end(ctx)
 }
}

dismiss_dialog :: proc(a: ^App, ctx: ^ui.UI) {
 a.confirm_open = false
 a.pending_restore = true
 _ = ui.after_frame(ctx, a, restore_after_frame)
 alicorn.invalidate_root(ctx.runtime, "dismiss rundown confirmation")
}

restore_after_frame :: proc(data: rawptr, rt: ^alicorn.Runtime) {
 a := cast(^App)data
 if a.opener != 0 && alicorn.focus(rt, a.opener) {
  a.pending_restore = false
  return
 }
 if a.pending_restore {
  a.pending_restore = false
  _ = alicorn.interaction_after_frame_register(rt, data, restore_after_frame)
 }
}

monitor_key_action :: proc(mode: int, key: alicorn.Application_Key) -> (next: int, handled: bool) {
 next = mode
 if key == .Home { return 0, true }
 if key == .End { return 2, true }
 return
}

monitor_key :: proc(a: ^App, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
 if key == .Escape {
  if a.confirm_open {
   a.confirm_open=false
   a.pending_restore=true
   _ = alicorn.interaction_after_frame_register(rt, rawptr(a), restore_after_frame)
   alicorn.invalidate_root(rt, "dismiss rundown confirmation")
   return true
  }
 }
 focused := alicorn.focused_node(rt)
 owns_focus := false
 for id in a.monitoring_ids { if id != 0 && focused == id { owns_focus = true } }
 if !owns_focus { return false }
 next, handled := monitor_key_action(a.mode, key)
 if handled { a.mode=next }
 return handled
}

app: App

start_app :: proc(a: ^App, waker: ui.Application_Waker) {
 label, ok := ui.text_buffer("Marshlight — Session 04")
 if !ok { return }
 a.label = label
 a.enabled = {true, false, false, true}
 start(a, waker)
}

stop_app :: proc(a: ^App) {
 stop(a)
 ui.text_buffer_destroy(&a.label)
}

main :: proc() {
 ui.run(&app, render, title="Field Session Cueboard", width=430, height=540,
  on_start=start_app, on_wake=wake, on_stop=stop_app, on_key=monitor_key,
  render_overlays=render_overlays)
}
