# Rounded clipping and Windows accessibility

## Plain panels reproduce the defect on master

The [baseline fixture](../../tests/fixtures/rounded_clip_baseline/main.odin)
ran against master `c0dc9cd` on Windows with SDL GPU and Direct3D 12.
Both panels use `clip=true`, a 28-unit corner radius and a 2-unit stroke.
Only the panel on the right has content. Its oversized blue child covers the
corners and the inside edge of the border. This happens without a scroll region.
Build the fixture against the baseline with the same Odin SDK and press F12
for a framebuffer capture.

![Empty rounded panel beside a clipped panel with square child paint](overflow-m5/rounded-panel-master.png)

The 470 × 255 framebuffer capture gives direct pixel evidence. The left
panel's top-left corner at (26, 74) matches the background RGB (14, 17, 23).
At the equivalent right-panel pixel (226, 74), the RGB is the child's
(76, 133, 166). The horizontal border pixels at (114, 72) and (314, 72)
are (240, 184, 89) and (76, 133, 166) respectively.

## Shared clipping design

[Paint composition](../../runtime/paint.odin) reduces inherited constraints to
rectangles. It intersects scroll content with the viewport and emits
scrollbar chrome after the children. The actual rounded contour lives in the
surface paint payload, which only shapes the surface itself. Ordinary pointer
targets, drag targets, wheel routing and scrollbar hit tests also use
rectangular checks in [input.odin](../../runtime/input.odin).

Retain the rectangular scissor for every draw. When a clipping surface has
rounded corners, carry an additional reference to its normalized inner
contour in sparse display metadata. Store the contour once per scope and link
to any rounded ancestor. Screens with rectangular clips need no contour
allocation or traversal. Whether the surface scrolls determines its
rectangular viewport. The clip should use the same finalized geometry,
stroke placement and visual-motion policy for painting and input.

The panel fill, material, border and effects keep the ancestor clip. Give
descendants both the panel's inner contour and its content viewport. Give
the tracks, thumbs and scrollbar corner the panel's inner contour with the
ancestor scissor, since they occupy space outside the content viewport.
Derive the inner contour from the existing surface radius normalization and
the inward part of the stroke. A centered stroke contributes half its
width, an inside stroke contributes all of it and an outside stroke
contributes zero. Asymmetric radii stay attached to their own corners.

Use the same contour chain to reject hits in invisible corners after the
cheap rectangle test. Apply it to the initial scrollbar hit and wheel
routing as well as child hit testing. Preserve pointer capture once a
visible thumb starts a drag. Keyboard focus and reveal still use the
allocated viewport and scroll state.

Prototype the renderer with nested stencil clip scopes first. Stencil tests
preserve painter order and handle textured content, text and custom geometry
without rewriting their vertices or changing their alpha. Verify antialiasing
at the boundary and track how the scope is restored when a backdrop pass
interrupts drawing. WebGPU prefix captures and SDL effect passes need the
same clip semantics as primary presentation. A binary single-sample
stencil alone can leave jagged edges. If multisampling and pass restoration
prove too costly, measure a cached coverage mask over the same shared
contours. Applying a fractional mask separately to overlapping children
can give a different result from clipping the combined subtree, so include
translucent overlaps in that comparison. CPU triangle clipping is practical
for a narrow solid-geometry prototype, but would also need UV interpolation,
cache invalidation and a separate treatment for backdrop composites.

Make the full composition path and the retained incremental splice agree
on clip metadata before enabling it for panels. Include contour changes in
the renderer's cache keys and the display damage calculation. Compare pixels
outside and inside the corner, across the stroke and at both scrollbars.
Exercise asymmetric nested clips, text and image draws, transparent material,
a backdrop pass and fractional presentation scales. Footprint and the
existing benchmark counters should be compared again once a renderer
implementation lands. The current investigation establishes the contract
and reproduction. The rendering fix remains a merge blocker.

## AccessKit startup failure

The standalone verifier at pin `51b85cd` enumerates top-level windows and
takes the first handle for the fixture's process. The process can own a
console window alongside its application window. In eight instrumented runs
it chose `ConsoleWindowClass`, whose accessibility tree lacks the fixture
button and field. Adding a five-second provider wait after binding that
same window failed all eight times.

