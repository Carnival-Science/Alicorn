#+build darwin

package host_menus

import "base:runtime"
import "base:intrinsics"
import "core:c"
import "core:strings"
import "core:unicode/utf8"
import Foundation "core:sys/darwin/Foundation"
import NS "vendor:darwin/AppKit"
import alicorn "alicorn:runtime"
import "vendor:sdl3"

// The shared macOS menu adapter builds an NSMenu main menu from borrowed menu
// descriptions. Structure and key equivalents are snapshotted at prepare time;
// the menu delegate refreshes enabled/checked state from the borrowed items
// whenever AppKit asks a menu to update.

Darwin_Menu_Binding :: struct {
	menu:          ^NS.Menu,
	items:         []alicorn.Menu_Item,
	start_index:   int,
	item_count:    int,
	// command_items runs parallel to items; only .Command entries have a
	// retained NSMenuItem pointer used for targeted accelerator refresh.
	command_items: []^NS.MenuItem,
}

Darwin_Menu_State :: struct {
	adapter:               ^Native_Menu_Adapter,
	application:           ^NS.Application,
	window:                ^NS.Window,
	main_menu:             ^NS.Menu,
	previous_main_menu:    ^NS.Menu,
	previous_windows_menu: ^NS.Menu,
	previous_services_menu: ^NS.Menu,
	selector:              NS.SEL,
	update_selector:       NS.SEL,
	bindings:              [dynamic]Darwin_Menu_Binding,
	titlebar:              Darwin_Titlebar_State,
}

darwin_active_adapter: ^Native_Menu_Adapter

darwin_menu_release :: proc(value: ^NS.Object) {
	if value != nil { Foundation.ObjectProtocol_release(cast(^Foundation.ObjectProtocol)value) }
}

darwin_menu_retain :: proc(value: ^NS.Object) {
	if value != nil { _ = Foundation.ObjectProtocol_retain(cast(^Foundation.ObjectProtocol)value) }
}

darwin_menu_string :: proc(value: string) -> ^NS.String {
	utf8, err := strings.clone_to_cstring(value, context.allocator)
	if err != nil { return nil }
	defer delete(utf8, context.allocator)
	return Foundation.String_initWithCString_encoding(
		NS.alloc(NS.String), utf8, Foundation.StringEncoding(Foundation.UTF8StringEncoding),
	)
}

darwin_menu_selector :: proc(value: string) -> NS.SEL {
	name := darwin_menu_string(value)
	if name == nil { return nil }
	defer darwin_menu_release(cast(^NS.Object)name)
	return NS.SelectorFromString(name)
}

darwin_menu_item_set_state :: proc(item: ^NS.MenuItem, state: NS.Integer) {
	intrinsics.objc_send(nil, item, "setState:", state)
}

darwin_menu_refresh_state :: proc(state: ^Darwin_Menu_State, menu: ^NS.Menu) {
	if state == nil || menu == nil { return }
	for binding in state.bindings {
		if binding.menu != menu { continue }
		count := min(binding.item_count, len(binding.items))
		for i in 0..<count {
			description := &binding.items[i]
			if description.kind == .Separator { continue }
			native_index := NS.Integer(binding.start_index+i)
			native_item := NS.Menu_itemAtIndex(menu, native_index)
			if native_item == nil { continue }
			NS.MenuItem_setEnabled(native_item, description.state.enabled)
			if description.kind == .Command {
				value := NS.Integer(0)
				if description.state.checked { value = 1 }
				darwin_menu_item_set_state(native_item, value)
			}
		}
	}
}

darwin_menu_update_callback :: proc "c" (unused: rawptr, selector: NS.SEL, sender: ^NS.Object) {
	context = runtime.default_context()
	adapter := darwin_active_adapter
	if adapter == nil || adapter.platform_data == nil || sender == nil { return }
	state := cast(^Darwin_Menu_State)adapter.platform_data
	darwin_menu_refresh_state(state, cast(^NS.Menu)sender)
}

