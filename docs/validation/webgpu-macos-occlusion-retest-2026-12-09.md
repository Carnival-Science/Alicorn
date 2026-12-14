# Physical macOS occlusion retest — PR #282 head `f5353de` (2026-12-09)

This executes the [physical macOS occlusion retest runbook](../archive/validation/webgpu-macos-occlusion-retest-runbook.md)
against [PR #282](https://github.com/Carnival-Science/Alicorn/pull/282) head
`f5353de8404ecd22a3400a00c2700745c4b9c686`, which contains the occlusion and
exposure fix `83398fa` and its record `0ebd2e7`. It follows the
[2026-12-07 reactivation finding](../archive/validation/webgpu-ci-continuation-2026-12-03.md#physical-macos-reactivation-finding--2026-12-07)
and replaces the earlier attempt that could not capture arguments, stdout or an
adapter line.

It is not the full [macOS hardware session](hardware-validation-macos.md) and
closes nothing in [#211](https://github.com/Carnival-Science/Alicorn/issues/211)
by itself.

## Environment

| | |
| --- | --- |
| Machine | MacBook Air `MacBookAir10,1`, Apple M1, built-in display, physical hardware |
| OS | macOS 27.2.1 (build 26B131) |
| Commit | `f5353de8404ecd22a3400a00c2700745c4b9c686` (worktree, detached) |
| Odin | `dev-2026-12-nightly:709b1cf` from `tools/setup_macos_odin.sh` |
| wgpu-native | `v29.0.1.1` static, from `tools/setup_macos_wgpu_native.sh` |
| Package | `tools/build_native_release.sh … --webgpu --wgpu-linkage static --accesskit-linkage shared`, Example 16 |

## Build and packaging

The runbook's build commands ran unchanged on a fresh Odin directory and a fresh
checkout. The packager extracted the shared AccessKit library, signed the
bundle and the published-bundle empty-directory launch smoke passed. That is the
first run of the `bf8f77d` macOS packaging path on a Mac. Compiler warnings were
the existing stack-size warnings in `native/sdl_gpu` tests
([build tail](raw/webgpu-macos-occlusion-retest-2026-12-09/build-tail.txt)).

## Launch and adapter

The runbook's Launch Services route worked as written on this machine:

```sh
open -n --stdout "$PWD/out/macos-retest/stdout.log" --stderr "$PWD/out/macos-retest/stderr.log" \
  "$PWD/out/native-package/macos-webgpu-retest/Alicorn Native WebGPU Probe.app" \
  --args --timings --capture-dir="$PWD/out/macos-retest/captures"
```

The process command line contained `--timings --capture-dir=…`, the stdout log
received the runtime lines, and the stderr log stayed empty for the whole session
(saved as `stdout.txt` and `stderr.txt`, because `*.log` is git-ignored).
The adapter line is:

```text
[alicorn-webgpu] adapter backend=Metal type=IntegratedGPU vendor= architecture= device=Apple M1 description=
```

Every bundle repeats it as `backend.name = webgpu/Metal`,
`adapter_type=IntegratedGPU … device=Apple M1`. The adapter is the physical
Apple GPU through Metal, not a software or translation adapter.

## Steps

The window drew and never went black at any step. Every return was checked
before any input reached the window.

| # | Step | Result |
| --- | --- | --- |
| 1 | First frame | **Pass.** Title, Increment, wake button, text field, file dialog and menu rows all drawn. |
| 2 | Hide, wait 5 s, reactivate | **Pass.** Frame back without click, resize or key. Run twice (also step 6). |
| 3 | Minimize with the yellow button, wait 5 s, restore | **Pass.** |
| 4 | Fully cover with a TextEdit window for 10 s, bring the probe forward | **Pass.** |
| 5 | Other Space for 10 s, return | **Pass**, both with a full-screen TextEdit Space and with the probe itself in a full-screen Space. |
| 6 | Repeat step 2, then drag the window edge | **Pass.** Two drags took the window from 720×480 to 472×339 logical points and the layout reflowed live each time. |
| 7 | Click a button, type into the text field | **Pass.** Increment went 1 → 2; real key events typed `retest 282` into the field. |
| 8 | F12 while healthy | **Pass.** Bundle 0002 written while healthy; bundle 0003 after the full lifecycle. The automatic launch bundle is 0001 ([raw](raw/webgpu-macos-occlusion-retest-2026-12-09/)). |
| 9 | Close with the red button | **Pass.** The process exited, no stuck window or process, and `events.jsonl` ends in `session.ended`. |

Also observed: leaving the probe's own full-screen Space with the green button
restored the window without Finder's help, which the earlier attempt needed.

### Surface state

All three bundles (0001 automatic at launch, 0002 on F12 after the resize and
input steps, 0003 on F12 after the full-screen round trip, just before Close)
record:

```text
hosted WebGPU: surface visible=true drawable=true device_lost=false window_visible=true
```

The third bundle shows 472×339 logical points at density 2.0,
`presentation_revision == submitted_revision == 314` and
`frame_needs_submission = false`, so the window had settled after its last
frame. Its [screenshot](raw/webgpu-macos-occlusion-retest-2026-12-09/capture-0003-screenshot.png)
is the application's own readback of the presented frame including the typed
text.

The `--timings` summary printed at shutdown reports `step_failures 0`,
`expose_events 302` and `expose_frames 233` across the resize drags.

## Deviations from the runbook

These are what was actually done, not what the runbook describes:

- **Dock click and Cmd+Tab.** Reactivation after hide, minimize, cover and
  Space return used `open -a <bundle>`, which delivers the same reopen and
  activate events to the application but is not a click on the Dock icon or a
  Cmd+Tab. Hide used the application menu's **Hide Alicorn** item, which is what
  Cmd+H invokes.
- **Resize.** The automation can only start and end a drag inside the target
  window, so the drags shrank the window from its corner. Growing the window by
  dragging was not exercised.
- **F12.** F12 was sent by the automation as a synthetic key event, not typed on
  the laptop's fn row.
- **Frame checks.** "The frame returned" was judged from window screenshots
  taken after each return, and from the F12 bundles. The application recorded no
  per-event trace of `WINDOW_OCCLUDED` or `WINDOW_EXPOSED`, so this run does not
  prove that macOS delivered an occlusion event for the covered case, only that
  the frame was present afterward.
- **Typing.** Keystrokes sent through background accessibility actions did not
  reach the field, so the typed text came from real key events with the window
  focused. The field's initial content was `Type here`, so it now reads
  `Type hereretest 282`.

## Hands-on session by the maintainer (same day)

The same build, copied to `~/Applications`, was then launched with
`--timings --capture-dir` and driven by hand on the same machine. The maintainer
reported that **all steps passed and no black window appeared**: a real Dock
click and Cmd+Tab for the reactivation steps, the physical trackpad for the
resize, fn+F12 for the capture and the red button for Close. That covers the
substitutions listed above. These observations are the maintainer's report;
the saved logs
([`raw/…/manual/`](raw/webgpu-macos-occlusion-retest-2026-12-09/manual/)) show
only the following:

- Adapter line `backend=Metal type=IntegratedGPU device=Apple M1`, empty stderr,
  `step_failures 0`, one F12 capture request, and a clean `session.ended`.
- The F12 bundle (`0002`, 289×480 logical points after resizing) reports
  `surface visible=true drawable=true device_lost=false window_visible=true`
  and `presentation_revision == submitted_revision == 63`.
- The automatic launch bundle (`0001`, two seconds after launch, 720×480)
  reports `surface visible=false … window_visible=false`. The window was
  launched from another application's shell and was most likely not yet
  visible or was occluded then; it is not a black-window observation, and the
  F12 bundle taken once the window was in use reports it visible. It is noted
  here because the first run's launch bundle reported `visible=true`.

## Not verified here

- Nothing from the runbook's step list: the substitutions above were repeated by
  hand and reported as passing, with no logs of the individual returns.
- Display sleep, lid close and an external display, which also suspend the
  drawable but are outside the runbook.
- The "window goes black, then F12" diagnostic, because the window never went
  black. There is no black-window bundle to compare.
- OS or driver initiated device loss, a physical Linux session and human
  audibility, which stay open in
  [#211](https://github.com/Carnival-Science/Alicorn/issues/211).

## Raw record

[`raw/webgpu-macos-occlusion-retest-2026-12-09/`](raw/webgpu-macos-occlusion-retest-2026-12-09/)
holds `stdout.txt`, the empty `stderr.txt`, `events.jsonl`, the three
bundles' `diagnostics.json`, `windows.json` and `inspector.txt`, the readback of
the last one, and the build tail. Home-directory and worktree paths were replaced
with `~` and `<worktree>`. Raw `screenshot.ppm` and `timeline.json` files were
left out for size.
