# Alicorn-maintained wgpu-native distributions (issue #292)

Dated 2026-12-29. Windows 10 19045, RTX 2080 SUPER, driver 32.0.15.9597.
This tests the founder P0: build, publish and validate Alicorn-maintained
wgpu-native binaries from pinned upstream source plus the minimal fixes, instead
of waiting for an upstream release, and measure what one developer must maintain.

## Decision

**GO for the hybrid distribution (official release preferred, Alicorn overlay
only while an official release lacks a required fix). NO-GO for making Alicorn
the permanent default wgpu-native supplier.**

The Windows prototype built from `v29.0.1.1` + upstream `#650`, with complete
notices and checksums, passed the real-GPU repeated device-loss loop (10 losses
on D3D12 and Vulkan), descriptor stress (D3D12 and Vulkan) and memory probes.
The cost is bounded if the overlay is temporary: roughly 0.5 to 1.5 developer
days per upstream bump that needs a patch, plus about half an hour a month of
upstream/security watching. Making Alicorn the permanent binary supplier adds
Rust/crate security-patch ownership for 135 crates on three platforms for no
feature benefit once upstream ships `#650`; that is a NO-GO.

The rule to adopt: **official releases are the default the moment they contain
the required fixes (`#650`, and `#619` when the host adopts memory hints)**.
Until then, an Alicorn-owned, hash-pinned package is a narrow overlay with an
explicit removal condition. It is not a fork of wgpu-native: the source is the
upstream tag plus two small patch files and a Rust toolchain pin.

## What was built

