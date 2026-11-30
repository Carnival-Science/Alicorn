# Issue #252 — typed style reload and computed-style inspection

November 29, 2026 · Research, implementation, and validation record

## Decision

**GO for a bounded developer-tooling prototype; do not build a general style
snapshot or styling language yet.** Alicorn already has the core transaction for
replacing a runtime theme, a development-only candidate pipeline, retained
appearance generations, and useful style diagnostics. Those pieces are enough
to test last-good adoption and invalidation behavior.

### Implementation status

- **M1 complete:** `Style_Node_Inspect` now returns a bounded structured
  snapshot with a pure resolved target, cache validity, retained paint sample,
  dependencies, provenance, motion diagnostics, and Button transition samples.
  It does not populate or repair computed-style caches, counters, dirty stages,
  motion state, or scheduling. The inspector's Button state is shared with the
  paint resolver, including semantic focus.
- **M2 prototype implemented:** the Control Gallery stages typed candidates for
  Accent fill, Primary Button radius, preferred Button height, hover-fill
  duration, preview font size, and panel padding. Runtime theme values use
  prepare/commit; font and padding remain application-owned description values.
  The shared request generation implements **latest requested edit wins**:
  valid, invalid, and same-value stage requests all supersede earlier candidates.
  Invalid and same-value requests do not change the active appearance or request
  Runtime work. JSON compiler output and provenance are replaced only after
  successful adoption. Adoption occurs after a frame on the UI thread.
- **Scope remains bounded:** the Gallery fixture uses one Runtime. It does not
  provide a multi-window coordinator, watcher, public style snapshot, source
  editor, material/effect replacement, or simultaneous native presentation.
  Multi-Runtime preparation failure is covered at the Runtime API level; the
  Gallery does not claim cross-Runtime adoption. The Gallery requests a root
  description after typed adoption so its status refreshes, then one additional
  feedback description after measuring the first follow-up pass so the counters
  can be displayed. Therefore its displayed stage counters are not evidence of
  the Runtime's zero-description paint-only path. The Runtime replacement
  tests remain the reference for that contract; the Gallery returns to idle
  after this bounded readout update.
- **Validation:** `odin test runtime` passed all 555 tests, including the
  multi-Runtime prepare/abort regression; it still prints a 215-byte leak report
  for `test_invalidation_frontier_captures_region_and_changed_outputs`.
  `odin test theme` passed all 37 tests. Native Gallery `odin check` and
  `odin test` passed using a local AccessKit source and C-library checkout at
  the same pinned revision (`e290e5f55da9cfb5e5622e4a9e5be3b691a7b82b`); all
  five Gallery tests passed. Odin emitted existing large-stack-object warnings
  in native SDL and diagnostics tests. The typed candidate regression confirmed
  one 19-byte first-replacement allocation after inspection setup, then stable
  live Runtime bytes across 23 further replacements. No physical appearance
  session or GPU pixel validation was completed in this pass. The broader
  `./tools/test.sh` could not bootstrap its pinned dependency because this
  environment could not resolve `github.com`; the focused checks used the
  matching local sibling checkout instead.

### Follow-up correctness checks

- The typed-candidate request-order regression covers both a newer invalid edit
  and a return to the active values while an older valid candidate is pending.
  Both cases advance request order, clear the staged candidate, preserve the
  last-good appearance, and reject adoption of the older candidate. The tests
  fail against the previous ordering and pass with the latest-request-wins
  behavior.
- The existing auto-scroll layout constraint now has an isolated Runtime
  regression for nested fit-content wrappers, trailing-sibling placement,
  content growth and shrinkage, and viewport resizing. Removing the
  scroll-extent constraint makes the regression fail; restoring it passes.
- Follow-up validation passed all 556 Runtime tests and all 10 Control Gallery
  tests. The two new candidate tests were rerun independently after the
  red/green check. Gallery tests used the matching pinned AccessKit source and
  library already present in a sibling local checkout; no dependency files were
  changed. The Runtime suite continues to report the same unrelated 215-byte
  leak noted above.

The remaining validation is a physical Gallery appearance session. Native
compile and TestUI results do not establish GPU pixels, animation feel, or
simultaneous presentation across windows. The current experiment is not
evidence of general full-style reload or cross-window atomic presentation.

The current APIs do not represent one complete, replaceable style. Colors,
recipes, control metrics, and typed tokens live in `Style_Theme`; typography
(`Text_Style`) and layout (`Layout_Style`) are application-authored values; and
materials are immutable per-Runtime registrations. The first experiment should
make those ownership boundaries explicit instead of hiding them inside a new
universal style object.

The recommended first slice is a small Control Gallery developer fixture that
edits a bounded set of existing typed properties, stages them as an owned
candidate, shows resolved values and provenance, and adopts valid candidates at
a UI-thread frame boundary. Use the existing theme replacement path for theme
fields and an application-owned typed snapshot for description inputs such as
font size and padding. Keep material/effect replacement out until #248 settles
its rendering contract.

## What the current code already provides

