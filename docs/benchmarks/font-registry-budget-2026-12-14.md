# Font registry budget, load phases and mapped font storage

Date: 2026-12-14. Follow-up to
[per-need fallback loading](font-fallback-per-need-2026-12-14.md)
([#233](https://github.com/Carnival-Science/Alicorn/issues/233)). This is an
investigation: no runtime or host code changed. The probe and the
memory-mapping prototype are in
[`raw/font-registry-budget-2026-12-14`](raw/font-registry-budget-2026-12-14/).

## Findings

1. **The eager fallback load drops Korean and emoji on Windows.** This is the
   default in v0.2.5, and on master it is still what
   `load_system_fallback_fonts` and `--eager-system-fonts` do. Verified on a
   `windows-latest` runner: 53.38 MiB registered, Korean and emoji shape as
   `.notdef`.
2. **Per-need loading fits the platform fonts, with little room to spare.** With
   no application fonts, nothing went missing on the three runners. Windows used
   58.11 of 64 MiB, macOS 52.86.
3. **Application fonts exhaust it.** 8 MiB of registered application fonts on
   Windows, or 12 MiB on macOS, leaves something missing in every one of 120
   arrival orders, and *which* script is missing depends on the order.
4. **Mapping the system font files read-only removes most of the cost.** In the
   prototype, private memory for four scripts fell from 86 to 3 MiB (macOS),
   49 to 2 MiB (Windows) and 22 to 3 MiB (Linux), first use got 2 to 7 times
   faster, and a second window added almost nothing.

## What the budget counts

The registry holds at most 64 MiB of files, 64 files and 32 faces
(`runtime/text.odin`). The same 64 MiB constant also caps one file.

| Counted | Not counted |
| --- | --- |
| Platform fallbacks loaded per need | Bundled primary faces |
| `alicorn:emoji` (Twemoji, 2.6 MiB) | Fonts set with `font_load_bytes` or `font_load_fallback_bytes` |
| Application fonts added with `font_file_load_bytes` | The eager path's optional `.UI` and `.Monospace` role faces |

The byte limit is the only one reached; at most eight files were registered.

A rejected file, an unreadable format and a missing file all return 0, and the
resolver marks the candidate unavailable for the life of the runtime. Retrying
would not help today, because registered bytes never decrease. It does mean
nothing can tell a budget rejection from an unsupported font, which is why the
[#172 attribution](native-startup-deferred-fallback-windows-2026-11-22.md)
recorded the Korean face as "read but not registered (Runa face parse produced
no face)". Its own numbers (57,876,876 registered plus 13,457,164 for Korean)
exceed 67,108,864.

## Reproduction

The probe shapes Japanese, Simplified and Traditional Chinese, Korean, Arabic,
emoji and arrows through the shipped resolver, then repeats five of them in all
120 orders. "Application fonts" are a valid face padded to size and registered
with `font_file_load_bytes`.

Registry use with every script and no application fonts:

| Platform | Registry | Missing |
| --- | ---: | --- |
| Windows (runner), English, Japanese | 58.11 MiB | none |
| Windows, system language Korean or Simplified Chinese | 44.85 MiB | none |
| Windows, system language Traditional Chinese | 46.47 MiB | none |
| macOS (M1) | 52.86 MiB | emoji (no drawable system face) |
| macOS with `alicorn:emoji` | 55.43 MiB | none |
| Linux, Noto CJK installed | 19.63 MiB | emoji (Noto Color Emoji is CBDT) |
| Linux, runner defaults | 0.72 MiB | all CJK and emoji (no fonts installed) |

The other system languages were simulated by changing the locale of the
DirectWrite sample that picks the preferred Han face.

With application fonts:

| Platform | Application fonts | Orders missing something | What went missing |
| --- | ---: | ---: | --- |
| macOS | 9 MiB | 0 of 120 | |
| macOS | 12 MiB | 120 of 120 | Korean in 60, a Simplified Chinese character in 60 |
| Windows | 8 MiB | 120 of 120 | Korean, a Chinese character or emoji, 40 each |
| Windows with Twemoji | 8 MiB | 0 of 120 | |
| Linux (Noto) | 32 MiB | emoji only | a format limit, not the budget |

Exhaustion also substitutes faces silently. At 32 MiB on Windows, Japanese was
drawn by the Korean font in 25 of 120 orders.

On Windows, `alicorn:emoji` *lowers* registry use (48.81 MiB) because Twemoji
replaces the 11.87 MiB Segoe UI Emoji.

## Load phases

Median of 10 fresh processes, warm file cache, `-o:speed`, milliseconds.
Windows and Linux are hosted runners, so compare within a row, not across
platforms.

| Platform, face | MiB | Find | Read | Parse | Coverage | Copy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| macOS, Hiragino Japanese | 7.5 | 0 | 0.96 | 0.33 | 0.04 | 0.70 |
| macOS, Hiragino Sans GB | 22.4 | 0 | 2.87 | 0.41 | 0.04 | 2.20 |
| Windows, Yu Gothic | 13.3 | 0.86 | 7.25 | 0.36 | 0.12 | 2.08 |
| Windows, Microsoft YaHei | 18.8 | 0.87 | 10.18 | 0.22 | 0.04 | 2.87 |
| Windows, Segoe UI Emoji | 11.9 | 0.74 | 6.38 | 0.25 | 0.01 | 1.79 |
| Linux, Noto Sans CJK | 18.6 | 5.28 | 15.37 | 0.67 | 0.11 | 8.98 |

- macOS asks for the user's languages once, on the first load: 2.6 ms.
- Reading and copying the file dominate. Parsing is under 0.7 ms even though the
  resolver parses each face three times.
- Windows reads through a DirectWrite stream and copies it byte by byte into the
  temporary allocator before the runtime copies it again. The keep variant below,
  which reads by path, reached first text about 2.4 times sooner.
- Shaping a second string with a loaded face took 0.01 to 0.06 ms; drawing the
  glyphs took 0.05 to 1.4 ms. Neither is worth optimizing for first use.

## Storage: copy, keep or map

Three variants of the same resolver, ten interleaved fresh processes each:

- **copy**: shipped behavior. Read the file, then copy it into the registry.
- **keep**: register the buffer that was read.
- **map**: map the file read-only and register the mapping.

Private memory added by Japanese, Simplified Chinese, Korean and Arabic (macOS
physical footprint, Windows private commit, Linux private dirty), MiB:

| Platform | Runtimes | copy | keep | map |
| --- | ---: | ---: | ---: | ---: |
| macOS | 1 | 86.3 | 55.5 | 2.6 |
| macOS | 2 | 140.6 | 109.9 | 4.0 |
| Windows | 1 | 48.8 | 48.1 | 1.9 |
| Windows | 2 | 96.2 | 96.1 | 3.7 |
| Linux | 1 | 22.5 | 22.1 | 2.5 |
| Linux | 2 | 62.5 | 43.7 | 4.4 |

First text in a script, milliseconds (copy / keep / map):

| Platform | Japanese | Korean |
| --- | --- | --- |
| macOS | 8.3 / 6.9 / 3.9 | 13.0 / 9.5 / 3.9 |
| Windows | 11.7 / 4.9 / 1.7 | 11.2 / 4.8 / 1.6 |
| Linux | 35.3 / 24.2 / 7.4 | 53.2 / 41.8 / 7.9 |

Two "windows" are two runtimes in one process, which is how secondary windows
work today: each has its own registry. Mapped files share page cache, so the
second window adds only its parsed structures (about 1 to 2 MiB).

On macOS, private memory exceeds the registry in the copy variant by roughly the
size of the freed read buffers, which the allocator appears to keep. A first
Windows run showed 110 MiB only because the probe never released the temporary
allocator; the table uses the corrected run.

Resident memory under "map" grew by 3 to 8 MiB. The probe drew only its sample
glyphs, so a document using thousands of distinct Han glyphs will page in more of
each file. Those pages are clean and reclaimable.

### Lifetime

Runa keeps slices into the font bytes and never writes through them: the
prototype ran read-only mappings through shaping and rasterizing on all three
platforms without a fault. The mapping must live until the runtime is destroyed.

Not tested: a font file replaced or truncated while mapped. Replacing by rename
keeps the old mapping valid; truncating in place would fault. A Windows mapping
also blocks overwriting the file. Only installed system files should be mapped,
and bytes supplied by the application should stay copied.

## Options

| Option | Verdict |
| --- | --- |
| Raise the limit | Fixes the Windows eager drop (all faces there need about 78 MiB) in one line. Postpones application-font exhaustion and costs that memory in full. |
| Configurable budget | Useful for copied application bytes. Does not fix the default case by itself. |
| Map system fonts, outside the heap budget | Fixes exhaustion, memory, latency and multiwindow duplication together. Recommended. |
| Keep the read buffer | Small, safe win where files are read by path; superseded by mapping. |
| Shared immutable storage across windows | Not needed if files are mapped. |
| Separate budget rejection from unsupported | Cheap, and it would have caught the Windows drop. Recommended. |
| Eviction, background loading, a new text engine | Not justified: mapped first use is under 8 ms. |

## Recommended order

1. Stop the eager Windows drop, including for a v0.2 patch: raise the total limit
   to 128 MiB and give one file its own constant.
2. Map system fallback files read-only and count only heap bytes against the
   budget. Windows needs the local file path from DirectWrite (prototyped).
3. Record why a candidate was rejected (budget, format, missing) and report it in
   diagnostics.
4. Make the heap budget configurable once mapped files no longer consume it.

## Application A/B

macOS 27.2.1, M1, load average 4 to 9, paired and alternating. Before is
`f293066a` (the v0.2.5 runtime and hosts, eager); after is `725686c7` (per need,
copied). Hello is `examples/01_hello`; Scratchpad is `093ec9bb` with the local
uncommitted changes, without its test files and with one switch made partial so
it builds; Punks is `91faacf`. Both arms of each app used identical sources.

Startup, median of 12 (memory is peak physical footprint):

| App | Fonts phase | Runtime font bytes | Peak memory | First submit |
| --- | --- | --- | --- | --- |
| Hello | 22.8 → 1.5 ms | 8.12 → 0.35 MiB | 68.4 → 52.7 MiB | 657 → 640 ms |
| Scratchpad | 4.8 → 0.0 ms | 7.77 → 0.00 MiB | 87.7 → 71.9 MiB | 642 → 658 ms |
| Punks | 21.9 → 1.8 ms | 8.12 → 0.35 MiB | 105.3 → 89.7 MiB | 811 → 699 ms |

First submit is dominated by window and GPU setup, with ranges from 545 to
1,757 ms; these runs do not resolve a difference there.

First `日本語 🎉 →` after the first frame, after arm only, median of 12:

| App | Median | Range | Peak memory |
| --- | ---: | ---: | ---: |
| Hello | 30.5 ms | 10.5–54.6 ms | 76.2 MiB |
| Scratchpad | 22.5 ms | 14.8–59.9 ms | 95.1 MiB |
| Punks | 29.1 ms | 16.6–71.3 ms | 113.0 MiB |

The medians are within two 60 Hz frames (33 ms); the worst runs are not. The
earlier, quieter measurement of Hello was 17 ms. The before arm cannot be probed
with eager loading, and on macOS it had no CJK face at all.

Settled, 20 seconds idle, median of 4:

| App | Footprint | CPU time over 20 s | Submissions |
| --- | --- | --- | --- |
| Hello | 62.6 → 56.9 MiB | 132 → 78 ms | 2 → 3 |
| Scratchpad | 72.7 → 74.0 MiB | 18 → 95 ms | 1 → 2 |
| Punks | 91.0 → 82.5 MiB | 16 → 14 ms | 24 → 24 |

Scratchpad shows no settled saving, and its CPU ranges (3–82 ms before,
5–966 ms after) overlap: one after run made 124 submissions, against a median of
2. Nothing here indicates new idle work, but four noisy runs cannot prove its
absence.

## Not measured

- The application A/B on Windows or Linux, and GPU memory anywhere. #233's
  acceptance names a Windows-style paired protocol, so it is not complete.
- Physical Windows 11 or desktop Linux. Runner font sets differ from desktops.
- A Traditional Chinese character found only in Microsoft JhengHei under another
  system language, which would load a further 20 MiB.
- Cold file cache.
- A mapped prototype inside the applications.
