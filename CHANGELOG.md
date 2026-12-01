# Changelog

All notable Alicorn releases are recorded here. The project release notes are
consolidated in this file; vendored components retain their own upstream
changelogs.

## [0.2.4] - Unreleased

Alicorn is an experimental native GUI runtime for Odin. v0.2.4 makes ordinary
authoring go further without new frameworks:
- **Layout:** fit-content layout now composes in both axes.
- **Custom controls:** they get public pointer capture and assistive-technology
  value actions.
- **Styling and paint:** state transitions, typed style inspection, GPU
  gradients and shadows, and color emoji are added as bounded, opt-in features.
- **Performance:** the ordinary measurement path is linear again, and features
  an application does not use cost it nothing.
- **Flagship demo:** the Control Gallery is rebuilt as the Signal Workbench,
  built only from these public APIs.

SDL_GPU remains the default and visual reference; the hosted WebGPU renderer
stays opt-in.

Compare: [v0.2.3...master](https://github.com/Carnival-Science/Alicorn/compare/v0.2.3...master).
This section covers every commit from the v0.2.3 tag through `970b18a`. The
complete ledger is at the end.

### Highlights

- **The Control Gallery is now the Signal Workbench
  ([#181](https://github.com/Carnival-Science/Alicorn/issues/181), [#270](https://github.com/Carnival-Science/Alicorn/pull/270)).**
  - **Opening page:** a scrubbable retained waveform, rotary knobs, motion-driven
    meters, and transport.
  - **Three treatments:** Ember, Paper, and Hardware are complete registered
    themes. They differ in typography, density, corners, control anatomy,
    materials, and state transitions over one shared application state.
  - **Built from public APIs only:** scoped pointer capture, semantic value
    actions, content-sized width, fit-content stretch, retained motion, and
    retained geometry. There is no private runtime hook and no manual sizing
    arithmetic.
  - **Recorded from the native window:** a 60 fps recording with a
    reproducibility manifest.
  - **Found a real runtime defect:** a stale text measurement, fixed below.
- **Fit-content layout composes in both axes.**
  - **Nested heights ([#240](https://github.com/Carnival-Science/Alicorn/issues/240), [#263](https://github.com/Carnival-Science/Alicorn/pull/263)):**
    nested auto-height Rows and Columns derive natural height inside an explicit
    fit-content boundary.
  - **Stretch ([#276](https://github.com/Carnival-Science/Alicorn/issues/276), [#278](https://github.com/Carnival-Science/Alicorn/pull/278)):**
    fit-content Rows stretch auto-height children to the tallest sibling.
  - **Content width (#276, #278):** `LAYOUT_SIZE_FIT_CONTENT` now applies to
    width.
  - **No solver:** these are tree-shaped measurement rules, not a constraint
    solver.
- **Custom controls are first-class.**
  - **Interaction primitives ([#220](https://github.com/Carnival-Science/Alicorn/issues/220), [#234](https://github.com/Carnival-Science/Alicorn/issues/234), [#239](https://github.com/Carnival-Science/Alicorn/issues/239), [#241](https://github.com/Carnival-Science/Alicorn/issues/241), [#242](https://github.com/Carnival-Science/Alicorn/issues/242)):**
    scoped pointer capture, display-scale and viewport queries, custom notice
    cards, live-region and clock queries, Menu collections, and focusable
    descendant enumeration.
  - **Value actions ([#271](https://github.com/Carnival-Science/Alicorn/issues/271), [#277](https://github.com/Carnival-Science/Alicorn/pull/277)):**
    a custom Slider-role control such as a rotary knob can opt into screen-reader
    Increment, Decrement, and Set_Value.
- **Richer semantics and accessibility checks.**
  - **New roles:** radio, progress, and table, with collection ownership mapped
    to AccessKit natives.
  - **Pattern checks ([#238](https://github.com/Carnival-Science/Alicorn/issues/238)):**
    reusable Radio_Group, static Table, and interactive Data_Grid checks.
  - **Pointer buttons:** back and forward pointer buttons are exposed.
- **Styling and paint grew, as opt-in features.**
  - **Button state transitions ([#249](https://github.com/Carnival-Science/Alicorn/issues/249)):**
    animated transitions for focused, selected, hovered, pressed, and disabled
    states.
  - **Style tooling ([#252](https://github.com/Carnival-Science/Alicorn/issues/252)):**
    passive computed-style snapshots and typed style candidates.
  - **Appearance revisions ([#232](https://github.com/Carnival-Science/Alicorn/issues/232)):**
    keyed regions now repaint correctly after appearance changes.
  - **Effects ([#248](https://github.com/Carnival-Science/Alicorn/issues/248)):**
    multi-stop and radial GPU gradients, and shader-backed independent shadows
    ([#255](https://github.com/Carnival-Science/Alicorn/pull/255), [#256](https://github.com/Carnival-Science/Alicorn/pull/256)).
  - **Strokes:** antialiased retained stroke paths for geometry surfaces.
  - **Emoji:** optional deterministic Twemoji color fallback.
- **The ordinary path is fast again ([#265](https://github.com/Carnival-Science/Alicorn/issues/265), [#267](https://github.com/Carnival-Science/Alicorn/pull/267)).**
  - **Linear measurement:** executed measurements are linear in realized nodes.
    A depth-32 tree went from 594 measurements to linear.
  - **Fast paths:** adaptive walks are skipped when no adaptive owner exists.
  - **Measured and guarded:** signature scaling is measured and guarded, and
    measurement-key reuse is traced.
  - **New features stay free:** content-width checks cost nothing until an
    application declares a content-width container.
- **Host robustness ([#264](https://github.com/Carnival-Science/Alicorn/pull/264)).**
  - **Shortcut remaps:** native hosts gained a rebind point, so remapped
    shortcuts update Windows menu text and macOS key equivalents.
  - **Plugin devices:** the plugin host scopes device-loss callbacks to device
    generations and hardens device setup waits.

### Added

**Layout**

- **Content-sized width ([#276](https://github.com/Carnival-Science/Alicorn/issues/276)).**
  `width=LAYOUT_SIZE_FIT_CONTENT` on a Row or Column Container, or
  `ui.sizing(width=fit_content())` (previously rejected), measures natural width
  from direct flow children:
  - **Natural width:** a Column takes its widest child; a Row takes its children
    plus gaps.
  - **Descendants:** auto-width Row/Column descendants derive natural width
    inside the boundary.
  - **Positioned children:** never contribute.
  - **Clamping:** `min_width`/`max_width` clamp the result.
  - **Parent cap:** a Column parent caps it at its width, while a Row parent
    applies its usual rigid, `compress_weight`, or `grow` policy.
  - **Height:** is then measured at the resolved width.
  - **Retained updates:** the container tracks text changes in both directions.
- **Stretch inside fit-content Rows (#276).** In a fit-content Row with
  `.Stretch` alignment, an auto-height (`-1`) Container child is placed at the
  Row's resolved height, and its `grow` children share the extra space. Explicit
  `LAYOUT_SIZE_FIT_CONTENT` children still hug their content.
- **Nested fit-content heights ([#240](https://github.com/Carnival-Science/Alicorn/issues/240)).**
  Inside an explicit fit-content boundary, ordinary auto-height Row and Column
  Containers derive their height from their own flow children. Row text is
  measured at its allocated width, with its natural height available to the Row.
- **Positioned children can fill their owner's width.**
  `Positioned_Width_Mode.Fill_Available` measures a positioned child against the
  owner's remaining content width.

**Input and interaction**

- **Public interaction primitives
  ([#220](https://github.com/Carnival-Science/Alicorn/issues/220), [#234](https://github.com/Carnival-Science/Alicorn/issues/234), [#239](https://github.com/Carnival-Science/Alicorn/issues/239), [#241](https://github.com/Carnival-Science/Alicorn/issues/241), [#242](https://github.com/Carnival-Science/Alicorn/issues/242)).**
  - **Scoped pointer capture:** an interaction scope can claim the pointer
    sequence it just consumed (`ui.pointer_capture_begin` / `_release`), and
    receive Move/Up/Cancel even outside its bounds.
  - **Display scale and viewport:** `ui` queries for both.
  - **Notice cards:** an optional notice card presentation callback
    (`notice_set_presentation`).
  - **Live regions and clock:** queries for live-region annotation and the
    Runtime clock.
  - **Menus:** Menu semantic collections.
  - **Focus:** a caller-buffer query for focusable descendants.
  - **Scrollbars:** a per-region scrollbar thumb color role.
  - **Grids:** Grid and Grid_Cell semantic projection.
- **Assistive-technology value actions for custom controls ([#271](https://github.com/Carnival-Science/Alicorn/issues/271)).**
  `Interaction_Scope_Options.semantic_actions` opts a scope owner into
  `Increment`, `Decrement`, and numeric `Set_Value`:
  - **Advertising:** registering the scope publishes the actions on the owner's
    semantics, in either call order.
  - **Delivery:** each request arrives through `interaction_semantic_action_next`
    (runtime and `ui.`) beside ordinary scoped input.
  - **Rejection:** a request the scope accepts but cannot receive (no number, a
    non-finite value, a full queue) fails instead of reaching the application
    queue.
  - **Withdrawal:** permission is checked again when the request is consumed.
  - **Opt-in only:** scopes that do not opt in, and built-in sliders, are
    unchanged.
  - **testui:** `testui.Input` gains `semantic_numeric` and
    `semantic_has_numeric`.
- **Pointer buttons.** Pointer back and forward buttons are available as
  `POINTER_BUTTON_BACK` and `POINTER_BUTTON_FORWARD`, mapped from SDL X1/X2 and
  browser button indices 3/4. They reach `on_pointer` without pressing or
  focusing retained controls.
- **`ui` facade additions.** `ui.run` key callback types; theme color
  resolution; and scoped composition helpers.
- **Transient popups.** A shared, allocation-free transient-popup policy for
  enabled-item navigation and Unicode case-insensitive prefix type-ahead. It is
  used by built-in Select and Context Menu and by the copyable `select_parts`
  ([#222/#224 record](docs/research/issue-222-transient-popup-policy.md)).

**Semantics and accessibility testing**

- **New roles.** Radio, progress, and table roles: `Radio_Button`,
  `Radio_Group`, `Progress`, `Table`, `Table_Row`, `Table_Cell`,
  `Table_Column_Header`, `Table_Row_Header`.
  - **Mapping:** they map to AccessKit natives.
  - **Collections:** `Radio_Group`, `Table`, and `Table_Row` own collections.
  - **Values:** `Progress` publishes through `semantic_numeric_range`.
- **Pattern checks ([#238](https://github.com/Carnival-Science/Alicorn/issues/238)).**
  testui pattern kinds `.Radio_Group`, static `.Table`, and interactive
  `.Data_Grid`, with positive fixtures and twelve fault controls, including
  "advertised but not performable" action cases.
- **Geometry and text checks.** testui geometry checks, and visible-text checks
  across retained descendants.

**Styling, paint, and text**

- **Animated Button styling ([#249](https://github.com/Carnival-Science/Alicorn/issues/249)).**
  Opt-in transitions for focused, selected, hovered, pressed, and disabled
  states.
  - **Tracks:** recipes can independently transition compatible surface fills,
    opacity, and decorative translation.
  - **Timing:** each track uses a timed easing or the retained spring response.
  - **Shared machinery:** tracks share the retained motion owner, scheduler, and
    paint-only update path.
  - **Snapping:** incompatible fills and accessibility overrides snap.
  - **Immediate:** an explicit `.Immediate` policy masks lower-precedence
    animation.
  - **Sparse state:** ordinary motion owners gain an 8-byte pointer instead of
    the 584-byte transition payload.
- **Typed style tooling ([#252](https://github.com/Carnival-Science/Alicorn/issues/252)).**
  - **Computed-style snapshots:** passive and inspection-only.
  - **Typed style candidates:** a bounded developer-tooling prototype, exercised
    by the gallery's appearance editor. Candidates adopt the last good result
    and supersede stale requests.
- **Appearance revisions ([#232](https://github.com/Carnival-Science/Alicorn/issues/232)).**
  Keyed regions track an appearance revision, so a cached region body repaints
  after theme, contrast, or transparency changes. The style-composition
  prototype for [#245](https://github.com/Carnival-Science/Alicorn/issues/245)
  ended NO-GO for a public composition API.
- **GPU gradients ([#248](https://github.com/Carnival-Science/Alicorn/issues/248)).**
  - **Kinds:** multi-stop linear and radial gradients.
  - **Backends:** shader paths on SDL_GPU (D3D12, Vulkan, Metal) and WebGPU,
    plus a CPU reference oracle.
  - **Validation:** narrow-stop and close-stop validation, and preserved radial
    field coordinates.
- **Independent shadows ([#256](https://github.com/Carnival-Science/Alicorn/pull/256)).**
  Bounded, shader-backed inner and outer surface shadows, with generated
  DXIL/SPIR-V artifacts. CPU tessellation is retained only for reference
  validation.
- **Antialiased stroke paths.** Retained GPU geometry surfaces can draw
  antialiased stroke paths. Optional stroke data lives outside retained nodes,
  and tessellation scratch is bounded.
- **Color emoji.** Optional deterministic Twemoji 17.0.3 color emoji through
  `alicorn:emoji`. It adds a pinned COLRv0 face to the Runtime fallback chain
  and RGBA atlas, only for applications that import it. Prepending it
  invalidates resolved runs in the affected font role.

**Gallery and examples**

- **Signal Workbench Control Gallery ([#270](https://github.com/Carnival-Science/Alicorn/pull/270)).**
  - **Shell:** a sidebar, which becomes a top bar below 720 units.
  - **Workbench page:** a retained waveform with a scrubbable playhead, three
    rotary knobs, gradient meters moved by retained motion, and transport.
  - **Treatments:** Ember, Paper, and Hardware are complete registered themes
    with typed specs.
  - **Pages:**
    - Controls: one settings panel.
    - Collections: a 500-take virtual file browser, a sortable preset grid,
      document tabs, drag reorder, and a session log.
    - Surfaces: an XY filter pad, shapes, gradients, a retained spectrum, and a
      split pane.
    - Overlays: a content-sized dialog, a context menu, a tooltip, and custom
      notice cards.
    - Motion & themes: three live treatment cards bound to one state, plus the
      appearance editor behind an Inspector toggle.
    - Components: AliKit.
  - **Shared values:** knobs accept keys, captured drags, and screen-reader
    value actions, and every view of a shared value agrees after input.
  - **Review flags:** `--theme`, `--section`, `--text-scale`, `--reduce-motion`,
    `--dialog`, and `--smoke`.
  - **Recording:** a 60 fps native recording, a README preview, and a
    reproducibility manifest.
- **Live AliKit showcase.** The gallery's Components page renders real AliKit
  components: progress, segmented, radio group, notices, and dialog.
- **Async loading example.** `examples/03_async_list` demonstrates progressive
  asynchronous loading.

**Tooling**

- **AliKit bootstrap.** `tools/bootstrap_alikit.ps1` and
  `tools/bootstrap_alikit.sh` check out the AliKit revision pinned by the
  gallery's `dependencies.lock.json` (see Changed).
- **Benchmark baseline.** `benchmarks/ordinary_path` is a headless baseline: the
  #229 Scratchpad scene, the #190 realized-row root at 1,000 and 3,000 rows, and
  an audio-mixer console. It reports p50/p95/p99 per runtime stage plus
  deterministic work counters.
- **Layout benchmark.** `benchmarks/layout_composition` adds deep and wide
  fit-content workloads.

### Changed

- **AliKit dependency.** The gallery's AliKit dependency is reproducible from
  its lock:
  - **Default checkout:** `.deps/alicorn-kit` must be at the locked revision and
    clean, including untracked files.
  - **Bootstrap:** it never discards local work.
  - **No implicit sibling:** the old `../alicorn-kit` fallback is removed.
  - **Overrides:** `-AliKitRoot`, `--alikit-root`, and `ALIKIT_ROOT` remain
    explicit overrides that only warn.
  - **CI:** both foundation workflows run the bootstrap.
  - **Core independence:** only the gallery imports AliKit; the core runtime
    stays independent.
- **Scope routing.** Focused component interaction scopes now receive keys
  before the default scroll handling.
- **Documentation site.** The site moved to its own repository and is published
  at carnival-science.github.io/alicorn-website. The former Pages URL redirects,
  including deep links. The AliKit component catalog was consolidated into that
  site before the move.
- **Release history.** README and docs index entries are synced through v0.2.3.

### Fixed

- **Stale Row text measurement.** Retained dirty measurement replayed a Row text
  leaf's previous-content width, so a wider value wrapped and stayed wrapped. A
  centred caption could break one character per line.
  - **Fix:** an auto-width, non-growing Row text leaf is replayed with the Row's
    unbounded request.
  - **Unchanged:** authored minimum and maximum, explicit, grow, compress, and
    positioned widths are replayed as before.
  - **Found and tested:** the gallery's knob captions exposed it. It is pinned
    by runtime and gallery regressions, and occurred both before and after #267.
- **Natural-width cache equivalence.** A forced natural-width request could be
  served a cached wrapped result, because the measurement mode is not part of
  the cache key. It now reuses a result only when the retained run was shaped
  unbounded. This also covers grid tracks and positioned labels.
- **Scroll regions.** Scroll regions move retained content again.
- **Positioned children.** Positioned child extents refresh when their content
  changes.
- **Controlled text fields.** They refresh their measurement input after edits.
- **Scoped capture and modals.** Scoped pointer capture is cancelled at a modal
  boundary, and capture stays valid across resize.
- **Transient popups.** Type-ahead was hardened (buffering, disabled-item
  filtering, wraparound, prefix restart).
- **Emoji fallback.** Text runs are invalidated when the preferred fallback face
  changes.
- **Gradients.** Multi-stop edge cases, narrow-stop and close-stop WebGPU
  readback, radial pixel-oracle blending, radial sample alignment with
  rounded-mesh bounds, and radial field coordinates.
- **Strokes.** Stroke path tessellation scratch is now bounded.
- **Menus.**
  - **Rebind point:** native hosts gained a rebind point for runtime shortcut
    remaps, so Windows menu text and macOS key equivalents update.
  - **Chords:** pending chords are cancelled synchronously at the rebind
    request.
  - **Refresh:** menu refresh is drained before the host waits for input.
- **Plugin host.**
  - **Setup waits:** device setup no longer reports a completed request as a
    timeout. Each request has its own timeout budget.
  - **Accessibility callbacks:** optional accessibility callbacks are guarded.
  - **Device loss:** callbacks are scoped to the installed device generation. A
    device lost during installation is rejected, and later losses are kept.
- **Gallery.**
  - Restored native interaction and scrolling.
  - Adapted layouts to compact windows.
  - Resolved `theme.json` from the executable location.
  - Superseded stale typed-style candidates.
  - Kept the three treatment previews' shared value in agreement: semantics are
    published after input, and a bounded corrective description runs.
  - Hardware secondary text is larger and has 5.5:1 contrast.
  - Scrubbing no longer stops transport.
- **ordinary_path benchmark.** The Scratchpad typing step no longer wraps its
  edit position to −1.

### Performance and measurement

- **Linear ordinary measurement ([#265](https://github.com/Carnival-Science/Alicorn/issues/265), [#267](https://github.com/Carnival-Science/Alicorn/pull/267)).**
  A content child was measured by its parent against the outer height maximum
  and again by layout against the inner space, so every level remeasured its
  subtree (594 measurements for a 67-node, depth-32 tree). A result whose
  retained floor fits the requested maximum is now reused, so executed
  measurements are linear. Adaptive walks are skipped entirely when no adaptive
  owner exists.
- **Signature scaling.** Measured and guarded: flat fit-content rows do not
  recursively visit fixed-height children. Stale-descendant floor-hit
  regressions are added.
- **Trace compatibility.** The #265 trace distinguishes measurement-key reuse
  from a natural-width shaping miss.
- **Content-width cost.** Content-width rules cost nothing until a description
  declares a content-width container. Measured against master with
  `benchmarks/layout_composition` and `benchmarks/ordinary_path`, depth-32 trees
  are within ±3%, and every work counter is unchanged.
- **Ledger.** The [#265 research record](docs/research/issue-265-ordinary-path.md)
  separates linear executed-measurement counts from total stage complexity, and
  records native SDL_GPU, D3D12, and Vulkan Scratchpad-shaped results.

### Validation

- **Runtime:** `odin test runtime` passes 620/620. The gallery passes 20/20,
  `testui` 58/58, and `ui` 65/65. `tools/test.ps1` (foundation) passes, with the
  AccessKit UIA check skipped locally for environmental reasons; CI runs it.
- **Gallery:** smoke mode reports `gallery_smoke sections 7 modal true ok true`.
  It was checked at the default size, at 836×660 and 436×600, and at 1.5× text,
  in all three treatments.
- **Hosted acceptance:** the #248 gradients and shadows passed hosted acceptance
  on SDL_GPU D3D12, Vulkan, and Metal and on WebGPU. Physical M1 effects
  acceptance and native Metal emoji readback are recorded.

### Dependencies and toolchain

- **Toolchain:** Odin `dev-2026-11` in CI, `dev-2026-11-nightly` locally;
  SDL 3.4.20; vendored Runa 1.5.3; AccessKit C ABI 0.23.1.
- **AliKit:** pinned at `58e8e01` by
  `examples/08_control_gallery/dependencies.lock.json` (gallery only).
- **Emoji:** Twemoji 17.0.3 (COLRv0), vendored for the optional `alicorn:emoji`
  package.

### Scope and known limitations

- **Release work:** [#270](https://github.com/Carnival-Science/Alicorn/pull/270)
  (the gallery) and [#269](https://github.com/Carnival-Science/Alicorn/pull/269)
  (grouped Select and consumer acceptance) are open release work. The release
  ledger is [#262](https://github.com/Carnival-Science/Alicorn/issues/262).
- **Built-in slider value actions ([#279](https://github.com/Carnival-Science/Alicorn/issues/279)).**
  They remain application domain operations, and `ui.run` applications do not
  apply them yet.
- **Gallery-found gaps:**
  - `split_divider` color ([#272](https://github.com/Carnival-Science/Alicorn/issues/272));
  - paint on curved shapes ([#273](https://github.com/Carnival-Science/Alicorn/issues/273));
  - only two font roles and no italic ([#274](https://github.com/Carnival-Science/Alicorn/issues/274));
  - the activating click on Windows ([#275](https://github.com/Carnival-Science/Alicorn/issues/275)).
- **#248 effects:** gradients and shadows are bounded integrations. Physical GPU
  performance, DPI, consumer adoption, and a public effects API stay open under
  #248. The WebGPU browser readback job still fails as tracked in #248/#258.
- **#245 and #247:** public style composition (#245) and compound shapes (#247)
  are NO-GO; their research records explain why.
- **Unverified:** fractional DPI, a live screen-reader session, and native
  macOS/Linux visual inspection of the gallery.

### Merged pull requests

- [#254 — Validate retained issue 248 paint effects](https://github.com/Carnival-Science/Alicorn/pull/254)
- [#255 — Integrate bounded radial gradient renderer (#248)](https://github.com/Carnival-Science/Alicorn/pull/255)
- [#256 — Reconcile shader-backed independent shadows (#248)](https://github.com/Carnival-Science/Alicorn/pull/256)
- [#263 — Complete fit-content composition acceptance](https://github.com/Carnival-Science/Alicorn/pull/263)
- [#264 — Menu rebind point for runtime shortcut remaps; harden plugin host device setup](https://github.com/Carnival-Science/Alicorn/pull/264)
- [#266 — Sync release history through v0.2.3](https://github.com/Carnival-Science/Alicorn/pull/266)
- [#267 — Linear ordinary measurement and adaptive walk fast path (#265)](https://github.com/Carnival-Science/Alicorn/pull/267)
- [#268 — Close icon selection and locality research](https://github.com/Carnival-Science/Alicorn/pull/268)
- [#277 — Route semantic Increment/Decrement/Set_Value to opted-in interaction scopes](https://github.com/Carnival-Science/Alicorn/pull/277)
- [#278 — Stretch in fit-content Rows and content-sized width](https://github.com/Carnival-Science/Alicorn/pull/278)
- [#270 — Signal Workbench showcase with Ember, Paper, and Hardware](https://github.com/Carnival-Science/Alicorn/pull/270) (open; this changelog ships with it)

Direct merges also integrated the v0.3 core semantics (radio, progress, and
table roles; pointer navigation buttons), the #238 Radio_Group, Table, and
Data_Grid pattern kinds, and the earlier gallery refresh.

### Complete commit ledger

All 122 non-merge commits from the v0.2.3 tag through `970b18a` are listed
below by date. Merge commits are represented by the pull requests above.
`ec233b9` and `53fdcb4` are identical cherry-picks of `76b0418` and `bbc2d98`,
carried by #278 so it could build on the replay fix before #270 merged.

**2026-11-22**

- [dd4ad7d](https://github.com/Carnival-Science/Alicorn/commit/dd4ad7dd18d6ea4a64c09045b7532227e1d8e61f) — feat(examples): demonstrate progressive async loading
- [6056330](https://github.com/Carnival-Science/Alicorn/commit/605633038cb37956dbbcf4672b21ff1e11ffc145) — feat(semantics): add radio, progress, and table roles
- [fdd4534](https://github.com/Carnival-Science/Alicorn/commit/fdd453429b6550f621766c2d509275d58bcd84c7) — feat(input): expose pointer back and forward buttons
- [a8b6724](https://github.com/Carnival-Science/Alicorn/commit/a8b67247205f40475eb9e66202a7451068bff448) — docs(reference): document compound roles and navigation buttons
- [189224d](https://github.com/Carnival-Science/Alicorn/commit/189224d4adc28ce751ab48d75acabde2225c9281) — test(accessibility): run the projection suite in checks
- [5f76817](https://github.com/Carnival-Science/Alicorn/commit/5f76817643a1ff1dfc4530cc935b17a5b3ad168b) — feat(examples): refresh the Alicorn Control Gallery
- [aa6aaa8](https://github.com/Carnival-Science/Alicorn/commit/aa6aaa8b92e88c58d65256aded5f76bd9529564f) — test(accessibility): add radio group, static table, and data grid patterns
- [ee728e9](https://github.com/Carnival-Science/Alicorn/commit/ee728e92049b475cb1de75842b2b463b4c1b392f) — docs(reference): document compound pattern kinds and action parity
- [ada1483](https://github.com/Carnival-Science/Alicorn/commit/ada14836457698312f1b231e76e03f1cb25fec16) — docs(validation): record issue 238 compound pattern checks
- [4a7543a](https://github.com/Carnival-Science/Alicorn/commit/4a7543ac3186cc9b66a2db23cfae82042916485f) — fix(gallery): restore native interactions and scrolling
- [113cccc](https://github.com/Carnival-Science/Alicorn/commit/113cccc42c979fb47f00f86fd33c3055d2311951) — feat(renderer): add antialiased retained stroke paths
- [fe7f1d6](https://github.com/Carnival-Science/Alicorn/commit/fe7f1d6fbb0463b4d0724766c6731ce40dffbe53) — Record the styling foundation research and AliKit pilot
- [aa414ab](https://github.com/Carnival-Science/Alicorn/commit/aa414ab3ff068a699c24b25f966a3f6e55870c2b) — Record Scratchpad styling dogfood and retained work
- [43613ad](https://github.com/Carnival-Science/Alicorn/commit/43613ad8ab2ed9d69dfcb71c27ed72d9bad4b678) — fix(renderer): bound stroke path tessellation scratch
- [d28da39](https://github.com/Carnival-Science/Alicorn/commit/d28da39a4f0bd37f1475fe848412d28aa78ab0dc) — feat(website): consolidate the AliKit catalog into the Alicorn site
- [05bd89f](https://github.com/Carnival-Science/Alicorn/commit/05bd89f4b9151dcc86f1bca3d516a2cd38ca90db) — docs(website): record the case-sensitive Pages base path
- [67d66e2](https://github.com/Carnival-Science/Alicorn/commit/67d66e2b6075d69bcea0a276cb7cd4f713d562cb) — docs(website): clarify the catalog pin and surface count
- [420c5c6](https://github.com/Carnival-Science/Alicorn/commit/420c5c6b0c584be22019d45d60fb993bd84574aa) — docs: point the documentation index at the published site

**2026-11-23**

- [4182ae1](https://github.com/Carnival-Science/Alicorn/commit/4182ae1c7bf86cbae9dcf18549a41f80606e218e) — fix(runtime): make scroll regions move retained content
- [e9d7fd3](https://github.com/Carnival-Science/Alicorn/commit/e9d7fd3f1004e0854d7b96cf58dc24ee68e95c82) — chore: move the documentation site to its own repository
- [3ceeea3](https://github.com/Carnival-Science/Alicorn/commit/3ceeea3e780baaf6ad962fe1e41749df8fc2ef27) — feat(pages): redirect the former documentation URL
- [e2b4366](https://github.com/Carnival-Science/Alicorn/commit/e2b43669b9a5b314c66592fc2725174a49ed0102) — docs: point documentation links at the standalone site
- [0539d94](https://github.com/Carnival-Science/Alicorn/commit/0539d94c2722d16726ffe320ef95d1dab9b8375d) — fix(runtime): refresh positioned child extents
- [d258e63](https://github.com/Carnival-Science/Alicorn/commit/d258e63045e441e90102bbe34564f17ccc31038d) — fix(text): refresh controlled field measurement input

**2026-11-24**

- [39e0e74](https://github.com/Carnival-Science/Alicorn/commit/39e0e74ba01fdee9ba5d260165725a5e8e8ba39f) — feat(ui): expose run key callback types
- [ddd104d](https://github.com/Carnival-Science/Alicorn/commit/ddd104d3db2e1f162bcd291744b20f703b371e9c) — Route focused component scopes before scroll defaults
- [b01fdcb](https://github.com/Carnival-Science/Alicorn/commit/b01fdcbb02c5653934d56a10ba50a0128e2ceecf) — Expose theme color resolution through UI facade
- [3c9ccb9](https://github.com/Carnival-Science/Alicorn/commit/3c9ccb9df5478008efe66082ef9d0a47b9ae98d6) — Expose scoped composition helpers through UI
- [e659989](https://github.com/Carnival-Science/Alicorn/commit/e659989938692b11ee13424c9a80e1c174c2f7c8) — Keep optional stroke paths outside retained nodes
- [4e0862f](https://github.com/Carnival-Science/Alicorn/commit/4e0862f368cb638b7aece0bad9dd82cae0c3d8c4) — Check visible text across retained descendants
- [dbd862a](https://github.com/Carnival-Science/Alicorn/commit/dbd862a62643553aa0fba818bd16d85f15eb85b4) — feat(style): track appearance revisions and prototype composition

**2026-11-27**

- [b30accd](https://github.com/Carnival-Science/Alicorn/commit/b30accd363366341fb9c889c3ab4f92f9728e1ee) — docs: record styling composition consumer trial
- [f071810](https://github.com/Carnival-Science/Alicorn/commit/f071810f5835a8e4222aae9090cd6cd4c81deb1f) — research: prototype ordered surface effects
- [e2e88dc](https://github.com/Carnival-Science/Alicorn/commit/e2e88dc1efb059a304578406016d0fdbf1b33cdf) — research: compare retained effect ownership
- [83e64c0](https://github.com/Carnival-Science/Alicorn/commit/83e64c0819fa32bb1e8a37498ef00f54d864b302) — feat(layout): let positioned children fill owner width

**2026-11-28**

- [b17e25c](https://github.com/Carnival-Science/Alicorn/commit/b17e25c538d4d630c3a41eb2a7cc8f9cef9c904d) — research: validate retained issue 248 paint effects
- [1db05eb](https://github.com/Carnival-Science/Alicorn/commit/1db05eb7ee1c6c441aa1a267615884925665f40a) — research: implement issue 248 GPU gradients
- [ca80ba3](https://github.com/Carnival-Science/Alicorn/commit/ca80ba30237f4a786e0f56c7767ac181e03951b1) — fix: harden multistop gradient edge cases
- [ddaa393](https://github.com/Carnival-Science/Alicorn/commit/ddaa3933e618fbb2ad7d483783439bb7aa0a51f1) — test: fix narrow SDL gradient fixture
- [92b23f3](https://github.com/Carnival-Science/Alicorn/commit/92b23f34c35570312f36e18785a90cdc812cce16) — test: isolate narrow gradient shader probe
- [211d07a](https://github.com/Carnival-Science/Alicorn/commit/211d07a8f42546d0ba27763a476ccdd0d3ea5192) — Fix WebGPU narrow-stop gradient readback
- [b6500bc](https://github.com/Carnival-Science/Alicorn/commit/b6500bc6e0b4e01c200bee001e05be13147adbbd) — Separate WebGPU gradient coordinate validation
- [e59a659](https://github.com/Carnival-Science/Alicorn/commit/e59a659eeb94e61c442d90892a1efa27f99fd33b) — Restore complete WebGPU diagnostic renderer

**2026-11-29**

- [d256557](https://github.com/Carnival-Science/Alicorn/commit/d2565575d71b14b8c356b0a2aeac5a0c40a2231a) — Probe WebGPU close-stop interpolation
- [a075f77](https://github.com/Carnival-Science/Alicorn/commit/a075f7718f369fe23254a94b262e12c5709b3f26) — Prototype radial gradient field math
- [24e0794](https://github.com/Carnival-Science/Alicorn/commit/24e0794e95e47021b6a6005a6e9829c55f9f584e) — feat(style): add retained visual-state transitions
- [0faf9ce](https://github.com/Carnival-Science/Alicorn/commit/0faf9ce05aa4c8b7f5b8742ffcd8675049eeeb15) — Integrate radial gradient rendering
- [110f1ad](https://github.com/Carnival-Science/Alicorn/commit/110f1ad3103079140c2c73bef23e95c54bdb7e48) — Fix radial gradient pixel oracle blending
- [de563d8](https://github.com/Carnival-Science/Alicorn/commit/de563d87b41a1a3fc97fbfe8a21528d9e91a2714) — Align radial GPU samples with rounded mesh bounds
- [d817602](https://github.com/Carnival-Science/Alicorn/commit/d81760207c05791695283b300ec2b92fc0ee6d2b) — Stabilize radial center readback fixture
- [9e236b1](https://github.com/Carnival-Science/Alicorn/commit/9e236b13ec9492ec4cd131222624c8baf0dce503) — docs(research): record gradient validation results
- [44702c9](https://github.com/Carnival-Science/Alicorn/commit/44702c9cd5ef6b7935d00f7dcc3b97494e41f840) — feat(style): harden animated transition ownership
- [767ede0](https://github.com/Carnival-Science/Alicorn/commit/767ede0392af9a120333392c8c9d950eac038fa1) — feat(style): clarify immediate transition precedence
- [fba3f9c](https://github.com/Carnival-Science/Alicorn/commit/fba3f9c5c06e4e6d841484a67c20ad6fe5673e6d) — fix(renderer): preserve radial gradient field coordinates
- [f922f25](https://github.com/Carnival-Science/Alicorn/commit/f922f259a60e807ce876afccbad76f1aac408fa6) — docs(research): assess compound shapes
- [3bc66bd](https://github.com/Carnival-Science/Alicorn/commit/3bc66bd71c8889429284c54e6e8fd58a861e7b48) — docs(research): record radial validation after master merge
- [04b618a](https://github.com/Carnival-Science/Alicorn/commit/04b618afe553f214b536c6aa73a9f0502569235f) — docs(research): clarify radial backend acceptance
- [72a18da](https://github.com/Carnival-Science/Alicorn/commit/72a18da671ca50c52af927b1ff0f4314e9aeb486) — docs(research): scope typed style reload and inspection
- [087510e](https://github.com/Carnival-Science/Alicorn/commit/087510eb585d2575e74cb67d8115e01bdced64ca) — feat(inspector): add passive computed style snapshots
- [a08bba7](https://github.com/Carnival-Science/Alicorn/commit/a08bba78f162e4e9cf368033f111459b65d991d3) — feat(gallery): prototype typed style candidates
- [fa7b61d](https://github.com/Carnival-Science/Alicorn/commit/fa7b61d6a23188c27554a2bc19a54411a257138e) — fix(gallery): adapt layouts to compact windows
- [ac7791a](https://github.com/Carnival-Science/Alicorn/commit/ac7791a148b0c12e4d95558f2897d327c6b05977) — fix(gallery): resolve theme from executable location
- [e78d1ce](https://github.com/Carnival-Science/Alicorn/commit/e78d1ce78726d2e8d01fcba1d98a9b3bc9b8c63f) — fix(gallery): supersede stale typed style candidates

**2026-11-30**

- [3da0591](https://github.com/Carnival-Science/Alicorn/commit/3da05915bbdaed2feb1d50720a6dcc01d0405552) — feat(renderer): integrate bounded shader-backed independent shadows (#256)
- [27b5e5a](https://github.com/Carnival-Science/Alicorn/commit/27b5e5ac61ac2ebb29464968b71d9e63b9af51c3) — docs(research): record physical M1 effects acceptance
- [d93c9ba](https://github.com/Carnival-Science/Alicorn/commit/d93c9ba31b19011825d2ebe528267d19dd512c55) — docs(research): record #248 closure decisions
- [21c156e](https://github.com/Carnival-Science/Alicorn/commit/21c156e97e32c05ff53b58035a9c7271986675dc) — docs(research): update #248 shadow acceptance status
- [0eac80e](https://github.com/Carnival-Science/Alicorn/commit/0eac80e647cbd40a135ed6ba114171398b4933cf) — feat(text): add optional Twemoji color fallback
- [437203a](https://github.com/Carnival-Science/Alicorn/commit/437203a58b93d72dfff832d45e23fbf04a7d01e7) — fix(text): invalidate runs when preferred fallback changes
- [4211647](https://github.com/Carnival-Science/Alicorn/commit/4211647f611e4b554046ab7ad493d4629423d15d) — docs: record native Metal emoji readback
- [8498858](https://github.com/Carnival-Science/Alicorn/commit/8498858bb95ed2a97075998ed5482ea3707fd300) — feat(runtime): share transient popup item policies
- [346e867](https://github.com/Carnival-Science/Alicorn/commit/346e86774bdcc1798f71fa1fff653499d052fbd9) — fix(runtime): harden transient popup type-ahead
- [2b69e4b](https://github.com/Carnival-Science/Alicorn/commit/2b69e4b0da49053f24f9b79350ae41a96b043289) — fix(menus): give native hosts a rebind point for runtime shortcut remaps
- [6650606](https://github.com/Carnival-Science/Alicorn/commit/66506062b86a359f28fbbd2abba40b68a7893b96) — fix(plugin): harden device setup waits and optional accessibility callbacks
- [b0624f0](https://github.com/Carnival-Science/Alicorn/commit/b0624f0acfdc5c108c7d8ef24a383b04701ecb37) — fix(layout): compose nested fit-content heights
- [ee48992](https://github.com/Carnival-Science/Alicorn/commit/ee489928e07fcd3caccc37a56bd6dcde08f5811d) — fix(layout): complete fit-content composition acceptance
- [5c5a3fe](https://github.com/Carnival-Science/Alicorn/commit/5c5a3fea300e20f10bed36b91937116e1b0bb991) — test(ui): correct fit-content dialog fixture
- [7748b43](https://github.com/Carnival-Science/Alicorn/commit/7748b435a2543a5ce0da8a4eed76d7d1642b6fb6) — test(ui): format expected edited note
- [8528284](https://github.com/Carnival-Science/Alicorn/commit/8528284bf62a7d74ce2dbae404d75642f590e2be) — fix(menus): cancel chords at rebind request; drain menu refresh before idle
- [bc21216](https://github.com/Carnival-Science/Alicorn/commit/bc21216fcdec584f4f547b93b02b87ada0c5bf7e) — fix(plugin): scope device-loss callbacks to the installed device generation
- [6143769](https://github.com/Carnival-Science/Alicorn/commit/6143769e4f5d40451140f69a2b677103c1e67391) — test(menus): send the platform Primary modifier in the rebind batch test
- [18f306d](https://github.com/Carnival-Science/Alicorn/commit/18f306dce69200a827e4ef4536d3a1c727032f8d) — fix(plugin): reject devices lost during installation; keep later losses
- [b7dfccd](https://github.com/Carnival-Science/Alicorn/commit/b7dfccd3aafd13aec725947f8fbe2e50913001cd) — docs(menus): state the synchronous chord-cancel contract of a rebind
- [2464412](https://github.com/Carnival-Science/Alicorn/commit/2464412dbc0afd452d2862bd7bc9bb5c80e851a0) — docs: record fit-content review validation
- [6894622](https://github.com/Carnival-Science/Alicorn/commit/6894622a1251bcc2be5ab6063d7ceb1265a45364) — docs: record cross-platform layout validation
- [68d0a41](https://github.com/Carnival-Science/Alicorn/commit/68d0a41be2b43f5802a9398a28814746b0167b74) — feat(runtime): add public interaction primitives
- [7e4d5ac](https://github.com/Carnival-Science/Alicorn/commit/7e4d5ac5f52aeacc23d8f1533a6adaa822c2c737) — fix(runtime): cancel scoped capture at modal boundary
- [f3065df](https://github.com/Carnival-Science/Alicorn/commit/f3065dfa0b54f565599cc3e1c64ac8ac985b4d1f) — test(interaction): complete primitive acceptance
- [615b3a0](https://github.com/Carnival-Science/Alicorn/commit/615b3a0a6804bcc912cd18a00d986e773e3eb026) — docs: sync release history through v0.2.3
- [69e1c5b](https://github.com/Carnival-Science/Alicorn/commit/69e1c5bb29535ec0cf586cf72427879d0fcd6186) — perf(runtime): make ordinary measurement linear and skip adaptive walks
- [9b5d773](https://github.com/Carnival-Science/Alicorn/commit/9b5d77382fc4b491d92db766a3cd851d309e75a9) — bench: add headless ordinary-path baseline for issue #265
- [f2f3e5f](https://github.com/Carnival-Science/Alicorn/commit/f2f3e5fd7d5b53b28d277c31d4e02948857236ac) — docs(research): record issue #265 ordinary-path ledger
- [e1deba9](https://github.com/Carnival-Science/Alicorn/commit/e1deba9ed48b4242b7b4cb9e8610d8b3e2ed9ca1) — feat(gallery): add live AliKit component showcase
- [6a106ee](https://github.com/Carnival-Science/Alicorn/commit/6a106eef20efd5906445db94d43dbfc04c68865b) — test(ui): finish icon selection and locality acceptance
- [86b3c29](https://github.com/Carnival-Science/Alicorn/commit/86b3c2901fff4c2b1f08d54cff4a98a0c59fca00) — refactor(gallery): focus opening page on workbench

**2026-12-01**

- [b3ecae4](https://github.com/Carnival-Science/Alicorn/commit/b3ecae463ab745d9aea0ca56ffb3f49b380d1f03) — test(runtime): cover floor hits with stale descendant constraints
- [375f2b9](https://github.com/Carnival-Science/Alicorn/commit/375f2b950ab1d572ed4b895d22c7d8de7f4b43f2) — bench(ordinary_path): measure every per-turn counter; label fader as value updates
- [66fa41c](https://github.com/Carnival-Science/Alicorn/commit/66fa41cafde5882c49cdd4dc14893174969ae9e8) — docs(research): add native host results and review follow-ups to #265 record
- [2d4c294](https://github.com/Carnival-Science/Alicorn/commit/2d4c29400eb2986bf97270d8add6f7976614bca4) — test(input): validate scoped capture across resize
- [b7ec388](https://github.com/Carnival-Science/Alicorn/commit/b7ec38821221cecdd0f8c14ce1f7dbc47c965289) — perf(layout): measure signature scaling and guard work
- [76d3057](https://github.com/Carnival-Science/Alicorn/commit/76d30576efc83b866afadf9a67a0c1da7b717baf) — feat(gallery): redesign around the signal workbench and three treatments
- [3b6e182](https://github.com/Carnival-Science/Alicorn/commit/3b6e18225343421a396c20c4c66e1e8ef6c11da2) — fix(gallery): align workbench band, captions, and treatment previews
- [70725f0](https://github.com/Carnival-Science/Alicorn/commit/70725f0fbe0d8551764e22c4c9f1123a39d64e60) — docs(gallery): rewrite README with feature map, review flags, and limitations
- [31263c1](https://github.com/Carnival-Science/Alicorn/commit/31263c1e8a645cb740695f71db69636121dbdc59) — feat(gallery): showcase recording, README preview, and caption stability
- [577e5af](https://github.com/Carnival-Science/Alicorn/commit/577e5af805218327cb48c639f029e45ced4caafa) — docs(gallery): record the showcase build revision
- [76b0418](https://github.com/Carnival-Science/Alicorn/commit/76b04181b7d3bc60134b8c3cad177387dd21d66e) — fix(layout): do not replay a Row text leaf's previous-content width
- [edf0b48](https://github.com/Carnival-Science/Alicorn/commit/edf0b4877d0b0f1c6565d17197424a7101d97409) — fix(gallery): keep shared knob values in agreement; polish Hardware and the Workbench band
- [51fcf00](https://github.com/Carnival-Science/Alicorn/commit/51fcf00bd06ba76fd459ff269fcfa4ae8d685413) — build: make the gallery's AliKit dependency reproducible from its lock
- [fb55bef](https://github.com/Carnival-Science/Alicorn/commit/fb55befb6f9e5e62f99f2321354e708fc558be7a) — docs(gallery): re-record the showcase after the polish pass
- [bbc2d98](https://github.com/Carnival-Science/Alicorn/commit/bbc2d98eb5477ca42be4f6827630325496db6523) — test(layout): pin the Row text replay rule's boundaries
- [3c9974c](https://github.com/Carnival-Science/Alicorn/commit/3c9974c0bcac4201eb2948b1dd38429fdf63c622) — build: reject a modified default AliKit checkout
- [e88ca65](https://github.com/Carnival-Science/Alicorn/commit/e88ca65eb897262f50d4e6e3ce276e0a6bbedca5) — feat(input): route semantic value actions to opted-in interaction scopes
- [ec233b9](https://github.com/Carnival-Science/Alicorn/commit/ec233b971bd39cd013e53f06c5a8bf44216fac2b) — fix(layout): do not replay a Row text leaf's previous-content width (cherry-pick of `76b0418`)
- [53fdcb4](https://github.com/Carnival-Science/Alicorn/commit/53fdcb40b373e0972b326839a8d7fb3b1ff132e9) — test(layout): pin the Row text replay rule's boundaries (cherry-pick of `bbc2d98`)
- [ad63a83](https://github.com/Carnival-Science/Alicorn/commit/ad63a83bd9451aaa0da525aa61b5b65fc38ac5f8) — feat(layout): stretch in fit-content Rows and content-sized width
- [faa8deb](https://github.com/Carnival-Science/Alicorn/commit/faa8deb258a49c007f4eb2310a522b01a395ea75) — perf(layout): trace measurement-key reuse for #265
- [5629d4c](https://github.com/Carnival-Science/Alicorn/commit/5629d4c5b873b81d1f127e4852057bda743cde73) — fix(input): reject undeliverable scoped value actions; recheck at consume
- [92a44f9](https://github.com/Carnival-Science/Alicorn/commit/92a44f91d72fa07809623f889856f4f4cdde6c83) — fix(layout): natural-width cache equivalence and width-cap contract
- [af945ae](https://github.com/Carnival-Science/Alicorn/commit/af945aeb33f5cf85523a071f7b92c36f8b99d240) — perf(layout): skip content-width checks until a description declares one
- [e9cbadc](https://github.com/Carnival-Science/Alicorn/commit/e9cbadc4075182f3856fa1d456fa66d9fe3b70d5) — feat(gallery): demo semantic adjustment and natural sizing
- [310cfda](https://github.com/Carnival-Science/Alicorn/commit/310cfda38ad8c66b5056c3cf02fa939155b487f7) — refactor(gallery): adopt content width, fit-content stretch, and semantic actions
- [970b18a](https://github.com/Carnival-Science/Alicorn/commit/970b18ae181420cc187aef06e2b5dead790c6f74) — docs(gallery): re-record the showcase on the integrated build

## [0.2.3] - 2026-11-22

Alicorn is an experimental native GUI runtime for Odin. This release collects
the authoring and runtime maturity work after v0.2.2: the retained motion gate,
a composable authoring surface, measured sparse-update performance, and the
acceptance records that decide what is ready to ship. SDL_GPU remains the
default and visual reference; the hosted WebGPU renderer stays opt-in. Release
date: 2026-11-22.

Compare: [v0.2.2...v0.2.3](https://github.com/Carnival-Science/Alicorn/compare/v0.2.2...v0.2.3)

The behavioral work and its evidence have separate records under
[`docs/validation`](docs/validation/README.md) and
[`docs/research`](docs/research/); this section summarizes them
without turning research pilots into shipping claims. The dated evidence
records were written under the v0.3.0 working name; the released version is
0.2.3.

### Highlights

- **Retained motion passed its core release gate.** The retained motion system
  ([#137](https://github.com/Carnival-Science/Alicorn/issues/137)/[#138](https://github.com/Carnival-Science/Alicorn/issues/138))
  now schedules on the display deadline instead of polling timeouts: one
  deadline per surface, no deadline while hidden or settled, and a due step
  samples only when the deadline has actually passed. A 400 ms hover storm fell
  from 200 to 23 frames with zero descriptor delta, and the
  [issue #146 acceptance matrix](docs/validation/issue-146-motion-acceptance-matrix-2026-11-21.md)
  covers all nine required edge cases at the core-invariant level. The
  [#91](https://github.com/Carnival-Science/Alicorn/issues/91) dogfood closure
  adds a Quick Open Reveal port, real 60/120/144/165 Hz captures, and a 2.34x
  authoring reduction (89 motion-API lines against 208 manual-twin lines).
  Platform and founder-scoped records remain open, and this release does not
  close #146.
- **Composable authoring became the tested path.** Applications can route keys
  through one host-neutral `Key_Event` and application-owned bindings
  ([#197](https://github.com/Carnival-Science/Alicorn/issues/197)), move focus
  with a pure roving model
  ([#225](https://github.com/Carnival-Science/Alicorn/issues/225)), preempt text
  keys by scope ([#226](https://github.com/Carnival-Science/Alicorn/issues/226)),
  name a semantic collection's parent
  ([#223](https://github.com/Carnival-Science/Alicorn/issues/223)), and check
  composed controls with reusable pattern checks
  ([#217](https://github.com/Carnival-Science/Alicorn/issues/217)) and
  invalidation-frontier diagnostics
  ([#193](https://github.com/Carnival-Science/Alicorn/issues/193)). The Control
  Gallery and recipes ([#181](https://github.com/Carnival-Science/Alicorn/issues/181)),
  the component authoring standard
  ([#214](https://github.com/Carnival-Science/Alicorn/issues/214)), the selected
  `icon_button` state ([#199](https://github.com/Carnival-Science/Alicorn/issues/199)),
  grouped Select options ([#198](https://github.com/Carnival-Science/Alicorn/issues/198)),
  and the composable Select parts pilot
  ([#218](https://github.com/Carnival-Science/Alicorn/issues/218)) document and
  exercise that surface; #218 is GO for the copyable recipe and NO-GO for a
  runtime framework change.
- **Sparse-update performance, measured per stage.** Region-key resolution is
  indexed ([#227](https://github.com/Carnival-Science/Alicorn/issues/227)),
  display finalization splices the changed range instead of the whole list
  ([#228](https://github.com/Carnival-Science/Alicorn/issues/228)), a
  single-child `Column` placement change no longer visits every sibling
  ([#230](https://github.com/Carnival-Science/Alicorn/issues/230)), and
  reconcile reuses an exactly matching retained description
  ([#229](https://github.com/Carnival-Science/Alicorn/issues/229)). On the
  synthetic 1,000-row fixture a hover repaint fell from 7,003 to 2 composition
  visits and a one-row width change from 2,013 to 11 layout visits; on real
  Scratchpad a 24-character typing burst builds **10.21%** less cumulative
  application time. The measured wins do **not** extend to Scratchpad's
  open/close/switch command sequence, which does not exercise these paths; the
  [performance ledger](docs/benchmarks/v030-performance-ledger.md) states
  each stage's evidence, limits, and open status.
- **Keyed regions remain research, not a production recommendation.** The
  [#231](https://github.com/Carnival-Science/Alicorn/issues/231) Scratchpad
  pilot measured 13.6% fewer described nodes and six skipped region bodies per
  typed character, with 7.1% off the runtime description stage and 6.24% off
  cumulative application build in a ten-pair typing burst. The command sequence
  and the Quick Open results slot did not benefit. Production adoption is
  **ON HOLD** pending
  [#232](https://github.com/Carnival-Science/Alicorn/issues/232): region
  signatures do not include every resolved appearance input, so a cached body
  can paint stale colors after high-contrast, reduce-transparency,
  differentiate-without-color, or live theme replacement. The two-region review
  branch is not merged into Scratchpad; the research record keeps regions
  opt-in and rejects a broad conversion.
- **Shape and gradient acceptance completed.** The bounded shape primitives
  ([#110](https://github.com/Carnival-Science/Alicorn/issues/110)) and two-stop
  semantic gradients ([#119](https://github.com/Carnival-Science/Alicorn/issues/119))
  that landed before v0.2.2 now have native D3D12 pixel readbacks, CPU-reference
  comparison, hit-testing, and cost measurements. Curved shapes require flat
  paint, and a circular pointer target changes targeting without changing
  layout, focus, semantics, or accessibility bounds.
- **Plugin embedding passed its Windows Phase B gate.** The
  [#121](https://github.com/Carnival-Science/Alicorn/issues/121) external Win32
  host fixture attaches Alicorn scope editors as child windows with no SDL
  window or event loop, runs two instances, isolates input, survives a simulated
  device loss, and tears down cleanly. All 18 checks pass on D3D12 and Vulkan.
  The verdict is **GO** for the Windows Phase B proof of concept, not a
  CLAP/VST3 wrapper or production plugin contract.
- **Investigation closures, including two honest NO-GOs.** The
  [#104](https://github.com/Carnival-Science/Alicorn/issues/104) phase A
  measurement found no dogfood workload with visible relief surfaces to justify
  the instanced-SDF prototype, so phase B is **NO-GO**; the narrower native
  solid-retention follow-up remains justified. The
  [#105](https://github.com/Carnival-Science/Alicorn/issues/105) scene-local
  lighting prototype is deterministic, opt-in, bounded, and affordable on the
  test GPU, but it was not clearly better than the shipped static relief at 1x
  and lacks older/integrated-GPU evidence, so it is **NO-GO** and the static
  relief remains the shipped treatment.
  [#190](https://github.com/Carnival-Science/Alicorn/issues/190) supplied the
  sparse-update benchmark, [#106](https://github.com/Carnival-Science/Alicorn/issues/106)
  closed with the seeded coherence oracle and its #193 extensions, and
  [#120](https://github.com/Carnival-Science/Alicorn/issues/120) closed with the
  connected-tab visual audit (options A and C accepted, no general shoulder
  primitive). [#111](https://github.com/Carnival-Science/Alicorn/issues/111)
  retained effects stay outside this milestone, and the
  [#172](https://github.com/Carnival-Science/Alicorn/issues/172) deferred
  system-fallback prototype was rejected so eager fallbacks remain the shipped
  default.
- **Paint-only theme replacement is correct again.** A color-only
  `style_theme_replace` now recomputes description-resolved text ink in the same
  per-node walk that advances paint, so a live theme edit no longer leaves
  retained text on the previous theme's color
  ([#219](https://github.com/Carnival-Science/Alicorn/issues/219)).

### Added

- Added display-deadline motion scheduling. A host arms one deadline from the
  display interval, samples only when it is due, drops the deadline while a
  window is hidden or settled, and records scheduler lateness p50/p95/p99.
  Motion-only frames now classify hit-maintenance work separately through
  `hit_test_queries`, `hit_test_nodes_examined`, `hit_geometry_updates`, and
  `hit_index_updates` counters, and the acceptance suite covers direct
  manipulation, retarget continuity, three-level composition, scrolled clips,
  tab-close hit geometry, high contrast, 1.25/1.5/1.75 scale, teardown, and
  induced D3D12 removal.
- Added one host-neutral `Key_Event` and an application-owned binding service
  ([#197](https://github.com/Carnival-Science/Alicorn/issues/197)). Native SDL3,
  the browser host, and headless `testui` produce the same event; the resolver
  supports chords, a scheduled-wake timeout, explicit cancellation, and rebinding
  that rebuilds menus and accelerators without arming a wake when idle.
- Added a pure roving focus model
  ([#225](https://github.com/Carnival-Science/Alicorn/issues/225)) over a
  caller-owned item view, with grid/list arithmetic, disabled-item repair,
  Home/End and page moves, and pattern checks. It retains no runtime state and
  does not publish semantics; selection, reveal, activation, and focus
  restoration stay application-owned.
- Added scope-owned text key preemption
  ([#226](https://github.com/Carnival-Science/Alicorn/issues/226)), so focused
  text targets and scoped grids resolve keys before application bindings without
  introducing a second keyboard contract.
- Added an optional parent identity to semantic collections
  ([#223](https://github.com/Carnival-Science/Alicorn/issues/223)) and moved the
  Select parts example onto the public facility.
- Added reusable `testui` pattern checks
  ([#217](https://github.com/Carnival-Science/Alicorn/issues/217)) for
  single-select list/combobox and modal-dialog composition, with positive and
  negative controls. They add no runtime metadata or control registry.
- Added debug invalidation-frontier capture
  ([#193](https://github.com/Carnival-Science/Alicorn/issues/193)):
  `frontier_inspect` names the invalidated region, its subscribers and ancestors,
  and the stage that produced no output, while `frontier_why_touched` answers one
  node's relationship to the declared edge. `testui` exposes matching frontier
  checks, and release builds compile the hooks out.
- Added the component authoring standard and document template
  ([#214](https://github.com/Carnival-Science/Alicorn/issues/214)), copyable
  component recipes, and a broadened Control Gallery
  ([#181](https://github.com/Carnival-Science/Alicorn/issues/181)).
- Added controlled selected state to `icon_button`
  ([#199](https://github.com/Carnival-Science/Alicorn/issues/199)) and
  single-level grouped options to Select
  ([#198](https://github.com/Carnival-Science/Alicorn/issues/198)); the
  composable Select parts example
  ([#218](https://github.com/Carnival-Science/Alicorn/issues/218)) shows the
  public copyable recipe.
- Added the embeddable plugin editor adapter and external Win32 acceptance
  fixture ([#121](https://github.com/Carnival-Science/Alicorn/issues/121)) for
  own-window hosts, including child-surface input isolation, shared-device
  recovery, optional accessibility, and the Wayland floating fallback.
- Added native startup attribution markers and a startup harness
  ([#172](https://github.com/Carnival-Science/Alicorn/issues/172)), plus the
  material-stream fixture and solid-attribution counters that produced the
  [#104](https://github.com/Carnival-Science/Alicorn/issues/104) phase A record.
- Added the source-visible sparse-update benchmark fixture and runner
  (`benchmarks/diagnostics/issue190_sparse_updates.odin`). It measures root,
  keyed-region, and hand-optimized application paths at 100, 1,000, and 3,000
  live controls plus a 100,000-row virtual leg, and compares every update with a
  fresh runtime through public node, semantic, text, and paint queries. The
  capture is [recorded with raw output](docs/benchmarks/issue190-sparse-updates-windows-2026-11-21.md).
- Added per-stage runtime attribution: `Frame_Stats.stage_timings_ns` splits
  description, reconcile hash/copy, structure diff, measure, text shaping,
  layout, semantic sync, paint, composition, and finalize, and `testui` exposes
  the same buckets through `Turn_Work`. The paired overhead check measured
  +0.029 ms on the fixture's 0.475 ms typing p95 (about 0.35% of a 120 Hz
  frame), with no counter or allocation change.
- Added a Scratchpad-shaped workload scene and `tools/bench_scratchpad_workload.ps1`
  for typing, scrolling, selection, resize, tabs, and idle across SDL_GPU,
  hosted D3D12, and hosted Vulkan.
- Added correctness oracles for the sparse paths: sparse-display output is
  compared byte-for-byte with a forced full finalization (including every node's
  `display_index`), and sparse layout is compared with `force_full_layout` for
  geometry, clips, measure constraints, and sidecar consistency. A maintained
  region-key index has a bounded randomized consistency check, and
  `description_hash` now covers region membership, semantic identity, and scroll
  line metrics.

### Fixed

- Fixed paint-only theme replacement leaving description-resolved text ink
  stale. A registered theme replacement recomputes the `Text` role's baked color
  for affected Text, Text_Field, and Text_Composition nodes while keeping
  explicit caller colors caller-owned. The #190 theme probe now reports
  `status=updated` rather than the recorded stale color, and
  `runtime/style_theme_replace_test.odin` pins the behavior.
- Fixed nested percentage widths resolving against an unconstrained parent.
  Width resolution now runs parent-first through the ancestor chain, and the
  production record covers split, grid, and scrolled cases
  ([#158](https://github.com/Carnival-Science/Alicorn/issues/158)).

### Performance and measurement

- **Indexed region lookup ([#227](https://github.com/Carnival-Science/Alicorn/issues/227)).**
  `invalidate_region` resolves keys through a maintained key-to-live-region
  index instead of an all-node scan. At 3,000 rows the timed invalidation block
  fell from 595.2 µs to 3.4 µs for one region label change (175x), from 968.9 µs
  to 5.6 µs for a two-row selection (173x), and from 2,782.4 µs to 7.9 µs for
  the four-key application path (352x). The index adds about 192-237 bytes and
  two allocations per live key (0.36% of tracked live bytes for 3,000 region
  rows). The end-to-end update remains dominated by the O(all live)
  description/reconcile header walk that #227 does not change, and Scratchpad
  declares no regions, so this is not an application-visible win there.
- **Sparse display finalization ([#228](https://github.com/Carnival-Science/Alicorn/issues/228)).**
  Per-subtree display-range splices finalize only the repainted run. At 1,000
  rows a hover went from 7,003 composition visits and multiple full passes to 2
  visits, 4 finalized commands, and no full pass (wall p50 1.73 → 1.03 ms); at
  3,000 rows from 21,003 visits to 2 (8.41 → 3.04 ms). A two-row selection fell
  from 7,004-7,006 visits to 4-8. Count-changing repaints splice while the moved
  tail is at most `max(256, 8 × |delta|)` commands; focusing the last of 400
  buttons costs 10.0 µs instead of a 528.0 µs full rebuild. Structure, overlays,
  motion frames, backdrop boundaries, scrolling regions, clipping nodes,
  inherited-presentation changes, scale changes, and broad repaints over the
  policy still take a full pass by design. On Scratchpad the path engaged at
  most once per process (0.4 µs) and did not reduce full-pass counts.
- **Sparse column placement ([#230](https://github.com/Carnival-Science/Alicorn/issues/230),
  milestone 1).** A single child's changed size in a non-scrolling
  `.Start` Column now places only the affected suffix. The #190 one-row width
  leg fell from 213/2,013/6,013 layout visits at 100/1,000/3,000 rows to 11 at
  every size in all three authoring modes; the layout stage itself fell roughly
  a third to a half. The path is deliberately bounded: grow/compress,
  positioned children, scrolling/virtual parents, alignment, gap, padding,
  root-viewport, grid/split/adaptive, and cross-axis propagation keep the
  reference path, which also remains the test oracle. Scratchpad's command
  sequence never activates it.
- **Exact description reuse ([#229](https://github.com/Carnival-Science/Alicorn/issues/229),
  phases 1 and 2).** Phase 1 added the stage ledger. Phase 2 compares each
  pending description with the retained node and skips the hash, copy, dirty
  marking, measure observation, layout propagation, paint queueing, text-run
  decision, and structure diff when they are exactly equal. On the 156-node
  Scratchpad-shaped fixture, typing description p95 fell 0.504 → 0.401 ms on
  SDL_GPU (-20.3%), 0.519 → 0.363 ms on D3D12 (-30.1%), and 0.500 → 0.380 ms on
  Vulkan (-24.0%); the copy bucket fell 0.122 → 0.009 ms and the structure diff
  0.018 → 0.000 ms. Scroll, selection, tabs, and idle improved by 12-36%; resize,
  which is layout-dominated, improved only 3-9%. A high-churn arm shows no
  regression. On real Scratchpad the 393-node frame sees 82.4% exact matches
  over the command sequence and 99.65% per typing character; the typing burst's
  cumulative application build fell **10.21%** over ten matched pairs
  (76.67 → 66.68 ms), while per-character describe windows were flat. The
  command sequence was +3.28% cumulative build / +8.31% sequence build across
  thirteen pairs with unstable sign; it is not claimed as an improvement. The
  honest scaled expectation for the real frame is 0.25-0.40 ms per description
  pass, about 3-4.5% of the 8.4-9.1 ms step.
- **Description locality and keyed regions ([#231](https://github.com/Carnival-Science/Alicorn/issues/231)).**
  In the Scratchpad pilot, four keyed regions describe 741 instead of 858 nodes
  per typed character (13.6% fewer), skip six bodies per character, and reduce
  the runtime description stage 7.1%; cumulative application build fell 6.24%
  over ten pairs. The two-region review branch reproduces the node reduction
  (-13.6%), the six skips, and a 7.0% reconcile reduction, with 4.41% lower
  cumulative application build on its session. These are **pilot/research
  measurements**, not a shipped adoption: the branch is not merged into
  Scratchpad, and production adoption is on hold pending
  [#232](https://github.com/Carnival-Science/Alicorn/issues/232).
  Phase 2's 10.21% and the pilot's 6.24% were measured on different sessions and
  target different parts of the frame; multiplying the two independent
  reductions gives an indicative ~15.8% combined typing build ceiling, not a
  single measured A/B. Regions remain opt-in: the pilot cost 560 added / 31
  removed lines for four sites, three sticky input classes (polled widget
  results, retained geometry, and realized scroll windows) must be in each
  revision, the command sequence did not improve (+2.66% sequence build), and
  the Quick Open results slot never skipped in 180/180 filter characters.
- **Material-stream attribution and the instanced-SDF NO-GO
  ([#104](https://github.com/Carnival-Science/Alicorn/issues/104), phase A).**
  The 500-card plus 28-row fixture and new solid counters separate visibility and
  clip resolution from vertex expansion, rebuild, upload, and draw submission.
  On the offscreen 1x stream a flat surface emits 6 vertices; a rounded relief
  surface emits 1,404, so the rounded-relief/half-height treatment reaches
  741,312 vertices and 26.7 MB per pass (build p95 6,981.5 µs) against 3,162
  vertices and 113.8 KB for flat (build p95 69.1 µs). Scratchpad's dogfood has
  no visible relief surfaces, so there is no workload on which an instanced-SDF
  prototype can prove the issue's 2x-or-75%-storage gate; phase B is **NO-GO**.
  The record recommends the narrower native solid-retention/transform follow-up
  instead. Counters are measurement-only and do not change the rebuild policy.

### Validation

- The local release-profile pass ran the `tools/test.ps1` stages minus the
  external AccessKit interactive UIA check: 891 tests across 19 packages
  (511 runtime, 57 UI, 37 theme, 172 native SDL/GPU, 6 scroll/capture, and the
  host/contract suites), 37/37 `testui`, the foundation executable, theme CLI
  checks, and the native text-input contract. All 19 examples built, and the
  release-profile native smoke passed. The browser package-boundary build could
  not run on the local nightly compiler, which compiles `*_test.odin` files and
  therefore pulls `core:testing`/`core:os` into the `js_wasm32` target; the CI
  job on the official `dev-2026-11` release covers that step. See the
  [line validation record](docs/validation/release-v0.3.0-validation.md) for
  counts, harness deviations, and stage details.
- The [issue #146 motion matrix](docs/validation/issue-146-motion-acceptance-matrix-2026-11-21.md)
  records core evidence for 9 of 9 required edge cases, with documented
  rejections for predicted-present timestamps, FLIP, and ghost/exit and
  platform follow-ups for GPU loss, macOS/Linux physical motion, physical
  refresh capture, and the Scratchpad #60 capture. Linux/Vulkan sampled motion
  and macOS/Metal host scheduling are complete at CI tier. Physical-Hz and the
  Scratchpad capture are explicitly scoped to founder-run, and #146 stays open.
- The [issue #91 dogfood record](docs/validation/issue-91-motion-dogfood-2026-11-22.md)
  supplies the Reveal port, real 60/120/144/165 Hz captures, motion-only frame
  counters, and the 89-versus-208-line authoring comparison. It is a dogfood
  record, not a substitute for the founder's screen recording or a physical
  macOS/Linux run.
- A clean Scratchpad hosted-WebGPU smoke against this release candidate passed
  both the clean-session and recovery-session relaunches on real D3D12 hardware
  (RTX 2080 SUPER), and the SDL_GPU reference smoke passed the same two legs.
  The [#231](https://github.com/Carnival-Science/Alicorn/issues/231) review's
  20 s startup timeout did not reproduce on current master; the review candidate
  was an earlier commit, and the downstream Scratchpad branch also needed the
  new `Lighting_Group_Paint` union member added to its trace/test switches before
  it would compile. That compatibility gap is recorded here so it is not
  mistaken for the startup timeout.
- Performance claims above come from the dated reports and raw captures linked
  from the [performance ledger](docs/benchmarks/v030-performance-ledger.md); no
  new benchmark run was performed for the documentation pass, and no number is
  a cross-machine promise.
- Release gates are the hosted workflows on the release commit: Windows and
  macOS foundation, the browser/Linux/macOS WebGPU jobs (including the hosted
  D3D12 and Vulkan legs), native packaging, and icon reproducibility.

### Dependencies and toolchain

- Odin baseline: `dev-2026-11` in CI; the local captures used
  `dev-2026-11-nightly:08539cd`. Native WebGPU builds require wgpu-native
  `v29.0.1.1` matching Odin's `vendor:wgpu` bindings.
- The native host uses SDL 3.4.20; text shaping remains on vendored Runa 1.5.3;
  the AccessKit C ABI remains 0.23.1 with the separately pinned Odin binding.
- Linux font fallback continues to use Fontconfig. Linux still has no AccessKit
  adapter.

### Scope and known limitations

- [#227](https://github.com/Carnival-Science/Alicorn/issues/227) is closed.
  [#228](https://github.com/Carnival-Science/Alicorn/issues/228),
  [#229](https://github.com/Carnival-Science/Alicorn/issues/229),
  [#230](https://github.com/Carnival-Science/Alicorn/issues/230), and
  [#231](https://github.com/Carnival-Science/Alicorn/issues/231) remain open.
  Display finalization still takes a full pass for structure and order changes,
  command-count changes outside the tail policy, ancestor presentation changes,
  motion frames, backdrop boundaries, overlays, scroll regions, and broad
  repaints; layout sparsity is milestone 1 and still allocates per-child arrays;
  description reuse cannot help a changed-heavy pass; region adoption has no
  general authoring helper. This release does not claim those issues complete.
- Keyed regions remain an application-declared research contract, and
  **production adoption is on hold** pending
  [#232](https://github.com/Carnival-Science/Alicorn/issues/232). A stale but
  monotonic revision can still produce stale output, and resolved
  appearance/theme inputs are not yet part of one revision counter; the runtime
  cannot observe arbitrary application memory. The #106 oracle and Scratchpad
  stale-output tests detect the failure class in tests, not in production.
- The measured wins are concentrated in typing and other interactive churn. The
  nine-action Scratchpad command sequence showed no reliable improvement in any
  capture (and a small, unstable regression for phase 2). The #229 frame-budget
  target still depends on application-side build work.
- All performance and validation numbers are CPU wall time on one Windows 10
  host (Ryzen 5 7600X, RTX 2080 SUPER), one Odin nightly build, display scale
  1.0, SDL_GPU reference host unless a hosted leg says otherwise. macOS and
  Linux have CI-tier evidence, not physical-hardware acceptance. GPU execution
  timestamps, scanout, input-to-present latency, IME, and non-1.0 DPI were not
  measured in these captures.
- The hosted WebGPU renderer remains opt-in and experimental; SDL_GPU remains
  the default and parity reference. Browser evidence is Chromium-family only;
  Firefox and Safari are untested. Physical macOS/Linux WebGPU sessions,
  genuine OS/driver device loss, and WebGPU application packaging remain open.
- Plugin embedding is a Windows-only Phase B proof of concept. It is not a
  CLAP/VST3 wrapper, does not cover DAW audio processing, signing, or
  distribution, and macOS/Linux currently compile-check the typed refusal path
  only. Wayland is explicitly unsupported; inline IME and assistive-technology
  validation remain open.
- The #104 instanced-SDF and #105 scene-local lighting prototypes are recorded
  as NO-GO research artifacts. The shipped static relief, shape primitives, and
  two-stop gradients are unchanged by those verdicts. #146's physical refresh
  and Scratchpad capture records are founder-run and are not claimed as
  completed by this release.
- Alicorn remains experimental and API-unstable. This release does not promise
  production readiness or long-term API compatibility.

## [0.2.2] - 2026-11-20

Alicorn is an experimental native GUI runtime for Odin. This release collects
the authoring, hosted-runtime, rendering, diagnostics, and validation work after
v0.2.1. The SDL_GPU renderer remains the default and the visual reference; the
new WebGPU renderer is opt-in. Release date: 2026-11-20.

Compare: [v0.2.1...v0.2.2](https://github.com/Carnival-Science/Alicorn/compare/v0.2.1...v0.2.2)

### Highlights

- **Opt-in WebGPU renderer (PR [#209](https://github.com/Carnival-Science/Alicorn/pull/209)).**
  Native SDL3 and browser hosts can present the same retained Runtime through a
  shared WebGPU renderer with its own compositor, text/icon/image/material
  paths, retained caches, and device-loss recovery. It is selected by importing
  `alicorn:ui/webgpu` or by building the browser target; the default `ui.run`,
  the numbered SDL_GPU examples (01-14 and `15_host_owned_sdl_gpu`), and the
  headless checks keep using SDL_GPU and do not require wgpu-native. Windows
  D3D12/Vulkan, macOS Metal CI, Linux lavapipe CI, and headless Chromium
  SwiftShader exercise the shared fixtures. Phase 4 — In progress. Windows
  Scratchpad interactive parity and performance validated; sustained
  dogfooding, Punks, physical macOS/Linux sessions and WebGPU application
  packaging remain outstanding. SDL_GPU removal has not started.
- **Retained positioned text.** `ui.positioned_text` places ordinary Text nodes
  at explicit surface-local coordinates, so rulers, meters, and timelines can
  label retained geometry without spacer cells or a parallel label-row layout.
  Alignment, baseline placement, clipping, and opacity are explicit; shaping is
  retained across moves, and labels stay decorative and out of tab order unless
  the application opts into semantics.
- **Hosted application parity.** The hosted Runtime and `ui/webgpu.run` now
  expose native menus, integrated titlebar chrome, file dialogs, deferred close,
  a per-surface scheduler, synchronous clipboard, file drag-out/drop-in, and one
  secondary window with its own chrome and services. Diagnostics (F10 HUD, F11
  bounds, F12 capture), live resize, high-DPI transitions, motion scheduling,
  theme/font fidelity, tab drag previews, topmost re-entry, and interactive
  Scratchpad runs are validated on Windows against the SDL_GPU reference.
- **Live resize and drag parity.** Both SDL3 renderers share one modal-loop
  dispatch core. The hosted WebGPU path now presents during a resize or move
  drag instead of stretching the last frame, adopts geometry at the window
  message, and suppresses re-entrant presentation while a native drag-out is
  modal.
- **Fit-content authoring diagnostics.** The #206 investigation found no
  panel-specific measurement defect: a padded fit-content container whose scope
  closes early measures its padding only. The runtime now names that condition
  in its measure trace, regression fixtures pin both the correct tree and the
  misuse symptom, and `AGENTS.md` documents the deferred-scope invocation rule.
- **Broader authoring surface.** Per-corner surface radii, two-stop semantic
  gradients, bounded circle/arc/Bezier primitives, complete custom Button
  presentation, retained interaction scopes, and cluster-aware Unicode fallback
  are available to ordinary applications and third-party components.

### Added

- Added `ui.positioned_text` and the lower-level `alicorn.position_child` seam.
  `horizontal` selects `.Start`, `.Center`, or `.End`; `vertical` selects
  `.Top`, `.Middle`, `.Bottom`, or `.Baseline`. A supplied `width` or `height` is
  a hard box, `max_width` bounds wrapping, and `clip` intersects the owner's
  rectangle. Positioned children reuse retained shaping, paint commands,
  clipping, and semantics, and do not contribute to a fit-content owner's
  measured size. `.Grid`, `.Split`, adaptive owners, and context menus keep
  their specialized layout policy and ignore placement.
- Added a fit-content measurement trace and fixtures for issue #206. The trace
  names a padded fit-content scope that realized no children, and the fixtures
  compare `ui.panel` and `ui.column` across first frame, retained frames,
  resize, viewport sweeps, incremental-versus-fresh solves, and fractional DPI.
- Added the opt-in native WebGPU entry `alicorn:ui/webgpu` (`webgpu.run`) and
  the browser `ui.run` path for `js_wasm32`. Both reuse the shared
  `renderer/webgpu` renderer, `host/presentation` surface presenter,
  `host/sdl3` native host, and `host/web` browser host. The example set gains
  host-owned SDL_GPU presentation (`15_host_owned_sdl_gpu`), the WebGPU
  feasibility fixture (`15_webgpu_feasibility`), native WebGPU UI
  (`16_native_webgpu_ui`), and browser WebGPU UI (`17_browser_webgpu_ui`).
- Added a shared WebGPU renderer with solid, text, icon, image, material,
  custom-surface, compositor, cropped-viewport, and bounded backdrop-effect
  paths over retained CPU geometry and shared WGSL sources. Retained caches
  survive surface translation and text revisions without rebuilding meshes.
- Added browser host capabilities: demand-driven frame scheduling, canvas
  sizing/DPR, pointer/wheel/keyboard/textarea input, text composition, focus
  mirroring, bounded DOM/ARIA projection, an asynchronous permission-gated
  clipboard service, bfcache preservation, and bounded adapter/device retry.
- Added native WebGPU device-loss recovery that drains callbacks, preserves the
  Hosted_Runtime and input state, recreates primary and secondary surfaces, and
  reattaches both presenters. A test-only wgpu-native export can induce D3D12
  backend removal for the third loss rung. Opt-in presenter timings and retained
  renderer counters expose CPU stages without changing presentation.
- Added the application callback surface to `Hosted_Runtime_Config`,
  `ui.run`, and `ui/webgpu.run`: `on_after_frame`, `on_close_requested`,
  `on_menu_command`, `on_dialog`, `on_file_drop`, and `on_tick`.
  `ui/webgpu.run` uses application-owned root rendering, matching
  `native/sdl_gpu`; `ui.run` keeps the host-owned-root contract.
- Added `Hosted_Host_Services` with `windows`, `dialogs`, `quit`, `clipboard`,
  `file_drag`, and a per-surface `scheduler`, plus `UI_Host_Services` injection
  into the `ui.run` entry points. The hosted scheduler mirrors the reference's
  replaceable Frequent/Opportunistic deadlines and 150 ms opportunistic
  deferral.
- Added one shared native menu model (`runtime/menus.odin`) and `host/menus`
  adapters, one shared dialog bridge (`host/sdl3/dialogs`), a hosted chrome
  contract and content inset, integrated titlebar chrome for hosted SDL3, and a
  secondary window with independent chrome, menus, dialogs, close policy, and
  input.
- Added the shared `host/sdl3/live_resize` dispatch core: SDL exposure redraws,
  opt-in queued-resize geometry, a Windows modal move/size timer, primary and
  secondary slots, and re-entrancy guards. Both SDL3 renderers plug their frame
  policy into the same mechanism.
- Added renderer-neutral developer diagnostics to the hosted path:
  `host/diagnostics` supplies the F10 runtime HUD, F11 retained bounds, and F12
  capture bundle, including backend identity and capture-on-failure, to every
  `ui/webgpu.run` surface.
- Added `host/fonts` desktop font seeding and the 15th built-in icon,
  `More_Horizontal`. The SDL_GPU reference, `ui.run`'s native path, and hosted
  `ui/webgpu.run` install the same bundled and platform/DirectWrite stack. The
  inspector records each text run's resolved faces, unresolved coverage, and
  fallback glyphs.
- Added bounded per-corner surface radii, opt-in horizontal and vertical
  two-stop semantic gradients, and circle/arc/cubic-Bezier shape primitives.
  Radii and gradients keep the existing vertex, clipping, and material paths.
- Added `Button` custom presentation, third-party component recipes, retained
  interaction scopes, dynamic image byte buffers, and cluster-aware Unicode
  fallback with generation-scoped reshaping.
- Added optional per-output presentation revisions for hosts that render
  disjoint retained subtrees into separate targets, plus retained point markers,
  a bounded rectangle batch, typed semantic-surface color motion, and a
  presenter encode-before-acquire window.
- Added the matched backend capture harness `tools/compare_backends.ps1` with
  `ppm_diff.py`, `theme_contrast.py`, and their tests, plus Windows runners for
  chrome, resize, topmost, DPI, and tab-drag evidence and physical-session
  WebGPU runbooks for macOS, Linux, and Windows high DPI.

### Changed

- Updated Alicorn's pinned native SDL version to 3.4.20 across macOS builds,
  Windows static-link preparation, runtime validation, and package provenance.
- Native WebGPU is strictly opt-in at build time. The entry moved from
  `ui.run_webgpu` to `alicorn:ui/webgpu`, and every native `alicorn:ui`
  consumer no longer compiles the WebGPU host or requires wgpu-native. The
  `WGPU_SHARED` define selects shared rather than static wgpu-native linkage for
  the WebGPU examples and fixtures.
- The hosted SDL3/WebGPU path now keeps SDL display scale separate from the
  drawable-to-logical pixel density. Application descriptions receive display
  scale, while presentation derives independent X/Y scales from the drawable.
- The Win32 topmost-promotion guard that preserves an integrated-frame window's
  rectangle on mouse entry moved into `host/sdl3/window_frame`. The hosted
  chrome had dropped it; the native SDL_GPU host now delegates to the same
  predicate instead of carrying a private copy.
- Repository links in current documentation, the changelog, and the website now
  use the canonical `Carnival-Science/Alicorn` name. Historical CI runs, pinned
  commit links, and dependency provenance keep their original URLs.

### Fixed

- Fixed hosted retained-motion scheduling. `Hosted_Runtime` sampled motion on
  every step, so pointer storms and submission-completion wakes drove an
  animation faster than the display cadence (a 1 ms turn storm presented
  200 frames in 400 ms where the reference presents about 24). Each
  surface now owns one motion deadline; only a due step samples, and a settled
  surface publishes no deadline. A settled window went from 525-1138
  idle loop turns per 1.2 s to 7.
- Fixed hosted font-initialization parity. The hosted path loaded only bundled
  faces, so text outside bundled coverage (for example U+22EF in Scratchpad's
  Pinned "more actions" control) boxed only there. Both desktop hosts now seed
  the same font stack, and the pinned Scratchpad frame is byte-identical.
- Fixed hosted WebGPU output-transfer parity. The reference presents linear-sRGB
  theme channels through a non-sRGB swapchain, while the hosted hosts selected
  an sRGB surface and applied a second transfer function. Backgrounds, surfaces,
  and per-glyph syntax spans were lightened; a light-theme editor read as plain
  text. Hosted SDL3 and browser presentations now select a non-sRGB format
  first, and a settled Scratchpad frame matches the reference byte for byte.
- Fixed hosted pointer dispatch to match `native/sdl_gpu` arbitration. The
  hosted route now applies interaction scopes first, suppresses application
  callbacks while a drag or context menu consumes input, and keeps a captured
  split handle's callback, so editor selection and drag gestures behave like
  the reference.
- Fixed tab drag reorder previews on both hosts. A tab bar that left
  `drag_preview_mode` at its default drew an empty 96x28 card because a tab's
  name lives in a child text node. `Drag_Preview_Mode` now has an `Auto` zero
  value that resolves to `Source_Subtree`, lifting the real tab contour, label,
  and state while hiding the source slot; `.Label` mode borrows the first
  painted descendant text run when the source has no label.
- Fixed syntax highlighting disappearing while typing on the hosted path.
  Hosted descriptions dropped text paint spans across an edit sequence; the
  hosted description path and the retained edit path now preserve spans, and a
  regression pins span presentation across a sequence of edits.
- Fixed hosted WebGPU first-frame rejection for workbench-like scenes. The
  WebGPU solid pass treated a conservative split-quad vertex reservation as an
  exact contract and returned `Render_Failure` before submitting. It now uses
  the emitted count and grows the buffer only when emission exceeds the
  reservation; encode failures log their stage.
- Fixed hosted topmost re-entry. An `ALWAYS_ON_TOP` integrated-chrome child
  moved up and to the left on every mouse entry because the hosted port never
  carried the Win32 rectangle guard. The shared predicate now prevents the
  historical `(-8,-31)` drift in both renderers.
- Fixed hosted high-DPI monitor transitions. Display scale and pixel density
  now follow the SDL_GPU reference through synthetic `WM_DPICHANGED` and
  `WM_DISPLAYCHANGE` sequences, with per-window independence, text
  re-rasterization, chrome re-sync, and hit-test agreement.
- Fixed hosted live resize and window movement. The hosted path previously
  adopted a new size only on mouse release and stretched the old frame during
  the drag. Shared dispatch now presents during the modal loop and adopts
  geometry at the window message; measured latency is recorded below.
- Fixed hosted close, menu, and dialog integration: a deferred close now
  returns `Close_Deferred`, menu commands arrive under the native-command
  cause, and both SDL3 hosts share one dialog implementation. Windows
  `Content_Title_Bar` windows keep their system decorations where required.
- Fixed the hosted opaque `key_code` contract with a typed `Application_Key`
  route, so application key handling sees the same values as the reference.
- Fixed macOS appearance preferences so a change refreshes every open window,
  not only the one that received the notification.
- Fixed browser focus and accessibility lifetime edges: focus is restored after
  semantic node removal, accessibility payloads are released safely, and the
  WebGPU host survives bfcache restoration. Keyboard-focusable controls now
  advertise the AccessKit `Focus` action, so UI Automation reports
  `IsKeyboardFocusable` correctly.
- Fixed the Odin browser binding's eight rejected-Promise callback chains in
  generated build copies; one-shot callbacks can no longer run a success and an
  error handler for the same request. Also restored `js_wasm32` guards, passed
  the Alicorn collection to point-marker validation, and kept CI SDL rpaths out
  of macOS bundles.
- Fixed the browser package-boundary build. The shared presenter called
  wgpu-native's `DevicePoll` even on `js_wasm32`, where Odin's JS bindings
  deliberately do not declare it (`wgpuDevicePoll(mode, timeout)` is a
  native-only API), so `tools/check_web_ui_package.ps1` failed with
  `DevicePoll is not declared by wgpu`. The poll seam now splits by target:
  native keeps the byte-identical `DevicePoll` retirement path used by modal
  move/resize loops, and the browser target defines the same symbol as a
  documented no-op because browser WebGPU delivers queue completion through the
  event loop and the presenter's `QueueOnSubmittedWorkDone` callback.
- Fixed magnetic tab dragging to stay inside the strip and to avoid vertical
  autoscroll during the gesture; disabled buttons no longer emit `Press`
  actions; custom segmented-control labels center correctly; stroked path end
  caps are bounded; and canceled marker mask uploads retry.

### Performance and measurement

- Retained solid meshes are now stored in local coordinates and reused across
  surface translation and text revisions. A settled scene no longer rebuilds
  every solid mesh when the paint stream shifts.
- The hosted live-resize path cut D3D12's message-to-present stretch window
  from 7.3 ms to 2.6 ms at p50 (65%) and 55% at p95, with zero mesh rebuilds
  during the drag. Hosted presented 74-75 frames where the reference
  presented 58 because the reference also redraws exposures that change
  nothing. Vulkan's remaining 4.7 ms is swapchain recreation.
- The matched-description workload matrix ran one scene through both renderers
  with asserted description counts: identical, transform, color, localized
  layout, 1k/10k scroll, multi-window, and settled idle. It records 131
  expectations (129 pass, 2 fail), CPU p50/p95/p99, retained-work counters, and
  the SDL_GPU solid re-upload finding.
- The app-level WebGPU-versus-SDL_GPU comparison uses one executable, one UI
  description, and one event loop; only the renderer differs. These are
  workload- and machine-specific observations, not a general performance claim.
  See the [workload matrix](docs/validation/webgpu-vs-sdlgpu-workload-matrix-windows-2026-11-19.md)
  and [app-level comparison](docs/validation/webgpu-vs-sdlgpu-perf-windows-2026-11-19.md).

### Validation

- Hosted Scratchpad runs on Windows D3D12 and Vulkan match the SDL_GPU
  reference for syntax spans and drag selection, tab drag previews, theme color
  fidelity, motion scheduling, live resize, topmost re-entry, file
  drag-out/drop-in, and font parity. The DPI fixture adds synthetic
  `WM_DPICHANGED`/`WM_DISPLAYCHANGE` transitions for geometry, text, hit
  testing, and chrome. Several settled frames are byte-identical rather than
  merely close. See the [validation index](docs/validation/README.md).
- Native WebGPU interaction was exercised with real `SendInput`/`SendKeys` and
  UIA on D3D12 and Vulkan: ASCII and Unicode text, Tab/Shift+Tab, UIA Invoke,
  wake callbacks, and an auxiliary window's open/resize/close. Screenshot
  evidence, not speech output, remains the accessibility boundary.
- The CI feasibility matrix covers macOS arm64 Metal, Linux x64 lavapipe, and
  headless Chromium SwiftShader. A live Windows Chromium-family run passed the
  core/compositor/effects/material readback matrix on hardware with
  `fallback=false`.
- Headless suites, examples, smokes, and the Scratchpad validator passed for
  the recorded commits. The current record is in
  [`webgpu-migration.md`](docs/webgpu-migration.md) and the dated validation
  reports; no aggregate test count is a compatibility promise.

### Dependencies and toolchain

- Odin baseline: `dev-2026-11`. Native WebGPU builds require the pinned
  wgpu-native `v29.0.1.1` matching Odin's `vendor:wgpu` bindings. Browser builds
  need `wasm-ld` and `-extra-linker-flags:"--export-table"`.
- The native host uses SDL 3.4.20; text shaping and rasterization remain on
  vendored Runa 1.5.3; the AccessKit C ABI remains 0.23.1 with the separately
  pinned Odin binding.
- Linux font fallback continues to use Fontconfig. Linux still has no AccessKit
  adapter, and this release does not claim broad Linux desktop validation.

### Scope and known limitations

- WebGPU is opt-in and experimental. SDL_GPU remains the default, complete
  renderer and the parity reference. Phase 4 — In progress. Windows Scratchpad
  interactive parity and performance validated; sustained dogfooding, Punks,
  physical macOS/Linux sessions and WebGPU application packaging remain
  outstanding. Phase 5 (SDL_GPU removal) has not started, and this release does
  not replace the production renderer.
- Hosted parity evidence is Windows-based. Browser evidence is Chromium-family;
  Firefox and Safari are untested. Browser native menus, dialog/close behavior,
  and drag-out are not implemented, the browser clipboard remains asynchronous,
  and physical browser IME, clipboard permission, and assistive-technology
  behavior are unverified.
- Physical macOS and Linux WebGPU runs are pending; those platforms have CI
  smoke evidence only. Genuine driver/OS device loss has not been triggered;
  the recorded recovery evidence is callback-path and harness-induced.
- The hosted sRGB surface-format correction is reference parity through
  non-sRGB swapchains, not a true sRGB output pipeline. A genuine sRGB
  output-transfer path is a separate tracked change and is not part of v0.2.2.
- One harness caveat remains for the current toolchain: Windows PowerShell 5.1
  can turn the AccessKit binding check's stderr progress into a terminating
  error in `tools/test.ps1`. Run the individual stages directly, or use
  PowerShell 7, when reproducing a local run. The browser package-boundary
  build now compiles on `dev-2026-11-nightly:08539cd`; see the Fixed section.
- Alicorn remains experimental and API-unstable. This release does not promise
  production readiness or long-term API compatibility.

## [0.2.1] — 2026-11-10

Alicorn remains an experimental native GUI runtime for Odin. This release
collects the merged runtime, authoring, native-host, rendering-test, build, and
performance work after v0.2.0.

Compare: [v0.2.0...v0.2.1](https://github.com/Carnival-Science/Alicorn/compare/v0.2.0...v0.2.1)

### Highlights

- **Retained visual effects:** native SDL_GPU surfaces can request bounded
  Gaussian backdrop blur with retained cache reuse and direct fallback; the
  first application consumer is Scratchpad Quick Open.
- **Application-level headless testing:** the public `alicorn:testui` harness
  drives real application build callbacks with synthetic input, virtual time,
  semantic queries, and owned layout snapshots.
- **Live style updates and motion:** non-default themes can be replaced in
  place, and eligible Button hover fills can transition with retained timing.
- **More capable tabs and fonts:** horizontal tab bars support opt-in magnetic
  reorder/tear-off interactions, and the runtime has a bounded font-file/face
  registry with shared backing for identical files.
- Retained motion now has generation-checked targets, intent-based authoring,
  reduced-motion handling, per-window scheduling, replay/causal diagnostics,
  and native Windows move/minimize lifecycle handling.
- Connected document tabs share a consistent curved silhouette, support live
  reorder previews and motion indicators, and use a font-independent close
  affordance while preserving the existing hit targets.
- Layout invalidation traces retain structured causes and format diagnostic
  text only when inspected. This preserves diagnostic output while reducing
  construction work and allocations.
- Alicorn includes a bounded test-only CPU paint reference renderer and a
  Windows/macOS GPU comparison corpus for the supported paint subset.

### Added

- Added lexical UI key scopes, actionable identity diagnostics, explicit
  virtual-list focusability, and a text-buffer update helper.
- Added native lifecycle breadcrumbs as an opt-in diagnostic, a native OS file
  drag service, and content-owned scroll focus visuals.
- Added typed size declarations for the demonstrated fixed/fit/expansion and
  definite-parent percentage-width cases. Percentage widths remain opt-in and
  broader sizing research remains deferred.
- Added analytic residual motion response, generation-safe retained targets,
  per-window presentation scheduling, reduced-motion intent controls, and
  causal diagnostics/replay. Tab bars can expose motion indicator owners and
  render live browser-style reorder previews.
- Added a bounded, headless CPU reference for flat integer-aligned rectangles,
  stationary clipping, integer translation, opacity, and per-pass RGBA8
  source-over quantization. Unsupported operations return typed diagnostics;
  the production renderer and app-facing paint APIs are unchanged.
- Moved the reusable Odin AccessKit binding to the standalone
  [odin-accesskit](https://github.com/samanshaiza004/odin-accesskit) dependency.
- Added bounded retained Gaussian backdrop blur to native SDL_GPU semantic
  surfaces. Alicorn owns prefix capture, filtering, fence-tracked cache slots,
  composition, and direct fallback; no general effects graph was introduced.
- Added `alicorn:testui` with full-application build callbacks, shared logical
  input routing, explicit virtual time, owned semantic/layout snapshots, and
  bounded replay logs. Native GPU pixels and OS input remain outside its
  headless guarantee.
- Added in-place replacement of non-default runtime style themes while
  preserving theme identity and invalidating affected retained dependencies.
  The Control Gallery demonstrates validated, last-good live color editing.
- Added opt-in timed hover-fill transitions for eligible Button recipes, with
  Linear and CSS Ease timing, reversible entry/exit, retained scheduling, and
  reduced-motion fallback.
- Added opt-in magnetic horizontal tab dragging with tear-off and reattachment
  thresholds, constrained reorder hit testing, and preserved raw pointer
  coordinates for host decisions.
- Added a bounded runtime font-file/face registry with stable IDs and shared
  backing storage for identical font files.

### Fixed

- Corrected typed panel sizing precedence and retained definite-parent
  percentage dependencies across cached-region reuse and viewport resizing.
- Fixed motion owner isolation and release, coherent inspector velocity
  samples, and local clips moving with animated subtrees.
- On Windows, avoid tight SDL timeout retries; suspend motion while minimized;
  advance motion during native move loops; stop the move timer after settling;
  and service every window during a move loop. Added secondary-window lifecycle
  regressions for motion.
- Filled editor row-selection backgrounds for hard line-break/control rows.
- Refined connected-tab close painting with a centered font-independent icon,
  contrast-aware ink, and hover treatment kept inside the tab contour; dirty
  markers and close hit targets remain intact.
- Corrected helper-default normalization and cached percentage sizing bugs
  discovered during the #109 Scratchpad/Punks experiment.

- Replaced the sparse stretched binomial backdrop filter with a normalized,
  sampled discrete Gaussian and higher-precision intermediate targets. Added
  retained-effect recovery after temporary GPU-fence deferral, correct cache
  invalidation when GPU-surface content changes, and explicit CPU-reference
  rejection for unsupported backdrop effects.
- Closed native callback and text-input lifetime gaps, preserved headless
  pointer-target reports across corrective descriptions, and bounded magnetic
  tab dragging to the tab strip while preserving free-subtree preview motion.
- Refresh retained motion time before interaction-only paint so newly started
  transitions receive their first scheduled frame without further pointer
  input.
- Restore macOS trackpad momentum scrolling in the SDL host while preserving
  SDL environment overrides.
- Refine connected-tab close painting so its centered, font-independent icon
  stays within the tab contour with contrast-aware ink and hover treatment.
- Use the Odin-supported image pixel representation for current toolchains.

### Performance and measurement

- PR [#159](https://github.com/Carnival-Science/Alicorn/pull/159) replaces five
  eagerly formatted invalidation reasons with structured events and lazy,
  cached formatting. On the Apple M1 comparison, median end-frame CPU fell
  21.5% for 10,000 containers, 15.6% for 10,000 short-text nodes, and 24.6%
  for the 100-panel form; approximately 30,000 persistent allocation calls
  were removed per 10,000-node workload. The exact trace text and event order
  remain covered by regressions.
- PR [#160](https://github.com/Carnival-Science/Alicorn/pull/160) completes
  bounded construction-cost attribution. Remaining retained measurement and
  geometry costs were accepted based on the recorded workload evidence rather
  than prompting a speculative allocator or data-layout rewrite.
- The matched Windows candidate scorecard measured lower construction time
  across four synthetic workloads. Its Scratchpad nine-action workload showed
  a paired median 6.19% reduction in cumulative app-build callback time;
  first submission, process CPU, and peak working set were effectively flat.
  The separate macOS Scratchpad comparison recorded an 8% callback-time
  improvement with process CPU and peak RSS flat.
- These are workload- and machine-specific results, not universal performance
  guarantees. Active native frame p99, continuous resize/input responsiveness,
  DPI/refresh transitions, and a comparable second-GPU-backend performance run
  remain outside the recorded benchmark coverage. See the
  [performance scorecard](docs/benchmarks/performance-scorecard-v0.2.1-windows-2026-11-04.md).

### Validation

- PR [#161](https://github.com/Carnival-Science/Alicorn/pull/161) passed its
  Windows D3D12 and macOS Metal CPU/GPU comparison suites: 156 targeted cases,
  32 generated scenes, and a permanent minimized clip/translation regression
  on each backend, at 2/255 per-channel tolerance. The CPU renderer is test
  support only and intentionally does not model fractional geometry, non-unit
  DPI, antialiasing, rounded surfaces, text, icons, images, or materials.
- The Odin dev-2026-11 migration record reports Windows validation with
  317 runtime, 39 UI, 35 theme, 168 native SDL GPU, 6 scroll/capture, and
  1 accessibility-contract tests passing, along with examples, AccessKit ABI,
  package smoke, and atomic-access checks. The report also marks macOS/Linux
  physical behavior, Intel macOS execution, and local static-SDL packaging
  without CMake as unverified.
- Windows and macOS performance reports are separate experiments. Their
  measurements must not be combined as if they were a single cross-platform
  run. The complete evidence and limits are indexed in
  [validation](docs/validation/README.md) and
  [benchmarks](docs/benchmarks/README.md).
- The public `alicorn:testui` harness was exercised against History's real
  application build and keyboard callbacks. Its negative control detects when
  selection changes without revealing the selected row in the viewport.
- Live-theme editing was validated on Windows and dogfooded in Scratchpad; the
  Button hover-transition implementation is opt-in and its documented property
  scope remains limited to eligible flat fills.
- The v0.2.1 source baseline `974d74cde2c2e38f931c1cfb74280dfc5966f680`
  passed all five hosted checks, including macOS Metal and Windows D3D12 effect
  readback. Release-preparation documentation checks also passed; current
  evidence and limits are in the
  [release validation report](docs/validation/release-v0.2.1.md).
- Local `tools/check.sh` and `tools/test.sh` passed with Odin `dev-2026-11`.
  Local Metal readback could not start because the available SDL environment
  enumerated no displays; the hosted Metal readback passed.

### Dependencies and toolchain

- Odin baseline: dev-2026-11. The checked migration evidence uses the Windows
  archive compiler dev-2026-11-nightly:9a69916.
- The native host remains on SDL 3.4.18; text shaping/rasterization remains
  on vendored Runa 1.5.3; the AccessKit C ABI remains 0.23.1. The Odin
  binding is now pinned separately in dependencies/odin-accesskit.json.
- Linux font fallback continues to use Fontconfig. Linux has no AccessKit
  adapter, and this release does not claim broad Linux desktop validation.

### Scope and known limitations

- v0.2.1 includes the already merged typed fixed/fit-height and
  definite-parent percentage-width behavior. It does not expand layout
  resizing into percentage height, intrinsic fit width, arbitrary relative
  constraints, aspect-ratio solving, or a general constraint solver. Broader
  layout-resizing work is deferred to a future pass; see the v0.3.0
  [#109 research record](docs/research/issue-109-completion-plan.md).
- Alicorn remains experimental and API-unstable; this release does not promise
  production readiness or long-term API compatibility.
- The CPU reference renderer is deliberately bounded test support, not a
  general software renderer.
- Windows and macOS native acceptance is limited to the exact reports and
  commits cited above. This release does not certify every OS version, driver,
  display scale, assistive technology, or GPU.
- macOS development packages are ad-hoc signed, not Developer ID signed or
  notarized. Distribution signing, installers, updates, and notarization remain
  application-release responsibilities.

### Merged pull requests

- [#159 — Defer layout trace formatting until inspection](https://github.com/Carnival-Science/Alicorn/pull/159)
- [#160 — Complete Issue #157 construction attribution](https://github.com/Carnival-Science/Alicorn/pull/160)
- [#161 — Add a bounded CPU paint reference for #90](https://github.com/Carnival-Science/Alicorn/pull/161)
- [#176 — Refine the connected-tab close affordance](https://github.com/Carnival-Science/Alicorn/pull/176)
- [#178 — Retained Gaussian backdrop effects](https://github.com/Carnival-Science/Alicorn/pull/178)
- [#185 — Headless application test harness](https://github.com/Carnival-Science/Alicorn/pull/185)
- [#186 — Full-application test harness callbacks](https://github.com/Carnival-Science/Alicorn/pull/186)
- [#188 — Retained Button hover-fill transitions](https://github.com/Carnival-Science/Alicorn/pull/188)

### Complete commit ledger

All 93 non-merge commits from the v0.2.0 tag through source baseline
`974d74cde2c2e38f931c1cfb74280dfc5966f680` are listed below. Pull-request
merges are represented by the linked PRs; intermediate merge commits are
omitted.
- [6aba0b2](https://github.com/samanshaiza004/alicorn/commit/6aba0b2bdbbc0a02147958a65679191103a8e0ed) — feat(ui): add lexical key scopes and actionable identity diagnostics
- [7980c0d](https://github.com/samanshaiza004/alicorn/commit/7980c0d27fec6ff2aff53e4641b2d90137e5303a) — feat(ui): bridge native lifecycle and scoped virtual lists
- [1d20f30](https://github.com/samanshaiza004/alicorn/commit/1d20f308643d9a2900d0c26a90137b4d8e5850d7) — feat(ui): prototype theme metrics and typed sizing
- [b78d834](https://github.com/samanshaiza004/alicorn/commit/b78d834d698b1b30507523f823317e9972315f17) — feat(ui): prototype definite percentage widths
- [0792ecd](https://github.com/samanshaiza004/alicorn/commit/0792ecda71a5d21013fe90d9bbe658f6fbb1a65e) — feat(ui): support percentage sized panels
- [835b832](https://github.com/samanshaiza004/alicorn/commit/835b8322b128ae4b84090206b96fd224aea7549b) — docs(ui): show percentage overflow with sibling gap
- [046c9cd](https://github.com/samanshaiza004/alicorn/commit/046c9cd2c55f5750dc075b8c1893d129be930cb3) — feat(ui): expose virtual list focusability
- [0f842c7](https://github.com/samanshaiza004/alicorn/commit/0f842c73ed297a6594c0d7389403b6260953b8da) — feat(ui): expose text buffer update helper
- [829e463](https://github.com/samanshaiza004/alicorn/commit/829e463b16fbb8d8a73bc9f186c9f2afaf1696c3) — feat(native): add opt-in persistent lifecycle breadcrumbs
- [006871f](https://github.com/samanshaiza004/alicorn/commit/006871f3f3e7347dc745b964c410dc027ddaffd4) — docs(layout): propose issue 109 completion with app evidence gates
- [21a91a9](https://github.com/samanshaiza004/alicorn/commit/21a91a99569c080abeed85107f51eac7f7063b64) — fix(ui): let typed panel sizing override helper defaults
- [075e517](https://github.com/samanshaiza004/alicorn/commit/075e5176821d2a04e9791eb76107b0c16d2e8981) — fix(layout): retain percentages through cached regions
- [974baf8](https://github.com/samanshaiza004/alicorn/commit/974baf86dffa3b9732fa4a6ee45fb1e97c33a8af) — feat(tabs): unify connected tab silhouettes
- [6d1cdae](https://github.com/samanshaiza004/alicorn/commit/6d1cdaecca09d18c3aa1221d71580b34b8faf1bc) — docs: record issue 109 dogfood results
- [29c5f6b](https://github.com/samanshaiza004/alicorn/commit/29c5f6baeaa93926b533f5cb48a97fca4a5e36db) — docs: record issue 109 sizing dogfood evidence
- [01d9253](https://github.com/samanshaiza004/alicorn/commit/01d925303d8198e6969b64dceeb774261134a2b1) — docs: close issue 109 research decision
- [bd0dd59](https://github.com/samanshaiza004/alicorn/commit/bd0dd594609599a81aa2662759522770d71339d2) — Move AccessKit Odin binding to standalone dependency
- [f49562c](https://github.com/samanshaiza004/alicorn/commit/f49562c442e0140ebdf996d993b510b0a511d089) — feat(motion): add analytic residual response math
- [4c2873f](https://github.com/samanshaiza004/alicorn/commit/4c2873f2b7c29bc58b3f8068b1a8624afe55d78f) — feat(motion): add generation-safe retained targets
- [78295ff](https://github.com/samanshaiza004/alicorn/commit/78295ffe8348d0d63744c20a4330ac9df3fb398f) — fix(motion): isolate runtime handles and release owners
- [84edd5e](https://github.com/samanshaiza004/alicorn/commit/84edd5e3aae071176e115eaf96e11605ea503232) — feat(motion): schedule retained presentation per window
- [7ed32c2](https://github.com/samanshaiza004/alicorn/commit/7ed32c2c98303677e618fb9797a145756c59816b) — test(motion): clarify bounded window fallback
- [9690333](https://github.com/samanshaiza004/alicorn/commit/9690333ea5dbe335737d59a1c0bfb331edd3ee44) — feat(motion): add intent-based authoring and reduced motion
- [82e415d](https://github.com/samanshaiza004/alicorn/commit/82e415d39d1b265024bc366c2df9563a06e70241) — feat(motion): add causal diagnostics and replay
- [e93ac0d](https://github.com/samanshaiza004/alicorn/commit/e93ac0d58ed3ccfbc4617691a8c3bc9b0073279a) — fix(motion): keep inspector velocity sample-coherent
- [92ad5dd](https://github.com/samanshaiza004/alicorn/commit/92ad5dd1e4df471919ec86142d106cfb0f477ebb) — docs(validation): record motion diagnostics overhead
- [d9e3c88](https://github.com/samanshaiza004/alicorn/commit/d9e3c8827c0375ec84c1aa7ae3871c5677fb354c) — docs(validation): note hosted CI status limitation
- [7b637a5](https://github.com/samanshaiza004/alicorn/commit/7b637a5eeb2d0bb8317ccf8e7a64835d6a97417c) — feat(native): add OS file drag service
- [772ac45](https://github.com/samanshaiza004/alicorn/commit/772ac4546ef81d3282969b993e67cc07dd0c390d) — test(motion): cover native interrupted settling
- [01b6b34](https://github.com/samanshaiza004/alicorn/commit/01b6b34ded7a41297eac637f9c1b5b2fb3c517e8) — docs(validation): record Windows motion smoke
- [719029f](https://github.com/samanshaiza004/alicorn/commit/719029f5f9d171879d38475a991ab9e6f09a90d6) — docs(validation): confirm motion CI results
- [5f7913b](https://github.com/samanshaiza004/alicorn/commit/5f7913b15f6ace26917d2b7322db63f16eb6393f) — fix(native): avoid tight SDL timeout retries on Windows
- [45c9f48](https://github.com/samanshaiza004/alicorn/commit/45c9f4846064725582906a8c9cbd71d2ba358e01) — docs(validation): record Windows wait-loop findings
- [cf3f0b4](https://github.com/samanshaiza004/alicorn/commit/cf3f0b4db60bf70b1ac1511c8c0d5871f7f2852f) — docs(validation): record Windows motion lifecycle
- [4e6ac10](https://github.com/samanshaiza004/alicorn/commit/4e6ac10d51e3746b3e84cae30d95a5c71f70666e) — fix(native): suspend motion for minimized Win32 windows
- [ccc9a66](https://github.com/samanshaiza004/alicorn/commit/ccc9a66d95580cae94635d3da7e18b7d17523fa8) — docs(validation): record active motion restore on Windows
- [c01c149](https://github.com/samanshaiza004/alicorn/commit/c01c149070616fa292c131a5f2295d9035ac5d4e) — test(native): validate secondary-window motion lifecycle
- [06e93ea](https://github.com/samanshaiza004/alicorn/commit/06e93ea30c10e175586768bc4ed8523e4201def4) — docs(validation): record secondary window motion results
- [7f697c5](https://github.com/samanshaiza004/alicorn/commit/7f697c5d4761eebfc439da7bbf5f0bc3a1dcdcfb) — fix(native): advance motion during Windows window moves
- [d0595a7](https://github.com/samanshaiza004/alicorn/commit/d0595a7594d73b90002dab7f8797fc36d043625e) — docs(validation): add Windows move-loop acceptance
- [35d3953](https://github.com/samanshaiza004/alicorn/commit/35d395327eceeb6f1fd22c92e8dc66547df02cba) — fix(native): stop move timer at motion settlement
- [08ff726](https://github.com/samanshaiza004/alicorn/commit/08ff726db59bbd0ece247fb2e326aa994a3ecdcd) — docs(validation): record move timer settlement behavior
- [1a1cff7](https://github.com/samanshaiza004/alicorn/commit/1a1cff797c88d0e0cf52eea63834a635d71666ad) — fix(native): service motion in all windows during move loop
- [b257f4f](https://github.com/samanshaiza004/alicorn/commit/b257f4fd714e07858f7260fefbbddd7b16cde3c4) — docs(validation): record dual-window move observation
- [1e207dd](https://github.com/samanshaiza004/alicorn/commit/1e207dd3f533bca79fa099f3dd90b244967e8426) — feat(tabs): expose motion indicator owners
- [54aec2c](https://github.com/samanshaiza004/alicorn/commit/54aec2cf22e1fccf8de2d63cec347b1f57aa02ad) — feat(motion): complete causal inspector replay gaps
- [571db7b](https://github.com/samanshaiza004/alicorn/commit/571db7b3d306eab4cd7753f37324c8271b4e91da) — docs(motion): record issue 144 failure-path audit
- [403e775](https://github.com/samanshaiza004/alicorn/commit/403e7751a0543c43efd3bac0f1ab5e4a932203c6) — test(runtime): add seeded invalidation coherence oracle
- [06daa41](https://github.com/samanshaiza004/alicorn/commit/06daa41350472aba20bd68c6d3cb51e8e30592fa) — feat(runtime): add browser-style live tab reorder previews
- [1fd3779](https://github.com/samanshaiza004/alicorn/commit/1fd3779907b845ff03287e0b7e10418fe3ccedc2) — fix(motion): move local clips with animated subtrees
- [0349be5](https://github.com/samanshaiza004/alicorn/commit/0349be5c0127a1e65d07ff515d8b796f1b0d72e4) — feat: support content-owned scroll focus visuals
- [5930abb](https://github.com/samanshaiza004/alicorn/commit/5930abbe3a4d813ce4fdceccc9882f44b31287a5) — fix(text): fill editor row selection backgrounds
- [1fde82b](https://github.com/samanshaiza004/alicorn/commit/1fde82b324be957ee685a5b7b3ce0fffef19bf3b) — build: adopt Odin dev-2026-11
- [fe8967f](https://github.com/samanshaiza004/alicorn/commit/fe8967f08fed8b29e7cd27d5989f52b7a85f405c) — fix(build): correct Odin macOS archive checksum
- [dfed741](https://github.com/samanshaiza004/alicorn/commit/dfed7411732b704bcfb849b64c6c1f2a449ffff3) — research: prototype bounded retained effects
- [a031daa](https://github.com/samanshaiza004/alicorn/commit/a031daaa3fa35dc269412ef69fd0972111d205da) — feat: dogfood retained effects in application host
- [067ff0c](https://github.com/samanshaiza004/alicorn/commit/067ff0c73551821474c30fc12d0eea2dea4a3009) — perf: defer layout invalidation trace formatting
- [4375e64](https://github.com/samanshaiza004/alicorn/commit/4375e64642570d93c180244fb6c6f665bf8e679f) — fix(gpu): replace sparse backdrop blur with Gaussian
- [736277f](https://github.com/samanshaiza004/alicorn/commit/736277f899b7777d0cf907a1b7c962370d7217b0) — perf: complete Issue #157 construction attribution
- [bafe2fa](https://github.com/samanshaiza004/alicorn/commit/bafe2fa6db6b49c404538d63756b32590566d89a) — docs: record v0.2.1 Windows performance benchmarks
- [c6eb8fe](https://github.com/samanshaiza004/alicorn/commit/c6eb8fe6fd0c6229cafb2f2d2592876ca786a6cc) — docs: record matched Windows Scratchpad benchmarks
- [a2f1be0](https://github.com/samanshaiza004/alicorn/commit/a2f1be071d3856a7c356025f98cc415a6c09c600) — test(renderer): add bounded CPU paint reference for #90
- [7cc8b3b](https://github.com/samanshaiza004/alicorn/commit/7cc8b3b4b84b2c0bac42fb26f729c6293a13e23d) — feat: promote retained Gaussian backdrop effects
- [6a5a104](https://github.com/samanshaiza004/alicorn/commit/6a5a104001dd92b7a7274a8d3b891d202ffcf78e) — style: refine tab close affordance
- [072aaf5](https://github.com/samanshaiza004/alicorn/commit/072aaf5a29e97f5dad6296dff84835f9f707fcbf) — style: refine tab close affordance
- [44a7b84](https://github.com/samanshaiza004/alicorn/commit/44a7b84d3c87a687e718162e7235412782e97c8e) — docs(release): prepare Alicorn v0.2.1
- [eef2468](https://github.com/samanshaiza004/alicorn/commit/eef2468e3faba11a50442fa28a9cbae4dcca10b9) — Remove scroll momentum change from effects PR
- [27056f4](https://github.com/samanshaiza004/alicorn/commit/27056f451af0154c838115aa577aa0c6e5c7dd56) — fix(test): reject backdrop effects in CPU reference
- [74b4f34](https://github.com/samanshaiza004/alicorn/commit/74b4f349ca6be6cef629fab40a0b662c287da19d) — style: remove trailing blank line from effects cache
- [52a9fa9](https://github.com/samanshaiza004/alicorn/commit/52a9fa9a1ad3216eb862d1c1ee31d825adfbf472) — refactor: consolidate duplicate implementations
- [291d1f6](https://github.com/samanshaiza004/alicorn/commit/291d1f68dda2a3a8e92d94af5cf22fa907850b96) — fix(effects): invalidate cached backdrop for GPU surface updates
- [9d3e015](https://github.com/samanshaiza004/alicorn/commit/9d3e0159d6d0339056855b7a4977b4494e80545d) — fix: close native callback and text lifetime gaps
- [328b8d4](https://github.com/samanshaiza004/alicorn/commit/328b8d463d29b97547915a7229333054e1cb44c4) — feat: add headless application test harness
- [29bf6ac](https://github.com/samanshaiza004/alicorn/commit/29bf6acceb4a9955b3f26e4041736d70557c7f8e) — fix: preserve headless test interaction reports
- [e75d4f2](https://github.com/samanshaiza004/alicorn/commit/e75d4f2c38b41f6897eae0b4fbd94d20faffe587) — feat(testui): support full application build callbacks
- [a941240](https://github.com/samanshaiza004/alicorn/commit/a94124062a4c917cd23b5d24acd931dd15dc08ab) — feat(testui): add bounded semantic replay logs
- [9c0931c](https://github.com/samanshaiza004/alicorn/commit/9c0931c405f38e52dee5aca482330996bc9ae29f) — chore: normalize issue 165 follow-up file endings
- [755c1fa](https://github.com/samanshaiza004/alicorn/commit/755c1fa32f4388e2559d59059a282f59effe75a3) — feat: add experimental live color preview
- [d23c20d](https://github.com/samanshaiza004/alicorn/commit/d23c20dc2bd39d2a1d5ee14c295cf6bca6c6af6f) — fix: build live theme gallery with current Odin
- [80c037e](https://github.com/samanshaiza004/alicorn/commit/80c037e2f6e8a72fe1f6ca93aa55bd2d01ba6ede) — feat: add opt-in live theme editing prototype
- [c359610](https://github.com/samanshaiza004/alicorn/commit/c3596108d1003cb24a242ef3d02995ab5d26df21) — fix: validate live theme on pinned Odin
- [de5f45d](https://github.com/samanshaiza004/alicorn/commit/de5f45ddfad10a76ffec2ecce9ff589d07ffa786) — docs: record Windows live theme validation
- [ae43c83](https://github.com/samanshaiza004/alicorn/commit/ae43c830d2e0f86de28ac27ef2d7968302570654) — docs: record interactive live theme validation
- [0fc31ca](https://github.com/samanshaiza004/alicorn/commit/0fc31ca75c0c666a9be4d766fd91a96acbc14c26) — docs: record Scratchpad live theme validation
- [b6b670a](https://github.com/samanshaiza004/alicorn/commit/b6b670a739b63ee9853daa6af093928e331b6015) — docs: propose timed visual state transitions
- [d6f8245](https://github.com/samanshaiza004/alicorn/commit/d6f824592b57bd960b7fc091641b8a75c42f5d6e) — fix(mac): restore trackpad scroll momentum
- [8d9bf17](https://github.com/samanshaiza004/alicorn/commit/8d9bf17fe2fed5b0b55dac97bdaea1475b0a81e7) — Add retained Button hover fill transitions
- [0c8b44b](https://github.com/samanshaiza004/alicorn/commit/0c8b44bc0365803ebb2ccc464a64633ff0dcfe73) — feat: add magnetic horizontal tab dragging
- [ee2ca73](https://github.com/samanshaiza004/alicorn/commit/ee2ca732b9b18b408f3be856369cb9e7893d2599) — fix: refresh motion time before retained paint
- [5e31467](https://github.com/samanshaiza004/alicorn/commit/5e31467d961c22c25c0437df44a001f6a0f0f7b1) — fix(drag): preserve free subtree preview movement
- [38205de](https://github.com/samanshaiza004/alicorn/commit/38205de02fdd2add4b1de02bf9b463bfad9a1080) — fix: bound magnetic tab dragging to strip
- [4339592](https://github.com/samanshaiza004/alicorn/commit/4339592865cd05116d4d1c8aa119ce0c3bb5957e) — feat: add bounded font face registry
- [974d74c](https://github.com/samanshaiza004/alicorn/commit/974d74cde2c2e38f931c1cfb74280dfc5966f680) — fix: use supported Odin image pixel representation


---

## Alicorn v0.2.0

Alicorn is an experimental native GUI runtime for Odin. Applications describe
interfaces with ordinary Odin code; Alicorn retains identity, interaction,
layout, text, semantics, and rendering products between updates. v0.2.0 keeps
that model and adds a simpler authoring surface, more capable layout and
controls, native accessibility on Windows and macOS, and reusable native-app
packaging tools.

This changelog summarizes the changes from [v0.1.0 to v0.2.0](https://github.com/Carnival-Science/Alicorn/compare/v0.1.0...v0.2.0).
It groups related fixes and features instead of repeating merge commits.

### Highlights

- **Direct to write, retained to run.** The new `alicorn:ui` package lets
  applications write controls and interactions procedurally while preserving
  ordinary Odin application state and the retained runtime underneath.
- **A broader native application surface.** Alicorn now has composite tabs,
  adaptive and elastic layout, richer text editing, secondary windows, and
  integrated titlebar/menu options.
- **Accessible GPU-rendered controls.** Windows UI Automation and macOS
  Accessibility receive semantic controls and text interaction through
  AccessKit; the controls remain Alicorn-rendered rather than native text
  widgets.
- **Measured retained work.** The runtime continues to avoid work on idle and
  preserve localized updates. The final Windows benchmark refresh is recorded
  in the [performance report](docs/benchmarks/performance-final-windows-2026-10-28.md).

### Changelog

#### Added

- Added `alicorn:ui`, a concise procedural API for ordinary application
  composition, controlled text fields, pointer-bound checkboxes and sliders,
  icon controls, automatic informational-text semantics, interaction results,
  and common layout helpers. The form example imports only this package;
  repeated data retains stable explicit-key support. The focused form lesson
  uses bare widget calls, with icon examples in a separate Control Gallery.
- Added a composite `Tab_Bar` with selected and dirty states, an integrated
  close action, hover and pressed treatment, shrink-to-fit and overflow
  behavior, active-tab visibility, reorder feedback, and keyboard navigation.
- Added Checkbox and Slider recipes, accessible Select and notice controls,
  delayed tooltips, and opt-in analytic raised/recessed materials and button
  relief.
- Added adaptive regions; elastic Row/Column allocation; bounded retained
  Grid layout; content-sized and fit-content sizing; retained leaf measurement;
  and typed measurement dependencies with inspector explanations.
- Added scoped theme, density, text-scale, and accessibility-appearance
  environments. Added a typed design-token/theme compiler, static Odin theme
  generation, component recipes, retained computed styles, and composable
  visual parts.
- Added renderer-neutral paint commands so component composition and style
  output are separate from native GPU drawing.
- Added secondary native windows on Windows and macOS, durable UI restoration
  hooks, and integrated client-area menus/titlebar controls on Windows. Added
  integrated titlebar tabs on Windows and macOS.
- Added native accessibility appearance detection for increased contrast,
  reduced motion, reduced transparency, and color differentiation where the
  platform reports support. Added Windows system text-scale import.
- Added the bounded semantic accessibility core and an experimental AccessKit
  bridge for Windows UI Automation and macOS Accessibility. The bridge covers
  common controls, tabs, static text, text runs, selection, editing actions,
  keyboard focus, modal boundaries, and bounded virtual collections.
- Extracted a reusable Odin AccessKit package with typed nodes/actions,
  explicit ownership-transfer APIs, platform adapters, and an ABI contract
  probe against AccessKit C 0.23.1.
- Added asynchronous image decoding with runtime-owned adoption, corrected SDR
  image color handling, and added compiled Reicon mask atlases with
  cross-platform generation/reproducibility checks.
- Added Linux per-glyph font fallback through Fontconfig and native acceptance
  tooling for a documented NixOS/Mango environment.
- Expanded diagnostics with nonmodal visual inspection, mutation invalidation
  causes, typed measurement traces, package provenance, and more focused native
  fixtures and regression checks.
- Added native application packaging and dependency-audit tools. These can
  build Windows applications with static SDL linkage and construct/audit
  macOS `.app` bundles.

#### Changed and improved

- Text fields now expose controlled value APIs and interaction state, with
  content geometry and typography, caret/selection support, clipboard
  integration, IME composition, and shared pointer/text-interaction logic.
- Text measurement and layout now track relevant metric dependencies so density,
  text scale, and content-size changes invalidate the affected measurements
  without treating every style change as a full layout change.
- Tab close visibility and dirty markers share a stable trailing slot; hover
  work is scoped to the tab subtree so close-state changes do not reflow the
  bar or traverse unrelated UI.
- Image decoding and runtime adoption have separate ownership/lifecycle paths;
  native diagnostics preserve pixel channel order and SDR color encoding.
- Windows and macOS build/package scripts now report resolved toolchain and
  architecture details, verify native dependency assumptions, and provide
  clearer failure output.
- Moved the interactive macOS package-launch acceptance app and result protocol
  out of `01_hello` into a dedicated fixture, keeping the starter focused on
  ordinary application state and controls.

#### Fixed

- **Windows native chrome and menus:** corrected caption button alignment,
  full-edge close hover and hit testing, hover contrast, popup-cancel state,
  F10 DevTools handling, and redraw wakeups. Kept editor hit-testing separate
  from native frame areas and preserved the window position when pointer
  tracking begins.
- **macOS input and titlebars:** preserved pointer-button identity through
  release, mapped Control-click to context-click, corrected fullscreen/titlebar
  geometry and lifecycle, and kept shortcut key storage alive for native
  callbacks.
- **Multiple windows and text input:** fixed Darwin shared-host inclusion,
  cross-window text-input state/diagnostics, secondary-input backpressure, and
  region identity handling. Added regression coverage for secondary-window
  interaction and close/reopen behavior.
- **Accessibility contracts:** aligned tab collection positions with the
  platform's zero-based set indexing; preserved the first item's position;
  unified action payloads across platforms; corrected Windows AccessKit hash
  setup; and enforced modal/disabled action eligibility for semantic requests.
- **System appearance:** corrected Windows reduced-transparency detection and
  WinRT activation, and made native preference changes update the inherited
  appearance input without overriding application-scoped values.
- **Text and layout correctness:** preserved text-change ownership without a
  runtime, guarded nested adaptive presentation changes, corrected RTL Grid
  end alignment, retained fit-content cross sizing, and fixed split-drag event
  routing and diagnostics.
- **Rendering and assets:** preserved SDR color encoding and diagnostic
  swapchain channel order, validated source-over blending, normalized shader
  hashes across platforms, checked generated icon pixels, and removed an unused
  icon stroke-width API.
- **Packaging:** corrected static SDL link requirements and Windows CRT
  alignment, validated macOS binary architecture and desktop launch, and fixed
  Windows/macOS packaging probes and workflow toolchain selection.
- Closed additional runtime correctness findings in retained layout, input,
  styles, semantics, images, and lifecycle paths; the related checks are part
  of the Windows/macOS foundation and native-packaging workflows.

#### Performance and validation

- Removed redundant semantic-focus node visits when no realized semantic focus
  exists, and skipped virtual-collection pruning scans when no collection was
  touched. The relevant counters and regression tests verify the bounded work.
- Preserved idle behavior: the 10,000-node retained-work fixture completed
  10,000 idle frames with zero allocations or reconciliation/layout/paint/
  composition work and zero GPU submissions.
- In the final matched Windows `-o:speed` rerun, all five retained-work median
  timings were lower than the October 27 post-merge medians. The largest
  reductions were 13.7% for a 10,000-node root invalidation with one changed
  value, 11.9% for reuse of a retained 10,000-node subtree, and 5.1% for a
  changed 100-node region. The one-million-item virtual-list result was
  effectively unchanged. These are same-machine, three-process observations;
  the runtime source did not change between captures, so they are not attributed
  to a new optimization. Text and material timings remain within overlapping
  ranges. See the [full methodology, ranges, and raw capture](docs/benchmarks/performance-final-windows-2026-10-28.md).
- The earlier release-candidate workflows passed Windows foundation, macOS
  foundation, native packaging, and icon reproducibility checks on implementation
  commit `e00b966`: [Windows foundation](https://github.com/samanshaiza004/alicorn/actions/runs/40631856576),
  [macOS foundation](https://github.com/samanshaiza004/alicorn/actions/runs/40631856709),
  [native packaging](https://github.com/samanshaiza004/alicorn/actions/runs/40631856629),
  and [icon reproducibility](https://github.com/samanshaiza004/alicorn/actions/runs/40631856602).
  The later authoring-experience follow-up is covered by the Windows `tools/check.ps1`
  run and the hosted workflows for its exact commit; do not treat the earlier
  candidate runs as validation for this follow-up. The physical acceptance
  details are in the [candidate validation record](docs/validation/issue-103-final.md).

### Dependencies and platform baseline

- Native host and release packaging pin **SDL 3.4.18**.
- Text shaping, segmentation, line breaking, and rasterization use vendored
  **Runa v1.5.3**.
- Windows/macOS accessibility uses **AccessKit C 0.23.1**, with a reusable
  Odin binding in this repository.
- The tested Odin compiler is **`dev-2026-09-nightly:a2fb372`**.
- Linux glyph fallback uses the system **Fontconfig** facilities. Linux native
  support has only a conditional NixOS/Mango validation record and has no
  AccessKit adapter.

### Tested platforms

Physical validation is recorded for **Windows 10 22H2 x64 with Direct3D 12**
and **macOS 27.0 on Apple M1 with Metal**. The final acceptance matrix records
foreground input, IME, mixed-DPI movement, lifecycle, appearance changes, and
real screen-reader checks, including modal boundaries and virtualized content.
Some per-session reader/IME versions, display scales, and action traces were
not supplied; see the [acceptance matrix](docs/validation/issue-103-final.md)
for the exact evidence boundaries. This is focused validation, not a claim of
support for every OS version, device, GPU driver, or assistive technology.

### Experimental status and known limitations

- Alicorn remains **experimental and API-unstable**; this release does not
  promise production readiness or long-term API compatibility.
- Accessibility is not comprehensive WCAG or platform conformance. Linux has
  no screen-reader adapter, and some less common widgets/context menus may have
  incomplete semantics.
- The blend readback suite covers offscreen RGBA8 targets; it does not validate
  every native swapchain format or display color-management path.
- macOS packages are locally ad-hoc signed, not Developer ID signed or
  notarized. Signing, notarization, installers, updates, and distribution are
  the application's release responsibility.
- No process-memory high-water/leak comparison or representative Scratchpad
  stress benchmark was completed for this candidate. Headless timings do not
  measure GPU residency or native startup/interactive latency.

### Release artifacts

v0.2.0 is a **source/toolkit release**. It does not include prebuilt example
applications. Follow [Getting Started](docs/getting-started.md) to build the
examples, and the [packaging guide](docs/packaging.md) to package an application.

---

## Alicorn v0.1.0

Alicorn is an experimental native GUI runtime for Odin. This first release
provides a small retained UI runtime and an SDL3/SDL_GPU native host, with
application state kept in ordinary Odin code.

### What’s included

- Procedural UI descriptions with retained identity, layout, focus, and
  interaction state.
- Common controls and text input, plus native-host keyboard, pointer, window,
  and menu integration.
- Keyed virtual lists, retained regions, and bounded custom GPU surfaces for
  larger collections and visualization workloads.
- An opt-in visual inspector for the retained tree, focus, runtime work, and
  recent causes; the host also provides a runtime HUD and diagnostic captures.
- A five-step example progression from a native window and controls through
  asynchronous virtual lists, custom surfaces, and the inspector.

Start with [Getting Started](docs/getting-started.md), then see the
[application guide](docs/guide.md), [API reference](docs/reference.md),
[examples](examples/README.md), and [native diagnostics guide](docs/development.md#native-diagnostics).

### Platform validation

The native path has been exercised on Windows and macOS. Checked-in validation
records include Windows 10 22H2 and macOS 27.0 on Apple silicon. Linux has a
conditional validation record for one NixOS 26.11/Mango 0.16.2 machine; it is
not broad Linux support or certification across OS versions, hardware, or GPU
drivers. See the [Linux validation record](docs/validation/linux-nixos-mangowc-2026-10-23.md).

### Experimental status and limitations

This release is **not production-ready**. Alicorn is experimental, its public
API is not frozen and may change, and the available widget set is intentionally
small. v0.1.0 does not promise a full-featured toolkit or long-term production
API stability.

Keyboard focus and operation, semantic focus identities, and native text-input
composition are supported. They are not a platform accessibility bridge:
Alicorn does not expose its GPU-rendered controls as Windows UI Automation or
macOS Accessibility/NSAccessibility elements, so screen readers cannot inspect
or operate that control tree.

The native starter scripts are development workflows, not a general app
packager. Windows development currently stages SDL3 beside the executable;
macOS development links the installed SDL3 library. v0.1.0 does not provide a
first-party self-contained app bundle, installer, signing, or notarization
pipeline. Those deployment responsibilities remain with each application for
now; reusable SDL/runtime packaging belongs with Alicorn's native-host tools,
not Caliber's frontend-neutral ABI layer.

### Performance evidence

The published measurements are author-run, workload-specific observations,
not cross-framework comparisons or general performance guarantees. They cover
focused text-layout workloads and retained-work tests on Windows and macOS,
plus bounded native-host samples. See the [performance evidence index](docs/performance.md)
for methodology, platform reports, raw captures, and limitations.