| Existing facility | Useful guarantee | Boundary |
| --- | --- | --- |
| `style_theme_replace_prepare` / `commit` | Validate and allocate a replacement before mutation; commit installs without allocation and keeps the theme ID stable. Multiple runtimes can be prepared before commits. | Applies to one `Style_Theme` per Runtime. It does not atomically change application-owned description values or guarantee simultaneous native presentation across windows. |
| Theme change-domain diff | Color/recipe/token changes dirty Paint; control metrics and length-token changes dirty Metrics. Theme replacement invalidates cached style and retained nodes that use the theme. | It does not classify app-owned text/layout properties, and metric changes intentionally request a description so application-resolved values can be recomputed. |
| `Style_Appearance_Revision` | Keyed regions detect same-ID theme-content changes and re-describe only the affected region while preserving unrelated reuse. | Region identity and content revision remain application-owned. |
| `examples/10_live_theme` | An opt-in worker compiles owned candidates, verifies the file did not change during compilation, and publishes through a wakeup. Invalid candidates retain the last-good theme. Ordinary applications start no watcher. | Its candidate contains only a compiled runtime theme/signature/diagnostic. It does not retain the full compiler debug metadata or validate at adoption that no newer edit was requested after publication. |
| `Style_Node_Inspect`, `inspect`, and `Computed_Style` | Structured per-node inspection reports a pure resolved target, cache state, retained paint sample, dependencies, generations, token/alias provenance, state, accessibility, motion, and Button transition inputs. | Compiler source spans remain in the developer-owned compiler output rather than the Runtime; detailed per-property Gallery provenance is fixture-owned. |

References: [`runtime/style.odin`](../../runtime/style.odin),
[`runtime/runtime.odin`](../../runtime/runtime.odin),
[`runtime/style_resolution.odin`](../../runtime/style_resolution.odin),
[`runtime/inspector.odin`](../../runtime/inspector.odin),
[`runtime/region_appearance_revision_test.odin`](../../runtime/region_appearance_revision_test.odin),
[`docs/themes.md`](../themes.md), and
[`examples/10_live_theme/main.odin`](../../examples/10_live_theme/main.odin).

## Gaps the prototype must address

### 1. `Style_Theme` is not a complete application-style snapshot

`Style_Theme` contains the built-in color table, Button/Checkbox/Slider/Text
Field/Scrollbar recipes, control metrics, motion policy, color/length tokens,
role bindings, and limited provenance names. It does not contain `Text_Style`,
`Layout_Style`, arbitrary component visual-part descriptions, or theme-owned
typography presets. Those values are supplied by application descriptions.

The JSON theme compiler currently emits colors, lengths, material definitions,
and partial Button recipe overrides. Its preview compatibility helper is
intentionally stricter than a full-style editor: it allows color-value edits
while requiring lengths, recipes, materials, bindings, and token identity to
stay fixed. Therefore the existing JSON preview is a useful last-good color
reload example, but not evidence that arbitrary recipe or typography edits are
already supported.

### 2. Material replacement has no bounded ownership path

Materials are append-only immutable registrations with `Material_ID`s. The
theme compiler can describe material values, but `Style_Theme` stores only
references from Button treatments, and the live-theme example currently
validates then discards adapted material definitions. Registering a new
material on every edit would grow the per-Runtime registry. Keep material
parameter editing and visual-effect layers out of this prototype while #248 is
active; do not simulate replacement by repeatedly appending IDs.

### 3. Inspector reads must remain passive (M1 complete)

The initial source review found that textual inspection resolved a Button by
calling `style_button_resolve_retained`, which could populate
`rt.computed_styles` despite suppressing style statistics. M1 replaced that
path with `Style_Node_Inspect`: it computes a temporary target and reports the
separate retained cache state and display-list presentation. Focused Button
state comes from the same helper as the paint path. Existing regressions cover
all control families and an active transition without mutating cache, counters,
motion, dirty state, or scheduling. Keep these parity tests as a contract for
future inspector fields.

### 4. Runtime provenance is less detailed than compiler provenance

`Theme_Debug_Metadata` keeps source spans for tokens, bindings, materials, and
Button recipe overrides. The runtime adapter transfers authored token names,
alias targets, and role names, but not source spans. Runtime `Style_Provenance`
keeps semantic inputs (theme, accent, variant, state and accessibility bits),
not the exact authored source location or every override layer.

Keep detailed source mapping in an optional, immutable developer-tool sidecar
owned with the accepted candidate. Key it by stable property/recipe identity,
not array position or transient node ID. Swap its generation together with the
accepted candidate; do not enlarge every production Runtime or Node merely to
support development diagnostics.

## Proposed bounded contract

Use two explicit data planes:

1. **Runtime theme values:** existing `Style_Theme` fields, adopted through
   `style_theme_replace_prepare` and `style_theme_replace_commit`.
2. **Application description values:** a small Gallery-owned typed struct for
   values such as `Text_Style`, `Layout_Style`, and the visual-part options that
   the fixture actually consumes. Changing these values requests a description;
   ordinary Alicorn invalidation then measures, shapes, or lays out only what
   those values affect.