Selecting the fixture's `OdinAccessKitNativeExample` class by process ID,
then waiting for its expected Button and Edit controls, passed eight of
eight runs. This ran the original invoke, value, text selection, limit and
shutdown assertions. The [verifier patch](overflow-m5/accesskit-window-selection.patch)
applies to the standalone AccessKit checkout. The dependency pin and its
verifier still need the correction for the normal suite to use it.

The full Windows suite completed with Runa 1.7.0 after substituting the
corrected verifier in a validation-only copy of the runner. The runner
built the same AccessKit example and ran its smoke test and UI Automation
assertions before running the rest of the suite. The standard runner
reproduced the original window-selection failure.

## Large-text menu baseline

Two Windows builds of Recording Review used the same Runa 1.7.0 candidate
and 430 × 540 logical viewport at 150% text scale. One used the original
`scroll_column` and one used `column(overflow=.Scroll_Y)`. Both displayed
the same truncated “Remove from queu...” label while the accessibility
tree exposed “Remove from queue…”. The new overflow call is not needed
to reproduce the truncation.

## M5 status

| Stage | Status |
| --- | --- |
| M5a rendering | Shared shape clipping and Windows SDL_GPU/WebGPU pixel regressions passed. Other native platforms remain in M5b. |
| M5b platforms | Windows, macOS and Linux automated checks passed. Physical IME, DPI and assistive-technology checks remain open. |
| M5c consumers and performance | Previous Windows results stand. Repeat the paired CPU runs after clipping. Independent consumer migration remains open. |

The Scratchpad failures, menu truncation and deep nesting costs remain
separate from the clipping defect.

## M5a rounded clipping implementation

Clipping surfaces now use their inner stroke contour for descendants and
scrollbar chrome. The same normalized, per-corner contour drives pointer and
scrollbar hit testing. Each ancestor contributes its own contour, so nested
clips intersect without adding layout nodes. The surface and its border retain
the ancestor clip, and the existing rectangular scissor path remains in use
for ordinary clips and bounded meshes wholly inside the rounded contours.

Both GPU backends lower the intersection to disjoint pixel-aligned scissor
bands and reuse prepared meshes. This uses pixel-center coverage at the clip
edge. It does not provide fractional edge antialiasing. Text and custom
surfaces can require multiple draws near a rounded clip; measure that cost
in M5c before release.

Windows D3D12 SDL_GPU and native WebGPU readbacks exercised nested asymmetric
corners, independent borders, and both scrollbars at 100%, 125%, 150%, and
200% scale. The shared oracle checks interior pixels away from antialiased
edges. The WebGPU test also disables an inner clip as a negative control.
Runtime tests exercise child and scrollbar hit testing. macOS and Linux
readbacks remain part of M5b.

Run the Windows SDL readbacks with `tools/validate_blending.ps1`. Run the
WebGPU test from the repository root with

```powershell
$root = (Get-Location).Path
odin test renderer\webgpu "-collection:alicorn=$root" -define:ODIN_TEST_NAMES=webgpu_renderer.test_rounded_clip_webgpu_pixels
```

The interactive review source is
`tests/fixtures/rounded_clip_review`.

## M5c follow-up on Windows

Sixteen alternating pairs compared the pre-overflow parent `c706e8a` with
`a072818`, built with the same Odin dev-2026-12 compiler and optimization.
The median of each run's warm p50/p95/p99 in milliseconds was:

| Workload | Parent | Candidate |
| --- | --- | --- |
| 10,000 ordinary containers | 4.958 / 5.787 / 7.070 | 5.218 / 6.391 / 7.363 |
| 1,000 scrolling containers | 1.275 / 2.042 / 2.537 | 1.331 / 2.199 / 2.752 |
| 32 nested regions, resize | 4.090 / 4.876 / 5.578 | 4.089 / 4.917 / 5.487 |

Allocation and retained-work counts matched in these runs. These timings
measure CPU layout and application description, not visible-frame latency.
The candidate measurements precede the subsequent scroll-offset correction.
The differences warrant further controlled investigation before accepting
performance parity.

An isolated Scratchpad `adb28fc` trial replaced the Git sidebar's explicit
scroll region and estimated extent with an overflow column. Rows needed stable
keys. Tests covered empty, twelve-file and shrinking lists, scroll position
and the commit button at the bottom. The trial exposed an offset reset for
fit-content columns with grow; the runtime correction retains the prior
viewport until layout clamps against the new one. The application trial is
not a merged Scratchpad migration. Punks `5571448` passed its 11 UI tests
against the candidate; this run did not migrate Punks to the overflow API.

