# Odin `dev-2026-12` migration validation

Date: 2026-12-02. Migration of Alicorn's supported compiler baseline to the
official [Odin `dev-2026-12` release](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12),
tag commit `709b1cf510c95f4890976aae2f57e06e2efde230`.

## Pin changes

- Windows CI selects the official `dev-2026-12` release through
  `laytan/setup-odin@v2`.
- The macOS arm64 bootstrap verifies SHA-256
  `bb143e9cfcab34212fe431d40d8b728d75e6d1fd6491d7c0fa91cf97e07ec1fe` and
  compiler version `dev-2026-12-nightly:709b1cf`. Intel macOS builds source
  commit `709b1cf`; the release has no Intel macOS archive.
- The Linux x64 bootstrap verifies SHA-256
  `ba6a84b22abf05827792352b859a573ddca5c25c7fd1743ca9194609b11fec01` and the
  same compiler version.
- WebGPU workflow cache keys and current developer/getting-started toolchain
  guidance now use the December release. Historical validation and benchmark
  records retain the compiler versions they actually used.

## Compatibility adjustment

Odin `dev-2026-12` errors when `odin test` targets a package without an active
`@(test)` procedure. On Unix, `host/sdl3/window_frame` and
`host/sdl3/file_drag` contain only Windows-specific tests, so `tools/test.sh`
now uses `odin check` for those two packages on macOS/Linux. Windows still runs
their platform tests. The construction benchmark's compatibility adapter now
recognizes the November 2026 `core:image.Image.pixels` API change in later
development compiler versions, including December.

## Validation

Validated on macOS arm64 with the official archive compiler
`dev-2026-12-nightly:709b1cf` and the pinned native dependencies:

- `tools/test.sh --odin /private/tmp/odin-dev-2026-12/odin` — Alicorn and
  AccessKit test packages passed, including the new accessibility and AliKit
  coverage. The script then stopped at the native menu-rebind contract because
  SDL reported that this session has no video displays.
- `tools/test_restoration.sh /private/tmp/odin-dev-2026-12/odin` — PASS when run
  separately.
- `odin check tests/fixtures/web_ui_package -no-entry-point
  -collection:alicorn=. -target:js_wasm32` — PASS (type-check only).
- `odin build benchmarks -collection:alicorn=.` — PASS.
- `tools/build_examples.sh --odin /private/tmp/odin-dev-2026-12/odin` — PASS
  for all examples, including the WebGPU and browser examples.
- `sh -n` on the changed shell scripts and `python3 -m py_compile
  tools/bench_construction.py` — PASS.

The complete `tools/check.sh` could not finish locally because this Odin macOS
archive does not include `wasm-ld`, and no WASM linker is installed on `PATH`.
The browser fixture type-check and example builds passed; the hosted Chromium
run below supplies the final WASM link and browser evidence. The compiler
emitted existing large-stack and unused `WGPU_SHARED` warnings during native
builds; they did not fail the checks.

## Hosted CI for `61d88e3`

All runs are complete. The applicable compiler-validation workflows passed:

- [Windows foundation and D3D12](https://github.com/Carnival-Science/Alicorn/actions/runs/46918009367):
  all three jobs passed.
- [Native packaging](https://github.com/Carnival-Science/Alicorn/actions/runs/46918009330):
  Windows and macOS jobs passed.
- [Linux WebGPU and Vulkan](https://github.com/Carnival-Science/Alicorn/actions/runs/46918009368):
  all three jobs passed.
- [Chromium WebGPU](https://github.com/Carnival-Science/Alicorn/actions/runs/46918009261):
  browser WASM build and headless readback passed.
- [Icon reproducibility](https://github.com/Carnival-Science/Alicorn/actions/runs/46918009283):
  regeneration checks passed.
- [macOS foundation](https://github.com/Carnival-Science/Alicorn/actions/runs/46918009177):
  the foundation/Metal headless job passed; the separate issue #248 Metal
  effects job was cancelled.
- [macOS WebGPU](https://github.com/Carnival-Science/Alicorn/actions/runs/46918009245):
  its job was cancelled.

The cancelled jobs provide no evidence of a compiler regression. Their cause
was not available in the run summaries, so no reason is inferred. The migration
is GO: Windows, Linux, browser, packaging, and the main macOS foundation/Metal
path passed; only the separately cancelled macOS effects and WebGPU jobs lack
their own completed result.
