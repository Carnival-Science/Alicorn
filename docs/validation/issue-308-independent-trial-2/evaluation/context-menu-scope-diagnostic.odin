package main

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"

@(test)
context_roles_without_text_edit :: proc(t: ^testing.T) {
 app := trial_new_app()
 h, opened := trial_open(t, &app, 720, 640, 1)
 if !opened { return }
 defer trial_close(&h, &app)
 actions, found := trial_find(t, &h, "Actions", .Button)
 defer testui.destroy_find_result(&actions)
 if !found { return }
 fmt.println("ACTIONS_GEOMETRY", actions.element.bounds, actions.element.hit_bounds,
  "has_bounds", actions.element.has_bounds, "visual", actions.element.visual_node,
  "hit", alicorn.hit_test(h.runtime, actions.element.bounds.x+actions.element.bounds.w*0.5,
   actions.element.bounds.y+actions.element.bounds.h*0.5))
 if !testing.expect(t, testui.click(&h, &actions.element) == .Ok, testui.last_turn_diagnostic(&h)) { return }
 menu := testui.find(&h, {role=.Menu, match_role=true})
 defer testui.destroy_find_result(&menu)
 item := testui.find(&h, {role=.Menu_Item, name="Reset rundown", match_role=true, match_name=true})
 defer testui.destroy_find_result(&item)
 fmt.println("ROLE_PROBE", "menu", menu.match, "item", item.match, "popup", alicorn.context_menu_is_open(h.runtime))
 testing.expect(t, menu.match == .Unique && item.match == .Unique, "context menu publishes Menu and Menu_Item")
 if item.match == .Unique {
  _ = testui.click(&h, &item.element)
  dialog := testui.find(&h, {role=.Dialog, match_role=true})
  defer testui.destroy_find_result(&dialog)
  fmt.println("DIALOG_PROBE", dialog.match)
  testing.expect(t, dialog.match == .Unique, "confirmation publishes Dialog")
 }
}
