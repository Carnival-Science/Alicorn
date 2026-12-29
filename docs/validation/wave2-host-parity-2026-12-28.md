# Wave 2 host parity — Windows (2026-12-28)

Wave 2 of the SDL_GPU retirement ([#212](https://github.com/Carnival-Science/Alicorn/issues/212))
compares the hosted SDL3/WebGPU host with the reference SDL_GPU host for native
menus, custom titlebars, secondary windows, device loss, tab detach/reattach/cancel,
accessibility and diagnostics.

Environment: Windows 10 22H2 build 19045, NVIDIA GeForce RTX 2080 SUPER (driver
32.0.15.9597), 100 % display scale, Odin `dev-2026-11-nightly:08539cd`, SDL
3.4.20, stock Odin-pinned `wgpu_native.dll` v29.0.1.1. Branch
`wave2/host-parity` based on `4cc0fcd`. Both D3D12 and Vulkan were used for the
real-GPU checks unless a row says otherwise.

Physical macOS and Linux hosts were not available in this session. Their shared
adapter code was compile-checked, and the residual checks are listed below.

## Per-area parity audit

| Area | Gap found in the hosted path | Change | Verification |
| --- | --- | --- | --- |
| Native menus and shortcuts | Windows accelerator refresh used `ModifyMenuW`, which can rewrite item flags; hosted Alt navigation ran after composition cancellation; chrome config rules differed from the reference host | Accelerator relabeling uses `SetMenuItemInfoW` with only `MIIM_STRING`; `Application_Key_Route_Host.menu_navigation` precedes composition cancellation, IME and shortcuts (`sdl3_route_menu_navigation`); both hosts call shared `menu_chrome_config_validate` | `host/menus` 15 tests pass; `--menu-smoke` PASS `commands 3` on D3D12 and Vulkan; `validate_native_webgpu_chrome.ps1` menu check passes on both backends |
| Titlebar, caption and contrast | Adapter borrowed SDL's window title and could dangle after `SetWindowTitle`; `set_title` did not refresh the painted Win32 band; runtime high contrast did not reach the owned chrome; region filtering accepted undeclared region kinds; macOS style-mask writes could disturb fullscreen transitions | Adapter owns a cloned title (`adopt/release/set_title`), updates `Win32_Chrome_State.title_text` and reshapes/redraws, propagates `set_high_contrast`, filters to `.Interactive`/`.Window_Drag`, guards macOS style-mask changes with `allow_style_mask_change`, clears gestures on focus loss, and exits fullscreen on Escape when no gesture owns the key | `validate_native_webgpu_chrome.ps1` 18 pass / 0 fail / 4 hands-on on D3D12 and Vulkan; `--titlebar-smoke` PASS on both; `host/menus` tests cover title/re-contrast update and config validation |
| Secondary windows | Close during pending open failed the open early; pending creation did not wake WaitEvent (detach could block); title changes skipped chrome; topmost was not idempotent; ShowWindow/RaiseWindow failure cleared the pending close path; hosted runtime was destroyed before host services; surface capabilities were not re-queried after recovery | Window close sets `pending_close` and runs the normal start/stop lifecycle; event-loop timeout is 0 while open/close is pending; titles refresh child chrome; idempotent topmost check; failure keeps `pending_close`; hosted runtime destroyed before host services; `attach_presenter` re-queries surface format/alpha after recovery | `--child-chrome-smoke` PASS on D3D12 and Vulkan (menus 1, deferred close true, dialogs true, no open failure); `--tab-detach-smoke` PASS on both; `validate_webgpu_multiwindow.ps1` PASS on both; native `secondary_windows_acceptance.ps1 -LifecycleSmoke` PASS as reference control |
| Device loss | Child presenter reused creation-time surface format/alpha after device recovery; hosted cleanup order could hide services from `on_stop` | Re-query child surface capabilities in `sdl3_webgpu_window_attach_presenter`; destroy hosted runtime before host services | Example 16 `--smoke --test-simulate-unexpected-device-loss` recovered on D3D12 and Vulkan; `--removal-motion-probe --test-simulate-unexpected-device-loss` reported `motion_removal_smoke PASS` on both; `validate_plugin_host.ps1` 18/18 checks including simulated loss/recovery on D3D12 and Vulkan |
| Tab detach / reattach / cancel | Hosted runtime did not refresh a live drag's drop target at the safe point after a description/layout change, unlike native, so a tab detach drag could keep a stale target | `hosted_runtime_step` calls `drag_refresh_target` when a drag is active and the runtime is not invalidated; deterministic test added; example 16 gained a real-SDL-event detach smoke | `runtime` 804 tests pass (including new drag-refresh and menu-navigation tests); `testui` 230 tests pass including `tab_detach_test` (cancel, strip drop, detach, close/reattach); `--tab-detach-smoke` PASS on both backends; `validate_native_webgpu_tab_drag.ps1` PASS preview 3 commands / F12 capture on both |
| Accessibility | Hosted per-window trees are independent, but the validation runner only checked the child close control; window title/high-contrast updates needed to follow the shared contract | New runner assertion checks primary tree does not leak the child close control and child tree does not leak the primary edit; shared title/high-contrast updates reach chrome | `validate_native_webgpu_ui.ps1` reports `independent per-window accessibility trees` PASS (main_leaks_child_close=False child_leaks_primary_edit=False); four unrelated physical text-input assertions fail identically on the unmodified `4cc0fcd` baseline (see Residual) |
| Diagnostics | Hosted secondary capture wrote inspector/screenshot but not the child pointer timeline; child F12 refreshed the primary paint; detached presenter could crash screenshot capture | Heap-allocated secondary recorder captures child pointer samples; capture writes `secondary-timeline.json`; child keys are capture-only (F12 forwards, F10/F11 fall through); capture guards a nil presenter | `host/sdl3` 25 tests pass including secondary timeline pointer recording and capture-only F12; existing diagnostics capture failure paths still pass in the full suite |

## Tab detach investigation

Scratchpad's macOS tab detachment failure was investigated against the hosted
tab lifecycle. The worktree base already contains the earlier master fixes for
macOS titlebar controls over drag regions and accessibility titles (`f0a7632`),
secondary-window shortcuts/menu handover (`5321b64`), and raising the primary
window after child close so the next drag receives keyboard (`23b1bbb`).

The remaining hosted parity gap was in the shared safe point: native/sdl_gpu
re-evaluated a live drag target after a description or layout change, while
`hosted_runtime_step` only drained pending drag events. A tab dragged out of a
strip whose layout moved under a stationary pointer could therefore report a
stale target or miss the detached presentation state. `hosted_runtime_step` now
calls `drag_refresh_target` when a drag is active and the runtime is not
invalidated, matching the native branch.

Coverage now spans all three flows:

- **Cancel:** Escape ends the drag with no pointer position and opens no window;
  later pointer motion/release cannot detach.
- **Drop in strip:** release over another tab remains a reorder/drop and opens no
  window.
- **Detach and reattach:** release outside opens the secondary window, hides the
  tab from the primary strip, and closing the child returns the tab.

This is covered deterministically in `testui/tab_detach_test.odin`, at runtime in
`runtime/hosted_drag_refresh_test.odin`, and on the real hosted GPU host in
example 16 `--tab-detach-smoke` (queues real SDL pointer events through the
primary window, verifies secondary creation, closes it and verifies the tab
returns) on D3D12 and Vulkan. Physical macOS tab detachment in Scratchpad still
needs a Mac session (see Residual).

## Suites

The full foundation suite `.\tools\test.ps1 -Odin C:\odin\odin.exe` completed
with exit code 0 on 2026-12-28. It covers `runtime`, `third_party/Runa`,
`host/fonts`, `host/sdl3` and all its subpackages (`appearance`, `accessibility`,
`live_resize`, `window_frame`, `input`, `clipboard`, `file_drag`, `dialogs`),
`host/menus`, `host/bindings`, `host/plugin`, `host/plugin/accessibility`,
`host/web`, `host/diagnostics`, accessibility/fixture checks, `ui` (118 tests),
the example/ideal/fixture checks, WASM package/lifetime builds, `testui`
(230 tests), `theme` (37 tests), `renderer/cpu` (38 tests), `native/sdl_gpu`
(195 tests), `native/scroll_capture_tests`, the foundation tests executable
(`Alicorn foundation tests: PASS`), restoration, and the text-input/menu-rebind
host contracts.

Additional per-package runs:

- `runtime`: 804 tests pass.
- `host/menus`: 15 tests pass.
- `host/sdl3`: 25 tests pass.
- `testui`: 230 tests pass.
- `ui`: 118 tests pass.
- `theme`: 37 tests pass.
- `renderer/cpu`: 38 tests pass.
- `renderer/webgpu`: 16 tests pass (including real WebGPU text-specimen and
  color-reference pixel tests at 100/125/150/200 % scale).
- `native/sdl_gpu`: 195 tests pass.

## Real-GPU results

| Check | D3D12 | Vulkan |
| --- | --- | --- |
| `16_native_webgpu_ui.exe --smoke` | PASS (exit 0) | PASS (exit 0) |
| `--menu-smoke` | PASS, `commands 3` | PASS, `commands 3` |
| `--child-chrome-smoke` | PASS, `menus 1`, deferred close, no open failure | PASS, `menus 1`, deferred close, no open failure |
| `--titlebar-smoke` | PASS, metrics 1, layouts 10 | PASS, metrics 1, layouts 11 |
| `--services-smoke` | PASS, scheduler/clipboard/file-drop/ticks | PASS, scheduler/clipboard/file-drop/ticks |
| `--tab-detach-smoke` | PASS, opened/reattached/child closed | PASS, opened/reattached/child closed |
| `--tab-drag-smoke` via `validate_native_webgpu_tab_drag.ps1` | PASS, 3 preview commands, 2 F12 bundles | PASS, 3 preview commands, 2 F12 bundles |
| `--smoke --test-simulate-unexpected-device-loss` | recovered, retained state preserved | recovered, retained state preserved |
| `--removal-motion-probe --test-simulate-unexpected-device-loss` | recovered, `motion_removal_smoke PASS` | recovered, `motion_removal_smoke PASS` |
| `validate_native_webgpu_chrome.ps1` | 18 pass, 0 fail, 4 hands-on | 18 pass, 0 fail, 4 hands-on |
| `validate_webgpu_multiwindow.ps1` | PASS, primary 2 descriptions / auxiliary 1 | PASS, primary 2 descriptions / auxiliary 1 |
| `validate_plugin_host.ps1` | 18/18, incl. loss/recovery and independent editors | 18/18, incl. loss/recovery and independent editors |
| `validate_native_webgpu_topmost.ps1` | 8/8 pass, failures 0 | 8/8 pass, failures 0 |
| `validate_native_webgpu_ui.ps1` | new independent-tree check PASS; 4 pre-existing physical input failures (see Residual) | new independent-tree check PASS; same 4 pre-existing failures |

Reference-host control: `tools/secondary_windows_acceptance.ps1 -LifecycleSmoke`
passed on Direct3D 12 (`opens 2 starts 2 stops 2 failures 0 worker_wakes 3
geometry_updates 60`).

## Commits

- `f2af941` — `fix(runtime): refresh hosted drag targets and route menu navigation first`
- `154d3c4` — `fix(host/menus): close native menu and titlebar adapter parity gaps`
- `be0c79b` — `fix(host/sdl3): match native secondary-window, chrome and diagnostics behavior`
- `0aab965` — `test(webgpu): cover tab detach and secondary-window parity on real hosts`
- This validation record, README registration, and documentation updates follow in a docs commit on `wave2/host-parity`.

## Residual and platform-specific needs

- **Physical macOS:** validate `Content_Title_Bar` traffic lights, fullscreen
  entry/exit style-mask guard and Escape exit, native menu shortcuts, physical
  tab detach/reattach/cancel in Scratchpad, child window focus/accessibility and
  high-contrast appearance using the existing
  `tools/build_titlebar_drag.sh` / `tools/validate_titlebar_drag.py` and hosted
  example scripts on a Mac. Shared Darwin code compiled here but no Mac session
  ran.
- **Physical Linux:** validate native menus/shortcuts, hosted window chrome,
  secondary windows and diagnostics on Linux with a built
  `libwgpu_native.so` (the local Linux cross-check stopped at the missing
  vendor library; `host/menus` Darwin/Linux code compiled).
- **Windows hands-on:** `validate_native_webgpu_chrome.ps1` still marks four
  interactions as hands-on (Snap Layouts flyout hover, live theme/contrast
  visual switch, mixed-DPI monitor move, trackpad inertia). High-contrast message
  path survival and synthetic contrast are covered, not physical desktop
  switches.
- **Pre-existing UIA/input failures:** `validate_native_webgpu_ui.ps1` reports
  four failures in physical keyboard text input on this environment (physical
  clear, physical keyboard text input, Unicode codepoint input, preserved primary
  text state) on both D3D12 and Vulkan. An unmodified `4cc0fcd` baseline build
  produced the exact same four failures, so they are not regressions of this
  pass; they still need a separate input investigation.
- **Real driver/OS device loss:** only simulated unexpected loss and the plugin
  fixture's device-loss injection were exercised here; real OS/driver removal
  remains tracked by the reliability matrix's patched-DLL harness and physical
  GPU acceptance.
- **Interactive IME / screen-reader sessions:** no physical IME composition or
  Narrator/NVDA session was driven; the existing `UNTESTED` UI runner notes
  remain.
