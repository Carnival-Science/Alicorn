package host_menus

import "core:testing"
import alicorn "alicorn:runtime"
import "vendor:sdl3"

// A title bar is often draggable as a whole, with tabs and buttons on top of it.
// Pointing at one of them must already say that the window does not move: AppKit
// has decided by the time the press is seen.
@(test)
test_titlebar_controls_win_over_the_drag_region_beneath_them :: proc(t: ^testing.T) {
	geometry: Darwin_Titlebar_Geometry
	geometry.header = alicorn.Rect{0, 0, 800, 40}
	geometry.drag_regions[0] = geometry.header
	geometry.drag_region_count = 1
	geometry.native_controls[0] = alicorn.Rect{8, 12, 14, 14}
	geometry.native_control_count = 1
	geometry.interactive[0] = alicorn.Rect{200, 0, 180, 40}
	geometry.interactive_count = 1
	cases := [?]struct{point: sdl3.Point, result: sdl3.HitTestResult, owner: Darwin_Titlebar_Gesture_Owner}{
		{{300, 20}, .NORMAL, .Alicorn},
		{{12, 16}, .NORMAL, .Native_Control},
		{{500, 20}, .DRAGGABLE, .Window},
		{{500, 200}, .NORMAL, .Client},
	}
	for entry in cases {
		owner := Darwin_Titlebar_Gesture_Owner.None
		testing.expect_value(t, darwin_titlebar_hit_test(geometry, entry.point, {}, &owner), entry.result)
		testing.expect_value(t, owner, Darwin_Titlebar_Gesture_Owner.None)
		testing.expect_value(t, darwin_titlebar_hit_test(geometry, entry.point, {.LEFT}, &owner), entry.result)
		testing.expect_value(t, owner, entry.owner)
		// The drag stays with whoever took it, also over another region.
		testing.expect_value(t, darwin_titlebar_hit_test(geometry, {500, 20}, {.LEFT}, &owner), entry.result)
		testing.expect_value(t, darwin_titlebar_hit_test(geometry, {500, 20}, {}, &owner), sdl3.HitTestResult.NORMAL)
		testing.expect_value(t, owner, Darwin_Titlebar_Gesture_Owner.None)
	}
}

// macOS has one menu bar. A command chosen from it while a document's own window
// has the keyboard belongs to that window when its menus have the command.
@(test)
test_a_menu_bar_command_goes_to_the_window_with_the_keyboard :: proc(t: ^testing.T) {
	main_items := [?]alicorn.Menu_Item{{kind=.Command, command=alicorn.Action_ID(1)}, {kind=.Command, command=alicorn.Action_ID(2)}}
	child_items := [?]alicorn.Menu_Item{{kind=.Command, command=alicorn.Action_ID(1)}}
	child_submenu := [?]alicorn.Menu_Item{{kind=.Submenu, items=child_items[:]}}
	main_menus := [?]alicorn.Menu{{label="Edit", items=main_items[:]}}
	child_menus := [?]alicorn.Menu{{label="Edit", items=child_submenu[:]}}
	main_service := Menu_Service{menus=main_menus[:]}
	child_service := Menu_Service{menus=child_menus[:]}
	main_adapter := Native_Menu_Adapter{service=&main_service}
	child_adapter := Native_Menu_Adapter{service=&child_service}

	testing.expect(t, !native_menu_adapter_hand_over(&main_adapter, &child_adapter), "nothing is waiting")
	native_menu_adapter_queue(&main_adapter, alicorn.Action_ID(1))
	testing.expect(t, native_menu_adapter_hand_over(&main_adapter, &child_adapter))
	command, found := native_menu_adapter_take_pending(&child_adapter)
	testing.expect(t, found && command == alicorn.Action_ID(1) && !main_adapter.has_pending)
	native_menu_adapter_queue(&main_adapter, alicorn.Action_ID(2))
	testing.expect(t, !native_menu_adapter_hand_over(&main_adapter, &child_adapter), "only the main window has this command")
	testing.expect(t, main_adapter.has_pending && !child_adapter.has_pending)
}
