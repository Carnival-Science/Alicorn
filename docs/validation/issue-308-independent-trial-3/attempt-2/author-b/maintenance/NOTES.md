# Kiln Desk

## Run it

Run these commands from this folder. The native build uses the installed Odin and SDL3. Its first build downloads the pinned AccessKit binding and library into `build/native-deps/`. Set `ALICORN_ODIN` to use a different installation of the pinned compiler.

```sh
./build_native.sh
./build/app
./build_native.sh test

./build_web.sh
python3 -m http.server --bind 127.0.0.1 --directory build/web 8765
```

For the web build, open `http://127.0.0.1:8765/` in Chromium with WebGPU enabled. `build/web/` is the complete folder to serve. On macOS, pass `--large-text` to `./build/app` for 150% text.

## State and lifecycle

- `App` lives in package storage so both hosts can borrow it for the session. `on_initialize` registers the light and dark themes. `on_start` acquires the Potter buffer, seeds the queue and Cone, and saves the host's waker. The queue stores an ordered array of piece IDs. Glaze, priority, and retained row keys use those IDs, so moving a row preserves its state and accessible identity.
- The first completed description arms one host deadline. Native starts one worker on that deadline. The worker fills the app-owned record array, publishes completion under a mutex, and wakes the UI thread. `on_wake` joins and releases the worker and makes the records available to the renderer.
- The browser uses the same one-shot deadline and a short generation pass on the browser thread. It publishes completion and wakes the renderer through the same `on_wake` path. Both targets render only the range returned by Alicorn's fixed-height virtual list. The supplied `kiln_status` procedure provides the loading and ready lines. The archive arms no work after completion.
- `on_stop` cancels an outstanding deadline, joins any remaining native worker before releasing its storage, destroys the Potter buffer, and clears the app state. In Chromium, the host calls `on_stop` on normal page teardown. If the process or tab is killed, the operating system or browser reclaims the session. Edits are session-only.
- Cone uses an always-present single-select listbox. Each option has a visible label and exported selected state. Arrow keys and Home/End move the selection and focus. Removing the priority piece clears priority. If a removal eliminates the focused trigger, focus goes to the closest remaining Options button.

## References used

- Alicorn `docs/getting-started.md`, `docs/guide.md`, `docs/layout.md`, `docs/recipes.md`, `docs/consumer-recipes.md`, and `docs/reference.md`.
- The vendored `alicorn-odin-ui` authoring skill and `testui/README.md`.
- Example 02 Form for the text buffer and controlled checkbox. Example 12 Segmented Control for button-owned interaction and choice semantics. Example 20 Responsive Overlays for the menu, modal Escape handling, focus restoration, and large-text verification. Example 21 Portable Lifetime for the worker, browser startup, appearance, and WebGPU build.
- Alicorn source revision `3b1b46fad9f30a59fe86c1bc539f5b056e8978b4`. Odin reported `dev-2026-12-nightly:709b1cf`. All 535 original Alicorn files matched the archive manifest's SHA-256 hashes after the build.

## Verification

Elapsed time was about 14 minutes, including build and check-service waits.

```sh
odin version
odin root
pkg-config --modversion sdl3
./build_native.sh
./build_native.sh test
./build_web.sh
python3 checks/client.py native ./build/app seconds=5
python3 checks/client.py native ./build/app seconds=6 --capture-after=3
python3 checks/client.py native ./build/app seconds=6 --large-text
python3 checks/client.py browser build/web '[{"wait":1300},{"shot":"desk-light.png"}]'
```

- All four deterministic TestUI tests passed. They cover the seeded queue and glaze identity through reordering and toggling, menu and dialog focus restoration, priority and removal, Unicode commits, pointer and arrow-key Cone selection at 150% text, and deferred archive adoption. The archive test confirms that only a bounded range is realized, scrolls to Firing 2500, then advances time with zero new descriptions.
- [Native first frame](check-results/native-113230-000/screenshot.png) shows the Potter value, Mid, the five queued pieces, and the archive loading state. The [native log](check-results/native-113230-000/log.txt) reports Cocoa, SDL 3.4.20, Metal, two primary GPU submissions, one application wake, about 7.3 seconds idle after the last submission, and a successful exit. The capture service takes the first frame. The worker test verifies the state and rendered ready line that follow the wake.
- [Chromium light capture](check-results/browser-113025-000/screenshot.png) shows the ready line, twelve firing names, and the archive scrollbar. In the final bundle, the [dark Potter capture](check-results/browser-113256-000/potter-focus.png) shows the Unicode edit and focus outline. The [Cone capture](check-results/browser-113256-000/cone-high.png) shows keyboard selection of High, and the [menu capture](check-results/browser-113256-000/removed.png) shows both piece commands. The [final browser report](check-results/browser-113256-000/report.json) records the selected option, checkbox states, and twelve realized list items, with zero console messages, exceptions, or missing assets.
- The same check service replayed browser clicks, text input, keys, wheel input, and screenshots with `python3 checks/client.py browser build/web '<actions JSON>'`. The slower browser replay, the 430 × 540 browser capture, and the native 150% capture timed out after the check service stopped answering. TestUI verified the compact 150% layout, priority, dialog dismissal and removal, and scroll-to-end cases.

