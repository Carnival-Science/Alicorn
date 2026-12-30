# wgpu-native distribution contract validation (issue #292)

Date: 2026-12-30. Branch `feat/issue-292-distribution-contract` based on
`origin/master` `7e9e07c5` (includes the merged distribution investigation).
Windows host: Windows 10 19045, NVIDIA RTX 2080 SUPER, Odin
`dev-2026-11-nightly:08539cd` at `C:\odin\odin.exe` for the main checks; the
consumer checks that require Odin `dev-2026-12` used the verified
`dev-2026-12-nightly:709b1cf` installation.

## Acceptance summary

| Criterion | Result | Evidence |
| --- | --- | --- |
| Existing build commands unchanged | PASS | `tools/build.ps1 examples/16_native_webgpu_ui -WebGPU`, `tools/build_examples.ps1` (all examples), `tools/run.ps1`/`build.ps1`/`test.ps1` paths use the resolver with no command changes; `tools/test_build_config.py` PASS for both renderers. |
| No Rust/Cargo/LLVM for application developers | PASS | Application path resolves from `dependencies/wgpu-native-dist.json` using git/curl/unzip, SHA-256, POSIX awk or PowerShell JSON; only `tools/build_wgpu_native.*` and the distribution workflow use Rust/Cargo/libclang. |
| Integrity | PASS | Checked-in manifest pins each archive and binary SHA-256; fresh release download verified all 6 archives, binary hashes inside them, all 4 required notices and 25 `SHA256SUMS.txt` entries. Bootstrap failure on mismatch is fail-closed. |
| Reproducibility | PASS | Manifest records source revision `6aed50955d934ac36049ba8d002034841633ae02`, exact patch files and hashes, Rust `1.91.1`, per-platform libclang SHA-256, build flags/source scripts and build instructions in `dependencies/webgpu-toolchain.md`; the Windows baseline/CI binaries matched the earlier recorded CI hashes (`d02efe02…`, Linux `8997d10f…`). |
| Licensing | PASS | Every overlay package and distributed application carries `LICENSE-APACHE.txt`, `LICENSE-MIT.txt`, `wgpu-native-THIRD-PARTY-NOTICES.md` (1.4 MB self-contained bundle with all 135 crate license texts) and `wgpu-native-notices.json`; package manifests hash all four notices. |
| Platform support | PASS (hosted build/package verification; physical-GPU regression on Windows only) | CI built and packaged all 6 variant/platform combinations: Windows x86_64, Linux x86_64-gnu and macOS aarch64. Windows passed real-GPU regressions; Linux/macOS hosted jobs verified build, package, notices, archive and binary hashes. No physical macOS/Linux GPU regression was run in this record. |
| Recovery | PASS | Device-loss regression loop against the freshly downloaded released Windows overlay binary: 10/10 losses recovered on D3D12 and on Vulkan, 10 lifetime reports, 0 leaked counters each. |
| Offline use | PASS | With `.deps/wgpu-native` populated, vendor removal + `ALICORN_OFFLINE=1` rebuilt example 16 and passed its smoke; empty cache with `ALICORN_OFFLINE=1` failed with an actionable error. Shell resolver tested identically on the released Linux archive. |
| Upstream migration | PASS | Hypothetical official manifest entry (`official.capabilities` both true, pinned archive/binary) selected `official`, reported zero applied patches, installed/verified and built/smoked example 16 unchanged; restoring the manifest reinstalled the overlay. |
| Deterministic resolution | PASS | Selection reads only the checked-in manifest; no GitHub API/release listing. Missing/pending pins fail; `tools/test_wgpu_native_distribution.py` covers the capability gate and generator update rules. |
| Explicit provenance | PASS | `--print-config` and packaging emit supplier, variant, release, source revision, patch list and binary SHA (sample below). |
| MemoryUsage capability | PASS | The preferred `memory-hints` overlay variant applies PR #650 + PR #619 and advertises `memory-usage`; the baseline variant remains available. The host's default allocator policy is unchanged (separate reviewable commit). |

