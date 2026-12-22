# Per-need fonts: #233 acceptance measurements

Date: 2026-12-14. Completes the measurements #233 asks for, beyond the
[mapped storage report](font-mapped-storage-2026-12-14.md). Raw output and the
script that produced it are in
[`raw/font-acceptance-2026-12-14`](raw/font-acceptance-2026-12-14/).

Three arms, all the same sources except where noted:

| Arm | What it is |
| --- | --- |
| eager | `455f1caf` with `--eager-system-fonts`: every fallback face is read during startup. On Windows this is what v0.2.6 does. |
| copied | `455f1caf`: each face is read when text first needs it, and its bytes are copied. |
| mapped | master: the same, with installed system fonts mapped. |

Hello is built from the checkout. Scratchpad and Punks are built from copies of
the author's checkouts, which stay on the Mac. The Windows and Linux numbers are
Hello on GitHub-hosted virtual machines with software rendering (Direct3D 12
on WARP, Vulkan on lavapipe), not physical desktops. Twelve interleaved fresh
processes per arm, except the macOS 20-second idle samples, which have four.

## Result

- **Startup:** the fonts phase falls from 45 to 103 ms to under 4 ms, and settled
  private memory by 37 to 263 MiB, depending on platform and application.
- **First use:** with the file cache warm, mapped first-use p95 is 6.6 to 12.3 ms
  on all three platforms, inside two 120 Hz frames. Copied exceeds that.
- **Cold cache:** the one measurement that misses the target. On the Linux runner
  with the cache dropped, the first CJK text takes 118 ms mapped and 139 ms
  copied.
- **GPU memory** and **idle CPU** do not differ between arms.

## Startup

Fonts phase (`fonts_ns`), median milliseconds, and private memory once settled,
in MiB. The first-submit time is from launch to the first frame.

| Platform and app | Fonts eager → copied / mapped | Private eager → copied / mapped | First submit eager → copied / mapped |
| --- | --- | --- | --- |
| macOS Hello | 91.3 → 2.7 / 3.2 | 104.9 → 50.1 / 50.1 | 739 → 649 / 720 |
| macOS Scratchpad | 85.3 → 0.0 / 0.0 | 118.8 → 64.0 / 64.0 | 851 → 684 / 694 |
| macOS Punks | 97.0 → 2.1 / 1.2 | 137.0 → 82.7 / 82.7 | 763 → 712 / 688 |
| Windows Hello | 103.4 → 0.4 / 0.4 | 319.0 → 56.5 / 56.6 | 204 → 101 / 104 |
| Linux Hello | 45.1 → 0.2 / 0.2 | 104.8 → 67.8 / 67.8 | 125 → 80 / 80 |

No face is read during startup in either per-need arm (`deferred_system_font_faces`
is 0). The macOS first-submit ranges overlap between arms; the Mac was busy.
Windows private memory is committed bytes. Its 263 MiB eager gap is larger than
the 81 MiB the runtime requested for fonts, and I did not attribute the rest.

## First use

`日本語 🎉 →` built after the first frame. The time covers reading the face and
shaping the text. It does not include rasterizing or drawing, which are the same
in every arm. Milliseconds, p50 and p95 of 12 runs, then private memory after
the text.

| Platform and app | Copied p50 / p95 | Mapped p50 / p95 | Private copied → mapped |
| --- | --- | --- | --- |
| macOS Hello | 54.5 / 65.5 | 2.8 / 6.6 | 65.8 → 50.4 |
| macOS Scratchpad | 53.6 / 65.8 | 3.8 / 12.3 | 80.0 → 64.4 |
| macOS Punks | 41.3 / 56.4 | 8.0 / 9.6 | 98.6 → 83.2 |
| Windows Hello | 28.5 / 34.7 | 5.3 / 7.2 | 120.3 → 60.8 |
| Linux Hello | 26.7 / 27.0 | 11.5 / 11.8 | 100.0 → 72.9 |
| Linux Hello, cache dropped | 138.5 / 141.6 | 118.0 / 121.3 | 96.7 → 69.6 |

