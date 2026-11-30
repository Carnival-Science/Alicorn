# Optional Twemoji fallback

`Twemoji-17.0.3.ttf` is embedded only by applications that import
`alicorn:emoji`. It is not loaded by Alicorn's default hosts.

- Artwork source: [jdecked/twemoji 17.0.3](https://github.com/jdecked/twemoji/tree/v17.0.3), commit `b6b55fef1e8636b540a6d016a4729ca8cdf2e60b`.
- Font build: [poppingmoon/twemoji-colr](https://github.com/poppingmoon/twemoji-colr/releases/tag/v0.7.0%2B2026.09.09), release `v0.7.0+2026.09.09`, release commit `92fb18cf8fe9b2f9942da86de9da383fe090d965`.
- Format: TrueType outlines with COLRv0/CPAL v0 layers and GSUB sequence substitutions.
- Size: 2,695,116 bytes.
- SHA-256: `1a04f7bd9bd74434797e61b48b6e00f07740dd98458d9d6f8927a039bc17688c`.
- Artwork license: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); see `LICENSE-GRAPHICS`.
- Font-builder source license: Apache-2.0; see `LICENSE-BUILD`.

The format choice is deliberate: Alicorn's current color atlas rasterizer supports
COLRv0 layers. The candidate COLRv1 build was not used because Runa does not yet
apply the transforms used by much of that artwork.

Attribution: **Twemoji by Twitter, Inc. and contributors**, from
[jdecked/twemoji 17.0.3](https://github.com/jdecked/twemoji/tree/v17.0.3),
adapted to a COLRv0 TrueType font by the Twemoji COLR project. Licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). No endorsement is
implied.
