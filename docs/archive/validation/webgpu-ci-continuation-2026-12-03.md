# WebGPU hosted checks — migration continuation, 2026-12-03

## Integration with `master` — 2026-12-08

The candidate now includes `master` at `6d1bc8b`. Results for it are in the
[integration record](../../validation/webgpu-integration-pr282-2026-12-08.md). The sections below
describe earlier heads. The physical Mac steps are superseded by the
[occlusion retest runbook](webgpu-macos-occlusion-retest-runbook.md).

## Windows Phase 4 follow-up — `0ba3c8f` (2026-12-08)

The branch advanced past the `a153851` head during this Windows slice to
`0ba3c8f4f4e4da73d127ad1eff7f4d2d78d62494` (`83398fa` hosted surface
occlusion/reactivation repaint plus documentation). Synthetic per-monitor DPI
transitions, scripted live border resize on hosted D3D12 and Vulkan,
active-motion minimize/restore, and a stripped-environment Example 16 package
launch were run at the new head. The resize runner reported 17/17 passes on
each backend; the clean-environment package loaded only the executable, SDL3,
wgpu-native, and system modules. Physical mixed-DPI movement, a true clean
Windows installation, Punks re-run at this head, and genuine OS/driver loss
remain open. See the
[Windows Phase 4 live interaction and clean-machine record](../../validation/webgpu-windows-phase4-live-and-clean-2026-12-08.md).

## Physical macOS reactivation finding — 2026-12-07

Physical acceptance on a MacBook Air M1 (packaged Example 16, hosted
`ui/webgpu.run`, `host/sdl3` + static wgpu-native on Metal) reported that the
window rendered on first launch, then stayed black after the primary window was
closed and the application was brought forward again. The accessibility tree
stayed live, keyboard input worked, resizing changed the bounds, and no pixels
appeared. The runtime adapter-selection line was not captured.

**Status: diagnosed and fixed in code; physical Mac retest passed on 2026-12-09
(see the [retest record](../../validation/webgpu-macos-occlusion-retest-2026-12-09.md)), and repeated by
hand with a real Dock click, Cmd+Tab and fn+F12, reported as passing.** The fix
commit is `83398fa` on `codex/webgpu-migration-continue`. This record was
written without a Mac, so the fix is verified by code review and the headless
host sequences below, not by a physical re-observation.

### Close semantics on macOS