Do not expose a public `Style_Snapshot`, cascade, property registry, or generic
visual editor as part of this experiment. A small fixture can show a Button's
fill, radius, font size, padding, and transition duration while preserving
explicit ownership: fill/radius/transition can come from a recipe; font size
and padding can come from application-owned typed values. The inspector should
show both resolved value and source category, rather than pretending they share
one cascade.

The candidate/adoption protocol should be:

1. Give each requested edit a monotonically increasing generation. Build and
   validate the owned candidate away from Runtime mutation. If a newer request
   exists at adoption time, discard the stale candidate.
2. Check the candidate's structural signature separately from editable values.
   Stable token/role/recipe identities may be held fixed for v1; source order and
   JSON formatting must not define identity. Reject unsupported structural
   changes with a diagnostic and retain the last-good generation.
3. Validate all application-owned typed values and prepare the theme snapshot
   for every target Runtime. If any preparation fails, abort all prepared
   snapshots and leave both Runtime themes and application style values
   untouched.
4. At a UI-thread frame boundary, commit the prepared Runtime themes and swap
   the already-owned application values and provenance sidecar. Paint-only
   theme edits retain the existing narrow invalidation behavior. App-owned
   metrics or typography request a description so Alicorn can apply its normal
   Metrics/Typography/Layout dependencies.
5. Retire the old candidate and debug sidecar after the current UI-thread
   adoption/inspection has finished using them. Keep last-good data on parse,
   validation, compatibility, or preparation failure.

The existing multi-Runtime prepare/commit API is failure-safe staging, not a
promise that two native windows display the new appearance on the same
physical refresh. Keep that limitation explicit.

## Validation gates

Keep the prototype deterministic and opt-in. A manual Reload action or injected
candidate is sufficient; do not add a permanent watcher to the runtime or
require a file watcher to prove the protocol.

| Case | Acceptance |
| --- | --- |
| Paint edit (fill/radius/recipe value) | Existing window repaints; focus, selection, node IDs, and unrelated sibling generations remain unchanged. |
| Metric edit (control metric/length) | Description and only expected measure/layout work occur; active identity and editor state survive. |
| Typography edit (`Text_Style`) | Changed text reshapes and measures through the normal dependency path; unrelated text and paint-only siblings remain cached. |
| Same-value candidate | Report unchanged; advance request order and cancel older candidates, but do not advance Runtime appearance generations or request retained work. |
| Invalid or incompatible candidate | Advance request order so older work cannot publish; preserve last-good values, source map, theme generation, focus, selection, and motion, with diagnostics identifying the failure. |
| Rapid edits | Every newer request supersedes older work, including invalid and same-value requests; only a newer valid generation can be adopted. |
| Multiple windows/scopes | Prepare every target first; reject all on any prepare failure; preserve local scope and region reuse. Document sequential presentation. |
| Inspector parity | Queries do not mutate computed caches, transition state, counters, focus, dirty stages, or paint output. Compare query/no-query trajectories. |
| Active animation | Interaction-driven retarget remains continuous; a genuine incompatible theme replacement follows the existing snap/re-resolution policy rather than inheriting stale targets. |
| Idle | After application, no repeated polling, descriptions, frames, submissions, or candidate allocations occur until another edit/input. |
| Bounded memory and latency | Repeated accepted/rejected candidates release compiler/debug buffers; report adoption p50/p95 and candidate-owned bytes separately from compilation time. |

Do not make animated gradients/shadows, general source hot reload, or application
code reload gates for this slice. Validate pixels and animation feel in the
Control Gallery on Metal and D3D12 after the deterministic protocol is sound.

## Implementation order

1. **Fix the inspector seam first.** Add or use a pure structured style
   inspection snapshot; prove it leaves cache and transition state untouched.
   Retain the current text report as a formatting layer if useful.
2. **Add a Gallery-only typed candidate fixture.** Exercise one paint field, one
   metric, one typography field, stable identity, no-op, rejection, rollback,
   and active transition behavior without defining a new public style format.
3. **Connect all-runtime preparation and newest-generation adoption.** Reuse
   the existing prepared theme replacement and region appearance revision;
   keep candidate data/provenance ownership outside Runtime.
4. **Measure native behavior.** Capture Metal and D3D12 pixels, stage counters,
   inspector parity, settle-to-idle, bounded memory, and adoption p95.
5. **Revisit input format only after the fixture proves the contract.** If
   developers need file editing, extend the existing typed theme schema with
   narrowly typed values and explicit structure/version compatibility. Do not
   add selectors, arbitrary expressions, or a CSS-like cascade.

## Recommendation for #252

Keep #252 open as a P2 research/implementation issue. Its current wording should
be narrowed so “full style” means the existing typed properties the candidate
actually owns, not an implied unified style language. The first milestone is a
safe candidate protocol plus genuinely read-only computed-style inspection.
Promote broader typography/layout source editing only after the Gallery fixture
demonstrates correct dependency propagation. Defer mutable material/effect
layers until #248 establishes their stable ownership and renderer contract.

The useful outcome is not a visual editor. It is a developer workflow that can
explain what value Alicorn resolved, where that value came from, which retained
work a change requires, and why a rejected candidate left the last good UI
running.
