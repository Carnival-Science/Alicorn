package host_menus

import alicorn "alicorn:runtime"
import "vendor:sdl3"

// Who a press in a macOS title bar belongs to. The rule needs no AppKit, so it is
// compiled and tested on every platform.

Darwin_Titlebar_Gesture_Owner :: enum u8 { None, Client, Alicorn, Native_Control, Window }

Darwin_Titlebar_Geometry :: struct {
	header:                alicorn.Rect,
	native_controls:       [3]alicorn.Rect,
	native_control_count:  int,
	interactive:           [alicorn.WINDOW_CHROME_REGION_CAPACITY]alicorn.Rect,
	interactive_count:     int,
	drag_regions:          [alicorn.WINDOW_CHROME_REGION_CAPACITY]alicorn.Rect,
	drag_region_count:     int,
}

darwin_titlebar_rect_contains :: proc(rect: alicorn.Rect, point: sdl3.Point) -> bool {
	x := f32(point[0])
	y := f32(point[1])
	return rect.w > 0 && rect.h > 0 && x >= rect.x && y >= rect.y &&
		x < rect.x+rect.w && y < rect.y+rect.h
}

darwin_titlebar_hit_test :: proc(
	geometry: Darwin_Titlebar_Geometry,
	point: sdl3.Point,
	buttons: sdl3.MouseButtonFlags,
	owner: ^Darwin_Titlebar_Gesture_Owner,
) -> sdl3.HitTestResult {
	if owner == nil { return .NORMAL }
	left_down := sdl3.MouseButtonFlag.LEFT in buttons
	if owner^ != .None {
		if !left_down {
			owner^ = .None
			return .NORMAL
		}
		return .DRAGGABLE if owner^ == .Window else .NORMAL
	}
	if left_down {
		for i in 0..<min(geometry.native_control_count, len(geometry.native_controls)) {
			if darwin_titlebar_rect_contains(geometry.native_controls[i], point) {
				owner^ = .Native_Control
				return .NORMAL
			}
		}
		for i in 0..<min(geometry.interactive_count, len(geometry.interactive)) {
			if darwin_titlebar_rect_contains(geometry.interactive[i], point) {
				owner^ = .Alicorn
				return .NORMAL
			}
		}
		for i in 0..<min(geometry.drag_region_count, len(geometry.drag_regions)) {
			if darwin_titlebar_rect_contains(geometry.drag_regions[i], point) {
				owner^ = .Window
				return .DRAGGABLE
			}
		}
		owner^ = .Client
		return .NORMAL
	}
	if !darwin_titlebar_rect_contains(geometry.header, point) { return .NORMAL }
	// AppKit decides whether a press moves the window from what the last hover
	// said, so a hover must look past a drag region to the control on top of it.
	for i in 0..<min(geometry.native_control_count, len(geometry.native_controls)) {
		if darwin_titlebar_rect_contains(geometry.native_controls[i], point) { return .NORMAL }
	}
	for i in 0..<min(geometry.interactive_count, len(geometry.interactive)) {
		if darwin_titlebar_rect_contains(geometry.interactive[i], point) { return .NORMAL }
	}
	for i in 0..<min(geometry.drag_region_count, len(geometry.drag_regions)) {
		if darwin_titlebar_rect_contains(geometry.drag_regions[i], point) { return .DRAGGABLE }
	}
	return .NORMAL
}
