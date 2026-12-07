# Issue #281 — consumer distribution and dependency cleanup

## Decision

GO for a reduced, deterministic source distribution and ordinary external-app
build helpers. Keep the full Git repository as the contributor and maintainer
environment. Do not change runtime identity, reconciliation, or node storage.

The distribution is a tracked-source selection with a per-file SHA-256
manifest, normalized tar metadata, and a zero-timestamp gzip stream. It is
generated from a clean committed revision. The external application stays in
its own directory and imports Alicorn through an Odin collection.

## M0 baseline

The isolated M0 run used the v0.2.4 tag and the then-current `master` revision
`c53dd7753c022e34ee95f47ef90ee74532a662dc`. Each source tree and application
directory was extracted separately; `.deps` began empty. The small Hello app
was compiled outside the Alicorn package directory.

| Measure | v0.2.4 (`dd6fa40`) | master (`c53dd77`) |
| --- | ---: | ---: |
| Tracked source | 1,736 files / 64.73 MiB | 1,771 files / 65.49 MiB |
| Full `git archive` gzip | 16,227,093 B / 15.48 MiB | 16,449,780 B / 15.68 MiB |
| External Hello cold build | 15.83 s | 13.05 s |
| First on-screen window, one launch | 5.704 s | 2.163 s |

The two build timings are not a controlled A/B: v0.2.4 used Odin
`dev-2026-11` (`9a6991685`), while the master build used Odin
`dev-2026-12-nightly` (`709b1cf`). The visible-window timings are single
launches on the same M1, not a startup distribution; they span distinct
runtime revisions and compiler builds and should not be read as a speedup.
The window probe starts a child process and samples CoreGraphics for its first
visible layer-0 window. It is not a first-pixel or scan-out measurement.

### What those sizes mean

The often-quoted 562 MB cache (365 MB AccessKit plus 197 MB icon tooling) was a
historical development checkout, not the fresh consumer baseline. In this M0
run the fresh AccessKit bootstrap expanded to about 350 MB for each checkout.
That is the actual first-build cache cost of the pinned AccessKit C release
bootstrap, which expands a multi-platform archive before selecting the host
library. The consumer package does not include this cache. The separate icon
generation toolchain is not required by consumers and is excluded.

The native Hello build needs the Odin `dev-2026-12` compiler distribution,
SDL3 3.4.20, and the pinned Odin AccessKit binding plus AccessKit C 0.23.1. On
first build the helper fetches the exact binding commit and downloads the
66,960,659-byte AccessKit archive, verifying its SHA-256 before use. The
current bootstrap's broad extraction is retained: changing it would be an
upstream dependency/cache lifecycle change, with additional integrity and
concurrency risks beyond this source-distribution task. Once populated, the
cache is sufficient for an offline rebuild.

## M1 distribution and external application

The measured archive was generated from implementation commit
`16316d3c4e82bb4555f3fe90693b9b6d0f5e517d`:

| Measure | Full master source | Consumer source archive |
| --- | ---: | ---: |
| Compressed download | 16,449,780 B / 15.68 MiB | 4,215,993 B / 4.02 MiB |
| Source payload | 68,673,035 B / 65.49 MiB | 19,033,730 B / 18.15 MiB |
| Files shipped | 1,771 | 458 |

This reduces the archive by 74.37% and its expanded tracked payload by 72.28%
against the M0 master snapshot. It retains the public `ui`, Runtime, renderer,
theme, text, host and `testui` packages; native SDL_GPU and optional WebGPU
entry points; compile-time fonts/icons; the pinned dependency metadata; only
the Unicode data read by production Runa sources; and required notices and
provenance. Twemoji is present as an optional 2,695,116-byte asset and is only
embedded by an application that imports `alicorn:emoji`. AliKit remains a
separate optional repository. Tests, research, benchmark captures, validation
fixtures and icon-generation tooling are omitted, except for two small source
files required to type-check the shared native SDL_GPU package; the manifest
records those exceptions.

The actual external build used an extracted archive with no `.git`, no
`.deps`, and no Alicorn sibling checkout. The Hello app was copied into a
separate external application directory.

- Odin: `dev-2026-12-nightly:709b1cf`.
- First build, including clean AccessKit bootstrap: 12.73 s.
- Warm rebuild with HTTP/HTTPS/ALL proxy endpoints forced to localhost: 3.41 s,
  exit code 0.
- Public `testui`, optional emoji package, and browser `ui` package
  (`js_wasm32`) all passed `odin check` from the extracted archive.
