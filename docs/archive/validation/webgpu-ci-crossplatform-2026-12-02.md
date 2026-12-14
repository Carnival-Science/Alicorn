# WebGPU hosted CI refresh — 2026-12-02

This record captures the latest upstream `master` CI evidence available on
2026-12-02. All listed runs used commit
[`ab31f89325a01c7c1823405282760a5ffa92871a`](https://github.com/Carnival-Science/Alicorn/commit/ab31f89325a01c7c1823405282760a5ffa92871a).

These are hosted-runner results, not physical-device acceptance. The local
migration candidate `95e7703` is 13 commits beyond that commit. In particular,
the candidate changes macOS package construction after the upstream run, so the
macOS result below does not validate those candidate-only changes.

## Workflow results

| Workflow | Result | Evidence and limits |
| --- | --- | --- |
| [WebGPU feasibility (macOS arm64), run 46816304045](https://github.com/Carnival-Science/Alicorn/actions/runs/46816304045) | Pass | macOS 26 arm64 MacCloud runner. The WebGPU adapter reported Metal / Integrated GPU / `Apple Paravirtual device`. Core, compositor, effects, material, Issue 248, and controlled-text readbacks passed; the surface-resize smoke and published-bundle empty-directory launch smoke passed. This is a virtualized runner, not physical Apple GPU evidence. |
| [WebGPU feasibility (Linux), run 46816304056](https://github.com/Carnival-Science/Alicorn/actions/runs/46816304056) | Pass | `issue248-effects-vulkan`, `issue248-webgpu-native`, and `linux-x64-lavapipe` jobs passed. The lavapipe job is software-rendered; it is not physical Linux GPU or Wayland validation. |
| [WebGPU feasibility (browser), run 46816304268](https://github.com/Carnival-Science/Alicorn/actions/runs/46816304268) | Pass | `chromium-headless` passed. This is automated headless browser evidence, not interactive browser, IME, accessibility-tool, or physical-GPU validation. |
| [Alicorn foundation, run 46816303994](https://github.com/Carnival-Science/Alicorn/actions/runs/46816303994) | Pass | Headless, D3D12 Issue 248 effects, and shader-artifact jobs passed. |
| [Alicorn foundation (macOS), run 46816304019](https://github.com/Carnival-Science/Alicorn/actions/runs/46816304019) | Pass | Headless and Metal Issue 248 effects jobs passed on the hosted arm64 runner. |
| [Native packaging, run 46816304034](https://github.com/Carnival-Science/Alicorn/actions/runs/46816304034) | Pass | Windows static-SDL and macOS-SDL packaging jobs passed. This workflow result does not cover the local candidate's later WebGPU package changes. |

The macOS WebGPU job used Odin `dev-2026-11-nightly:9a69916` and the pinned,
hash-verified wgpu-native `29.0.1.1`. Its output reports a successful adapter
and device callback, then readback and resize results. The package launch check
ran the published app from an empty working directory. The adapter identity is
explicitly retained here so the result is not mistaken for a physical GPU run.

## Candidate-local checks

On Windows, the current candidate passed:

- `.\tools\test.ps1 -Odin C:\odin\odin.exe` (full repository suite).
- `python .\tools\test_package_macos.py` (18 platform-independent package tests).
- PowerShell parse validation and `git diff --check` for the resize acceptance
  harness update.

The scripted native live-resize attempt could not obtain foreground ownership,
so it reported gesture checks as `UNTESTED` and stopped without sending drags.
No Windows live-resize result is claimed by this record.
