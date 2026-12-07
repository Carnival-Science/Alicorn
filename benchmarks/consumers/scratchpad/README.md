# Scratchpad consumer traces

Reusable real-consumer measurements for ordinary-path work (#265, #283, #284
and the #260 storage baseline). These files compile inside a Scratchpad
checkout, not in this repository.

| Trace | Source | What it covers |
| --- | --- | --- |
| Settings sequence | [`alicorn_consumer_settings_test.odin`](alicorn_consumer_settings_test.odin) | Real Settings surface: initial build, unchanged rebuild, resizes 900→720→480→720→900, text scale 1.5→1.25, category switch; retained-vs-fresh snapshot parity; optional request trace and cache-capacity replay. |
| UI dogfood scenes | Scratchpad's own `test_ui_api_dogfood_before_after_harness` | Settings/Appearance, Settings/Editor, document status and the recent-workspaces start screen: 32 warm root rebuilds each, plus idle checks. Single-process p95 is noisy (±18% observed); prefer the Settings sequence's per-process p50. |
| Scratchpad-shaped editor and audio mixer | [`benchmarks/ordinary_path`](../../ordinary_path/main.odin) in this repository | Headless typing, scroll, selection, resize, tabs, churn and idle on a Scratchpad-shaped scene; 1k/3k rows; a 32-strip mixer with unchanged, meter and fader-value turns. |

A real Scratchpad editor typing and scrolling trace is not here yet. Driving
the editor needs Scratchpad's backend document windows and optimistic edit
state (see its `editor_input_test.odin`), which is a Scratchpad-side harness
of its own.

## Running the Settings sequence

1. Check out Scratchpad and its locked Caliber. Point `.deps/alicorn` at the
   Alicorn tree under test: Scratchpad `#load`s its fonts through that path,
   so `--alicorn-root` alone is not enough.
2. Copy `alicorn_consumer_settings_test.odin` into
   `<scratchpad>/frontends/alicorn/`.
3. Run Scratchpad's suite once (`go run ./cmd/alicorn-dev test --alicorn-root
   <alicorn> --allow-alicorn-revision --odin <odin>`) to build the backend and
   Caliber libraries into `out/alicorn`.
4. Build only the harness and the dogfood test, optimized:

```sh
odin build <scratchpad>/frontends/alicorn -build-mode:test -o:speed \
  -define:ODIN_TEST_THREADS=1 -define:ODIN_TEST_TRACK_MEMORY=false \
  -define:ODIN_TEST_NAMES=main.test_phase265_consumer_settings_sequence,main.test_ui_api_dogfood_before_after_harness \
  -collection:alicorn=<alicorn> -collection:alikit=<scratchpad>/third_party/alicorn-kit \
  -collection:accesskit=<alicorn>/.deps/odin-accesskit \
  -collection:accesskit_c=<alicorn>/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static \
  "-extra-linker-flags:-L<alicorn>/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static -framework AppKit -framework Foundation -framework CoreFoundation -lobjc -lc++ -L/opt/homebrew/opt/sdl3/lib" \
  -out:<out>/consumer_settings
```

   Add `-define:ALICORN_MEASURE_REQUEST_TRACE=true` for the ordered request
   trace and capacity replay. Do not time a trace build.

5. Run with the frontend test environment:

```sh
SCRATCHPAD_PHASE265=1 \
SCRATCHPAD_BACKEND_LIBRARY=<scratchpad>/out/alicorn/libscratchpad_backend.dylib \
DYLD_LIBRARY_PATH=<scratchpad>/out/alicorn:/opt/homebrew/opt/sdl3/lib:<scratchpad>/frontends/alicorn/build/caliber-target/debug \
SCRATCHPAD_DISABLE_RECOVERY=1 SCRATCHPAD_DISABLE_SESSION=1 \
<out>/consumer_settings
```

## A/B protocol

- Build every arm with the same Odin compiler and `-o:speed`.
- Give the Alicorn trees under test paths of equal length. Node identity
  hashes the absolute source path, so a longer checkout path costs more
  hashing time and changes node IDs.
- Alternate arms in fresh processes (7 rounds), and compare the median across
  processes of each process's p50.
- Lines to read: `SP265 phase=... p50_ns=...`, `SP265 parity_failures=0`, and
  `UI_DOGFOOD ... local_p95_ns=...`.

Recorded uses: [#265 Phase 2 consumer acceptance](../../../docs/research/issue-265-phase2-algorithmic-scaling.md)
and [#283 identity generation](../../../docs/research/issue-283-identity-generation.md).