- `package_macos.py --smoke-test` launched the shared-SDL `.app` from an empty
  working directory. The app bundle contained 11 files totaling 11,858,178 B;
  bundle plus `alicorn-package.json` totaled 11,863,183 B. The package manifest
  recorded the Alicorn revision, SDL 3.4.20 and hash, system imports, and
  SDL/AccessKit/Reicon notices.
- A CoreGraphics child-process probe observed the packaged app's first visible
  window after 3.007 s in one launch. It is a single local observation, not a
  distribution or first-pixel measurement.
- `otool -L` showed SDL3 bundled as `@rpath/SDL3.dylib`; the other listed
  dependencies were macOS system frameworks/libraries. The default SDL_GPU
  application had no wgpu-native runtime dependency.

### Rebased current-master acceptance

After the unrelated `master` updates through `bca50846` arrived, the four
consumer-distribution commits were rebased onto that head. The final candidate
was `a898e998b4f6b03cf21c3137b9dbd36a22083f68`.

- Its deterministic source archive contained 459 payload files, 19,151,202
  uncompressed bytes including the manifest, and 4,220,162 compressed bytes;
  SHA-256 was
  `f982efcee935da0dd282438b5744fb96bd9719a6a045857e0b68060b08b33e18`.
- The external Hello build began with no `.git` or `.deps`. The cold build,
  including the first pinned dependency download, took 22.141 s and passed.
  With the downloaded dependency cache retained and network proxies blocked, a
  second build took 6.167 s and passed. Public `testui`, emoji, and browser
  `ui` checks also passed from that extracted archive.
- The consumer workflow's pinned SDL path built SDL 3.4.20 from its 14.9 MiB
  source archive, verified SHA-256
  `f3bb06f55bed9557227a700af2ea62e49497ebdf58037732a731a5fb3ef8581f`, then
  packaged the external app. The package helper's empty-directory launch
  smoke passed with one SDL_GPU submission. Bundle plus package manifest was
  12,247,285 bytes, with the source revision, SDL source/runtime hashes, and
  all required notices recorded.
- A single CoreGraphics probe saw that final package's first visible window
  after 4.488 s. As with the earlier readings, this is not a timing
  distribution or first-pixel measurement.

The cold/warm times differ from the earlier 12.73/3.41 s observations because
the source revision, machine state, dependency-download interval, and compiler
cache differ. Treat them as reproducibility evidence, not a performance
comparison.

## Reproduction

From a clean Alicorn Git checkout at a committed revision:

```sh
python3 tools/test_consumer_distribution.py
python3 tools/package_consumer_source.py --revision HEAD --output /tmp/alicorn-consumer.tar.gz
shasum -a 256 /tmp/alicorn-consumer.tar.gz
mkdir -p /tmp/alicorn-consumer
tar -xzf /tmp/alicorn-consumer.tar.gz -C /tmp/alicorn-consumer
mkdir -p /tmp/alicorn-hello
cp /tmp/alicorn-consumer/alicorn/examples/01_hello/main.odin /tmp/alicorn-hello/
cp /tmp/alicorn-consumer/alicorn/examples/01_hello/package.json /tmp/alicorn-hello/
sh /tmp/alicorn-consumer/alicorn/tools/build_consumer.sh \
  --app /tmp/alicorn-hello --odin "$(command -v odin)"
```

The `consumer-distribution` Actions workflow builds the archive twice and
compares the bytes. Its external-consumer jobs then obtain only that uploaded
archive (no source checkout), prove `.git` and `.deps` are absent, build an
external Hello app from an empty dependency cache, rebuild with network
proxies blocked, check public/optional package entry points, package and
smoke-test the native app, and upload the package. macOS CI builds SDL from
the pinned source archive with a SHA-256 check; Windows uses the SDL runtime
distributed with the pinned Odin toolchain. Release publication attaches the
source archive and checksum sidecar.

## Follow-up boundary

The source distribution is deterministic; native application binaries are
still toolchain- and host-dependent. The AccessKit cache follow-up below reduces
the macOS arm64 cache while retaining the complete verified ZIP for offline
rebuilds. Hosted Windows and macOS external-consumer jobs provide ongoing
cross-platform acceptance; a local Windows desktop was not available for a
manual launch in this run. WebGPU remains opt-in and is compile-checked as a
browser entry point; no WebGPU dependency is pulled into the default SDL_GPU
path.

## M2 authoring material (2026-12-02)

