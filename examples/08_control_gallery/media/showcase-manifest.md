# Control Gallery showcase recording

This manifest records how `control-gallery-showcase.mp4` and
`control-gallery-preview.gif` were produced, so the recording can be reproduced
and compared.

| Field | Value |
|---|---|
| Source | Real native window, not a mock-up or composited render |
| Revision | Gallery and runtime sources at `310cfda` on `release/v024-gallery-refresh`, which includes `origin/master` at `bfb05e4` (#277 semantic actions, #278 content width and stretch); recorded by the `record_showcase.ps1` committed with this manifest |
| AliKit | `58e8e0166d8e3f2fc414326ca7fc92c362cfb033` (from `dependencies.lock.json`) |
| Platform | Windows 10 Home 19045 |
| Backend | SDL_GPU, Direct3D 12 driver (`gpu_driver_selected direct3d12`), SDL 3.4.20 |
| Toolchain | Odin `dev-2026-11-nightly`, debug build via the commands below |
| Viewport | 1180×756 logical units (window rectangle 1196×795 including the integrated title bar's border) |
| Display scale | 100% (2560×1440 desktop) |
| Treatments | Starts in Ember; switches to Paper, then Hardware |
| Text scale and accessibility | Host defaults: text scale 1, Reduce Motion off |
| Capture | ffmpeg 8.1.2 `ddagrab` (Desktop Duplication), 60 fps, cursor drawn, libx264 CRF 20, yuv420p |
| Capture region | Strictly inside the window rectangle: 1196×794 for the wide take, 536×794 for the narrow take, origin (80, 80). No other desktop content is in frame. |
| Composition | The narrow take is centred on a 1196×794 frame in the Hardware window colour (`#272824`) and appended to the wide take; nothing else is edited |
| Output | `control-gallery-showcase.mp4`: 1196×794, 60 fps, 30.45 s, 898 KB. `control-gallery-preview.gif`: 800 px wide, 15 fps, 2.9 MB |

## What the recording shows

1. **Workbench (Ember):** Gain knob drag, a playhead scrub across the waveform,
   then Frequency and Phase knob drags.
2. **Controls:** sample-rate selection.
3. **Overlays:** the fit-content confirmation dialog, dismissed with Escape;
   focus returns to its opener.
4. **One value, three treatments (Motion & themes):** a single drag on the
   Paper card's Gain knob sweeps the shared value up, down, and back, and the
   Ember and Hardware cards' knobs, captions, and sliders follow it in the same
   frames. A drag on the Hardware card's Pitch knob then moves the Ember and
   Paper cards' Pitch knobs.
5. **Treatment switch:** **Use** switches the whole app to Paper, then to
   Hardware.
6. **Workbench (Hardware):** a knob drag and a scrub, showing the LED meters and
   skirted knobs.
7. **Responsive layout (second take):** the same build in a 520-unit-wide
   window, Hardware treatment: the compact top bar and stacked panels,
   scrolled down and back.

Every interaction is ordinary Windows mouse and keyboard input, confined to the
window rectangle. The app has no demo mode or scripted state. The wide and
narrow takes are separate launches because live-resizing the window would
expose the desktop beside it inside a fixed capture rectangle.

## Commands

From the repository root, on a 100% display:

```powershell
.\tools\bootstrap_alikit.ps1
. .\tools\common.ps1
$ak = Get-AlicornAccessKit
odin build examples\08_control_gallery -collection:alicorn=. -collection:alikit=.deps\alicorn-kit @($ak.CompilerArguments) -out:out\alicorn_widget_gallery.exe
Copy-Item C:\odin\vendor\sdl3\SDL3.dll out\SDL3.dll
.\examples\08_control_gallery\media\record_showcase.ps1 -Exe out\alicorn_widget_gallery.exe
```

The README preview is derived from the MP4:

```powershell
ffmpeg -i examples\08_control_gallery\media\control-gallery-showcase.mp4 -vf "fps=15,scale=800:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=192:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle" examples\08_control_gallery\media\control-gallery-preview.gif
```

The still images in this folder are `PrintWindow` captures of the same build at
the default window size.
