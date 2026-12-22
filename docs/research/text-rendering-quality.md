# Text rendering quality

**Date:** 2026-12-22. **Decision: keep the pipeline, fix the parts below in
order.** Findings 1 to 4 are fixed for v0.2.7: combining marks, the baseline of
lines with fallback glyphs, small sizes, and text that rests between pixels. The
weight of light text on dark (step 5) stays as it is until the options have been
compared in Scratchpad. The rest is recommended.

The findings describe the state before the fixes. [Results](#results) has what
changed.

SDL_GPU and WebGPU draw identical text. The remaining problems are in layout,
hinting and coverage, which both share, so each fix lands on both backends.

## Method

`tests/fixtures/text_specimen` draws the bundled UI and monospace faces at 11,
12, 13, 14, 15, 16, 18, 20 and 24 px, light on dark (`#E6E8EB` on `#14171C`) and
dark on light (`#1A1C20` on `#FFFFFF`), plus a button and a text field at 12, 13
and 16 px. It runs at 100%, 125%, 150% and 200%. Each backend reads its pixels
back and compares them with the same scene composited on the CPU, allowing 2
codes of 255 per channel. That proves the backends agree. Two more checks look at
quality: every x-height has its expected number of rows, and the scene moved by
one logical pixel equals the still one moved by whole device pixels.

```powershell
.\tools\validate_text_specimen.ps1 -CaptureDirectory out\specimen
```

It takes about ten seconds and writes PPM captures. The checks do fail when they
should: with the old rounding, 11, 13 and 15 px fail at 100% and 12 px at 125%;
without the resting-position fix, 71,650 pixels differ at 125% and 105,893 at 150%.

The scene is part of the regression checks, next to the color reference scene.
`tools/validate_text_specimen.sh` runs both on macOS and Linux. Hosted CI runs
SDL_GPU on Windows, and both backends on macOS (Metal) and Linux (software
Vulkan).

The numbers below come from Windows 10, Direct3D 12. Terms used:

- **Ink**: summed coverage of a line, in pixels. It measures how heavy text looks.
- **Sharpness**: how close covered pixels are to fully on or off; 1 is no
  intermediate gray.

Outside references used the same font files and strings: Chromium canvas
`fillText`, WPF (DirectWrite, grayscale), and FreeType's auto-hinter. The first
two are references, not targets, and they disagree with each other on step 5.

## Findings

![Text at 11, 13, 15 and 16 px, 100% scale, enlarged three times](assets/text-rendering-2026-12-22.png)

*11, 13, 15 and 16 px at 100%, enlarged three times. Left: Alicorn before step 3.
Middle: a prototype of steps 3 and 6. Right: Chromium.*

Severity: **high** is wrong or plainly visible in ordinary use, **medium** is
visible at common sizes or in common situations, **low** is small or rare.

| # | Issue | Severity | Backend | Scale |
| --- | --- | --- | --- | --- |
| 1 | Combining marks moved down instead of up. **Fixed.** | High | Both | All |
| 2 | A fallback glyph moves the baseline of its line. **Fixed.** | High | Both | All |
| 3 | x-height rounds down at 11, 13 and 15 px. **Fixed.** | High | Both | 100%; 12 px at 125% |
| 4 | Text under a fractional translation blurs. **Fixed at rest.** | Medium | Both | 125%, 150% |
| 5 | Light text on dark is thinner than Chromium's | Medium, a look decision | Both | All, most at 100% |
| 6 | Glyph coverage is about 5% off the exact shape | Medium | Both | All, most at 100% |
| 7 | Digits have different widths and cannot be made equal | Medium | Both | All |
| 8 | Underline and strikethrough thickness varies by line | Low | Both | 150% |
| 9 | Line spacing alternates by one pixel | Low | Both | Most sizes |
| 10 | Fixed-height controls and checkmarks ignore text scale | Medium | Both | Text scale 1.5 and 2 |
| 11 | Latin hinting is applied to CJK glyphs | Low | Both | Below 16 px |

**1. Combining marks.** Font offsets point up and layout points down, and
`text_run_build` added one to the other. `h` with U+0308 needs its mark raised
30 px at 100 px; it was lowered 30 px, into the letter. Common accents such as é
were right because the font has a single glyph for them. Fixed in
`runtime/text.odin` and covered by `runtime/text_mark_offset_test.odin`, which
fails with the old sign.

**2. Fallback baseline.** A line takes the largest ascent and descent of every
face in it. At 16 px, "Open" is 20.80 px high and its capitals are centered
exactly. "Open →", "Done ✓", "⌘K" and Chinese text are 21.28 px high with the
baseline 1.53 px lower, so the capitals sit 1.28 px below center. Two buttons
side by side do not line up if one has an arrow. An emoji-only line is shorter,
17.12 px, and sits 2.25 px high.

**3. x-height.** Hinting rounds the x-height to the nearest pixel. At 11, 13 and
15 px it falls from 5.46, 6.45 and 7.44 to 5, 6 and 7, which is 6–8% too small.
13 px text therefore has the same x-height as 12 px. FreeType gives 6, 7 and 8. A
prototype that rounds up from a fraction of 0.375, and scales capitals to match,
raised ink by 16% at 11 px, 13% at 13 px and 11% at 15 px with sharpness kept or
better. 12, 14 and 16 px barely changed. These figures include step 6.

This is the most useful change for status bars, address fields and tree rows.
Scratchpad sets 11 or 13 px in 46 places in its source.

**4. Fractional translation.** Glyphs are placed on whole pixels, then the
renderer adds `translation * scale` without rounding. A translation of 1 logical
pixel is 1.25 physical pixels at 125%:

| Scale | Sharpness, still | Sharpness, moved | Full-strength pixels |
| --- | ---: | ---: | --- |
| 125% | 0.813 | 0.678 | 9868 → 3420 |
| 150% | 0.840 | 0.687 | 15761 → 5920 |

100% and 200% do not change for whole logical pixels. Motion only blurs while it
moves. A drag preview can rest at such a position.

**5. Light text on dark.** Alicorn blends coverage in encoded sRGB, for both
polarities alike. Chromium adds a contrast curve for light text. Chromium's ink
divided by Alicorn's:

| Size at 100% | 11 | 12 | 13 | 14 | 15 | 16 | 18 | 20 | 24 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Light on dark | 1.64 | 1.50 | 1.53 | 1.42 | 1.50 | 1.38 | 1.32 | 1.32 | 1.27 |

Dark on light stays between 0.96 and 1.04. The light gap narrows to 1.27–1.12 at
200%. Chromium's curve depends only on text luminance and coverage: 0.2 becomes
0.51, 0.5 becomes 0.76, 0.8 becomes 0.91. In linear light, Alicorn's light text
on dark has 0.68–0.84 of its geometric coverage.

WPF makes no such distinction (0.98–0.99 between polarities), so today's look is
not wrong. It is thin at 11–13 px. Chromium's full curve also looks heavier and
softer, so a weaker curve may be the better choice.

**6. Coverage accuracy.** At 11–16 px the total error against the exact shape is
4.6–5.0% of ink, and the worst pixel is off by 41–75 of 255. Most of it comes from
flattening curves to within 0.25 px, not from the four sub-scanlines. At 16 px:

| Tolerance, sub-scanlines | Error | Worst pixel |
| --- | ---: | ---: |
| 0.25 px, 4 (today) | 4.95% | 59 |
| 0.05 px, 4 | 1.74% | 32 |
| 0.05 px, 16 | 1.07% | 11 |

A tolerance of 0.05 px makes about 65% more edges. Glyphs are cached, so each
pays once. Raster time was not measured.

**7. Digits.** The UI face's digits are 407 to 648 units wide, so a changing
number moves the text after it. The font has a tabular-figures feature (`tnum`);
`Text_Style` has no way to ask for it. The monospace face is a workaround.

**8. Underlines.** Both lines are 1 logical px at an unrounded position. At 150%
they cover 1 or 2 physical pixels depending on the line; 125% always gives 1 and
200% always gives 2. The font's own underline position and thickness are unused.

**9. Line spacing.** The bundled faces ask for 1.30 em, and each baseline rounds
alone. 12 px text at 100% alternates 15 and 16 px; 16 px alternates 20 and 21.
16 px at 125% is even.

**10. Text scale.** Default buttons, fields and checkboxes grow from 32 to 49.6 px
at a text scale of 2. The checkmark stays 12 px and icons stay 16 px. A height set
by the application does not grow: at 1.5 a 28 px button holds a 31.2 px line, and
at 2 a 41.6 px line, so the text clips.

**11. CJK hinting.** A CJK face that also has Latin letters gets hints from those
letters. 日 at 13 px in Noto Sans JP shrinks 5%. At 16 px and above the change is
at most 1%.

## Results

**Line box (finding 2).** The primary face sets the height and baseline of every
line. "Open", "Open →" and an emoji-only line are now all 20.80 px high at 16 px,
with the same baseline. Fallback ink can reach outside that box, so three rules
keep it readable:

- Ink bounds stay available and are used to find cut text and overlaps.
- Where fallback ink would touch the next line, the upper line gets just enough
  extra height.
- Text that fits its box is clipped at the sides only, so tall marks are painted.

Measured with the Windows fonts, in percent of the font size beyond the bundled
face's box:

| Script | Above | Below | Line pitch at 16 px |
| --- | ---: | ---: | ---: |
| Chinese, Japanese, Korean, Thai, Khmer, Tamil, Hebrew, emoji, arrows | 0 | 0 | 20.80 |
| Vietnamese with two accents | 4.7 | 0 | 20.80 |
| Hindi with stacked marks | 9.5 | 0 | 20.80 |
| Arabic, fully marked | 14.7 | 0 | 22.22 |
| Burmese | 5.2 | 15.9 | 24.17 |

**Small sizes (finding 3).** The x-height is 6, 7 and 8 px at 11, 13 and 15 px.
It never falls as the size grows from 6 to 48 px, and widths are unchanged.
Capitals grow with a raised x-height. From 20 device pixels up nothing changes.

**Resting position (finding 4).** A finished translation or a drag preview is
painted at the nearest whole device pixel. Everything that moves together is
shifted by the same amount. Layout keeps its fractional coordinates, and a moving
translation is not rounded.

### Scratchpad, before and after

Scratchpad `0ab87ed`, built twice with no change to its own sizes, SDL_GPU on
Windows. "Before" is Alicorn `e851360`. The display scale was set in the capture
build, so only the scale differs from a real monitor.

![Scratchpad's address field, status bar and settings, enlarged three times](assets/text-rendering-scratchpad-2026-12-22.png)

*Left: before. Right: after. From the top: address field at 100% and at 125%,
status bar at 100%, settings navigation at 100%.*

| Scale | What changes |
| --- | --- |
| 100% | Status bar (13 px) and settings navigation (15 px): lowercase one row higher. Address field (12 px): only tall letters such as `b` and `l`, one row higher |
| 125% | Address field: lowercase one row higher, drawn at 15 device pixels |
| 150% | Nothing |
| 200% | Nothing |

Nothing moved: only the tops of letters differ. The editor (16 px), tabs and file
tree are identical at every scale. The captures cover the light and charcoal
themes and settings. They contain no fallback glyphs, since the bundled monospace
face has its own arrows, and nothing at a fractional translation, so only the
tests above cover findings 2 and 4.

These captures also found a mistake the tests had missed: capitals at 26 and 32
device pixels had grown by one row. The size table now covers sizes up to 48 px.

## Leave alone

- **Backend agreement.** The SDL_GPU and WebGPU captures have no differing pixel
  at any scale, and each is within 1 code of the CPU composite.
- **Glyph placement.** Whole-pixel quads with four horizontal phases keep stem
  weight the same in every phase.
- **Dark text on light.** Its weight matches Chromium, and it is sharper: 0.675
  against 0.559 at 11 px. Vertical hinting does that, so keep it.
- **Vertical centering of the primary face.** Gaps above and below a capital
  differ by at most 1 px at 100% and 125%, 2 px at 150% and 3 px at 200%. Step 2
  protects this; a per-control offset would not.
- **Unhinted advances.** Line width does not jump with size or scale.
- **The plain `UNORM` target.** Changing to an sRGB target would lighten all text
  and every other blended edge.
- **One font and rasterizer everywhere.** No platform rasterizer is involved.
  Using one would end the agreement above.
- **Grayscale antialiasing.** LCD subpixel text needs an opaque known background
  and pixel order, which effects, rotation and translucent surfaces do not give.

## Order of work

Each step stands alone. The specimen's CPU composite follows the engine, so by
itself it proves backend agreement, not quality; each step needs the test named
here.

| Step | Change | Test |
| --- | --- | --- |
| 1 | Marks follow the font. **Done.** | `test_combining_marks_move_the_way_the_font_asks` |
| 2 | The primary face owns the line's ascent and descent. **Done.** | `runtime/text_line_box_test.odin` |
| 3 | Round the x-height up from 0.375 and scale capitals with it, below 20 physical px. **Done.** | `runtime/text_x_height_test.odin` and the specimen |
| 4 | Round a translation to physical pixels when it is at rest. **Done.** | `runtime/motion_resting_pixels_test.odin` and the specimen |
| 5 | Choose the weight of light text, then apply a coverage curve by text luminance | Coverage 0.5 in light and dark text reads back as the chosen values on both backends; dark text is unchanged |
| 6 | Flatten to 0.05 px. Measure raster time first | Worst pixel at 11–16 px against a 64-sub-scanline reference is at most 32; first-use raster time is recorded |
| 7 | A tabular-figures option on `Text_Style` | "111" and "000" have equal width with it and today's widths without it |
| 8 | Text scale reaches the checkmark; document `min_height` over fixed heights | Mark size at 1, 1.5 and 2; text fits its default control |
| 9 | Round line thickness and position to physical pixels, at least 1 | Every underline in a ten-line paragraph has the same thickness at all four scales |
| 10 | Round the line advance to physical pixels | Gaps between ten baselines are equal at all four scales. This changes paragraph heights |
| 11 | No Latin hints on CJK glyphs | 日 at 13 px keeps its unhinted height; Latin in the same face stays hinted |

Step 5 can be done by putting a few luminance levels in the glyph cache key,
which needs no shader change and keeps the backends equal, or as a curve in both
fragment shaders, which needs no extra atlas space. Do not change it yet. Compare
today's weight, a mild curve and one like Chromium's in Scratchpad's editor,
sidebar, status bar and settings. Step 3 already makes the smallest sizes heavier.

Outside this repository: AliKit's tree view sets its own text style, so an
application cannot choose its size. `Options` needs a text style next to
`row_height`.

`examples/15_webgpu_feasibility/renderer.odin` adds the font offset with the same
wrong sign as finding 1. Its text has no marks, so nothing shows.

## Not checked

- **macOS and Linux displays.** Before these fixes the scene passed on hosted
  Metal (no difference from the CPU composite) and on Linux software Vulkan
  (within 1 code), on both backends. That does not say how text looks on a
  physical display. Fallback fonts were measured on Windows only.
- **Browser WebGPU.** Only wgpu-native was read back.
- **Adapters that offer only sRGB surfaces.**
- **Chromium page text.** The reference is canvas text, which may be smoothed
  differently from text in a page.
- **Scrolling.** Whether text shimmers while scrolling was read in code, not
  measured.
- **Preference.** No one compared these images side by side for reading comfort.
