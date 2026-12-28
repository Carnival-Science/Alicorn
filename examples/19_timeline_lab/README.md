# Timeline Lab

Timeline Lab is a small native editing surface for evaluating scroll feel as
well as scroll work. It has no audio engine or synthetic inertia. The OS sends
trackpad momentum through the normal native event path; Alicorn routes each
event using its retained scroll regions.

The deterministic session contains three distinct scrolling surfaces:

- A vertical virtualized track list with 100,000 stable logical rows. Each
  visible track contains a nested horizontal parameter strip, so vertical and
  horizontal movement can be tested at a nested boundary.
- A horizontal 30-minute waveform arrangement. Its waveform and ruler are
  generated from fixed formulas and only the visible time range is described.
- A freely pannable 10,000 × 6,500 logical-unit session map. Toggle
  **Auto-lock 2D axis** to compare locked and free diagonal movement.

## Run

Build both renderer choices into one executable; WebGPU is the default and
`--renderer=sdl_gpu` (or `--renderer=sdl-gpu`) selects the explicit SDL_GPU
override:

```sh
./tools/run_example.sh 19_timeline_lab
./tools/run_example.sh 19_timeline_lab --renderer=sdl_gpu
./tools/run_example.sh 19_timeline_lab --trace
```

On Windows, use `tools/run_example.ps1 -Example 19_timeline_lab`; pass
`-AppArgs @('--renderer=sdl_gpu')` or `-AppArgs @('--trace')` to select the
override or start with trace capture enabled. WebGPU requires the same
wgpu-native runtime as Example 16.

The timeline zoom buttons keep the center position stable. Control-scroll on
Windows/Linux or Command-scroll on macOS zooms around the pointer. Neither path
changes input momentum; it only changes application-owned timeline scale.

## Physical scroll review

Use the same MacBook and external display settings for this app and a familiar
reference such as Safari, Finder, VS Code, or a DAW. Compare SDL_GPU and WebGPU
with these gestures:

1. Move the vertical list with a very slow two-finger drag and check for
   fractional movement without stepping.
2. Flick the horizontal timeline quickly, then reverse direction during
   momentum. Check for immediate response and an even stop.
3. Scroll diagonally over the session map with axis auto-lock enabled and
   disabled. Repeat while moving the pointer into another region during
   momentum; the currently hit region is shown in the trace.
4. Scroll horizontally inside a track's parameter strip, then try vertical
   movement there to test handoff to the track list.
5. Zoom around a ruler point and check that the time beneath the pointer stays
   in place. Scroll to reveal later waveform data and pan the 2D map to expose
   new deterministic regions.
6. Repeat at 60 Hz and 120 Hz where available, then wait after every gesture
   to confirm the application returns to idle.

## Optional trace

**Capture trace** is off by default. Turn it on before reproducing a gesture,
then choose **Export trace**. The app writes a bounded TSV file named
`timeline-lab-scroll.tsv` in its working directory. Each export overwrites that
file, and capture stops after 2,048 events, so choose **Clear** before a gesture
and rename the file after exporting it. It records raw deltas, pointer position,
runtime offsets before and after routing, target region, changed receiver,
dominant axis (including nested handoff), and a monotonic callback time.
Events that moved nothing have a zero `frame_ready_ns`; leave them out of any
latency summary.

The SDL scroll event currently has no device source, gesture phase, or source
timestamp. The trace therefore cannot distinguish momentum from a new finger
movement. `on_after_frame` runs after Alicorn's completed description and
before native presentation; its frame-ready timestamp is not a GPU completion
or display presentation timestamp. Use the trace to inspect routing and offset
continuity, and use direct visual comparison for perceived motion and display
cadence. Records are buffered; the app does not print each event or refresh a
diagnostic panel while scrolling.

The TestUI regression covers fractional list movement, horizontal timeline
movement, 2D axis locking, nested horizontal-to-vertical handoff, and reaching
the far edges of the timeline and session map at the launch window size. OS
momentum, refresh-rate behavior, and physical presentation still require a
native session.
