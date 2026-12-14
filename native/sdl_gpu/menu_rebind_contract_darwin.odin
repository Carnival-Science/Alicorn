#+build darwin

package alicorn_sdl_gpu

import "core:fmt"
import CG "core:sys/darwin/CoreGraphics"
import Foundation "core:sys/darwin/Foundation"
import NS "vendor:darwin/AppKit"
import alicorn "../../runtime"
import "vendor:sdl3"

// native_menu_rebind_contract_test is the macOS native-menu rebind contract.
// AppKit is main-thread only, so it runs from the --menu-rebind-contract-test
// executable mode rather than the threaded test runner. It inspects the real
// NSMenu items before and after a rebind and sends synthetic key equivalents
// through NSMenu so AppKit itself shows which accelerator dispatches.
native_menu_rebind_contract_test :: proc() -> (result: Native_Validation_Result, ran: bool) {
	ran = true
	configure_platform_activation()
	if !sdl3.Init(sdl3.INIT_VIDEO) { return native_validation_failed(), ran }
	defer sdl3.Quit()
	window := sdl3.CreateWindow("Alicorn menu rebind contract", 320, 200, {.HIDDEN})
	if window == nil { return native_validation_failed(), ran }
	defer sdl3.DestroyWindow(window)

	export_items := [1]Application_Menu_Item{
		{kind=.Command, command=Application_Command_ID(93), label="Export", state={enabled=true}, shortcut={'E', {.Primary}}},
	}
	items := [4]Application_Menu_Item{
		{kind=.Command, command=Application_Command_ID(90), label="Save", state={enabled=true, checked=true}, shortcut={'S', {.Primary}}},
		{kind=.Separator},
		{kind=.Submenu, label="More", state={enabled=true}, items=export_items[:]},
		{kind=.Command, command=Application_Command_ID(91), label="Close", state={enabled=false}},
	}
	menus := [1]Application_Menu{{label="File", items=items[:]}}
	application := Application{title="Alicorn menu rebind contract", menus=menus[:], window_decorations=.System}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	menu := Native_Menu_Runtime{window=window, application=&application, runtime=&rt}
	// The host keeps this pointer in darwin_active_menu until native_menu_destroy
	// clears it below, before menu goes out of scope. The explicit conversion
	// tells the compiler that is intended.
	if !native_menu_prepare(cast(^Native_Menu_Runtime)rawptr(&menu)) { return native_validation_failed(), ran }
	defer native_menu_destroy(&menu)
	native := cast(^Darwin_Menu_State)menu.platform_data
	if native == nil || native.main_menu == nil { return native_validation_failed(), ran }

	save := darwin_menu_rebind_contract_item(native, &items[0])
	close := darwin_menu_rebind_contract_item(native, &items[3])
	export := darwin_menu_rebind_contract_item(native, &export_items[0])
	if save == nil || close == nil || export == nil { return native_validation_failed(), ran }
	if !darwin_menu_rebind_contract_expect(save, "s", {.Command}) ||
	   !darwin_menu_rebind_contract_expect(close, "", {}) ||
	   !darwin_menu_rebind_contract_expect(export, "e", {.Command}) {
		return native_validation_failed(), ran
	}
	if !darwin_menu_rebind_contract_dispatches(&menu, native, "s", {.Command}, Application_Command_ID(90)) {
		return native_validation_failed(), ran
	}

	// Remap in place: move Save to Cmd+J, bind Close to Cmd+Shift+W, unbind
	// Export, then use the public rebind point and the host's pre-wait boundary.
	items[0].shortcut = Application_Menu_Shortcut{'J', {.Primary}}
	items[3].shortcut = Application_Menu_Shortcut{'W', {.Primary, .Shift}}
	export_items[0].shortcut = {}
	rebind := Native_Rebind_State{application=&application, menu=&menu}
	application_request_rebind(Application_Rebind_Request{data=rawptr(&rebind), request=native_application_request_rebind})
	if native_application_apply_rebinds_before_wait(&rebind, nil) != 1 { return native_validation_failed(), ran }

	if !darwin_menu_rebind_contract_expect(save, "j", {.Command}) ||
	   !darwin_menu_rebind_contract_expect(close, "w", {.Command, .Shift}) ||
	   !darwin_menu_rebind_contract_expect(export, "", {}) {
		return native_validation_failed(), ran
	}
	// The refresh touches only text and key equivalents.
	if NS.MenuItem_state(save) != 1 || NS.MenuItem_isEnabled(close) { return native_validation_failed(), ran }
	if darwin_menu_rebind_contract_dispatches(&menu, native, "s", {.Command}, Application_Command_ID(90)) {
		fmt.println("menu_rebind_contract FAIL AppKit still dispatches the previous Cmd+S")
		return native_validation_failed(), ran
	}
	if !darwin_menu_rebind_contract_dispatches(&menu, native, "j", {.Command}, Application_Command_ID(90)) {
		fmt.println("menu_rebind_contract FAIL AppKit does not dispatch the remapped Cmd+J")
		return native_validation_failed(), ran
	}
	return Native_Validation_Result{ok=true}, ran
}

@(private="file")
darwin_menu_rebind_contract_item :: proc(state: ^Darwin_Menu_State, description: ^Application_Menu_Item) -> ^NS.MenuItem {
	for binding in state.bindings {
		for i in 0..<min(binding.item_count, len(binding.items)) {
			if &binding.items[i] == description {
				return NS.Menu_itemAtIndex(binding.menu, NS.Integer(binding.start_index+i))
			}
		}
	}
	return nil
}

@(private="file")
darwin_menu_rebind_contract_expect :: proc(item: ^NS.MenuItem, key: string, mask: NS.EventModifierFlags) -> bool {
	value := NS.MenuItem_keyEquivalent(item)
	actual := string(Foundation.String_UTF8String(value)) if value != nil else ""
	actual_mask := NS.MenuItem_keyEquivalentModifierMask(item)
	// AppKit ignores the mask of an item without a key equivalent.
	if actual == key && (key == "" || actual_mask == mask) { return true }
	fmt.println("menu_rebind_contract FAIL key equivalent", "expected", key, mask, "actual", actual, actual_mask)
	return false
}

@(private="file")
darwin_menu_rebind_contract_dispatches :: proc(
	menu: ^Native_Menu_Runtime,
	state: ^Darwin_Menu_State,
	key: string,
	mask: NS.EventModifierFlags,
	expected: Application_Command_ID,
) -> bool {
	menu.pending_command = {}
	menu.has_pending = false
	characters := darwin_menu_string(key)
	if characters == nil { return false }
	defer darwin_objc_release(cast(^NS.Object)characters)
	event := NS.Event_keyEventWithType(.KeyDown, CG.Point{}, mask, 0, 0, nil, characters, characters, false, 0)
	if event == nil { return false }
	handled := NS.Menu_performKeyEquivalent(state.main_menu, event)
	command, found := native_menu_take_pending(menu)
	return handled && found && command == expected
}
