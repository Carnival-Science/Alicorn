# Issue #281 — AccessKit cache reduction

**Research and implementation:** 2026-12-02 — 2026-12-03
**Decision:** GO — retain the verified upstream release archive and expand only files needed for the current host.

## Implementation

The standalone [`odin-accesskit`](https://github.com/samanshaiza004/odin-accesskit) bootstrap now downloads AccessKit C 0.23.1 to a unique temporary file, verifies the complete archive's pinned SHA-256, and atomically publishes the archive. It re-verifies a cached archive before every use. From that archive it extracts only:

- The current host's static library, preserving the existing `lib/.../static` layout.
- `include/accesskit.h`, required by Alicorn's dependency ABI checks.
- `LICENSE-APACHE`, `LICENSE-MIT`, `LICENSE.chromium`, and `AUTHORS`, required by downstream packaging/provenance.

Selected files publish via same-directory temporary files and atomic rename. Concurrent bootstraps read the same checksum-verified immutable ZIP and can publish identical files. The full ZIP stays in the cache for offline rebuilding and extraction of another target later. Extraction reads explicit ZIP entries into fixed destinations; it does not expand arbitrary archive paths.

The source dependency is pinned by Alicorn at [`51b85cd3337a127eea4bad69522abc880df6b43e`](https://github.com/samanshaiza004/odin-accesskit/commit/51b85cd3337a127eea4bad69522abc880df6b43e). Its tracked per-file SHA-256 manifest verifies the selected host library, header, and notices on every bootstrap. Missing or corrupted files are re-extracted from the full archive, which is verified before use; a checked temporary file replaces the destination atomically. This keeps cache repair offline and prevents unverified extracted bytes from being published. No Alicorn runtime, accessibility API, node, identity, or reconciliation code changed.

## Measured artifact and cache sizes

The official AccessKit C 0.23.1 archive is **66,960,659 bytes** (about 63.86 MiB) with SHA-256 `35b7ca8a6f1e038b5da35e1e9e5a0adaed9bfcf21e1496d29598fbbadcc7043f`.

I enumerated that exact verified archive and measured the host-specific file
sets. The macOS arm64 extraction was also measured on the native filesystem:

| Cache contents | Logical bytes | Allocated disk observation |
| --- | ---: | ---: |
| Full expanded archive | 298,408,819 B | 291,600 KiB |
| macOS arm64 library + header + notices | 10,158,322 B | — |
| macOS archive + selected files | 77,118,981 B | 75,328 KiB |
| Windows x64 library + header + notices | 9,369,920 B | 9,164 KiB |
| Windows archive + selected files | 76,330,579 B | 74,556 KiB |
| Linux x86_64 library + header + notices | 46,692,130 B | 45,640 KiB |
| Linux archive + selected files | 113,652,789 B | 111,032 KiB |
| Prior archive + full expansion | 365,369,478 B | — |

The selected expanded payload is 96.60% smaller on macOS arm64, 96.86% smaller on Windows x64, and 84.35% smaller on Linux x86_64 than the full expanded tree. Retaining the complete archive, the macOS cache falls from about **348.5 MiB to 73.5 MiB**, a **78.9% reduction** in logical bytes. Windows allocated bytes use `FILE_STANDARD_INFO.AllocationSize`; Linux and macOS values use `du` block accounting. These platform-specific measures are separate from logical file sizes.

The host selection adds the same `include/accesskit.h` (98,896 B) and four upstream notices/authorship files (12,642 B combined) on every platform. The static libraries are `lib/macos/arm64/static/libaccesskit.a` (10,046,784 B), `lib/windows/x86_64/msvc/static/accesskit.lib` (9,258,382 B), and `lib/linux/x86_64/static/libaccesskit.a` (46,580,592 B).

## Validation performed

- AccessKit C ABI header checks passed against the selected extraction.
- All 8 Odin binding tests passed.
- The external consumer check passed without a sibling Alicorn checkout.
- The original selective-extraction revision also passed macOS host smoke, including one SDL_GPU submission; no VoiceOver session was part of this cache test.
- A cached archive was used to materialize the macOS x86_64 selection offline, demonstrating that retaining the archive supports a later target extraction without another download. The cross-target payload was extracted but not linked/run on an x86_64 host.
- A corrupted archive failed the expected SHA-256 check and did not publish a distribution.
- A negative control corrupted the extracted host library while retaining the verified archive; bootstrap repaired it and restored the pinned file hash. Platform check scripts now run this test using disposable caches.
- Linux x86_64 native bootstrap, archive-only consumer build, offline rebuild, public package checks, allocated-cache measurement, and visible application launch passed in hosted consumer workflow [47126146990](https://github.com/Carnival-Science/Alicorn/actions/runs/47126146990).
- Windows x64 PowerShell selective extraction, external consumer, offline rebuild, packaging, and allocated-cache measurement passed in that hosted workflow. macOS archive-only acceptance was still queued at the time this report was updated.
- Binding workflow [47130451973](https://github.com/samanshaiza004/odin-accesskit/actions/runs/47130451973) passed Windows x64, Linux x86_64, and macOS x86_64, including the repair regression. Its macOS arm64 hosted job was cancelled while queued. A local macOS arm64 rerun with `CLANG_MODULE_CACHE_PATH=/private/tmp/alicorn-281-clang-module-cache` passed extracted-file corruption repair, the C ABI check, all 8 Odin tests, the external consumer, and the native smoke (`core activation/action/update/shutdown`, foreign-thread queue, and Unicode editing). The smoke does not establish VoiceOver behavior.
- Windows static-SDL and macOS static/shared-SDL package workflows passed after the packaging-input discovery changes.
- `sh -n tools/bootstrap.sh` and `git diff --check` passed.

Allocated measurements cover the AccessKit ZIP and selected files, excluding the Odin binding checkout. The binding checkout and compiler are separate cache entries.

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

Hosted Windows and Linux consumer checks exercise selective extraction and the extracted-library corruption-repair negative control. The standalone binding's Windows, Linux, and macOS x86_64 CI passed; macOS arm64 passed the same binding/native checks locally, while its hosted job was cancelled before starting. No screen-reader session is claimed by this cache work.
