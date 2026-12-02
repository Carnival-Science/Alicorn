# Deterministic color emoji through Alicorn's text stack

**Research date:** 2026-11-30

**Alicorn revision inspected:** `21c156e97e32c05ff53b58035a9c7271986675dc` (`master`)

**Runa base:** upstream v1.5.3, `5c7ebb628100ecb28b6117d735a5bf080939f71e`, with Alicorn-local integration changes.

## Recommendation

**GO for an opt-in bundled Twemoji fallback, using the existing Runa/Alicorn font path.** No emoji widget or separate renderer is needed. Runa selects fallback faces per grapheme, shapes mandatory `ccmp` substitutions, and rasterizes supported COLRv0 paint layers to RGBA. Alicorn's text renderers preserve those colors.

### Implementation follow-up (2026-11-30)

The initial worktree font was rejected: although labelled Twemoji 17.0.3, it was COLRv1-only and used transforms this Runa revision does not apply. The implementation now uses the pinned [poppingmoon Twemoji COLR v0.7.0+2026.09.09 release](https://github.com/poppingmoon/twemoji-colr/releases/tag/v0.7.0%2B2026.09.09), built from [jdecked/twemoji 17.0.3](https://github.com/jdecked/twemoji/tree/v17.0.3). Full source commits, format, size, SHA-256 and attribution are recorded beside the asset in [`assets/fonts/emoji/README.md`](../../assets/fonts/emoji/README.md).

The optional `alicorn:emoji` package embeds and registers one shared face for UI and monospace fallback roles. Alicorn's default hosts do not load it. Three package tests verify idempotent registration and fallback order, multicolor Runa RGBA atlas output, and original Unicode/grapheme-caret preservation for representative emoji. An opt-in `--emoji-validation` mode renders through SDL_GPU and checks chromatic pixels from GPU readback. Scratchpad and WebGPU dogfood are separate acceptance checks.

This validates the pinned release artifact and representative sequences. It does not establish complete Emoji 17 sequence coverage, visual identity to each source SVG, bit-for-bit reproducible font generation, or identical output on every host.

### Native Metal GPU readback (2026-11-30)

The SDL_GPU `--emoji-validation` executable passed on a native macOS host using Cocoa and Metal. At a 2× display scale (1280×960 drawable), GPU readback found 1,585 chromatic pixels. The same fixture passed on Windows with SDL_GPU explicitly forced to `direct3d12`; at 640×480 logical pixels and 1× scale, readback also found 1,585 chromatic pixels. Both runs reported `Alicorn SDL_GPU Twemoji color emoji readback: PASS`. The fixture renders representative emoji sequences and confirms that the selected bundled Twemoji face reaches each native color-glyph path. It is not a full visual comparison against source SVG artwork or a complete Emoji 17 sequence-coverage test.

The release owner also reports that fractional-DPI and live screen-reader checks passed on 2026-12-01. These physical checks were not independently repeated during the D3D12 run.

## Existing Alicorn and Runa support

Alicorn owns SFNT bytes and stable face identities. `font_file_load_bytes` validates and retains a deduplicated file; `font_face_load` parses a face; `font_face_add_fallback` adds it to a selected UI or monospace fallback stack. The Runtime limits the registry to 64 MiB of font files, 64 files, and 32 faces. Adding a fallback advances that role's fallback generation, allowing previously unresolved retained text in that role to be reshaped. See [Runtime font registration](../../runtime/image_assets.odin), [font fallback ownership](../../runtime/text.odin), and [Unicode font fallback](../unicode-font-fallback.md).

Runa assigns one face to a complete extended grapheme cluster, requiring cmap coverage for every non-ignorable scalar. It keeps modifiers, variation selectors, keycaps, regional indicators, and ZWJ sequences together. It prefers a color face for default emoji presentation and VS16, and honors VS15 as text presentation. The bundled UCD `emoji-data.txt` is Unicode 17.0, matching the proposed Twemoji 17 source. Runa always applies `ccmp`, `locl`, and `rlig`; `ccmp` is not disabled by ordinary discretionary-ligature settings. These rules support the intended path, but cmap coverage alone does not prove that a specific sequence has a corresponding color glyph/GSUB substitution. See [Runa's fallback selection](../../third_party/Runa/runa.odin), [mandatory shaping features](../../third_party/Runa/shape/shape.odin), and [vendored UCD data](../../third_party/Runa/tools/ucd/emoji-data.txt).

Runa parses COLRv0 and CPAL palettes, and a subset of COLRv1 paint graphs. Its COLRv1 walker understands solid fills, glyph masks, layer stacks, gradients, composites, and transform nodes. The brush-aware rasterizer evaluates gradients and blend modes; however, the current walker treats transforms as pass-through, so their affine values are ignored. Both color raster paths obtain outlines from TrueType `glyf`/`loca`. Runa detects `sbix`, `CBDT`, and `CBLC` table presence but does not rasterize those bitmap formats. See [COLR v0 parsing](../../third_party/Runa/parse/colr.odin), [COLRv1 paint walking](../../third_party/Runa/parse/colr_v1.odin), [COLRv1 brushes](../../third_party/Runa/parse/colr_brush.odin), [COLRv1 rasterization](../../third_party/Runa/raster/color_brush.odin), and [color-format limitations](../unicode-font-fallback.md#color-glyph-formats).

The common desktop font setup installs bundled fonts and then system fallbacks. A bundled Twemoji face should be inserted into this shared stack before platform emoji fallbacks, so the selected artwork is consistent. This would cover the SDL_GPU and native SDL/WebGPU hosts. Browser WebGPU currently has bundled defaults only, so the emoji font must be included in the browser's opt-in asset path too; local system-font discovery cannot provide browser parity. Both UI and monospace roles need the face if emoji should render consistently in labels, controls, code-like text, and editor content. See [desktop font seeding](../../host/fonts/fonts.odin) and [default font loading](../../runtime/default_fonts.odin).

## Candidate assessment

| Candidate | What the primary source establishes | Runa compatibility / limitation |
|---|---|---|
| [Mozilla `twemoji-colr` v0.7.0 release](https://github.com/mozilla/twemoji-colr/releases/tag/v0.7.0) | Latest listed release; the asset page lists `Twemoji.Mozilla.ttf` at 1.41 MB, uploaded 2022-10-28. The release says it was updated to Twemoji 14. | Its tagged `layerize.js` writes COLR v0 and CPAL v0 and constructs GSUB `ccmp` ligatures for regional-indicator pairs and emoji ZWJ sequences. Runa supports those tables and the mandatory `ccmp` path. Confirm the actual TTF has `glyf` and `loca`, parses in this vendored Runa, and produces RGBA pixels before adopting it. It is a feasibility fixture, not a current-repertoire asset. |
| [jdecked/twemoji v17.0.3](https://github.com/jdecked/twemoji/releases/tag/v17.0.3) | The release identifies commit `b6b55fe`; its README says Twemoji 17.0 implements Unicode 17.0 / Emoji 17.0 and provides general-interchange emoji artwork. SVG files are part of the tagged repository. | Current art source, not a ready-made COLR font. It is a viable pinned build input. Sequence glyph mapping, GSUB substitutions, all source SVG constructs, and complete RGI coverage still need conversion and validation. |
| [Google `nanoemoji` v0.15.1](https://github.com/googlefonts/nanoemoji/releases/tag/v0.15.1) | Current release at research time; the release identifies commit `5e6281b`. Its README documents COLRv0 and COLRv1; the configuration exposes `glyf_colr_0`. | A plausible current COLRv0 generator. Use `glyf_colr_0` explicitly, not the README's example/default `glyf_colr_1`. Twemoji's hyphenated codepoint asset names and the complete sequence-to-glyph map need a pinned adapter/configuration. This repository does not publish a finished v17 Twemoji font or prove the full Twemoji sequence corpus builds correctly. |

The Mozilla generator evidence is direct: [`layerize.js` at v0.7.0](https://github.com/mozilla/twemoji-colr/blob/v0.7.0/layerize.js) emits `COLR version=0`, `CPAL version=0`, and `GSUB` ligatures assigned to `ccmp`; [`Gruntfile.js`](https://github.com/mozilla/twemoji-colr/blob/v0.7.0/Gruntfile.js) asks FontForge for TTF output. The tagged [source-version file](https://github.com/mozilla/twemoji-colr/blob/v0.7.0/twe-svg.zip.version.txt) explicitly identifies the embedded artwork as the v14.0.1 SVG directory. The TTF extension and FontForge TTF target make `glyf`/`loca` likely, but do not substitute for reading the shipped binary's SFNT table directory.

### Selected Twemoji 17.0.3 artifact

`assets/fonts/emoji/Twemoji-17.0.3.ttf` is the `TwemojiMozilla.ttf` asset from the pinned poppingmoon release, not the incompatible COLRv1-only candidate described during initial investigation. It is 2,695,116 bytes with SHA-256 `1a04f7bd9bd74434797e61b48b6e00f07740dd98458d9d6f8927a039bc17688c`. Font inspection confirmed TrueType `glyf`/`loca`, COLR v0, CPAL v0, GSUB sequence substitutions, 4,022 color bases and 14,579 glyphs. Runa tests confirm it parses, shapes representative sequences, and produces multicolor RGBA atlas pixels for both UI and monospace roles.

The rejected COLRv1 candidate remains a useful negative finding: it had 4,009 color bases, and 2,974 paint graphs contained transforms that Runa does not apply. The selected COLRv0 asset avoids that renderer gap. CPU atlas tests establish actual Runa output for representative sequences, and the native Metal readback above verifies chromatic pixels from SDL_GPU. A visual comparison to source SVG artwork remains separate.

## Rebuilding current Twemoji reproducibly

The source artwork is pinned to the `jdecked/twemoji` v17.0.3 tag and its full commit SHA in the asset notice. The output binary is also pinned by SHA-256. The exact upstream font-generation environment has not been reconstructed, so those pins establish artifact provenance and integrity, not bit-for-bit reproducibility from source.

There are two plausible build routes:

1. **Update the Mozilla layerizer input.** Its v0.7.0 tree includes the source zip, `extras`, and `overrides`; the layerizer turns multi-codepoint files into color glyphs and `ccmp` rules. The current jdecked SVG set may fit the filename convention, but the old parser has not been run against v17 artwork. Test every SVG construct and sequence, and review old overrides/extras against the current source before using this route.
2. **Build with nanoemoji.** The official tool supports `glyf_colr_0` and can compile SVG glyph sources. Build a deterministic source-to-glyphmap adapter for Twemoji's filenames and sequences, choose COLRv0 explicitly, and verify that all Twemoji RGI sequence entries get the required GSUB mapping. The tool's existence and format support establish feasibility, not a ready-made Twemoji build.

Neither inspected upstream path currently proves bit-for-bit reproduction of a v17 font. The Mozilla v0.7.0 Makefile uses `npm install`; its `package.json` uses semver ranges such as `grunt-webfonts: ^4.0.2`, and the tagged tree has no npm lockfile. It also depends on ambient Node/npm, FontForge, Perl, Python, and TTX/fontTools versions. Its embedded source zip is pinned, but the toolchain is not. Nanoemoji's README likewise demonstrates installation in a Python virtual environment but does not by itself pin the full build environment for Alicorn.

To make the chosen pipeline reproducible, record the full source commit and archive SHA-256; pin the generator and every transitive build dependency; pin the interpreter and native tools (if used); pin configuration, patch files, and glyphmap generation; normalize timestamps and other build metadata; and build twice in clean environments to compare output SHA-256. Also record the final font SHA-256 in the asset notice. Until that two-build check passes, call the source/version pinned and the build repeatable by procedure—not bit-for-bit reproducible.

## Licensing and attribution

- Twemoji's [v17.0.3 README](https://github.com/jdecked/twemoji/blob/v17.0.3/README.md) separates MIT-licensed project code from CC BY 4.0 graphics. The [graphics license](https://github.com/jdecked/twemoji/blob/v17.0.3/LICENSE-GRAPHICS) requires appropriate credit, a license link, and an indication of changes, without implying endorsement. The README says attribution in a project README or About section is an acceptable location.
- Mozilla's [license file](https://github.com/mozilla/twemoji-colr/blob/v0.7.0/LICENSE.md) states Apache-2.0 for its generator code and CC BY 4.0 for the Twemoji artwork. Converting the artwork into font outlines does not remove the artwork attribution requirement.
- Nanoemoji's [repository license](https://github.com/googlefonts/nanoemoji/blob/main/LICENSE) is Apache-2.0. That covers the build tool; it does not replace the Twemoji artwork license on generated glyphs.

Suggested asset attribution (adjust the source version and any patches to match the built artifact):

> Emoji artwork: Twemoji by Twitter, Inc. and contributors, sourced from [jdecked/twemoji v17.0.3](https://github.com/jdecked/twemoji/tree/v17.0.3), adapted into a COLRv0 font for Alicorn. Licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

Keep this notice adjacent to the font and in an application-visible third-party notices location. If assets are changed beyond format conversion, describe the changes accurately.

## Remaining acceptance gates

1. **Unicode breadth:** expand coverage beyond the current representative corpus, including newly added Emoji 17 sequences. Verify intended font substitutions; do not infer complete sequence support from cmap coverage.
2. **Text consumers:** exercise labels, Buttons, text fields and the Scratchpad editor. Check wrapping, line metrics, caret movement, grapheme deletion, selection, clipboard, syntax-style spans, and that accessibility exposes the original Unicode text.
3. **GPU/host matrix:** Metal and D3D12 SDL_GPU readback are verified above. Native WebGPU and browser WebGPU with the opt-in font remain untested; confirm the bundled face is selected rather than masked by a system fallback before claiming support there.
4. **Cost:** record executable size delta, retained font bytes, first-use rasterization latency, color-atlas growth and settled idle.
5. **Build reproducibility:** the asset and source commits are pinned, but the font-generation toolchain has not been reconstructed. Pin its environment/configuration and compare two clean builds before claiming bit-for-bit reproducibility.

The `emoji` and `host/fonts` test suites pass, including Runa RGBA atlas inspection. The SDL_GPU validation executable passed native Metal and Windows D3D12 color readback as recorded above. Native/browser WebGPU validation, full sequence coverage, cold-load and memory profiling, broader application text-consumer checks, and a source-art visual comparison remain unverified. Keep the feature opt-in and experimental until those boundaries are addressed.

## Source references

### Alicorn and vendored Runa

- [Runa vendoring/version record](../../third_party/Runa/README.md) and [Alicorn integration changelog](../../third_party/Runa/CHANGELOG.md)
- [Runa COLR parser](../../third_party/Runa/parse/colr.odin), [COLRv1 walker](../../third_party/Runa/parse/colr_v1.odin), [brush parser](../../third_party/Runa/parse/colr_brush.odin), [COLRv0 rasterizer](../../third_party/Runa/raster/color.odin), [COLRv1 rasterizer](../../third_party/Runa/raster/color_brush.odin), and [glyph raster dispatch](../../third_party/Runa/runa.odin)
- [Runa grapheme fallback and emoji-face preference](../../third_party/Runa/runa.odin), [mandatory `ccmp` shaping](../../third_party/Runa/shape/shape.odin), and [Unicode 17 emoji data](../../third_party/Runa/tools/ucd/emoji-data.txt)
- [Alicorn font file/face API](../../runtime/image_assets.odin), [fallback ownership and invalidation](../../runtime/text.odin), [default faces](../../runtime/default_fonts.odin), [desktop fallback seeding](../../host/fonts/fonts.odin), and [font fallback guide](../unicode-font-fallback.md)

### Official upstream references

- Mozilla: [repository](https://github.com/mozilla/twemoji-colr), [latest release](https://github.com/mozilla/twemoji-colr/releases/tag/v0.7.0), [tagged build logic](https://github.com/mozilla/twemoji-colr/blob/v0.7.0/layerize.js), [Makefile](https://github.com/mozilla/twemoji-colr/blob/v0.7.0/Makefile), [source version](https://github.com/mozilla/twemoji-colr/blob/v0.7.0/twe-svg.zip.version.txt), [license](https://github.com/mozilla/twemoji-colr/blob/v0.7.0/LICENSE.md)
- Twemoji: [v17.0.3 release](https://github.com/jdecked/twemoji/releases/tag/v17.0.3), [tagged README and Unicode version](https://github.com/jdecked/twemoji/blob/v17.0.3/README.md), [MIT code license](https://github.com/jdecked/twemoji/blob/v17.0.3/LICENSE), [CC BY 4.0 graphics license](https://github.com/jdecked/twemoji/blob/v17.0.3/LICENSE-GRAPHICS)
- Google nanoemoji: [v0.15.1 release](https://github.com/googlefonts/nanoemoji/releases/tag/v0.15.1), [README and color-format support](https://github.com/googlefonts/nanoemoji/blob/main/README.md), [format configuration](https://github.com/googlefonts/nanoemoji/blob/main/src/nanoemoji/config.py), [Apache-2.0 license](https://github.com/googlefonts/nanoemoji/blob/main/LICENSE)
- [OpenType COLR table specification](https://learn.microsoft.com/en-us/typography/opentype/spec/colr)
- [Unicode Emoji 17.0, UTS #51](https://www.unicode.org/reports/tr51/tr51-29.html)
