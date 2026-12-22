# Per-need system fallback faces: Issue #233

Date: 2026-12-14

This follows up
[#172's deferred fallback prototype](native-startup-deferred-fallback-windows-2026-11-22.md),
which saved the startup cost but stalled 116-121 ms on the first text that
needed any system face. Alicorn now loads one face when a grapheme first needs
it. [Unicode font fallback](../unicode-font-fallback.md#platform-fallbacks-load-per-need)
describes the behavior.

| Arm | Build | Loading |
| --- | --- | --- |
| before-eager | `f293066a`, the default before this change | every face at startup |
| before-deferred | `f293066a`, opt-in prototype | every face at the first uncovered text |
| after-eager | this change, `--eager-system-fonts` | every face at startup |
| after-per-need | this change, the default | one face at the text that needs it |

Both after arms also replace a byte-by-byte hash of each font file, used to find
duplicates, with a length check and `mem.compare`. That hash was a large part of
the old load: it is why after-eager is faster than before-eager on Windows while
keeping the same bytes.

## Method

A probe loads the default fonts into a new runtime, shapes a Latin string, then
times the first `text_run_build` of one sample. Each figure is the median of 12
runs per arm and sample, one process per run, with the arm order reversed every
other round. "Retained" is the change in runtime-requested persistent bytes;
"peak" is the process's peak (macOS peak memory footprint, Windows peak working
set).

This is not #172's application protocol. It has no window or GPU device, so it
says nothing about working set at settle, private bytes, GPU memory or a 20 s
idle sample.

## Windows

GitHub-hosted runner, Windows Server 2025 Datacenter. `NotoSansJP-VF.ttf` is not
installed there. A desktop install has a different font set, so read these as
the size of the change, not as desktop numbers.

Startup, any sample:

| Arm | Time | Retained | Peak | Faces |
| --- | ---: | ---: | ---: | ---: |
| before-eager | 237-240 ms | 55.72 MiB | 212 MiB | 4 |
| after-eager | 87-89 ms | 55.72 MiB | 212 MiB | 4 |
| after-per-need | 0.3 ms | 0.35 MiB | 8.3 MiB | 0 |

First use. "Unresolved" counts `.notdef` glyphs.

| Text | before-deferred | after-per-need | Peak | Faces | Unresolved, before → after |
| --- | --- | --- | ---: | ---: | --- |
| ↑↓→← | 236 ms, +55.4 MiB | 0.56 ms, +0.95 MiB | 10 MiB | 1 | 0 → 0 of 4 |
| Ελληνικά | 236 ms, +55.4 MiB | 0.56 ms, +0.95 MiB | 10 MiB | 1 | 0 → 0 of 8 |
| سلام | 239 ms, +55.4 MiB | 0.69 ms, +0.95 MiB | 10 MiB | 1 | 0 → 0 of 4 |
| 日本語 | 237 ms, +55.4 MiB | 11.1 ms, +14.9 MiB | 37 MiB | 3 | 0 → 0 of 3 |
| 简体中文 | 238 ms, +55.4 MiB | 23.9 ms, +33.9 MiB | 75 MiB | 4 | 0 → 0 of 4 |
| 한국어 | 238 ms, +55.4 MiB | 10.9 ms, +14.4 MiB | 37 MiB | 3 | 3 → 0 of 3 |
| 🎉 | 237 ms, +55.4 MiB | 9.9 ms, +13.5 MiB | 35 MiB | 3 | 1 → 0 of 1 |

The slowest first use, 24 ms, is inside the issue's target of about two frames.
Korean text and this emoji were unresolved on this runner with the eager stack
and resolve now.

## macOS

Apple M1, 8 GB, macOS 27.2.1.

| Arm | Startup | Retained | Peak |
| --- | ---: | ---: | ---: |
| before-eager | 3.6-4.1 ms | 8.12 MiB | 17.9 MiB |
| after-eager | 3.6-3.8 ms | 8.12 MiB | 17.9 MiB |
| after-per-need | 0.21 ms | 0.35 MiB | 2.4 MiB |

| First use | before-deferred | after-per-need |
| --- | --- | --- |
| ↑↓→← | 4.4 ms, +7.77 MiB | 3.6 ms, +7.57 MiB |
| 日本語 | 3.7 ms, +7.77 MiB | 2.2 ms, +0.02 MiB |

Greek takes 3.8 ms per need. Chinese, Korean, Arabic and emoji each take about
2 ms, and they still render `.notdef`: this change added no macOS faces for
those scripts. Reading a candidate to check its coverage raises the peak to
about 10 MiB, but nothing is retained. The faces were added next; see
[below](#macos-east-asian-and-arabic-faces).

The release build of `examples/01_hello`, 12 runs per build:

| Median | Before | After |
| --- | ---: | ---: |
| `fonts_ns` | 31.8 ms (4.0-44.2) | 3.0 ms (0.2-5.5) |
| `fonts_requested_bytes` | 8,516,364 | 367,560 |
| Peak memory footprint | 67.4 MiB | 51.8 MiB |

`first_application_submit_ns` varied too much between runs to support a claim.
In the running app, `--fallback-probe-after-first-frame` loaded one face in
about 30 ms, several times the probe's figure.

## macOS East Asian and Arabic faces

The same probe on the same M1, comparing `8269edb9` (per need, with no faces for
these scripts) with the build that adds them. Twelve runs per build and sample.
Startup is 0.16 ms and 0.35 MiB retained in both. A process that needs no
fallback peaks at 2.8 MiB, up from 2.4 MiB.

| Text | First use | Retained | Peak | Faces | Unresolved, before → after |
| --- | ---: | ---: | ---: | ---: | --- |
| 日本語 かな | 11.7 ms | +15.6 MiB | 27 MiB | 3 | 5 → 0 of 6 |
| 简体中文 | 23.4 ms | +38.6 MiB | 72 MiB | 4 | 4 → 0 of 4 |
| 繁體中文 | 11.6 ms | +15.6 MiB | 27 MiB | 3 | 4 → 0 of 4 |
| 한국어 | 17.5 ms | +30.2 MiB | 56 MiB | 4 | 3 → 0 of 3 |
| سلام | 8.8 ms | +8.5 MiB | 20 MiB | 3 | 4 → 0 of 4 |
| 🎉 | 5.7 ms | +0.02 MiB | 11 MiB | 0 | 1 → 1 of 1 |
| all of the above in one run | 28.7 ms | +54.0 MiB | 89 MiB | 6 | 21 → 1 of 27 |

First use now includes about 4 ms to ask macOS for the user's languages, which
is why it is not asked during startup. One of the twelve all-in-one runs took
146 ms; no other single run exceeded 32 ms. These runs had the font files in the
file cache.

In the running release build of `examples/01_hello`, with
`--fallback-probe-after-first-frame` shaping `日本語 🎉 →`, twelve alternating runs:

| Median (range) | Before | After |
| --- | ---: | ---: |
| First shaping of the probe text | 7.9 ms (6.8-27.8) | 17.2 ms (13.4-46.8) |
| Faces loaded | 1 | 3 |
| Peak memory footprint | 67.9 MiB | 76.2 MiB |
| `fonts_ns` at startup | 0.17 ms | 0.17 ms |

The Japanese was `.notdef` before. An earlier batch of eight runs of a newly
signed bundle had a median near 55 ms, so expect more than two frames on some
first launches.

The samples were also shaped and rasterized through the runtime's glyph path
into an image and checked by eye: kana, both Chinese scripts, Hangul, and Arabic
joined and running right to left.

## Linux East Asian, Arabic and emoji faces

GitHub-hosted runner, Ubuntu 26.04, with `fonts-noto-cjk`, `fonts-noto-color-emoji`,
`fonts-noto-core` and `fonts-symbola` installed. The same two builds and probe.
Startup is 0.2 ms and 0.35 MiB retained in both.

| Text | First use | Retained | Peak | Faces | Unresolved, before → after |
| --- | ---: | ---: | ---: | ---: | --- |
| 日本語 かな | 23.9 ms | +20.4 MiB | 48 MiB | 3 | 5 → 0 of 6 |
| 简体中文 | 23.9 ms | +20.4 MiB | 48 MiB | 3 | 4 → 0 of 4 |
| 繁體中文 | 24.0 ms | +20.4 MiB | 48 MiB | 3 | 4 → 0 of 4 |
| 한국어 | 33.8 ms | +20.4 MiB | 66 MiB | 3 | 3 → 0 of 3 |
| سلام | 4.8 ms | +0.8 MiB | 10 MiB | 1 | 0 → 0 of 3 |
| 🎉 | 13.6 ms | +4.2 MiB | 19 MiB | 3 | 1 → 0 of 1 |
| all of the above in one run | 34.9 ms | +23.6 MiB | 48 MiB | 4 | 17 → 0 of 26 |

Fontconfig answered with DejaVu Sans, Noto Sans CJK and Symbola. The `CBDT`
Noto Color Emoji was passed over, so the emoji is monochrome. Korean and the
all-in-one run sit at about two frames. The font tests also pass on the runner
before those packages are installed, and the rendered samples were checked by
eye.

## Not measured

- A Linux desktop, or a distribution other than Ubuntu.
- A Windows desktop: no application launch, visual check, working set, private
  bytes, GPU memory or idle sample.
- What a running application's window shows, and input from a physical IME, on
  any platform. The tests cover IME preedit and committed text through shaping and
  layout.
- The browser. It uses bundled fonts only and this change does not touch it.
