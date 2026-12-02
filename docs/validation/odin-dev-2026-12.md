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
The browser fixture type-check and example builds passed; the final WASM link
step remains unverified here. Windows CI and Linux hardware/runtime validation
also remain pending. The compiler emitted existing large-stack and unused
`WGPU_SHARED` warnings during native builds; they did not fail the checks.