Closing the only window is not the source of a live process with a dead surface.
SDL3's Cocoa backend answers `windowShouldClose:` with `NO` and sends
`SDL_EVENT_WINDOW_CLOSE_REQUESTED`; for the last top-level window SDL also posts
`SDL_EVENT_QUIT` (`SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE` defaults true).
`host/sdl3/application.odin` routes either event through
`hosted_runtime_request_close`; the default (and Example 16's) policy is
`.Allow`, so `sdl3_webgpu_run` returns and the process quits. `native/sdl_gpu`
behaves the same way. A process that survives `Close` therefore means the
application returned `.Defer` — and in that case AppKit did not close the
window, so the window never left the screen.

The path that does leave a live process with an empty drawable is
occlusion/reactivation. macOS empties a `CAMetalLayer` when a window leaves the
visible set (hidden, fully occluded, ordered out, Space or display transition)
and signals the return only with `SDL_EVENT_WINDOW_EXPOSED`. The hosted renderer
is demand-driven: after acknowledging its last frame it reports `No_Frame`, and
`hosted_surface_presenter_step_with_hook` only renders when
`state.visible && state.drawable` plus pending application work
(`host/presentation/surface_presenter.odin:426`). Before this fix:

- `sdl3_webgpu_application_handle_event` had no `WINDOW_OCCLUDED` or
  `WINDOW_EXPOSED` case, so an exposure never requested a frame.
- `application.visible` was latched from a hidden/shown event pair instead of
  the live window flags, and `hosted_surface_presenter_resize` re-applied that
  latch, so a single unbalanced hidden/occluded event kept every later resize
  non-renderable.
- The reference SDL_GPU host does not show the defect because it paints every
  renderable turn and derives availability from `SDL_GetWindowFlags`
  (`native/sdl_gpu/scheduling.odin:82`). Windows minimize/restore worked on the
  hosted path because it is a balanced pair whose restore calls
  `set_visible(true)` → `set_renderable(true)` → `request_presentation`.

That combination matches the observation exactly: input and accessibility stay
live because they do not depend on the presenter, while the surface stays black
and resizing cannot revive it.

### Fix

- `host/sdl3/application.odin`:
  - `WINDOW_OCCLUDED` suspends presentation and records the occlusion;
    `WINDOW_EXPOSED` re-derives visibility from `SDL_GetWindowFlags`, re-adopts
    the drawable, and requests one retained presentation
    (`sdl3_webgpu_application_note_exposed`, line 808).
  - `WINDOW_SHOWN`/`WINDOW_RESTORED` and reactivation after occlusion republish
    the same way; every resize reconciles visibility from the flags first
    (line 708), so dragging a suspended window cannot leave it black.
  - A visibility event on a window that cannot report metrics falls back to the
    last coherent measurement instead of failing the host.
- `host/presentation/surface_presenter.odin`:
  `hosted_surface_presenter_request_repaint` (line 335) asks for one retained
  presentation without rebuilding the application description or advancing
  retained motion, and wakes the host loop.
- `host/sdl3/diagnostics.odin` records
  `surface visible/drawable/device_lost/window_visible` in the capture notes so
  a black-window bundle distinguishes a suspended surface from a lost drawable
  or a failed capture.

Windows behavior is preserved: restore still publishes one retained frame and
then settles, and retained motion still samples once on restore rather than
replaying the gap.

### Tests

- `host/sdl3/application_test.odin` adds headless regressions for the window
  flag rule, exposure republishing a settled surface, occlusion
  suspend/exposure resume, and the Windows minimize/restore one-frame contract.
  `host/sdl3` is 12/12.
- `host/presentation` covers the new repaint/visibility seam (7/7);
  `runtime` (647), `host/sdl3/live_resize` (11), and `renderer/webgpu` (10)
  remain green on Windows.
- The full `tools/test.ps1` run stopped in the AccessKit binding's native UIA
  contract (`Accessible Button missing`) before compiling Alicorn. That check
  needs a live UIA desktop and is unrelated to this change; the targeted suites
  above ran with the same pinned Odin SDK.
- Physical macOS re-observation is still required.

### Adapter log and capture

The packaged app is launched by Launch Services, so its stdout (including
`[alicorn-webgpu] adapter backend=...`) is not connected to a terminal and was
not retrievable for this run. The F12 diagnostics bundle is the supported
capture: it is written under
`~/Library/Application Support/Alicorn/Alicorn Diagnostics/` and its
`capture.json`/`windows.json` already record `backend.name`/`backend.detail`
(the adapter), plus the new surface-visibility note. Acceptance should press
F12 after the window is interactive but before quitting, and attach that
bundle. That distinguishes an application-side suspension (this fix) from a
capture-side problem.

### Physical retest steps

Result 2026-12-09: all steps drew without a click, resize or key press; see the
[retest record](../../validation/webgpu-macos-occlusion-retest-2026-12-09.md) for the evidence and
the substitutions made.

1. Launch the packaged Example 16 WebGPU app, confirm the first frame.
2. Cmd+H to hide, then reactivate from the Dock. The frame must return without
   resizing or clicking.
3. Minimize and restore. The frame must return with one repaint and then settle.
4. Repeat with another app's window fully covering the app, then bring it
   forward.
5. Press F12 while the window is healthy and while it is black (if it recurs)
   and attach both bundles with the adapter line.

## Exact-head hosted validation — `526ff44` (2026-12-05)

PR #282 head `526ff442768e8c64bed6bb618038c0cafc5462b4` integrates the
WebGPU continuation with `master` at `d3ccc0387cb4f136bc31978bec8cf98f347befe8`.
All required PR-triggered hosted workflows completed successfully on this
exact head:

| Workflow | Result | Evidence |
| --- | --- | --- |
| Alicorn foundation (Windows) | Passed | [Run 47572347101](https://github.com/Carnival-Science/Alicorn/actions/runs/47572347101), including D3D12 effects readback and shader artifact checks. |
| Alicorn foundation (macOS) | Passed | [Run 47572347087](https://github.com/Carnival-Science/Alicorn/actions/runs/47572347087), including Metal readbacks, surface resize, device-destroy callback validation, and retained-motion checks. The device-destroy case is not driver-initiated loss. |
| WebGPU feasibility (Linux) | Passed | [Run 47572347083](https://github.com/Carnival-Science/Alicorn/actions/runs/47572347083) on lavapipe/software Vulkan. |
| WebGPU feasibility (browser) | Passed | [Run 47572347048](https://github.com/Carnival-Science/Alicorn/actions/runs/47572347048) on Chromium; this is hosted browser evidence, not physical browser-GPU or OS-IME validation. |
| WebGPU feasibility (macOS arm64) | Passed | [Run 47572347023](https://github.com/Carnival-Science/Alicorn/actions/runs/47572347023), including Metal readback and resize. |
| Native packaging | Passed | [Run 47572347150](https://github.com/Carnival-Science/Alicorn/actions/runs/47572347150). Windows and macOS package audits passed; the macOS static-wgpu package uses shared SDL/AccessKit and passed its published-bundle empty-directory launch smoke. |
| Consumer source distribution | Passed | [Run 47572347090](https://github.com/Carnival-Science/Alicorn/actions/runs/47572347090): source archive and independent Windows, Linux, and macOS consumers passed. |
| Icon asset reproducibility | Passed | [Run 47572347046](https://github.com/Carnival-Science/Alicorn/actions/runs/47572347046). |

The release-assets job was skipped by workflow conditions; it is not counted
as a pass or a failure. The prior macOS packaging blocker on `0aa708d` is
resolved by the shared-SDL/shared-AccessKit package lane while wgpu-native
remains statically linked.

These hosted checks complete the code/CI integration gate for this candidate.
They do not close Phase 4: physical Windows border resize and mixed-DPI
movement, physical Mac/Linux application validation, clean-machine package
installation, human-audible confirmation of Punks playback, genuine
OS/driver-initiated device loss, and physical browser IME/accessibility
validation remain open. Punks full-track playback itself is now recorded in the
[2026-12-07 full-track follow-up](../../validation/punks-webgpu-full-track-windows-2026-12-07.md);
that run used the application's audio-session meter as the audibility proxy.
SDL_GPU remains the production default and Phase 5 removal remains gated.

## Punks full-track audio — `a153851` (2026-12-07)

The Punks full-track acceptance item was exercised against a clean checkout of
this PR head with the pinned `dev-2026-12-nightly:709b1cf` compiler. A
32.271247-second WAV was auditioned and played to natural end of file on both
hosted Vulkan and hosted D3D12. The Punks process's Windows audio-session peak
meter reported nonzero output in every five-second bucket of playback and zero
after the track ended; the playhead advanced in the live window and returned to
0:00.00 at idle; builds and revisions stopped after one final idle repaint; and
the application exited cleanly with `punks_smoke complete true audio true`.

This closes the "full-track playback" gap at the session-meter and UI level.
It does not establish that a person heard sound, and it does not cover files
past the 120-second preview threshold, other formats, playlists, or interactive
transport changes. Full method, screenshots, counters, and limits are in
[Punks full-track audio through the WebGPU renderer — Windows (2026-12-07)](../../validation/punks-webgpu-full-track-windows-2026-12-07.md).

## Integrated Windows acceptance checkpoint — `cd1e7bc` (2026-12-05)

The local integration candidate is `cd1e7bc046ba42e0e352f72f3cc2f24105cb1621`.
It merges the PR continuation candidate `49bc5f9` with Alicorn `master` at
`d3ccc0387cb4f136bc31978bec8cf98f347befe8`. The PR branch was pushed to
`526ff442768e8c64bed6bb618038c0cafc5462b4`; the exact-head hosted results are
recorded above. Earlier hosted sections below describe previous heads.

The merge reconciles Timeline Lab with the AliKit showcase in
`examples/README.md`, `tools/build_examples.ps1`, `tools/run_example.ps1`, and
`tools/run_example.sh`. Both examples keep distinct full-name output paths and
use the same pinned wgpu-native dependency; the AliKit showcase retains its
collection argument. The Linux runner script remains executable.

### Windows validation on the integrated tree

- The prescribed `tools/test.ps1` full suite passed with the hash-verified
  Odin `dev-2026-12-nightly:709b1cf` SDK. The focused `renderer/webgpu` and
  `host/presentation` suites passed 10/10 and 7/7. Existing compiler
  large-stack and memory-tracking diagnostics were non-failing.
- Web host scheduler tests, JavaScript syntax checks, and Git Bash runner
  syntax checks passed. All 21 examples built. The AliKit showcase completed
  its native Vulkan `--smoke` on an NVIDIA RTX 2080 SUPER.
- The Example 16 Windows package was built with static wgpu-native and shared
  SDL3/AccessKit. The package audit found 29 system imports and two bundled
  private DLLs; the manifest declares `VCRUNTIME140.dll` as a system
  prerequisite. The packager's empty-working-directory smoke passed.
- A copy of that package was launched from a separate output directory while
  its current working directory was empty. Both
  `--smoke --backend=d3d12` and `--smoke --backend=vulkan` exited 0 and logged
  the NVIDIA GeForce RTX 2080 SUPER as a discrete adapter. The host's bounded
  smoke exits only after a successful presented frame and after in-flight work
  drains. This is first-present evidence on the development machine, not a
  clean-machine installation test. Logs are under
  `out/package-relocation-review-8698a9cc0f0b420d9f53b36b06416891/`.

### Hosted status before integration — `0aa708d`

At that pre-integration check, GitHub reported the `0aa708d` PR head as draft
and unmergeable. Windows foundation, Linux/lavapipe, Chromium, macOS foundation,
arm64 Metal, icon reproducibility, and consumer distribution passed on that
head. Its macOS packaging job failed before the WebGPU package build because
the workflow combined static SDL with shared AccessKit. The integration
selected shared SDL and AccessKit while retaining static wgpu-native; its
successful hosted package result is recorded in the exact-head section above.

Phase 4 remains open despite the green hosted gate. Windows live border-resize
and mixed-DPI movement remain unverified because
the automation could not acquire foreground ownership. Physical Mac/Linux
application validation, clean-machine package installation, human-audible
confirmation of Punks playback, genuine OS/driver-initiated device loss, and
physical browser IME/accessibility checks also remain open. Punks full-track
playback itself is recorded in the
[2026-12-07 full-track follow-up](../../validation/punks-webgpu-full-track-windows-2026-12-07.md).
SDL_GPU remains the production default; Phase 5 remains gated on Phase 4
acceptance.

## Local pinned-toolchain rerun — exact PR head `0aa708d` (2026-12-03)

On Windows, reran the complete suite and the WebGPU-specific native packages
against the exact PR head using Odin `dev-2026-12-nightly:709b1cf` from the
hash-verified SDK installed under `out/`:

```powershell
.\tools\test.ps1 -Odin .\out\odin-dev-2026-12\sdk\dist\odin.exe
.\tools\test.ps1 renderer\webgpu -Odin .\out\odin-dev-2026-12\sdk\dist\odin.exe -WebGPU
.\tools\test.ps1 host\presentation -Odin .\out\odin-dev-2026-12\sdk\dist\odin.exe -WebGPU
```

All three commands passed. The focused packages ran 10/10 renderer tests and
7/7 presentation tests. The full runner repaired an extracted AccessKit library
from its verified archive, passed the AccessKit ABI and external-consumer/UIA
checks, all Alicorn suites, and the WASM package-boundary build. It exited 0;
Odin emitted existing large-stack and memory-tracking diagnostics that did not
fail the run. The first sandboxed invocation stopped before tests because
`File.Replace` on the generated AccessKit cache was denied; the successful run
was retried with permission for that cache repair.

The PR branch still records `c02042b` as its base snapshot. At 2026-12-04
00:49 UTC, live `master` points to `4803d5b91914a5eb652144091e962648383b80ed`;
GitHub reports PR #282 as not mergeable. The comparison from the recorded merge
base shows three master-only commits touching 25 files, including runtime text
and style, build/run tooling, `examples/README.md`, and the new Timeline Lab.
Integrate that base and rerun hosted checks before treating this candidate as
current. The results below are for `0aa708d` before that integration.

At 2026-12-04 00:49 UTC, exact-head hosted checks showed Windows foundation,
Linux/lavapipe, Chromium, icon reproducibility, and Windows/Linux/source-archive
consumer jobs passing. The Windows job in native packaging also passed. The
macOS foundation, arm64 Metal, macOS packaging and macOS consumer jobs remained
queued; those are not passes. See [PR #282 checks](https://github.com/Carnival-Science/Alicorn/pull/282/checks).

### Hosted macOS results (2026-12-05)

For `0aa708d`, [foundation and Metal effects](https://github.com/Carnival-Science/Alicorn/actions/runs/47223663840),
[arm64 WebGPU](https://github.com/Carnival-Science/Alicorn/actions/runs/47223664017),
and [consumer source distribution](https://github.com/Carnival-Science/Alicorn/actions/runs/47223663958)
passed. The [macOS packaging job](https://github.com/Carnival-Science/Alicorn/actions/runs/47223664049/job/144672172617)
passed both SDL package launches, then stopped before building Example 16.
The workflow requested static SDL with shared AccessKit, a combination the
macOS packager rejects explicitly. The local workflow correction requests
shared SDL and AccessKit while retaining static wgpu-native and its provenance
and license audits. YAML validation passed, and the packager accepted the
corrected linkage flags and reached metadata validation. The full Windows suite
with Odin `dev-2026-12-nightly:709b1cf` exited 0 on the local tree. The corrected
WebGPU package still needs a hosted macOS build and launch smoke.

The Metal feasibility job's packaged launch used the default Hello example
without `--webgpu`. The local workflow labels it as the SDL_GPU reference.
The separate native packaging job builds Example 16 with `--webgpu` and
requires first-present evidence. Its audit also checks that SDL and AccessKit
are bundled and that no shared wgpu-native library is bundled. Both workflow
files parsed successfully. A synthetic bundle passed the audit, and removing
its AccessKit dylib caused the audit to fail.

On December 5, GitHub still reported [PR #282](https://github.com/Carnival-Science/Alicorn/pull/282)
as unmergeable. Compared with current `master` at `d3ccc03`, the PR head
was 81 commits ahead and nine behind. The results above apply to
`0aa708d` before integration with that base.

The branches both changed the example build and run scripts, the example
index, and `tools/common.sh`. Timeline Lab and the AliKit showcase use
different full directory names, so the build-all output paths are distinct.
When resolving the example script conflicts, retain shared wgpu-native for
both examples and retain the AliKit collection argument for the showcase.
Rerun both example entry points on the integrated tree. The local Linux and
macOS WebGPU workflows now include the continuation branch in their push
filters, matching the browser workflow.

### Windows live-resize runner handoff (2026-12-03)

The runner now accepts an optional `-FocusTimeoutMs` (default 8 seconds) and
temporarily attaches the foreground and SDL window input queues during its
foreground request, following the native UI runner's activation method.
PowerShell parsing passed. Runs with both 30-second and default 8-second focus
windows still reported focus and gestures as `UNTESTED`: the runner created its
SDL window, but Windows withheld foreground ownership. No drag,
frame-continuity sample, or latency measurement was produced. The resize
acceptance gate remains open.

The full prescribed Windows suite was rerun after this runner change with the
pinned Odin SDK and exited 0. The default sandbox again denied `File.Replace`
while repairing the generated AccessKit cache; the permitted rerun repaired
the extracted library from its verified archive and passed ABI,
external-consumer/UIA, Alicorn, and WASM package-boundary checks. Existing
compiler stack and memory-tracking warnings were non-failing.

## Windows matched workload rerun — `0aa708d` (2026-12-05)

Ran the existing eight-scenario matrix with three repeats per backend, 32
frames for the description workloads, and a 1,200 ms idle hold. The fixture
used 720×480 logical windows on Windows 10 build 19045, the pinned Odin
`dev-2026-12-nightly:709b1cf`, SDL 3.4.20, and an NVIDIA RTX 2080 SUPER
(driver 595.97). D3D12 and Vulkan both reported a discrete GPU.

The harness completed 72 runs. Correcting the PowerShell median index and
recomputing from the original CSV yielded 129 passes and two failures. Both
failures reproduce SDL_GPU's geometry reuploads on identical descriptions
and transform-only animation. All WebGPU expectations passed. One SDL_GPU
multi-window run still produced three primary descriptions, compared with
two in its other two runs and one in all six WebGPU runs.

For the 10,000-item scroll, all backends reported 32 submissions, 33
descriptions, and 31 wakes. Median run-level CPU encode p50/p95/p99 in
microseconds was 120.6/846.4/2,114.4 for SDL_GPU, 222.2/318.9/375.7 for
WebGPU D3D12, and 148.7/247.4/397.9 for WebGPU Vulkan. WebGPU had higher
median encode cost and lower tail encode cost in this sample. Each settled
run reported one submission and zero app wakes over the idle hold.

The per-run logs, raw CSV, corrected expectations, and corrected summary live
under `out/webgpu-phase4-workload-0aa708d/matrix/`. The first strict run exited
1. The median calculation rounded an odd-length midpoint instead of
truncating it, selecting the largest of three samples. Checks with empty,
one-, three-, and four-sample inputs passed after correction. The two
SDL_GPU upload expectations still fail with the corrected calculation.
The matrix measures CPU stages in a synthetic workload. It leaves GPU
execution time, end-to-end latency, and sustained downstream acceptance open.

### Windows process working set

Repeated the settled and 10,000-item scroll workloads four times per backend
with the same binary (SHA-256
`f3910c4a92f2ef0964c6ed7332db5792e6a7dd14fe477c49d3c1e16842f47a16`).
An external PowerShell runner refreshed the Windows process counters and read
`PeakWorkingSet64` approximately every 20 ms until exit. The table gives the
median and range of the last observed OS high-water values in MiB.

| Workload | SDL_GPU D3D12 | WebGPU D3D12 | WebGPU Vulkan |
| --- | ---: | ---: | ---: |
| Settled | 255.4 (255.3–255.6) | 349.9 (349.9–350.0) | 307.4 (307.4–307.7) |
| Scroll, 10,000 items | 265.6 (265.3–265.7) | 351.4 (351.3–353.0) | 309.2 (309.1–309.3) |

All 24 processes exited successfully. Three scroll runs presented 31 of 32
planned frames (two SDL_GPU D3D12, one WebGPU D3D12). The table includes
those runs. An initial run also logged a WebGPU D3D12 scroll with 32 builds
and 31 presents. The lower-count runs leave frame-count repeatability open.

Runtime persistent allocations were within 4 KiB across backends for each
workload. WebGPU's higher process working set was already visible in the
settled workload. These OS counters include mapped and driver pages and
cannot attribute the increase or measure GPU residency. The difference
needs checking under sustained downstream workloads before desktop acceptance.
The runner is `out/webgpu-phase4-working-set.ps1`. It uses the instrumented
binary built by `tools/bench_webgpu_vs_sdlgpu.ps1 -Matrix`. Raw measurements and process logs are
in `out/webgpu-phase4-workload-0aa708d/working-set-repeat/`.

## Windows browser hardware fixture — `0aa708d` (2026-12-05)

Built Example 15 for `js_wasm32` with pinned Odin
`dev-2026-12-nightly:709b1cf` and the canvas presenter enabled. Staged the
matching Odin JavaScript runtime and wgpu bridge and applied the eight
one-shot callback patches. Served the build at loopback port 8769.

The in-app browser reported a non-fallback NVIDIA Turing adapter. Its
asynchronous core, compositor, effects, accessibility-material, and
controlled text field readbacks passed. The issue #248 composition comparison
reported zero pixels with channel delta greater than one.

Two shrink/restore cycles returned to demand-driven idle. The observed
backing sizes in the measured cycle were 1208×679, 870×489, and 1208×679.
The restored canvas showed the rendered controls. Clicking the rendered
button after resize displayed “Button input reached the Hosted_Runtime.”
No browser console errors were observed in this run. The semantic proxy
pointer click did not change the visible content, so this run only verifies
the canvas pointer path for activation.

The staged files are under `out/webgpu-phase4-browser-0aa708d/`. This
fixture run establishes browser hardware rendering and resize recovery.
Physical IME, assistive technology, driver loss, and browser performance
remain separate acceptance items.

### AliKit browser showcase

Built Example 19 with the locked AliKit and Odin revisions and opened it in the
same in-app browser. Keyboard activation selected Spectrum and Studio, moved
progress from 58 to 59, dismissed and restored the notice, and saved the
in-memory export preset. Dialog dismissal restored focus to its opener.

The segmented control still painted the blue selection under Waveform after
the semantic selection and visible status changed to Spectrum or Timeline.
Both keyboard and canvas pointer selection reproduced this. Browser visual
parity for the indicator remains open.

The investigation found an independent browser scheduler error. A deadline
that elapsed during a frame could be dropped, leaving the scheduler idle.
The scheduler now queues one animation frame for an overdue deadline and
returns to idle when the runtime clears it. The fake-clock regression failed
before the fix and passed afterward. The browser host JavaScript suite also
passed. A browser retest with a fresh scheduler asset still reproduced the
segmented indicator mismatch.

The next trace localized the mismatch to AliKit
`58e8e0166d8e3f2fc414326ca7fc92c362cfb033`. After Timeline became selected,
the component still queued a zero translation with status `.Ok`. The
indicator was reading the roving focus index, which can stay on Waveform
when the app accepts a pointer or semantic selection. The staged AliKit
patch uses the accepted selection index and hides the indicator when there
is no selected item. A regression failed on the old component and all six
segmented tests passed with the patch. The rebuilt browser showcase painted
the indicator under Timeline after keyboard activation and under Spectrum
after a canvas click. The pinned checkout and lock remain unchanged. The
reviewable patch is
`out/alikit-motion-trace-0aa708d/alikit-segmented-selection.patch`.

The fix is now on the separate [AliKit review branch](https://github.com/samanshaiza004/alicorn-kit/tree/codex/segmented-selection-indicator)
at `c9fb7950ff36e100e363d1006e909f19d2043de0`. AliKit's full Windows suite
exited 0 against its exact Alicorn `83e64c0` and AccessKit `e290e5f` pins.
The native segmented example smoke presented one SDL_GPU D3D12 frame and
exited 0. AliKit's default branch still needs to take the fix before updating
the standard Alicorn showcase pin.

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
[`tools/webgpu_ui_input_smoke.js`](../../../tools/webgpu_ui_input_smoke.js).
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
