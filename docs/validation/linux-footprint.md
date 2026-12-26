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
