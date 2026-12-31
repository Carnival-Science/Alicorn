# Research records

Each record states a question, what was measured or read, and a decision. They are
dated. Where a record and the [reference](../reference.md) disagree, the reference
is right.

**GO** means it shipped, in whole or in the part named. **NO-GO** means it was
tried or studied and not adopted. Most NO-GO records say what would reopen the
question.

## Authoring and consumers

| Record | Outcome |
| --- | --- |
| [#261 authoring audit](issue-261-authoring-audit.md) | Completed. It ranked the friction that #301–#310 then fixed. |
| [#301 and #302 hard errors and TestUI](issue-301-302-hard-errors-and-testui.md) | GO. Errors are reported by every host; TestUI matches `ui.run`. |
| [#303 explicit composition](issue-303-explicit-composition.md) | GO. `ui.row_begin` and friends, plus public read queries. |
| [#304 wake callbacks](issue-304-wake-invalidation.md) and [#309 host delivery](issue-309-host-wake-delivery.md) | GO. Safe by default, bounded, and the same on every host. |
| [Correctness by default](correctness-by-default.md) | GO. Callback invalidations are redundant under automatic updates; extend them to the remaining low-frequency callbacks. |
| [Changing data while it is described](mutation-while-describing.md) | Shipped. Alicorn no longer holds application strings past the handler ([#323](https://github.com/Carnival-Science/Alicorn/issues/323)). A description that delivered input is discarded and described again ([#324](https://github.com/Carnival-Science/Alicorn/issues/324)), so a handler may return early. The guide teaches it ([#325](https://github.com/Carnival-Science/Alicorn/issues/325)). |
| [Runtime state read while describing](runtime-state-read-while-describing.md) | GO for describing again when the Runtime moves focus that was read. NO-GO for correcting geometry reads. |
| [#305 ownership and lifetime](issue-305-ui-run-ownership-and-lifetime.md) | GO. One lifetime contract for native and browser. |
| [#307 consumer upgrade matrix](issue-307-consumer-upgrade-matrix.md) | Completed at `37c625e`; refreshed for v0.2.7. Refresh it for each release. |
| [#310 appearance settings](issue-310-host-appearance.md) | GO. Native WebGPU still reports only light or dark. |
| [#281 consumer archive](issue-281-consumer-distribution.md) and [AccessKit cache](issue-281-accesskit-cache.md) | GO. |
| [Telling other build systems what Alicorn needs](build-contract.md) | GO for a [build contract](../build-contract.md) in JSON and an opt-in shared AccessKit cache. NO-GO for a shared wgpu-native cache and an `ob` example. |
| [#206 fit-content panel](issue-206-fit-content-panel.md) | No layout defect. Deferred scopes must open where their children are described. |
| [AliKit proposal](alicorn-kit.md) | GO as a separate, optional repository. |
| [Breaking defaults after v0.2.7](breaking-defaults.md) | Audit, then outcome: ten ideal programs drove `ui.Program`, window contexts for callbacks and host services. Renderer selection, inline dialogs and a tree control are not done. |
| [Porting Scratchpad to the program API](scratchpad-program-api-port.md) | Port complete on a branch, no measured performance cost. Startup and tests are simpler; features are not. Friction ledger and next steps. A VoiceOver session is outstanding. |
| [Agents checking an application without a window](headless-agent-evaluation.md) | Three of three completed a whole task. Five of seven planted defects found, no planted-kind false alarm, and 13 real Scratchpad bugs confirmed. Next was making the idle check run by default; see the next row. |
| [Repeating wakes](repeating-wakes.md) | GO for failing a test whose description arms a wake every time, found by the stale check's own extra description. NO-GO for letting time pass unasked. |
| [Searchable lists](searchable-lists.md) | NO-GO for a picker. GO for a virtual list that keeps its current row in view. The list also tells a search field's screen reader which row is current; hearing it with VoiceOver is outstanding. |

## Invalidation and regions

| Record | Outcome |
| --- | --- |
| [#231 re-describable subtrees](description-locality-re-describable-subtrees.md) | Keyed regions work and help text editing. The cost is proving a revision covers every input. |
| [#191 and #192 observed regions and keyed selection](issue-191-192-observed-regions.md) | NO-GO for an API. GO for a [selection recipe](../recipes.md#selection-without-waking-every-row). |

## Layout

| Record | Outcome |
| --- | --- |
| [#240 layout composition](issue-240-layout-composition.md) | GO. Natural height inside a fit-content boundary. |
| [#109 typed sizing](issue-109-completion-plan.md) | Partial. Percentage width shipped; a broader sizing algebra is deferred. |
| [#265 ordinary path](issue-265-ordinary-path.md) and [phase 2](issue-265-phase2-algorithmic-scaling.md) | GO for measurement reuse. NO-GO for a persistent signature cache. |
| [#207 surface-local text](issue-207-surface-local-text.md) | GO. |

## Controls, text and input

| Record | Outcome |
| --- | --- |
| [#295 undo and redo](issue-295-text-field-undo.md) | GO. Per-field history under one shared budget. |
| [#297 context-menu semantics](issue-297-context-menu-semantics.md) | GO. |
| [#279 slider accessibility actions](issue-279-built-in-slider-accessibility.md) | GO. |
| [#274 typography](issue-274-typography.md) | GO. Font families, italics and a display role. |
| [Text rendering quality](text-rendering-quality.md) | Keep the pipeline. Eleven issues ranked, four fixed; the weight of light text waits for a comparison in Scratchpad. |
| [Color emoji](emoji-support.md) | GO as the optional `alicorn:emoji` package. |
| [#220–#242 interaction primitives](issue-220-239-public-interaction-primitives.md) | GO. |
| [#222 and #224 transient popups](issue-222-transient-popup-policy.md) | GO, bounded. |
| [#180 native scrolling](issue-180-native-scroll.md) | NO-GO for synthetic inertia. A nested-axis leak is recorded and not fixed. |

## Styling and paint

| Record | Outcome |
| --- | --- |
| [#243 styling foundation](issue-243-styling-foundation-2026-12-29.md) | Foundation research for the expressive-styling pillar: inventory, consumer cost measurements (Kit/Scratchpad/Punks), gap analysis, and #244/#246 experiment design. Color is centralized; geometry/typography/motion remain per-component. |
| [#244 and #246 styling foundation](issue-244-246-styling-foundation.md) | Typed properties and named parts, piloted in AliKit. |
| [#245 composable styles](issue-245-composable-styles.md) | GO for application button looks and outlines, from a design system built in Punks. NO-GO for a style language. |
| [#249 visual-state transitions](visual-state-transitions.md) | GO for buttons. |
| [#252 style reload and inspection](issue-252-typed-style-reload-inspection.md) | GO as developer tooling. |
| [#110 shapes](issue-110-shape-primitives.md) | GO. Circle, arc and cubic Bezier. |
| [#247 compound shapes](issue-247-compound-shapes.md) | NO-GO, again after drawing the named shapes with `ui.canvas`. |
| [#119 two-stop gradients](issue-119-two-stop-gradients.md) and [#273 curved surfaces](issue-273-curved-surface-styling.md) | GO. Gradients on rectangles and filled circles. |
| [#248 effects](issue-248-effects.md): [linear](issue-248-gpu-gradients.md), [radial](issue-248-radial-gradients.md), [shadows](issue-248-independent-shadows.md), [M1 capture](issue-248-physical-m1-2026-11-30.md) | GO, experimental, for canvas gradients, glows and panel shadows, after a flat comparison in Punks. Other effects stay private. |
| [#111 retained effects](retained-effects-issue-111.md) | GO for bounded backdrop blur. |
| [#105 scene lighting](issue-105-lighting.md) | NO-GO. |

## Motion

| Record | Outcome |
| --- | --- |
| [#137 response math](issue-137-analytic-residual-motion.md) and [#138 ownership](issue-138-motion-ownership.md) | GO. The current motion contract. |
| [#143 layout continuity](issue-143-layout-continuity.md) | GO for direct children that move; those that also resize can opt in. |
| [#145 priority and clocks](issue-145-motion-qos.md) | NO-GO for both. GO for a value that follows the application's clock, `ui.motion_follow`. |
| [#328 presentation continuity](issue-328-presentation-continuity.md) | GO, experimental, for canvases: `ui.motion_travel`. NO-GO for moving live nodes between parents. |
| [#173 and #221 precise and two-axis input](issue-173-221-precise-and-two-axis-input.md) | GO, as AliKit components. |
| [#142 visual exits](issue-142-bounded-visual-exits.md) | GO. The exit takes over what retirement would free. Punks is the consumer. |

## Rendering and hosts

| Record | Outcome |
| --- | --- |
| [#168–#171 native presentation](issue-168-native-presentation.md) | GO for one render pass and merged glyph draws. NO-GO for per-owner meshes and damage repaint in SDL_GPU. |
| [#169 mesh locality](issue-169-native-mesh-locality.md) | GO. Text meshes survive unrelated selection changes. |
| [#162 host-owned presentation](issue-162-host-owned-presentation.md) | GO. WebGPU follows the same contract. |
| [#164 canvas](issue-164-gpu-canvas.md) | Closed. Described drawing works in Punks and an equalizer with no redraw code; `ui.canvas` is experimental. The original NO-GO for an app-owned GPU callback remains valid. |
| [#344 level meter](issue-344-level-meter.md) | NO-GO on a new value: `ui.motion_follow` shows a held peak that falls, and loses none at any rate. |
| [#345 canvas area](issue-345-canvas-area.md) | GO, experimental. A rectangle or outline selects targets with nothing described until it is finished. Punks is the consumer. |
| [#340 canvas motion](issue-340-canvas-motion.md) | GO, experimental. Parts of a canvas go to new places on the graphics card: one upload for a change of 5,000 marks. Punks is the consumer. |
| [#354 canvas parts appear](issue-354-canvas-parts-appear.md) | GO, experimental. New parts of a canvas come in, and pulse, on Alicorn's clock. Punks is the consumer. |
| [#339 canvas targets](issue-339-canvas-targets.md) | GO, experimental. Hit testing, dragging, keys and accessibility for what a canvas draws; 100,000 targets in one node. Punks and the equalizer are the consumers. |
| [#343 file drag sources](issue-343-file-drag-sources.md) | GO, experimental. A row, panel or canvas part is described as a file to drag out; Windows only. Punks is the consumer. |
| [Canvas drawing quality](canvas-rendering-quality.md) | Shipped. Smooth edges and even thickness are the only behavior of `ui.canvas`; no shader or multisampling was needed. |
| [#196 host loop integration](issue-196-host-loop-integration.md) | GO. Became the [hosted runtime](../hosted-runtime.md). |
| [#205 multiple surfaces](issue-205-multisurface-presentation.md) | GO. |
| [AccessKit scroll position and paging](accesskit-scroll-upstream.md) | Propose the Windows Scroll pattern upstream. No Alicorn workaround. |
| [#167 Linux AccessKit/AT-SPI bridge](issue-167-linux-accesskit.md) | GO for an experimental Linux AT-SPI adapter with automated contract evidence; NO-GO for physical Orca acceptance until the session and upstream Unix limits are addressed. |
| [#201 point markers](issue-201-dense-retained-markers.md) | GO on D3D12, Vulkan and Metal, with GPU time on D3D12 and Metal. |
| [#292 wgpu memory hints](issue-292-wgpu-memory-hints.md) | Adopt with conditions. Saves about 180 MiB; nothing shipped yet. |
| [#292 wgpu-native distribution](issue-292-wgpu-distribution-2026-12-29.md) | GO for the hybrid: official release preferred when it contains #650 (and #619 when adopted), hash-pinned Alicorn overlay while it does not. Windows prototype built, checksummed, license-complete and regression-validated; CI covers Windows/Linux/macOS. NO-GO for a permanent default fork. |
| [#347 button looks that components own](issue-347-button-looks.md) | GO. Named looks with the owner's recipe and theme overrides replace eight numbered variants. |
| [#337 repeated device losses](issue-337-device-loss.md) | GO for releasing every handle after a loss. Hold #337 for a wgpu-native release with [#650](https://github.com/gfx-rs/wgpu-native/pull/650); the shipped library aborts at the first real loss. |

The WebGPU decisions are in the
[decision log](../webgpu-architecture-decisions.md).

## Runtime cost

| Record | Outcome |
| --- | --- |
| [#260 sidecars and pending buffer](issue-260-sidecar-and-pending-pilot.md) | GO. |
| [#283 identity generation](issue-283-identity-generation.md) | GO. |
| [#284 semantic synchronization](issue-284-semantic-sync.md) | GO. |
| [#203 node size](issue-203-retained-node-size.md) | `Node` stays within 2,048 bytes. |
| [#157 construction history](issue-157-construction-history.md) and [hot-path audit](issue-157-current-hot-path-audit-2026-11-04.md) | Background for the November construction work. |

The [performance page](../performance.md) has current results. The `.txt` and
`.txt.gz` files beside these records are their raw captures.
