# Headless capture on Windows (#332)

Windows 10 22H2, NVIDIA GeForce RTX 2080 SUPER, Direct3D 12, display scale 1,
Odin `dev-2026-12`, 2026-12-27.

## `tools/validate_capture.ps1`

| Check | Result |
| --- | --- |
| `testui/capture` tests | 7 passed |
| Minimal app and Control Gallery dialog, each captured twice | PNG and JSON byte-identical |
| Window visible while the minimal app captures | none; the same check sees the window of a normal run |
| Missing target | exit 1, `cannot click "Nowhere": nothing matches` |
| No graphics driver (`SDL_GPU_DRIVER=none`) | exit 1, `no GPU device is available, so nothing can be drawn; Windows needs a Direct3D 12 or Vulkan driver` |
| One 360x300 logical frame at scale 1.5 through SDL_GPU (D3D12) and WebGPU (D3D12) | all 243,000 pixels equal |

## Hosted CI

Commit `14abcbe`. The frame is the 360x300 one above, drawn by both renderers.

| Runner | SDL_GPU and WebGPU adapter | Pixels that differ |
| --- | --- | --- |
| Windows | Direct3D 12, Microsoft Basic Render Driver | 0 of 243,000 |
| macOS | Metal, Apple Paravirtual device | 0 of 243,000 |
| Linux | Vulkan, llvmpipe | 0 of 243,000 |

All eight workflows passed. The macOS job of the source distribution workflow
passed on a rerun; its first attempt was never assigned a runner. These are
software or virtual adapters, so they say nothing about other physical GPUs.

## Compared with a real `ui.run` window

Each window saved its own frame through the SDL_GPU diagnostics capture (`F12`
with `--capture-dir`), and capture drew the same app at the same size and scale.

| App | Result |
| --- | --- |
| `tests/fixtures/capture_app`, 720x480 | all 345,600 pixels equal |
| Control Gallery, Workbench, 1196x763 below the host's 32-pixel title bar | equal outside the signal plot and level meters, which animate, except 7 pixels that differ by 1 in one channel |

The diagnostics frame is the host's own drawing, not what the display shows.
Still needs a real window: title bar and native menus, system fallback fonts,
color management, input methods, live resizing, frame timing, and the native
accessibility bridge. Mixed-DPI and fractional display scales were not compared.
