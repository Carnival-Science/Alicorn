# Issue #274 — bounded typography model

Status: bounded implementation complete; local acceptance is recorded below. This
report preserves the pre-implementation audit and records the actual contract.

Audited checkout: `c02042b72a7dbc2eb062751ab6635fe431d4cfc7` (Alicorn). The issue is [#274 — Only two font roles; no italic or additional families](https://github.com/Carnival-Science/Alicorn/issues/274).

## Implemented model

Proceed with a small typed model that separates **semantic font roles** from **loaded font families**:

- Keep `.UI` and `.Monospace`; add one semantic `.Display` role as the initial additional role. Do not add arbitrary runtime-defined role names in this pass.
- Let each `Style_Theme` bind those roles to Runtime-local, typed family IDs. A family is registered from already-loaded font faces; themes select family IDs and do not own font bytes or paths. Existing default role mappings remain the fallback when a theme omits a binding.
- A family contains a regular face, optional authentic italic and oblique faces, and an ordered regular fallback stack. Keep variable `wght` support already present. Do not synthesize slant or introduce general variation-axis styling in this pass.
- Add a typed slant request to `Text_Style` with `Upright`, `Italic`, and `Oblique`. `ui.text` already takes a `Font_Role` separately, so a normal call remains explicit and small:

  ```odin
  ui.text(ctx, title, font=.Display,
      text_style=ui.Text_Style{font_size=30, font_weight=600, slant=.Italic})
  ```
- `.Display` resolves to the existing UI face while its theme binding is zero.
  `font_family_register` accepts Runtime-registered face IDs and copies the
  ordered fallback slice; themes own only the Runtime-local family IDs.
- For a requested slant, use its registered face only when it covers the complete grapheme. If that face is absent or lacks coverage, resolve the grapheme through the role's regular fallback stack, without synthetic shear. If the regular stack also lacks coverage, preserve Runa's current unresolved-cluster behavior. Style-specific fallback faces are a later extension unless a consumer demonstrates the need.

This meets the issue's requirement for an additional theme-bound role and defined slant/fallback behavior while keeping the model finite, typed, and compatible with Alicorn's retained text path. It avoids CSS-like family-name lookup, arbitrary selectors, implicit OS font discovery, font downloading, and a new shaping engine.

## Pre-implementation baseline

The source audit below describes the repository before this implementation, not
the current API.

### Roles, themes, and faces

- Public `Font_Role` currently has exactly `.UI` and `.Monospace`; ordinary `ui.text` accepts a role separately from `Text_Style`. `Text_Style` currently contains weight, logical size, and overflow, with no slant field. ([`runtime/runtime.odin`](../../runtime/runtime.odin#L724-L729), [`runtime/runtime.odin`](../../runtime/runtime.odin#L1212-L1221), [`ui/ui.odin`](../../ui/ui.odin#L538-L553))
- `Style_Theme` owns colors, control recipes, metrics, motion policy, and typed color/length tokens. It has no font-family or typography binding. Theme replacement currently classifies changes as Paint and/or Metrics, not Typography. ([`runtime/runtime.odin`](../../runtime/runtime.odin#L1097-L1115), [`runtime/style.odin`](../../runtime/style.odin#L506-L527))
- Font bytes are Runtime-owned. `font_file_load_bytes` registers a bounded SFNT/TTC file; `font_face_load` returns a stable face ID; registration alone does not alter current typography. `font_face_add_fallback` adds a face to a role's ordered fallback stack. ([`runtime/image_assets.odin`](../../runtime/image_assets.odin#L162-L223))
- Current primary and italic loaders support only the two built-in roles. Loading a primary or italic face resets the shared Runa shaping cache and glyph atlas, then advances a single engine-wide `font_generation`; italic is an optional authentic face, and absent italic leaves text upright. ([`runtime/text.odin`](../../runtime/text.odin#L689-L775))
- Role indexing currently maps `.UI` to slot zero and every other role to slot one. Several engine arrays are dimensioned `[Font_Role]` or `[2]`; face-ID lookup explicitly iterates only `.UI` and `.Monospace`. Adding an enum value without replacing these assumptions would alias it to Monospace or omit it from lookup. ([`runtime/text.odin`](../../runtime/text.odin#L79-L96), [`runtime/text.odin`](../../runtime/text.odin#L410-L412), [`runtime/text.odin`](../../runtime/text.odin#L623-L648))

### Italic, oblique, and fallback

- Alicorn already supports italic at two levels: an optional per-role italic face loaded with `font_load_italic_bytes`, and per-range `Text_Style_Span.italic`. The span is translated into Runa's explicit face span only when the italic face is loaded. ([`runtime/runtime.odin`](../../runtime/runtime.odin#L416-L426), [`runtime/text.odin`](../../runtime/text.odin#L1088-L1101), [`runtime/text.odin`](../../runtime/text.odin#L1163-L1196), [`docs/guide.md`](../guide.md#L223-L232))
- Runa's `Font_Stack` chooses a face with coverage for every non-ignorable scalar in an extended grapheme cluster. It never splits a cluster across faces; if no face covers it, it uses the first face and marks the fallback unresolved. In `paragraph_font_runs_make`, an explicit style face overrides the selected stack face only when that explicit face covers the cluster; otherwise normal stack selection remains available. ([`third_party/Runa/runa.odin`](../../third_party/Runa/runa.odin#L269-L273), [`third_party/Runa/runa.odin`](../../third_party/Runa/runa.odin#L730-L796), [`third_party/Runa/runa.odin`](../../third_party/Runa/runa.odin#L799-L835))
- Runa's public `Font` exposes metrics and variation-axis APIs, but the inspected struct/API does not expose a family/style matcher or an italic/oblique selection API. Its `Font_Style_Span` accepts an explicit face pointer plus one optional variation axis. The vendored API documents this span as an Alicorn extension, not upstream Runa v1.5.3. ([`third_party/Runa/runa.odin`](../../third_party/Runa/runa.odin#L142-L209), [`third_party/Runa/runa.odin`](../../third_party/Runa/runa.odin#L275-L285), [`third_party/Runa/API.md`](../../third_party/Runa/API.md#L345-L357))
- Runa supports generic variation axes through `font_axes`, `font_set_variation`, and `font_reset_variations`; Alicorn currently detects and applies only `wght`. Its shaping cache includes the font pointer and current axis tuple in the key. This supports the existing weight behavior, but is not by itself an Alicorn italic/oblique family model. ([`third_party/Runa/API.md`](../../third_party/Runa/API.md#L32-L43), [`third_party/Runa/cache.odin`](../../third_party/Runa/cache.odin#L63-L79), [`runtime/text.odin`](../../runtime/text.odin#L35-L40), [`runtime/text.odin`](../../runtime/text.odin#L539-L568))

### Shaping and measurement invalidation

- Alicorn retains shaped `Text_Run` products on nodes. Reconciliation destroys a run when its text, role, typography generation, weight, size, overflow, or style spans change. `hash_text_style_spans` participates in description and measurement fingerprints, so new slant/span fields must be included in the same identity and hash paths. ([`runtime/reconcile.odin`](../../runtime/reconcile.odin#L71-L107), [`runtime/reconcile.odin`](../../runtime/reconcile.odin#L188-L228), [`runtime/reconcile.odin`](../../runtime/reconcile.odin#L450-L495))
- The measure key combines each node's local metrics and typography generations with the Text_Engine's global font generation. A global font-generation change scans retained text products and marks them dirty. Thus loading one current primary or italic face can cause work beyond the role or subtree that uses it. ([`runtime/layout_measure.odin`](../../runtime/layout_measure.odin#L134-L147), [`runtime/layout_measure.odin`](../../runtime/layout_measure.odin#L1035-L1049))
- There is already a narrower fallback path: fallback and preferred-fallback generations are indexed by role; appending fallback refreshes previously unresolved runs, while prepending also affects already-resolved runs for that role. However, this is hard-coded to two roles and does not model theme-to-family changes. ([`runtime/text.odin`](../../runtime/text.odin#L414-L445), [`runtime/text.odin`](../../runtime/text.odin#L1575-L1599), [`runtime/image_assets.odin`](../../runtime/image_assets.odin#L203-L212))
- Style domains are node-local. Typography dirties Measure, Paint, and Composite, and reconciliation drops the affected shaped run. Text-scale scopes already advance Metrics and Typography. In contrast, switching themes currently adds Paint, plus Metrics only when a consumed control metric changes. ([`runtime/style.odin`](../../runtime/style.odin#L8-L65), [`runtime/style.odin`](../../runtime/style.odin#L1008-L1026), [`runtime/reconcile.odin`](../../runtime/reconcile.odin#L478-L495))
- Theme snapshots deep-copy their dynamic fields, validate bindings, compare change domains, and destroy replaced storage. Any slice-based font-role bindings must participate in all of those paths. Prefer fixed typed role bindings to avoid theme-owned borrowed slices. A family ID must be validated against the owning Runtime's registered family/face table. ([`runtime/style.odin`](../../runtime/style.odin#L284-L335), [`runtime/style.odin`](../../runtime/style.odin#L387-L470), [`runtime/style.odin`](../../runtime/style.odin#L506-L527), [`runtime/style.odin`](../../runtime/style.odin#L611-L679))
- Runa's shape cache keys by font pointer, size, axis tuple, text, and features; its documentation requires the Font to outlive the cache. Alicorn's face registry stores parsed faces at stable addresses and destroys the Runa cache before destroying those faces. Treat registered families/faces as immutable and Runtime-lived for v1; theme replacement should switch IDs and invalidate affected retained runs, not mutate or free a face still referenced by cached entries. ([`third_party/Runa/cache.odin`](../../third_party/Runa/cache.odin#L63-L90), [`third_party/Runa/API.md`](../../third_party/Runa/API.md#L192-L202), [`runtime/text.odin`](../../runtime/text.odin#L367-L401), [`runtime/text.odin`](../../runtime/text.odin#L814-L856))

## Implemented invalidation contract

1. Resolve a node's `Font_Role` through its effective `Style_Environment.theme` to an immutable `Font_Family_ID`.
2. Include the effective family binding (and requested slant/weight) in retained text-run identity. A role binding replacement must not be invisible merely because `Text_Engine.font_generation` did not change.
3. On theme replacement, compare old/new family IDs per role. Advance Typography and mark Measure/Paint only on text nodes using roles whose family changed under that theme. Request the next application description when any active retained text needs the new metrics; retained reconciliation then remeasures the dirty text without rebuilding unrelated text runs. Keep other themes and unaffected roles warm.
4. Keep Runa's glyph shaping cache keyed by concrete face pointer/axes; switching to another registered immutable face naturally selects a different cache key. Do not clear all shaping and atlas resources for a theme-only role remap.
5. If one font face itself is replaced, use a new immutable face/family identity; preserve old face lifetime until its cache entries are retired or the Runtime is destroyed. Do not reuse an address with different font contents while the Runa cache can still contain the old key.

This keeps shaping invalidation and measurement invalidation aligned: only nodes whose resolved family or style changes are reshaped and remeasured. A family change can alter glyph advances and line metrics, so those affected nodes still need Measure/Layout/Paint work; it is not paint-only. The application description is reused by stable identity, and no global Runa shaping cache reset occurs for a theme-only family remap.

## Compatibility risks and scope limits

- **Enum growth:** `.UI`/`.Monospace` assumptions occur in fixed arrays, fallback tables, role indexing, and face lookup. Make role indexing exhaustive and update every role-sized store before exposing `.Display`; do not allow unknown enum values to alias Monospace.
- **Theme snapshot contract:** add binding IDs to theme validation, ownership/equality, change-domain detection, replacement, and appearance inspection. Theme bindings must not own font data or outlive their Runtime-local IDs.
- **Text fingerprints:** include the new slant request in `Text_Style` and description reuse, measure-input, and text-run fingerprints. Preserve existing default `.UI`, upright, 400-weight behavior for zero-initialized/omitted options.
- **Fallback style:** guarantee cluster-atomic coverage first. A missing italic/oblique face should yield upright fallback, not fabricated shear or split-cluster glyphs. Separate italic/oblique fallbacks per fallback family and variable `ital`/`slnt` axis composition are explicitly outside the first cut.
- **Public aggregate compatibility:** `Font_Role`, `Text_Style`, and `Style_Theme` are public Odin types. Adding enum cases or fields can affect exhaustive switches, positional literals, and binary/source consumers; retain existing defaults and call out the additive source/API change in release notes.
- **Resource limits:** current Runtime font limits are 64 files and 32 parsed faces. Family registration should reference these existing resources rather than add unbounded font loading or a parallel registry of byte copies. ([`runtime/text.odin`](../../runtime/text.odin#L11-L14))
- **Platform parity:** do not imply OS family-name resolution. The current host path bundles Atkinson and can register platform fallback faces; theme family selection should operate on the same explicit Runtime-registered faces on native and browser paths. ([`docs/reference.md`](../reference.md#L714-L715), [`docs/validation/issue-211-hosted-font-parity-ellipsis-windows-2026-11-20.md`](../validation/issue-211-hosted-font-parity-ellipsis-windows-2026-11-20.md#L52-L64))

## Acceptance results

| Check | Result |
| --- | --- |
| Default `.Display` preserves the built-in UI face | Passed in runtime regression |
| Runtime-local family registration and copied fallback ownership | Passed |
| `.Display` inherits host `.UI` fallbacks; late preferred fallback invalidates unresolved runs | Passed |
| Theme family validation and invalid replacement preserves last good | Passed |
| Authentic italic and oblique selection; absent italic remains upright | Passed |
| Ordered emoji fallback and slanted Latin beside complete emoji cluster | Passed |
| Text-style span slant is limited to its grapheme range | Passed |
| Theme remap reshapes and remeasures only changed role, without global font-generation reset | Passed |
| Reused description preserves node identity while refreshing shaped metrics | Passed |
| Retained `Node` and `Description` size budgets | Passed: 2,024 B and 728 B, respectively |
| Full local validation at initial implementation | `odin test runtime`: 643 passed. Native and JS/WASM runtime checks and the UI JS/WASM check passed. `git diff --check` passed. |
| Foundation script | See the review follow-up below for the exact current pin and offline-checkout mismatch. |

The regression is in [`runtime/font_family_test.odin`](../../runtime/font_family_test.odin).
The guide and API reference document the public setup sequence and ownership
rules. Remaining scope limits are unchanged: no variable `ital`/`slnt` axis
composition, style-specific fallback families, named OS font lookup, or
cross-platform physical appearance review is claimed here. The complete
runtime suite passed locally after the final family-weight and default-face
identity regressions were added. The suite reports one existing 215-byte test
builder leak in `test_invalidation_frontier_captures_region_and_changed_outputs`;
that test is unrelated to typography.

## Review follow-up — 2026-12-03

The review identified two weight-path concerns, and the first was reproduced
with a static regular face paired with a variable italic face. A `.Display`
italic run requested at weight 600 had its request clamped through the static
regular face before italic-face resolution. The retained run also recorded the
clamped weight, so the next identical description reshaped it. The fix keeps
the normalized requested weight as run identity and resolves each span against
its selected face. The regression now confirms the italic variable face gets
weight 600 and the settled identical description does not call shaping again.

The Control Gallery now demonstrates actual theme consumption: Ember leaves
`.Display` on Alicorn's built-in sans-serif face, Paper binds it to Newsreader,
and Hardware binds it to Atkinson Hyperlegible Mono. Paper and Hardware use
their real italic faces for the caption. Switching through all three treatments
preserves both retained text node IDs, picker focus, static-text semantics, and
application-owned values.

### Gallery footprint and switching measurement

The optional Newsreader font files are pinned with source revision, byte sizes,
SHA-256 values, and the OFL 1.1 license in
[`examples/08_control_gallery/assets/fonts/newsreader/README.md`](../../examples/08_control_gallery/assets/fonts/newsreader/README.md).
Their combined embedded source payload is 947,348 bytes. They are compiled
into the Gallery example only; they do not increase Alicorn Runtime applications
that do not import the Gallery. The reduced consumer-source archive also omits
the Gallery directory, so these assets do not increase its size.

The Gallery records a **964,672-byte net increase in Runtime persistent
requested allocations** while registering the two font files, two parsed faces,
and family. Of that, 947,348 bytes are the retained font-file copies; the
remaining 17,324 bytes are the net allocation delta for parsed face and
registration structures. This is allocator-requested live memory, not process
RSS or an isolated measurement of parser internals. Registered faces remain
owned by the Runtime until destruction; changing a theme binding does not
unload them.

An optimized TestUI specimen produced seven Newsreader shape-cache entries on
first use and remained at seven when the same family was selected again. The
test explicitly rasterized 28 specimen glyphs through the CPU raster path,
which allocated one 1024×1024 alpha atlas page (1,048,576 bytes) and no color
atlas page. This is a bounded sample, not total font atlas residency. TestUI
does not submit atlas textures to a GPU, so upload size and first presented
frame cost remain unmeasured.

Fifty-one optimized TestUI treatment-switch samples measured 14.24 ms median
and 19.54 ms p95 for the complete Gallery description step. This includes
application description and retained processing; it excludes native GPU
submission, synchronization, and presentation. It is not a native frame-latency
claim.

### Follow-up validation

| Check | Result |
| --- | --- |
| `odin test runtime` | Passed: 645 tests, including the weight/slant regression |
| Full Control Gallery TestUI suite | Passed: 22 tests, including the family-switch and footprint fixture |
| Optimized Gallery switch fixture | Passed: 51 samples; results above |
| Native Gallery build | Passed with the locally cached `odin-accesskit` checkout |
| Full `./tools/test.sh` entry point | Could not start: its dependency guard attempted to fetch pinned `odin-accesskit` revision `51b85cd3337a127eea4bad69522abc880df6b43e`, but GitHub DNS was unavailable. The local cached binding checkout is at `c66130c1b021e175a1dc2df5352f2218dea44372`, so the native build is not evidence against the exact locked dependency revision. |
| Physical native appearance review | Unavailable: the SDL process reported `SDL_Init failed ... The video driver did not add any displays`; no native window or screenshot was produced. |

The relevant test commands from the repository root were:

```sh
odin test runtime
odin test examples/08_control_gallery \
  -collection:alicorn="$PWD" \
  -collection:alikit="$PWD/.deps/alicorn-kit" \
  -collection:accesskit="$PWD/.deps/odin-accesskit" \
  -collection:accesskit_c="$PWD/.deps/accesskit/accesskit-c-0.23.1"
odin test examples/08_control_gallery -o:speed \
  -collection:alicorn="$PWD" \
  -collection:alikit="$PWD/.deps/alicorn-kit" \
  -collection:accesskit="$PWD/.deps/odin-accesskit" \
  -collection:accesskit_c="$PWD/.deps/accesskit/accesskit-c-0.23.1" \
  -define:ODIN_TEST_NAMES=main.test_gallery_theme_bound_display_families_preserve_identity_focus_and_semantics
```

The native Gallery build used these Alicorn and AliKit collections, the local
SDL3 linker flags from `pkg-config --libs sdl3`, and AccessKit's macOS static
library from `.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static`. The
tool runner could not validate the exact AccessKit source pin because it was
not present locally and GitHub DNS was unavailable; repeating the native
build against the exact pin remains outstanding.

The native build and successful TestUI checks establish consumer integration and
face selection. Hosted CI, an exact-pin native run, and a visual review of the
Paper and Hardware treatments remain acceptance follow-ups; no additional
typography API is proposed.
