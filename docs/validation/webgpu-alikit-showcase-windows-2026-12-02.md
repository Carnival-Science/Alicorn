# AliKit browser showcase build — Windows, 2026-12-02

## Scope

Example 19 exercises AliKit's `segmented`, `radio_group`, `progress`, `notices`,
and `dialog` packages through Alicorn's ordinary `ui.run` composition. The
application and its state are Odin code; the browser host supplies canvas,
WebGPU, input, the semantic DOM, and demand-driven scheduling.

## Build evidence

- Toolchain: Odin `dev-2026-11-nightly:08539cd` at `C:\odin\odin.exe`.
- AliKit source: revision
  `58e8e0166d8e3f2fc414326ca7fc92c362cfb033`, matching the repository lock.
- Native Windows build: passed and produced
  `out\webgpu-alikit-native.exe` (9,518,080 bytes). The executable was not
  launched in this build-only check.
- `tools/build_examples.ps1 -Odin C:\odin\odin.exe` passed for the full
  numbered native example set, including Example 19.
- Browser build: `examples\19_browser_alikit_showcase\build.ps1` passed,
  linked `js_wasm32` with the SDK's `bin\wasm-ld.exe`, staged the Odin WebGPU
  JS, demand scheduler, accessibility projection, and WebGPU host, and patched
  the eight one-shot promise callback chains.
- WASM artifact: `examples\19_browser_alikit_showcase\out\web\app.wasm`,
  SHA-256 `3D4230F0D071CC661F7D5CED2159C58B053574D14D746B04107A6887CC9F9470`
  for the final local build.
- Focused Windows suites passed: `host/web` (15 tests) and
  `renderer/webgpu` (10 tests).
- `node --check tools/webgpu_alikit_smoke.js`, workflow YAML parsing, and
  `git diff --check` passed.
- The required `tools/test.ps1 -Odin C:\odin\odin.exe` run passed its AccessKit
  ABI checks, binding tests, and synthetic smoke, then stopped in the
  dependency's Windows UIA example at `Accessible Button missing`. Alicorn's
  broad test suites were not reached by that script invocation.

## Build boundary

The pinned AliKit test files are ordinary `.odin` sources without a `js`
exclusion. Including the package checkout directly on `js_wasm32` imports
`core:testing`, which reaches native-only `core:os`. The browser builder stages
only the implementation `.odin` files for the five directly used packages and
their two transitive AliKit packages (`selection` and `theme_contract`). The
source revision is still validated by the lock resolver before staging. Native
builds continue to use the full AliKit checkout.

## Remaining validation

The Playwright browser interaction smoke has been added to
`.github/workflows/webgpu-browser.yml`; it has not run locally because
Playwright is not installed, and the hosted workflow has not run for this
branch. No browser GPU interaction, screen reader, physical device, or AliKit
browser workflow result is claimed here. The browser example's README provides
the manual interaction checklist.
