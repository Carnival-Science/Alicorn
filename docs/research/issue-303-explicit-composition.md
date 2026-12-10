# Issue #303: procedure-owned composition and public queries

Research and acceptance record for
[#303](https://github.com/Carnival-Science/Alicorn/issues/303), a child of
[#261](https://github.com/Carnival-Science/Alicorn/issues/261) (audit findings 4
and 5, [issue-261-authoring-audit.md](issue-261-authoring-audit.md)). Evidence
below was gathered on Windows with the pinned Odin `dev-2026-12`
(`709b1cf`) at the revision this record was committed with. Gaps are listed at the
end; nothing here claims coverage that was not run.

## Decisions

### Explicit scopes, shared implementation

`ui.row_begin`, `ui.column_begin` and `ui.panel_begin` (and the matching
`*_end`) are the supported path for a procedure that owns its container.

- **One implementation.** `row`, `column` and `panel` now call the private
  `row_open`, `column_open` and `panel_open`, which the explicit forms also call.
  Defaults, typed-sizing validation, caller-location identity, style and every
  diagnostic are therefore shared by construction, not by a parity test alone.
  `panel_begin` repeats `panel`'s parameter list because Odin has no way to share
  one; the equivalence fixtures below would catch a drifted default.
- **Handle.** A begin returns `(ui.Scope, ok)`. `Scope.node` is the retained
  container identity, so `ui.motion` and `ui.motion_continuity` take it directly.
  For lexical helpers, `ui.current_container(ctx)` is the narrow current-owner
  query. Neither exposes the stack.
- **Misuse strategy.** An end is accepted only when its recorded stack position
  is the innermost open container and no identity scope was left open above it
  (`runtime.container_end_checked`). A zero scope (failed begin) is a silent
  no-op, which makes `defer end(scope)` correct before the result is checked and
  keeps early returns balanced. Any other mismatch is a hard authoring error that
  closes nothing, so a stray end can never pop a container it does not own and the
  existing `end_frame` check still reports and repairs anything left open. The
  alternative of unwinding to the scope was rejected: layout and identity stacks
  interleave (`key_scope` pushes only identity), so a repair guess can corrupt
  retained identity.
- **No other scopes.** `virtual_list`, `scroll_region`, `interaction_scope` and
  `key_scope` already have runtime begin/end forms, and no consumer in this audit
  needed a `ui` wrapper. Custom-role surfaces keep `alicorn.surface_begin` with
  `ui.surface_end`; `ui.panel` fixes the core Surface role by design.

### The wrapped lexical helper is not reliably diagnosable

The question was whether `section :: proc(ctx) -> bool { return ui.panel(ctx, ...) }`
can be reported without penalizing a valid empty panel. It cannot, under Odin
semantics, at description time:

- Odin runs the deferred end when `section` returns. The runtime then sees a
  container opened and closed with no children, followed by siblings.
- `if ui.panel(ctx, key="swatch", padding=12, fill=...) {}` followed by a sibling
  produces the same description. The first is the mistake; the second is a
  swatch, divider or spacer authors write on purpose.
- The end procedure receives only `opened` and the call arguments. It cannot see
  whether the caller consumed the result in an `if`, and the runtime cannot see
  Odin block structure.

`ui.test_wrapped_helper_is_indistinguishable_from_a_valid_empty_panel` pins this:
the two descriptions have identical node identities, parentage, geometry and
paint, and neither records a hard error. The existing measure trace ("fit-content
container has no realized children") remains the evidence of the symptom for
fit-content containers (#206). The decision is to document the limitation and
teach the explicit alternative prominently
([guide](../guide.md#procedures-that-own-a-container), AGENTS.md, the reference
and the component standard) rather than add a heuristic with false positives.
`ui.test_wrapped_lexical_panel_flattens_and_explicit_scope_owns_children`
reproduces the old trap (child parented to the grandparent, panel height
`2 * padding`) and shows the explicit alternative (child parented to the panel at
the padded origin).

### Narrow read seams

Added to `alicorn` (all by value or boolean, all read-only):

| Seam | Replaces |
| --- | --- |
| `ui.current_container(ctx)` | `ctx.runtime.stack[len(ctx.runtime.stack)-1]` (example 09) |
| `accessibility_preferences(rt)`, `ui.accessibility_preferences(ctx)` | `ctx.runtime.style_environment.accessibility` (example 08) |
| `style_environment_snapshot(rt)` | `rt.style_environment` copies (examples 08 and 18) |
| `style_active_theme(rt)` | `rt.style_environment.theme` plus a default fallback (AliKit dialog, scroll_area, table) |
| `modal_overlay_pending(rt, except)` | scanning `ctx.runtime.pending` for a modal (example 18) |
| `description_is_open(rt)` | `rt.frame_open` |
| `description_requested(rt)` | `rt.invalidated` in idle assertions |

Existing queries cover the rest: `viewport_bounds` (`rt.viewport`),
`frame_stats_snapshot` (`rt.stats`), `node_info` (`rt.nodes[id]` retention
checks and bounds), `paint_display_list` (`rt.display`) and `focused_node`
(`rt.focused` in Punks and alicorn-scope). Rejected, as the issue requires:
exporting `pending`, the node map, the mutable style environment or the text
engine.

## Inventory of private reads

### Before (audit, finding 5)

| Source | Private access |
| --- | --- |
| `18_composable_select_parts` | `pending`, `nodes`, `frame_open`, `style_environment`, `viewport` |
| `09_retained_motion` | `stack` |
| `08_control_gallery` | `viewport`, `style_environment`, `stats`, `text_engine` |
| AliKit (`dialog`, `scroll_area`, `table`, `menu`, `examples/data_grid`) | `viewport`, `style_environment` |
| Punks, alicorn-scope | `rt.focused` |

### After

Application and component code in examples 08, 09 and 18 and in AliKit's
`dialog`, `scroll_area`, `table`, `menu` and `examples/data_grid` reads no
`Runtime` field (checked by search for
`(runtime|rt)\.(pending|nodes|stack|frame_open|style_environment|viewport|stats|text_engine|display|focused|invalidated|order)`).
Retained access, each deliberate:

| Where | Access | Why it stays |
| --- | --- | --- |
| `examples/08_control_gallery/treatments.odin` (`gallery_register_treatments`) | `rt.text_engine.font_file_bytes`, `len(rt.text_engine.font_faces)`, `rt.allocation_stats` | A one-off measurement of what registering the Newsreader family costs, read only by `showcase_test.odin`. It measures internals by design; a public font-accounting API would be a facade for one benchmark. |
| `examples/08_control_gallery/*_test.odin` | `handle.runtime.nodes[id]` (`style`, `text`, `paint`, clip and parentage), `handle.runtime.order`, `text_engine` caches and atlas pages | White-box layout and glyph-residency assertions that `node_info` and TestUI queries do not carry. Bounds-only reads were not converted where the test also reads other fields. |
| `examples/18_composable_select_parts/main_test.odin` | `handle.runtime.order` with `nodes[id].label` | Verifies that rich parts contribute labelled children; a semantic query would not see decorative nodes. |
| AliKit `menu/menu_test.odin` | `handle.runtime.nodes[...]` for popup padding and highlight paint | White-box paint check of one decorative accent. |
| `testui` (internal) | `handle.runtime.invalidated`, `.order`, `.nodes` | The harness is part of Alicorn and owns its own host loop. |

AliKit changes are not in this repository. They were applied to an exported copy
of the pinned AliKit revision and checked against this branch (see the evidence
below); the patch is in the shared notes folder for the AliKit repository.

### Consumers checked

- **Scratchpad** (`frontends/alicorn`, 101 `container_begin` sites, 85 pairs in
  the audit): reads `ctx.runtime.viewport` in `app_host.odin` (`ui.viewport_bounds`)
  and uses manual pairs for procedure-owned containers. `build_startup_notice` is
  the representative component; its migration is an advisory patch (see gaps).
- **Punks, alicorn-scope:** `rt.focused` reads map to `focused_node`, which
  already existed. Not changed (other repositories).

## Evidence

### Equivalence

| Fixture | Covers |
| --- | --- |
| `ui/explicit_scope_test.odin` | node identity, parentage, geometry and paint match for nested panel/row/column; motion through `Scope.node`; `current_container`; early return and failed begin; every misuse case; stale scope across descriptions; nil context; invalid sizing diagnostic text identical to the lexical panel |
| `testui/explicit_scope_test.odin` | the same section through the ordinary host in lexical and explicit form: identical node, paint and semantic observation at an ordinary and a compact viewport, with text scale 1.5 at both, after an early return, with a failed begin (shared hard error), and through three click rounds; scope stacks balanced after each turn |

### Out-of-repository consumer

`tests/fixtures/composition_consumer` is copied to a temporary directory outside
the repository by `tools/test_composition_consumer.ps1|sh`, which first rejects
non-public imports, private `Runtime` reads and keyed regions, then builds and
tests it against `alicorn:runtime`, `alicorn:ui` and `alicorn:testui`. The
component (`card.odin`) is a collapsible card that owns its toggle (one
interaction policy), is restyled by a typed `Card_Treatment`, nests inside
itself, and is tested at a compact viewport with text scale 1.5, with visible-text
checks, a restyle, interaction and a failed begin that recovers. No geometry is
computed by hand.

### Ordinary-path cost

`benchmarks/explicit_scope` re-describes an unchanged 150-card scene (1,051 nodes;
each card a panel, a row and a column) from the root, alternating the two forms in
interleaved rounds. Counters come from `Runtime_Allocation_Stats`; the baseline is
the same file built against pristine `origin/master` with
`-define:EXPLICIT_SCOPES=false`.

| Metric (per steady-state turn) | master, lexical | branch, lexical | branch, explicit |
| --- | --- | --- | --- |
| persistent allocations | 4.000 | 4.000 | 4.000 |
| scratch allocations | 1.000 | 1.000 | 1.000 |
| persistent live-byte growth over 200 turns | 1 | 1 | 1 |
| descriptions emitted | 1,051 | 1,051 | 1,051 |
| wall p50, median of 5 alternating pairs (9 rounds, 300 turns) | 262.7 us | 267.6 us (+1.9%) | within 2% of lexical in every run |

There are no new steady-state allocations and the work counters are identical. The
lexical p50 is consistently 1.5% to 3% above master across five alternating pairs
(p95 varies by more than that between identical runs). A control build with this
branch's runtime and master's `ui.odin` matched master, so the difference is the
shared open helpers, not the runtime additions; marking them `#force_inline` did
not remove it. This is a small, consistent cost of about 5 us on a 1,051-node
description and is reported, not hidden. The comparison is a single machine and
one scene; it is not a claim about other platforms or retained-only turns.

### Suites run

Windows 10, Odin `dev-2026-12` selected through `ALICORN_ODIN` (a compiler on
`PATH` that is not the pinned one fails the AccessKit binding check before any
test runs), AliKit exported at `58e8e01`:

- `.\tools\test.ps1 -AliKitRoot <pinned export>` exits 0: runtime, `ui`,
  `testui`, the consumer fixture (5 tests), examples including 08 (23 tests) and
  18, native contract checks, and the `js_wasm32` package-boundary build
  (`tools\check_web_ui_package.ps1`).
- The AliKit packages edited in the patch (dialog, scroll_area, table, menu,
  data_grid, command_palette, palette_parts, icon_picker) pass 8, 6, 6, 7, 8, 12,
  8 and 16 tests against the patched copy.
- The native macOS and Linux contract steps print "not applicable on this
  platform"; no browser run and no UIA focus-sensitive step is claimed beyond
  what `tools\test.ps1` itself ran.

## Gaps and limits

- **AliKit is not committed here.** Its edits live in the shared notes folder as a
  patch against the pinned revision `58e8e01`; AliKit's own repository needs the
  same change and a revision pin update.
- **Scratchpad and Punks were read, not changed or built.** The Scratchpad
  `build_startup_notice` migration is an advisory patch. Its background moves from
  the container color to the semantic Surface sidecar, so it needs a visual check
  in Scratchpad before adoption.
- **Retained test-only and diagnostic internal access** is listed above rather
  than removed.
- **Single-platform timing.** Windows only; no macOS or Linux counters, and no GPU
  or native visual review. The explicit scopes change description only, but
  nothing here exercised a native renderer.
- **Browser.** The `js_wasm32` package check covers compilation of `ui`; no
  browser run exercised the explicit scopes.
- **`ui.panel` parameter drift.** `panel_begin` repeats `panel`'s defaults by hand;
  a future default change must update both (the equivalence fixtures use default
  arguments for most parameters and would fail on drift).
