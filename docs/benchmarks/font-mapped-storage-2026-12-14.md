# Mapped system fonts

Date: 2026-12-14. Follow-up to the
[font registry budget investigation](font-registry-budget-2026-12-14.md). Hosts
now map installed system fonts read-only instead of copying them; see
[how font files are held](../unicode-font-fallback.md#how-font-files-are-held).

**Copied** is per-need loading with the 128 MiB limit (`455f1caf`, the port of
the v0.2.6 fix). **Mapped** is the same build with mapping. Raw output and the
probe are in
[`raw/font-mapped-storage-2026-12-14`](raw/font-mapped-storage-2026-12-14/).

## Result

- Four scripts cost 2 to 3 MiB of private memory instead of 22 to 86 MiB.
- First text in a script is 2 to 7 times faster in the probe. In Hello,
  Scratchpad and Punks, the first Japanese and emoji text fell from a median of
  16 to 47 ms to 3 to 7 ms, and peak memory by about 23 MiB.
- Application fonts no longer compete with the platform faces. With 90 or
  120 MiB of them, the copied build lost Chinese or Korean in all 120 arrival
  orders at one size or more on every platform; the mapped build lost nothing.

## Arrival orders

Japanese, Simplified Chinese, Korean, Arabic and emoji in all 120 orders, with
application fonts registered first. "Lost" counts orders that left text missing,
apart from emoji on machines with no drawable color font.

| Application fonts | macOS copied | macOS mapped | Windows copied | Windows mapped | Linux copied | Linux mapped |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 to 12 MiB | 0 | 0 | 0 | 0 | 0 | 0 |
| 90 MiB and Twemoji | 120 | 0 | 120 | 0 | 0 | 0 |
| 120 MiB and Twemoji | 120 | 0 | 120 | 0 | 120 | 0 |

Every loss in the copied build is a `Registry_Full` rejection.

## Probe: memory and first use

Ten interleaved fresh processes per arm. Private memory added by Japanese,
Simplified Chinese, Korean and Arabic (macOS physical footprint, Windows private
commit, Linux private dirty), in MiB. Two runtimes model a secondary window.

| Platform | Runtimes | Copied | Mapped |
| --- | ---: | ---: | ---: |
| macOS (M1) | 1 | 86.2 | 2.6 |
| macOS (M1) | 2 | 140.6 | 4.1 |
| Windows (runner) | 1 | 48.8 | 1.9 |
| Windows (runner) | 2 | 96.2 | 3.7 |
| Linux (runner, Noto CJK) | 1 | 21.7 | 3.1 |
| Linux (runner, Noto CJK) | 2 | 60.7 | 5.0 |

First text in a script in the first runtime, median milliseconds:

| Platform | Japanese | Korean |
| --- | --- | --- |
| macOS | 9.4 → 4.4 | 13.1 → 4.3 |
| Windows | 10.6 → 1.7 | 10.4 → 1.6 |
| Linux | 20.8 → 5.6 | 27.9 → 5.7 |

On the Linux runner the DejaVu fonts are world-writable, so they were copied and
only Noto CJK was mapped.

## Applications

macOS 27.2.1, M1, paired and alternating, warm file cache. Hello, Scratchpad and
Punks are built from the same sources as in the
[earlier comparison](font-registry-budget-2026-12-14.md#application-ab).

First `日本語 🎉 →` after the first frame, 20 runs per arm, in milliseconds. Peak
is the median physical footprint of those runs.

| App | p50 copied → mapped | p95 copied → mapped | Peak copied → mapped |
| --- | --- | --- | --- |
| Hello | 16.0 → 2.8 | 59.0 → 6.9 | 76.3 → 53.5 MiB |
| Scratchpad | 46.9 → 2.9 | 60.3 → 7.9 | 95.2 → 72.4 MiB |
| Punks | 22.9 → 6.9 | 59.0 → 8.5 | 113.1 → 90.1 MiB |

The time covers reading the face and shaping the text, not drawing it. The copied
median is not stable between sessions (Hello measured 54.5 ms in the
[acceptance run](font-acceptance-2026-12-14.md)), so use the p95 and not a
speedup factor. On macOS the emoji never resolves, so these rows time Japanese
plus a failed emoji lookup.

The mapped p95 is under 9 ms in all three apps, inside one 60 Hz frame; only
Punks is over one 120 Hz frame. The load average was 3 to 5.

Startup and 20 seconds of idle are unchanged, as expected: neither reads a
fallback face. Startup peak over 12 runs was 52.9 → 53.1 MiB (Hello),
91.2 → 91.0 (Scratchpad) and 89.7 → 89.7 (Punks); settled footprint over 4 runs
was 47.1 → 47.0, 64.5 → 66.6 and 82.8 → 82.8 MiB. Idle CPU time and wakeups
overlap between the arms in every app.

## Lifetime

- A mapping is held until its Runtime is destroyed, after the shape cache and
  every face.
- On macOS, truncating a mapped file and reading it ends the process with
  `SIGBUS`. That is why only system-managed, superuser-owned files are mapped.
- Replacing a mapped temporary file by renaming over it left the old bytes in
  place on macOS and Linux. Windows refused to truncate a mapped file.
- AddressSanitizer does not link with the `dev-2026-12` toolchain on this Mac, so
  lifetime rests on the tests.

## Not measured

- Anything the [acceptance run](font-acceptance-2026-12-14.md) lists as not
  measured: cold caches other than Linux, physical Windows and Linux desktops,
  and input through a real IME.
- A system font replaced by an operating system update while mapped.
