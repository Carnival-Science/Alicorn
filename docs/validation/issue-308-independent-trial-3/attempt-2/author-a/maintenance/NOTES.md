# Kiln Desk

## Run

From this directory, with Odin `dev-2026-12` and SDL3 3.4.20 installed:

```sh
./build_native.sh
./build/app
./build_native.sh test
```

The native helper uses Alicorn's pinned AccessKit bootstrap and places its cache
under `build/native-deps`. The first build needs network access for that
dependency.

For Chromium with WebGPU enabled, use this from the same directory:

```sh
./build_web.sh
python3 -m http.server --bind 127.0.0.1 --directory build/web 8765
```

Open <http://127.0.0.1:8765/>. The script packages the WASM module, Odin
JavaScript support, and the vendored Alicorn browser host. It applies the
vendored WebGPU glue patch to the output copy of `wgpu.js`.

## State and lifetime

- `initial_app` creates the five queue entries, keyed by piece ID, and sets Cone
  to Mid. Each queue row owns its panel and uses the piece ID for retained
  identity. Moving swaps whole entries. Removing the priority piece clears
  priority. After a confirmed removal, focus goes to the next piece's Options
  button, the previous one if the removed piece was last, or Potter if the
  queue is empty.
- The same `App` and `render` run in both hosts. Package storage keeps the state
  alive after browser `ui.run` returns. The host gives the app a scheduler and
  waker, and `on_start` allocates the controlled UTF-8 Potter buffer. The
  supplied `kiln_status` procedure is copied verbatim into the main package.
  `on_wake` also drains Alicorn's semantic action queue and applies Potter
  value changes to that buffer. This is the path used by Chromium's Tab-focused
  accessibility text field.
- After the initial description, one 150 ms host deadline defers archive
  generation. The native deadline starts an Odin worker. It fills the app's
  fixed storage and wakes the owner thread. `on_wake` joins the worker before
  reading those writes, releases the thread handle, and publishes the result.
  In Chromium the same one-shot deadline runs the small generation job on the
  browser thread. It posts one wake so `on_wake` can publish completion.
- `ui.virtual_list` describes the range Alicorn requests for the archive
  viewport. The two hosts use the default wake invalidation policy to update
  the ready status, then sleep once the resulting presentation settles.
- Native close cancels the deadline if pending and joins any outstanding
  worker before destroying the editor buffer. Browser shutdown through
  Alicorn's page lifecycle cancels its deadline if pending, discards any pending
  publication, and destroys the same editor buffer. The archive itself is
  fixed-size storage in `App`, with no standalone allocation to release.
- Cone is an always-visible single-select list box. The underlying buttons
  handle pointer and keyboard activation. Arrow keys wrap between choices and
  Home and End jump to the endpoints. The options publish selection through
  Alicorn's list-box option semantics, which Chromium reflects via
  `aria-selected`. The HTML launcher forwards navigation and dismissal keys
  from the browser's semantic mirror to Alicorn's normal canvas input path.

## References used

The supplied Alicorn archive reports revision
`3b1b46fad9f30a59fe86c1bc539f5b056e8978b4`. I used its
[Getting Started](vendor/alicorn/docs/getting-started.md),
[UI authoring skill](vendor/alicorn/.agents/skills/alicorn-odin-ui/SKILL.md),
[guide](vendor/alicorn/docs/guide.md),
[public reference](vendor/alicorn/docs/reference.md),
[consumer recipes](vendor/alicorn/docs/consumer-recipes.md),
[layout guide](vendor/alicorn/docs/layout.md),
[themes](vendor/alicorn/docs/themes.md), and
[TestUI guide](vendor/alicorn/testui/README.md). The runnable references were
[Form](vendor/alicorn/examples/02_form/main.odin),
[Custom Segmented Control](vendor/alicorn/examples/12_custom_segmented_control/README.md),
[Responsive Overlays](vendor/alicorn/examples/20_responsive_overlays/README.md), and
[Portable Lifetime](vendor/alicorn/examples/21_portable_lifetime/README.md).
I also checked the [Unicode font fallback notes](vendor/alicorn/docs/unicode-font-fallback.md)
after seeing a missing glyph in the first Chromium capture.

## Verification and commands

- `odin version` reported `dev-2026-12-nightly:709b1cf`.
  `command -v wasm-ld` found a linker on PATH and
  `pkg-config --modversion sdl3` reported 3.4.20.
