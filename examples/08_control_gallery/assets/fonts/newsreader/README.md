# Newsreader display family

The Control Gallery's Paper treatment uses these two variable TrueType faces
for its theme-bound `.Display` role. The fonts are copied from the upstream
Newsreader repository at commit
[`cfcb4f7af0e52c25e8df2a2431814c8e5fe2e155`](https://github.com/productiontype/Newsreader/tree/cfcb4f7af0e52c25e8df2a2431814c8e5fe2e155).

| Local file | Upstream file | Bytes | SHA-256 |
| --- | --- | ---: | --- |
| `Newsreader-Variable.ttf` | `fonts/variable/ttf/Newsreader[opsz,wght].ttf` | 451,664 | `8a08d13f8a6c0d51be379a60af84f945f65369a67e509ee3c3bdcc421254d7c1` |
| `Newsreader-Italic-Variable.ttf` | `fonts/variable/ttf/Newsreader-Italic[opsz,wght].ttf` | 495,684 | `796668611f80b64d5adf182fde3b6f29ed83b4e7cbec7b96937e84ac01364792` |

Combined font payload: **947,348 bytes**. The source repository provides these
fonts under the SIL Open Font License 1.1; the complete license is included as
[`OFL.txt`](OFL.txt). These assets are compiled only into the Control Gallery,
not into the Alicorn Runtime or ordinary applications. The Gallery registers
the immutable faces at startup; registered fonts remain Runtime-owned until
that Runtime is destroyed, including when a different treatment is selected.
