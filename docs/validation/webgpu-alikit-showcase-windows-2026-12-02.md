# AliKit WebGPU showcase — Windows, 2026-12-02

## Scope

Example 19 is one AliKit application composition with separate host entry points:
the browser `js_wasm32` entry uses `ui.run`, and the native SDL3 entry uses
`ui/webgpu.run`. Both route through Alicorn's shared WebGPU renderer. The native
entry wraps the common content in its application-owned root and describes the
modal through `ui/webgpu.run`'s separate overlay callback, as required by the
native host contract. The application uses the locked AliKit `segmented`,
`radio_group`, `progress`, `notices`, and `dialog` packages.

## Build and launch evidence

- Toolchain: Odin `dev-2026-11-nightly:08539cd` at `C:\odin\odin.exe`.
- AliKit source: revision
  `58e8e0166d8e3f2fc414326ca7fc92c362cfb033`, matching the repository lock.
- Native build: `tools/run_example.ps1 -Example 19_browser_alikit_showcase
  -Odin C:\odin\odin.exe -AppArgs @('--smoke')` built and launched the native
  WebGPU entry successfully. The wgpu-native device callback succeeded and
  selected the NVIDIA GeForce RTX 2080 SUPER Vulkan adapter. The bounded smoke
  exited with code 0 after a presented frame. This is local Windows Vulkan
  startup/presentation evidence, not sustained interaction or performance
  evidence.
- `tools/build_examples.ps1 -Odin C:\odin\odin.exe` built the full numbered
  native example set, including Example 19 through its WebGPU entry.
- On the native window, selecting Spectrum updated the selected-view text;
  clicking Review export settings opened the modal, and Cancel dismissed it
  with the application reporting `Export cancelled.`
- Native executable: `out\examples\19_browser_alikit_showcase.exe`; final size
  and SHA-256 are recorded in the artifact summary below.
- Browser build: `examples\19_browser_alikit_showcase\build.ps1 -Odin
  C:\odin\odin.exe` passed for `js_wasm32`, linked with the SDK's
  `bin\wasm-ld.exe`, staged the Odin WebGPU JS, demand scheduler, accessibility
  projection, and WebGPU host, and patched all eight one-shot promise callback
  chains.
- Browser artifact: `examples\19_browser_alikit_showcase\out\web\app.wasm`; final
  size and SHA-256 are recorded in the artifact summary below.
- Direct Windows suites passed: `host/web` (15 tests), `renderer/webgpu` (10
  tests), and `runtime` (626 tests).
- The runtime test process logged one 215-byte tracked allocation warning from
  the builder-stream test; all 626 tests still passed.
- `tools/check_web_ui_package.ps1 -Odin C:\odin\odin.exe` passed.
- `node --check tools/webgpu_alikit_smoke.js`, PowerShell parsing for the
  modified PowerShell scripts, and `git diff --check` passed.

### Final local artifacts

- `out\examples\19_browser_alikit_showcase.exe`: 8,893,952 bytes, SHA-256
  `B8CE6467E6E09B6F1A0ACB164A077C26D9A7C5B700A1D80C83ACEC65B1149E76`.
- `examples\19_browser_alikit_showcase\out\web\app.wasm`: 6,114,336 bytes,
  SHA-256 `97CDCB85533AD009CB9A282F9D6B11CC95FE6997DB43E7F0C22ECBF7095703D4`.

## Validation boundary

`tools/test.ps1 -Odin C:\odin\odin.exe` passed the AccessKit ABI contract,
binding tests, and synthetic consumer smoke, then failed in the pinned
AccessKit Windows UIA example with `Accessible Button missing`. Alicorn's own
broad suites were not reached by that command. This is a dependency UIA failure;
it was not weakened or bypassed.

The PowerShell build/launch scripts were parsed and exercised on Windows. No
`sh` or `bash` executable was available here, so the updated Unix runner paths
were not executed locally.

The native smoke proves a real local WebGPU device and a completed first
presentation on Vulkan. It does not establish native D3D12 parity for Example
19, macOS/Linux native launch, clean-machine package installation, or sustained
AliKit interaction. The Example 19 Chromium Playwright workflow is configured
in `.github/workflows/webgpu-browser.yml`, but has not run for this unpushed
branch. No local browser interaction, screen-reader, physical IME, or
assistive-technology result is claimed.

## Browser build boundary

The pinned AliKit test files lack a `js` exclusion and import native-only
`core:testing`, which reaches `core:os` on `js_wasm32`. The browser builder
stages only implementation `.odin` files for the five directly used packages
and their two transitive packages (`selection` and `theme_contract`), after
validating the lock revision. Native builds compile against the complete
locked AliKit checkout.