| Input | Pin |
| --- | --- |
| Upstream source | `gfx-rs/wgpu-native` tag `v29.0.1.1`, commit `6aed50955d934ac36049ba8d002034841633ae02` |
| Functional fix | Upstream PR [`#650`](https://github.com/gfx-rs/wgpu-native/pull/650), commit `f80985b` (`src/lib.rs`; PR head `f5a76d8` adds only the changelog line) |
| Patch file | `dependencies/patches/wgpu-native-v29.0.1.1-upstream-650.patch`, SHA-256 `F35A15407FB7CBE8AA405E536DAE3AE1EFE7C0411BC51DEF742BEB76BDF18CA2` (14,111 bytes) |
| Optional memory hints | Upstream PR [`#619`](https://github.com/gfx-rs/wgpu-native/pull/619), `dependencies/patches/wgpu-native-v29.0.1.1-memory-hints.patch`, SHA-256 `EE666A1AA04BFC32D9D640A1ECFD95DC06546686DF8117F6F78289E4A88EE5F7`; enabled with `-MemoryHints` / `--memory-hints` |
| Rust toolchain | `1.91.1` (`rustc 1.91.1 (ed61e7d7e 2025-11-07)`), pinned in `dependencies/wgpu-native/rust-toolchain.toml`; upstream's checkout says `1.93`, the official CD workflow pins `1.91` |
| Bindgen | `bindgen 0.72.1` with LLVM `23.1.5` `libclang.dll` (`SHA-256 609A83110F085C9AA2E53E838A6EDA17A832F17DCFC909E9F17E953E7ECB8AB3`); LLVM archive SHA-256 `B2BE33385DDC86E83511417A060DE927AE8B09D1F3017CC3CDCE5C73CD5029D7` |
| Windows link flag | `rustc link-arg=/Brepro` |

`#650` replaces the older checked-in callback and routing patches
([device-loss record](issue-337-device-loss.md)); the two patch sets do not
combine, so they are not part of this build. The memory-hints patch is optional
and off by default because the host does not request `MemoryUsage` yet.

One finding while pinning `#650`: the PR branch head (`f5a76d8`) is based on a
newer master than `v29.0.1.1`, so taking its whole `src/lib.rs` includes
unrelated changes (for example OpenHarmonyOS `WGPUSurfaceSourceOhosNativeWindow`)
that do not exist in `v29.0.1.1`'s API headers and do not compile. The patch
here is only the functional `#650` commit `f80985b`, which applies cleanly to
`v29.0.1.1` and maps the failure modes in the device-loss record. The build also
keeps `v29.0.1.1`'s `Cargo.lock` (`wgpu-core 29.0.3`); PR `#650`'s branch lock had
moved to `29.0.4`, so no dependency version was bumped. The patch file is pinned
to LF in `.gitattributes` so Windows checkouts verify the same hash. The optional
`#650 + #619` combination was separately compiled against real bindgen (DLL SHA
`B84D6C9E01FB1D3C8F43B00FB6353BD696141D6105401DB6866167479D81A9A8`) to confirm
the flag's header and conversion changes build; the regression package tested
below is the default `#650` build.

### Build and package output (Windows)

`tools/build_wgpu_native.ps1` (and `tools/build_wgpu_native.sh` for Linux/macOS)
checks out the pinned tag, verifies and applies the patch files, runs real
bindgen, builds with `cargo +1.91.1 rustc ... --locked --target
x86_64-pc-windows-msvc --lib -- -C link-arg=/Brepro`, and writes:

- `lib/wgpu_native.dll`, `lib/wgpu_native.dll.lib`, `lib/wgpu_native.lib`
- `include/webgpu/wgpu.h`, `include/webgpu/webgpu.h` (patched header)
- `licenses/LICENSE-APACHE.txt`, `licenses/LICENSE-MIT.txt`,
  `licenses/THIRD-PARTY-NOTICES.md`, `licenses/notices.json`, and
  `licenses/crates/<name>-<version>/...`
- `wgpu-native-meta/build-manifest.json`, `wgpu-native-meta/UPSTREAM.md`,
  `wgpu-native-meta/Cargo.lock`, `wgpu-native-meta/patches/...`
- `SHA256SUMS.txt` covering all 271 payload files

| Artifact | Value |
| --- | --- |
| `wgpu_native.dll` bytes | 9,124,864 |
| `wgpu_native.dll` SHA-256 | `3F6FC4B466CC361E5511A1E76469BC7CF5993F84A37D2C8C9212F0474C886B41` |
| `wgpu_native.dll.lib` SHA-256 | `c9bff140fdfa55535cefe72e67ed049f480da3a95f4f820787735d8c39f56e56` |
| `wgpu_native.lib` SHA-256 | `2d282845e409f62d07dadf1ce2940545e4acf5e45f28cbb855bf685ec6133246` |
| Package files checksummed | 271, all verified by `validate_wgpu_distribution.ps1` |

### Reproducibility

Two consecutive builds from the script (source checkout reset, same pinned
toolchain, same path, `wgpu-native` crate recompiled each time) produced the
same `3F6FC4B4...` DLL. The first two builds before `/Brepro` differed in exactly
20 bytes: the PE timestamp and the debug-directory timestamp / PDB GUID written
by MSVC's linker. Adding `-C link-arg=/Brepro` to the final link made repeated
builds identical. A different source directory still changes embedded source
paths (as recorded for the memory-hints build), so release archives pin the
artifact SHA rather than claiming cross-machine bit identity. The CI workflow
runs `-Reproducible` (two full clean target builds) on Windows to check this on
a clean runner.

### Bindgen / bindings question

The device-loss record could not use `libclang` locally and copied a previous
`bindings.rs` into the build output. That is not a robust release path: any
header change (`#619` adds fields, a future tag moves layouts) can silently
desynchronise the copied bindings from the C header; the `#650`-on-`v29.0.1.1`
header mismatch above is exactly the kind of error real bindgen catches.

The robust path implemented here is to run real bindgen against the patched
`ffi/wgpu.h` with a pinned `libclang`: LLVM 23.1.5 on Windows (hash pinned in the
manifest), distro `libclang-dev`/`llvm-dev` on Linux, Homebrew `llvm` on macOS.
The build scripts and CI fail with a clear remediation message if `libclang` is
missing rather than falling back to stale bindings. The manifest records
`libclang.dll`'s SHA-256. Cross-OS byte identity is not claimed because CI uses
each OS's LLVM package; pin LLVM archives on all three platforms if that becomes
required.

### License notices

The package bundles Apache-2.0 and MIT (upstream root), a generated
`THIRD-PARTY-NOTICES.md` and `notices.json`, and license files copied from each
crate archive for all 135 crates reachable from the workspace root (including
build dependencies): 258 license files. Seventeen crates publish no standalone
license file in their crate archive; for them the generator copies the canonical
SPDX text for every declared license into `licenses/crates/<crate>/SPDX-<id>.txt`
(four canonical SPDX texts are checked in under `dependencies/licenses/spdx/`).
Zero crates are left without license text. Notices are generated by
`tools/wgpu_native_notices.py`; the package writer is `tools/wgpu_native_package.py`.

## Regression against the distributed DLL (not the local build)

`tools/validate_wgpu_distribution.ps1` first verified all 271 package checksums
and the manifest binary SHA, then ran the existing harnesses with
`-WgpuNativeDll <package>/lib/wgpu_native.dll` (a new optional parameter on the
two harnesses; default behavior still stages Odin's official DLL). The harnesses
now dot-source `tools/app_tools.ps1` for the staging helpers.

| Probe (package SHA `3F6FC4B4...`) | Result |
| --- | --- |
| Device-loss loop, 10 simulated losses, D3D12, 24 s | PASS: `recovered=10/10`, 10 lifetime reports, 0 leaked counters, `result=PASS` |
| Device-loss loop, 10 losses, Vulkan, 24 s | PASS: same checks |
| Descriptor stress, D3D12 `images/churn/fonts/windows` (each mode) | PASS |
| Descriptor stress, Vulkan `images/churn/fonts/windows` (each mode) | PASS |
| Capacity default 16,384 configured / 16,320 created; two instances | PASS, 0 errors |
| Capacity negative control (`--wgpu-max-bindings=64`, 80 requested) | PASS, expected failure exit 1 |
| Memory probe `empty`, D3D12 / Vulkan | PASS, private 302.1 / 347.7 MiB (Vulkan dedicated 16.8, shared 24) |
| Memory probe `scratchpad`, D3D12 / Vulkan | PASS, private 307 / 355 MiB (D3D12 dedicated 10.2, shared 10.7) |

The negative control found a real behavioural difference from `#650`:
descriptor exhaustion now reports device loss (`Unknown`, message
`Out of memory`) through the device-lost callback instead of an uncaptured
validation error, and errors after loss are not reported again (WebGPU
semantics). The D3D12 capacity probe was updated to treat any unexpected device
loss as failure; the old official DLL and the `#650` DLL both pass the updated
probe. This should be called out in the host release notes: code that relied on
an out-of-memory validation error from `wgpuDeviceCreateBindGroup` should
handle the device-loss path.

Raw local summary: `out/validation/wgpu-distribution-all/summary.json` (committed
as `docs/research/issue-292-wgpu-distribution-2026-12-29/validation-summary.json`).

## CI matrix

Workflow `.github/workflows/wgpu-native-distribution.yml` runs on Windows,
Linux and macOS, installs Rust `1.91.1`, installs `libclang` per OS (pinned LLVM
23.1.5 on Windows), runs the same build scripts with pinned source and patches,
and uploads each package, zip archive and archive checksum.

| Runner | Outcome | Notes |
| --- | --- | --- |
| `windows-latest` (`x86_64-pc-windows-msvc`) | PASS, run [52589252264](https://github.com/Carnival-Science/Alicorn/actions/runs/52589252264) | 4m30s; `-Reproducible` ran two full clean target builds; both produced `wgpu_native.dll` SHA `D02EFE02045A936085C8A21491597D2EAF20C37F096586DFDE4B6C29257C9221` (9,127,936 bytes); archive `wgpu-native-alicorn-v29.0.1.1-windows-x86_64.zip` SHA `c711b112d2966c744b01fd3f273d3a49734c4f239038c4162a8fa0055d7581cf`; 271-file package, 135 crates notices, 0 missing |
| `ubuntu-latest` (`x86_64-unknown-linux-gnu`) | PASS, same run | 1m43s; `libwgpu_native.so` SHA `8997d10f1d8cfb71e071d89c7bc7eba5185076479ade9fca63cedb0a877e08b7` (9,704,352 bytes), `libwgpu_native.a` present; archive `wgpu-native-alicorn-v29.0.1.1-linux-x86_64.zip` SHA `91ab86cb57a797a4f4137ed28866257b5847b0fa771c7899938f3d10139efbae`; notices complete |
| `macos-latest` (`aarch64-apple-darwin`) | queued / not started | GitHub runner capacity was saturated by other macOS jobs at write time; the job remained queued for the duration of this run. The workflow step is identical to Linux (`brew install llvm`, Rust `aarch64-apple-darwin`, `sh tools/build_wgpu_native.sh --target aarch64-apple-darwin`). No macOS build claim is made until it runs. |

CI artifact SHAs differ from the local Windows build (`3F6FC4B4...`) because the
checkout path and CI `libclang` differ; `/Brepro` made the two CI builds on the
same runner identical. That is why release consumption pins each published
archive/binary SHA in the contract rather than comparing hashes across machines.

Earlier CI attempts and why they failed (recorded honestly): Windows Git Bash
GNU `tar` treated `D:\...` as a remote host (fixed by extracting via `cygpath`
POSIX paths); Windows PowerShell array splatting bound `-LlvmDir` positionally to
`OutputDir`/`Target` (fixed with a named hashtable); Linux built successfully in
53.6 s but the shell packaging call passed `0` instead of `false` to
`--memory-hints` (fixed). The later run above is the first all-green Windows +
Linux result.

## Installation contract and fallback

The current contract stages Odin's official `v29.0.1.1` library by hard-coded
SHA (`tools/setup_linux_wgpu_native.sh`, `tools/setup_macos_wgpu_native.sh`,
`Assert-AlicornWgpuRuntime` in `tools/app_tools.ps1`, `build_native_release.*`,
and the `--print-config` runtime/license lists). The proposed extension keeps
that shape and adds a single pin file, e.g. `dependencies/wgpu-native-dist.json`:

```json
{
  "schemaVersion": 1,
  "upstream": {"tag": "v29.0.1.1", "commit": "6aed5095..."},
  "requiredFixes": ["device-loss-650"],
  "preferred": "official-when-capable",
  "official": {"release": "v29.0.1.1", "hasFixes": false, "assets": {}},
  "alicorn": {
    "release": "wgpu-native-alicorn-v29.0.1.1-ac1",
    "assets": {
      "windows-x86_64": {"url": "https://github.com/Carnival-Science/Alicorn/releases/download/.../wgpu-native-alicorn-v29.0.1.1-windows-x86_64.zip", "sha256": "<release archive SHA>", "binary": "lib/wgpu_native.dll", "binarySha256": "<binary SHA>"},
      "linux-x86_64":   {"url": "...", "sha256": "...", "binary": "lib/libwgpu_native.so", "binarySha256": "..."},
      "macos-aarch64":  {"url": "...", "sha256": "...", "binary": "lib/libwgpu_native.dylib", "binarySha256": "..."}
    }
  }
}
```

Resolution order in bootstrap/build (`tools/setup_*_wgpu_native.*` and the
Windows staging helper):

1. **Official first.** Choose the official release asset when its `hasFixes`
   capability is true for the required patch set (`#650`; add `#619` when the
   host enables `MemoryUsage`). Download it, verify the pinned archive SHA-256,
   extract, and verify the library SHA before installing into the Odin vendor
   `wgpu` lib directory. Failure closes with the pin mismatch; no silent
   fallback to an unverified binary.
2. **Alicorn overlay otherwise.** Download the matching Alicorn release archive
   from Alicorn's GitHub Releases (asset name includes upstream version and
   patch set), verify its pinned archive SHA-256 and binary SHA-256, and install
   the package `lib/*` and headers into the vendor path using the same atomic
   extract-and-rename pattern as AccessKit. Cache under `.deps/wgpu-native/` (or
   `ALICORN_CACHE_DIR`) keyed by version, platform and patch set; an already
   verified install works offline.
3. **Build contract output.** `--print-config` emits the library in
   `runtimeFiles[]` with the selected source and SHA; `licenses[]` (plus a
   package license directory reference) includes `LICENSE-APACHE.txt`,
   `LICENSE-MIT.txt`, `THIRD-PARTY-NOTICES.md` and the crate notice files, so
   packagers ship the complete notices. `build_native_release.*` and
   `package_app.*` accept either the official or Alicorn pinned hash from the
   same pin file.
4. **Development override.** `ALICORN_WGPU_NATIVE_PACKAGE` / `-WgpuNativeDll`
   points at a locally built package for tests only; release packaging rejects
   an override that is not one of the pinned hashes.

The prior build-contract NO-GO for a shared wgpu-native cache was about sharing
the Odin-shipped library while no divergence existed. This overlay keys any
cache entry by patch set and binary SHA and keeps opt-in caching; it does not
change the official default until the capability gate selects the overlay.

**Route back to official releases.** Watch `gfx-rs/wgpu-native` releases for a
version containing `#650` (and `#619` if memory hints are adopted) whose ABI
matches Odin's `vendor:wgpu`. When found: (1) build/obtain the official asset and
pin its SHA-256, (2) run the same `validate_wgpu_distribution.ps1` regression
against it (10-loss loop on D3D12 and Vulkan, descriptor stress, memory probe),
(3) flip `official.hasFixes`/`preferred` and update the SHA pins in the setup
scripts, `app_tools.ps1`, `build_native_release.*` and
`dependencies/webgpu-toolchain.md`, (4) bump notices if the crate graph changed,
(5) remove the Alicorn download entry from the default path. Keep the build
scripts as a documented emergency backport recipe, or delete the workflow when
the overlay is no longer needed; the overlay is not a permanent fork.

## Maintenance-cost report (decision gate)

Measured facts from this prototype: first cold Windows dependency build on the
local machine took 16.7 min (one developer, release build, 1080 target files,
746 MiB); incremental `wgpu-native` rebuild is 5-6 s; CI Linux build took 54 s
on a hosted runner. Source is 170 lines of `src/lib.rs` change for `#650` and
35 lines of header plus 16 lines of `conv.rs` for optional `#619`; the crate
graph has 135 crates and 258 license files.

| Cost, per upstream bump | Estimate | Evidence / trigger |
| --- | --- | --- |
| Patch conflict risk | 0.5-4 h clean bump; +0.5-1.5 days if `#650` conflicts | `#650` touches ~12 error/entry points and the device-lost closure; it replaced the two old patches on the same lines. `#650` branch already included unrelated master commits that did not compile against `v29.0.1.1`; rebasing only the functional commit was required. `#619` is small and applies after `#650`. |
| Bindgen regeneration / libclang | 0.5-1 h per bump; +0.5 h if LLVM version must change | Real bindgen runs in CI on all three platforms; pinned Windows LLVM download/extract is 276 MB and verified. Header changes need a successful bindgen build, which the workflow does. |
| ABI / API drift | 0.5-1 h | Odin `vendor:wgpu` bindings are coupled to `v29.0.1.1`; any newer release requires matching Odin bindings and rerunning the memory/descriptor/device-loss suites. This cost exists whether or not Alicorn builds the binary. |
| CI maintenance | 1-2 h per bump + ~0.5 h/month | Three-platform builds; Windows `-Reproducible` doubles build time (~30-45 min runner time). Runner image/libclang drift and artifact storage are ongoing. |
| Security-patch burden | ~1-2 h/quarter routine; same-day incident if a linked crate CVE matters | Alicorn would own rebuilds for 135 crates across Windows/Linux/macOS while the overlay is default; official releases transfer this back to upstream. |
| Release/checksum/notice operations | ~0.5 h per release | Generate package, notices, checksums, attach assets, verify downloaded archive. |

Comparison:

- **(a) Wait for upstream (current):** zero development cost, but the shipped
  library aborts at the first real device loss, `Destroyed` is reported for
  real losses, and the 180 MiB memory-hint win is unavailable until a release;
  upstream is short of maintainers (`#657`), with no date. This fails the
  reliability requirement.
- **(b) Alicorn always builds the default:** fixes the gaps immediately, but
  makes one developer permanently responsible for Rust and 135-crate security
  updates on three platforms, CI drift, and release operations; estimated
  2-5 developer days per upstream bump plus ongoing security watch. The
  prototype shows the mechanics are feasible, but the recurring ownership is
  disproportionate once upstream ships the fixes.
- **(c) Hybrid (recommended):** official release when it contains the needed
  fixes, Alicorn overlay while it does not. Expected cost while the overlay is
  active: ~0.5-1.5 developer days per upstream bump that needs rebuilding
  (mostly patch rebase if `#650` conflicts), ~0.5 h/month monitoring, and
  ~1 h per release verification. Once an official release contains `#650`
  (and `#619` when adopted), cost returns to zero by changing one pin and
  rerunning the same regression suite.

**Recommendation:** GO for the hybrid with the overlay pinned now (because
`v29.0.1.1` lacks `#650`), guarded by the route-back checklist above. NO-GO for
making the Alicorn build the default after upstream catches up.

## Limits

- Only Windows x86_64 was validated on a physical GPU here; Linux/macOS CI build
  and package, but no physical-GPU regression runs on those runners.
- Memory hints (`-MemoryHints`) is wired and patch-pinned but the default package
  tested here is `#650` only; the host does not request `MemoryUsage` yet. The
  memory-hints decision's Linux/physical-GPU stress conditions still apply.
- GPU process counters read 0 on some probe runs when Windows GPU performance
  counters are slow to appear; private memory values were stable and non-zero.
- Real `RemoveDevice` loss matrix was not re-run against this new package;
  `#650` is the same functional commit validated in the device-loss record, and
  the simulated 10-loss loop + descriptor/memory probes were run against the
  package binary. A real-removal pass can reuse `loss_matrix.py` with the
  package DLL if required for release sign-off.
- Cross-runner byte reproducibility and macOS x86_64 were not established.

## Reproduce

```powershell
# Windows, LLVM 23.1.5 extracted at the pinned location
.\tools\build_wgpu_native.ps1 -LlvmDir C:\path\to\llvm-23.1.5
.\tools\validate_wgpu_distribution.ps1 -PackageDir out\wgpu-native-dist\package -Losses 10 -IncludeVulkan
# Optional memory-hints variant:
.\tools\build_wgpu_native.ps1 -LlvmDir C:\path\to\llvm-23.1.5 -MemoryHints
# Two-build reproducibility check (clean target twice):
.\tools\build_wgpu_native.ps1 -LlvmDir C:\path\to\llvm-23.1.5 -Reproducible
```

```sh
sh tools/build_wgpu_native.sh --target x86_64-unknown-linux-gnu
sh tools/build_wgpu_native.sh --target aarch64-apple-darwin
```

Raw build manifest and validation summary live in the package under
`wgpu-native-meta/build-manifest.json`; this record's committed evidence is
`docs/research/issue-292-wgpu-distribution-2026-12-29/validation-summary.json`.

## Follow-up: published contract (2026-12-30)

The checks above were wired into the checked-in distribution contract:
`dependencies/wgpu-native-dist.json` plus the resolver/provenance integration,
the `wgpu-native-overlay-v1` GitHub Release (Windows, Linux and macOS, baseline
and memory-hints variants) and the validation results are recorded in
[the distribution contract validation record](../validation/issue-292-wgpu-distribution-contract-2026-12-30.md).

### Overlay v2: relocatable macOS dylib (2026-12-30)

Overlay v1's `libwgpu_native.dylib` had its build-tree path in `LC_ID_DYLIB`, so
macOS consumers failed to load the library outside the CI build directory.
Overlay v2 fixes the publication contract: `tools/build_wgpu_native.sh`
normalizes macOS builds to install name `@rpath/libwgpu_native.dylib`, removes
build-root `LC_RPATH`s, fails fast on non-standard `LC_RPATH` or absolute
dependencies, and ad-hoc signs the modified dylib; `tools/wgpu_native_macos.sh`
shares the same audit with `tools/setup_macos_wgpu_native.sh` and the
distribution workflow. `wgpu-native-overlay-v2` was published through the
existing workflow while preserving all overlay-v1 release artifacts;
`dependencies/wgpu-native-dist.json` pins the v2 archives and binaries (the
Windows/Linux binaries are rebuilt from the same pinned source and patches).
Details and hashes are in the
[#337 integration record](../validation/issue-337-webgpu-default-integration-2026-12-30.md).