- `./build_native.sh test` passed all four TestUI tests. They exercise Unicode
  text and focus, stable queue identities and glaze state, priority, menu and
  dialog Escape, Cancel and Remove, pointer and keyboard Cone selection at
  default and enlarged text sizes, and archive loading, virtualization, end
  scrolling, and idle settlement.
- `./build_native.sh` built `build/app`.
  `python3 checks/client.py native ./build/app seconds=12 --smoke --smoke-hold-ms=3500`
  opened the real Cocoa window with SDL_GPU and Metal and exited with code 0.
  The first capture shows the usable queue and the preparing status. The SDL
  smoke log recorded two submissions and approximately 2.08 seconds idle
  after the last one. The application reported all 2,500 records from
  `Firing 0001` through `Firing 2500`, a joined worker, and a released editor.
  [Native capture](check-results/native-111231-000/screenshot.png) ·
  [Native log](check-results/native-111231-000/log.txt).
- `./build_web.sh` built `build/web/app.wasm`. I served and exercised it in
  Chromium using `python3 checks/client.py browser build/web ACTIONS_JSON`. On
  the final desktop run, Tab-focused Potter accepted ` — José`. End selected
  High when Cone was focused, the removal dialog returned focus to its opener
  on Escape, and the archive published only Firing 2489 through Firing 2500
  after the end scroll. Chromium reported no console errors, exceptions,
  or missing files.
  [Unicode and focus](check-results/browser-111208-000/potter-edited.png) ·
  [Restored focus](check-results/browser-111208-000/restored.png) ·
  [End of archive](check-results/browser-111208-000/archive-end.png) ·
  [Accessibility report](check-results/browser-111208-000/report.json).
- Additional Chromium checks showed that moving Tea set kept its glaze state
  and Tall vase's independent state, `Mark as priority` updated the priority
  line, and confirming removal dropped Tea set's checkbox and buttons from the
  accessibility tree. At 430×540 in dark mode, I edited Potter, selected High,
  opened the Options menu and confirmation by keyboard, and verified that
  Escape restored the same Options button from both overlays.
  [Priority and reorder report](check-results/browser-110456-000/report.json) ·
  [Confirmed removal](check-results/browser-110900-000/report.json) ·
  [Compact keyboard dialog](check-results/browser-111339-000/keyboard-dialog.png) ·
  [Compact restored focus](check-results/browser-111339-000/dialog-restored.png).
- `bash -n build_native.sh`, `sh -n build_web.sh`, and
  `cmp starter/kiln_status.odin kiln_status.odin` passed.

## Corrections during implementation

- I initially ran the native build before the package had an entry point.
  AccessKit bootstrapped successfully, then Odin reported missing `main` and
  `App`. The complete package built on the next native attempt.
- The first WASM compile rejected variable indexing into Odin constant arrays,
  the invalid `.Mono` font role, and a non-exhaustive key switch. I used
  package name tables, `.Monospace`, and an explicit partial switch.
- The first native launch reported that a style environment needs a described
  container boundary. The appearance scope now begins inside a container.
- The first Chromium launch showed an unnecessary favicon 404 and a boxed
  arrow glyph on the Up buttons. An inline empty favicon eliminates the extra
  request, and the visible button caption is now `Up`.
- A TestUI resize check found a duplicate focused Cone option when desktop and
  compact layouts assigned different parents to the same controls. Both sizes
  now use one parent whose layout direction changes with the viewport.
- Two parallel browser checks collided because the supplied client's
  timestamp-derived request names were identical. Later checks ran in sequence.
  The check service adds `.png` to named shots. I opened the generated
  double-extension captures and omitted the extension on subsequent requests.
- The first browser end-scroll check left the pointer over the queue. The
  browser host used that last pointer position, so clicking the archive
  viewport before the large wheel delta produced the intended check.
- A Chromium check initially showed Unicode text entered by pointer focus
  but no update after Tab focus. A temporary event trace in
  `build/verify-web` showed Tab targeting Alicorn's semantic mirror. Its
  `Set_Value` request needed an application handler. I added the wake handler
  and a deterministic semantic-action regression check. The launcher now also
  forwards Cone and overlay navigation keys from mirrored controls.
- The native check service's normal capture occurred during startup with
  `python3 checks/client.py native ./build/app seconds=5` and again with
  `python3 checks/client.py native ./build/app seconds=7 --capture-after=2`.
  The bounded `--smoke` run supplied post-completion and teardown evidence.
  One smoke run overlapped a Chromium check and recorded extra submissions.
  The isolated final run reported two submissions and an idle period.
- The sandbox denied `ps` during a build-status check. I used the compiler
  sessions and generated file timestamps to track the builds.

## Limits

