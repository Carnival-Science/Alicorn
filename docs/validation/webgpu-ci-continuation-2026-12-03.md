# WebGPU hosted checks — migration continuation, 2026-12-03

## Latest validation snapshot — `d954cd7`

Branch head at the time of the check:
`d954cd70daa9f5ca97ff71db2e3c17791a42374d`. This commit only updated
validation documentation; the latest tested renderer/host code remained
`213177367399a67389c26f1a8b082e5ac1c1f9ea`.

Hosted checks checked on 2026-12-03:

| Workflow | Result | Evidence |
| --- | --- | --- |
| Alicorn foundation (Windows) | Passed | [PR run 47195970911](https://github.com/Carnival-Science/Alicorn/actions/runs/47195970911), including D3D12 readbacks and native WebGPU/multiwindow steps. |
| WebGPU feasibility (Linux) | Passed | [PR run 47195970801](https://github.com/Carnival-Science/Alicorn/actions/runs/47195970801), including lavapipe and native WebGPU readbacks. |
| WebGPU feasibility (browser) | Passed | [PR run 47195970598](https://github.com/Carnival-Science/Alicorn/actions/runs/47195970598) on Chromium ANGLE/SwiftShader (software WebGPU). |
| Icon asset reproducibility | Passed | [PR run 47195970732](https://github.com/Carnival-Science/Alicorn/actions/runs/47195970732). |
| Native packaging | Windows passed; macOS queued | [PR run 47195970807](https://github.com/Carnival-Science/Alicorn/actions/runs/47195970807). |
| Consumer source distribution | Archive, Windows, Linux passed; macOS queued | [PR run 47195970802](https://github.com/Carnival-Science/Alicorn/actions/runs/47195970802). |
| Alicorn foundation (macOS) | Queued | [PR run 47195970666](https://github.com/Carnival-Science/Alicorn/actions/runs/47195970666). |
| WebGPU feasibility (macOS arm64) | Queued | [PR run 47195970626](https://github.com/Carnival-Science/Alicorn/actions/runs/47195970626). |

The queued macOS jobs are not counted as passes. No renderer or host code
changed after the tested code candidate.

## Earlier documentation-only snapshot — `598966e`

At that earlier snapshot, branch head
`598966effcbc5dcd7cd3d2be521c56cff2411f31` changed validation documentation
only. The latest tested renderer/host code was
`213177367399a67389c26f1a8b082e5ac1c1f9ea`.

Exact-tip hosted status checked on 2026-12-03:

| Workflow | Result | Evidence |
| --- | --- | --- |
| Alicorn foundation (Windows) | Passed | [PR run 47190214484](https://github.com/Carnival-Science/Alicorn/actions/runs/47190214484). |
| WebGPU feasibility (Linux) | Passed | [PR run 47190214845](https://github.com/Carnival-Science/Alicorn/actions/runs/47190214845), including native/lavapipe checks. |
| WebGPU feasibility (browser) | Passed | [PR run 47190214662](https://github.com/Carnival-Science/Alicorn/actions/runs/47190214662) on Chromium ANGLE/SwiftShader (software WebGPU). |
| Icon asset reproducibility | Passed | [PR run 47190214625](https://github.com/Carnival-Science/Alicorn/actions/runs/47190214625). |
| Native packaging | Windows passed; macOS queued | [PR run 47190214506](https://github.com/Carnival-Science/Alicorn/actions/runs/47190214506). |
| Consumer source distribution | Archive, Windows, Linux passed; macOS queued | [PR run 47190214736](https://github.com/Carnival-Science/Alicorn/actions/runs/47190214736). |
| Alicorn foundation (macOS) | Queued | [PR run 47190214491](https://github.com/Carnival-Science/Alicorn/actions/runs/47190214491). |
| WebGPU feasibility (macOS arm64) | Queued | [PR run 47190214698](https://github.com/Carnival-Science/Alicorn/actions/runs/47190214698). |

The macOS jobs are not counted as passes. These documentation-only commits do
not change the renderer or host implementation.

## Latest tested code candidate — `2131773`

- Repository: `Carnival-Science/Alicorn`.
- Branch: `codex/webgpu-migration-continue`.
- PR: [#282](https://github.com/Carnival-Science/Alicorn/pull/282), still draft.
- Code commit: `213177367399a67389c26f1a8b082e5ac1c1f9ea`.
- Base `master`: `765629830450bce4cc240aa09e603dfd90abd950`, included through
  merge `ce2b1e8011878c4097c469cd732b46ec1fc3e86b`.

### Exact-tip hosted results

| Workflow | Result | Evidence |
| --- | --- | --- |
| Alicorn foundation (Windows) | Passed | [PR run 47183893215](https://github.com/Carnival-Science/Alicorn/actions/runs/47183893215): headless foundation/retained-work checks, D3D12 effects readback, and shader-artifact checks passed. |
| WebGPU feasibility (Linux) | Passed | [PR run 47183893054](https://github.com/Carnival-Science/Alicorn/actions/runs/47183893054): native build, lavapipe readback, and Vulkan effects readback passed; software-rendering evidence. |
| WebGPU feasibility (browser) | Passed | [PR run 47183893313](https://github.com/Carnival-Science/Alicorn/actions/runs/47183893313): Chromium ANGLE/SwiftShader readback and resize/re-present, Unicode input/composition, clipboard read/write, and AliKit browser checks passed. Software WebGPU. |
| Native packaging | Windows passed; macOS queued | [PR run 47183893185](https://github.com/Carnival-Science/Alicorn/actions/runs/47183893185): Windows static-SDL package passed; macOS package remains queued. |
| Consumer source distribution | Archive, Windows, and Linux passed; macOS queued | [PR run 47183893085](https://github.com/Carnival-Science/Alicorn/actions/runs/47183893085). |
| Icon asset reproducibility | Passed | [PR run 47183893403](https://github.com/Carnival-Science/Alicorn/actions/runs/47183893403). |
| Alicorn foundation (macOS) | Queued | [PR run 47183892935](https://github.com/Carnival-Science/Alicorn/actions/runs/47183892935). |
| WebGPU feasibility (macOS arm64) | Queued | [PR run 47183893196](https://github.com/Carnival-Science/Alicorn/actions/runs/47183893196). |

These results are for the exact source commit above. Windows D3D12 readback is
also recorded by the same-commit push workflow in
[run 47183880719](https://github.com/Carnival-Science/Alicorn/actions/runs/47183880719).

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

The local Windows `tools/test.ps1 -Odin C:\odin\odin.exe` suite passed on this
code after rerunning with permission for AccessKit's generated-cache repair.
The bootstrap repaired an extracted-library corruption from its verified
archive; the ABI check, external consumer, UIA smoke, and Alicorn foundation
suites all passed. The installed compiler is `dev-2026-11-nightly:08539cd`, not
the pinned `dev-2026-12-nightly:709b1cf`, so hosted CI remains the pinned-
toolchain evidence. The test runner emitted non-failing large-stack and
memory-tracking diagnostics.

The Example 17 `js_wasm32` build, all 15 `host/web` Odin tests,
`tools/test_webgpu_ui_host.js`, `tools/test_accessibility_dom.js`, JavaScript
syntax checks, and `git diff --check` also passed locally.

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

Phase 4 remains in progress. Hosted Windows, Linux/lavapipe, and Chromium checks
pass for this exact source commit. The macOS foundation, Metal, package, and
consumer jobs remain queued and are not counted as passes. These hosted results
do not replace physical Mac or Linux application validation, clean-machine
distribution acceptance, physical browser IME/assistive-technology checks, or
genuine driver-initiated device-loss recovery. Phase 5 (SDL_GPU removal) has not
started; SDL_GPU remains the production default and reference renderer.
