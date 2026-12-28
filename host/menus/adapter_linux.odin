#+build linux

package host_menus

import alicorn "alicorn:runtime"
import "vendor:sdl3"

// Linux keeps system decorations and uses the menu descriptions only as
// semantic accelerator metadata. It does not create a native application menu,
// matching the reference SDL_GPU host.
native_menu_adapter_prepare :: proc(
	adapter: ^Native_Menu_Adapter,
	window: ^sdl3.Window,
	service: ^Menu_Service,
	chrome: Menu_Chrome_Config = {},
) -> bool {
	if adapter == nil || window == nil || service == nil { return false }
	adapter.window = window
	adapter.service = service
	adapter.chrome = chrome
	if chrome.decorations != .System { return false }
	if !native_menu_adapter_adopt_title(adapter, chrome.title) { return false }
	adapter.prepared = true
	return true
}

native_menu_adapter_refresh :: proc(adapter: ^Native_Menu_Adapter) {
	_ = adapter
}

// Linux keeps menu descriptions as semantic accelerator metadata only; there
// is no native menu to rebuild or relabel.
native_menu_adapter_refresh_accelerators :: proc(adapter: ^Native_Menu_Adapter) -> bool {
	_ = adapter
	return true
}

native_menu_adapter_activate_chrome :: proc(adapter: ^Native_Menu_Adapter) -> bool {
	if adapter == nil { return false }
	adapter.chrome_active = false
	return true
}

native_menu_adapter_sync_chrome :: proc(
	adapter: ^Native_Menu_Adapter,
	allow_style_mask_change := true,
) {
	_ = adapter
	_ = allow_style_mask_change
}

native_menu_adapter_apply_title :: proc(adapter: ^Native_Menu_Adapter) {
	_ = adapter
}

native_menu_adapter_apply_high_contrast :: proc(
	adapter: ^Native_Menu_Adapter,
	increased_contrast: bool,
	request_redraw: bool,
) {
	_ = adapter
	_ = increased_contrast
	_ = request_redraw
}

native_menu_adapter_cancel_gesture :: proc(adapter: ^Native_Menu_Adapter) {
	_ = adapter
}

native_menu_adapter_exit_fullscreen :: proc(adapter: ^Native_Menu_Adapter) -> bool {
	_ = adapter
	return false
}

native_menu_adapter_chrome_paint :: proc(
	adapter: ^Native_Menu_Adapter,
	width, height: f32,
	allocator := context.temp_allocator,
) -> []alicorn.Paint_Command {
	return nil
}

native_menu_adapter_handle_keydown :: proc(
	adapter: ^Native_Menu_Adapter,
	keycode: int,
	modifiers: sdl3.Keymod,
) -> bool {
	return false
}

native_menu_adapter_translate_pointer :: proc(
	adapter: ^Native_Menu_Adapter,
	pointer: alicorn.Pointer_Event,
	event: sdl3.Event,
) -> alicorn.Pointer_Event {
	return pointer
}

native_menu_adapter_note_window_hit_test :: proc(adapter: ^Native_Menu_Adapter) {}

native_menu_adapter_destroy :: proc(adapter: ^Native_Menu_Adapter) {
	if adapter == nil { return }
	adapter.window = nil
	adapter.service = nil
	native_menu_adapter_release_title(adapter)
	adapter.platform_data = nil
	adapter.pending_command = {}
	adapter.has_pending = false
	adapter.prepared = false
	adapter.menu_open = false
	adapter.rebuild_pending = false
	adapter.high_contrast = false
}