## Manifest schema (final)

`dependencies/wgpu-native-dist.json` (`schemaVersion: 1`):

- `upstream`: repository, tag `v29.0.1.1`, revision
  `6aed50955d934ac36049ba8d002034841633ae02`.
- `release`: `wgpu-native-overlay-v1`; `repository` and `buildInstructions`.
- `resolution`: `preference: official-when-capable`,
  `requiredCapabilities: ["device-loss-650", "memory-usage"]`,
  `preferredVariant: memory-hints`, `manifestOverrideEnv`.
- `official`: tag, capability booleans (`device-loss-650: false`,
  `memory-usage: false`), `noticeSource`, and `platforms` for
  `windows-x86_64`, `linux-x86_64-gnu`, `macos-aarch64` with asset, URL, archive
  SHA, binary path/SHA, source revision, empty patches and notices.
- `variants`:
  - `baseline`: #650 patch list, capabilities `{device-loss-650: true,
    memory-usage: false}`;
  - `memory-hints`: #650 + #619 patch list, capabilities both true;
  - each variant has `platforms` entries with `status: published`, asset,
    GitHub Release URL, `archiveSha256`, `binary`, `binarySha256`,
    `sourceRevision`, `patches[]`, `toolchain {rust, rustc, libclangSha256}`,
    `buildFlags`, `reproducibility`, and `licenses[]` references.

## Publication

Release: <https://github.com/Carnival-Science/Alicorn/releases/tag/wgpu-native-overlay-v1>
(tag `wgpu-native-overlay-v1`, not marked latest so the application release
stream is untouched). Built by workflow run `52690999463` from commit
`e9aff453`; release manifest regeneration/publication by workflow run
`52692662725` (`workflow_dispatch`, `release_only`, `publish_release`).

| Variant | Platform | Archive SHA-256 | Binary SHA-256 |
| --- | --- | --- | --- |
| baseline | windows-x86_64 | `be9d69fadd72186b54615336e33fd08772362ac01a0ce2a6e4ef11e7a47eed46` | `d02efe02045a936085c8a21491597d2eaf20c37f096586dfde4b6c29257c9221` |
| baseline | linux-x86_64-gnu | `5266cc7692a8f4d29e30ecfcb3b37d56886d0c6704d32db9d486da05fe70e093` | `8997d10f1d8cfb71e071d89c7bc7eba5185076479ade9fca63cedb0a877e08b7` |
| baseline | macos-aarch64 | `2620448cc05ab7762ad890e7390ce09aa1b11e094fa9de6b7dbb40c62718f464` | `45a60fea53a8da25741b27c5fe8f56ca123d46ffb92cba317aa5cdcc729b2df2` |
| memory-hints | windows-x86_64 | `a612ba333e0c860a4255726cbcae353667deee921a365f2fa7c592ef6bb715ec` | `7b1d68a0c0908411ee5d852d4eebc766c55354b97a8f9a8b0486896edfdb02c5` |
| memory-hints | linux-x86_64-gnu | `421adad1e20359f3dee700ffb1906078807eb50781f4630315d4157f7c23eaf7` | `a779bcb87a6e2b59205d2849c5040095602e0e0febfd2cd3d9e941a494f156e8` |
| memory-hints | macos-aarch64 | `2cd1be4e0e71684a38b26c9fee7722c87c9ad782bb39fb7078bd7a8856cea9ac` | `b0266d9a2945d645cf70aaa8fee79e410f6f6ef8af590420160de013cab13146` |

Release assets: 6 archives, 6 `.zip.sha256` sidecars, 6 standalone
`THIRD-PARTY-NOTICES.md`, 6 standalone `notices.json`, `SHA256SUMS.txt`
(25 files verified) and `wgpu-native-dist.json` (copied to the checked-in
manifest). macOS was attempted in the same push and an earlier dispatch; both
macOS jobs completed successfully on hosted runners (the earlier dispatch was
cancelled while macOS was queued, and the completed push artifacts were
published through the workflow's `release_only` path). The macOS artifact is
therefore published and checksum-verified; physical-GPU runtime validation on
macOS remains a separate platform gate.

## Provenance sample

`tools/build.ps1 -PrintConfig -WebGPU` (same structure from
`tools/build.sh --print-config --webgpu`):

```json
"wgpuNative": {
  "supplier": "alicorn-overlay",
  "variant": "memory-hints",
  "release": "wgpu-native-overlay-v1",
  "upstreamTag": "v29.0.1.1",
  "sourceRevision": "6aed50955d934ac36049ba8d002034841633ae02",
  "patches": [
    {"file": "wgpu-native-v29.0.1.1-upstream-650.patch", "sha256": "f35a15407fb7cbe8aa405e536dae3ae1efe7c0411bc51def742beb76bdf18ca2"},
    {"file": "wgpu-native-v29.0.1.1-memory-hints.patch", "sha256": "ee666a1aa04bfc32d9d640a1ecfd95dc06546686df8117f6f78289e4a88ee5f7"}
  ],
  "binary": "lib/wgpu_native.dll",
  "binarySha256": "7b1d68a0c0908411ee5d852d4eebc766c55354b97a8f9a8b0486896edfdb02c5",
  "archive": {
    "url": "https://github.com/Carnival-Science/Alicorn/releases/download/wgpu-native-overlay-v1/wgpu-native-alicorn-v29.0.1.1-memory-hints-windows-x86_64.zip",
    "sha256": "a612ba333e0c860a4255726cbcae353667deee921a365f2fa7c592ef6bb715ec"
  },
  "licenses": [
    "licenses/LICENSE-APACHE.txt", "licenses/LICENSE-MIT.txt",
    "licenses/THIRD-PARTY-NOTICES.md", "licenses/notices.json"
  ]
}
```

Migration rehearsal (`ALICORN_WGPU_NATIVE_MANIFEST` pointing at the hypothetical
official manifest) produced:

```text
rehearsal_config supplier=official patches=0 binary=7b1d68a0...02c5
sidecar supplier=official variant=official patches=0
```

Packaging (`build_native_release.ps1 -WebGPU -SDLLinkage Shared` for Example
16) recorded the same supplier/variant/release/patches/binary SHA and four
complete notices in `alicorn-package.json`, and passed its empty-directory
launch smoke.

## Verification commands and results

1. **Fresh bootstrap install** — removed
   `C:\odin\vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release` and
   `.deps/wgpu-native`, then ran `tools/build.ps1 examples/16_native_webgpu_ui -WebGPU`.
   It downloaded the release archive to
   `.deps/wgpu-native/overlay-memory-hints/windows-x86_64/a612ba…`, verified
   archive and binary, staged `wgpu_native.dll` (`7b1d68…02c5`), and the
   fixture's `--smoke --backend=d3d12` run selected the RTX 2080 SUPER and
   exited 0. `tools/build_examples.ps1` built every example.
2. **Distribution regression** —
   `tools/validate_webgpu_device_loss_loop.ps1 -Losses 10 -WgpuNativeDll <fresh release package>/lib/wgpu_native.dll`
   passed on D3D12 and Vulkan (`recovered=10/10`, 10 lifetime reports, 0 leaked
   counters). The wider `tools/validate_wgpu_distribution.ps1` passed package
   checksum verification (272 files), both device-loss loops and the full
   descriptor stress matrix (D3D12 + Vulkan, capacity default/two instances/
   negative control) against the same binary. Its final memory-probe step
   reported 0 private MiB on this run (the known slow Windows GPU counter
   behaviour recorded in the distribution research record), so that optional
   probe is not claimed as passed here.
3. **Offline rebuild** — removed the vendor library, kept
   `.deps/wgpu-native`, set `ALICORN_OFFLINE=1`, and rebuilt example 16 plus its
   smoke: PASS. With both vendor and cache removed, the same command failed
   explicitly with `ALICORN_OFFLINE=1 forbids network access`. The POSIX shell
   resolver was exercised the same way against the released Linux archive
   through Git Bash: cache install, offline reinstall and offline-miss
   rejection all passed.
4. **Upstream migration rehearsal** — repeated in the Provenance sample above;
   example 16 built and smoked unchanged after the manifest selected the
   hypothetical official entry, then normal resolution restored the overlay.
5. **Suites** — full `tools/test.ps1 -Odin C:\odin\odin.exe`: PASS (includes
   build-contract WebGPU build/run, distribution contract tests, foundation,
   Kit, native and WebGPU device-loss tests). `tools/validate_capture.ps1`:
   PASS, 0 of 243,000 pixels differ. `tools/package.ps1 examples/01_hello -SmokeTest`
   and `tools/build_native_release.ps1 -WebGPU -SDLLinkage Shared` (Example 16):
   PASS. `tools/test_package_windows.ps1` passed the wgpu/static/default-smoke
   stages but its later synthetic-`SystemRoot` stage hit the pre-existing
   PowerShell 5.1 `Get-FileHash`/CNG initialization failure
   (`Provider DLL failed to initialize correctly`) in this local environment.

## #337 integration (experimental/webgpu-default)

After the distribution contract was verified on the master line, commit
`af009d1e` (containing master `7e9e07c5` plus the contract series) was merged
into `experimental/webgpu-default`. Conflicts in `tools/build_config.*`,
`tools/app_tools.*`, `tools/build_examples.ps1`,
`tools/build_native_release.*`, `tools/validate_webgpu_device_loss_loop.ps1`
and the build/consumer/migration docs were resolved by keeping the #337
WebGPU-default renderer selection and the distribution resolver/provenance/
complete-notice integration together; `tools/package.ps1` was also switched
from its old hard-coded official DLL hash to the resolver. `#337` was not
merged to master.

