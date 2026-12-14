# Physical macOS occlusion retest for PR #282

This retest closes the question left open by the
[2026-12-07 reactivation finding](webgpu-ci-continuation-2026-12-03.md#physical-macos-reactivation-finding--2026-12-07):
does the hosted WebGPU window repaint on its own after it has been hidden or
covered? It needs a physical Apple Silicon Mac. Merging
[#282](https://github.com/Carnival-Science/Alicorn/pull/282) waits for it.

It is not the full [macOS hardware session](../../validation/hardware-validation-macos.md) and
does not close any of
[#211](https://github.com/Carnival-Science/Alicorn/issues/211) by itself.

## Build

Needs the Xcode Command Line Tools and Homebrew. Run in one terminal, in order:

```sh
brew install cmake pkgconf
git clone --branch codex/webgpu-migration-continue https://github.com/Carnival-Science/Alicorn.git alicorn-pr282-retest
cd alicorn-pr282-retest
git rev-parse HEAD
sh tools/setup_macos_odin.sh "$HOME/alicorn-odin-dev-2026-12"
export ODIN_ROOT="$HOME/alicorn-odin-dev-2026-12"
export ALICORN_ODIN="$ODIN_ROOT/odin"
export PATH="$ODIN_ROOT:$PATH"
sh tools/setup_macos_wgpu_native.sh "$ODIN_ROOT"
bash tools/build_native_release.sh --odin "$ALICORN_ODIN" --metadata examples/16_native_webgpu_ui/package.json --sdl-linkage shared --webgpu --wgpu-linkage static --accesskit-linkage shared --output out/native-package/macos-webgpu-retest
```

`setup_macos_odin.sh` refuses an existing directory. If it is already there from
an earlier run, skip that line. The package step ends with its own launch smoke,
so a window may flash once.

## Launch

This goes through Launch Services, like a double-click, and still keeps the log:

```sh
mkdir -p out/macos-retest
open -n --stdout "$PWD/out/macos-retest/stdout.log" --stderr "$PWD/out/macos-retest/stderr.log" "$PWD/out/native-package/macos-webgpu-retest/Alicorn Native WebGPU Probe.app" --args --timings --capture-dir="$PWD/out/macos-retest/captures"
```

A first diagnostics bundle is written about two seconds after launch. The route was confirmed on macOS 27.2.1: the arguments reach
the process and both logs are filled. The first recorded run is in
[the 2026-12-09 retest](../../validation/webgpu-macos-occlusion-retest-2026-12-09.md).

## Steps

After each return, **look before you touch anything**. The frame must come back
without a click, a resize, or a key press.

1. Confirm the first frame draws.
2. Press Cmd+H, wait five seconds, then click the Dock icon.
3. Minimize with the yellow button, wait five seconds, restore from the Dock.
4. Cover the window completely with another app's window for ten seconds, then
   bring the probe forward with Cmd+Tab.
5. Switch to another Space (or a full-screen app) for ten seconds and return.
6. Repeat step 2, then drag the window edge to resize. It must keep drawing.
7. Click a button and type into the text field to confirm it still responds.
8. Press F12 (fn+F12 on a laptop keyboard) while the window is healthy.
9. Close with the red button. The application should quit.

**Pass:** steps 1–7 draw every time and step 9 quits.

If the window is ever black, note which step, wait five seconds without touching
it, then press fn+F12. F12 asks for a repaint itself, so a window that returns
only after F12 still counts as a failure.

## Report

- Pass or fail for each step.
- The commit printed by `git rev-parse HEAD`, the Mac model and macOS version.
- The adapter line, which must name Metal and a physical Apple GPU:

```sh
grep "adapter backend" out/macos-retest/stdout.log
```

- On any failure, the whole `out/macos-retest` folder:

```sh
ditto -c -k --keepParent out/macos-retest macos-retest.zip
```
