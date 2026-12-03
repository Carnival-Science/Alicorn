# Issue #281 — AccessKit cache reduction

**Research and implementation:** 2026-12-02 — 2026-12-03
**Decision:** GO — retain the verified upstream release archive and expand only files needed for the current host.

## Implementation

The standalone [`odin-accesskit`](https://github.com/samanshaiza004/odin-accesskit) bootstrap now downloads AccessKit C 0.23.1 to a unique temporary file, verifies the complete archive's pinned SHA-256, and atomically publishes the archive. It re-verifies a cached archive before every use. From that archive it extracts only:

- The current host's static library, preserving the existing `lib/.../static` layout.
- `include/accesskit.h`, required by Alicorn's dependency ABI checks.
- `LICENSE-APACHE`, `LICENSE-MIT`, `LICENSE.chromium`, and `AUTHORS`, required by downstream packaging/provenance.

Selected files publish via same-directory temporary files and atomic rename. Concurrent bootstraps read the same checksum-verified immutable ZIP and can publish identical files. The full ZIP stays in the cache for offline rebuilding and extraction of another target later. Extraction reads explicit ZIP entries into fixed destinations; it does not expand arbitrary archive paths.

The source dependency is pinned by Alicorn at [`c66130c1b021e175a1dc2df5352f2218dea44372`](https://github.com/samanshaiza004/odin-accesskit/commit/c66130c1b021e175a1dc2df5352f2218dea44372). No Alicorn runtime, accessibility API, node, identity, or reconciliation code changed.

## Measured artifact and cache sizes

The official AccessKit C 0.23.1 archive is **66,960,659 bytes** (about 63.86 MiB) with SHA-256 `35b7ca8a6f1e038b5da35e1e9e5a0adaed9bfcf21e1496d29598fbbadcc7043f`.

I enumerated that exact verified archive and measured the host-specific file
sets. The macOS arm64 extraction was also measured on the native filesystem:

| Cache contents | Logical bytes | Native `du` observation |
| --- | ---: | ---: |
| Full expanded archive | 298,408,819 B | 291,600 KiB |
| macOS arm64 library + header + notices | 10,158,322 B | — |
| macOS archive + selected files | 77,118,981 B | 75,328 KiB |
| Windows x64 library + header + notices | 9,369,920 B | not measured on Windows |
| Windows archive + selected files | 76,330,579 B | not measured on Windows |
| Linux x86_64 library + header + notices | 46,692,130 B | not measured on Linux |
| Linux archive + selected files | 113,652,789 B | not measured on Linux |
| Prior archive + full expansion | 365,369,478 B | — |

The selected expanded payload is 96.60% smaller on macOS arm64, 96.86% smaller on Windows x64, and 84.35% smaller on Linux x86_64 than the full expanded tree. Retaining the complete archive, the macOS cache falls from about **348.5 MiB to 73.5 MiB**, a **78.9% reduction** in logical bytes. The Windows and Linux figures are exact ZIP-entry logical sizes for the target allowlists; native extraction and allocated-disk measurements have not been run on those hosts. `du` reports allocated filesystem blocks, so its Mac observation is separately labeled rather than added to logical file sizes.

The host selection adds the same `include/accesskit.h` (98,896 B) and four upstream notices/authorship files (12,642 B combined) on every platform. The static libraries are `lib/macos/arm64/static/libaccesskit.a` (10,046,784 B), `lib/windows/x86_64/msvc/static/accesskit.lib` (9,258,382 B), and `lib/linux/x86_64/static/libaccesskit.a` (46,580,592 B).

## Validation performed

- AccessKit C ABI header checks passed against the selected extraction.
- All 8 Odin binding tests passed.
- The external consumer check passed without a sibling Alicorn checkout.
- macOS host smoke passed, including one SDL_GPU submission; no VoiceOver session was part of this cache test.
- A cached archive was used to materialize the macOS x86_64 selection offline, demonstrating that retaining the archive supports a later target extraction without another download. The cross-target payload was extracted but not linked/run on an x86_64 host.
- A corrupted archive failed the expected SHA-256 check and did not publish a distribution.
- The updated PowerShell selective-extraction path passed in the Windows clean external-consumer build; that job also rebuilt offline and packaged the app.
- Windows static-SDL and macOS static/shared-SDL package workflows passed after the packaging-input discovery changes.
- `sh -n tools/bootstrap.sh` and `git diff --check` passed.

Linux selection size above is derived from the archive member inventory; the Linux bootstrap has not yet been executed on a native Linux runner. The bootstrap does not currently verify a cached extracted library against a per-file hash; integrity relies on the complete archive SHA before extraction, as before.

## Reproduction

From a clean clone of `odin-accesskit` at the pinned commit, with the AccessKit ZIP already cached at `$CACHE/accesskit-c-0.23.1.zip`:

```sh
ACCESSKIT_CACHE_ROOT="$CACHE" tools/bootstrap.sh --cache-root "$CACHE" --library-directory
find "$CACHE/accesskit-c-0.23.1" -type f -exec wc -c {} +
du -sk "$CACHE/accesskit-c-0.23.1" "$CACHE/accesskit-c-0.23.1.zip"
CLANG_MODULE_CACHE_PATH=/tmp/alicorn-281-clang-module-cache \
  ACCESSKIT_CACHE_ROOT="$CACHE" tools/check.sh --odin "$(command -v odin)"
```

The bootstrap can also download the archive itself when it is absent. `tools/check.sh` runs the C-header ABI and Odin tests, builds an external consumer, and performs the native smoke where the required host tools are installed.

## Boundary and remaining acceptance

This changes cache extraction only. It does not alter Alicorn's accessibility architecture, dependency pin integrity, or the default SDL_GPU path. It keeps upstream licensing files and the binding's own license/provenance separate. Optional WebGPU and emoji remain independent.

The Windows PowerShell bootstrap is accepted by the hosted consumer build and package checks. The remaining platform-specific gate is a native Linux bootstrap/build and allocated-cache measurement; the Windows and Linux logical sizes above come from exact archive entries, not inferred Mac sizes or the historical Windows development-cache estimate.
