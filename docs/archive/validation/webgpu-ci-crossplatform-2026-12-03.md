# WebGPU cross-platform hosted checks — 2026-12-03

## Candidate

- Repository: `Carnival-Science/Alicorn`.
- Branch: `codex/webgpu-migration-continue`.
- Commit: `f3260f17343162a3f50a23d00438796ff4fecc86`.
- Integration base: `5934eaae0831f5900e5683bff3aeb909b6a33665` (`master`).
- Result: all five hosted workflows triggered for this commit completed successfully.

## Workflow results

| Workflow | Result | Evidence |
| --- | --- | --- |
| WebGPU feasibility (browser) | PASS | [Run 47043482292](https://github.com/Carnival-Science/Alicorn/actions/runs/47043482292): built the `js_wasm32` fixture and completed the Chromium headless readback matrix. |
| Alicorn foundation | PASS | [Run 47043482351](https://github.com/Carnival-Science/Alicorn/actions/runs/47043482351): foundation checks, D3D12 readbacks for source-over blending, retained point markers and effects, all example builds, shared native/browser fixture readback, native WebGPU secondary-window clocks, example smoke tests, retained-work benchmark, and material/relief measurements. Shader-artifact checks also passed. |
| Alicorn foundation (macOS) | PASS | [Run 47043482431](https://github.com/Carnival-Science/Alicorn/actions/runs/47043482431): foundation and native text-input checks, Metal source-over and retained-effects readbacks, feasibility fixture readback and resize, patched wgpu-native destruction-callback probes, point-marker readback, example smoke tests, and retained-motion validation. |
| Native packaging | PASS | [Run 47043482303](https://github.com/Carnival-Science/Alicorn/actions/runs/47043482303): Windows external-consumer and Example 01 package checks, static-WebGPU package audit and rejection of an unintended SDL3 DLL; macOS SDL and static-wgpu package builds/smokes, provenance and notice audits, and package-helper checks. |
| Icon asset reproducibility | PASS | [Run 47043482249](https://github.com/Carnival-Science/Alicorn/actions/runs/47043482249): icon regeneration/reproducibility job passed. |

## Scope and limits

These results establish that the checked build and test paths pass on the
hosted Windows, macOS, and Chromium runners for this exact candidate. They are
not evidence of a clean Windows installation, physical Mac/Linux GPU session,
or broad browser accessibility/IME behavior.

The macOS callback job rebuilds and probes patched wgpu-native explicit
destruction and callback-routing cases. It does not demonstrate recovery from
driver-initiated device loss. D3D12/Metal readbacks and hosted package smokes
also do not replace sustained physical-device production workloads.

Phase 4 desktop acceptance remains open for physical platform sessions,
clean-machine distribution, and sustained Scratchpad/Punks consumer validation.
Phase 5 SDL_GPU removal has not started; SDL_GPU remains the default renderer.
Browser host and release-readiness gates remain open as recorded in
[`docs/webgpu-migration.md`](../webgpu-migration-journal.md).
