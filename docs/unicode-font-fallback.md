# Unicode font fallback

## Current implementation

Applications register fonts through Alicorn's Runtime-owned font-file and face
registry. `font_file_load_bytes` copies and deduplicates SFNT/TTC bytes;
`font_face_load` retains a stable `Font_Face_ID` and a stable-address Runa face
for the Runtime lifetime. Each text role can hold an ordered list of these
faces. A Runtime holds at most 64 files and 32 faces, one file of at most
64 MiB, 128 MiB of copies and 512 MiB of mappings. `font_registry_stats` reports
use and why any font was rejected.

### How font files are held

| Source | Storage |
| --- | --- |
| Installed system font | Mapped read-only |
| Bytes from the application (`font_file_load_bytes`, `alicorn:emoji`) | Copied |
| Any other font file a host reads | Copied |
| Bundled faces and `font_load_bytes` role fonts | Copied |
| Browser | Bundled faces only |

A mapped file's pages belong to the file cache: they are not private memory,
every Runtime and process that maps the file shares them, and they are read in
only as they are used. A mapping is not a snapshot, so only files the system
manages are mapped:

- macOS: under `/System/Library/`.
- Windows: under the Windows font directory. Per-user fonts are copied.
- Linux: under `/usr/share/fonts/` or `/nix/store/`.

On macOS and Linux the resolved file must also be owned by the superuser and
writable by nobody else; some container images ship world-writable fonts, which
are therefore copied. Truncating a mapped file there faults the process on
its next read; package managers replace fonts by renaming over them, which
leaves the old mapping intact. Windows refuses to truncate or delete a mapped
file, so a system font cannot be removed while an application that drew with it
is running.

A custom host that maps a file itself registers it with
`text_engine_font_file_adopt`, which calls the host's release proc when the
Runtime is destroyed.

Runa chooses a single face for each extended grapheme cluster. A candidate must
have cmap entries for each non-ignorable scalar in that cluster; combining
sequences, variation selectors, modifiers, keycaps, flags, and ZWJ text are not
split across faces. Adjacent clusters with compatible face, script, and style
are shaped together, so contextual shaping such as Arabic joining is retained.
This is cmap coverage, not proof that the font has a color-glyph substitution
for every emoji sequence. When no candidate covers a cluster, the primary face
shapes it as one unit and the retained text run records unresolved coverage.

### Line height and baseline

The primary face of the text's role sets the height and baseline of every line,
whatever faces the line uses. A fallback glyph therefore never moves the text
beside it, and labels with and without a symbol line up. A line made only of
fallback glyphs has the same box.

Fallback ink may reach outside that box:

- Around the bundled UI face it stays inside for Chinese, Japanese, Korean, Thai,
  Khmer, Tamil, Hebrew and emoji in the Windows fonts.
- Vietnamese capitals with two accents, fully marked Arabic, stacked Devanagari
  and Burmese go over by 5% to 16% of the font size. Where such ink would touch the next line, the upper line gets just
  enough extra height. Baselines inside each line stay put.
- A control or clipped text whose box holds all its lines clips only its sides,
  so these marks are painted. An ancestor's clip still applies.

`Node_Presentation.text_cut` reports text whose lines do not fit its box and
whose ink is cut.

### Adding faces later

Appending a fallback face advances that font role's fallback generation.
Only retained runs for that role that previously had unresolved coverage are
reshaped; resolved runs and text in the other role remain valid. Prepending a
preferred fallback also advances a role-specific priority generation, so every
retained run for that role is reshaped: an existing lower-priority fallback may
have resolved a cluster that the newly preferred face should now own. Normal
font replacement still uses the existing full font generation.

## Platform fallbacks load per need

Desktop hosts read a platform face the first time some text needs it. Startup
reads the bundled faces only, and an application whose text they cover never
reads a system font.

The seeding lives in `alicorn:host/fonts`; `load_default_fonts` is the single
entry point that installs the bundled faces and arms per-need resolution. The
SDL_GPU reference host, `ui.run`'s native path, and the hosted SDL3/WebGPU path
(`ui/webgpu.run`) all call it, so both desktop backends resolve text the same
way. The browser `ui/webgpu.run` path loads bundled defaults only: a browser
cannot read local font files, and a DOM/network font source is a separate
feature.

When shaping finds a grapheme cluster that no loaded face covers, or an
emoji-presentation cluster that no loaded color face draws, the host loads the
first candidate that covers it and the run is shaped again in the same call.
Text therefore measures correctly the first time it appears, in labels, text
fields and IME preedit alike. Each cluster is asked about once; a face that
cannot be read or parsed is not tried again.

| Platform | Candidates, in rank order |
| --- | --- |
| Windows | Segoe UI (`.UI`) or Consolas (`.Monospace`); DirectWrite's face for the user's Han locale, then Japanese, Simplified Chinese, Traditional Chinese, Korean, Arabic and emoji samples; Noto Sans JP (`.UI`), where installed |
| macOS | SF NS (`.UI`), SF NS Mono (`.Monospace`); Hiragino Sans (Japanese), Hiragino Sans GB (Chinese), AppleGothic (Korean); SF Arabic |
| Linux | Fontconfig's `sans-serif` (`.UI`) and `monospace` faces covering the UI arrows; its `sans-serif` face for Japanese, Simplified Chinese, Traditional Chinese, Korean and Arabic; its `emoji` face, then Twemoji Mozilla, Noto Emoji and Symbola |

