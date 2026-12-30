# Styling foundation: expressive composition beyond color themes

December 29, 2026 · Foundation research for [#243](https://github.com/Carnival-Science/Alicorn/issues/243) and its P0 children [#244](https://github.com/Carnival-Science/Alicorn/issues/244) and [#246](https://github.com/Carnival-Science/Alicorn/issues/246). Research branch `research/issue-243-styling-pillar` at `7e9e07c5`.

This record precedes the earlier
[#244/#246 styling foundation](issue-244-246-styling-foundation.md) and the closed
[#245 composition study](issue-245-composable-styles.md) and ties them back to the
founder's question: *can an ordinary Alicorn application reach the visual quality of
the Control Gallery without its author becoming a component designer?*

## Bottom line

The typed foundation from #28–#37 / #34 is real and mature, and the Control Gallery
**already does the founder's "radical treatments"** — Ember, Paper, and Hardware change
typography, density, corners, control metrics, indicator and knob anatomy, materials,
and state-transition responses, not only colors — using a plain typed `Treatment_Spec`
struct passed to ordinary Odin procedures plus one registered `Style_Theme` per
treatment. The gallery is explicit that "nothing here is a styling framework."

The measured gap is therefore **not expressiveness of the machinery**, but **where
geometry, typography, and motion live**. Across all three reference consumers, *color*
is already centralized (semantic roles, JSON themes, a codegen compiler), while
*geometry, spacing, and type* remain per-component Odin literals that no theme can
reach:

| Consumer | Color centralization | Geometry/typography/motion |
| --- | --- | --- |
| Kit catalog | 12 of 14 components have zero hard-coded color; one `theme.json` reaches all. | ~90 metric/type literals in per-component `DEFAULT_OPTIONS`/`DEFAULT_STYLE`; no shared metrics package. |
| Scratchpad | 5 JSON themes → generated `Style_Theme`; ~7 intentional hard-coded colors. | 45 named `f32` constants across ~16 files, 234 inline `layout_style` specs; fonts and motion outside the JSON format. |
| Punks | 15 core roles + 18 tokens + 3 extension roles in one 156-LOC file. | ~40 geometry literals, zero typography in the theme, gradients/shadows/playhead hard-coded. |

A "coherent alternative theme" today can repaint and re-material an application in
roughly one JSON file, but it **cannot restate spacing, shape, or type** without
touching per-component Odin. That is the frontier #244 (typed generic properties) and
#246 (named styleable anatomy) must address. #245 is already settled **NO-GO**: plain
typed Odin functions give reusable fragments and explicit contexts, and no evidence
showed a generic composition API reduces authoring work.

---

## 1. Current-state styling inventory

### 1.1 The typed core (runtime.odin and companions)

* **`Style_Theme`** (`runtime/runtime.odin:1140`) is an immutable, ID-registered value:
  `colors[STYLE_COLOR_ROLE_COUNT]` (17 roles), `font_families[Font_Role]`,
  `button_recipes` (a `Button_Recipe_Set` of 6 variants), `checkbox_recipe`,
  `slider_recipe`, `text_field_recipe`, `scrollbar_recipe`, `control_metrics`,
  `motion_policy`, token arrays (`color_tokens`, `length_tokens`), core→token indices,
  extension color/length role bindings, and `Style_Token_Provenance` arrays. A theme is
  registered once and replaced by ID with a generation counter, so same-ID replacement
  invalidates only regions described under that theme
  ([#232](docs/themes.md#staging-a-replacement-across-runtimes)).
* **`Style_Environment`** (`runtime.odin:1188`) is the scoped, subtree-wide input:
  `theme`, `density`, `text_scale`, `accent`, and `Accessibility_Appearance_Preferences`.
  `style_environment_push`/`pop` scope it; zero values mean "inherit."
* **Dependency domains** (`Style_Domain`: Metrics, Typography, Paint, Material,
  `runtime.odin:1237`) plus per-node `Style_Generations` and
  `style_environment_changed_domains` (`runtime/style.odin:8`) give each cached product
  (measurement, shaping, paint, material) an exact, minimal invalidation input. Color-only
  changes stay paint-only; `text_scale` invalidates measurement and typography but not
  layout; `density` invalidates metrics.
* **Semantic color roles** — 17 core (`Style_Color_Role`, `runtime.odin:844`) plus
  namespaced extension roles (`Style_Extension_Color_Role_ID`, hashed namespace+name in
  `runtime/style_tokens.odin`). The `Semantic_Surface_Color_Role` union
  (`runtime/style_surface.odin:5`) lets either drive a composed surface.
* **`Semantic_Surface_Style`** (`runtime/style_surface.odin:39`) is the per-node surface
  override: role/gradient, fill override, stroke + placement, `Surface_Shape`, material +
  physical height + material group, backdrop effect. Lives in a sidecar, not `Node`.
* **Typography** — `Text_Style` (`runtime.odin:1260`) = font_weight (OpenType `wght`),
  font_size override, overflow (Wrap/Clip/Ellipsis), slant; `Font_Role` = UI, Monospace,
  Display only; families theme-bound. **No line-height field.** Fonts load per family
  with authentic italic/oblique faces and fallback chains (`runtime.odin:757`).
* **Spacing** — `Control_Metrics` (`runtime.odin:1130`) carries preferred height, minimum
  hit height, and content padding for Button/Checkbox/Slider/Text_Field; the text field
  adds a `horizontal_inset`. `Style_Length` tokens + length roles exist but are
  **not** consulted for control geometry — only apps read them (Punks does).
* **State recipes and transforms** — `Checkbox_Recipe`, `Slider_Recipe`,
  `Text_Field_Recipe`, `Scrollbar_Recipe`, and `Button_Recipe` decompose each control
  into semantic parts (box/checkmark/label/focus; track/fill/thumb/label; surface/text/
  border/selection/caret; track/thumb/corner). Each part carries a
  `Control_Part_Transform` (`runtime/style_control_recipes.odin:8`) = surface/text/border
  role + mix factor, composed in the documented selected → hovered → pressed → disabled
  order. Focus is a separate role + `Focus_Indicator_Mode` (Always/Keyboard_Only).
  `Style_Control_States` (`runtime.odin:945`) is the shared bit set. **Transforms are
  color-mix only** — no geometric, typographic, or motion change per state.
* **Buttons already reach into P1.** `Button_Recipe` carries `state_visuals`
  (`Button_State_Visuals`: per-state decorative opacity + translation) and
  `state_transitions` (`Button_State_Transitions`: per-state surface/opacity/translation
  `Style_Transition` policies), plus `rest_surface`/`pressed_surface` material treatments.
  This is already generalized state→motion binding for one control.
* **Motion** — `Motion_Theme_Policy` (`runtime/motion_math.odin:40`) sets translation/
  opacity/surface-color response configs and a reduced-motion policy (Snap / Opacity_Fade),
  theme-owned with legacy fallback.
* **Materials** — `Style_Material` (Flat / Analytic_Relief; bevel, inner/outer shadow,
  bounded params, `runtime/material.odin`), plus `style_material_accessibility_variant`
  that bumps bevels under increased contrast and drops translucent shadows under reduce
  transparency.
* **Surfaces and shapes** — `Surface_Shape` (Rectangle, Rounded_Rectangle,
  Rounded_Rectangle_Per_Corner, Line, Connected_Tab, Circle, Arc, Cubic_Bezier,
  `runtime/paint_types.odin:129`); `Pointer_Hit_Shape` (Bounds/Circle) keeps decorative
  shape separate from hit/layout geometry.
* **Custom drawing** — `Custom_Surface` + `GPU_Surface` (`gpu_surface_drawing.odin`)
  for retained geometry uploads, plus `ui.surface`/`ui.panel`/positioned children and an
  experimental `ui.canvas`. `ui.gpu_surface` exposes the same path publicly.
* **Named visual parts** — `visual_part_attach` (`runtime/visual_parts.odin:10`) labels an
  already-described node as a part of an owner, with owner-state visibility policies
  (Always, Owner_Hovered, Owner_Selected_Or_Hovered, Owner_Not_Hovered, Owner_Focus_Visible,
  Owner_Pressed, Owner_Selected). Only Button exposes the rich states. Parts are paint +
  diagnostic identity only: they never synthesize nodes, set layout/appearance/input, or
  add semantics.
* **Accessibility adaptation** — `Accessibility_Appearance_Preferences`
  (increased_contrast, reduce_motion, reduce_transparency, differentiate_without_color)
  observed from the host (`style_root_accessibility_observation_set`, `runtime/style.odin`),
  `text_scale` threaded into measurement/shaping, material variants, and contrast/non-color
  states resolved at paint time. `Style_Appearance_Revision` (`runtime.odin:1203`) is the
  equality token for app-owned appearance caches.
* **Provenance** — `style_explain` (`runtime/style_inspection.odin`) and
  `Style_Provenance`/`Computed_Style` (`runtime.odin:1012`) retain semantic inputs (theme,
  accent, variant, state bits, accessibility bits, signatures) and resolve each field to a
  typed origin.

### 1.2 The authoring/compiler surface

* **JSON frontend** (`theme/json_frontend.odin`, 41KB) accepts a strict, DTCG-inspired
  subset (schema 1, contract `0.2`, `extends: "alicorn.base"`): color tokens + aliases,
  dimension tokens, core/extensions role bindings, materials, and a narrow recipe field
  (`button.tab.selected_indicator_role`, `states.hovered.surface_mix`). It is **not** full
  DTCG and **not** a general style language.
* **Compiler + runtime adapter** (`theme/theme.odin`, `theme/runtime_adapter.odin`) turn
  the parsed document into a `Style_Theme`. **Preview** (`theme/preview.odin`) renders a
  bounded preview.
* **Codegen CLI** (`tools/theme/main.odin`) has `check`, `explain`, and `compile`
  (`compile … --output --symbol`) which emits a ready Odin file building a full
  `Style_Theme`. This is what Scratchpad's `style_*_generated.odin` files are, each headed
  `// Generated by alicorn theme compile; do not edit.`
* **Live editing** — `theme/preview` and the #252 typed-style reload record; Scratchpad
  layers `installable_themes.odin` (runtime compile + `style_theme_replace_prepare/commit`)
  and `live_theme.odin` (file watcher) on top. Hot reload is color/material/reload only.

### 1.3 What is typed vs ad hoc

| Concern | Typed and theme-owned | Ad hoc / component-owned |
| --- | --- | --- |
| Color | 17 core + namespaced extension roles, tokens, provenance | Two hard-coded backdrops in Kit; ~7 intentional colors in Scratchpad (DAG lanes); ~9 literals in Punks |
| Spacing / metrics | `Control_Metrics`, text-field inset, `Style_Length` tokens | ~90 literals (Kit), 45 constants + 234 inline specs (Scratchpad), ~40 literals (Punks); `Style_Length` is not consumed by control geometry |
| Typography | `Text_Style`, `Font_Role` (3 roles), theme-bound families | **No line-height**; fonts absent from JSON; Scratchpad fonts live in `preferences.json` outside the theme; Punks has no theme typography at all |
| Density | `Style_Environment.density` scalar scaled into control metrics | A single multiplier, not a spacing scale; no per-metric table |
| Text scale | `Style_Environment.text_scale` → reflow + shaping | Scattered manual re-scaling in consumer layout code (Punks `audition_layout`) |
| States | color-mix transforms + focus mode; Button state visuals/transitions | Button-only; no geometric/type state treatment for other controls |
| Motion | `Motion_Theme_Policy`, retained motion | Button-only state transitions today |
| Materials | `Style_Material` + a11y variants | Issue-248 effects are private renderer capability, no public API |
| Shapes | `Surface_Shape`, `Pointer_Hit_Shape` | Compound/layered effects #247/#248 deferred; a public materials/gradients API does not exist yet |
| Parts | `visual_part_attach`, owner-state visibility | No stable cross-component part vocabulary; per-consumer part IDs and coverage is partial (7/14 Kit components) |

---

## 2. Customization cost on the three consumers

Measured December 29, 2026 against the current checkouts: Kit catalog (in-repo `kit/`),
Scratchpad (`C:\Users\saman\dev\scratchpad`, frontends in `frontends\alicorn`), and Punks
(`C:\Users\saman\dev\punks-experiment`, UI in `punks-standalone\odin`).

### 2.1 Kit catalog (14 components, ~6,000 component LOC)

Two coexisting patterns. **Themed** (10 components — radio_group, segmented, progress,
sidebar, menu, dialog, table, data_grid, notices, scroll_area) export a typed `Recipe`
struct of extension color-role IDs + a small `Style` struct, plus `theme_contract_*`
procedures; their colors are reachable from `theme.json`. **Copyable** (4 components —
command_palette, icon_picker, tree_view, palette_parts) have no `Recipe`/`theme_contract`
and consume style only through `Options`/`Appearance` and core roles.

* Colors are ~90% centralized: 12 of 14 components have zero color literals; the two leaks
  are backdrop scrims (`dialog.odin:439`, `command_palette.odin:537`).
* Metrics are 100% per-component: ~90 metric/typography literals sit in each
  `DEFAULT_OPTIONS`/`DEFAULT_STYLE`/`options_resolve`. No shared spacing/type scale.
* Theme plumbing is copy-pasted verbatim: a near-identical ~40-line block
  (`role_requirement` + `theme_contract_default/check/satisfied/missing_required` + a local
  hash + semantic-ID helpers) repeats across 10 files, ~400 LOC of duplication that differs
  only in role names.
* Parts coverage is partial: 7/14 attach `visual_part` roles; 6/14 have a `*_parts_test`.
  The `theme_contract` (103 LOC) is a bounded, allocation-free setup-time validator only.
* `theme.json` ships for 8/14 examples.

| Task | Cost today |
| --- | --- |
| (a) Restyle one component | Color-only 20–40 LOC + 1 JSON; geometry+typography+state ~30–80 LOC through the parts/draw seam (see `examples/selection_styles`), or 40–90 LOC editing the component. |
| (b) Coherent theme | Colors: ~1 JSON + 0 component LOC. Full (metrics+type+states): ~350–700 LOC new shared metrics module + rewiring all 14 + test updates. |
| (c) Mix a custom component | 20–60 LOC one-off (parts + namespaced IDs), or reuse the ~230-LOC typed-recipe compositor from the pilot. |

### 2.2 Scratchpad (~200 production .odin files; 5 JSON themes)

The most mature built-in theming pipeline. Five JSON themes (73–326 LOC) compile through
the Alicorn CLI into `style_*_generated.odin` (164–293 LOC each) embedding a full
`Style_Theme`. `installable_themes.odin` (1166 LOC) compiles user themes on a worker and
hot-swaps them; `live_theme.odin` (321 LOC) is a dev file-watcher; `theme_preferences.odin`
persists the choice.

* A theme sets colors (18 core + ~19 `app.scratchpad.*` extension roles), one material
  (paper), and one recipe field (workbench). **No theme sets a dimension, font, or motion
  value**; generated `length_tokens` is always empty.
* Custom surfaces (`pinned_surface`, `workbench_surface`, `settings_surface`,
  `main.odin`, `find_search_ui`) are theme-aware for color/material but carry their own
  geometry constants.
* Duplication is almost entirely spacing: 45 named `f32` constants across ~16 files and 234
  inline `layout_style` specs; only ~7 genuinely hard-coded colors (DAG branch lanes +
  two backdrop fallbacks).

| Task | Cost today |
| --- | --- |
| (a) Restyle one component (e.g. editor gutter) | Color: 1 token edit in 1 JSON, 0 Odin. Gutter width: edit a proc in `editor_rendering.odin`. |
| (b) Coherent theme | 1 JSON (40–90 lines) + 2 Go lines in the dev tool (built-in) or drop the file + Reload (user); no new Odin. |
| (c) Mix a custom component | Use existing roles in the component's paint paths; geometry stays local; a bespoke color needs a new extension role in every theme's JSON. |

### 2.3 Punks (~3,457 non-test app LOC; 16 files)

A single `Style_Theme` in `appearance.odin` (156 LOC): 15 core roles overridden, 18 color
tokens + 3 length tokens with provenance names, 3 extension color roles
(`waveform_peak`/`waveform_quiet`/`active_status`), 3 extension length roles
(`workspace_inset`/`pane_gap`/`deck_inset`), 1 visual part (`selection_rail`), 2 relief
materials, and a slider/button recipe. **No font configuration anywhere.**

The expressive custom controls are genuine custom drawing: `waveform.odin` (385 LOC)
wraps a stock slider plus two `geometry_surface` nodes fed by retained GPU geometry
(`GPU_Surface_Line_Segment`/`Filled_Circle`); `deck.odin` (352 LOC) layers `surface_begin`
parts (face, rings, progress arc, glyphs) and reaches for the experimental issue-248
gradient/shadow APIs; `thumbnails.odin` is already fully theme-fed.

* The waveform and status dot are genuinely theme-driven via extension roles; the deck's
  gradients/shadows/amber playhead and most geometry are hard-coded.
* ~9 hard-coded color literals, ~40 geometry literals, and three divergent inset fallbacks
  (14 vs 10 vs 12) show the ad-hoc cost of a second identity.
* Host text scale is read (via `style_root_accessibility_observation_get`); reduced motion
  is tested but not read in production; no contrast/dark-mode path.

| Task | Cost today |
| --- | --- |
| (a) Restyle one component | Waveform: small (2 role values) but ~5 edits to make playhead/geometry theme-aware. Deck: ~30–50 LOC. |
| (b) Coherent identity | Colors 50–80 LOC; typography **impossible without new capability** (no fonts in the theme); geometry 150–250 LOC across 6–7 files. |
| (c) Mix the waveform into a themed app | ~120 LOC of its 385 (the theme-aware parts reuse `waveform_peak`/`waveform_quiet` + core fallbacks). |

### 2.4 The Control Gallery is the existing "style laboratory"

`examples/08_control_gallery` already satisfies the founder's shared acceptance fixture in
miniature: `treatments.odin` defines `Treatment { Ember, Paper, Hardware }` and a typed
`Treatment_Spec` (title/heading/body/label/caption sizes and weights, font roles and
slants, uppercase, page/padding/gaps, nav metrics, panel/control/plot radii, indicator
anatomy Bar/Underline/Led, knob anatomy Value_Arc/Hairline_Dot/Skirted_Pointer, materials,
state transitions). Each treatment is one registered `Style_Theme` **plus** a spec the
gallery's own Odin helpers read. `main.odin` (47KB) plus `workbench.odin`, `rotary.odin`,
`parts.odin`, `motion_themes.odin` carry the application.

The gallery proves the vision is reachable with ordinary Odin — but the `Treatment_Spec`
is gallery-local, not a reusable public vocabulary, and the acceptance fixture does not yet
run the same controls under all three skins with the formal source-diff / parity / DPI /
idle measurements the issue demands.

---

## 3. Gap analysis against the founder's investigation list

1. **Typography and spacing defaults.** Typography is typed and theme-bound for *roles*
   (three `Font_Role`s, weight, size, slant, overflow), but there is **no line-height
   field** and no theme-level typographic scale (the gallery hard-codes its own five-size
   `Treatment_Spec`). Spacing has `Control_Metrics` and `Style_Length` tokens, but
   `Style_Length` is **not consumed by control geometry**; there is no spacing scale and no
   density table. *Gap: a coherent alternative theme cannot restate type or spacing.*
2. **Semantic color roles.** Strong: 17 core + namespaced extension roles + tokens +
   provenance, consumed nearly everywhere. Minor leaks (two backdrops) are easy to close.
   *Gap: no *gradient*/material public authoring surface; only the paper material is
   reachable from JSON.*
3. **Density and interface scaling.** `text_scale` is a first-class reflow input;
   `density` is a single scalar into control metrics. *Gap: a single multiplier is not a
   spacing system; consumers (Punks) hand-multiply their own layouts by text scale.*
4. **Composable styles / variants.** `Button_Variant` (6) + per-control recipes are typed
   and theme-owned. #245 settled that named fragments and contexts are best done with
   plain Odin functions; no generic composition API. *Gap: variants are enum-fixed — an
   author cannot add a named variant without editing the recipe family or writing their own
   functions; that may be exactly right.*
5. **Interaction states.** Typed and themable for hover/focus/pressed/disabled, but the
   transform is **color-mix only**. Buttons add decorative translation/opacity and
   state→motion; other controls do not. *Gap: state cannot change geometry, typography, or
   layered structure; non-Button controls lack a visible selected/reveal vocabulary.*
6. **Motion defaults.** `Motion_Theme_Policy` is theme-owned with reduced-motion policy and
   legacy fallback. *Gap: generalized state→motion binding exists for Button only; P1
   (#249) is to prove it generalizes without renderer cost.*
7. **Custom drawing.** Retained `GPU_Surface` geometry, `Surface_Shape` primitives,
   `ui.surface`/`panel`/custom presentation, and experimental `ui.canvas` are all present;
   Punks' waveform/deck and the gallery's knobs exercise them heavily. *Gap: issue-248
   gradients/shadows remain renderer-private with no public API (matches the "no public API
   until a consumer needs one" stance) — the deck currently bypasses it.*
8. **Accessibility preference adaptation.** Complete input side
   (contrast / reduce motion / reduce transparency / differentiate-without-color, plus text
   scale) with material variants and region appearance revision. *Gap: consumers are
   inconsistent — Scratchpad is good, Punks reads only text scale and does not read reduced
   motion/contrast in production.*

---

## 4. Experiment designs for the P0 children

### #244 — typed generic style properties (OPEN)

**Question being tested:** can a small typed vocabulary (width/height constraints,
padding/gap, font role/size/weight, fill/stroke/radius, a material reference) control the
existing lay out/typography/paint facilities *without* expanding each widget's private
recipe?

*What it changes in today's code:* the candidates already exist as types —
`Layout_Style` (padding/gap/size), `Text_Style` (weight/size/slant), `Font_Role`,
`Semantic_Surface_Style` (fill/stroke/shape/material), `Control_Metrics`. Today these are
set per widget with ordinary typed arguments; the experiment asks whether a *single*
resolved style value, with theme-default fallback and per-field provenance, removes
per-component geometry literals.

*Bounded experiment:* define one closed `Item_Style`-like struct (metric + surface +
typography + indicator fields) in consumer code — **not** in the runtime — and resolve it
against theme defaults with `style_explain` provenance. Apply it to two controls that do
not share code: AliKit Radio Group/Segmented (already the #244/#246 pilot in
`kit/examples/selection_styles`) plus one non-selection consumer — Scratchpad chrome
(e.g. the settings-navigation category buttons) or a Punks control (the waveform's
readout). Show materially different typography and geometry through the style, not a
component rewrite. Carry the property→domain matrix: padding/gap/font-size → Metrics and
Typography; fill/stroke/radius → Paint; material → Material.

*Headless capture plan:* retain the owner, keyboard/pointer/semantic activation, and
`testui` acceptance; compare the two treatments under the same values; assert unchanged
built-in defaults and legacy-theme parity at DPI 1×/1.25×/1.5×/2× and 150% text scale;
measure stage counters (layout visits, shaping requests, paint visits), allocations, and a
settled idle (zero work). Include a fresh-runtime oracle (#106) and a negative control
(missing invalidation). The Scratchpad `settings-navigation-styles` Metal readbacks and
the gallery's treatment PNGs are the existing visual baseline; native captures close the
remaining gap.

*GO/NO-GO:* GO only for the smallest demonstrably useful property set (probably:
padding, gap, font size/weight, radius, fill/stroke roles, material). NO-GO for a catch-all
property map, a mandatory layout DSL, or widening theme JSON formats to look general.

### #245 — named recipes / fragments / contexts (CLOSED, NO-GO)

Settled November 27, 2026 in
[`issue-245-composable-styles.md`](issue-245-composable-styles.md). Named Odin procedures
already give reusable fragments, explicit contexts, and field provenance with no runtime
API; the full-file pilot grew from 195 to 479 lines without a clean authoring-only win.
**No further experiment is planned.** Reopen only if #244/#246 produce a concrete authoring
case that typed functions cannot handle.

### #246 — named styleable component anatomy (OPEN)

**Question being tested:** can the same behavior and public parts support radically
different visual anatomy (minimal / hardware / paper) where a style supplies or omits
decorative layers?

*What it changes vs existing `visual_part_attach` / `visual_part_core` machinery:* today
parts are per-consumer identities with partial coverage (7/14 Kit components), owner-state
visibility is rich on Button only, and parts never synthesize nodes. The experiment asks
for a **stable namespaced part-style contract** with explicit ownership, typed properties,
and optional decoration slots (track, handle, indicator, label, border, focus cue, icon,
overlay), while distinguishing layout-bearing parts from paint-only layers and keeping
labels/hit geometry/keys/semantics component-owned.

*Bounded experiment:* take one behavior pair the pilot already runs — Radio Group +
Segmented Control — and render minimal, hardware, and paper variants by attaching typed
properties to named slots; then repeat against AliKit Progress (already has independent
linear/ring anatomy with one semantic owner) to prove anatomy variance outside the
selection-control family. Confirm a decorative part never becomes a second focusable/semantic
node; preserve keys, accessible names, roles, and the single focus stop.

*Headless capture plan:* `testui` pointer/keyboard/semantic activation, focus/disabled/
selection parity, removal/reorder continuity, reduced-motion/contrast/non-color cues,
fractional-DPI screenshots at multiple scales, inspector part provenance, and no idle
wakes; compare against a fresh runtime (#106). Measure source diff/LOC for each treatment
vs a direct manual implementation.

*GO/NO-GO:* GO only if the named slots reduce authoring work and two unrelated consumers
justify the seam. NO-GO if code-owned parts remain equally expressive and clear; no
component framework, no style-driven behavior, no automatic semantic-tree generation.

---

## 5. Recommendation

### Ordered plan

1. **#246 first — stable named anatomy, because it supplies the identity seam #244 needs.**
   Standardize the *names and ownership* of visual parts (not a framework): a fixed
   slot vocabulary with namespaced IDs for the parts-based kit components (toggle/radio/
   segmented/progress/menu), explicit "layout-bearing vs paint-only" classification, and
   optional decoration slots. Prove minimal/hardware/paper anatomy on Radio+Segmented and
   Progress with one semantic owner each. This is low-risk (paint + identity only) and
   unblocks typed properties targeting.
2. **#244 next — the smallest typed property set, resolved against theme defaults.**
   Prototype padding/gap, font size/weight, radius, fill/stroke roles, and a material
   reference as one resolved value with `style_explain` provenance, applied at the part
   names from (1). Keep it in consumer code (`kit/examples` or Scratchpad) until two
   consumers and the DPI/idle evidence justify a runtime seam. This is the bulk of the
   "geometry/typography reachable from a theme" win.
3. **#245 stays closed.** Do not extract a composition API; keep fragments as typed Odin
   functions. Revisit only on a concrete counter-case.
4. **P1 later, measured-first.** Compound shapes/layered effects (#247/#248) and
   generalized state→motion (#249) should be re-examined only after #244/#246 land and only
   where the renderer cost is measured, not bootstrapped into an API. Buttons already carry
   state transitions and materials, so the risk is scope, not capability.

### Architectural constraints to preserve

* **No CSS-like system, no cascade, no new styling language** until an experiment proves
  need. Ordinary Odin only; typed IDs compiled/validated outside frames.
* **Deterministic precedence** and retained computed results with exact provenance; no
  per-frame string lookup, selectors, or unbounded inheritance.
* **Distinguish decorative geometry from hit/layout geometry**; keep the cheap flat path
  cheap; color-only updates do not relayout; motion-only samples avoid describe/reconcile/
  layout; unchanged style and settled animations request no work.
* **Keep environment small**; #232 appearance validity is a prerequisite for region-cache
  integration.
* Preserve typed theme + JSON + codegen authoring path, legacy defaults and compatibility,
  accessibility, text scale; honor #104/#105 as evidence-based NO-GOs.

### Measurement harness

* **Headless captures:** `testui/capture` (WebGPU and SDL_GPU retained-paint readbacks +
  native screenshots) and `kit/tools/capture_catalog.ps1`; fractional-DPI readbacks at
  1×/1.25×/1.5×/2×, 150% text scale, increased contrast, reduce transparency.
* **Code metrics:** source diff/LOC per treatment, manual-vs-styled LOC, duplicated styling
  decisions (recount the ~90 Kit literals, 45+234 Scratchpad constants/specs, ~40 Punks
  literals), and the theme-plumbing copy-paste (~400 LOC in Kit).
* **Pipeline work:** layout visits, shaping requests, paint visits, allocations, submission
  counts, and settled idle proofs; the #190/#229/#245 harnesses and #106 fresh-runtime
  oracle; keep the negative controls (unchanged-input, missing invalidation).

### Honest risks

* The `Node` record size tripwire is already at/over budget (2,096 vs 2,048 bytes) on
  master; any per-node styling must continue to use sidecars, or the budget must move.
* The real frontier is not a new language but *consensus on where geometry/type/motion
  live*; getting that wrong risks a parallel metrics system that duplicates the existing
  `Layout_Style`/`Text_Style`/`Control_Metrics`.
* Kit's theme plumbing is duplicated per component; extracting a shared helper is tempting
  but needs the two-consumer rule — generalize only what Radio+Segmented **and** one
  unrelated component both use.
* Consumer skew: Scratchpad is way ahead (JSON + codegen + live reload) while Punks has no
  typography or theme switch; experiments must not over-fit Scratchpad.
* Private renderer effects (issue-248 gradients/shadows) tempt the Punks deck; keep them
  renderer-private until a public API is justified by measurement.

### What this changes about the roadmap

The founder's sequence already exists in the repo and its evidence is consistent with it:
#247/#248/#249 are deferred pending #244/#246. The one update is that #245 is closed
(NO-GO), so "start with #244–#246" is now effectively "#246 and #244, in that order, with
#245 recorded and set aside."

Sources: [`runtime.odin`](../../runtime/runtime.odin) ·
[`style_control_recipes.odin`](../../runtime/style_control_recipes.odin) ·
[`style_surface.odin`](../../runtime/style_surface.odin) ·
[`style_tokens.odin`](../../runtime/style_tokens.odin) ·
[`material.odin`](../../runtime/material.odin) ·
[`visual_parts.odin`](../../runtime/visual_parts.odin) ·
[`motion_math.odin`](../../runtime/motion_math.odin) ·
[`paint_types.odin`](../../runtime/paint_types.odin) ·
[`themes.md`](../themes.md) · [`recipes.md`](../recipes.md) ·
[`tools/theme`](../../tools/theme) ·
[`examples/08_control_gallery`](../../examples/08_control_gallery) ·
[`kit/examples/selection_styles`](../../kit/examples/selection_styles) ·
[`issue-244-246-styling-foundation.md`](issue-244-246-styling-foundation.md) ·
[`issue-245-composable-styles.md`](issue-245-composable-styles.md).
