#+build windows

package sdl3_appearance

// Windows tests drive the real SDL Win32 window path and subclass messages.
// The monitor never mutates OS settings here: synthetic WM_SETTINGCHANGE /
// WM_SYSCOLORCHANGE / WM_THEMECHANGED and the WinRT refresh message exercise
// notification coalescing, and snapshot reads are compared with direct
// SystemParametersInfo queries.

import "core:strings"
import "core:sync"
import "core:testing"
import win "core:sys/windows"
import "vendor:sdl3"

win32_appearance_test_mutex: sync.Mutex

win32_appearance_test_window :: proc(t: ^testing.T) -> ^sdl3.Window {
	if !sdl3.Init({.VIDEO}) {
		testing.expect(t, false, "SDL video should initialize for the Win32 appearance test")
		return nil
	}
	title, title_error := strings.clone_to_cstring("alicorn-appearance-test", context.temp_allocator)
	if title_error != nil { return nil }
	window := sdl3.CreateWindow(title, 320, 200, {.HIDDEN})
	if window == nil { testing.expect(t, false, "hidden SDL window creation failed") }
	return window
}

@(test)
test_win32_appearance_monitor_coalesces_system_messages_into_one_queued_refresh :: proc(t: ^testing.T) {
	sync.mutex_lock(&win32_appearance_test_mutex)
	defer sync.mutex_unlock(&win32_appearance_test_mutex)
	window := win32_appearance_test_window(t)
	if window == nil { return }
	defer sdl3.DestroyWindow(window)
	defer sdl3.Quit()

	monitor := Monitor{}
	state := Test_Wake_State{accept=true}
	if !testing.expect(t, monitor_init(&monitor, window, test_appearance_wake, rawptr(&state), nil),
		"the shared monitor should install on an SDL window") {
		monitor_destroy(&monitor)
		return
	}
	defer monitor_destroy(&monitor)
	props := sdl3.GetWindowProperties(window)
	hwnd := cast(win.HWND)sdl3.GetPointerProperty(props, "SDL.window.win32.hwnd", nil)
	if !testing.expect(t, hwnd != nil, "the SDL window should expose its Win32 handle") { return }

	_ = win.SendMessageW(hwnd, win.WM_SETTINGCHANGE, 0, 0)
	testing.expect(t, monitor_pending(&monitor) && state.calls == 1,
		"WM_SETTINGCHANGE must queue one pending refresh and one host wake")
	_ = win.SendMessageW(hwnd, win.WM_SYSCOLORCHANGE, 0, 0)
	_ = win.SendMessageW(hwnd, win.WM_THEMECHANGED, 0, 0)
	_ = win.SendMessageW(hwnd, WIN32_APPEARANCE_REFRESH_MESSAGE, 0, 0)
	testing.expect(t, state.calls == 1,
		"coalesced system notifications must not queue duplicate host wakes")
	testing.expect(t, monitor_take_pending(&monitor), "the queued refresh should be consumable once")
	_ = win.SendMessageW(hwnd, win.WM_THEMECHANGED, 0, 0)
	testing.expect(t, monitor_pending(&monitor) && state.calls == 2,
		"a notification after consumption must queue a fresh host wake")
	_ = monitor_take_pending(&monitor)
	_ = win.SendMessageW(hwnd, win.WM_MOUSEMOVE, 0, 0)
	testing.expect(t, !monitor_pending(&monitor) && state.calls == 2,
		"unrelated window messages must not request an appearance refresh")
}

@(test)
test_win32_appearance_snapshot_matches_os_queries :: proc(t: ^testing.T) {
	sync.mutex_lock(&win32_appearance_test_mutex)
	defer sync.mutex_unlock(&win32_appearance_test_mutex)
	window := win32_appearance_test_window(t)
	if window == nil { return }
	defer sdl3.DestroyWindow(window)
	defer sdl3.Quit()

	monitor := Monitor{}
	state := Test_Wake_State{accept=true}
	testing.expect(t, monitor_init(&monitor, window, test_appearance_wake, rawptr(&state), nil),
		"the shared monitor should install on an SDL window")
	defer monitor_destroy(&monitor)
	snapshot := platform_snapshot_read(&monitor)
	testing.expect(t, Appearance_Field.Increased_Contrast in snapshot.known &&
		Appearance_Field.Reduce_Motion in snapshot.known,
		"Windows SystemParametersInfo must report contrast and motion availability")
	high_contrast := Win32_High_Contrast{cb_size=win.UINT(size_of(Win32_High_Contrast))}
	if win.SystemParametersInfoW(win.UINT(win.SPI_GETHIGHCONTRAST), high_contrast.cb_size, rawptr(&high_contrast), 0) {
		expected := (high_contrast.dw_flags & WIN32_HCF_HIGHCONTRASTON) != 0
		testing.expect_value(t, snapshot.preferences.increased_contrast, expected)
	}
	animations_enabled := win.BOOL(true)
	if win.SystemParametersInfoW(win.UINT(win.SPI_GETCLIENTAREAANIMATION), 0, rawptr(&animations_enabled), 0) {
		testing.expect_value(t, snapshot.preferences.reduce_motion, animations_enabled == false)
	}
	if snapshot.text_scale_known {
		testing.expect(t, snapshot.text_scale >= 1 && snapshot.text_scale <= 2.25,
			"the Windows text scale snapshot must stay in the documented 1..2.25 range")
	}
	testing.expect(t, monitor.snapshot == snapshot,
		"monitor init should retain the same initial snapshot it exposes to the runtime")
}