On the Windows desktop, Japanese preedit, conversion, commit and Escape
cancellation worked in the scrolled field. A separate candidate popup was
not observed. The attempted display move did not establish a scale change.
Physical candidate placement and changing display scale remain open.

### Repeat after the offset fix

On the same Windows machine and compiler, 16 alternating pairs compared
`c706e8a` and `e169ea5` without other test processes running. These are
medians of per-run warm p50/p95/p99, in milliseconds.

| Workload | Parent | Candidate |
| --- | --- | --- |
| 10,000 ordinary containers | 3.678 / 4.189 / 5.594 | 3.692 / 4.304 / 5.714 |
| 1,000 scrolling containers | 0.959 / 1.145 / 1.710 | 0.967 / 1.190 / 1.778 |
| 32 nested regions, resize | 3.620 / 3.699 / 3.764 | 3.650 / 3.743 / 4.024 |

The p50 differences were 0.4%, 0.8% and 0.8%. The earlier larger
differences occurred while other test processes were active, so they cannot
be attributed to the implementation. The candidate adds checks for
horizontal extent and changing node kinds in layout and reconciliation.
The benchmark does not isolate their individual cost. These results do not
measure native frame latency or rounded-clip rendering.

The Scratchpad trial was also run through the full 258-test frontend suite
with its staged backend. Eleven tests failed on the migrated copy; all eleven
also failed with the original sidebar. The original had two additional
failures, including the new bottom-of-scroll regression and a backend
payload test. This comparison does not establish that the failures share a
cause, and the consumer suite remains unresolved. The sidebar change is an
isolated test copy and is not published to Scratchpad.

### Corrected Scratchpad test setup and native GPU probe

The Scratchpad runner disables session restore and recovery and sets the
diagnostic probe path. Repeating the tests with those settings reduced the
migrated sidebar run from 11 failures to three of 258 tests. The original
sidebar produced the same three failures and additionally failed the
bottom-of-scroll regression. The shared failures concern two pinned-menu
assertions and one theme-inspector provenance assertion. Their causes are
not established. The comparison uses Scratchpad `adb28fc` and the existing
isolated test checkout, including its pre-existing modifications.

Five Windows D3D12 runs used `benchmarks/gpu_frame` with 600 scrolling
frames each, 2x scale, and an RTX 2080 SUPER. The median of each run's
p50/p95/p99 was 0.518/0.624/0.812 ms for the application turn,
0.442/0.603/0.934 ms for GPU command encoding, and
0.222/0.546/0.669 ms for submit-to-fence. The turn and encoding values are
host CPU times. Submit-to-fence is a completion round trip, not GPU-only
execution. This fixture renders to an offscreen texture, so it does not
measure a native swapchain, display presentation, or input-to-visible
latency. Those measurements remain outstanding.

### Scratchpad assertion investigation

The two pinned-menu failures came from tests filtering for `Button` roles.
The actual semantic snapshot contains `Menu_Item` entries for Move up,
Move down and Remove pin, with Remove pin enabled. The theme inspector
reports the expected paper role, analytic relief and height, but its
resolution text is `read-only-target(cache=current)` rather than the
test's older `retained-cache` text. Updating those assertions in the
isolated migrated Scratchpad copy made all 258 frontend tests pass.
Neither the assertion changes nor the sidebar migration are published to
Scratchpad.

One Sky observation of a wheel input followed by a screenshot returned in
89 ms and showed the changed rows. That interval includes automation and
screenshot overhead. It is not a measurement of display presentation or
input-to-visible latency. A subsequent repeated-capture attempt failed in
the computer-use tool. Native input-to-visible latency remains unmeasured.

### Input timing investigation

The SDL WebGPU host previously marked input after dispatch using the current
clock. It now uses the SDL event timestamp for diagnostic telemetry and
converts the observed event age into the presenter's monotonic clock domain.
The duration measured after dispatch includes event handling and queue age.
Unknown or future timestamps fall back to the post-dispatch observation.
The presenter retains the oldest marker when handled events coalesce.

