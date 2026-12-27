# Issue #310: follow the user's appearance settings on every host

**Date:** 2026-12-13. **Decision: implemented.** The browser host reports the
user's preferences, and every windowed host reports light or dark.

## Why

Both authors in the interrupted [#308 trial](../validation/issue-308-independent-trial-3/README.md)
wrote page script to follow the browser's color scheme and text size. Both also
imported `vendor:sdl3` to follow the system theme natively, because no Alicorn
host reported it. Two people solving the same gap the same way makes it a host
feature.

## What changed

`Accessibility_Appearance_Observation` gained one field, `color_scheme`, and
`system_color_scheme` reads it. Everything else uses the path native hosts already
had: `style_root_accessibility_observation_set` drops an unchanged report and
requests one description for a changed one.

| | Light/dark | Contrast | Motion | Transparency | Non-color cues | Text size |
| --- | --- | --- | --- | --- | --- | --- |
| Browser | Yes | Yes, including forced colors | Yes | Yes | No browser feature | Browser setting; system setting if the page opts in |
| Native SDL_GPU, Windows | Yes | Yes | Yes | Yes | No | Yes |
| Native SDL_GPU, macOS | Yes | Yes | Yes | Yes | Yes | No |
| Native SDL_GPU, Linux | If the desktop reports it | No | No | No | No | No |
| SDL3 WebGPU | Yes | Same as SDL_GPU (shared host detection) | Same | Same | Same | Same |
| Plugin | No | No | No | No | No | No |

Follow-up 2026-12-27: the SDL3 WebGPU host now consumes the same
`host/sdl3/appearance` platform detection as SDL_GPU. Windows reports the full
four booleans plus text scale, macOS the four booleans, and Linux light/dark
when the desktop reports it. See [the migration doc's parity
section](../webgpu-migration.md#accessibility-preferences-are-at-parity).

A field a browser does not support stays out of `known`; it is not reported as
false. Alicorn never chooses a theme. Only the application knows which of its
themes is the light one.

## Text size, zoom and pixel density

The host measures an element styled `font: medium`, then divides by 16.

- `medium` is the browser's default text size, so it follows the browser setting.
- It is in CSS pixels. Page zoom and device-pixel ratio already reach Alicorn
  through the canvas size and its density, so measuring in CSS pixels cannot apply
  them twice.
- `1rem` was rejected: a page that sets a root font size, such as `62.5%`, would
  change it.
- A page that declares `<meta name="text-scale" content="scale">` asks the browser
  to include the operating system's text size in `medium`. The example pages do.
  `env(preferred-text-scale)` was rejected because it counts that size twice.

A `ResizeObserver` on the element notices a change, so nothing polls.

## Evidence

[`tools/test_web_appearance.js`](../../tools/test_web_appearance.js) drives a
[fixture page that has no preference script](../../tests/fixtures/web_appearance/main.odin)
in Chrome 158 on macOS, 27 checks:

- `on_initialize` and the first description already see the preferences.
- Each live change causes exactly one description, and a settled page causes none.
- A saved 24px text size at 150% page zoom reports 1.5. Changing the device-pixel
  ratio from 1 to 2 leaves it at 1.5.
- With the page's declaration, a 2x system text size on top reports 3.

On native SDL_GPU/Metal, a scratch program changed its own `NSApplication`
appearance. Light to dark to light gave one description each, and a repeated
light gave none.

## Limits

- Chromium only. Firefox and Safari were not run.
- Browser preferences and the system text size were set through DevTools
  emulation, and the saved text size and zoom through a browser profile. No
  operating-system setting was changed.
- Native Windows and Linux theme changes rely on SDL and were not observed live.
- Text-only zoom in Firefox and Safari, and Dynamic Type in iOS Safari, do not
  change `medium` and are not followed.
- The SDL3 WebGPU host's preference parity with SDL_GPU is restored through
  shared `host/sdl3/appearance` detection (follow-up above). Linux still has no
  native contrast/motion/transparency/non-color/text-size monitor.
