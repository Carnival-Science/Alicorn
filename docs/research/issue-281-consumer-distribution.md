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
still toolchain- and host-dependent. The AccessKit bootstrap's 350 MB expanded
first-install cache is the clearest remaining consumer setup cost. Reduce it
only through a separately validated upstream-aware extraction/cache change.
Hosted Windows and macOS external-consumer jobs provide ongoing cross-platform
acceptance; a local Windows desktop was not available for a manual launch in
this run. WebGPU remains opt-in and is compile-checked as a browser entry
point; no WebGPU dependency is pulled into the default SDL_GPU path.
