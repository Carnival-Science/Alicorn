# Capture compared with a real window (#314)

Apple M1, macOS 27.2.1, 2026-12-24.

| Compared with `testui/capture` | Result |
| --- | --- |
| Hello in a live `ui/webgpu` window, that window's own diagnostics frame, 1440x960 | An earlier WebGPU version of capture matched all 1,382,400 pixels |
| Control Gallery, Overlays, 1180x756, the same capture through the WebGPU and SDL_GPU renderers | All 892,080 pixels equal |
| Control Gallery, Overlays, in a live `ui.run` (SDL_GPU) window, by screenshot | Same layout, text, colors and card gradients by eye |

The screenshot differed in two ways: the host draws a 32-pixel title bar above
the content, and the display's color profile shifts colors slightly. It was not
compared pixel by pixel for that reason.

Still needs a real window: title bar and native menus, system fallback fonts,
color management, input methods, live resizing, frame timing, and the native
accessibility bridge. Windows was not run; its Direct3D 12 path is the
renderer's ordinary one.