The independent #216 audio-control trial found that the repository skill and
complete component examples should be available from the reduced source
archive. The archive now includes the version-matched
`.agents/skills/alicorn-odin-ui/SKILL.md`, `docs/component-authoring.md`, and
the complete Alicorn-only `examples/12_custom_segmented_control` and
`examples/18_composable_select_parts` packages. It includes their five focused
`testui` test files as explicit exceptions to the general test-source filter;
the file manifest names the examples and test exceptions. The reproducible
archive at source revision `4ffc006272428448f4d2903d1406293f21e0b4ed` contains
477 files, 19,370,375 expanded bytes and 4,275,268 compressed bytes (SHA-256
`f1c51c981d0a2282e813eccb4bced4fc3a7fcfcbbf566c6e6b075dd7555c43b9`). Both
example suites passed from the extracted archive: 6/6 test functions for
example 12 and 16/16 for example 18. The Control Gallery stays in the full
repository because it imports AliKit, which remains a separate optional
dependency. Trial logs, acceptance harnesses, screenshots, and other
`docs/validation` research artifacts remain outside the consumer archive.


## M3 consumer follow-up (2026-12-02)

The current worktree adds an archive-compatible Getting Started page, consumer
recipes, a consumer component-authoring guide, and external packaging defaults.
The repository skill and the complete example/test bundle from the independent
#216 authoring trial landed on `master` during this work; those changes were
preserved and rebased before continuing. The website's first-app page and
requirements page now direct application developers to the reduced package and
keep full maintainer setup separate. The current v0.2.4 release predates the
archive job and has no source-package assets, so the site directs developers to
the latest successful workflow artifact until the next release publishes the
versioned archive.

### AccessKit selective extraction