On macOS and Linux the Chinese, Japanese and Korean faces are ranked by the
user's languages (the system language list on macOS; `LC_ALL`, `LC_CTYPE` and
`LANG` on Linux), Japanese first when the list names none of them. Each script
face is consulted only for clusters in its own Unicode blocks, so asking about
an emoji does not read a CJK font. Neither the language list nor Fontconfig is
asked until some text first needs a face.

Faces sit in the font stack in this rank order whichever text arrived first.
Two are loaded ahead of the face a cluster asked for, so that shared characters
do not change face later: the role's general face, and the face with the user's
preferred forms (for Han text on Windows; for any Chinese, Japanese or Korean
text on macOS and Linux). A face that does have to be inserted ahead of a loaded
one marks that role's resolved runs for reshaping.

Faces registered before the resolver is armed (for example from
`on_initialize`) stay ahead of the platform faces; later application faces
follow them, and `prepend=true` still puts a face first.

The load is synchronous on the shaping thread, so the first text that needs a
large face costs one long frame (see the
[measurements](benchmarks/font-fallback-per-need-2026-12-14.md)). An application
whose first screen is known to need them can pay at startup instead by calling
`load_system_fallback_fonts(rt)` from `on_initialize`, or by passing `.Eager` to
`load_default_fonts` in its own host.

On Windows the mapping accepts only DirectWrite local-file loaders;
remote/cloud-backed mappings are skipped so copying a face cannot trigger a
synchronous font download. Mappings whose DirectWrite em scale is not 1 are also
skipped, because the current face-stack API does not yet carry per-face scaling.
This is a bounded candidate list, not a
general resolver for arbitrary later scripts or document languages.

### Limits on macOS and Linux