darwin_menu_callback :: proc "c" (unused: rawptr, selector: NS.SEL, sender: ^NS.Object) {
	context = runtime.default_context()
	adapter := darwin_active_adapter
	if adapter == nil || sender == nil { return }
	item := cast(^NS.MenuItem)sender
	if state := cast(^Darwin_Menu_State)adapter.platform_data; state != nil && darwin_menu_panel_has_keyboard(state) {
		darwin_menu_forward_to_panel(state, item)
		return
	}
	native_menu_adapter_queue(adapter, alicorn.Action_ID(u32(NS.MenuItem_tag(item))))
}

// A file panel is a window of the system's, open over the application's own. While
// it has the keyboard, the application's commands do not run.
darwin_menu_panel_has_keyboard :: proc(state: ^Darwin_Menu_State) -> bool {
	key_window := intrinsics.objc_send(^NS.Window, state.application, "keyWindow")
	if key_window == nil { return false }
	count: c.int
	windows := sdl3.GetWindows(&count)
	if windows == nil { return false }
	defer sdl3.free(rawptr(windows))
	for index in 0..<int(count) {
		props := sdl3.GetWindowProperties(windows[index])
		if sdl3.GetPointerProperty(props, "SDL.window.cocoa.window", nil) == rawptr(key_window) { return false }
	}
	return true
}

// The menu bar takes Command+A before the panel's name field can, so the editing
// commands are passed on as the selectors AppKit's own Edit menu sends.
darwin_menu_forward_to_panel :: proc(state: ^Darwin_Menu_State, item: ^NS.MenuItem) {
	for binding in state.bindings {
		for native_item, index in binding.command_items {
			if native_item != item || index >= len(binding.items) { continue }
			selector := panel_edit_selector(binding.items[index].shortcut)
			if selector == "" { return }
			_ = intrinsics.objc_send(NS.BOOL, state.application, "sendAction:to:from:",
				darwin_menu_selector(selector), NS.id(nil), cast(NS.id)item)
			return
		}
	}
}

darwin_menu_key_string :: proc(key: rune) -> string {
	if key == 0 { return "" }
	normalized := key
	if normalized >= 'A' && normalized <= 'Z' { normalized += 'a' - 'A' }
	bytes, length := utf8.encode_rune(normalized)
	key_string, err := strings.clone_from_bytes(bytes[:length], context.allocator)
	if err != nil { return "" }
	return key_string
}

darwin_menu_shortcut_mask :: proc(modifiers: alicorn.Menu_Modifiers) -> NS.EventModifierFlags {
	mask: NS.EventModifierFlags
	if alicorn.Menu_Modifier.Primary in modifiers { mask += {.Command} }
	if alicorn.Menu_Modifier.Shift in modifiers { mask += {.Shift} }
	if alicorn.Menu_Modifier.Alt in modifiers { mask += {.Option} }
	if alicorn.Menu_Modifier.Super in modifiers { mask += {.Control} }
	return mask
}

darwin_menu_add_item :: proc(menu: ^NS.Menu, item: ^NS.MenuItem) -> bool {
	if menu == nil || item == nil { return false }
	NS.Menu_addItem(menu, item)
	darwin_menu_release(cast(^NS.Object)item)
	return true
}

darwin_menu_make_command_item :: proc(
	state: ^Darwin_Menu_State,
	label: string,
	action: NS.SEL,
	key: string,
	modifiers: NS.EventModifierFlags,
) -> ^NS.MenuItem {
	title := darwin_menu_string(label)
	key_string := darwin_menu_string(key)
	if title == nil || key_string == nil {
		if title != nil { darwin_menu_release(cast(^NS.Object)title) }
		if key_string != nil { darwin_menu_release(cast(^NS.Object)key_string) }
		return nil
	}
	defer darwin_menu_release(cast(^NS.Object)title)
	defer darwin_menu_release(cast(^NS.Object)key_string)
	item := NS.MenuItem_initWithTitle(NS.alloc(NS.MenuItem), title, action, key_string)
	if item == nil { return nil }
	NS.MenuItem_setTarget(item, cast(NS.id)state.application)
	NS.MenuItem_setKeyEquivalentModifierMask(item, modifiers)
	return item
}

