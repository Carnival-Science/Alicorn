# Bundled fonts

Alicorn's Runtime embeds these variable TrueType fonts as its default UI and
monospace faces. The binaries are unmodified. Their `wght`
axes are selected through `Text_Style.font_weight` and are applied consistently
to shaping, intrinsic layout, and glyph rasterization. Separate italic variable
faces support `Text_Style_Span` without synthetic slanting.

Each family has its own OFL notice in this directory. Keep the corresponding
license file with its font if distributing the font separately. Color emoji is
an optional package and has its own font and notices under `emoji/`.

## Atkinson Hyperlegible Next

- Source: <https://github.com/googlefonts/atkinson-hyperlegible-next>
- Upstream revision: `7925f50f649b3813257faf2f4c0b381011f434f1`
- File: `AtkinsonHyperlegibleNext-Variable.ttf` (upstream: `AtkinsonHyperlegibleNext[wght].ttf`)
- SHA-256: `5a455d1cfa099b601ab70751bb9673e8fe1854dc4500c80e1a220d0d75e31745`
- Italic file: `AtkinsonHyperlegibleNext-Italic-Variable.ttf` (upstream: `AtkinsonHyperlegibleNext-Italic[wght].ttf`)
- Italic SHA-256: `ce9cffed32742ad2d9238c561a93220385e5934cdc02b8eb4097a50efa957dc6`
- License: `OFL-Atkinson-Hyperlegible-Next.txt`

## Atkinson Hyperlegible Mono

- Source: <https://github.com/googlefonts/atkinson-hyperlegible-next-mono>
- Upstream revision: `154d50362016cc3e873eb21d242cd0772384c8f9`
- File: `AtkinsonHyperlegibleMono-Variable.ttf` (upstream: `AtkinsonHyperlegibleMono[wght].ttf`)
- SHA-256: `5ce8b1698d1ded7dff2178c1a3ad159470085a58ea239e8b2cb88f4fb4a6f646`
- Italic file: `AtkinsonHyperlegibleMono-Italic-Variable.ttf` (upstream: `AtkinsonHyperlegibleMono-Italic[wght].ttf`)
- Italic SHA-256: `e18f523877530e4abe229df6a36d394326254da488a7f5ab9b7b5ea8f780cd4`
- License: `OFL-Atkinson-Hyperlegible-Mono.txt`

These families cover many Latin-based languages but not every writing system.
The SDL/GPU host can add local platform fallbacks, and Runa selects a face for
each complete grapheme cluster before shaping. For deterministic color emoji,
applications can import the optional `alicorn:emoji` package; see
[`docs/unicode-font-fallback.md`](../../docs/unicode-font-fallback.md).
