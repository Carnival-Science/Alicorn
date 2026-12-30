# Issue #248: ordered composable visual effects

Research started November 27, 2026. The latest retained-paint integration is a research-branch prototype, not a shipping recommendation or a stable API. The current issue asks whether a surface can retain ordered effects without making flat scenes pay for unused effects or giving every widget a custom material implementation. [Alicorn #248](https://github.com/Carnival-Science/Alicorn/issues/248)

**Update, December 30:** canvas gradients, glows and panel shadows are public and
experimental; see the [last section](#reopened-december-30-2026-consumer-gate-in-punks).

## Current finding — status snapshot, 2026-11-29

The retained-paint foundation for bounded inset fills and layered strokes was
merged to `master` in PR #254 at `b17e25c`. It uses a bounded issue-specific
sidecar on real retained owners and preserves the `Node` and
`Paint_Command` size budgets. It does not establish a general effect-stack
API.

The remaining #248 work is capability acceptance, not an open-ended expansion
of the rendering model:

| Capability | Current evidence | Remaining gate |
| --- | --- | --- |
| Sparse retained fills/strokes | Merged; hosted cross-renderer pixel parity and locality evidence recorded below. | Consumer adoption and accessibility review before public extraction. |
| Multi-stop linear gradients | Metal and native WebGPU have executed shader readbacks; native Vulkan close-stop coordinate behavior is explained and ordinary parity is exact. | SDL_GPU DXIL/SPIR-V, browser composition/device-loss issues, and physical performance. |
| Radial gradients | Full-interior analytic oracle passed on hosted Metal and ANGLE; native WebGPU Vulkan sample passed. | Broader browser issues, SDL_GPU DXIL/SPIR-V, DPI and performance. |
| Independent shadows | Hosted SDL_GPU Metal and WebGPU D3D12/Metal shader/reference readbacks passed; CPU preparation and upload reduction measured on a hosted virtual Metal adapter. | SDL_GPU Vulkan/DXIL/SPIR-V, browser execution, physical/integrated GPU cost, and AliKit/Punks adoption. |
| Public effects API | NO-GO for now. | Demonstrate authoring value, consumer use, and accessibility appearance first. |

The shadow result is not a physical-GPU benchmark, and the D3D12 SDL_GPU
validation used its CPU reference fallback rather than the shadow shader.
There is no current justification for more shadow algorithms, masks, blur, or
new effect categories. The remaining work is backend acceptance, matched
physical-device measurement, and real consumer use; close #248 after the
capability matrix and consumer review are complete.

## Existing paint and effect facilities

| Facility | Current contract | What it does not establish |
| --- | --- | --- |
| Surface paint | `Surface_Paint` holds one fill, one stroke, one shape, one `Material_ID`, and optical-height metadata. `Paint_Command` dispatches one payload at a time. | No ordered list of fills, strokes, highlights, or other effects on one surface. |
| Shape and stroke | Rectangles, rounded rectangles (including per-corner radii), circles, arcs, and other existing geometry are available. A stroke has one color and width, with centered/inside/outside placement. | Layered strokes or independently ordered inset/outset treatments. |
| Gradient | The master baseline supports one static two-stop linear gradient. Separate #248 research branches now contain private multi-stop linear and radial shader prototypes. | Those branch prototypes are not a stable public API; SDL_GPU DXIL/SPIR-V and remaining browser acceptance are still open. |
| Material | `MATERIAL_FLAT` is the zero-cost material path. The current analytic material supplies bevel width/strength and inner/outer shadow parameters; registration stores immutable setup-time values. High Contrast strengthens relief, and Reduce Transparency removes the material's translucent outer shadow. | Arbitrary ordered material layers or proof that a more expensive shadow path improves either consumer. |
| Backdrop | A semantic surface can request bounded Gaussian backdrop blur with a direct-render fallback. The native compositor currently handles one effect boundary per frame; a second boundary causes it to keep ordinary paint. WebGPU has a separate retained backdrop renderer. | General surface-local effect composition or nested/ordered boundaries. |

These boundaries are visible in the [paint payload and surface records](https://github.com/Carnival-Science/Alicorn/blob/b30accd/runtime/paint_types.odin#L10-L90), [shape kinds](https://github.com/Carnival-Science/Alicorn/blob/b30accd/runtime/paint_types.odin#L119-L183), [single stroke and gradient fields](https://github.com/Carnival-Science/Alicorn/blob/b30accd/runtime/paint_types.odin#L302-L356), [`Semantic_Surface_Style` and `surface_begin`](https://github.com/Carnival-Science/Alicorn/blob/b30accd/runtime/style_surface.odin#L18-L62), and the [material definition and flat path](https://github.com/Carnival-Science/Alicorn/blob/b30accd/runtime/material.odin#L3-L55). The [native compositor](https://github.com/Carnival-Science/Alicorn/blob/b30accd/native/sdl_gpu/effects_compositor.odin#L68-L111) explicitly declines a frame with a second effects boundary. The [WebGPU renderer](https://github.com/Carnival-Science/Alicorn/blob/b30accd/renderer/webgpu/backdrop_effects.odin#L29-L57) is specifically a backdrop-effect cache, not an effect-stack renderer.

`Lighting_Group_Paint` and its compositor are experimental work associated with [#105](https://github.com/Carnival-Science/Alicorn/blob/b30accd/docs/research/issue-105-lighting.md). That separate path is not evidence for a general stack, and this research does not extend or revive its lighting model. Existing backdrop lifetime and GPU constraints are documented in the [#111 retained-effects study](../validation/issue-111-retained-effects.md).

## Two consumer candidates

### AliKit Menu popup

AliKit's current Menu popup uses one rounded semantic surface with one role fill and one border stroke; keyboard-active rows are children of its focusable semantic owner. This is a useful consumer because fill, highlight, and inset-stroke treatments can be changed while preserving menu behavior, row identity, and focus ownership. [Popup surface construction at AliKit `0afd8ac`](https://github.com/samanshaiza004/alicorn-kit/blob/0afd8ac6f7134ba5084287c9d479596999f35d98/menu/menu.odin#L596-L616).

### Punks Audition deck

Punks' Audition deck is a better current target than its volume slider: the deck combines a waveform, transport controls, and volume row inside one rounded surface, using the app's registered mounted analytic material and a border. The slider remains application behavior and is not being replaced. A richer deck treatment can be evaluated without changing transport, slider identity, or focus. [Deck construction at Punks `ee08a52`](https://github.com/samanshaiza004/punks/blob/ee08a5288836325f311c3f36c12bcc7c5c1734cd/punks-standalone/odin/library_view.odin#L669-L690) · [mounted material registration](https://github.com/samanshaiza004/punks/blob/029647312c2b0a90a4b19c12093ddf8cbbd99368/punks-standalone/odin/appearance.odin#L10-L22).

These are consumer candidates, not completed application restyles or native captures. The second target focuses the deck surface rather than inventing a track/thumb styling seam that the current slider API does not provide.

## Experiment sequence

### 1. Direct-composition baseline

Use ordinary Odin and current public surfaces/materials to build a visually matched treatment for both consumers. For each, record the source changes, retained nodes, emitted paint commands, surface geometry, layout/shaping work, CPU preparation, GPU passes, uploads, and persistent/peak memory. Check that flat controls retain the current path and that a local appearance change does not reshape text or relayout unrelated content. This shows whether direct composition is already simple and cheap enough.

Compare these concrete candidates before adding filtering:

1. A solid fill plus a second accent fill or highlight.
2. An outside/inside stroke combined with the existing border.
3. Existing analytic relief versus manually composed inset/outset surfaces.
4. A multi-stop linear gradient versus the current two-stop gradient.

Treat visual advantage as a requirement. A new representation that merely packages the same ordinary surfaces does not earn renderer complexity.

### 2. Benchmark-only ordered-stack prototype (historical stage)

The first prototype in `benchmarks/native_material/effect_stack.odin` used a fixed-capacity descriptor list with two kinds: inset fill and stroke. It lowered each descriptor to an ordinary surface command and established exact CPU mesh parity. That stage had no Runtime sidecar or retained-pipeline integration. The later research-branch integration below now reuses the same descriptor types. The [record-size tripwire](https://github.com/Carnival-Science/Alicorn/blob/b30accd/runtime/size_tripwire_test.odin#L7-L26) remains unchanged at 2,048-byte Nodes and 128-byte `Paint_Command`s.

The geometry benchmark repeats each target shape 256 times and measures CPU mesh preparation at 1×, 1.25×, 1.5×, and 2×. It compares manually composed commands with commands lowered from the stack descriptors. For each shape/scale, both paths emit three surface commands and identical vertices; rounded mesh size and upload bytes are identical. The current solid renderer batches adjacent surface commands, so the prototype adds no effect-specific render pass. The geometry timings still exclude descriptor lowering, layout, retained-node count, persistent memory, GPU execution, and presentation.

Descriptor lowering is measured separately after warm-up with 101 samples of 100 lowerings per sample. On this Apple Silicon host, both fixtures reported 100 ns p50, 110 ns p95/p99, zero context allocator operations, and zero persistent runtime allocations after warm-up. These small timings are near the clock-resolution floor and should be read as an allocation check and upper-bound indication, not as evidence of a meaningful speedup.

Representative optimized run on the current development Mac:

| Target | Scale | Direct mesh p50/p95 | Stack-lowered mesh p50/p95 | Vertices / vertex bytes | Mesh equality |
| --- | ---: | ---: | ---: | ---: | --- |
| AliKit Menu popup | 1× | 4.57 / 4.90 ms | 4.58 / 4.98 ms | 497,664 / 17,915,904 B | Exact |
| AliKit Menu popup | 2× | 4.54 / 4.82 ms | 4.54 / 4.91 ms | 497,664 / 17,915,904 B | Exact |
| Punks Audition deck | 1× | 6.97 / 7.22 ms | 6.99 / 7.41 ms | 774,144 / 27,869,184 B | Exact |
| Punks Audition deck | 2× | 6.95 / 7.14 ms | 6.96 / 7.09 ms | 774,144 / 27,869,184 B | Exact |

These are geometry-only throughput figures for the 256-surface fixture, not application-frame timings. The near-identical values are expected: both forms lower to the same command sequence, and no stack-specific lowering cost is included. This prototype demonstrates that a bounded ordered representation can reuse today's flat/analytic surface renderer, but it demonstrates no rendering performance advantage. It also does not yet quantify the node/layout work saved by retaining multiple layers under one surface owner.

### Stage-one decision

- **Inset fill + layered stroke research:** GO to the next consumer pilot. The representation preserves command order and existing CPU mesh output without a renderer pass, but its visual value and retained-work savings remain unproven.
- **Analytic relief replacement or extension:** HOLD. The Punks fixture includes the current material as its base; no visual comparison or integrated-GPU measurement establishes that extra layers improve on relief.
- **Multi-stop gradients, shadows, and backdrop composition:** HOLD. The current experiment does not justify their cost or settle their interpolation, bounds, accessibility, or compositor contracts.
- **Public stack API:** NO-GO at this stage. The geometry prototype only encodes the current command stream and provides no reduction in paint commands or GPU work.

## Retained-owner benchmark-only experiment (historical stage)

The benchmark-only follow-up compared the same rounded surface, two ordered decoration layers, and unchanged text child in two forms: direct positioned surface children and a harness-owned sparse sidecar keyed by the retained surface owner. It ran 1, 100, 1,000, and 3,000 surfaces and checked the expanded paint stream. That experiment motivated the retained-paint integration below; its memory totals include a harness-owned expanded-output buffer and are not the current comparison.

The exact output from the successful optimized run is preserved in [the raw benchmark capture](issue-248-retained-effects-macos-2026-11-27.txt). Scaling observations from that run:

| Surfaces | Direct nodes | Sparse-owner nodes | Direct persistent bytes | Sparse-owner persistent bytes |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 5 | 3 | 459,458 B | 464,772 B |
| 100 | 401 | 201 | 3,749,341 B | 2,639,717 B |
| 1,000 | 4,001 | 2,001 | 30,606,401 B | 20,455,889 B |
| 3,000 | 12,001 | 6,001 | 95,599,729 B | 59,395,489 B |

At one surface, the sparse entry costs 5,314 B more than the two decorative retained nodes it replaces. In this fixture, the saved runtime storage outweighs that entry by 100 surfaces.

Representative single-run operation observations at 3,000 surfaces:

| Measure | Direct positioned children | Private sparse owner | Notes |
| --- | ---: | ---: | --- |
| Initial live nodes | 12,001 | 6,001 | Two decorative nodes removed per owner; root and text children remain. |
| Initial runtime persistent requested bytes | 95,599,729 B | 59,395,489 B | Runtime accounting, not process RSS; includes the sparse cache on the sidecar path. |
| Initial build + output-ready time | 84.83 ms | 60.56 ms | Sidecar timing includes lowering and expansion to the same 12,001 surface commands. |
| Identical re-description | 13.55 ms | 7.57 ms | Zero layout, text shaping, or paint visits in both runtimes. |
| Change one layer color | 13.38 ms | 7.34 ms | Direct path visits one paint node; sidecar lowers one entry and hits 2,999. |
| Change one layer inset | 18.36 ms | 7.24 ms | Direct path revisits its decoration layout/paint nodes; sidecar lowers one entry and hits 2,999. |
| Remove one layer | 23.25 ms | 7.47 ms | Direct path retires one decoration node; sidecar retains owner identity. |
| Add one layer | 23.46 ms | 8.40 ms | Direct path creates one decoration node; sidecar lowers one entry. |
| Resize one owner | 26.53 ms | 14.37 ms | In a flow column this also moves 1,500 following surfaces. |

The observations support further research: the private representation cut the fixture's live node count in half, reduced runtime-accounted persistent storage by about 38%, and produced equivalent expanded paint commands. It did not reduce the total number of output surface commands. The timing rows are one invocation each rather than distributions; use them as a directional baseline, not published comparative performance claims.

The resize case exposes a limitation in this prototype. Since the middle owner's height change moves the following 1,500 items, the sidecar's current key comparison treats their new absolute bounds as a reason to lower 1,500 entries again. A production design would need to separate owner-relative effect geometry from the owner's current bounds and translation. The sparse cache also stores per-owner command data; its memory is included above rather than treated as free.

The runtime's paint-visit and finalization counters do not see sidecar display-list expansion. The reported elapsed time does include that expansion, and output parity is checked, but there is no renderer/GPU readback. This is a benchmark model of retained ownership, not an Alicorn implementation or a complete renderer comparison.

### Consumer dogfood

The AliKit Menu now uses a positioned accent highlight in the popup's top padding. The Punks Audition deck uses a positioned accent rim in its panel's top padding. Both use existing surface and positioned-child APIs; both preserve the existing menu/deck owners and put no decorative node into flow layout. Regression assertions cover menu highlight identity/placement and Punks deck-child geometry and identity across its existing loading, seeking, resize, and text-scale scenarios.

These are code-level dogfoods, not validated native visual captures. AliKit's Menu check and Punks' Odin build/tests could not run in this environment: the pinned `accesskit:accesskit` checkout is absent, and Punks' Alicorn/Caliber submodules could not be cloned because `github.com` did not resolve. No native readback, physical DPI capture, or GPU cost was collected.

### Follow-up: positioned fill width and benchmark parity

The first visual review reproduced a real sizing-contract gap. A positioned child is measured at its authored/intrinsic size; `width=-1` is not a request to stretch it across its owner. Added the opt-in `Positioned_Width_Mode.Fill_Available` for positioned children and `ui.positioned_text`. It measures from the placement x offset to the owner's current content-box trailing edge, respects child min/max width, participates in retained layout invalidation, and leaves the existing `.Authored` default unchanged. The option uses the existing placement tag byte; the retained `Node` remains 2,032 bytes. The runtime regression verifies paint bounds and same-identity resize from a 200-unit owner to a 240-unit owner.

AliKit now opts its popup accent into fill mode, makes separator strokes grow across their row, sizes the stock trigger to its label when placed in a normal row, and resolves the default checkmark to the theme's text role. Its fractional-scale test checks the accent and separators against actual popup content bounds, trigger width, checkmark contrast, and stable accent identity. Punks opts the audition rim into the same fill mode; its existing width assertion now passes across the resize/loading scenarios.

The retained-owner benchmark now compares the entire ordered paint stream, including shaped text values, glyph and line data, surface payloads, resolved shapes, clips, and painter order. Runtime-local owner handles are ignored. The `semantic_surface_fill` animation marker is normalized because direct child surfaces carry the marker while sparse layers contain the already-resolved explicit fill. Motion timing now ends after `motion_tick` and presentation finalization on both paths; sparse display expansion and output parity run outside both timers. Cache comparison ignores owner placement, clip, opacity, and translation, and rebases cached layer bounds/clip at display construction. In the 3,000-surface resize scenario, sparse lowering dropped from reprocessing following owners to one changed owner (1 lowering, 2,999 cache hits).

The expanded sparse output buffer is allocated by the benchmark harness rather than the Runtime allocator, so the updated capture reports its capacity separately and adds it to the sidecar total: at 3,000 surfaces, 59,509,033 runtime-requested bytes plus a 2,304,000-byte output capacity equals 61,813,033 bytes, compared with 95,826,809 direct bytes. This is a 35.5% reduction including the external output buffer, with 12,001 to 6,001 retained nodes. It remains a synthetic one-process run; operation timings are single observations, not performance distributions or native GPU results. See [the follow-up raw capture](issue-248-retained-effects-macos-2026-11-27-followup.txt).

Validation on the development Mac: Alicorn runtime 532/532, UI 63/63, CPU renderer 25/25, AliKit Menu 7/7, and Punks 11/11 passed. The complete `tools/test.sh` progressed through foundation/runtime/font checks but stopped when Odin's SDL3 host test imported its missing `libwgpu_native.dylib`; that library is absent from the installed Homebrew Odin toolchain. TestUI's 57-test suite has three unrelated existing failures (history Page Down and two roving-grid assertions), reproduced unchanged at baseline `e2e88dc`. The AliKit Menu and Punks executables build against this checkout; Punks used its already-built Caliber dylib because that vendored Cargo crate is incomplete. Fresh native pixel captures and GPU readback remain unverified.

## Retained-paint integration prototype (research branch)

The next experiment moved the effect descriptor/cache into Alicorn's existing paint stage on `research/issue-248-retained-paint`. It remains issue-specific research code in `runtime/issue248_effects.odin`; no `ui` effect API or generalized effect framework was added. The setter only accepts an existing retained owner or one being described in the current frame. Effect state is created lazily when a consumer opts in. Ordinary flat scenes leave the sidecar nil. The retained `Node` remains 2,032 bytes and `Paint_Command` remains 128 bytes.

When an owner is painted, the runtime inserts its effect commands immediately after the first owned surface command and before the owner's later paint and descendants. The commands participate in the node's existing retained paint list, sparse display-range splice, clipping, opacity, presentation-output filtering, and shape resolution. Geometry is cached relative to the base surface size and shape; placement is read from the current command. Per-corner radii are retained in sparse metadata keyed by the real owner and layer index. A shrinking descriptor remains pending until its old display range has been replaced, so count-changing layer removal cannot leave stale commands behind.

The initial prototype assigned synthetic `Node_ID` values to layer commands. Commit `f9e8596` removes those IDs and the command-owner map. Each layer command now carries the retained surface's real `Node_ID` and an issue-specific `issue248_effect_layer_index` tag (zero for ordinary paint; 1–4 for effect layers). Renderer geometry resolution, prefix hashing, display-range matching, drag previews, and presentation-output routing use that explicit tag where needed. The tag occupies existing `Paint_Command` padding, and the 128-byte size tripwire remains green. This resolves synthetic identity for the bounded prototype; it is not a general identity contract for arbitrary non-node paint products and should not be generalized without a real consumer.

The direct-child and integrated paths were compared at 1, 100, 1,000, and 3,000 surfaces. Each fixture includes two ordered decoration layers and unchanged text. The harness compares the complete ordered output, including surfaces, resolved per-corner shapes, clips, text runs, painter order, transforms, and opacity. All four sizes passed exact output parity. Both paths emit the same number of display commands; the integration reduces layout nodes and retained storage rather than GPU command count.

| Surfaces | Direct nodes | Integrated nodes | Direct persistent bytes | Integrated persistent bytes |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 5 | 3 | 459,458 B | 463,604 B |
| 100 | 401 | 201 | 3,749,341 B | 2,602,709 B |
| 1,000 | 4,001 | 2,001 | 30,606,401 B | 20,160,833 B |
| 3,000 | 12,001 | 6,001 | 95,599,729 B | 57,625,873 B |

At 3,000 surfaces, the integrated path used 37,973,856 fewer runtime-requested persistent bytes (39.7%) while keeping all 12,001 display commands and exact output parity. This is runtime allocator accounting, not whole-process RSS. One surface costs 4,146 more bytes because the sidecar has fixed/map overhead; the savings appear once enough owners share the mechanism. The updated figures reflect removal of the synthetic command-owner map. See the [identity-refactor raw capture](issue-248-retained-effects-macos-2026-11-28.txt).

Initial construction was also checked for accidental quadratic owner lookup. A new owner may declare its stack only immediately after its own description, while it is the last pending description; the lookup examines exactly one pending item per new owner. The 1/100/1,000/3,000-owner captures record 1/100/1,000/3,000 examined descriptions respectively. Existing retained owners may be updated at any point in the open frame. A late declaration for a new owner is rejected without creating sidecar state. The research hook is imperative: omitting a prior declaration does not remove it; passing a valid zero-layer stack does. This lifecycle is explicit for the prototype and must be reconsidered before any public API.

For one middle owner in the 3,000-surface fixture, the stage counters show:

| Operation | Direct-child path | Integrated path |
| --- | --- | --- |
| Identical description | 12,001 reconcile visits; no measure, layout, shaping, paint, or finalization visits. | 6,001 reconcile visits; no measure, layout, shaping, paint, or finalization visits. |
| Change layer color | One decorative paint node, one command finalized. | One owner paint visit, one geometry-cache hit, three commands finalized; no measurement, layout, or text shaping. |
| Change layer inset | Two nodes measured, seven layout visits, two paint visits; full display finalization. | One geometry lowering and one owner paint visit; three commands finalized, with no measurement, layout, or text shaping. |
| Remove one layer | Retires one decoration node. | Replaces the owning paint range and preserves the owner. |
| Add one layer | Creates one decoration node. | Lowers one owner's geometry. |
| Resize the owner | 7,502 layout visits and 6,000 paint visits. | 4,502 layout visits, 3,000 paint visits, one geometry lowering and 1,499 geometry-cache hits. |

The executable emits elapsed nanoseconds for investigation, but each operation currently has a single observation. Those values are not reported as comparative performance results or distributions. The work counters provide the stronger result: changing an inset now updates only the owner's three paint commands without layout or shaping. The resize scenario is not viewport-bounded: changing the middle item's height moves following flow items, so normal layout and repaint work still scales with affected siblings.

Settled idle requested no new description in either path and recorded zero new layout visits or text-shape requests. Motion samples preserved exact output and produced no layout visits. No native GPU submission, readback, pixel comparison, process RSS, or physical DPI capture was performed.

Validation on this research branch: `odin test runtime` passed 535/535, including the retained-node size tripwire (`Node` 2,032 B; `Paint_Command` 128 B), and the optimized retained-effects benchmark completed all four sizes with exact ordered-output parity. The repository `sh tools/check.sh` passed its AccessKit ABI and smoke checks, then stopped in the Web UI package check: the installed Odin toolchain reports `core:os` unsupported for js/wasm and a missing `core:testing` logging symbol (`log.do_level_header`). The standalone `odin check runtime -target:js_wasm32 -no-entry-point` reaches the same toolchain errors. This leaves cross-target validation and all native GPU/pixel checks open.

The WASM diagnostics were reproduced against an unchanged detached checkout of `origin/master` at `83e64c0819fa32bb1e8a37498ef00f54d864b302` with the same installed Odin compiler, so they are not evidence of a regression from this branch. The native build remains incomplete: `sh tools/test.sh` reached the native renderer build but Odin could not load its absent Homebrew `libwgpu_native.dylib`. Runtime tests and the CPU renderer tests pass locally; SDL_GPU/WebGPU execution, native readback and physical DPI validation remain open. The full `odin test runtime` run now passes 537/537, and `odin test renderer/cpu` passes 25/25. `odin check benchmarks/native_material -collection:alicorn=/private/tmp/alicorn-style-244-246` passes.

The benchmark's `--issue248-retention-only` argument skips unrelated material benchmarks. Run `sh tools/bench_material.sh --issue248-retention-only`. The tracked [identity-refactor raw capture](issue-248-retained-effects-macos-2026-11-28.txt) records the one-process measurements and pending-description lookup counter.

### Flat, mixed, and fully decorated runtime overhead

To check whether the integration imposes measurable core-runtime work on non-consumers, the same standalone benchmark source was built once against `origin/master` (`83e64c0`) and once against this candidate (`9655320` plus the O(1) declaration-check change). Five fresh process pairs alternated revision order. Each process measured 21 repeated descriptions and motion ticks over 3,000 surfaces. The workloads used ordinary flat surfaces, 150 direct decorative surfaces (5%), and 3,000 direct decorative surfaces. They do not invoke the effects setter, so this isolates unconditional runtime integration overhead. The timed boundary excludes native GPU submission and display presentation; memory is runtime-requested persistent bytes, not RSS.

| Workload / metric | `master` median | Candidate median |
| --- | ---: | ---: |
| Flat: initial construction | 14.423 ms | 13.865 ms |
| Flat: identical description p50 / p95 | 2.326 / 2.473 ms | 2.343 / 2.519 ms |
| Flat: local change / motion p50 / p95 | 2.319 ms / 0.442 / 0.497 ms | 2.347 ms / 0.442 / 0.479 ms |
| Flat: persistent live bytes | 21,908,399 B | 21,908,399 B |
| 5% decorated: initial construction | 13.538 ms | 13.904 ms |
| 5%: identical description p50 / p95 | 2.587 / 3.040 ms | 2.604 / 2.969 ms |
| 5%: local change / motion p50 / p95 | 2.608 ms / 0.479 / 0.585 ms | 2.688 ms / 0.477 / 0.510 ms |
| 5%: persistent live bytes | 27,817,395 B | 27,817,395 B |
| Fully decorated: initial construction | 52.589 ms | 52.508 ms |
| Fully decorated: identical description p50 / p95 | 9.381 / 10.323 ms | 9.395 / 10.456 ms |
| Fully decorated: local change / motion p50 / p95 | 9.353 ms / 2.075 / 2.255 ms | 9.568 ms / 2.179 / 2.540 ms |
| Fully decorated: persistent live bytes | 76,971,891 B | 76,971,891 B |

The observed timing ranges overlap and there is no clear material overhead signal in these CPU-only runs. The sample is small (five processes); it does not prove equivalence on native rendering workloads. Full captures and machine/compiler metadata are in [the paired raw record](issue-248-overhead-master-comparison-macos-2026-11-27.txt).

The first integration run uncovered and fixed two correctness issues before this result was recorded: a shrinking effect stack must remain available until the owner's old paint range is spliced, and the clipped-owner bounds guard must distinguish effect geometry from the owner's own bounds. Regression tests verify full display-command removal, color-only and inset-only paint locality, resize re-lowering, per-corner shape resolution, flat-path laziness, and owner retirement.

### Active-sidecar mixed-use workload

The earlier flat/mixed/fully decorated comparison did not activate the sidecar. This follow-up compares direct positioned decoration children with the integrated sidecar under otherwise identical 3,000-surface workloads. Each decorated owner has the same two paint layers. Five fresh candidate processes ran 21 descriptions and 21 motion samples per workload; the table reports the median of the five process-level observations. Initial construction and the single local color edit are one observation per process. GPU submission, pixel readback, and process RSS are excluded; memory is runtime-requested persistent bytes. The complete raw output is in the [active-sidecar capture](issue-248-active-sidecar-mixed-use-macos-2026-11-28.txt).

| Workload / metric | Direct positioned children | Integrated sidecar |
| --- | ---: | ---: |
| Mixed (150 of 3,000 decorated): initial construction | 14.295 ms | 11.183 ms |
| Mixed: identical description p50 / p95 | 2.565 / 3.110 ms | 2.415 / 2.683 ms |
| Mixed: one effect-color edit | 2.554 ms | 2.404 ms |
| Mixed: motion p50 / p95 | 0.474 / 0.541 ms | 0.466 / 0.487 ms |
| Mixed: retained nodes / display commands | 3,301 / 3,301 | 3,001 / 3,301 |
| Mixed: persistent runtime bytes | 27,817,393 B | 22,176,863 B |
| Fully decorated (3,000 of 3,000): identical description p50 / p95 | 9.357 / 9.779 ms | 3.044 / 3.348 ms |
| Fully decorated: motion p50 / p95 | 2.046 / 2.229 ms | 1.002 / 1.073 ms |
| Fully decorated: retained nodes / display commands | 9,001 / 9,001 | 3,001 / 9,001 |
| Fully decorated: persistent runtime bytes | 76,971,889 B | 29,316,191 B |

For the mixed case, the integrated path uses 20.3% fewer persistent bytes while preserving the same display-command count. In the fully decorated case, it uses 61.9% fewer bytes. Those CPU timings are promising for this synthetic workload, but are not native frame timings and do not establish GPU cost or product-level benefit. In all five runs, the flat scene kept the sidecar unallocated and at 3,001 nodes / 3,001 commands / 21,908,399 persistent bytes. All five workloads observed zero presentation requests and zero reconcile, measure, layout, paint, or finalization visits over 101 settled-idle opportunities. The mixed integrated case lowered 150 owner geometries and reported one cache hit after the local color edit; the fully decorated case lowered 3,000 geometries and likewise reused geometry for the color-only edit.

The source integration no longer needs a general synthetic paint-owner identity rule. The bounded issue hook still has a private declaration-order constraint for owners created in the current frame: declare the stack immediately after describing the new owner, before its children. Existing retained owners can be updated later in the open frame. Omitting a prior declaration does not remove it; a valid zero-layer stack clears it. This is research-only imperative lifecycle behavior, not a proposed public API contract.

Focused validation at `f9e8596`: `odin test runtime` passed 537/537; `odin test renderer/cpu` passed 25/25; `odin test native/sdl_gpu` passed 157/157; the optimized retained-effects and active-sidecar benchmark binaries built and ran. The SDL_GPU effects-validation executable also built, but could not start rendering: SDL reported `The video driver did not add any displays`. The repository `./tools/test.sh` stopped immediately because the checked-in `.deps/odin-accesskit` path resolves to a stale checkout without a Git repository; focused native tests used the temporary Odin binding and C library checkouts. Thus no native GPU pixels were read back. Keep physical rendering, DPI, and GPU cost validation open.

### Offscreen GPU availability check — November 28, 2026

The native validation executable creates no SDL window or swapchain; it renders into owned textures and reads them back after a GPU fence. An initial attempt forced SDL's generic `offscreen` video driver. That driver allowed `SDL_Init(SDL_INIT_VIDEO)` but exposed no SDL_GPU backend (`No supported SDL_GPU backend found!`), so the runner now leaves SDL's platform video and GPU backend selection at their defaults. This is consistent with SDL's documented no-window GPU workflow and fence-backed texture readback ([SDL GPU category](https://wiki.libsdl.org/SDL3/CategoryGPU)); it does not imply that every SDL video backend can create a GPU device.

The default path still cannot run in this execution environment: SDL initialization reports `The video driver did not add any displays` before device creation. Retrying with `SDL_VIDEO_DRIVER=offscreen` initializes SDL, then fails device creation with `No supported SDL_GPU backend found!`. A standalone `wgpu-native` probe constrained to Metal enumerated zero adapters and returned `RequestAdapterStatus.Unavailable`. Thus neither SDL_GPU nor WebGPU can execute a GPU pass here, despite the available bindings and libraries. This is an environment limitation, not pixel evidence.

The SDL_GPU executable includes an issue #248 readback fixture. It compares directly composed positioned fill/stroke surfaces with the retained sidecar at 1×, 1.25×, 1.5×, and 2× texture scale. The fixture covers asymmetric corner radii, nested clipping, transparent overlap and painter order, owner movement and resizing, and layer insertion/removal while checking stable owner identity and nonblank output. The browser WebGPU feasibility fixture now also includes one retained stroke layer and checks that its magenta pixels survive the WebGPU readback. That WebGPU check proves the effect command reaches pixels; it is not a direct-composition parity comparison. The local environment has no usable GPU adapter, so native pixel assertions remain unrun here.

Current device-free validation uses the exact SDL_GPU fixture before SDL initialization. It compares the complete ordered surface stream for six mutation states, checks fresh-runtime parity and stable owner IDs, and deliberately changes the stroke fill to prove that the stream comparator rejects the mismatch. The local `odin build native/effects_validation_entry` and its `--cpu-only` run pass; the WebGPU feasibility package and SDL_GPU sources pass `odin check`. The native test executable could not link locally because `.deps/accesskit/libaccesskit.a` is absent from the existing dependency checkout. No local GPU attempt was made in this acceptance pass.

### Hosted native renderer acceptance harness — November 28, 2026

The GPU acceptance work now runs in jobs separate from the repository's broad headless/WASM checks. The dedicated runners target SDL_GPU on Windows D3D12, macOS Metal, and Linux Vulkan/lavapipe. A separate Linux job builds and runs native WebGPU readback; the existing browser WebGPU job now requires the retained-effect pixel marker. This allows the native GPU checks to run even when an unrelated WASM check fails.

For SDL_GPU, six ordered fixture states are rendered at 1×, 1.25×, 1.5×, and 2×. The oracle checks direct-composition versus integrated output, integrated output versus a fresh runtime, and a direct render repeated after switching renderer state through the integrated and fresh runtimes. It also renders an intentionally changed stroke-fill negative control at every scale and requires the comparison to reject it. The expected log gate is 72 positive parity results and four rejected negative controls, plus an explicit aggregate success marker.

Each hosted run records the requested and actual SDL_GPU driver, device and driver strings, driver version/info, SDL version, and per-case readback timings. It uploads direct, retained, fresh-runtime, negative-control, and amplified difference PPM images with the raw timing and adapter records. Failed parity checks write mismatch images before returning failure. Texture-scale coverage is not a substitute for physical operating-system DPI validation.

Hosted results for commit [`5597b19`](https://github.com/Carnival-Science/Alicorn/commit/5597b191216df7fe4e626061af903478045fcc4f) are now available. The three SDL_GPU jobs each passed the CPU preflight and all 72 required positive comparisons (six states × four scales × three comparisons), with zero channel differences above the oracle threshold. Each also rejected all four intentionally incorrect stroke-fill readbacks. The cases cover asymmetric corners, nested clipping, transparent overlap and painter order, insertion/removal, owner movement/resizing, fresh-runtime parity, and renderer-cache isolation.

| Hosted renderer check | Result and adapter | Evidence |
| --- | --- | --- |
| SDL_GPU / Direct3D 12 | Pass. `Microsoft Basic Render Driver`, driver `10.0.26100.33648` (software adapter). | [Windows run](https://github.com/Carnival-Science/Alicorn/actions/runs/46185184617) · [readback images, timings, and metadata](https://github.com/Carnival-Science/Alicorn/actions/runs/46185184617/artifacts/15278738314) |
| SDL_GPU / Metal | Pass. `Apple Paravirtual device` (hosted virtual adapter; driver metadata unavailable). | [macOS run](https://github.com/Carnival-Science/Alicorn/actions/runs/46185184732) · [readback images, timings, and metadata](https://github.com/Carnival-Science/Alicorn/actions/runs/46185184732/artifacts/15278992812) |
| SDL_GPU / Vulkan | Pass. `llvmpipe (LLVM 21.1.8, 256 bits)`, Mesa `26.0.8-1ubuntu0.3` (software rasterizer). | [Linux run](https://github.com/Carnival-Science/Alicorn/actions/runs/46185184545) · [readback images, timings, and metadata](https://github.com/Carnival-Science/Alicorn/actions/runs/46185184545/artifacts/15279516361) |
| Native WebGPU / Vulkan | Pass. `llvmpipe (LLVM 21.1.8, 256 bits)`. The retained-stroke smoke readback found 39 visible magenta pixels. This is a pixel-presence check, not full direct-composition parity. | [Linux run](https://github.com/Carnival-Science/Alicorn/actions/runs/46185184545) · [readback log](https://github.com/Carnival-Science/Alicorn/actions/runs/46185184545/artifacts/15279700458) |

The SDL_GPU artifacts contain direct, retained, fresh-runtime, negative-control, and difference PPMs, adapter metadata, and per-case raw timing captures. The recorded timing boundary is encode + submit + fence wait + readback. These are individual hosted measurements on software or virtualized adapters, not GPU-only timings, hardware-performance distributions, physical-DPI acceptance, or evidence about integrated-GPU cost. Texture scales of 1×, 1.25×, 1.5×, and 2× do not simulate operating-system DPI changes.

All four dedicated native GPU jobs passed on this branch. The broader Windows and macOS foundation jobs and Linux browser/WASM job still fail before their dependent native/browser checks because the pinned Odin toolchain reports the known `core:os is unsupported on js/wasm` and `do_level_header is not declared by log` errors. Those failures are separate from the independent native GPU jobs; the general cross-target/browser validation is therefore still open. The local environment also remains unable to create a GPU device, as documented above.

### Updated decision

- **Retained-paint architecture:** GO to merge review for the bounded research implementation. The integrated sidecar reduces retained nodes and runtime-requested memory in the recorded synthetic workloads, preserves flat-scene accounting, and now has exact SDL_GPU pixel parity on hosted D3D12, Metal, and Vulkan readback fixtures. This is not a claim of physical GPU performance or operating-system DPI acceptance.
- **Bounded inset-fill/layered-stroke research:** Renderer correctness passed on the tested hosted adapters. Actual AliKit/Punks adoption and physical-device visual review remain open.
- **Public stack API:** NO-GO. The prototype's imperative declaration lifecycle is still research-only, the consumer examples are not integrated with it, and accessibility appearance behavior has not been validated.
- **Flat fast path:** Preserve it. This experiment has no evidence that flat controls should pay effect-specific node, allocation, or pass costs.
- **Multi-stop gradients:** Continue as an independent capability experiment; the retained-owner result neither proves nor rejects CPU tessellation versus shader evaluation.

### Independent multi-stop gradient prototype

The independent CPU prototype splits a rectangular surface at each stop boundary and lowers each interval through Alicorn's existing two-stop CPU mesh path. It preserves that existing two-stop path unchanged. For 256 surfaces, CPU geometry grows from 1,536 vertices (55,296 B) at two stops to 10,752 vertices (387,072 B) at eight stops; the latest optimized 101-sample run measured p50 batch construction from 11 µs to 81 µs over those endpoints. The prototype verifies exact stop colors at each band boundary.

The alternative is currently only a shader-evaluated topology/payload model: six vertices per surface remain constant (55,296 B for 256 surfaces), with 20 bytes per stop per surface in the modeled stop records. Its measured CPU number is only mesh-model construction; no fragment shader, backend upload, GPU execution, interpolation parity, or readback exists yet. These figures do not establish that shader evaluation is faster overall. The tracked [raw capture](issue-248-multistop-gradient-macos-2026-11-27.txt) records this boundary explicitly. The next gradient prototype must execute a real GPU path and compare its output with bounded CPU tessellation; do not add a public gradient API until SDL_GPU and WebGPU pixel/performance parity is validated.

Start with effects that can remain in ordinary surface rendering. Measure multi-stop gradients, multiple fills, layered strokes, and inset/outset treatments separately. Add shadow or backdrop passes only if a consumer shows a visible benefit over analytic relief or positioned surfaces. Preserve the flat fast path, painter order, clipping, opacity, and existing material presets.

## Required validation and decisions

- Read back equivalent native scenes on SDL_GPU and WebGPU at 1×, 1.25×, 1.5×, and 2× scale. Include transparent overlap, nested clips, resize, and painter order. Compare the changed surface against a fresh-runtime reference.
- Check High Contrast, Reduce Transparency, non-color cues, and text/focus visibility. Specify how gradients and translucent layers resolve before claiming accessibility parity.
- Compare direct composition and the prototype with the same content, build, viewport, theme, and interaction trace. Report CPU/GPU p95 and p99, pass count, upload size, live and peak memory, and settled idle. Include integrated GPU evidence before recommending expensive effects.
- Verify local effect edits preserve surface identity and avoid unrelated layout or text shaping. Static unchanged effects should reuse retained output; flat scenes must incur no effect pass or effect allocation.
- Make separate GO/NO-GO calls for each effect and for a public composition API. Do not infer that one successful effect justifies the entire stack.

At the November 28 follow-up checkout, `odin test runtime` passes 537/537 and `odin check renderer/webgpu` plus `odin check examples/15_webgpu_feasibility` pass. The Web UI package's `js_wasm32` type-check passes after tagging two runtime test-only files that import `core:testing` with `#+build !js`, keeping native-only `core:os` test support out of the browser target. The hosted Chromium browser build and smoke also pass. A full local WASM link was unavailable because `wasm-ld` is not installed, and `sh tools/test.sh` stops before project tests because the local `.deps/odin-accesskit` link points to a checkout that is not a Git repository. Local GPU execution remains unavailable: SDL reports that the video driver did not add any displays, its generic offscreen driver exposes no SDL_GPU backend, and a standalone Metal `wgpu-native` probe found no adapter.

Hosted SDL_GPU readback passes on D3D12, Metal, and Vulkan software/virtual adapters. Full-frame WebGPU readback now compares directly composed inset-fill/stroke children with retained effects across rounded surfaces, text, transparent overlap, clipping, and painter order. Native Vulkan and Metal report zero differing pixels (maximum channel delta 0), and the byte-mutated negative control is rejected; the Chromium browser smoke's required parity marker also passes. Both WebGPU compositor submissions complete and retire their resources. The broad foundation jobs still fail three TestUI cases (history Page Down reveal and two roving-grid assertions); the same three failures were reproduced with `odin test testui` against the PR's unchanged `master` base commit `83e64c0819fa32bb1e8a37498ef00f54d864b302`, so they are not introduced by this effects change. Physical GPU performance, operating-system DPI changes, accessibility appearance behavior, consumer screenshots, and actual GPU gradient execution remain unverified. The next useful gradient step is a real GPU implementation compared against bounded CPU tessellation; the existing shader topology model is not evidence of GPU behavior. The earlier [two-stop gradient study](issue-119-two-stop-gradients.md) and [retained-effects study](../validation/issue-111-retained-effects.md) remain the detailed records for their respective implementation constraints.

## Sources inspected

- [Alicorn issue #248](https://github.com/Carnival-Science/Alicorn/issues/248), fetched November 27, 2026.
- Alicorn baseline `f071810`: `runtime/paint_types.odin`, `runtime/style_surface.odin`, `runtime/material.odin`, `native/sdl_gpu/effects_compositor.odin`, `native/sdl_gpu/retained_effects.odin`, `renderer/webgpu/backdrop_effects.odin`, `docs/research/issue-105-lighting.md`, and `docs/validation/issue-111-retained-effects.md`.
- AliKit baseline `baf2d0b`: `menu/menu.odin` and `menu/menu_test.odin`.
- Punks baseline `0296473`: `punks-standalone/odin/library_view.odin`, `appearance.odin`, and `library_view_test.odin`.

## Closure decision — 2026-11-30

The bounded research question in #248 is complete. This closure records the capability decisions and transfers the remaining production-acceptance work to [#257](https://github.com/Carnival-Science/Alicorn/issues/257) and the browser-baseline work to [#258](https://github.com/Carnival-Science/Alicorn/issues/258). It does not claim that private research capabilities are production-ready or that the consumer/DPI/accessibility gates passed.

### Final capability matrix

| Capability | Decision |
| --- | --- |
| Sparse retained effect ownership | GO; merged in [#256 / 3da0591](https://github.com/Carnival-Science/Alicorn/commit/3da05915bbdaed2feb1d50720a6dcc01d0405552). |
| Bounded inset fills and layered strokes | GO as private retained paint. Flat controls retain their fast path and record-size budgets. |
| Multi-stop linear gradients | GO for the tested native renderers; keep definitions/fields private pending consumer evidence. |
| Radial gradients | GO for the tested native renderers; share the bounded stop representation, keep fields private. |
| Fragment-shader inner/outer shadows | GO as private renderer capability. Physical M1 Metal readbacks and five fresh-process timing samples are recorded in [the M1 capture](issue-248-physical-m1-2026-11-30.md). |
| CPU-per-pixel shadow tessellation | NO-GO for production; retain only as the explicit oracle/reference path. |
| Cached masks, blur passes, general lighting/effect graph | NO-GO; current evidence does not justify the extra rendering system or cost. |
| Stable public typed effect API | NO-GO now. Neither AliKit nor Punks has adopted the new private fields, so authoring value and the consumer accessibility contract are unproven. Revisit only with concrete consumer demand and evidence. |

### Acceptance evidence and remaining limits

- On 2026-11-30, the full tools/test.sh script passed on the merged revision using Odin dev-2026-11:9a6991685 on macOS 27.2.1. The physical SDL_GPU Metal validator executed on an Apple M1 integrated GPU.
- Four shadow fixtures passed at render-target scales 1×, 1.25×, 1.5×, and 2×. Shader/reference pixel parity was exact; the independent analytic oracle's maximum channel error was one. The shadow path added zero render passes. Five fresh-process 2× observations show materially lower end-to-end preparation/submit/readback time than CPU pixel tessellation. These timers include CPU preparation, upload, command completion, and readback; they are not GPU-only measurements or p95/p99 claims.
- Runtime tests verify the current accessibility fallback: Reduce Transparency makes gradient fallback opaque, Increase Contrast selects a solid fallback, and Increased Contrast or Reduce Transparency suppresses decorative translucent shadows. A live OS preference-toggle session and screen-reader review were not performed.
- The 1×–2× matrix changes render-target scale; physical OS DPI transitions, mixed-monitor movement, and resizing across real displays remain unverified.
- AliKit and Punks have not adopted these private shader fields. No stable public effect API is available.
- The current [Chromium WebGPU workflow](https://github.com/Carnival-Science/Alicorn/actions/runs/46453025017) remains red at the aggregate level. Its shadow-specific ANGLE shader/reference check passed exactly; the previously matched baseline still shows software-backend device loss and the same 64-pixel / maximum-delta-4 aggregate composition discrepancy. Track recovery under [#210](https://github.com/Carnival-Science/Alicorn/issues/210) and the parity investigation under [#258](https://github.com/Carnival-Science/Alicorn/issues/258). Do not change global tolerances.
- Consumer dogfooding, live accessibility appearance, OS DPI acceptance, and sustained physical-GPU distributions remain follow-up work in [#257](https://github.com/Carnival-Science/Alicorn/issues/257), coordinated with [#211](https://github.com/Carnival-Science/Alicorn/issues/211).

#248 is closed as a completed research issue with explicit GO/NO-GO decisions. The renderer foundation remains private; closing this issue is not a production or public-API approval.

## Reopened December 30, 2026: consumer gate in Punks

**GO, experimental, for three public pieces:** `ui.canvas_gradient_push`, `ui.glow` and
`shadow` on a panel. The missing evidence was a consumer. Each treatment was put into
Punks and captured without a window beside the flat version, at 1x and 2x, and again with
increased contrast and with reduced transparency.

![Flat on the left, with effects on the right](assets/issue-248-punks-gate.png)

| Treatment | Verdict |
| --- | --- |
| Ends of a zoomed waveform fade where the sound goes on | Kept. It says something the flat one does not. |
| Tint of the heard part, strongest at the playhead | Kept |
| Line from A to B, white to orange like their rings | Kept |
| Glow around reference A on the map | Kept, faint |
| Shadow of the settings over the list | Kept. The flat edge cut waveforms off with nothing between. |
| Waveform colored by amplitude | **Rejected.** Quiet sounds, all near the middle, became dim and dull. |
| Shadow under the zoom keys on the map | **Rejected.** Hardly visible on near-black; the outline does the work. |
| Layered fills for the chosen row and the transport | Not built. A flat shade and the outline of a button look (#245) were enough. |

The kept ones are about 20 lines in Punks, and none draws its own geometry. In both
preference modes they fall back to the flat colors, and nothing is lost.

The gate found one defect in Alicorn: reduced transparency made a fill without any alpha
solid, which painted white inside outlines. Fixed.

Limits: canvas gradients are colors at the corners of triangles, cut at each stop, so there
are at most four stops and four nested gradients. They were compared on WebGPU D3D12
at 1x and 2x. Masks are only gradients with see-through stops. Blur, backdrop effects and
gradients on text are not offered.

### Presentation motion, December 30, 2026

Punks' settings drawer slid in with a gap between it and its shadow. The runtime
gave the shadow the same translation as the panel, and the WebGPU quad moved with
it. The fragment shader, however, compared that moved position with the bounds in
the shadow record, which hold no translation so that motion uploads no records.
SDL_GPU and the CPU reference put the translation into both and were right.

The shader now measures in the laid-out position. `testui/capture/webgpu/motion_test.odin`
states what must hold for everything a surface owns:

- A surface moved by whole pixels draws exactly what one laid out there draws. The
  fixture has a shadow, border, rounded clip, text, focus ring, a child with its
  own shadow and clip, and a canvas with a gradient and a glow, at scales 1, 1.25,
  1.5 and 2, on both native renderers.
- The distance from a drawer's edge to its shadow's edge stays within a pixel while
  it leaves, turns back, leaves and enters, and with reduced motion.

Both fail with the previous shader. Only the shadow was wrong. Backdrop effects are
not part of the fixture.
