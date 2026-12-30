# Scroll Area

`alicorn:kit/scroll_area` is a styled, focusable scroll container over Alicorn's
retained `Scroll_Region`. It owns the contract the Control Gallery previously
rebuilt with hand-maintained section heights and claims it could not keep:
bounded or intrinsic viewport sizing, runtime keyboard scrolling on a single
focus owner, wheel scrolling, a published `Scroll_View` role with runtime
paging actions, and bar-part geometry.

Alicorn owns wheel routing, keyboard scrolling on a focused Scroll_Region,
scrollbar geometry/painting, per-region thumb roles, offset retention, clipping,
semantic scroll actions, and the resolved viewport. AliKit owns the component
contract around them. This component does not virtualize; use `virtual_list_begin` or
`alicorn:kit/data_grid` for large data.

## Responsibility split

| Layer | Responsibility |
| --- | --- |
| Alicorn | Scroll region, wheel/scrollbar input, focused-region key scrolling, per-region scrollbar thumb role, Scroll_View paging actions and scroll metadata, scrollbar geometry/paint, offset retention, clipping, layout, theme scrollbar recipe. |
| `scroll_area` | Viewport bound or content-sized cap, line-to-content sizing helpers, single focus owner, focus request, Scroll_View semantics and identity, bar-part geometry, theme contract. |
| Application | Content, logical line count or measured extent, theme registration, commands that reveal content. |

`State` is caller-owned; no init/destroy is required.

## Package example and source-copy recipe

Production source closure: `scroll_area/scroll_area.odin`, `theme_contract/contract.odin`.
The complete recipe is in [`components.json`](../components.json); place copied files in
sibling packages and apply its `importRewrites`. The copied source uses local package imports instead of `alicorn:kit/...`.
For native SDL_GPU builds, follow Alicorn’s [Getting Started guide](../../docs/getting-started.md). Tests and examples live under `kit/`. The import snippet below uses the ordinary Alicorn collection.


```odin
import ui "alicorn:ui"
import scroll_area "alicorn:kit/scroll_area"

if scroll_area.begin(ctx, &app.log,
	scroll_area.Options{
		accessible_label="Build log",
		line_count=40,
		line_height=24,
		fit_content=true,
		max_height=320,
		axes=.Vertical,
	},
	key=ui.key_string("log"), instance_id=1, recipe=app.recipe) {
	if ui.column(ctx, key=ui.key_string("log-lines")) {
		for line in 0..<40 { /* ui.text(... height=24) */ }
	}
	scroll_area.end(ctx, &app.log)
}
```

## Parts and identities

| Part | Identity | Notes |
| --- | --- | --- |
| Region | `scroll_area_semantic_id(instance_id)` | One `Scroll_View`, one Tab stop. |
| Bar track/thumb | `bar_geometry(state)` | Owner-local/absolute track and thumb rects computed from the resolved viewport; useful for tests and app overlays. |
| Frame | `Recipe.frame_surface_role` | Optional themed region background. |
| Theme bars | `theme_scrollbar_recipe(recipe)` | Maps core track/thumb/corner roles into the theme-level scrollbar recipe. |
| Per-region thumb | `Recipe.scrollbar_thumb_role` | Optional namespaced extension role forwarded to `scroll_region_begin`. |

## Styling, motion, and theme

`Recipe` has an optional `frame_surface_role`, core `track_role`, `thumb_role`,
and `corner_role`, and an optional per-region `scrollbar_thumb_role`. Theme-level
scrollbar colors are installed at setup:

```odin
import alicorn "alicorn:runtime"
theme := alicorn.DEFAULT_STYLE_THEME
theme.scrollbar_recipe = scroll_area.theme_scrollbar_recipe(app.recipe)
id := alicorn.style_theme_register(rt, theme)
```

`Options` carries axes, explicit or fit viewport sizes, min/max height, content
extent or line count, line metrics, padding, bar policy, axis behavior, and
focusability. The component does not expose per-instance corner or stroke
settings: Alicorn's scroll-region API does not currently apply those values,
so the unused `Style` surface was removed rather than implying that it changes
the rendered viewport.

The component computes the bounded fit-content viewport from content + max
height so it sizes inside a fixed Column as well as a content-sized parent. The
runtime's native `FIT_CONTENT` Scroll_Region path applies inside an explicit
fit-content boundary; `Options.content_height` remains the authoritative
logical extent.

There is no motion.

## Keyboard and accessibility contract

- The region is one Tab stop by default (`Options.non_focusable` opts out).
- **Up/Down** and **Left/Right** scroll by one line/column on scrollable axes;
  **Page Up/Down** by a viewport; **Home/End** jump to the content bounds. The
  runtime owns these keys for the focused Scroll_Region; no second key scope is
  installed.
- **Wheel** and scrollbar interaction are runtime-owned while the pointer is
  over the region.
- `Scroll_View` publishes the accessible name and a short description. While
  content overflows, the runtime publishes semantic scroll geometry and
  `Scroll_Forward`/`Scroll_Backward` paging actions; `Scroll_Into_View` is
  inherited by controls inside the region. Physical adapter limits remain in the
  Alicorn reference.
- Not claimed: scroll-to-focus on Tab or a custom bar interaction model.

## The gallery friction fixed

The Control Gallery used a hard-coded `content_height` per section, a second
hard-coded line count for its nested example, and claimed Page Up/Down/Home/End
support even though a retained `Scroll_Region` has no key bindings. That class
of mistake is now component-owned:

- `content_height_from_lines` / `line_count` replaces hand-maintained extents.
- `fit_content` + `max_height` bounds the viewport without guessing.
- The region is focusable by default and AliKit handles the claimed keys.
- `bar_geometry` gives tests and overlays the track/thumb parts.

## Conformance tests

`scroll_area/scroll_area_test.odin` covers:

- identity, recipe-to-theme mapping, role validation, and sizing helpers;
- `Scroll_View` semantics, explicit viewport height, focus, runtime
  Down/Page/Home/End scrolling, paging action publication, wheel parity, and
  thumb/track part geometry;
- intrinsic fit sizing and max-height bounding;
- command helpers (`scroll_to`, `scroll_to_line`, `scroll_page`) and clamping.
- visible retained text, containment, and width adaptation after resizing from
  520 × 420 to 360 × 300 logical pixels.

## Limits

- Headless tests do not prove physical screen-reader scrolling or pixels.
- Scrollbar colors are configured through the theme recipe or the optional
  per-region `Recipe.scrollbar_thumb_role`; per-region track/corner overrides are
  not exposed.
- AliKit does not draw custom thumb/track pixels: the runtime paints its
  retained bars with the supplied theme recipe. `bar_geometry` exposes the part
  rects for inspection and app overlays.
- Supported compiler and host prerequisites are in
  [Alicorn Getting Started](../../docs/getting-started.md).

## Source map

The reference preview is an authored SVG layout target, not a desktop
application screenshot. It does not claim pixel equivalence with native output.
Open the [Scroll Area reference](research/authoring-reliability/references/scroll-area.svg)
beside the runnable example when reviewing its proportions and scroll treatment.

- [Package](../scroll_area/scroll_area.odin)
- [Tests](../scroll_area/scroll_area_test.odin)
- [Example](../examples/scroll_area/main.odin)
- [Theme JSON](../examples/scroll_area/theme.json)