A follow-up in the standalone [`odin-accesskit` binding](https://github.com/samanshaiza004/odin-accesskit/commit/c66130c1b021e175a1dc2df5352f2218dea44372) keeps downloading and SHA-256 verifying the complete upstream AccessKit C 0.23.1 ZIP, but expands only the active host library, `include/accesskit.h`, and `LICENSE-APACHE`, `LICENSE-MIT`, `LICENSE.chromium`, and `AUTHORS`. The complete archive remains in cache so offline rebuilds and later target selection continue to work. Alicorn's dependency pin now names the exact binding commit.

On macOS arm64, full extraction plus the retained ZIP used 365,369,478 logical bytes. The host library/header/notices plus the same retained ZIP use 77,118,981 bytes: a 78.9% cache reduction. The extracted host-specific files are 10,158,322 bytes versus 298,408,819 bytes for all archive members. `du` block-allocated observations are recorded separately in [the AccessKit cache report](issue-281-accesskit-cache.md). The follow-up report adds exact Windows/Linux ZIP-entry sizes; native Windows and Linux allocated-disk measurements remain outstanding.

The AccessKit binding's ABI check, 8 Odin tests, external consumer check, and macOS native smoke all passed against the selected extraction. A corrupted archive was rejected by its pinned digest, and a second target was extracted offline from the retained ZIP. The updated PowerShell bootstrap then passed the hosted Windows clean-consumer build. An earlier full Alicorn `tools/test.sh` run, before the final rebase onto current `master`, passed AccessKit's ABI/binding checks, the 636-test foundation binary, and the 6 host-font tests, then stopped while launching native SDL3 host tests because the optional `libwgpu_native.dylib` is absent from the installed Odin toolchain. UI, Gallery, and TestUI suites later in that run were not reached. This is an environment dependency failure, not a passing full-suite result.

### Prior archive-only consumer run

At source revision `4d5bf59b4b57b602c699401f0964c690cbca8bff`, rebased on the
current `master` including the concurrent #260 work, the archive builder
produced two identical files: 4,413,081 compressed bytes, SHA-256
`2c4548922689d71b2aaa9f440d30dfc01391b614bde57d5ae9f46acd0431ff24`, 487
selected source files plus the manifest, and 19,542,686 expanded member bytes.
Extraction contained the authoring skill, the actual `grow-allocation.svg`
layout illustration, complete component examples and tests, but neither `.git`
nor `.deps`.

A fresh Hello application was copied outside that extracted archive. Its first
build started with no dependency cache; the cold build downloaded the pinned
AccessKit binding and checksum-verified archive and completed in 8.47 seconds.
The second build completed in 5.25 seconds with HTTP/HTTPS proxies pointed at
localhost, demonstrating warm offline rebuilding. `odin check` passed for
public TestUI, optional emoji, and browser UI (`js_wasm32`); it supplied the
archive's pinned AccessKit and AccessKit-C Odin collection paths. The bundled
segmented-control example's 6 tests and composable-Select example's 16 tests
also passed. The consumer workflow now supplies those same explicit collection
paths to its checks on macOS and Windows.

The reduced-cache macOS arm64 build populated 76,792 KiB under `.deps` by
`du -sk`: 66,204 KiB for the retained verified ZIP, 9,936 KiB for selected
host files, and 652 KiB for the pinned binding checkout. This is disk-block
usage, distinct from the logical-byte comparison above; the figures describe
the active Mac target and do not include the compiler or SDL.

The resulting external executable packaged into an 11-file ad-hoc-signed,
not-notarized `.app` with 11,877,026 payload bytes. The package manifest adds
5,392 bytes; together the package directory contains 11,882,418 file bytes.
Automatic dependency discovery recorded Homebrew SDL 3.4.20, its runtime hash,
the AccessKit archive hash and binding commit, and all SDL, AccessKit, binding
and Reicon notices.
`otool -L` showed the packaged executable linking SDL through `@rpath` and
otherwise using system libraries. Opening the `.app` through macOS Launch
Services displayed the Hello window, and clicking its button changed the
accessible label from `Count: 0` to `Count: 1`. A shell-launched headless
process cannot provide SDL with a video display in this environment, so that
is not reported as a headless smoke pass; the app was instead interactively
opened and checked on the desktop. A new startup-latency measurement was not
taken.

Reproduce the source archive and downstream build with:

```sh
python3 tools/package_consumer_source.py \
  --revision 4d5bf59b4b57b602c699401f0964c690cbca8bff \
  --output /tmp/alicorn-consumer.tar.gz
tar -xzf /tmp/alicorn-consumer.tar.gz -C /tmp/alicorn-consumer
mkdir -p /tmp/alicorn-hello
cp /tmp/alicorn-consumer/alicorn/examples/01_hello/main.odin /tmp/alicorn-hello/
cp /tmp/alicorn-consumer/alicorn/examples/01_hello/package.json /tmp/alicorn-hello/
sh /tmp/alicorn-consumer/alicorn/tools/build_consumer.sh \
  --app /tmp/alicorn-hello --odin /path/to/pinned/odin
```

At the preceding candidate, hosted Windows PowerShell and native package
workflows were still pending. Those checks and a downstream application check
are recorded below.

### Final hosted and downstream acceptance (2026-12-03)

The Windows package script was corrected in commit
`a1e6bad6c1b2b231f7d0383ab9b0719c97bfacd7`. It had mutated an
`OrderedDictionary` while enumerating its live key collection; iterating a
snapshot fixes the Windows-only packaging exception. The source archive was
generated twice from this revision and compared byte-for-byte:

| Measure | `a1e6bad6` consumer archive |
| --- | ---: |
| Compressed source | 4,413,182 B / 4.21 MiB |
| Expanded source + manifest | 19,542,840 B / 18.64 MiB |
| Source files + manifest | 487 + 1 |
| SHA-256 | `902c87b28a41ec7e059eb5748347f0d6bd724c817e4913c72f8848d0dde459e6` |
| Reduction versus M0 full-master compressed source | 73.17% |

The archive contains the authoring skill, included public docs and layout art,
both complete component recipes and tests, and no `.git` or `.deps`. The
compressed-size reduction is measured against the M0 full-master archive, not
a local dependency cache.

The [consumer distribution run](https://github.com/Carnival-Science/Alicorn/actions/runs/47045492676)
passed its reproducible archive job and both external-consumer jobs. Windows
and macOS extracted the archive without a source checkout or prepared
dependency cache, built an external Hello app, rebuilt offline, checked
public/optional entry points, and packaged/smoke-tested the app. The macOS job
built checksum-pinned SDL 3.4.20. The [native packaging run](https://github.com/Carnival-Science/Alicorn/actions/runs/47045492686)
passed Windows static-SDL packaging and macOS static/shared-SDL packaging,
audits, and smoke tests. Local tests after the Windows fix passed: 5
consumer-distribution tests and 19 macOS packager tests.

An additional downstream check used the Scratchpad dogfood worktree at
`a6959be027d354246a4bb3ba52669b559e1b04cd` (one pre-existing untracked
research note was preserved), its exact Alicorn lock
`d6f824592b57bd960b7fc091641b8a75c42f5d6e`, and Caliber
`197cd964cc7265bc60df599a6b8562eac7c75f3a`, with Odin
`dev-2026-11:9a6991685` on macOS arm64. Scratchpad's Go/backend tests, Caliber
bridge tests, and Alicorn frontend type check passed. `alicorn-dev build
--release` produced a 7.9 MiB arm64 Mach-O executable. Its frontend test
package ran 240 tests, of which 5 failed in titlebar geometry, editor
caret-placement, and button-intent expectations; this older worktree's full
test gate is therefore not accepted. The package command built pinned SDL
3.4.18 and then stopped while staging the Odin license: this Homebrew compiler
path places `LICENSE` in its Cellar root, while that Scratchpad packager looked
beside `/opt/homebrew/bin/odin`. No Scratchpad source files were changed. Its
primary checkout has active uncommitted work and was intentionally left
untouched. These failures are not attributed to the Alicorn source
distribution.

The current Alicorn foundation run also has a separate Windows headless
failure in its `js_wasm32` check (`core:os` unsupported and
`do_level_header` undeclared). The external consumer's browser entry-point
check passed; this foundation failure is not attributed to #281. The local
full `tools/test.sh` limitation described above also remains an environment
failure because this Odin installation lacks `libwgpu_native.dylib`.

### Current-main downstream and Linux acceptance (2026-12-03)

The archive-only consumer workflow [47126146990](https://github.com/Carnival-Science/Alicorn/actions/runs/47126146990) passed its reproducible source archive, Linux consumer, and Windows consumer jobs. Linux extracted the archive without `.git` or `.deps`, built an external Hello application, rebuilt it with network access disabled, passed the public package and example checks, and launched a visible window under X11 with Vulkan lavapipe. Windows also built, rebuilt offline, packaged, and smoke-tested its external application. The macOS job was cancelled while queued; it is being rerun after pinning the verified cache-integrity revision.

The run measured the AccessKit archive and selected extracted files separately from the Odin binding checkout. Linux `du` reported 65,392 KiB for the archive and 45,640 KiB for selected files (111,032 KiB combined). Windows `FILE_STANDARD_INFO.AllocationSize` reported 66,961,408 B for the archive and 9,384,280 B for selected files (76,345,688 B combined, about 72.81 MiB). The logical sizes remain 66,960,659 B and 46,692,130 B on Linux, and 66,960,659 B and 9,369,920 B on Windows. The Mac `du` observation is 75,328 KiB. The binding checkout and compiler are excluded.

Current Scratchpad `main` was tested in an isolated clean clone at `4fa072334ec3b33a7bdc106e57fa0fd0530051c3`: all 262 frontend tests passed, along with the Go and Caliber bridge tests. The package attempt reproduced the Homebrew Odin license-path failure. The narrow fix resolves the Odin executable symlink and checks the resolved Cellar root; it was committed and pushed as [`a493aa8`](https://github.com/samanshaiza004/scratchpad/commit/a493aa8). Focused and full `cmd/alicorn-dev` Go tests passed, and the full macOS packaging command then produced `Scratchpad-v0.2.0-darwin-arm64` with signature verification and relocated-package smoke passing. This acceptance is separate from the older Scratchpad dogfood worktree's unrelated frontend failures described above.

The standalone AccessKit binding now pins extracted cache files and repairs corruption from the verified archive. Alicorn's dependency pin is [`51b85cd3337a127eea4bad69522abc880df6b43e`](https://github.com/samanshaiza004/odin-accesskit/commit/51b85cd3337a127eea4bad69522abc880df6b43e). Binding CI passed on Windows x64, Linux x86_64, and macOS x86_64; its macOS arm64 job was cancelled while queued. The local macOS arm64 rerun passed the repair negative control, ABI check, all eight binding tests, external consumer and native smoke after directing Clang's module cache to a writable temporary directory.

### Final consumer acceptance (2026-12-03)

The final archive was generated from committed Alicorn revision
`fa6a4fd0fea686f57782fc385b03e3af59733bd1`. Local generation produced 488
members (487 selected source files plus the manifest), 19,542,971 expanded
member bytes, and 4,413,260 compressed bytes. SHA-256:
`fbe3e40277d86b8710f309e653988f06e08846d0cf4d89ec0a7f2c468e11c629`.
This is a 73.2% compressed-source reduction against the measured M0 full-master
archive. Hosted source-archive reproducibility and all three external-consumer
jobs passed in [run 47132198059](https://github.com/Carnival-Science/Alicorn/actions/runs/47132198059): Linux built, rebuilt offline, ran its visible X11/Vulkan app; Windows built, rebuilt offline, packaged and smoke-tested; macOS built checksum-pinned SDL, rebuilt offline, packaged and smoke-tested. Each started from the uploaded consumer archive without `.git` or a prepared dependency cache.

The archive-only authoring trial produced Cue Deck, a small native audio-level
panel with a reusable `channel_strip`, caller-owned values, two visual
treatments, built-in Slider semantics and two deterministic `testui` tests.
The initial independent authoring used source archive revision
`2ae6cb4011df78007f25a763adb4009e48fbf6a6`; the same external app was then
rebuilt from the final archive above. On macOS arm64 with Odin
`dev-2026-11:9a6991685`, the final-source cold build took 9.01 s with an empty
app-local `.deps`; a warm rebuild with HTTP/HTTPS/ALL proxies pointed at
localhost took 6.56 s. Both `testui` cases passed (34 ms). The current app-local
cache used 65,708 KiB for the retained AccessKit ZIP, 9,936 KiB for selected
files, and 668 KiB for the binding checkout (`du -sk`); these allocated values
exclude Odin and SDL. This trial did not add AliKit as a dependency, consistent
with AliKit remaining optional; current Scratchpad `main` separately supplies
the real downstream AliKit consumer and its packaged application passed as
described above.

The final Cue Deck app bundle contained 11,907,501 file bytes and occupied
11,664 KiB by `du -sk`. It was opened through macOS Launch Services and its
Night/Paper appearance switch was exercised. A command-line package smoke
could not run in this shell because SDL reported no video display; the
hosted macOS consumer package smoke passed. The local installed Odin compiler
was `dev-2026-11`, and its default link target was macOS 28.0 on a 27.2.1 host;
the trial explicitly set `-mmacosx-version-min=13.0` through
`ALICORN_SDL_LINK_FLAGS` before packaging so the declared 13.0 minimum matched
the executable. This compiler-specific setting is recorded as a trial detail,
not a new Alicorn build abstraction.

The separate Windows foundation `js_wasm32` failure remains tracked in
[#287](https://github.com/Carnival-Science/Alicorn/issues/287); it does not
affect the passing external browser-entry-point compile or the SDL_GPU
consumer path. Browser WebGPU failures remain in their existing workstream.

### Decision

The consumer distribution, target-specific AccessKit cache, external build and
package path, current-main Scratchpad downstream check, and archive-only
authoring trial meet #281's consumer contract. No further distribution
infrastructure is proposed. Keep the Windows foundation WASM and browser
WebGPU failures in their separate issues; they are not prerequisites for the
default SDL_GPU consumer distribution.

### Unified package-oriented entry points (2026-12-03)

The consumer archive now includes the same `run`, `build`, `test`, `check`, and
platform `package` entry points as the full repository. The shared preparation
helpers resolve Alicorn from their own location, accept either a package
directory or an Odin source path, and default a source path to its containing
package. `--file` selects Odin single-file mode. Compiler selection, output
paths, release mode, AliKit roots, optional shared WebGPU linkage, ordinary
Odin arguments, and application arguments are forwarded without parsing source
imports or creating a project manifest.

Package-targeted `test.sh TARGET` and `test.ps1 TARGET` run only that Odin
package's tests. No-target `test` and `check` retain the full maintainer suites;
the reduced source archive gives an actionable error if those full suites are
requested without a target. Existing `build_consumer` commands remain as
compatibility wrappers. The consumer-distribution workflow now uses the public
scripts for clean and offline builds, package checks, example tests, and native
packaging on its supported platforms.

Validation on the local macOS checkout: all 8 consumer-distribution tests pass,
including paths with spaces, source-file and single-file selection, compiler
and application argument separation, renderer selection, missing-SDL install
guidance, public-script help, and archive inclusion. `bash -n`, `sh -n`, and
`git diff --check` pass. A real `examples/01_hello` build was attempted, but
dependency preparation could not fetch the pinned AccessKit binding because
this environment could not resolve `github.com`; the installed Odin is also
`dev-2026-11` while the documented application prerequisite is `dev-2026-12`.
PowerShell is not installed locally, so native Windows script execution is
delegated to the hosted consumer workflow. The Mac SDL preflight found SDL
3.4.20 installed.

The public layer intentionally remains scripts over Odin rather than a project
manifest, dependency manager, or standalone Alicorn CLI. The existing native
packagers define macOS and Windows bundles; Linux applications build with the
same scripts and choose their distribution-specific package format.