Verification on the integrated branch (Windows x64, real RTX 2080 SUPER;
Odin `dev-2026-12-nightly:709b1cf` for Scratchpad, `C:\odin` for the repository
suites):

| Check | Result |
| --- | --- |
| `tools/test.ps1` full suite | PASS (build-contract, distribution manifest/generator tests, foundation, Kit, native, device-loss and WASM compile checks) |
| `tools/build_examples.ps1` (default WebGPU) | PASS, all examples built; `out/examples/wgpu_native.dll` = dashed release binary `7b1d68…02c5` |
| Example `01_hello` run through default WebGPU | PASS (idle-validation exit 0, D3D12 RTX 2080 SUPER) |
| `tools/validate_capture.ps1` | PASS, 0 of 243,000 pixels differ |
| `tools/validate_webgpu_device_loss_loop.ps1 -Losses 10` | PASS, 10/10 recovered, 10 lifetime reports, 0 leaked counters |
| `tools/package.ps1 examples/01_hello -SmokeTest` | PASS; package carries `wgpu_native.dll` `7b1d68…02c5` plus all four wgpu-native notices and overlay provenance |
| `kit/tools/validate_external_consumer.ps1` | PASS for package-import and source-copy consumers on the default WebGPU host with the distributed binary |
| Scratchpad (`origin/main` `5438b83`, lock Alicorn `4cc0fcd`, temporary copy) | Build PASS unchanged via `--alicorn-root`; staged `wgpu_native.dll` = `7b1d68…02c5`; session `smoke` PASS clean and recovery legs (`publication_rendered`, `wake_observed`, `ordered_shutdown`, `session_restore` all true). `test`: Go/type/bridge stages passed; frontend 330 tests reproduced only the documented pre-existing failure `main.test_deleting_the_focused_workspace_row_moves_focus_to_its_folder` (`notes/one.md should be listed`). |

Consumer checks therefore ran against the exact distributed binary published in
`wgpu-native-overlay-v1` (overlay `memory-hints` variant, Windows binary SHA-256
`7b1d68a0c0908411ee5d852d4eebc766c55354b97a8f9a8b0486896edfdb02c5`).