The options popup uses Alicorn's built-in menu treatment. The page and dialog
follow the system palette. The browser uses the toolkit's bundled fonts, so
stored Unicode text can include characters whose glyphs are absent there.
The headless suite exercises enlarged text and semantic focus. It does not
substitute for testing a physical screen reader or a platform IME.

## Elapsed time

Approximately 18 minutes including builds, browser checks, and native captures.

## Maintenance

- `main.odin` starts the queue in the requested order with the original glaze
  defaults. In the narrow layout the priority, archive status, and available Undo
  button sit above the scroll viewport. Cone uses one tab stop, on the selected
  option, with Home and End selecting and focusing the corresponding endpoint.
- `overlays.odin` saves the removed piece and its index on confirmation.
  Undo inserts it at that index in the current queue, restores its glaze flag,
  and returns focus to its Options button. Undo leaves the current priority
  choice as it is. Cancel and Escape leave the pending undo intact.
- `archive.odin` shares the archive status between the pinned area and the desktop
  archive card. `kiln_status.odin` adds the full-width ready message with wrapping.
  `web/index.html` gives the selected Cone option the same single tab stop in
  Chromium's accessibility mirror.
- `main_test.odin` checks queue order and glaze identity, a second removal replacing
  the undo history, Undo after reordering, Home and End from each Cone option,
  forward and reverse Tab, and the fixed status glyphs before and after scrolling
  at 400×560 and 1.5× text. A narrow component test verifies actual line wrapping.
- I used the vendored Alicorn UI authoring skill, its
  [responsive overlays example](vendor/alicorn/examples/20_responsive_overlays/README.md),
  [layout guide](vendor/alicorn/docs/layout.md), and
  [reference](vendor/alicorn/docs/reference.md) for the scroll and focus changes.

### Maintenance verification

- `odin version` reported `dev-2026-12-nightly:709b1cf`.
  `./build_native.sh test` passed all eight deterministic tests.
- `./build_native.sh` built `build/app`.
  `python3 checks/client.py native ./build/app seconds=12 --smoke --smoke-hold-ms=3500`
  opened the Cocoa window on Metal and exited with code 0. The first frame
  showed the new queue order. The log recorded two GPU submissions, about 1.9
  idle seconds, all 2,500 firings, worker join, and editor teardown.
  [Native capture](check-results/native-111805-000/screenshot.png) ·
  [Native log](check-results/native-111805-000/log.txt).
- `./build_web.sh` built `build/web/app.wasm`.
  `python3 checks/client.py browser build/web ACTIONS_JSON` ran the normal build
  in Chromium at 400×560. Screenshots show Tab entering on Mid, Home selecting
  Low, End selecting High, and Tab leaving Low for the Moon jar checkbox. A
  second replay used the dialog's keyboard controls to remove Wall tiles,
  then clicked Undo and returned focus to the restored row. Chromium reported
  no console errors, exceptions, or missing files.
  [Cone entry](check-results/browser-111927-000/cone-entry.png) ·
  [Home](check-results/browser-111927-000/cone-home.png) ·
  [End](check-results/browser-111927-000/cone-end.png) ·
  [Tab exit](check-results/browser-111927-000/cone-tab-exit.png) ·
  [After removing](check-results/browser-112117-000/removed.png) ·
  [After Undo](check-results/browser-112117-000/restored.png).
- `python3 checks/client.py browser build/maintenance-large-text ACTIONS_JSON`
  ran a verification copy of the web build with its browser text-size probe
  forced to 24 px (1.5× the default 16 px). The 400×560 capture showed all
  three status lines and all three Cone options at the enlarged size. A second
  replay scrolled from the queue to the archive with the same status lines
  still visible.
  [Large-text capture](check-results/browser-112038-000/large-text-ready.png) ·
  [Large-text scrolled archive](check-results/browser-112226-000/large-text-archive.png).

### Maintenance corrections

- The first test compile used a nonexistent semantic focus state and then a
  nonexistent element field. The assertion now uses TestUI's `element.focused`.
  The tests then failed on the old order, clipped status, and extra Cone tab
  stops before passing with the implementation.
- An initial Chromium replay sent Home and End after three Tabs, which had
  already reached the queue. Two Tabs entered Cone. A later replay's
  coordinate click left the removal dialog open. Tab and Enter activated the
  focused Remove button and produced the removal and Undo captures.
- The first large-text replay near the bottom edge did not move the scroll
  viewport. Starting the wheel sequence over the page body produced the
  scrolled queue and archive captures.

Elapsed time was approximately eight minutes, including builds and both
target runs.