## Build and verification corrections

- The first Odin builds rejected bare enumerated-array elements and runtime indexing of compile-time array constants. The name tables now use keyed array initializers and runtime-indexable storage. The font role is `.Monospace`, and the scoped navigation key switch is partial.
- An initial native launch reported that a style scope requires a described container. The overlay callback now opens a modal boundary before pushing the theme. The context menu uses Alicorn's own base styling for its panel and items.
- The first test compile used the typed `ui.run` context where TestUI expects `^Runtime`, and used `id` for an element's `semantic_id`. A native build started before that correction reported the same package errors. The test fixture now uses the documented callback and identity fields.
- The first archive scroll test looked up a semantic scroll role that the default virtual list does not publish. The app now publishes a named list with its logical count and realized range. The test locates a rendered record for the pointer position.
- The first browser run requested a missing favicon. The final page declares an empty favicon. The rapid browser replay verified that the menu opened. I submitted a slower replay to check the rest of that sequence. Two browser checks launched in the same instant collided on the check client's temporary request name, so I resubmitted the compact check separately.

## Platform limitation

The vendored macOS appearance monitor observes light and dark mode and other accessibility preferences, but does not deliver the macOS preferred reading size to the application. The app follows host text scaling when the host supplies it. Use the `--large-text` fallback on this native build. Chromium uses the vendored host's text-scale observation and the page's opt-in metadata. [Apple's description of preferred reading size](https://support.apple.com/en-bw/guide/mac-help/mchld786f2cd/mac)

## Maintenance

Elapsed time was about eight minutes, including build and check-service waits.

- `main.odin` seeds Moon jar, Wall tiles, Celadon bowl, Tea set, and Tall vase in that order and stores the latest removal in `App`. `desk.odin` restores that record at its saved index, restores its glaze, and moves focus to its Options button. A second removal replaces the saved record.
- `desk.odin` puts priority, archive status, and Undo remove below the workspace scroll area and makes that area keyboard-scrollable. `archive.odin` keeps the virtual list in the workspace. `kiln_status.odin` adds the full-width, wrapping “The kiln is free tonight” line when the archive is ready. The layout follows Alicorn's Responsive Overlays example.
- `desk.odin` gives the selected Cone option the group's tab stop. Home and End select and focus Low and High, respectively. Tab leaves from any selected option. Pointer and semantic selection still work on all three options.
- `options_native.odin` and `main.odin` add `--compact` for a 400 × 560 native launch. Combine it with `--large-text` to reproduce the 150% text setting. `main_test.odin` covers the starting order and glaze, undo after reorder and consecutive removals, Cone keyboard traversal, and status visibility during compact scrolling. The wrapping check narrows the window to 250 logical pixels.

```sh
odin version
./build_native.sh
./build_native.sh test
./build_web.sh
python3 checks/client.py native ./build/app seconds=5 --compact --large-text --capture-after=3
python3 checks/client.py browser build/web '[{"size":[400,560]},{"wait":1000},{"shot":"maintenance-compact.png"}]'
python3 -m http.server --bind 127.0.0.1 --directory build/web 8765
./build/app --compact --large-text --capture-after=3
SDL_VIDEODRIVER=offscreen ./build/app --compact --large-text --capture-dir=build/maintenance-native-offscreen --capture-after=0
'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' --headless --no-first-run --disable-breakpad --disable-crash-reporter --user-data-dir="$PWD/build/maintenance-chrome-headless" --dump-dom http://127.0.0.1:8765/
```

Both builds succeeded and all six TestUI tests passed. The test at 400 × 560 and 150% text reads the pinned lines before and after scrolling, reaches the last queue row and the archive, and verifies that the footer still fits with Undo remove visible. Every browser asset returned HTTP 200 on localhost. Node parsed the generated JavaScript and compiled `app.wasm` as a WebAssembly module.

During verification, Odin rejected `-test-name`, a typed array literal in the `for` header, and an enum-indexed array literal with missing cases. The final suite uses a local array, lists every glaze case, and runs without a filter. The first compact archive assertion searched for decorative row text. The final test queries the semantic list item for its rendered glyphs and scrolls from outside the inner archive list to exercise the workspace. The starting `git status` command also established that this folder has no Git metadata.

Window verification is blocked. The native and browser check service timed out on both attempts for each target. Direct Cocoa startup failed because SDL detected no display. SDL's offscreen driver failed to initialize OpenGL. Local Chrome returned its version and exited with status 134 on headless startup before loading the page. The prior screenshots above predate these changes.
