# WebGPU migration branch integration — Windows, 2026-12-03

## Candidate and integration

- Migration branch: `codex/webgpu-migration-continue`.
- Latest `origin/master` integrated: `5934eaae0831f5900e5683bff3aeb909b6a33665`.
- Prior migration checkpoint: `140a5a2a73846daae8d0da21dcc4de5e4dd8ca7b`;
  the branch also contained local Punks validation record commit
  `56426dce7502ff19f374f745be595da6a9b17e1d` before this merge.
- Compiler available locally: Odin `dev-2026-11-nightly:08539cd`
  (`C:\odin\odin.exe`), older than the repository's current `dev-2026-12`
  CI pin.

The merge applied cleanly except for `tools/package_app.ps1`. Its resolution
preserves both the new consumer-distribution revision discovery (Git checkout
or `CONSUMER-DISTRIBUTION.json`) and the migration branch's WebGPU linkage,
license, and provenance manifest. No default branch was changed.

## Integration fix

The merged identity work added two runtime test files without a `js` build
exclusion. Odin `dev-2026-11-nightly:08539cd` includes `*_test.odin` files in a
normal `js_wasm32` build, which pulled native-only `core:testing` and
`core:os` into the browser package. Both
`runtime/identity_duplicate_diagnostic_test.odin` and
`runtime/identity_memo_test.odin` now use the existing `#+build !js` convention.
They remain part of native runtime tests and are omitted only from browser
builds.

## Validation

- `tools/check_web_ui_package.ps1 -Odin C:\odin\odin.exe` — passed after the
  build-tag fix; produced `out/web_ui_package.wasm`.
- `odin check renderer/webgpu -no-entry-point` — passed.
- `tools/build_examples.ps1 -Odin C:\odin\odin.exe` — all numbered native
  examples built, including the WebGPU and AliKit consumers.
- `tools/build_consumer.ps1 -App examples/01_hello -Odin C:\odin\odin.exe`
  — passed; built an external consumer executable and staged `SDL3.dll`.
- `python tools/test_consumer_distribution.py` — 3 tests passed. The first
  Windows run exposed that the temporary Git fixture inherited system
  `core.autocrlf=true` and Python text writes translated expected LF bytes.
  The fixture now uses explicit byte writes and sets `core.autocrlf=false` in
  its temporary repository.
- Full `tools/test.ps1` suite — passed with exit code 0 using a temporary copy
  that adds `-SkipNativeExample` only to the external AccessKit check. AccessKit
  C ABI verification, binding tests, and external-consumer build still ran. The
  omitted AccessKit Windows sample's interactive UIA smoke is separately
  blocked in this environment by its intermittent foreground-window selection
  issue (`Accessible Button missing`). All Alicorn stages in the suite ran,
  including runtime (636 tests), native SDL_GPU (185 tests), UI (66 tests),
  control gallery (21 tests), restoration, and native text-input/menu contracts.
  The script reported the native menu-rebind contract as not applicable on this
  platform.
- The compiler emitted allocator warnings in existing diagnostics/runtime
  tests and large-stack warnings in native test fixtures; test processes still
  reported success. This run does not establish a leak-free test suite.
- No physical GPU or browser interaction test was performed in this integration
  run. The Windows D3D12/Vulkan and browser evidence in earlier dated records
  applies to their recorded candidates; hosted checks for this merged candidate
  are still required.

## Gate assessment

The current source merge is locally regression-tested, and the local browser
package boundary now builds with the available nightly. This is not a phase
completion: SDL_GPU remains the default renderer; the browser/desktop parity,
physical-platform, device-loss, and Punks visible-smoke gates remain open. The
local compiler is older than the supported CI pin, so hosted results on the
current `dev-2026-12` toolchain are the next integration check.

## Latest master refresh and pinned consumer smoke (2026-12-03)

The previous section records the first integration at `5934eaa` and is
historical. Alicorn `master` later advanced by 19 commits through
`8d5221d1800c44cfab9dccb7cc22b9cc7e46a168`, including runtime retention and
semantic-sync work, AccessKit distribution changes, consumer onboarding, and
new validation records. They were merged into the migration branch as
`a601ef4dc5a9f216b0d21dcde93954dec6ebbe4c`. Three packaging conflicts were
resolved by retaining both the migration's WebGPU manifest/linkage logic and
master's newer AccessKit extraction/provenance handling. The deterministic
consumer archive fixture keeps byte-exact writes while covering the newly
included authoring skill and example files.

Validation on the merged tree:

- `python -m unittest tools.test_consumer_distribution tools.test_package_macos`
  — 31 tests passed. The sandbox denied Python's private Windows tempfile ACL,
  so this focused run used normal test-process permissions after sandboxed
  attempts failed during temporary-directory setup.
- `tools/test.ps1 -Odin out/odin-dev-2026-12/sdk/dist/odin.exe` — passed with
  exit code 0. The run used pinned Odin `dev-2026-12-nightly:709b1cf`, verified
  the AccessKit C ABI and external consumer, and completed all Alicorn
  test/build stages, including the 642-test runtime suite and native host/UI
  tests. Existing compiler stack-size and test-allocation warnings were
  reported; they did not fail the suite.
- Punks built against merged Alicorn with the pinned compiler, passed the
  no-audio Vulkan and explicit D3D12 listing smokes, then passed a live Windows
  visual check of waveform rendering, seeking, and play/pause on Vulkan on the
  RTX 2080 SUPER. D3D12 visual rendering, audible output, folder switching,
  resize, and idle shutdown remain unverified; details are in the
  [Punks Windows follow-up](../../validation/punks-webgpu-consumer-windows-2026-12-03.md).
- All five hosted workflows passed on merged candidate `da334ba` (2026-12-03):
  Windows and macOS foundation, native packaging, browser Chromium feasibility,
  and icon reproducibility. See the
  [workflow record](webgpu-ci-merged-candidate-2026-12-03.md).

Phase 4 remains in progress and Phase 5 has not started. Physical macOS/Linux,
audible Punks output, and clean-machine acceptance remain open.
