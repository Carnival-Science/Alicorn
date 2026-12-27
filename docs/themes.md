# Typed themes

Alicorn's theme compiler is a small design-token compiler, not a runtime
stylesheet engine. It compiles source values, aliases, and semantic-role
bindings into immutable typed arrays. The runtime resolves those values by
theme-local numeric IDs; it does not parse files or look up token strings while
describing a frame.

## Ownership and identities

- Alicorn owns the fixed `Style_Color_Role` vocabulary used by built-in
  components.
- Application and vendor roles use qualified names such as
  `app.editor.current_line` and `vendor.audio.meter.hot`; they do not extend
  Alicorn's core enum.
- Color and length token IDs are distinct and local to one compiled theme.
  After an explicit runtime theme replacement, re-resolve token IDs from the
  accepted compiled snapshot rather than retaining IDs across generations.
- Extension-role IDs are typed, namespaced hashes. The compiler rejects a
  collision among roles of the same type instead of letting one binding win.
- The runtime retains one `Computed_Style` entry per resolved node in a
  Runtime-owned sidecar map, keyed by `Node_ID`; the retained `Node` stays under
  its byte budget. Button, Checkbox, Slider, Text Field, Scrollbar, and
  Semantic Surface results share exact dependency-domain snapshots and
  semantic input signatures.
  Scope changes advance only affected nodes; cache hits reuse the resolved
  payload and its provenance. Retirement and runtime destruction release the
  corresponding sidecar storage.
- Button, Checkbox, Slider, Text Field, and Scrollbar recipes depend on Paint.
  An opt-in Button surface treatment also depends on Material.
  Semantic Surface resolution depends on Paint for its role color and Material for its shape,
  material, optical height, and group. Material registrations are immutable;
  theme snapshots change only through explicit `style_theme_replace`.
  Recipe/state/theme identity is part of the
  computed-style signature, and semantic-surface description changes are
  hashed into its signature and advance their respective domains.
- Theme and accent changes schedule Paint only; immutable opt-in Button
  treatments are selected with the recipe and never invalidate measurement.
  Built-in widgets do not implicitly consume theme lengths
  as geometry, but applications can pass an explicitly resolved logical length
  through `style_metric`; the #28 fixture and Scratchpad's editor-padding
  dimension exercise that Metrics → Layout seam. Theme lengths do not implicitly
  change typography or material selection. Text scale still advances Metrics
  and Typography for its scoped subtree, while color-only recipe caches remain
  valid. Optional authored token names, immediate alias edges, and qualified
  extension-role names are copied into registered themes for inspector output;
  source spans and parser structures remain compiler-only. These names are
  diagnostic metadata, not runtime lookup keys.

Application-owned caches that store resolved appearance values can compare
`style_appearance_revision(rt)` for equality within that Runtime. The token
includes the current theme's content generation and resolved style environment,
and remains stable while those inputs remain unchanged. Keyed regions retain this snapshot in
sparse runtime storage: a changed snapshot re-describes that region, while an
unchanged logical and appearance revision preserves subtree reuse. A same-ID
theme replacement advances the selected theme generation so cached region
values can be recomputed without laying out unrelated retained content. This
is an equality token, not an ordered clock or a replacement for the application's
own content revision.

