# Alicorn repository footprint snapshot

Date: 2026-12-01. This note separates release source size from the local
Windows development checkout. All byte totals below sum file logical lengths;
they are not allocated disk-cluster sizes or download sizes.

## v0.2.4 tracked source tree

The `v0.2.4` tag resolves to
[`dd6fa40`](https://github.com/Carnival-Science/Alicorn/tree/dd6fa40ce5b2dad9c330b81df616069e4328a5ed).
`git ls-tree -r -l` reports 1,736 tracked blobs totaling 67,873,454 bytes
(64.73 MiB / 67.87 MB). This confirms the earlier 64.7 MiB source-tree figure.

| Top-level directory | Files | Bytes | MiB |
| --- | ---: | ---: | ---: |
| `docs` | 774 | 25,998,564 | 24.79 |
| `third_party` | 88 | 22,171,894 | 21.14 |
| `assets` | 34 | 5,173,593 | 4.93 |
| `examples` | 87 | 5,071,198 | 4.84 |
| `runtime` | 180 | 3,332,769 | 3.18 |
| `native` | 168 | 1,759,577 | 1.68 |
| `host` | 94 | 1,027,488 | 0.98 |
| `tools` | 115 | 786,322 | 0.75 |
| Other tracked roots | 196 | 2,552,049 | 2.43 |

Documentation and `third_party` together account for 48,170,458 bytes, or
70.97% of the tracked tree. The large source-tree figures are real, but they do
not explain a roughly 600 MB local checkout by themselves.

## Primary Windows development checkout

Measured at `C:\Users\saman\dev\alicorn`, branch
`codex/connected-titlebar-tabs`, commit `e53d74fca3943449024823dfc6ea47f8118d8a55`.
This local branch is not the v0.2.4 tag. The `out` directory was absent during
the measurement.

| Local component | Bytes | MiB | Notes |
| --- | ---: | ---: | --- |
| `.deps` | 562,464,414 | 536.41 | Untracked pinned native/tool dependencies |
| Tracked tree at this local `HEAD` | 28,455,558 | 27.13 | 491 tracked files; this branch is not the v0.2.4 tag |
| Readable files, excluding `.git`, `.deps`, and `out` | 35,952,598 | 34.29 | 494 accessible files; includes a 7,055,360-byte ignored `sdl_gpu.exe` and other local files |
| Shared Git common directory | 76,256,576 | 72.72 | Includes 65,609,947 bytes in `objects`; shared by linked worktrees |
| `.deps` plus readable files | 598,417,012 | 570.70 | About 598.4 decimal MB, before Git metadata; this is the likely source of the rounded “600 MB” figure |
| Above plus shared Git directory | 674,673,588 | 643.42 | Accessible logical-byte subtotal |

The `.deps` total is split between AccessKit (365,278,484 bytes) and icon
tooling (197,185,930 bytes). It includes both downloaded ZIPs and extracted
files: AccessKit has a 66,960,659-byte ZIP alongside its extracted tree;
DXC and glslang have 46,022,371 bytes of ZIPs alongside their extracted
directories and binaries. These are local preparation dependencies, not
tracked Alicorn source.

The roughly 600 MB figure is therefore plausible if it came from the readable
files plus `.deps` while omitting the hidden/shared `.git` directory. The
tracked files alone at this local `HEAD` are only 27.13 MiB; the extra readable
working-file total includes local files such as `sdl_gpu.exe`. Including the
shared Git store raises the accessible subtotal to about 675 MB. This is a
scope difference, not evidence that the v0.2.4 tagged-source count was wrong.

`git status` also reported access denied for three `alicorn-package-audit-*`
directories under the primary checkout. They could not be included in the
working-file scan, so the local totals are a lower bound. Windows Explorer's
allocated “Size on disk” may differ from these logical-byte sums.

## Separate Codex worktree output

At the start of this audit, the isolated issue worktree had an `out` directory
of 753,292,742 bytes. 679,710,787 bytes were under
`out/issue-158-scratchpad-main`, a temporary Scratchpad checkout and its test
output from the earlier #158 validation. This is separate from the primary
Windows checkout above and was excluded from its measurement. The primary
checkout's `out` was already absent and was not touched.
