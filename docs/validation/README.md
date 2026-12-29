# Validation records

What was actually run, on which machine and revision. Records are dated and are
not updated when the code changes, so read the date before relying on one.
Superseded records are in the [archive](../archive/README.md).

## Start here

| Question | Record |
| --- | --- |
| Does the current compiler work? | [Odin `dev-2026-12`](odin-dev-2026-12.md) |
| Why did browser WASM builds crash? | [Issue #292 WASM compiler crash](issue-292-wasm-compiler-crash.md) |
| What was checked by hand on Windows and macOS? | [Final #103 matrix](issue-103-final.md), [screen readers](accessibility-screen-reader.md) |
| What is known about Linux? | [NixOS/Mango session](linux-nixos-mangowc-2026-10-23.md) |
| Can a new author use Alicorn? | [Third independent trial](issue-308-independent-trial-3/README.md) |
| How far along is WebGPU? | [WebGPU status](../webgpu-migration.md) |

## Runbooks

Steps for a person at a real machine, each with an evidence template.

- [macOS on Apple Silicon](hardware-validation-macos.md)
- [Linux hardware](hardware-validation-linux.md) and the
  [Linux acceptance matrix](linux-native-acceptance.md)
- [Windows high DPI and mixed scale](hardware-validation-windows-highdpi.md)

## Authoring trials

| Trial | Result |
| --- | --- |
| [#308 trial 3](issue-308-independent-trial-3/README.md) (2026-12-13) | Passed on the corrected revision. Two fresh authors, applications unchanged. |
| [#308 remediation](issue-308-remediation/README.md) (2026-12-10) | Repaired copies of the trial 2 applications. |
| [#308 trial 2](issue-308-independent-trial-2/README.md) (2026-12-10) | Below the gate: compact visibility, menus and browser lifetime. Fixed since. |
| [#308 trial 1](issue-308-authoring-trial/report.md) (2026-12-10) | NO-GO. The applications ran, but independent checks found requirements their own tests missed. |
| [#216 audio control](issue-216-independent-audio-trial/README.md) (2026-12-02) | Inconclusive on the skill. Found the modifier gap fixed in #286. |
| [#216 event filter](issue-216-authoring-trial/README.md) (2026-12-02) | GO for the skill as a source map. It does not show the skill makes authors faster. |

## Controls, accessibility and testing

- [Control Gallery on Windows](issue-181-control-gallery-2026-12-01.md) and
  [macOS](issue-181-control-gallery-macos-2026-12-09.md), with the
  [current-master keyboard review](issue-181-control-gallery-keyboard-2026-12-14.md)
- [Pattern checks: list, combobox, dialog](issue-217-pattern-checks-2026-11-21.md),
  [radio, table and data grid](issue-238-compound-patterns-2026-11-22.md),
  [roving focus](issue-225-roving-focus-2026-11-21.md)
- [Composable Select parts](issue-218-parts-pilot-2026-11-21.md),
  [grouped Select](issue-198-grouped-select-audacity-2026-12-01.md),
  [collection parents](issue-223-collection-parent-2026-11-21.md)
- [Command bindings](issue-197-command-bindings-2026-11-21.md)
- [#313 accessibility sync arena and host temporary-allocator audit](issue-313-accesskit-arena-2026-12-08.md)
- [#167 Linux AccessKit/AT-SPI research](../research/issue-167-linux-accesskit.md) and
  [automated AT-SPI evidence](raw/issue-167-query-linux.json)
- [Headless replay and capture](issue-165-2026-11-08.md)
- [Live theme editing](issue-166-windows-2026-11-08.md)

## Layout, paint and shapes

- [Percentage width](issue-158-percentage-width-windows-2026-11-21.md)
- [Shapes](issue-110-shapes-windows-2026-11-20.md),
  [two-stop gradients](issue-119-gradients-windows-2026-11-20.md),
  [corner radii](issue-118-corner-radii-2026-11-12.md),
  [connected tabs](issue-120-connected-tabs-visual-audit.md)
- [Rectangle batches](issue-200-rectangles-windows-2026-11-20.md); point markers on
  [Windows](issue-201-markers-windows-2026-11-20.md) and
  [Metal](issue-201-markers-macos-2026-12-07.md)
- [Backdrop blur](issue-111-retained-effects.md);
  [scene lighting](issue-105-lighting-proto-2026-11-22.md) (NO-GO)
- [CPU paint reference](issue-90-cpu-paint-reference.md)

## Motion

- [Acceptance matrix](issue-146-motion-acceptance-matrix-2026-11-21.md),
  [dogfood in Scratchpad](issue-91-motion-dogfood-2026-11-22.md),
  [diagnostics and replay](issue-144-motion-diagnostics.md)

## Runtime work

- [Invalidation oracle](issue-106-invalidation-oracle.md) and
  [frontier diagnostics](issue-193-invalidation-frontier-2026-11-21.md)
- [#229 baseline](issue-229-phase1-baseline-2026-11-21.md) and
  [description reuse](issue-229-phase2-description-reuse-2026-11-21.md)
- [#104 material stream](issue-104-phase-a-2026-11-22.md)
- [Runtime construction](runtime-construction-windows-2026-11-16.md)

## Hosts and packaging

- [Plugin editors on Windows](issue-121-plugin-host-2026-11-22.md)
- [Multiple surfaces in Acetate](issue-205-multisurface-acetate-windows-2026-11-20.md)
- [macOS desktop launch](macos-desktop-launch-2026-10-28.md)

## WebGPU

The [status page](../webgpu-migration.md) says what these add up to.

**Current candidate**

- [SDL_GPU validation mirrors (#212)](issue-212-webgpu-mirrors-2026-12-29.md) —
  348-case blend matrix, 9 Gaussian effects and cache/budget probes, 24 icon and
  48 image readbacks through WebGPU D3D12; remaining unmirrored suites listed.
- [Wave 2 host parity — Windows](wave2-host-parity-2026-12-28.md) —
  menus/titlebar, secondary windows, device loss, tab detach/reattach/cancel,
  accessibility and diagnostics on D3D12 and Vulkan, with macOS/Linux residual
  checks.
- [Windows WebGPU reliability matrix](webgpu-reliability-windows-2026-12-27.md) —
  `tools/validate_webgpu_reliability.ps1`, P0 root causes, stress matrix and residual risks.
- [Vulkan live-resize memory growth (#292 P0)](issue-292-vulkan-resize-2026-12-29.md) —
  75 s + 180 s real drags at 1x/2x on D3D12/Vulkan; Windows GPU counter overcount
  vs flat NVML driver total; configure-bound over-budget frames; no Vulkan leak.
- [Footprint: binary size and startup distributions (#292 P1)](issue-292-footprint-startup-2026-12-08.md)
- [Stock WebGPU backend/descriptor limits (#292 P1)](issue-292-wgpu-limits-2026-12-08.md)
- [PR #282 integration, Windows](webgpu-integration-pr282-2026-12-08.md)
- [Physical macOS occlusion retest](webgpu-macos-occlusion-retest-2026-12-09.md)
- [Physical Linux WebGPU acceptance](hardware-validation-linux.md) and its
  `tools/validate_native_webgpu_linux.sh` evidence runner
- [Windows live interaction and packages](webgpu-windows-phase4-live-and-clean-2026-12-08.md)
- [Native multiwindow](webgpu-multiwindow-windows-2026-12-03.md) and the
  [secondary-window clock fix](webgpu-secondary-window-clock-windows-2026-12-02.md)
- [Native D3D12 and Vulkan smoke](webgpu-native-smoke-windows-2026-12-02.md)

**Applications**

- Punks: [full-track playback](punks-webgpu-full-track-windows-2026-12-07.md),
  [waveform and seek](punks-webgpu-consumer-windows-2026-12-03.md)
- [AliKit showcase](webgpu-alikit-showcase-windows-2026-12-02.md)
- Scratchpad: [workload](webgpu-scratchpad-workload-windows-2026-12-02.md),
  [spans and selection](webgpu-scratchpad-span-selection-parity-windows-2026-11-20.md)

**Compared with SDL_GPU**

- [Workload matrix](webgpu-vs-sdlgpu-workload-matrix-windows-2026-11-19.md) and
  [application performance](webgpu-vs-sdlgpu-perf-windows-2026-11-19.md)
- [SDL_GPU reference](sdl-gpu-reference-windows-2026-11-15.md)
- [Theme colors](issue-211-theme-fidelity-windows-2026-11-20.md),
  [fonts](issue-211-hosted-font-parity-ellipsis-windows-2026-11-20.md),
  [presenter timings](webgpu-timings-windows-2026-11-17.md)

**Window and input parity** (Windows, 2026-11-19 and 2026-11-20)

- Live resize: [behavior](webgpu-live-resize-windows-2026-11-20.md),
  [latency](issue-211-live-resize-performance-windows-2026-11-20.md)
- [Window chrome](webgpu-chrome-interactive-windows-2026-11-19.md),
  [DPI transitions](issue-211-dpi-transitions-windows-2026-11-20.md),
  [topmost windows](issue-211-topmost-reentry-windows-2026-11-20.md)
- [Motion scheduling](issue-211-motion-scheduling-windows-2026-11-20.md),
  [tab drag previews](webgpu-tab-drag-preview-windows-2026-11-20.md),
  [file drag and drop](issue-211-drag-and-drop-windows-2026-11-20.md),
  [highlighting while typing](issue-211-highlight-persistence-windows-2026-11-20.md)
- [Keyboard, text and UI Automation](native-webgpu-ui-interactive-windows-2026-11-19.md);
  [first native smoke](native-webgpu-ui-windows-2026-11-16.md)

**Device loss**

- [Induced D3D12 removal](webgpu-native-backend-removal-windows-2026-11-19.md) and
  its [2026-12-02 repeat](webgpu-native-backend-removal-windows-2026-12-02.md)
- [Callback recovery](webgpu-native-synthetic-recovery-windows-2026-11-17.md),
  [callback patch](webgpu-device-loss-callback-patch-windows-2026-11-15.md),
  [error routing](webgpu-native-error-routing-windows-2026-11-17.md),
  [one-shot callbacks](webgpu-one-shot-callbacks-windows-2026-11-16.md)

**Feasibility and integration**

- [Cross-platform CI matrix](webgpu-feasibility-ci-crossplatform-2026-11-19.md) and
  [live browser run](webgpu-feasibility-browser-windows-2026-11-19.md)
- [Backdrop effects](webgpu-backdrop-effects-windows-browser-2026-11-15.md) and
  [solid geometry retention](webgpu-solid-transform-cache-windows-2026-11-17.md)
- [Opt-in corrective pass](webgpu-opt-in-corrective-pass-2026-11-19.md) and
  [branch review](webgpu-integration-review-2026-11-19.md)

Raw logs and images are under `raw/`, `assets/` and `screenshots/`.