Recipe inheritance, typed fragments, and explicit style contexts remain
outside the theme contract. A private Button prototype and an external AliKit
selection example test explicit typed contexts through ordinary Odin; neither
adds an Alicorn runtime context scope. A distinct non-selection consumer and
clear authoring benefit are still needed before extraction. See the
[#245 composition record](research/issue-245-composable-styles.md) for the
precedence model and public-API decision.

## Third-party component roles

Reusable components should use namespaced extension roles and state their
theme contract explicitly. Validate required and optional role bindings once
after registering a theme and again after replacing it; do not resolve role
names during every frame. A missing required role should name the role and
leave a visible setup error. A missing optional role should use a documented
component fallback.

A component may ship a small default theme source beside its package and embed
it with Odin's `#load`, so consumers do not depend on the process working
directory. The application can copy those token and role definitions into its
theme, override token values, and add application-specific roles. Per-instance
customization should refer to typed roles and explicit component options rather
than hard-coded colors or recipe forks. See the [third-party Mode Rail
example](../examples/11_third_party_component/README.md).

## Surfaces outside the root

Menus, popups and dialogs are described after the ordinary root closes. Each starts
in the style environment it belongs to, looked up again in every description so a
live theme change reaches an open surface:

| Surface | Environment |
| --- | --- |
| Context menu | The control it was opened on. For a pointer menu, whatever is under the pointer, even when focus is elsewhere; on the window's background, the application's |
| Text editing menu | The text field |
| Select popup | The Select |
| Modal dialog | The application's, when one outermost scope covers the whole root. Otherwise the default |

`style_environment_push` inside an open menu or dialog overrides it as usual.

## Accessibility appearance inputs

`Style_Environment.accessibility` carries normalized visual preferences from
the application or host. Set `accessibility_set=true` when pushing the value;
this lets an explicit all-false value reset an inherited scope. The existing
`Style_Environment.text_scale` is the normalized user/host text scale and
continues to invalidate Metrics and Typography. Accessibility appearance state
is separate from `Semantic_Node`: it never changes semantic role, name, value,
actions, or state.

Increased contrast resolves text and structural roles to stronger ink/boundary
colors, thickens focus and structural outlines, and strengthens analytic
material bevels. Built-in control recipes run a final text/focus/indicator
contrast fallback after theme transforms, so choosing an unusual custom role
cannot erase these required signals. For opaque resolved control surfaces, the
fallback targets at least 4.5:1 for control text and 3:1 for focus/selection
indicators; translucent themes can pair increased contrast with reduced
transparency for the same visible contrast guarantee.
`differentiate_without_color` adds an underline to selected
buttons; Checkbox marks remain glyph-based and Slider values remain marked by
the outlined thumb. Reduced transparency makes semantic theme surfaces opaque
and removes analytic materials' translucent outer shadows. Preference-adapted
materials are immutable, cached variants in the Runtime material registry, so
re-describing a surface does not append an unbounded series of duplicates.

Ordinary Button recipes can opt focused, selected, hovered, pressed, and
disabled states into independent transitions for the compatible surface fill,
opacity, and decorative translation through `Button_Recipe.state_transitions`
and `state_visuals`. Timed properties use `.Linear` or `.Ease`; spring
properties reuse Alicorn's retained `Motion_Config` response. The default
zero-duration Timed policy is unspecified during precedence lookup; use
`.Immediate` to snap and mask lower-precedence state policies. Fill
interpolation is limited to compatible flat, opaque fills with unchanged text
and geometry; accessibility contrast preferences can force an immediate
result. Decorative
translation changes paint only, not layout, hit testing, or accessibility
bounds. These tracks share the ordinary retained motion owner, clock and host
scheduler. Timed opacity and translation compose with explicit `ui.motion`;
spring style responses use the same property response slot and yield it when
explicit motion retargets. Gradients, shadows and scale are not animated by this
API. The legacy `hover_fill_transition` remains supported for existing recipes.
`reduce_motion` is retained and inspectable, and changing it advances the
Material dependency used by the affected control and snaps its active
transitions; it does not flatten static relief. Applications can also pass
normalized values through `Style_Environment` for a manual scoped override.
Both SDL3 hosts (the SDL_GPU reference host and the hosted SDL3/WebGPU path)
consume the shared detection in `alicorn:host/sdl3/appearance` and listen for
platform change notifications. Windows provides increased contrast, reduced
motion, reduced transparency, and the system text scale from `UISettings`;
macOS provides all four boolean accessibility preferences but no corresponding
general text-scale value in this adapter. The Windows text scale is normalized
to Alicorn's `text_scale` input (the native setting ranges from 1 to 2.25).
Notifications are coalesced into a host-only wake; the host rereads the
snapshot on its event loop and updates the persistent root appearance only when
a supported value changes. The runtime applies the reported factor uniformly to
its text products; Windows documents more nuanced scaling behavior across
different text sizes, so this does not exactly reproduce how Windows UI
frameworks scale each text style. Failed or unsupported native queries
preserve the last known value rather than turning it into `false` or resetting
the scale. Linux currently uses the default appearance and text scale and has
no native preference monitor; light/dark still comes from SDL's system theme.

The browser host reports contrast (including forced colors), reduced motion,
reduced transparency and the browser's default text size, live and without page
script. There is no browser feature for non-color cues, so that field stays
unknown. Every windowed host also reports whether the user prefers light or dark;
read it with `system_color_scheme` and choose a theme, as the
[guide](guide.md#follow-the-users-appearance-settings) shows. The
[#310 record](research/issue-310-host-appearance.md) has the complete table and
explains how text size relates to page zoom.

The host base contains the normalized text scale and
`Accessibility_Appearance_Preferences`, rather than a complete persistent
`Style_Environment`. `style_root_accessibility_observation_set` accepts the
platform's known preference fields and optional text scale between frames;
unknown scale observations preserve the last accepted value. The simpler
`style_root_accessibility_set` remains available for preference-only updates.
Normal scopes inherit the host values; applications can explicitly override
text scale or the complete accessibility bundle with
`style_environment_push`. These changes affect visual style dependencies only
and do not mutate semantic roles, labels, values, actions, or states. Windows
integrated menu/title-bar chrome consumes the same normalized increased-
contrast value. Native high-contrast system-palette integration remains
separate; Alicorn reports the system color scheme but never switches themes itself.

```odin
appearance := alicorn.Accessibility_Appearance_Preferences{
  increased_contrast=true,
  reduce_motion=false,
  reduce_transparency=true,
  differentiate_without_color=true,
}
scope := alicorn.style_environment_push(&ui, alicorn.Style_Environment{
  text_scale=1.15,
  accessibility=appearance,
  accessibility_set=true,
})
// Describe the themed subtree here.
alicorn.style_environment_pop(&ui, scope)
```

## Built-in control recipes

The built-in recipe families describe semantic visual parts; layout and input
geometry remain with their existing control APIs. `Button_Recipe_Set` supplies
explicit button variants; `Checkbox_Recipe` supplies box, checkmark, label, and
focus parts; `Slider_Recipe` supplies track, fill, thumb, label, and focus
parts; `Text_Field_Recipe` supplies the field surface, text, border, selection,
caret, and independent focus treatment; and `Scrollbar_Recipe` supplies the
track, thumb, and corner. Checkbox and Slider parts apply selected (checked
for Checkbox), hovered, pressed, and disabled transforms in that order. Focus
remains a separate overlay, so it does not erase the resolved state colors.

Theme source can sparsely override built-in Button variants. For example, a
selected tab underline can use the theme accent while other values inherit the
typed runtime default:

```json
"recipes": {
  "button": {
    "tab": {
      "selected_indicator_role": "accent"
    }
  }
}
```

Recipes primarily contain semantic color roles and state transforms.
`Text_Field_Recipe.horizontal_inset` is the exception: it sets the logical
horizontal content inset, which Alicorn scales by the active density and uses
consistently for shaping, clipping, pointer geometry, caret, selection, and
IME positioning. Checkbox and Slider parts resolve independently through the
same recipe vocabulary, so themes can change their appearance without
changing widget semantics. The strict JSON source currently authors
sparse Button variants and selected/hovered/pressed/disabled role transforms;
Checkbox, Slider, Text Field, and Scrollbar recipe authoring remains a typed
Odin setup API.

## Semantic surface composition

### Static two-stop gradients

`surface_begin` can opt into a bounded horizontal or vertical linear gradient.
The ordinary surface role or fill override is the first stop; the optional
`gradient` names a second core or namespaced extension color role. Both
endpoints use ordinary theme color tokens. Gradients are static paint: they do
not add a shader variant, texture, render target, render pass, or motion
schedule.

```odin
start_role := alicorn.style_extension_color_role_id("app.editor", "tab.start")
end_role := alicorn.style_extension_color_role_id("app.editor", "tab.end")

alicorn.surface_begin(
  &ui,
  alicorn.surface_extension_color_role(start_role),
  key="active-tab",
  style=alicorn.layout_style(width=160, height=44, padding=10),
  shape=alicorn.surface_shape_rounded_corners({top_left=10, top_right=10, bottom_right=0, bottom_left=0}),
  gradient=alicorn.surface_gradient_to(
    alicorn.surface_extension_color_role(end_role),
    .Horizontal,
  ),
)
alicorn.text(&ui, "Editor")
alicorn.surface_end(&ui)
```

Gradient roles must resolve in the active theme when the surface is described;
otherwise `surface_begin` reports a diagnostic and rejects the surface. The
renderer evaluates the color at existing rectangle, rounded-fill, or Circle
fan vertices. Rectangles remain six vertices; rounded and Circle fills retain
their existing tessellation and antialias fringe. Gradient coordinates follow
the translated, unclipped surface bounds; the existing clip/scissor is applied
afterward. The stroke remains an independent solid color. If an analytic
material is enabled on a rectangular or rounded surface, its existing relief
decoration is derived from the first stop.

Stop RGB values interpolate as sRGB-encoded channels, as CSS gradients do by
default.
Both stops must have exactly equal alpha; command opacity multiplies that
shared alpha once before the existing straight-alpha source-over blend.
Unequal-alpha gradients are rejected because the current vertex-color path
does not implement premultiplied interpolation.

Increased Contrast resolves the surface to its first stop as a solid fill.
Reduce Transparency preserves the gradient while resolving both stops opaque.
The gradient itself is static, so Reduce Motion does not change it. Gradient
styles participate in the retained semantic-surface paint cache: changing an
endpoint token repaints the surface without rerunning measurement or layout.
Run [example 13](../examples/13_surface_gradients/README.md) for active and
inactive tab fills and the Pulse meter surface.

### Optional Button relief (typed setup API)

`Button_Recipe.rest_surface` and `pressed_surface` optionally carry a
`Button_Surface_Treatment{defined, material, physical_height}`. Register the
immutable material in the same Runtime before registering its theme. Optical
height is bounded to -2 through 2 and never changes layout, hits, focus,
semantics, or compositor ordering. Omitted rest is flat; omitted pressed
inherits rest. An explicitly defined flat pressed treatment overrides relief.
Disabled controls use rest. Selected/hovered color transforms retain their
existing order, and focus remains an independent outline.

```odin
theme := alicorn.DEFAULT_STYLE_THEME
recipe := &theme.button_recipes.recipes[int(alicorn.Button_Variant.Default)]
recipe.rest_surface = {defined=true, material=mounted, physical_height=0.5}
recipe.pressed_surface = {defined=true, material=mounted, physical_height=-0.25}
theme_id := alicorn.style_theme_register(rt, theme)
```

This is a setup-only typed recipe extension. JSON contract 0.2 still authors
colors, lengths, analytic material definitions, and the documented sparse
Button color/state recipes; it does **not** author these Runtime-local material
handles. Existing generated themes and default Buttons remain flat. Contrast
and reduced-transparency preferences adapt relief through the same immutable
material variants used by semantic surfaces. No style animation or polling is
introduced.

Applications can wrap ordinary layout content in a semantic surface without
calculating paint bounds or constructing renderer commands. A surface resolves
either a core color role or an app/vendor extension role against the active
theme scope, then paints its resolved container bounds and clip. This
high-level helper supports rectangles, rounded rectangles, circles, open arcs,
and cubic Bezier strokes. Curved shape coordinates are normalized to the
surface bounds. Circle fills and strokes, and centered Arc/Bezier strokes,
lower to bounded CPU tessellation in the existing solid-surface batch. Circle
fills also accept the existing two-stop horizontal or vertical gradient; its
stroke remains solid, and Circle still requires flat material with no backdrop
effect. Arc and Bezier are open strokes rather than filled surfaces, so they
remain flat-only and reject gradients, relief, and backdrop requests. Existing
rectangular and rounded surfaces retain their current material paths; an
ordinary rectangle remains the six-vertex fast path. Registered material and
optical height describe appearance only; optical height does not affect layout
or ordering.

```odin
alicorn.surface_begin(
  &ui,
  alicorn.surface_extension_color_role(role),
  key="signal-ring",
  style=alicorn.layout_style(width=96, height=96),
  shape=alicorn.surface_shape_circle(),
)
alicorn.surface_end(&ui)

alicorn.surface_begin(
  &ui,
  alicorn.surface_extension_color_role(role),
  key="signal-sweep",
  style=alicorn.layout_style(width=180, height=120),
  shape=alicorn.surface_shape_arc(2.35, 4.71, radius=0.42),
  fill=alicorn.Color{0, 0, 0, 0},
  stroke=alicorn.Paint_Stroke{color=accent, width=4},
)
alicorn.surface_end(&ui)
```

Arc angles are radians in screen coordinates, so positive sweep proceeds
clockwise. Arc radius is a fraction of the shorter dimension. Cubic Bezier
control points are four normalized `[0,1]` coordinate pairs. Open paths require
a centered stroke; their fill is ignored. Tessellation is bounded to 16–96
segments according to pixel extent. The parent clip remains the clipping
contract, and source-over alpha is preserved with a subpixel transparent
fringe. No canvas, SVG parser, shader variant, texture, or render pass is
introduced.

`button_begin` can separately opt into `pointer_hit_shape=.Circle`. This clips
pointer targeting to the inscribed circle of the Button's bounds while
preserving rectangular layout, focus, keyboard activation, and accessibility
bounds. The default remains rectangular. This is intended for controls such
as knobs; it does not change child hit testing or add arbitrary path hit
regions.

Shape colors use normal semantic-surface theme resolution. Core color roles
receive Alicorn's increased-contrast adjustments, and reduced-transparency
forces role-derived fills opaque. Extension-role palettes remain the component
author's responsibility in increased-contrast mode, as with other extension
surfaces. Explicit stroke colors keep their authored color and alpha; provide
an opaque, legible stroke when reduced transparency matters. These primitives
do not animate, so reduced-motion mode schedules no shape-specific work.
Keyboard focus remains rectangular and accessible; a component should draw a
theme-resolved focus cue, as the example does.

```odin
paper_role := alicorn.style_extension_color_role_id(
  "app.scratchpad.editor",
  "paper_surface",
)
paper_material := alicorn.style_material_register(&runtime, alicorn.Style_Material{
  kind=.Analytic_Relief,
  bevel_width=1,
  bevel_strength=0.12,
})

scope := alicorn.style_environment_push(&ui, alicorn.Style_Environment{theme=paper_theme})
alicorn.surface_begin(
  &ui,
  alicorn.surface_extension_color_role(paper_role),
  key="editor-paper",
  style=alicorn.layout_style(width=640, height=480, padding=12),
  shape=alicorn.Surface_Shape{kind=.Rectangle},
  material=paper_material,
  physical_height=0.5,
)
alicorn.text(&ui, "content is laid out inside the resolved paper bounds")
alicorn.surface_end(&ui)
alicorn.style_environment_pop(&ui, scope)
```

Use `surface_core_color_role(.Surface)` for a built-in role or
`surface_extension_color_role(role_id)` for a namespaced theme role. The
extension role must be present in the active theme when the surface is
described. Register materials during setup; runtime descriptions carry only
the immutable `Material_ID`. Surface role changes advance the node's Paint
generation; shape/material/height/group changes advance its Material
generation, while the description/paint hashes schedule the actual redraw.
Material registrations remain immutable, so a registry append cannot change
an already-resolved surface. Theme IDs remain stable; development tools may
replace a non-default theme snapshot explicitly through
`style_theme_replace`, which recomputes invalidation from the changed domains.

Complete document/theme ownership stays outside the runtime: parsing and
compilation happen in the `theme` package, then
`theme_runtime_style_theme` adapts a successful compiled result to
`Style_Theme`. Register it with `style_theme_register`; registration copies
token and role-binding storage, so the adapter-owned value can then be
destroyed. The built-in theme remains a typed `DEFAULT_STYLE_THEME` value and
does not need a parser or filesystem access to start Alicorn.

## Experimental live color editing

`style_theme_replace` can update a non-default runtime theme between frames.
It validates and owns the replacement snapshot, then invalidates the style
domains that changed. A color-only change requests presentation and repaint;
metric or motion-policy changes also request a new application description.
The Control Gallery uses this API for a deliberately narrower experiment:
it accepts color-value edits while rejecting changes to theme structure.

The `theme` package's `theme_compile_json` and
`theme_preview_structure_compatible` helpers support development reloaders.
The compatibility check permits color value edits while requiring token IDs
and names, alias edges, role bindings, lengths, recipes, materials, and
extension-role identities to remain fixed. A host should compile a candidate
into owned storage, validate it against the last good candidate, and transfer
only a compatible candidate to the UI thread for adoption. Compilation
failures and incompatible candidates should leave the last good theme
untouched. This Control Gallery experiment is not a file watcher.

For a conventional application startup, `theme_json_register` combines JSON
compilation, runtime adaptation, and immutable theme registration. Its owned
result retains structured compiler diagnostics and must be released with
`theme_json_register_result_destroy`, using the same allocator. Components
using Alicorn's built-in semantic roles need no theme registration; custom
theme contracts can be checked once after registration.

The Control Gallery demonstrates this flow. From the repository root, run
`sh tools/bootstrap_alikit.sh` once, then
`./tools/run_example.sh 08_control_gallery`,
open **Motion & themes**, then switch between the Ember, Paper, and Hardware
treatments registered in code (`treatments.odin`) or the runtime default.
Edit `examples/08_control_gallery/theme.json` and choose **Reload theme.json** to
compile and apply the custom JSON theme. Change the `gallery.accent` color value
to see the themed gallery update. Token names, bindings, lengths, recipes, and
materials are fixed for this initial slice. See the
[theme recipe](recipes.md#theme-variants-and-a-scoped-accent) for the scoped
environment and registration shape.

### Typed style candidate prototype (#252)

The Gallery's **Typed style candidate** panel exercises a second, deliberately
manual candidate path. It stages bounded Odin values, validates them, assigns a
monotonic request generation, and adopts the candidate after the current frame
on the UI thread. A newer request makes an older candidate ineligible. Failed
or stale adoption keeps the last-good appearance, and equal values are handled
as a no-op.

The example edits three Runtime-owned values through the existing typed theme:
the Accent color token, the Primary Button recipe's radius and hover-fill
duration, and the preferred Button height metric. Preview font size and panel
padding remain application-owned `Text_Style` / `Layout_Style` inputs. They are
swapped with the candidate and flow through normal description dependencies;
they are not presented as theme fields or a universal style cascade.

The inspector uses `Style_Node_Inspect` to show a resolved target, cache
validity, retained paint sample, transition policy, and prototype provenance.
The structured query is passive. The Gallery samples after frames, but its
diagnostic text only refreshes when an application description occurs; paint-
only motion does not request descriptions merely to refresh diagnostics.
Displayed adoption latency and stage counters describe the latest accepted
Gallery candidate, not a benchmark distribution.

This fixture is one Runtime and a set of in-app typed controls. It adds no
permanent file watcher, style language, material/effect replacement, or
cross-window atomic presentation promise. The Runtime's prepare/commit API can
stage multiple Runtime snapshots; applications must prepare every target,
abort prepared snapshots on any failure, and then commit while all target
runtimes remain alive and between frames. Native windows may present those
commits on different refreshes.

### Staging a replacement across runtimes

Applications that apply one appearance to several independent Runtime
instances can stage each replacement before changing any visible theme. Call
`style_theme_replace_prepare` for every target Runtime and retain each
successful `Style_Theme_Prepared_Replacement`. If any preparation is rejected,
call `style_theme_replace_abort` for the already-prepared snapshots and keep
the current appearance. Once all preparations succeed or report `Unchanged`,
commit the prepared snapshots between frames with
`style_theme_replace_commit`. Preparation performs validation and all required
snapshot allocations; commit does not allocate. Each Runtime remains owned by
the application, and must stay alive and between frames through commit/abort.

This gives applications failure-safe staging across runtimes. Separate native
windows can still present their next frame at different times, so it does not
promise physically simultaneous display updates. The convenience
`style_theme_replace` performs prepare and commit for one Runtime.

## Supported source subset

The first source frontend is strict JSON with a documented DTCG-inspired
subset. It is not a claim of full DTCG compatibility. Schema version is exact;
the current theme contract is `0.2`. Contract compatibility requires the same
major version and a minor version no newer than the compiler supports.

```json
{
  "schema": 1,
  "contract": "0.2",
  "extends": "alicorn.base",
  "tokens": {
    "palette.ink": {
      "$type": "color",
      "$value": {
        "colorSpace": "srgb",
        "components": [0.08, 0.10, 0.14],
        "alpha": 1
      }
    },
    "text.primary": {
      "$type": "color",
      "$value": "{palette.ink}"
    },
    "space.gutter": {
      "$type": "dimension",
      "$value": {"value": 8, "unit": "px"}
    }
  },
  "roles": {
    "core": {"text": "{text.primary}"},
    "extensions": {
      "app.editor.gutter": {
        "$type": "dimension",
        "$value": "{space.gutter}"
      }
    }
  },
  "materials": {
    "app.editor.paper": {
      "kind": "analytic_relief",
      "bevel_width": 1,
      "bevel_strength": 0.36,
      "inner_shadow_strength": 0.18
    }
  },
  "recipes": {
    "button": {
      "tab": {
        "selected_indicator_role": "accent",
        "states": {
          "hovered": {"surface_mix": 0.42}
        }
      }
    }
  }
}
```

Only `color` and `dimension` tokens are supported. Color source values must
explicitly use `srgb` components, and show on screen exactly as written. Alpha
is straight normalized alpha. Other color spaces and DTCG color forms are
rejected rather than guessed. Lengths accept only `px`, interpreted as context-free Alicorn
logical units; `em`, `%`, viewport units, and DPI conversion are not part of
this contract. Values may be literals or `{token.name}` aliases. Aliases are
resolved after base-to-derived symbolic definitions are overlaid, so an
inherited alias observes a child's override of its target.

`extends` is metadata, not an instruction to read arbitrary files. The compiler
API accepts ordered source layers supplied by its caller; the initial command
line tool accepts only the built-in `alicorn.base` identifier. File loading,
inheritance policy, and application-specific theme discovery remain with the
host application.

### Version compatibility and fallback policy

The source schema is exact (`1`) and independent from style semantics. Alicorn
currently supports this contract matrix:

| Theme contract | Result with Alicorn contract 0.2 | Reason |
| --- | --- | --- |
| `0.0` | Accepted | Same major; older minor |
| `0.1` | Accepted | Same major; older minor |
| `0.2` | Accepted | Current contract |
| `0.3` | Rejected | Future minor may require semantics this compiler lacks |
| `1.0` | Rejected | Different major is incompatible |
| Any schema other than `1` | Rejected | Source parsing is an exact schema contract |

The compiler accepts the same contract major and any minor no newer than its
supported minor. A layered compile reports the highest compatible minor among
its input layers. A future optional contract feature must define a deterministic
fallback before it ships; an older theme must not acquire a different meaning
merely because a new optional role or recipe property was added.

The initial source requires `schema`, `contract`, and a `tokens` object;
`roles`, `materials`, `recipes`, and `extends` are optional.
`extends: "alicorn.base"` supplies typed symbolic values for aliases and role
overrides. It never loads a file path.

Fallbacks are part of the contract, not a parser convenience:

| Omitted value | Resolved behavior | Inspection |
| --- | --- | --- |
| Core color-role binding | Preserve the corresponding typed `DEFAULT_STYLE_THEME` color | `theme explain <file> role.<name>` reports the value and binding/token source; `alicorn.base` is identified as a typed built-in source |
| Button recipe or individual recipe field | Preserve that field from `DEFAULT_STYLE_THEME.button_recipes`; sparse overlays replace only fields they specify | `theme explain <file> recipe.button.<variant>` distinguishes authored fields from inherited defaults |
| App/vendor extension role | No binding is created; lookup remains unresolved until an explicit declaration is present | `theme check` reports the declared extension count |
| Named material definition | No named definition is synthesized; ordinary flat surfaces continue to use `MATERIAL_FLAT` / `STYLE_MATERIAL_FLAT` | `theme explain <file> material.flat` shows the built-in fallback |

The built-in base is a complete typed source projection of Alicorn defaults. A
theme that omits `extends` can still omit core bindings: the runtime adapter
preserves `DEFAULT_STYLE_THEME` values. `theme check` reports resolved counts
and the fallback source categories. `theme explain role.*` reports the concrete
sRGB value and hex code, role binding location, and terminal token location, including
alias chains.

`materials` names must use the `app.*` or `vendor.*` namespace. The supported
kinds are `flat` and `analytic_relief`; analytic bevel and shadow parameters
have explicit runtime bounds. A later layer may replace a same-kind material,
but cannot change its kind. `theme explain <file> material.<name>` reports the
resolved parameters and defining source location.

`recipes.button` currently accepts sparse overrides for `default`, `primary`,
`toolbar`, `quiet`, `tab`, and `danger`. State transforms can set semantic
surface/text roles and bounded mixes for selected, hovered, pressed, and
disabled states. Unspecified values inherit the built-in or preceding layer.
`theme explain <file> recipe.button.<variant>` prints the authored fields and
source location. This is Alicorn's sole native v0.2 authoring format; the JSON
subset stays limited to features exercised by real consumers.

Core color-role bindings are optional overrides. Any omitted role retains its
required Alicorn `DEFAULT_STYLE_THEME` value in the runtime adapter. An explicit
unknown core role or unsupported core field is an error rather than a silently
ignored typo. App/vendor extension roles are also optional, but have no
implicit runtime value: a role is resolvable only when declared, and its type
cannot change across source layers. Extension declarations must use `app.*` or
`vendor.*`; they do not add names to Alicorn's core role vocabulary.

## Color and length runtime contract

A color is the same everywhere in Alicorn: **sRGB-encoded channels in `[0,1]`
with straight (not premultiplied) alpha**. These all show `#C3935B`:

| Written as | |
| --- | --- |
| Theme file | `{"colorSpace":"srgb","components":[0.7647,0.5765,0.3569]}` |
| Hex literal | `ui.rgb(0xC3935B)` |
| 8-bit channels | `ui.rgba8(195, 147, 91)` |
| Float channels | `ui.Color{195.0/255, 147.0/255, 91.0/255, 1}` |

Nothing converts a color between the theme file and the screen, so a value copied
from Figma or CSS appears as authored, and a rectangle matches an image of the
same color. What works on colors works on those encoded values:

| Operation | Works on |
| --- | --- |
| Transparency, gradients, state mixes, color motion | Encoded channels, as CSS and Figma do by default |
| Backdrop blur | Encoded channels |
| Luminance and contrast | Linear light, decoded internally |
| Alpha | A plain fraction; no curve is ever applied |

So 50% white over black is `#808080`, as in a browser. Blending in linear light
would give `#BCBCBC`.

`alicorn.color_mix`, `color_over`, `color_luminance`, `color_contrast_ratio` and
`color_is_dark` cover the usual color math. `color_contrast_ratio` counts a
translucent foreground as it looks on the background it is given. For math that
models light, `color_to_linear` returns a `Linear_Color`, a separate type that
cannot be painted until `color_from_linear` converts it back.

Both hosts present through a plain `*_UNORM` surface, which stores the values
unchanged (`host/presentation/surface_format.odin`). An sRGB surface would encode
them a second time and lighten everything. Wide gamut (P3), HDR, and OKLCH are
not supported.

`tests/fixtures/color_reference` paints these cases on the GPU and reads the
pixels back, through SDL_GPU in `tools/validate_blending` and through WebGPU in
the `renderer/webgpu` tests.

`Theme_Length` is a finite nonnegative logical-unit value capped at the
runtime's supported maximum. It has no implicit dependency on DPI, font size,
parent size, or viewport dimensions.

## Diagnostics and determinism

The JSON frontend preserves byte offsets and one-based line/column positions
for source values and declarations. It rejects duplicate JSON keys, duplicate
token/role declarations, unsupported fields, malformed aliases, unknown core
roles, and unsupported units/spaces. The compiler reports typed alias errors,
cycles, incompatible overrides, invalid values, unsupported schema/contract
versions, and extension-role hash collisions. Compiler output separates the
compact `Compiled_Theme` from source names/spans in `Theme_Debug_Metadata`;
debug provenance can be discarded after tooling/inspector use without making
runtime token IDs depend on string lookups.

Layer and declaration order do not affect the compiled semantic signature.
Source spans and diagnostics remain ordered by path and byte offset for
repeatable tooling output. A failed parse or compile must not replace an
already-active runtime theme; only a successful immutable result is suitable
for registration.

Compatibility fixtures freeze this behavior. `theme/compatibility_test.odin`
checks contract 0.0, 0.1, and 0.2; rejects a future minor, a different major,
an unsupported schema, an unknown core role, and an extension type change; and
asserts that omitted core roles, recipes, and named materials follow the rules
above. The Scratchpad Warm and Cool Light JSON fixtures are copied from
Scratchpad commit `ff5cddf23c4efd97564f9c9fcc4072f6165088a8`. Their compiled
and adapted theme signatures are release-contract snapshots. Updating a golden
is a deliberate contract review: inspect the resolved values and document why
an existing compatible theme should now resolve differently. A new compiler
must not silently refresh the expected signatures.

The snapshots changed once, when theme colors stopped being converted to linear
light. Those fixtures now resolve to the `srgb` values written in them. Nothing
else in them changed: putting the conversion back reproduces the old signatures.

### Deprecation and migration policy

Contract 0.2 has no deprecated theme names or properties. When Alicorn
introduces a real replacement, it will keep the old form accepted for the rest
of that contract major, emit a source-located warning, and name the exact
replacement in the diagnostic. Warnings do not make a theme invalid. The
compiler diagnostic carries the deprecated `related_name` and optional exact
`replacement`; `theme check` prints the warning and replacement, while
`theme explain` continues to show the resolved value and origin. The compiler
returns a successful result when diagnostics contain warnings only.

Contract-minor releases add backward-compatible behavior with explicit
fallbacks. A breaking semantic removal requires a new contract major. The JSON
source schema remains exact; a syntax-breaking schema change is not silently
rewritten by `theme check` or `theme compile`. Alicorn will add a one-time
conversion command only when a concrete source-format transition exists, and
that command must report each transformed or unsupported field. There is no
speculative general migration language or automatic source rewrite today.

The built-in Odin test suite exercises the source model, compiler, JSON
frontend, and runtime adapter with:

```sh
odin test theme
```

For authoring feedback, the small CLI validates a file and explains resolved
token values/alias chains:

```sh
odin run tools/theme -- check path/to/theme.json
odin run tools/theme -- explain path/to/theme.json text.primary
odin run tools/theme -- explain path/to/theme.json role.text
odin run tools/theme -- explain path/to/theme.json recipe.button.tab
odin run tools/theme -- explain path/to/theme.json material.flat
odin run tools/theme -- compile path/to/theme.json --output generated_theme.odin --symbol APP_THEME
```

`theme compile` validates and compiles the source through the same runtime
adapter, then emits deterministic Odin source containing a factory procedure
for an owned `Style_Theme`. The generated file is parser-free at application
startup. Its matching `<symbol>_destroy` procedure releases the token and role
binding slices after use; after `style_theme_register` copies the theme, call
that destroy helper immediately. Token and role provenance text is emitted as
static Odin string literals; the generated cleanup frees the containing slices
but does not try to free those literals. The generated package defaults to `main`
and the runtime import defaults to `alicorn:runtime`. Use `--package` and
`--runtime-import` when the consuming Odin package uses different names, for
example:

```sh
odin run tools/theme -- compile themes/workbench.json \
  --output generated/workbench_theme.odin \
  --symbol WORKBENCH_THEME \
  --package main \
  --runtime-import alicorn:runtime
```

The factory accepts an optional allocator and returns owned slices. The
generated source only captures what the current runtime adapter supports; it
does not broaden the runtime style contract or add a theme file parser to the
application.

This is intentionally a narrow v0.2 foundation rather than a general cascade:
there are no selectors, arbitrary properties, inheritance filesystem loader,
or global cross-node memoization. An opt-in development-only live-editing
example is described in `examples/10_live_theme/README.md`; it does not add a
theme watcher or parser to ordinary applications or release builds.

## Runtime contract conformance

`tests/style_environment.odin` contains the end-to-end styling contract fixture.
It compiles the strict JSON source through alias resolution and the built-in
base, adapts and registers the runtime theme, then uses its core and
app-namespaced roles in a scoped editor subtree with a normal Button recipe and
a semantic Surface. The fixture also checks retained `Computed_Style`
provenance and verifies that visual changes leave the semantic entity unchanged.

The retained domain boundary is part of the contract:

- Metrics can drive layout when an application explicitly uses a resolved
  logical-length token through `style_metric`.
- Typography reshapes text and relayouts only the affected environment scope.
- Paint changes repaint that scope and do not visit layout.
- Material changes repaint/recompose without changing layout bounds or hit
  geometry.
- Sibling scopes keep their own generations, and an unchanged idle frame does
  no style-resolution or layout work.

This fixture closes the runtime architecture proof for issue #28. The current
JSON source still accepts explicit sRGB and logical `px` dimensions only.

## Control metrics

`Style_Theme.control_metrics` is a typed setup API for ordinary control geometry. It keeps three concepts separate for Button, Checkbox, Slider, and Text Field: preferred height, minimum target height, and vertical content padding. A default height is resolved as the maximum of the preferred height, the target height, and measured text height plus twice the content padding. Text scale affects measured text; environment density scales the theme's logical metric values once.

An explicit `Layout_Style.height` takes precedence over theme preferences and the theme target minimum. This permits specialized compact controls, but can produce undersized hit targets; applications should use `min_height` when a minimum must remain enforced. An explicit `max_height` may cap the implicit target. The theme minimum also survives parent compression when height is omitted. Theme metric changes invalidate measurement only for the affected control family. Palette, material, and other paint-only changes do not.

The current JSON theme source does not author `control_metrics`; applications can configure them through the typed `Style_Theme` setup API. This is an experimental #109 surface pending the authoring and dogfood decision.
