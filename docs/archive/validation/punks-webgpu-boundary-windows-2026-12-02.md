# Punks WebGPU consumer boundary probe (Windows, 2026-12-02)

## Result

Punks is **not yet a WebGPU consumer** of this migration candidate. The local
Punks `main` checkout was clean at `029647312c2b0a90a4b19c12093ddf8cbbd99368`,
but upstream `main` is now `4813c1adcfabfa65d68aa3d7954f23c12a891e27`, nine
commits ahead. I inspected the latest upstream `main.odin`, `library_view.odin`,
and `waveform.odin`: all three still import `alicorn:native/sdl_gpu`, and the
application starts through `host.Run` with `host.Application`. Its retained
waveform uses Alicorn's GPU-surface API. The upstream Punks pin is Alicorn
`3da05915bbdaed2feb1d50720a6dcc01d0405552`.

I built the Punks frontend with this Alicorn worktree as the `alicorn`
collection and passed `-define:WGPU_SHARED=true`. Odin reported that the define
was unused. The executable compiled, but PE imports showed `SDL3.dll` and
`SDL_CreateGPUDevice`/`SDL_CreateGPUGraphicsPipeline`/related SDL_GPU calls, and
did not include `wgpu_native.dll`. The compile result is therefore not evidence
of WebGPU rendering. The build was of the local `0296473` checkout, not the
newer upstream tree; the latest upstream source inspection confirms the same
legacy host boundary, but that revision was not built. The generated executable
and DLL staging directory were removed after the import audit. Punks source,
submodule pin, and branch were not modified.

## What this establishes

Pointing Punks at the migration worktree and setting the WebGPU shared-link
define does not switch its renderer. Punks currently depends on the legacy
host-facing `native/sdl_gpu` API in application code. A real consumer pass needs
an intentional host/API migration—either a backend-neutral `ui.run` route or a
Punks adapter to `ui/webgpu.run`—and must preserve its wake, dialog, clipboard,
file-drop, window, and diagnostics behavior. Only after that port should the
waveform be used to validate retained geometry on WebGPU.

No Punks unit tests, native WebGPU run, or waveform interaction test was
performed in this probe.
