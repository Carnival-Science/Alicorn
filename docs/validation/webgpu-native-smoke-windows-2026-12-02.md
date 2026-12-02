# WebGPU migration continuation checkpoint — Windows

Validated 2026-12-02 from `ab31f89325a01c7c1823405282760a5ffa92871a` on
`codex/webgpu-migration-continue`.

## Environment

- Windows 10 x64, build 19045.
- Odin `dev-2026-11-nightly:08539cd` at `C:\odin\odin.exe`.
- NVIDIA GeForce RTX 2080 SUPER.
- WebGPU backends: D3D12 and Vulkan. Vulkan reports driver `595.97`.
- Example 16 was built with `WGPU_SHARED=true`; `SDL3.dll` and
  `wgpu_native.dll` were staged beside it.

## Checks

| Check | Result | Scope and limit |
| --- | --- | --- |
| `tools/test.ps1 -Odin C:\odin\odin.exe` | PASS | Full Windows test suite; 626 runtime tests passed, along with the other configured frontend, ABI, and package checks. |
| `tools/build_examples.ps1 -Odin C:\odin\odin.exe` | PASS | Every numbered example built, including native WebGPU example 16. This stages dynamic DLLs; it is not a distributable WebGPU application package. |
| `tools/validate_native_webgpu_dpi.ps1 -Odin C:\odin\odin.exe` | PASS | Scripted per-window scale transitions 1.0, 1.25, 1.5, 1.75, then back. This is not a physical mixed-monitor drag. |
| Example 16 `--smoke --timings --backend=d3d12` | PASS | Created a D3D12 device on the RTX 2080 SUPER, presented one frame, then exited. |
| Example 16 `--smoke --timings --backend=vulkan` | PASS | Created a Vulkan device on the RTX 2080 SUPER, presented one frame, then exited. |
| `tools/validate_native_webgpu_ui.ps1` | PARTIAL / interaction untested in this rerun | Found the SDL window, exposed a 12-element UIA tree, reported all four buttons keyboard-focusable, and exposed ValuePattern/TextPattern for the text field. Windows did not grant foreground activation to the runner, so the script marks input and lifecycle checks `UNTESTED`, sends no keystrokes, closes the fixture, and exits nonzero. The separate 2026-11-19 physical Windows interaction record remains the evidence for keyboard and secondary-window workflows. |
| Windows Example 16 release package, D3D12 | PASS | Built with shared SDL3 and SDK-matched shared `wgpu_native.dll`; PE import audit passed; relaunched from an initially empty working directory using `--smoke --timings --backend=d3d12`, exited 0, and recorded `frames_presented=1`. |
| Same package, Vulkan | PASS | Relaunched from a separate initially empty working directory using `--smoke --timings --backend=vulkan`, exited 0, selected the NVIDIA Vulkan adapter, and recorded `frames_presented=1`. |
| `tools/test_package_windows.ps1 -Odin C:\odin\odin.exe` | PASS | Static-mode negative audit, explicit private-DLL copy/import audit for `wgpu_native.dll`, real Example 01 package launch using the default smoke argument, Windows inbox import classification, and declared VCRUNTIME prerequisite checks passed. |
| WebGPU package build/audit command from `native-packaging.yml` with `-SkipSmokeTest` | PASS locally | Built the same package configuration used by the new CI step; import audit and manifest checks passed. Hosted CI execution remains pending. |
| `python tools/test_package_macos.py` on Windows | PASS | All 18 platform-independent package and dependency-audit tests passed; this does not execute macOS packaging tools or launch a bundle. |

The reproducible package command is:

```powershell
.\tools\build_native_release.ps1 `
  -Odin C:\odin\odin.exe `
  -Metadata examples\16_native_webgpu_ui\package.json `
  -SDLLinkage Shared `
  -OutputDirectory out\native-package\windows-webgpu-shared-x86_64-2026-12-02 `
  -WebGPU