darwin_menu_add_native_action :: proc(
	menu: ^NS.Menu,
	state: ^Darwin_Menu_State,
	label, selector_name, key: string,
	modifiers: NS.EventModifierFlags,
	target_application := true,
) -> bool {
	item := darwin_menu_make_command_item(state, label, darwin_menu_selector(selector_name), key, modifiers)
	if item != nil && !target_application { NS.MenuItem_setTarget(item, nil) }
	return darwin_menu_add_item(menu, item)
}

darwin_menu_make_titled :: proc(title: string) -> ^NS.Menu {
	value := darwin_menu_string(title)
	if value == nil { return nil }
	defer darwin_menu_release(cast(^NS.Object)value)
	menu := NS.Menu_initWithTitle(NS.alloc(NS.Menu), value)
	if menu != nil { NS.Menu_setAutoenablesItems(menu, false) }
	return menu
}

darwin_menu_build_items :: proc(
	state: ^Darwin_Menu_State,
	menu: ^NS.Menu,
	items: []alicorn.Menu_Item,
) -> bool {
	start_index := int(NS.Menu_numberOfItems(menu))
	command_items := make([]^NS.MenuItem, len(items))
	if len(items) > 0 && command_items == nil { return false }
	append(&state.bindings, Darwin_Menu_Binding{
		menu=menu, items=items, start_index=start_index, item_count=len(items),
		command_items=command_items,
	})
	NS.Menu_setDelegate(menu, cast(^NS.MenuDelegate)state.application)
	for description, item_index in items {
		switch description.kind {
		case .Separator:
			NS.Menu_addItem(menu, NS.MenuItem_separatorItem())
		case .Submenu:
			submenu := darwin_menu_make_titled(description.label)
			if submenu == nil { return false }
			if !darwin_menu_build_items(state, submenu, description.items) {
				darwin_menu_release(cast(^NS.Object)submenu)
				return false
			}
			empty := darwin_menu_string("")
			if empty == nil { darwin_menu_release(cast(^NS.Object)submenu); return false }
			item := NS.MenuItem_initWithTitle(NS.alloc(NS.MenuItem), NS.Menu_title(submenu), nil, empty)
			darwin_menu_release(cast(^NS.Object)empty)
			if item == nil { darwin_menu_release(cast(^NS.Object)submenu); return false }
			NS.MenuItem_setSubmenu(item, submenu)
			darwin_menu_release(cast(^NS.Object)submenu)
			NS.MenuItem_setEnabled(item, description.state.enabled)
			if !darwin_menu_add_item(menu, item) { return false }
		case .Command:
			key := darwin_menu_key_string(description.shortcut.key)
			item := darwin_menu_make_command_item(
				state,
				description.label,
				state.selector,
				key,
				darwin_menu_shortcut_mask(description.shortcut.modifiers),
			)
			delete(key, context.allocator)
			if item == nil { return false }
			NS.MenuItem_setTag(item, NS.Integer(u32(description.command)))
			NS.MenuItem_setEnabled(item, description.state.enabled)
			if description.state.checked { darwin_menu_item_set_state(item, 1) }
			if !darwin_menu_add_item(menu, item) { return false }
			// darwin_menu_add_item releases the local owner; the menu retains it.
			// Retain one reference for targeted accelerator refresh.
			darwin_menu_retain(cast(^NS.Object)item)
			command_items[item_index] = item
		}
	}
	return true
}

darwin_menu_build_application_menu :: proc(state: ^Darwin_Menu_State, title: string) -> ^NS.Menu {
	menu := darwin_menu_make_titled(title)
	if menu == nil { return nil }
	if !darwin_menu_add_native_action(menu, state, "About Alicorn", "orderFrontStandardAboutPanel:", "", {}) { return nil }
	NS.Menu_addItem(menu, NS.MenuItem_separatorItem())
	services_menu := darwin_menu_make_titled("Services")
	services_title := darwin_menu_string("Services")
	empty := darwin_menu_string("")
	if services_menu == nil || services_title == nil || empty == nil { return nil }
	services_item := NS.MenuItem_initWithTitle(NS.alloc(NS.MenuItem), services_title, nil, empty)
	darwin_menu_release(cast(^NS.Object)services_title)
	darwin_menu_release(cast(^NS.Object)empty)
	if services_item == nil { return nil }
	NS.MenuItem_setSubmenu(services_item, services_menu)
	NS.Application_setServicesMenu(state.application, services_menu)
	darwin_menu_release(cast(^NS.Object)services_menu)
	if !darwin_menu_add_item(menu, services_item) { return nil }
	NS.Menu_addItem(menu, NS.MenuItem_separatorItem())
	if !darwin_menu_add_native_action(menu, state, "Hide Alicorn", "hide:", "h", NS.EventModifierFlags{.Command}) { return nil }
	if !darwin_menu_add_native_action(menu, state, "Hide Others", "hideOtherApplications:", "h", NS.EventModifierFlags{.Command, .Option}) { return nil }
	if !darwin_menu_add_native_action(menu, state, "Show All", "unhideAllApplications:", "", {}) { return nil }
	NS.Menu_addItem(menu, NS.MenuItem_separatorItem())
	if !darwin_menu_add_native_action(menu, state, "Quit Alicorn", "terminate:", "q", NS.EventModifierFlags{.Command}) { return nil }
	return menu
}

