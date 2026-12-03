# WebGPU hosted checks — migration continuation, 2026-12-03

## Latest tested code candidate — `57546b0`

- Repository: `Carnival-Science/Alicorn`.
- Branch: `codex/webgpu-migration-continue`.
- PR: [#282](https://github.com/Carnival-Science/Alicorn/pull/282), still draft.
- Code commit: `57546b0ed993e8286cda054033f7879bec611474` (the following
  documentation-only update does not alter this tested code).
- Base `master`: `765629830450bce4cc240aa09e603dfd90abd950`, included through
  merge `ce2b1e8011878c4097c469cd732b46ec1fc3e86b`.

### Exact-tip hosted results

| Workflow | Result | Evidence |
| --- | --- | --- |
| Alicorn foundation (Windows) | Passed | [PR run 47156574022](https://github.com/Carnival-Science/Alicorn/actions/runs/47156574022): foundation suite, browser package-boundary build, D3D12 checks, and shader-artifact checks passed. |
| WebGPU feasibility (Linux) | Passed | [PR run 47156574073](https://github.com/Carnival-Science/Alicorn/actions/runs/47156574073): lavapipe WebGPU readbacks and effect checks passed; software-rendering evidence. |
| WebGPU feasibility (browser) | Passed | [PR run 47156574183](https://github.com/Carnival-Science/Alicorn/actions/runs/47156574183): Chromium ANGLE/SwiftShader readbacks, UI input smoke, and the new canvas resize/re-present regression passed. Software WebGPU. |
| Native packaging | Windows passed; macOS queued | [PR run 47156574018](https://github.com/Carnival-Science/Alicorn/actions/runs/47156574018). |
| Consumer source distribution | Archive, Windows, and Linux passed; macOS queued | [PR run 47156573845](https://github.com/Carnival-Science/Alicorn/actions/runs/47156573845). |
| Icon asset reproducibility | Passed | [PR run 47156573998](https://github.com/Carnival-Science/Alicorn/actions/runs/47156573998). |
| Alicorn foundation (macOS) | Queued | [PR run 47156574072](https://github.com/Carnival-Science/Alicorn/actions/runs/47156574072). |
| WebGPU feasibility (macOS arm64) | Queued | [PR run 47156573764](https://github.com/Carnival-Science/Alicorn/actions/runs/47156573764). |

### Browser canvas resize regression

`tools/webgpu_browser_smoke.js` waits for demand-driven idle, clicks the
feasibility page's “Resize surface” button to shrink and restore the canvas,
and checks each operation increased the generated WebGPU ABI's
`SurfaceConfigure` and `QueueSubmit` counters. It captures the canvas after
each resize, decodes the PNG in Chromium, and fails if fewer than 100
pixels have a color channel above 96. Browser page/runtime/GPU errors also fail
the smoke. The local Example 15 `js_wasm32` build and Node syntax check passed.
Hosted execution is Chromium ANGLE/SwiftShader and does not claim physical
browser-GPU coverage.

The local Windows `tools/test.ps1 -Odin C:\odin\odin.exe` suite passed, but
that installed compiler is `dev-2026-11-nightly:08539cd`, not the pinned
`dev-2026-12-nightly:709b1cf`; pinned-toolchain evidence is supplied by hosted
CI.

## Earlier candidate — `15525c0`

### Candidate details

- Repository: `Carnival-Science/Alicorn`.
- Branch: `codex/webgpu-migration-continue`.
- PR: [#282](https://github.com/Carnival-Science/Alicorn/pull/282), still draft.
- Commit: `15525c069563c52bef89ca39b063befb273eaa57`.
- Integration base: `fa6a4fd0fea686f57782fc385b03e3af59733bd1` (`master`),
  included through merge `20603f0ceb70e3f9d20e4c9753abc5f4add8b596`.

## Earlier exact-tip hosted results

| Workflow | Result | Evidence |
| --- | --- | --- |
| Alicorn foundation (Windows) | Passed | [Run 47145403901](https://github.com/Carnival-Science/Alicorn/actions/runs/47145403901): headless foundation checks, D3D12 effect readbacks, and shader-artifact checks all passed. |
| WebGPU feasibility (Linux) | Passed | [Run 47145404293](https://github.com/Carnival-Science/Alicorn/actions/runs/47145404293): lavapipe/Vulkan WebGPU readbacks and effect checks passed. This is software-rendering evidence. |
| WebGPU feasibility (browser) | Passed | [Run 47145402040](https://github.com/Carnival-Science/Alicorn/actions/runs/47145402040): Chromium ANGLE/SwiftShader readback matrix, Example 17 build and synthetic text-composition smoke, and AliKit browser interaction passed. SwiftShader is software WebGPU. |
| Native packaging | Windows passed; macOS queued | [Run 47145403695](https://github.com/Carnival-Science/Alicorn/actions/runs/47145403695). |
| Consumer source distribution | Source archive, Windows, and Linux passed; macOS queued | [Run 47145403333](https://github.com/Carnival-Science/Alicorn/actions/runs/47145403333). |
| Icon asset reproducibility | Passed | [Run 47145402763](https://github.com/Carnival-Science/Alicorn/actions/runs/47145402763). |
| Alicorn foundation (macOS) | Queued | [Run 47145404064](https://github.com/Carnival-Science/Alicorn/actions/runs/47145404064). |
| WebGPU feasibility (macOS arm64) | Queued | [Run 47145403740](https://github.com/Carnival-Science/Alicorn/actions/runs/47145403740). |

## Browser input regression

The browser workflow builds Example 17 and drives synthetic composition events
through the example's actual hidden textarea and retained text field. The smoke
verified composition commit, Escape cancellation, and duplicate post-composition
input suppression. The script is
[`tools/webgpu_ui_input_smoke.js`](../../tools/webgpu_ui_input_smoke.js).
This exercises the Chromium DOM-to-Hosted_Runtime path; it does not validate a
physical operating-system IME, candidate window, or assistive technology.

### Unicode input follow-up

- Tested code commit: `bdced07efd4e31c02f86c966c3fe5c6facbd5aca`.
- [Browser workflow run 47148127241](https://github.com/Carnival-Science/Alicorn/actions/runs/47148127241) passed on Chromium ANGLE/SwiftShader.
- The input smoke inserted `λ` through Playwright into the focused hidden textarea, observed it in the retained textbox, and confirmed it stayed committed. It then verified Escape-canceled preedit, composition commit, and duplicate post-composition echo suppression.
- This is software-rendered Chromium and synthetic composition-event evidence. It does not establish physical IME/candidate-window behavior or physical browser-GPU coverage.
- The prescribed Windows `tools/test.ps1 -Odin .\out\odin-dev-2026-12\sdk\dist\odin.exe` suite passed on the same code commit, including the AccessKit ABI/external-consumer checks and Alicorn foundation suites. The first sandboxed run was denied while replacing the generated AccessKit cache; the permitted rerun completed successfully.

The prescribed Windows `tools/test.ps1` suite and Example 17 `js_wasm32` build
also passed locally using Odin `dev-2026-12-nightly:709b1cf`. The local test
script's first sandboxed attempt was denied while replacing the generated
AccessKit bootstrap cache; the rerun with that cache write permitted completed
successfully.

## Migration gate

Phase 4 remains in progress. Hosted Windows, Linux/lavapipe, and browser checks
pass for this exact tip; macOS hosted jobs are still queued and must be reported
separately when they finish. These hosted results do not replace physical Mac or
Linux application validation, clean-machine distribution acceptance, physical
browser IME/assistive-technology checks, or genuine driver-initiated device-loss
recovery. Phase 5 (SDL_GPU removal) has not started; SDL_GPU remains the
production default and reference renderer.