```

The resulting package is at
`out/native-package/windows-webgpu-shared-x86_64-2026-12-02`. Its manifest bundles
`SDL3.dll` v3.4.20 and the SDK-provided wgpu-native v29.0.1.1 DLL; the latter's
SHA-256 is checked against the pinned value in `tools/build_native_release.ps1`.
The PE audit found 27 system imports and two bundled DLLs, and records
`VCRUNTIME140.dll` as an installed runtime prerequisite. The package smoke
passed on this development machine from an empty working directory; it does
not prove launch on a clean Windows installation without the VC++ runtime.
Static wgpu-native plus AccessKit currently collides on Rust's
`rust_eh_personality` symbol, so the package uses the matched shared SDK DLL.
Static SDL packaging was not validated in this pass because retrieving its
pinned source archive failed at the environment's network boundary.

The fresh candidate package was rebuilt after the secondary-window clock fix
and checked on both backends with `--timings`. Its executable SHA-256 is
`18a173d319e64438c4a1784b3c9cb19566fe1fdd27d3d478b86ddf68cdc14d5a`.
Raw stdout and stderr from those D3D12 and Vulkan package launches are archived
at [`raw/webgpu-package-empty-launch-windows-2026-12-02`](raw/webgpu-package-empty-launch-windows-2026-12-02/).
The runner's `frames_presented=1` is the acceptance signal; a separate live
resize counter in the same process is zero because this invocation is the
one-frame startup smoke, not the live-resize scenario.

## Legacy default package smoke regression

The first shared-SDL Example 01 package attempt timed out because PowerShell
casts a missing JSON `smokeArguments` property to a one-element array containing
an empty string. That suppressed the package helper's bounded default argument.
`tools/package_app.ps1` now filters blank arguments before choosing the
`--idle-validation-seconds=2` default. The package regression builds an actual
Example 01 package with that metadata, launches it from an empty working
directory, and confirms clean exit. The regression passes; Example 16's
explicit `--smoke --backend=...` package launches continue to pass as well.

The PowerShell UI runner now handles PowerShell 7's explicit C# reference
requirements and avoids a spurious `SendWait` exception when the test window
cannot be focused. Its focus helper attaches the foreground and target window
threads; both PowerShell 7 and Windows PowerShell 5.1 still observed foreground
activation denied in this automation session. This does not establish that the
application has a focus defect. Physical keyboard, Tab traversal, UIA action,
and secondary-window interaction checks were recorded in the separate
2026-11-19 physical Windows session. This rerun adds no new physical input
evidence.

## One-frame CPU timings

These values are CPU wall-clock stages. Each run had one sample, so p50, p95,
and p99 are that same sample; they do not measure GPU execution or scanout.

| Stage | D3D12 | Vulkan |
| --- | ---: | ---: |
| Runtime step | 16.3312 ms | 16.4877 ms |
| Surface acquire | 0.0172 ms | 0.0455 ms |
| Renderer encode | 2.2728 ms | 1.9924 ms |
| Queue submit call | 1.5488 ms | 0.1146 ms |
| Surface present call | 0.2790 ms | 0.0700 ms |
| Step to present call | 20.4702 ms | 18.7295 ms |

No input-to-submit samples were collected. The fixture reported one frame and
about 23–27 ms of observed idle after that frame; this short smoke does not
replace a sustained idle measurement. Raw output is retained at
[`webgpu-example16-smoke-d3d12-windows-2026-12-02.txt`](raw/webgpu-example16-smoke-d3d12-windows-2026-12-02.txt)
and
[`webgpu-example16-smoke-vulkan-windows-2026-12-02.txt`](raw/webgpu-example16-smoke-vulkan-windows-2026-12-02.txt).

## macOS WebGPU packaging follow-up (implementation added; CI pending)

The macOS release packager and native-packaging workflow now have an opt-in
Example 16 path that bundles Odin's pinned `libwgpu_native.dylib`, removes the
SDK-only rpath, validates the bundle-relative dependency, and smoke-checks
adapter selection plus at least one presented frame. This path has not run on
hosted macOS yet and is not counted as platform validation. The earlier
macOS packaging job built `01_hello`, which is an SDL_GPU consumer.
The complete platform-independent macOS package test suite passes on Windows,
but it does not execute the Darwin linker, Mach-O relocation, codesigning, or
Metal first-present smoke.

## Remaining desktop-acceptance evidence

- Physical Windows mixed-DPI monitor movement. The current scripted DPI test
  changes scale values but does not move the window between physical monitors.
- A clean-machine Windows package/install run, including installation or
  documentation of the declared VC++ runtime prerequisite.
- Physical macOS and Linux sessions, including Linux window-system coverage.
- Hosted macOS Example 16 package/first-present job result, followed by physical
  macOS and Linux WebGPU package launch checks.
- OS/driver-initiated device loss and recovery. Synthetic callback and
  harness-induced D3D12 removal results are recorded separately and do not
  satisfy this item.
- Sustained Scratchpad/Punks dogfooding and production-workload parity evidence.

This checkpoint adds Windows package/launch and bring-up evidence. Phase 4
remains in progress, Phase 5 SDL_GPU removal remains not started, and
browser-host acceptance remains in progress.