darwin_menu_build_window_menu :: proc(state: ^Darwin_Menu_State) -> ^NS.Menu {
	menu := darwin_menu_make_titled("Window")
	if menu == nil { return nil }
	if !darwin_menu_add_native_action(menu, state, "Minimize", "performMiniaturize:", "m", NS.EventModifierFlags{.Command}, target_application=false) { return nil }
	if !darwin_menu_add_native_action(menu, state, "Zoom", "performZoom:", "", {}, target_application=false) { return nil }
	NS.Menu_addItem(menu, NS.MenuItem_separatorItem())
	if !darwin_menu_add_native_action(menu, state, "Bring All to Front", "arrangeInFront:", "", {}) { return nil }
	return menu
}

native_menu_adapter_prepare :: proc(
	adapter: ^Native_Menu_Adapter,
	window: ^sdl3.Window,
	service: ^Menu_Service,
	chrome_config: Menu_Chrome_Config = {},
) -> bool {
	if adapter == nil || window == nil || service == nil { return false }
	if adapter.prepared { return true }
	adapter.window = window
	adapter.service = service
	adapter.chrome = chrome_config
	if !native_menu_adapter_adopt_title(adapter, chrome_config.title) { return false }
	// A content title bar needs the window's native state with or without menus.
	if len(service.menus) == 0 && chrome_config.decorations != .Content_Title_Bar {
		adapter.prepared = true
		return true
	}
	props := sdl3.GetWindowProperties(window)
	ns_window := cast(^NS.Window)sdl3.GetPointerProperty(props, "SDL.window.cocoa.window", nil)
	if ns_window == nil { return false }
	state := new(Darwin_Menu_State)
	if state == nil { return false }
	state.adapter = adapter
	state.window = ns_window
	state.application = NS.Application_sharedApplication()
	if state.application == nil { free(state); return false }
	if darwin_active_adapter != nil && darwin_active_adapter != adapter {
		// macOS has one menu bar, and the application's main window has it. This
		// window still needs its state for a content title bar.
		adapter.platform_data = rawptr(state)
		adapter.prepared = true
		return true
	}
	state.previous_main_menu = NS.Application_mainMenu(state.application)
	state.previous_windows_menu = NS.Application_windowsMenu(state.application)
	state.previous_services_menu = NS.Application_servicesMenu(state.application)
	darwin_menu_retain(state.previous_main_menu)
	darwin_menu_retain(state.previous_windows_menu)
	darwin_menu_retain(state.previous_services_menu)
	state.selector = NS.MenuItem_registerActionCallback("alicornApplicationMenuCommand", darwin_menu_callback)
	state.update_selector = NS.MenuItem_registerActionCallback("menuNeedsUpdate", darwin_menu_update_callback)
	state.main_menu = darwin_menu_make_titled("")
	if state.main_menu == nil { return false }

	app_menu := darwin_menu_build_application_menu(state, "Alicorn")
	if app_menu == nil { return false }
	app_title := darwin_menu_string("Alicorn")
	empty := darwin_menu_string("")
	if app_title == nil || empty == nil { return false }
	app_item := NS.MenuItem_initWithTitle(NS.alloc(NS.MenuItem), app_title, nil, empty)
	darwin_menu_release(cast(^NS.Object)app_title)
	darwin_menu_release(cast(^NS.Object)empty)
	if app_item == nil { return false }
	NS.MenuItem_setSubmenu(app_item, app_menu)
	darwin_menu_release(cast(^NS.Object)app_menu)
	if !darwin_menu_add_item(state.main_menu, app_item) { return false }

	window_menu := darwin_menu_build_window_menu(state)
	if window_menu == nil { return false }
	help_menu_index := -1
	for description, index in service.menus {
		if description.label == "Window" {
			if !darwin_menu_build_items(state, window_menu, description.items) { return false }
			continue
		}
		if description.label == "Help" { help_menu_index = index; continue }
		submenu := darwin_menu_make_titled(description.label)
		if submenu == nil { return false }
		if !darwin_menu_build_items(state, submenu, description.items) { return false }
		empty_key := darwin_menu_string("")
		if empty_key == nil { return false }
		item := NS.MenuItem_initWithTitle(NS.alloc(NS.MenuItem), NS.Menu_title(submenu), nil, empty_key)
		darwin_menu_release(cast(^NS.Object)empty_key)
		if item == nil { return false }
		NS.MenuItem_setSubmenu(item, submenu)
		darwin_menu_release(cast(^NS.Object)submenu)
		if !darwin_menu_add_item(state.main_menu, item) { return false }
	}
	window_title := darwin_menu_string("Window")
	empty_key := darwin_menu_string("")
	if window_title == nil || empty_key == nil { return false }
	window_item := NS.MenuItem_initWithTitle(NS.alloc(NS.MenuItem), window_title, nil, empty_key)
	darwin_menu_release(cast(^NS.Object)window_title)
	darwin_menu_release(cast(^NS.Object)empty_key)
	if window_item == nil { return false }
	NS.MenuItem_setSubmenu(window_item, window_menu)
	NS.Application_setWindowsMenu(state.application, window_menu)
	darwin_menu_release(cast(^NS.Object)window_menu)
	if !darwin_menu_add_item(state.main_menu, window_item) { return false }
	if help_menu_index >= 0 {
		help := service.menus[help_menu_index]
		submenu := darwin_menu_make_titled(help.label)
		if submenu == nil || !darwin_menu_build_items(state, submenu, help.items) { return false }
		empty_key = darwin_menu_string("")
		if empty_key == nil { return false }
		help_item := NS.MenuItem_initWithTitle(NS.alloc(NS.MenuItem), NS.Menu_title(submenu), nil, empty_key)
		darwin_menu_release(cast(^NS.Object)empty_key)
		if help_item == nil { return false }
		NS.MenuItem_setSubmenu(help_item, submenu)
		darwin_menu_release(cast(^NS.Object)submenu)
		if !darwin_menu_add_item(state.main_menu, help_item) { return false }
	}
	NS.Application_setMainMenu(state.application, state.main_menu)
	adapter.platform_data = rawptr(state)
	adapter.prepared = true
	darwin_active_adapter = adapter
	return true
}

