# Punks WebGPU consumer validation — Windows, 2026-12-02

## Candidate

- Punks upstream `main`: `4813c1adcfabfa65d68aa3d7954f23c12a891e27`.
- Validation branch: local `codex/webgpu-validation` worktree; the adapter changes are uncommitted and have not been pushed or merged.
- Alicorn source: `140a5a2a73846daae8d0da21dcc4de5e4dd8ca7b`.
- Odin used: `dev-2026-11-nightly:08539cd` at `C:\odin\odin.exe`. This is older than the migration's current pinned nightly, so this local build is a consumer integration check, not validation of the pinned compiler.
- Native WebGPU linked through Odin's shared `wgpu_native.dll`; its hash matches the migration pin for wgpu-native v29.0.1.1.

## Adapter slice

The isolated Punks candidate replaces its `alicorn:native/sdl_gpu` / `host.Run`
entry with `alicorn:ui/webgpu.run`, preserving the existing `App` state and
callbacks. It adapts scheduler, waker, file-dialog, file-drop, key, pointer,
scroll, and drag services to the backend-neutral UI host contract. The UI
description is shared between the live frame callback and the existing
headless test builder. Waveform updates now run through `on_after_frame`.

The UI host service intentionally does not expose Alicorn's host-owned
diagnostic recorder. For this local adapter, the existing directory-operation
breadcrumbs are emitted as bounded, path-free console events. This does not
change Alicorn's public diagnostics API.

## Results

- Odin package check passed against this Alicorn worktree and the Punks locked
  AliKit source, with `-define:WGPU_SHARED=true` and the complete pinned
  AccessKit compiler arguments.
- `cargo build -p punks-caliber` completed successfully.
- Punks UI tests passed: 11 tests, 0 failures.
- The Windows x64 executable was built at
  `out/punks-webgpu-validation/punks.exe` (9,796,096 bytes), with `SDL3.dll`,
  `wgpu_native.dll`, and `punks_caliber.dll` staged beside it.
- PE import inspection found those three runtime DLLs and no SDL_GPU entry-point
  imports.

## Outstanding native acceptance

The built executable was launched with `--smoke --no-audio` against a generated
one-second silent WAV fixture. The smoke process did not exit within 45 seconds;
it was stopped, and redirected stdout and stderr were empty. Therefore this
does not establish successful native WebGPU adapter/device initialization,
presentation, or Punks workflow completion. The Windows Computer Use service
also timed out during an attempt to inspect the app window, so no screenshot was
captured. The cause of the smoke timeout is unresolved.

This adapter remains local validation work, not an upstream Punks integration.
Before calling Punks a successful downstream dogfood target, diagnose the
native startup/quit path and complete a visible Windows run that exercises
folder listing, selection, waveform presentation, and idle shutdown. Then
repeat on the migration's pinned Odin compiler. Physical macOS/Linux consumer
validation remains separate.
