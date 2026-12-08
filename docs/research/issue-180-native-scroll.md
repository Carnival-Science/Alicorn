# Issue #180: native momentum and scroll ownership

**Status: closed with gaps on 2026-12-07. Trackpad review found a nested axis
leak that is not yet fixed.** This work deliberately adds no synthetic inertia,
gesture timer, or speculative owner latch.

## Findings

### Native momentum

Alicorn already enables macOS momentum in both SDL host entry points:

- `native/sdl_gpu/main.odin` sets `SDL_HINT_MAC_SCROLL_MOMENTUM` before SDL
  initialization.
- `host/sdl3/run.odin` does the same for the native WebGPU host.

The setter allows SDL's higher-priority environment override to win, so an
explicit opt-out is preserved. This matters because SDL 3.4.20 documents the
hint's default as `0` (no momentum), requires setting it before `SDL_Init()`,
and uses `1` to pass macOS momentum wheel events through. [SDL hint
contract](https://wiki.libsdl.org/SDL3/SDL_HINT_MAC_SCROLL_MOMENTUM) · [Pinned
SDL 3.4.20 Cocoa implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.20/src/video/cocoa/SDL_cocoaevents.m#L1743-L1761)

### Fractional deltas

`SDL_MouseWheelEvent.x/y` are `float`; `integer_x/y` are separately accumulated
whole ticks. Alicorn maps the floating-point values into `Scroll_Event` and
keeps whole ticks only as metadata. SDL 3.4.20's Cocoa adapter forwards precise
AppKit deltas as floats, while imprecise wheel input is rounded to whole ticks.
The runtime applies precise deltas directly to the retained offset, so small
events are not rounded individually. [Pinned SDL wheel event
definition](https://github.com/libsdl-org/SDL/blob/release-3.4.20/include/SDL3/SDL_events.h#L492-L506) · [Pinned Cocoa
mapping](https://github.com/libsdl-org/SDL/blob/release-3.4.20/src/video/cocoa/SDL_cocoamouse.m#L571-L599)

The host's existing direction contract is retained: it maps SDL's horizontal
axis into Alicorn's content-motion convention, preserves vertical direction,
and does not apply a second natural-scroll inversion. The new host regression
uses nonzero fractional values with zero whole ticks; the runtime regression
accumulates repeated fractional deltas at a fixed pointer.

### Gesture ownership and nested scrolling

The portable SDL wheel record contains a timestamp, window, mouse ID, deltas,
direction, pointer coordinates, and integer ticks. It has no gesture source,
begin/end phase, momentum phase, or cancellation marker. Cocoa supplies the
default mouse ID for these wheel events, so that field cannot identify a
trackpad or distinguish direct movement from momentum.

AppKit does expose direct `phase` and `momentumPhase`. Its event guide says
momentum is routed to the view under the pointer when momentum began, whereas
direct scroll events follow the view under the pointer. SDL's public wheel
record does not preserve the phase information needed to reproduce that
distinction for Alicorn's logical nested regions. [Apple `phase`](https://developer.apple.com/documentation/appkit/nsevent/phase-swift.property) · [Apple
`momentumPhase`](https://developer.apple.com/documentation/appkit/nsevent/momentumphase) · [Apple event-routing
guide](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/HandlingTouchEvents/HandlingTouchEvents.html#//apple_ref/doc/uid/10000060i-CH6-SW14)

Today, each `process_scroll` call hit-tests its current logical pointer. It
starts at the deepest eligible region and chains unconsumed movement through
scrollable ancestors when that region reaches an edge. The nested-edge tests
cover full and partial handoff. No owner is retained across events.

### Axis stability

`Scroll_Axis_Behavior.Auto_Lock` chooses the dominant axis independently for
each event. A sequence whose dominant diagonal axis alternates can therefore
alternate the selected axis. This is an observable property of the current
event-level API, not evidence that native trackpad momentum actually produces
axis jitter. SDL provides no phase/source to define a reliable gesture reset
for a cross-event axis latch. Separate wheel events must continue to receive
the ordinary per-event policy.

## Implementation

- Clarified that `Scroll_Event` represents one delta and carries no native
  gesture lifecycle; the runtime does not create inertia or latch across
  events.
- Added a host mapping regression for fractional SDL deltas when integer ticks
  are zero.
- Added a runtime regression for accumulating fractional deltas while the
  pointer stays over a nested scroll viewport as its content moves.
- Preserved existing nested edge chaining and per-event axis behavior.

## Validation

- `odin test runtime`: **643/643 passed**.
- `odin test host/sdl3/input`: **12/12 passed**.
- `./tools/test.sh --odin /opt/homebrew/bin/odin`: **blocked before test
  execution** because the environment could not resolve `github.com` while
  preparing the pinned AccessKit dependency. The focused runtime and SDL
  input packages compiled and ran independently.

## Decision

**NO-GO on synthetic inertia and on additional gesture state for now.** Native
OS momentum is already enabled by both SDL host paths. The source and runtime
audit found no reproduced ownership or axis defect that justifies adding
gesture state, and SDL's portable event does not carry the lifecycle needed
to make such state reliable. No AppKit adapter is warranted without a
physical trace demonstrating a real handoff or axis-stability failure.

Issue #180 remains open until physical macOS trackpad acceptance records a
bounded trace for a direct scroll, fast flick, momentum tail, reverse gesture,
diagonal movement, and nested/virtualized content under a fixed pointer. The
trace should contain event timestamps, precise deltas, pointer position,
effective region/axis, offsets, and input-to-submit/present timing only; it
must not capture application content. Repeat at 60 Hz and 120 Hz where
available, then confirm the runtime goes idle after the native stream settles.

This checkout did not independently verify physical pointer ownership,
momentum-tail routing, display presentation latency, or post-settle wakeups.

## Timeline Lab acceptance harness (2026-12-03)

Added Example 19, a small Acetate-inspired native timeline editor for physical
scroll-feel review. It uses only the public Alicorn UI/runtime entry points and
does not change runtime gesture ownership or add synthetic inertia.

The deterministic session includes a 100,000-row virtualized track list with
nested horizontal parameter strips, a 30-minute horizontal waveform timeline,
and a large two-dimensional session map. The map can switch between the
existing per-event `Auto_Lock` policy and free two-axis scrolling. Control- or
Command-scroll zooms the timeline around the pointer; its content is generated
from fixed formulas, with only the visible time/map ranges described.

Optional tracing is off by default and uses a fixed 2,048-record buffer. It
exports raw deltas, offsets before and after routing, the hit target, the region
whose offset changed, changed axes, and a runtime monotonic callback time. The
SDL `Scroll_Event` has no device/source or gesture-phase timestamp, so the
trace cannot separate direct input from OS momentum. `frame_ready` is recorded
after description and before native presentation; it is not GPU completion or
display presentation timing. The app does not print per-event records or
refresh a diagnostics panel during motion.

### Automated acceptance

- `./tools/check.sh examples/19_timeline_lab --odin /opt/homebrew/bin/odin`:
  passed.
- `./tools/test.sh examples/19_timeline_lab --odin /opt/homebrew/bin/odin`:
  **2/2 passed**. The tests cover fractional list and horizontal deltas,
  auto-locked and free diagonal movement, nested axis handoff, trace recipient
  identification, and pointer-anchored zoom.
- `python3 tools/test_application_tools.py --odin /opt/homebrew/bin/odin`:
  passed, including the macOS WebGPU RPATH check for a Homebrew-symlinked Odin
  executable.
- `./tools/run_example.sh --odin /opt/homebrew/bin/odin 19_timeline_lab
  --renderer=sdl_gpu`: the app compiled with both SDL_GPU and WebGPU choices.
  Launch could not initialize SDL because this execution environment has no
  display (`The video driver did not add any displays`).
- Full `./tools/test.sh` ran the AccessKit checks, foundation tests, and the
  package suites reached before its final native menu smoke. Those completed
  suites passed. The script stopped when the native menu-rebind smoke also
  found no SDL display. The native display-dependent tail therefore remains
  unverified here.

### Physical acceptance remains open

The lab is a harness, not a physical-scroll verdict. Compare SDL_GPU and
WebGPU against Safari, Finder, VS Code, and a preferred DAW on the same Mac.
Exercise slow fractional input, fast flick and reversal, diagonal movement,
pointer motion during momentum, nested handoff, and pointer-centered zoom. Run
at 60 Hz and 120 Hz where available, then confirm motion reaches visual rest
and the runtime returns to idle. Issue #180 remains open pending that session;
no physical gesture feel or display cadence is claimed by TestUI or this
headless build environment.

## Session on a display (2026-12-07)

Machine: MacBook Air (M1), built-in 60 Hz Retina display, macOS 27.2.1, Odin
dev-2026-11.

### Physical review (SDL_GPU)

One hands-on trackpad session on the session map reported no problems with
scroll feel. It also reported that the map did not visibly reach its bottom
right corner. The exported trace holds 252 events over 6.2 seconds in three
bursts, none dropped:

- One scroll region received every event. The pointer stayed within about
  107 × 11 logical units, so this does not test an owner change as content or
  pointer moves.
- Events arrived 16.7 ms apart at the median (21.8 ms p95).
- With auto-lock on, 60 events had motion on both axes. Two bursts never
  changed axis; the third changed once, from horizontal to vertical. No
  alternating-axis jitter appeared.

The trace has no momentum phase, so which events were OS momentum is inferred
from their smoothly decaying deltas, not recorded.

The trace's `frame_ready` timings are not usable. The Lab read the runtime's
cached monotonic time, which changes only when a host sets it, so the columns did
not span event handling and description. The Lab now reads its own clock. The
same applies to the description of `frame_ready` under the 2026-12-03 harness
section for traces taken before this correction.

### Defects found in the harness

All were in Example 19. None changed runtime scroll routing.

- The timeline and session map passed placeholder viewport sizes (2048 and
  1200). An explicit viewport is authoritative at description time, so the
  next frame clamped the offset to that placeholder: input near the far edge
  moved and snapped back, and the content end was unreachable. The trace shows
  it (offset 8180 returned to 7964). Both regions now use the resolved layout.
- The right column was fit-content height, which hid the lower timeline lane
  and left much of the window empty.
- The session map never called `scroll_region_end`.
- The playhead was positioned from the scroll offset, so it stayed still on
  screen while content moved.
- The trace omitted pointer position, and events that moved nothing took the
  next unrelated frame's time.
- The launch window (1480 × 960) was larger than this display's default
  desktop. It is now 1280 × 800.

The feel report and trace above were taken before these fixes.

### Automated and launch checks

- `./tools/test.sh`: passed, including the native menu and text-input smokes
  that had no display before.
- `./tools/test.sh examples/19_timeline_lab`: 5/5 passed.
- `python3 tools/test_application_tools.py`: passed.
- Both renderers launched on Metal at 1280 × 800. Their offscreen diagnostic
  captures of the first frame are byte-identical.
- An unattended 8-second SDL_GPU run made no submission in its last 2.5
  seconds. This is not a measurement of settling after momentum.
- CI for `4803d5b` failed in the macOS foundation and Linux WebGPU workflows
  because that commit cleared the executable bit on two tool scripts. Later
  commits restored both.

### Physical review after the fixes (SDL_GPU)

A second hands-on session on `fc442bc2` reported that scrolling feels good. This
run used an unoptimized build. Its trace holds 1,201 events in 22 bursts over 44
seconds, none dropped:

- Every burst kept one receiving region: session map, timeline, or track list.
  The pointer did not move within any burst.
- The track list took 350 vertical events and travelled about 2,250 rows under a
  fixed pointer without changing owner.
- The session map and timeline reached their far edges and held there, including
  the shorter timeline after zooming out with the buttons. Nothing snapped back.
- Some bursts reversed direction on the session map or timeline.
- The map changed axis within a burst three times, always on deltas of 0.3 or
  less. Auto-lock picks vertical when both deltas are equal, so a tiny diagonal
  can move the other axis by a few units.
- The host reported 24.3 ms input-to-submit p95 over its last 240 samples, and
  no submission in the 11.3 seconds before the window closed.

The session had no scroll inside a parameter strip and no Command-scroll zoom.

### Idle behavior (WebGPU)

A WebGPU window left open about 22 minutes presented 37 frames and none in its
last 14 minutes. It was not scrolled. The host still woke about four times a
second without presenting, from its 250 ms device-loss poll
(`SDL3_WEBGPU_DEVICE_LOSS_POLL_INTERVAL_NS`). This is not scroll state, but it
means the WebGPU host does not reach zero wakes.

### Physical review (WebGPU) and the nested axis leak

A hands-on WebGPU session found one problem: inside a track's parameter strip,
horizontal and vertical scrolling register together, so the row is hard to keep
in place while scrolling sideways. The trace (1,289 events in 27 bursts over 34
seconds) confirms it:

- 71 events moved a parameter strip and the track list together. 51 of them were
  horizontal-dominant, adding about 330 units of list movement.
- 16 bursts had more than one receiving region although the pointer did not
  move.

The cause is in `process_scroll`. A horizontal-only region ignores the vertical
component but does not consume it, so it passes to the vertical list.
`Auto_Lock` suppresses a minor axis only in a region that scrolls both ways.

A per-event dominant-axis rule across nested regions would have kept the list
still for those 51 events. The other 20 were not horizontal-dominant and would
still move it, so such a rule may not be enough alone. No fix was made here.

### Latency (WebGPU, optimized build)

A further hands-on WebGPU session (`--speed`, `--timings`) presented 1,491
frames. The host keeps the last 256 samples:

| CPU wall time (ms) | p50 | p95 | p99 |
| --- | --- | --- | --- |
| Input to submit | 6.2 | 17.6 | 20.7 |
| Step to present call | 6.1 | 8.5 | 14.4 |
| Runtime step | 2.1 | 2.6 | 3.0 |
| Renderer encode | 4.1 | 5.4 | 5.8 |

These are CPU times, not GPU completion or scanout. Input samples include every
kind of input the window received, not only scroll events. At 60 Hz a frame is
16.7 ms, so the input-to-submit tail is a little over one frame.

### Closed with gaps

#180 closed on 2026-12-07. These are to be picked up with the SDL_GPU retirement
(#212):

- The nested axis leak above.
- Command-scroll zoom, and the pointer entering another region during momentum.
- Scroll-only input-to-submit figures, SDL_GPU latency in an optimized build,
  and wakes after momentum settles. Display presentation timing is not measured.
- 120 Hz: not available on this machine.
- Scrolling with multiple windows and with reduced motion.
- A side-by-side comparison with a reference application.

The **NO-GO on synthetic inertia** stands. The NO-GO on extra gesture state
rested on no demonstrated defect; the axis leak is one, so revisit it with the
fix.