native_menu_adapter_refresh :: proc(adapter: ^Native_Menu_Adapter) {
	if adapter == nil || adapter.platform_data == nil { return }
	state := cast(^Darwin_Menu_State)adapter.platform_data
	darwin_menu_refresh_state(state, state.main_menu)
}

darwin_menu_item_refresh_accelerator :: proc(
	item: ^NS.MenuItem,
	label: string,
	shortcut: alicorn.Menu_Shortcut,
) -> bool {
	title := darwin_menu_string(label)
	key_text := darwin_menu_key_string(shortcut.key)
	key := darwin_menu_string(key_text)
	delete(key_text, context.allocator)
	if title == nil || key == nil {
		if title != nil { darwin_menu_release(cast(^NS.Object)title) }
		if key != nil { darwin_menu_release(cast(^NS.Object)key) }
		return false
	}
	NS.MenuItem_setTitle(item, title)
	NS.MenuItem_setKeyEquivalent(item, key)
	NS.MenuItem_setKeyEquivalentModifierMask(item, darwin_menu_shortcut_mask(shortcut.modifiers))
	darwin_menu_release(cast(^NS.Object)title)
	darwin_menu_release(cast(^NS.Object)key)
	return true
}

// native_menu_adapter_refresh_accelerators applies a targeted title and key
// equivalent update from the borrowed descriptions. AppKit reflects the change
// immediately, so a runtime rebind does not require rebuilding the NSMenu while
// it is open.
native_menu_adapter_refresh_accelerators :: proc(adapter: ^Native_Menu_Adapter) -> bool {
	if adapter == nil || adapter.platform_data == nil { return false }
	state := cast(^Darwin_Menu_State)adapter.platform_data
	ok := true
	for binding in state.bindings {
		for item, index in binding.items {
			if item.kind != .Command { continue }
			if index >= len(binding.command_items) { continue }
			native_item := binding.command_items[index]
			if native_item == nil { continue }
			if !darwin_menu_item_refresh_accelerator(native_item, item.label, item.shortcut) { ok = false }
			NS.MenuItem_setEnabled(native_item, item.state.enabled)
			if item.state.checked { darwin_menu_item_set_state(native_item, 1) }
			else { darwin_menu_item_set_state(native_item, 0) }
		}
	}
	return ok
}

