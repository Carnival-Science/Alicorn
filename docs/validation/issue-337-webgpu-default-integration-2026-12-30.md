# WebGPU-default final integration and merge (issue #337)

Date: 2026-12-30. Branch `experimental/webgpu-default`, merged to `master` through
[PR #337](https://github.com/Carnival-Science/Alicorn/pull/337). Workstation:
Windows 10 19045, NVIDIA RTX 2080 SUPER, Odin `C:\odin\odin.exe`.

This slice resolves the three failures founder-verified against the branch head
`def7d161` (CI run `52696176420`):

1. Native packaging Windows job `163084408982`: the static-wgpu package audit
   hard-coded two wgpu-native notices, while the pinned overlay package declares
   and ships four (`LICENSE-APACHE`, `LICENSE-MIT`, `THIRD-PARTY-NOTICES`,
   `notices.json`).
2. Native packaging macOS job `163084409451`: the same hard-coded two-notice
   assertion rejected the same four-notice overlay package.
3. Foundation macOS job `163084409164` (run `52696176473`): the published
   overlay-v1 `libwgpu_native.dylib` had its build-tree path as `LC_ID_DYLIB`
   (`/Users/runner/work/Alicorn/Alicorn/out/wgpu-native-dist/target-650-memory-hints-aarch64-apple-darwin/aarch64-apple-darwin/release/deps/libwgpu_native.dylib`),
   so executables linked against that absolute path and failed to load outside
   the original CI build directory.

## macOS dylib relocatability

Overlay-v1 Mach-O inspection showed both variants had the absolute build-tree
path in `LC_ID_DYLIB`, with no `LC_RPATH` load command and only system
dependencies (`/usr/lib/libSystem.B.dylib`, Metal/CoreFoundation/Foundation
frameworks).

Fix:

- `tools/wgpu_native_macos.sh` defines the relocatability contract:
  - install name must be `@rpath/libwgpu_native.dylib`;
  - `LC_RPATH` entries must be `@loader_path`/`@executable_path` or
    `/usr/lib`/`/System/Library` paths — anything else fails fast, mirroring the
    packaged-executable guard;
  - non-system, non-`@rpath`/`@loader_path`/`@executable_path` dependencies fail
    fast;
  - normalization runs `install_name_tool -id @rpath/libwgpu_native.dylib`,
    removes any `LC_RPATH` under the build root, audits, and re-signs ad-hoc with
    `codesign --force --sign - --timestamp=none` because `install_name_tool`
    invalidates the linker's signature on Apple Silicon.
- `tools/build_wgpu_native.sh` normalizes each macOS build before hashing,
  audits the copied package dylib, and pins the normalized binary.
- `tools/setup_macos_wgpu_native.sh` audits the installed dylib before any
  consumer links it.
- `.github/workflows/wgpu-native-distribution.yml` runs an explicit
  "Verify macOS dylib relocatability" step (`alicorn_wgpu_macos_dylib_audit` and
  `otool -l` install-name/rpath inspection) before archiving.

Because overlay-v1 artifacts are immutable historical release assets, overlay
v2 was published as a new GitHub Release (`wgpu-native-overlay-v2`) through the
existing distribution workflow, preserving the overlay-v1 release unchanged.
`dependencies/wgpu-native-dist.json` and `tools/wgpu_native_manifest.py` now pin
v2 for all six variant/platform archives.

### Overlay v2 publication and artifact inspection

Release `wgpu-native-overlay-v2` published by workflow run `53019451882`
(artifacts built by run `53017767861`); all 26 overlay-v1 assets remain
unchanged. Both macOS dylibs inspected with a Mach-O parser:

- `LC_ID_DYLIB @rpath/libwgpu_native.dylib` for baseline and memory-hints
- no `LC_RPATH` load commands
- only `/usr/lib/*` and `/System/Library/*` dependencies

Pinned v2 hashes (from the release `wgpu-native-dist.json`):

| Variant | Platform | Archive SHA-256 | Binary SHA-256 |
| --- | --- | --- | --- |
| baseline | windows-x86_64 | `7c08003e07650092e2fe2ea2356ba1c797457dfc88af99e28c306810cd82b956` | `d02efe02045a936085c8a21491597d2eaf20c37f096586dfde4b6c29257c9221` |
| baseline | linux-x86_64-gnu | `680d18d19d7ca2a0db43659c07f5d411853a9f96d78e16aa61a3e8b763c7014b` | `8997d10f1d8cfb71e071d89c7bc7eba5185076479ade9fca63cedb0a877e08b7` |
| baseline | macos-aarch64 | `870e813ab80bd82208fa4e8fbd406e4e85c9ff2c11272b7b85823679867fdc3d` | `7efad650120ea776b3f422197a0a43da92f121fde436a7ebfeea36116e932046` |
| memory-hints | windows-x86_64 | `92431b71b81768bab98da9fa01ca8699606dc522fbc81947895dcfd33568aad3` | `7b1d68a0c0908411ee5d852d4eebc766c55354b97a8f9a8b0486896edfdb02c5` |
| memory-hints | linux-x86_64-gnu | `a69b96078ef8ce104e9d79cef4596c3ae154409462a9804005ebc69e53309d66` | `a779bcb87a6e2b59205d2849c5040095602e0e0febfd2cd3d9e941a494f156e8` |
| memory-hints | macos-aarch64 | `63dc63f4dfc96f11b87ed9849d7e1f15ee467a0d658402df8d76978bdb367d7c` | `4fbf0504c7ad68f5714de92cd09c433d773303f4d75fc4f8b11e58835189179f` |

The Windows binary hashes are unchanged from v1 (reproducible); macOS binaries
carry the relocated install name and new hashes.

## Manifest-driven package license audits

New `tools/wgpu_native_license_audit.py` replaces the hard-coded two-notice
checks in both native-packaging jobs. It reads
`dependencies/wgpu-native-dist.json` (or `ALICORN_WGPU_NATIVE_MANIFEST`), applies
the same `official-when-capable` capability gate as the build resolvers, selects
the platform entry for the selected supplier/variant, and derives the expected
packaged notice names from that entry's `licenses[]` references
(`licenses/LICENSE-APACHE.txt` → `wgpu-native-LICENSE-APACHE.txt`, etc.).

It verifies:

- the package manifest's `supplier` and `variant` match the current manifest
  selection;
- the package's `host.wgpuNative.licenses[]` inventory matches the manifest's
  declared references exactly;
- every referenced notice exists inside the package/bundle base directory and
  its SHA-256 matches the package manifest hash.

The capability gate preserves the official-release validation path: when
`official.capabilities` satisfies `requiredCapabilities` (both capabilities true
in the hypothetical migration manifest), selection returns the official entry and
the audit requires exactly the official two notices. With the published
manifest the gate selects the overlay and the audit requires all four notices.

Both `.github/workflows/native-packaging.yml` jobs now use this audit (Windows
CLI invocation; macOS import inside its provenance step). Regression coverage in
`tools/test_wgpu_native_distribution.py` exercises: overlay four-notice pass,
overlay missing-notice failure, official two-notice pass after the capability
gate flips, overlay four-notice inventory rejected at the official gate, tampered
notice hash failure, UTF-8 BOM package manifest handling, and the macOS
normalize/audit wiring.

## Master merge and conflict resolution

Master advanced to `97203df4` (styling/effects/described canvas) and then
`a041c64d` (panel shadow follows moving panel); both were merged into
`experimental/webgpu-default`. Conflicts:

- `CHANGELOG.md`: kept master's new reduced-transparency/shadow entries and the
  branch's existing device-loss entry; no new slice entry was added.
- `testui/capture/canvas_test.odin` and new `testui/capture/webgpu/motion_test.odin`:
  preserved the branch's default-WebGPU capture architecture. Added
  `capture.Render_WebGPU` so the merged two-renderer `picture` helper compares
  WebGPU explicitly without changing process selection; adapted the merged
  leaving-surface test to the default `capture.draw` API.

## Local verification (Windows)

- Fresh resolver download of overlay-v2 (`dependencies/wgpu-native-dist.json`
  v2 pins, Windows): sidecar records `wicorn-overlay-v2`, memory-hints, archive
  `92431b71...` and binary `7b1d68a0...`; `tools/build.ps1 examples/01_hello`
  PASS.
- Full `tools/test.ps1` (merged branch) PASS; `validate_capture.ps1` PASS with
  new master canvas tests and 0/243000 pixel differences; merged `testui` suite
  PASS under both Odin dev-2026-11 and dev-2026-12 (fixed intentional captured
  assertion error-count bookkeeping for dev-2026-12).
- `tools/package.ps1 examples/01_hello -SmokeTest` PASS; manifest-driven notice
  audit PASS with four overlay notices.
- Example 01/03/16 smokes through default WebGPU PASS; SDL_GPU override
  `test_sdl_gpu_without_wgpu_native.ps1` PASS (builds/smokes without
  wgpu-native; default WebGPU negative control fails as intended).
- Detached Windows load: overlay-v2 Windows archive extracted to a temp path
  outside the repo; example 01 ran from a separate empty working directory with
  that `wgpu_native.dll` ? PASS (exit 0, D3D12 RTX 2080 SUPER).
- Consumer clean-source fixes verified locally (`test_build_config.py` all PASS)
  and in CI: archive ships `wgpu_native_macos.sh` + pinned patch files; Linux and
  macOS consumer jobs allow only the verified `.deps/wgpu-native` cache created
  by the setup scripts before the clean build checks.
- `test_consumer_distribution.py` updated to verify the official Windows pin in
  the distribution manifest rather than helpers that now resolve through it.

## CI matrix on the fixed branch

Branch head `a749f4a3` (PR #337 `pull_request` events unless noted):

| Workflow | Run | Result |
| --- | --- | --- |
| Alicorn foundation (Windows) | `53029911303` | PASS |
| Alicorn foundation (macOS) | `53029911289` | PASS |
| Native packaging | `53029911733` | PASS (Windows + macOS, manifest-driven notice audits) |
| Icon asset reproducibility | `53029911388` | PASS |
| WebGPU feasibility (browser) | `53029911249` | PASS |
| WebGPU feasibility (Linux) | `53029911304` | PASS |
| WebGPU feasibility (macOS arm64) | `53029911264` | PASS |
| Consumer source distribution | `53029911223` | PASS (archive, Linux, Windows, macOS) |
| AliKit components | `53029911301` | PASS |

## Merge to master

`experimental/webgpu-default` merged into `master` with a merge commit after the
branch matrix above passed. Master CI and post-merge local verification are
recorded below from the merge head.

## Remaining founder items

- Physical platform acceptance sessions (macOS, Linux, Windows mixed DPI) and
  clean-machine packaged install/launch.
- Real operating-system/driver device loss on physical hardware.
- Stabilization period with Scratchpad, Punks and representative Kit components
  on the default WebGPU host.
- SDL_GPU removal per the founder's sequence after the gates above.
