# Issue #180: native momentum and scroll ownership

**Status: source audit complete; deterministic coverage added; physical trackpad
acceptance remains open.** This work deliberately adds no synthetic inertia,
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