native_menu_adapter_destroy :: proc(adapter: ^Native_Menu_Adapter) {
	if adapter == nil { return }
	if adapter.platform_data != nil {
		state := cast(^Darwin_Menu_State)adapter.platform_data
		darwin_titlebar_destroy(adapter)
		if darwin_active_adapter == adapter { darwin_active_adapter = nil }
		if state.main_menu != nil && state.application != nil {
			NS.Application_setMainMenu(state.application, state.previous_main_menu)
			NS.Application_setWindowsMenu(state.application, state.previous_windows_menu)
			NS.Application_setServicesMenu(state.application, state.previous_services_menu)
		}
		if state.main_menu != nil { darwin_menu_release(cast(^NS.Object)state.main_menu) }
		for binding in state.bindings {
			for item in binding.command_items {
				if item != nil { darwin_menu_release(cast(^NS.Object)item) }
			}
			if binding.command_items != nil { delete(binding.command_items) }
		}
		if len(state.bindings) > 0 { delete(state.bindings) }
		darwin_menu_release(cast(^NS.Object)state.previous_main_menu)
		darwin_menu_release(cast(^NS.Object)state.previous_windows_menu)
		darwin_menu_release(cast(^NS.Object)state.previous_services_menu)
		free(state)
	}
	native_menu_adapter_release_title(adapter)
	adapter.platform_data = nil
	adapter.chrome_active = false
	adapter.prepared = false
	adapter.has_pending = false
	adapter.pending_command = {}
	adapter.menu_open = false
	adapter.rebuild_pending = false
	adapter.high_contrast = false
}

native_menu_adapter_apply_title :: proc(adapter: ^Native_Menu_Adapter) {
	// AppKit owns the visible title bar; SDL_SetWindowTitle updates the native
	// title, and accessibility reads it directly.
	_ = adapter
}

native_menu_adapter_apply_high_contrast :: proc(
	adapter: ^Native_Menu_Adapter,
	increased_contrast: bool,
	request_redraw: bool,
) {
	// The macOS system menu bar and traffic lights use system appearance.
	_ = adapter
	_ = increased_contrast
	_ = request_redraw
}

native_menu_adapter_cancel_gesture :: proc(adapter: ^Native_Menu_Adapter) {
	if adapter == nil || adapter.platform_data == nil { return }
	state := cast(^Darwin_Menu_State)adapter.platform_data
	if !state.titlebar.active { return }
	darwin_titlebar_gesture_cancel(&state.titlebar.gesture_owner)
	if state.window != nil { darwin_titlebar_apply_mobility(state.window, .NORMAL) }
}

native_menu_adapter_exit_fullscreen :: proc(adapter: ^Native_Menu_Adapter) -> bool {
	if adapter == nil || adapter.platform_data == nil || adapter.window == nil { return false }
	state := cast(^Darwin_Menu_State)adapter.platform_data
	if !state.titlebar.active || state.window == nil { return false }
	style_mask := intrinsics.objc_send(NS.WindowStyleMask, state.window, "styleMask")
	if !(NS.WindowStyleMaskFlag.FullScreen in style_mask) { return false }
	return sdl3.SetWindowFullscreen(adapter.window, false)
}
