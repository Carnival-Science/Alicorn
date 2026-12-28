# Browser AliKit Showcase

This example runs the pinned AliKit `segmented`, `radio_group`, `progress`,
`notices`, and `dialog` packages through one shared Odin composition. The
browser entry uses `ui.run` on the `js_wasm32` WebGPU host; the native entry uses
`ui.run` (with `ui/webgpu.run` kept as a compatibility alias) on the SDL3
WebGPU host. Both execute Alicorn's shared WebGPU
renderer. Application state, component state, semantic descriptions, and
interaction policy remain in Odin.

On Windows, build and launch the native WebGPU version from the repository root:

```powershell
.\tools\run_example.ps1 -Example 19_browser_alikit_showcase -Odin C:\odin\odin.exe
```

For a bounded startup/presentation check that exits after its smoke frame:

```powershell
.\tools\run_example.ps1 -Example 19_browser_alikit_showcase -Odin C:\odin\odin.exe -AppArgs @('--smoke')
```

## Build and serve

From the repository root, install the locked AliKit checkout once if needed:

```powershell
.\tools\bootstrap_alikit.ps1
.\examples\19_browser_alikit_showcase\build.ps1 -Odin C:\odin\odin.exe
python -m http.server 8093 --directory examples\19_browser_alikit_showcase\out\web
```

```sh
sh tools/bootstrap_alikit.sh
sh examples/19_browser_alikit_showcase/build.sh
python3 -m http.server 8093 --directory examples/19_browser_alikit_showcase/out/web
```

Open `http://localhost:8093/` in a browser with WebGPU support. The page must
be served from localhost or HTTPS. Building requires Odin's `js_wasm32` target
and `wasm-ld`; it does not use Emscripten. `-AliKitRoot PATH` on PowerShell or
`--alikit-root PATH` on the shell build selects an explicit AliKit checkout.
The browser builder stages the locked AliKit package implementation files
under `out/web/alikit-source`, omitting upstream `*_test.odin` files because
the pinned tests import native-only `core:testing` and have no `js_wasm32`
build constraint. Native example builds use the full locked checkout.

## Acceptance checks

- Change the workspace view with pointer and keyboard input. The selected label
  and accessible Tab selection should follow.
- Move among Fast, Balanced, and Studio with the Radio Group and confirm its
  application-owned value updates.
- Adjust Progress value and confirm the semantic Progress range and visible
  bar update together.
- Dismiss and restore the notice card.
- Open Export mixdown, activate Save preset, and verify focus returns to the
  opener. Escape and backdrop dismissal are also supported.
- Inspect the browser accessibility tree for a Tab List, Radio Group,
  Progress, Status, and Dialog while they are present.

This is hosted browser dogfooding, not physical-GPU or screen-reader validation.