This is still a bounded input-to-submission estimate. Revision changes do
not prove that a particular input caused the submitted pixels, and the SDL
and WebGPU paths differ in their handling of ignored events. It does not
measure display presentation or physical input. A native scrolling fixture,
stable transaction and submission identities, clock calibration, and
correlation with displayed or dropped frames remain necessary.
[PresentMon's console documentation](https://github.com/GameTechDev/PresentMon/blob/main/README-ConsoleApplication.md)
describes its process filtering and presentation CSV output. A timestamp
proximity alone is not sufficient evidence that an input caused a displayed
frame. Perfetto export and automatic capture remain separate follow-up work.

### Input batches and timeline export

With WebGPU presenter timing enabled, handled inputs receive consecutive IDs.
A submitted timing sample records the first and last IDs and count of the
pending batch, along with the submission serial and display revision.
The native host prints these records with its timing report. A batch is a
candidate association, not a claim that each input caused the frame. Inputs
without a frame are discarded from this report. The sequence is local to a
presenter timing session and is reset when timing is re-enabled. The
current capture bundle does not yet export these batch records.

PresentMon 2.6.1 from the official release was signature-verified on Windows.
Its trace session failed with `access denied`: it requires an elevated
session or membership in Performance Log Users on this machine. No displayed
frame or input-to-display measurement was obtained. Input batches still need
explicit per-event outcomes and a proven mapping to PresentMon's displayed
frame identities before a latency distribution can be attributed.

After the account was added to Performance Log Users and the user signed in
again, PresentMon started successfully without elevation. A 60-second
capture of the SDL_GPU overflow review fixture while scrolling produced one
present record, using Composed: Flip and sync interval 1. Its
`MsUntilDisplayed` was 14.6345 ms. PresentMon reported `NA` for both input
latency fields. The capture did not identify which input produced that frame,
so this is one present-to-display observation, not an input-to-display
measurement or a latency distribution. The first 30-second attempt produced
no CSV. PresentMon warned that without elevation it cannot query some
short-lived processes or processes owned by another account; the successful
capture targeted the fixture by process ID.

`python tools/timeline_to_perfetto.py <capture>/timeline.json trace.json`
converts schema 1 flight-recorder captures into Perfetto-compatible JSON.
Work samples and pointer events become timestamped instant events. Timing
values remain attributes because the source does not establish their exact
start and end times. The conversion omits pointer coordinates, does not add
text content, and cannot establish relationships absent from the source.
Its clock is the source capture's monotonic clock, with no calibration to
another process. Perfetto export does not complete D1's unified timeline.

## M5b platform acceptance

`tools/validate_overflow_m5b.sh` runs the focused SDL_GPU and WebGPU
readbacks, the native text-input contract, SDL input mapping and accessibility
tests. The [platform workflow](../../.github/workflows/overflow-m5b.yml)
uses Metal on macOS and Mesa software Vulkan under Xvfb on Linux. A passing
software run establishes rendering correctness on that implementation only.

The [platform run for cd7bbd7](https://github.com/Carnival-Science/Alicorn/actions/runs/50738282145)
passed on macOS Metal and Linux Vulkan with Mesa software rendering.
Windows D3D12 also passed. All three checked 100%, 125%, 150% and 200%
scales with zero SDL pixel mismatches, and passed the WebGPU readback.
The native text-input contract and SDL input and accessibility tests passed
on each platform. Windows ran 15 input, 25 accessibility and one
accessibility-fixture test. Linux ran 15 input and 23 accessibility tests.
These tests do not establish native IME candidate-window placement or
screen-reader behavior.

For physical acceptance, run the native fixture on each target desktop.
Use `tools/native_sdl_gpu.ps1 -ManualIme` on Windows or
`sh tools/native_sdl_gpu.sh --manual-ime` on Unix. With a Japanese or
Chinese system input method, compose, select a candidate, cancel, commit,
move focus and repeat after scrolling and resizing. Check the candidate
window follows the caret at fractional display scale.

Launch `tests/fixtures/accessibility_contract` on the desktop and inspect
its button, disabled action, text value and focus with the platform's
accessibility inspector and screen reader. Check that invocation and value
changes reach the app. Record OS, scale, input method and assistive technology
versions with the result. The Windows standalone verifier window-selection
correction remains tracked separately.

For a scrolling field, launch `tests/fixtures/overflow_visual` with
`tools/run.ps1` or `tools/run.sh` using the fixture path as the argument.
The vertical panel contains an editable Name field below its rows.
