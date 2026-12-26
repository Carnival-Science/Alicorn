# Linux process footprint (#292)

Download linux-footprint.json from the alicorn-external-hello-linux artifact
in Consumer source distribution. The job runs the external Hello consumer
with its smoke define, SDL_GPU, X11, Xvfb and Mesa lavapipe. The run helper
execs Hello in place. Once its window is visible, the observer hashes the
executable, waits three seconds and samples six times at one-second intervals.

To sample a local visible app with Python 3.11+ under the same user, run
`python3 tools/linux_footprint.py PID --revision SHA --profile "build flags, renderer, driver, session"`.
Leave the window untouched. Repeat with a fresh process for each trial.
Compare like profiles and inspect the raw samples for continued growth.

RSS counts resident pages in full. PSS apportions shared pages. Private
bytes sum private clean and dirty pages. These overlap and must not be
added. CPU is process user plus system ticks divided by clock frequency
and actual elapsed time, expressed as a percentage of one core. Zero
ticks cannot establish zero wakes. Executable size excludes dependencies.
These observations include software rendering in CI and cannot isolate
allocator use, GPU residency or physical desktop costs. Startup, interaction,
WebGPU comparison and package totals remain separate measurements.

## First CI observation

[Run 51899980221](https://github.com/Carnival-Science/Alicorn/actions/runs/51899980221/job/160461060737)
produced [these samples](raw/linux-hello-51899980221.json) with the initial
sampler at 8df0f0e6. The 9,875,728-byte executable matched the recorded
SHA-256. All six observations had 130,805,760 bytes RSS, 104,752,128 bytes
PSS and 83,480,576 private bytes across 13 threads. No CPU tick accrued
over 5.012 seconds (one tick represents about 0.20% of a core). This
first version timestamped after reading memory. Later samples timestamp
at the CPU read and include the resolution directly.