- macOS has no system color emoji here. Apple Color Emoji is larger than the
  font registry accepts and stores `sbix` bitmaps, which are not drawn. Use
  [`alicorn:emoji`](#optional-deterministic-color-emoji); without it emoji
  render as `.notdef`.
- macOS has no Traditional Chinese face here, so it gets Japanese or Mainland
  glyph forms. PingFang, the system's own Chinese face, uses an outline format
  (`hvgl`) the shaper cannot read.
- macOS ideographs come from the user's first Chinese, Japanese or Korean face
  where it has them. With no such language listed, Chinese text takes shared
  characters from the Japanese face and the rest from Hiragino Sans GB.
- Linux draws whatever Fontconfig finds, so coverage depends on what is
  installed. A `CBDT` color font, which is how many distributions package Noto
  Color Emoji, cannot be drawn and is passed over for the next emoji family.
- Other scripts, such as Hebrew, Thai and Devanagari, have no platform face on
  macOS or Linux unless the general face covers them.

## Optional deterministic color emoji

Applications that need the same color emoji artwork across machines can import
`alicorn:emoji` and call `load_twemoji_fallback` from `ui.run`'s
`on_initialize` callback:

```odin
import alicorn "alicorn:runtime"
import emoji "alicorn:emoji"

initialize :: proc(app: ^App, rt: ^alicorn.Runtime) {
	app.emoji_ready = emoji.load_twemoji_fallback(rt)
}
```

The package registers one shared Twemoji 17.0.3 face ahead of later platform
fallbacks for both UI and monospace roles. It works whether it runs before or
after default font seeding. The Unicode string remains unchanged; selection,
clipboard, accessibility text, grapheme navigation, and editing continue to
use Alicorn's normal text path. A failed load returns `false`, so applications
can report an initialization failure or continue without the optional face.

The bundled font is not part of the default host assets: importing
`alicorn:emoji` adds about 2.7 MB to that application's executable, and each
Runtime that loads it retains one copy. Its COLRv0 format uses Runa's existing
RGBA atlas path. This is a deterministic asset fallback, not proof that every
Unicode emoji sequence has a corresponding ligature. The current acceptance
corpus covers basic emoji, mixed text, skin tones, family/profession ZWJ
sequences, flags, keycaps, variation selectors, and several joined emoji.
See [`assets/fonts/emoji/README.md`](../assets/fonts/emoji/README.md) for the
artifact hash, source, and licenses.

### The U+22EF midline-ellipsis case

The bundled Atkinson faces do not cover U+22EF HORIZONTAL MIDLINE ELLIPSIS.
Before the shared seeding, the hosted WebGPU host loaded bundled defaults only
and shaped it as `.notdef` (glyph 0), while the reference host resolved it
through an optional system face (on the validation machine, `NotoSansJP-VF.ttf`)
and reported a real glyph. That was an initialization-parity gap, not a Runa
coverage bug: the same codepoint resolves identically once both hosts build the
same stack. The inspector now records `faces=[...] unresolved=...` on text runs
and `text fallback glyphs: ... face=N gid=N` for fallback glyphs, so a capture
bundle proves the choice without a screenshot.

That fix is not a promise that every system covers the codepoint. `segoeui.ttf`
does not contain U+22EF either, so a machine without a covering optional face
still boxes a text glyph. Controls whose meaning is "more actions" should not
depend on font coverage at all: use the semantic `More_Horizontal` icon
(`icon_button(ui, "More actions", .More_Horizontal, ...)`) instead of the
character. General system-font coverage remains follow-up work; it is not
solved by bundling a second font here.

Scratchpad continues to own the selected editor font preference. Alicorn owns
font-file/face lifetimes, fallback registration, and retained text invalidation.
Runa owns grapheme selection, script/style run shaping, glyph metrics, and
rasterization.

## Color glyph formats

Runa rasterizes COLRv0 and its implemented subset of COLRv1 paint graphs into
RGBA atlas pages. Alicorn's GPU text path keeps those atlas RGB values intact
while applying paint opacity. Monochrome glyph masks continue to receive the
syntax/UI text color.

Runa can inspect table presence for `COLR`, `CPAL`, `sbix`, `CBDT`, and `CBLC`,
but table detection does not imply raster support. `sbix` bitmap strikes and
`CBDT`/`CBLC` bitmap glyph data are not decoded yet. On Windows, DirectWrite
fallback can use system emoji when the selected face uses supported COLR data.
On Linux a system emoji face is used when Fontconfig finds a COLR or outline
one. Finding Apple Color Emoji or a `CBDT` Noto Color Emoji does not make its
`sbix` or `CBDT`/`CBLC` glyphs drawable by Runa.

### Bitmap-font implementation investigation

The two bitmap families need bounded parsers and image-to-glyph placement;
they are not interchangeable with COLR paint graphs:

- `sbix` stores per-glyph image records in pixel-size strikes, with origin
  offsets and image tags such as PNG, JPEG, and TIFF. It also has `dupe` and
  `mask` records, whose references and blend modes need explicit handling.
  Apple Color Emoji uses this table; see the [Apple `sbix` reference](https://developer.apple.com/fonts/TrueType-Reference-Manual/RM06/Chap6sbix.html).
- `CBDT` data is located by `CBLC` strike/index subtables. It can store
  premultiplied BGRA pixels or PNG glyph images and carries strike-specific
  glyph metrics. Google's Noto Color Emoji uses CBDT/CBLC; see the [OpenType
  CBDT specification](https://learn.microsoft.com/en-us/typography/opentype/spec/cbdt).

Runa's existing `Color_Bitmap` and Alicorn RGBA atlas already provide a bounded
CPU-raster-to-GPU path, so this does not call for a new shader or platform
glyph renderer. A future Runa patch should parse glyph records with strict
table, offset, strike, decoded-dimension, and allocation bounds; choose the
closest usable strike; and return bitmap bearings alongside RGBA pixels.
Noto's premultiplied BGRA data must be converted to the straight-alpha format
used by Runa's color atlas compositor (or the atlas blend contract must be
changed consistently). PNG decoding can reuse an existing decoder if its
format and allocation limits fit Runa's dependency contract. A sensible first
increment is PNG-backed CBDT/CBLC plus `sbix` PNG and `dupe`; defer JPEG/TIFF,
`sbix` masks and PDF records until their decoding and blend semantics are
needed. Glyphs without a matching bitmap strike should continue through the
existing outline/COLR paths. The atlas key must continue to include face ID,
glyph ID, and raster size so bitmap strikes and vector glyphs cannot collide.

## Validation and remaining work

- Runa unit tests cover CJK, combining sequences, text/emoji variation
  selectors, modifiers, ZWJ, keycap, flag, unsupported-cluster behavior,
  UTF-8 source byte boundaries, and adjacent Arabic script runs.
- Alicorn tests cover targeted refresh when registered fallback coverage is
  added. Windows native tests verify DirectWrite CJK selection and color emoji
  atlas output when the OS provides a compatible COLR face.
- `host/fonts` tests verify per-need loading over repository fonts on every
  platform (nothing read for covered text, rank order independent of text order,
  one request per uncovered cluster, color presentation, first-frame layout and
  IME preedit), and that on the running machine per need covers what the eager
  stack covers.
- They also verify that both desktop host initializations build the same face
  stack and resolve U+22EF to the same face and glyph (or record unresolved
  `.notdef` coverage when the machine has no covering system face).
  Runtime tests pin the inspector's `faces=`/`unresolved=` and fallback-glyph
  provenance, and the icon tests pin the font-independent `More_Horizontal`
  control.
- Native Windows launch/build and visual checks still need to be recorded on
  supported Windows versions. Verify the emoji RGBA colors, alpha, syntax-color
  interaction, wrapping, caret/source-byte behavior, and detached windows.
- CoreText discovery on macOS, system faces for further scripts,
  document-language-aware Han preference, dynamic asynchronous lookup, non-unit
  DirectWrite scaling, `hvgl` outlines, and `sbix`/`CBDT`/`CBLC` rasterization
  remain follow-up work.
