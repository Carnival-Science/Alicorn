# PR #282 integration candidate — 2026-12-08

[PR #282](https://github.com/Carnival-Science/Alicorn/pull/282) is prepared for
merge as an **opt-in** renderer continuation. SDL_GPU stays the default renderer
and the parity reference. This record does not accept Phase 4.

## Candidate

- `0f492d2` merges `master` at `6d1bc8b` into the branch head `3282eb9`.
- `bf8f77d` fixes a packaging defect found by the smokes below.

`master` brought GPU batching and single-pass recording, glyph atlas upload
deduplication and re-upload for new renderers, the multiwindow timestamp fix,
`Text_Field` editing parity with undo/redo, motion layout continuity and the
benchmark tooling.

Conflict decisions:

- `host/sdl3/run.odin`: the branch's creation-turn timestamp refresh is removed.
  `master`'s per-step clock read (`533db34`) supersedes it. The branch's status
  detail on a failed secondary step is kept.
- `host/web/webgpu_ui_host.js` and its test: both sides had fixed the clipboard
  export argument order. The branch's trace and stricter assertions are kept.
- `webgpu-browser.yml`: both sides' smokes, steps and path filters are kept.

## Environment

Windows 10 build 19045, RTX 2080 SUPER (driver 595.97), two monitors both at
100 %. Odin `dev-2026-12-nightly:709b1cf`, the pinned release (archive SHA-256
`d2eb99e4…ddaea8`).

## Pinned-toolchain validation

All passed:

| Check | Result |
| --- | --- |
| `tools/test.ps1` | runtime 671, native/sdl_gpu 186, testui 81, ui 66 and the remaining suites |
| `renderer/webgpu`, `host/presentation` tests | 11/11, 7/7 |
| `test_sdl_gpu_without_wgpu_native.ps1` | pass |
| Blending, point markers, presenter (including `issue_168_recreate`), effects readbacks on D3D12 | pass |
| `build_examples.ps1`, example 15 D3D12 readback, example 01 and 03 runners | pass |
| `validate_webgpu_multiwindow.ps1` on D3D12 and Vulkan | pass |
| `bench.ps1`, `bench_material.ps1` | pass |
| Web scheduler, UI host and wgpu patch Node tests | pass |

## Windows smokes

**DPI.** `validate_native_webgpu_dpi.ps1` passed in seven D3D12 and three Vulkan
runs. This is synthetic `WM_DPICHANGED` adoption, not a drag between monitors
with different scales.

**Live resize.** `validate_native_webgpu_resize.ps1` with real `SendInput` drags
reported 17 pass, 0 fail in every run (one hands-on mixed-DPI item).

| Resize p95 | D3D12 (7 runs) | Vulkan (3 runs) |
| --- | --- | --- |
| Inter-present | 20.55–25.28 ms | 17.71–22.94 ms |
| Geometry-to-present | 8.09–8.66 ms | 11.04–11.26 ms |

**Minimize, hide and cover (static window).** A temporary controller minimized,
hid and fully covered Example 16, then read the screen without touching the
window. On both backends the client pixels matched the baseline exactly after
each return, and the process exited 0.

**Minimize during motion.** `--removal-motion-probe --timings`, minimized for
0.85 s. Every run settled and exited 0, and every minimized run presented fewer
frames than its baseline (D3D12 132 and 89 against 142; Vulkan 87 and 77
against 131), so there was no catch-up burst.

**Packaging.** Example 16 packaged with static and with shared wgpu-native, then
launched from a relocated copy, an empty directory and a `System32`-only `PATH`:
exit 0 and two presented frames on D3D12 and Vulkan. The static and shared
`01_hello` packages passed. `test_package_windows.ps1` passed through its
default-smoke case; its last, synthetic-`SystemRoot` case cannot run under
Windows PowerShell 5.1, so hosted CI covers it. This is not a clean-machine
installation.

## Defect found: shared AccessKit on a fresh checkout

The static-wgpu package links the shared AccessKit library. The pinned bootstrap
now expands only the static one, so both packagers stopped on a fresh checkout.
Hosted runs passed because their cache still held an older full extraction.
`bf8f77d` takes the shared files from the verified archive with pinned hashes
and renames the packaging cache key. The Windows path is verified from a missing
directory. The macOS path was checked only against the archive on Windows;
hosted macOS packaging and the physical retest exercise it.

## Open before merge

- Hosted CI on the pushed head (results are recorded on the PR).
- The [physical macOS occlusion retest](../archive/validation/webgpu-macos-occlusion-retest-runbook.md):
  run on 2026-12-09 at `f5353de`, passed, with the Dock click, Cmd+Tab and fn+F12
  repeated by hand and reported as passing; see the
  [record](webgpu-macos-occlusion-retest-2026-12-09.md).

## Carried to [#211](https://github.com/Carnival-Science/Alicorn/issues/211)

- **D3D12 resize tail, unexplained.** Geometry-to-present p95 was 33.06 ms once
  at `0ba3c8f` and 4.86 ms at `a153851`. It stayed within 8.09–8.66 ms here.
  Inter-present p95 remains above one 60 Hz frame on D3D12.
- **Presentation retirement timeout, unexplained.** The DPI fixture failed twice
  at `0ba3c8f` with `in-flight presentation retirement timed out`. It did not
  recur in ten runs here.
- Physical mixed-DPI movement on Windows.
- Physical macOS and Linux application, package and hardware sessions.
- Clean-machine installation, including one without the Visual C++ runtime.
- OS or driver initiated device loss, including a Windows TDR.
- Sustained Scratchpad, Punks and AliKit use. Punks was not re-run here and
  audible output is unconfirmed.
- Pixel comparison and production CPU/GPU timing against SDL_GPU on acceptance
  hardware.

Browser maturity stays in
[#210](https://github.com/Carnival-Science/Alicorn/issues/210) and SDL_GPU
retirement in [#212](https://github.com/Carnival-Science/Alicorn/issues/212).