Two cautions on reading this table.

- The copied median on a Mac is not stable. Hello measured 16.0 ms in the earlier
  [mapped storage](font-mapped-storage-2026-12-14.md) session and 54.5 ms here,
  while the mapped median stayed near 3 ms. Quote the p95 (about 60 ms copied,
  7 to 12 ms mapped), and do not quote a speedup factor from the medians.
- On macOS and Linux the probe's emoji never resolves, because neither has a
  drawable system color emoji face (`fallback_probe_unresolved` is 1). Those rows
  time Japanese plus a failed emoji lookup. Windows resolves all of it, from four
  faces.

Dropping the cache also evicts Fontconfig's cache and the libraries it loads, on a
virtual disk, and I did not separate that from reading the font itself. Either
way, an unwarmed first CJK text can cost several frames. macOS and Windows cold
launches were not measured.

## GPU memory and idle

- **macOS:** the IOSurface, IOAccelerator and graphics categories of `footprint`
  total 25.7 MiB (Hello), 34.7 MiB (Scratchpad) and 58.1 MiB (Punks), the same in
  all three arms. Unified memory makes this attribution, not a dedicated pool.
- **Windows runner:** the GPU Process Memory counters read 23.1 MiB, dedicated
  plus shared, in all arms. WARP is a software adapter, so this is not a physical
  GPU figure. Linux has no equivalent counter.
- **Idle, 20 seconds:** macOS CPU time is 4 to 6 ms and 11 to 14 wakeups in every
  arm and application. Windows and Linux read 0 ms, which is below their clock
  resolution (about 15.6 ms and 10 ms), not proof of zero.

## Correctness capture

The capture app draws Latin, Japanese, Simplified and Traditional Chinese, Korean,
Arabic, symbols and emoji, and writes the renderer's own screenshot.

- **macOS:** looked at. Every script draws correctly. Emoji are boxes without
  `alicorn:emoji` and are Twemoji with it
  ([system](raw/font-acceptance-2026-12-14/capture-macos-system.png),
  [with Twemoji](raw/font-acceptance-2026-12-14/capture-macos-twemoji.png)).
  The documented reason is that Apple Color Emoji is an `sbix` font.
- **Windows and Linux runners:** the copied and mapped builds produce
  byte-identical screenshots, with and without `alicorn:emoji`. The images are
  attached to the CI run and were not looked at.

## Reporting flag

`deferred_system_fonts_enabled` read 1 for an eager launch on macOS and Linux,
because eager loading there also installs the on-demand resolver. It now reads 0
when `--eager-system-fonts` was requested, so a launch records which path it took.

## Not measured

- Physical Windows and Linux desktops, and real IME input.
- A cold cache on macOS (needs `sudo purge`) and on Windows (needs a reboot).
- GPU memory on a physical GPU.
- Scratchpad and Punks on Windows and Linux.

To collect the first three on a real machine, from an Alicorn checkout with its
usual toolchain:

```sh
python3 docs/benchmarks/raw/font-acceptance-2026-12-14/run.py --cold
```

That builds Hello at both revisions, writes the numbers and the capture images to
`out/font-acceptance`, and opens windows while it runs. Leave out `--cold` on
Windows. For input, run `./tools/run_example.sh 02_form` (on Windows,
`.\tools\run_example.ps1 02_form`), switch the input source to Japanese, Chinese
(Pinyin) and Korean in turn, and check each of these in the Name field:

1. The first keystroke of the first CJK composition does not visibly stall.
2. The preedit text draws underlined in the right script, and the candidate window
   sits beside the caret.
3. Committing a candidate, and backspacing inside the preedit, work.
4. Mixed Latin and CJK text, then an emoji from the system picker, stay on one
   line without moving earlier text.
