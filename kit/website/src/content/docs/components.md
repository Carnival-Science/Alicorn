---
title: Component catalog
description: AliKit packages in Alicorn, their ownership boundaries, and when to use each one.
---

AliKit is Alicorn’s collection of reusable, source-level Odin packages. It lives
under `kit/` in the same repository and source distribution as Alicorn UI. Import
only the packages an application uses; there is no separate Kit checkout or
collection. Each entry links to a guide with an example, copyable source,
contracts, tests, API, and known limits.

For practical sizing, alignment, virtual-list, and overflow patterns, see the
[layout cookbook](../authoring/layout-cookbook/). The component-by-component
audit coverage and remaining validation limits are recorded in the
[authoring-quality sweep](https://github.com/Carnival-Science/Alicorn/blob/master/kit/docs/research/authoring-quality-sweep.md).

## Available components

| Package | Use it for | Example page |
| --- | --- | --- |
| [`alicorn:kit/command_palette`](command-palette/) | An accessible modal palette with a controlled query, selection, keyboard navigation, virtualized results, public result parts, and focus restoration. | [Command Palette](command-palette/) |
| [`alicorn:kit/tree_view`](tree-view/) | Accessible virtualized tree rows, indentation, focus reveal, keyboard navigation, and optional row-anchored context menus. | [Tree View](tree-view/) |
| [`alicorn:kit/icon_picker`](icon-picker/) | A complete copyable icon composite built from search/grid/choice parts: virtualized grid or list, roving focus, selection proposal, and two appearances. | [Icon Picker](icon-picker/) |
| [`alicorn:kit/palette_parts`](palette-parts/) | A copyable parts-based palette result list: virtual rows, `List_Box` semantics, enabled-row navigation, and one activation event. | [Palette Parts](palette-parts/) |
| [`alicorn:kit/radio_group`](radio-group/) | Controlled radio group parts: `Radio_Group`/`Radio_Button` semantics, one Tab stop, roving arrows, activation parity, and replaceable item rendering. | [Radio Group](radio-group/) |
| [`alicorn:kit/progress`](progress/) | Composable determinate/indeterminate progress with `Progress` semantics, numeric range, linear or ring presentations, and optional caller-driven pulse. | [Progress](progress/) |
| [`alicorn:kit/segmented`](segmented/) | Single selection over equal-width segments with `Tab_List`/`Tab` semantics, one Tab stop, roving arrows, and a moving indicator. | [Segmented Control](segmented/) |
| [`alicorn:kit/notices`](notices/) | Runtime toast helpers plus copyable card/stack parts for inline banners and application-hosted snackbars. | [Notices](notices/) |
| [`alicorn:kit/sidebar`](sidebar/) | A flat navigation rail built from rail/item parts with expanded/collapsed presentations, `List_Box` semantics, roving focus, custom rows, and one proposed route. | [Sidebar](sidebar/) |
| [`alicorn:kit/menu`](menu/) | An anchored dropdown built from trigger/popup/row/separator/group parts with custom row rendering and one chosen command. | [Menu](menu/) |
| [`alicorn:kit/table`](table/) | A static, non-spanned presentation table with shared column tracks, headers, cell scaffolding, intrinsic wrapped rows, and optional virtualization. | [Table](table/) |
| [`alicorn:kit/data_grid`](data-grid/) | An interactive dataset grid with one Tab stop, roving cell focus, selection publication, sort proposals, and essential virtualization. | [Data Grid](data-grid/) |
| [`alicorn:kit/dialog`](dialog/) | Composable Dialog and Alert Dialog parts with dismissal policy, initial focus, focus restoration, and nested overlays. | [Dialog](dialog/) |
| [`alicorn:kit/scroll_area`](scroll-area/) | Bounded or intrinsic retained scrolling with keyboard navigation, Scroll View semantics, and scrollbar part geometry. | [Scroll Area](scroll-area/) |
| [`alicorn:kit/number_field`](number-field/) | A number that is dragged, stepped or typed, with fine and coarse steps, units, and one event for each step to undo. | [Number Field](number-field/) |
| [`alicorn:kit/xy_pad`](xy-pad/) | Two values set together by one point on a plane, each of them also a number of its own. | [XY Pad](xy-pad/) |
| [`alicorn:kit/table_core`](../manifest/) | Shared presentation for Table and Data Grid: column/cell/row shapes, tracks, headers, and cell semantics. | Support package |
| [`alicorn:kit/palette_model`](../manifest/) | Filtering and navigating a caller-owned list without UI dependencies. | Model package |
| [`alicorn:kit/tree_model`](../manifest/) | UI-independent tree-row validation, keyboard navigation, stable focus/selection, and paged-window reconciliation. | Model package |
| [`alicorn:kit/selection`](../manifest/) | Pure, allocation-free single-selection policy over a borrowed keyed item set. | Behavior package |
| [`alicorn:kit/theme_contract`](../manifest/) | Bounded setup-time validation for namespaced component theme roles. | Support package |

## Ownership at a glance

| Layer | Owns |
| --- | --- |
| **Application** | Domain state, commands, ranking, hierarchy, loading, mutation, routing, dispatch, and product policy. |
| **AliKit** | Reusable interaction behavior, semantics, copyable presentation parts, and setup-time theme contracts. |
| **Alicorn** | Layout, styling, motion, focus, input routing, semantics, virtual lists, rendering, and conformance primitives. |

The component pages state the exact split per component. When behavior is
application policy, AliKit exposes an event or callback instead of owning a
second policy engine.

## Importing, composing, and copying

Use a package path such as `alicorn:kit/command_palette` with the same
`alicorn` collection used for Alicorn UI:

```odin
import ui      "alicorn:ui"
import palette "alicorn:kit/command_palette"
```

A consumer maps one collection to the Alicorn checkout:

```sh
odin build . -collection:alicorn=<alicorn-checkout>
```

For the complete UI/runtime setup on each target, follow
[Alicorn Getting Started](https://github.com/Carnival-Science/Alicorn/blob/master/docs/getting-started.md).

Choose the level of ownership that fits:

1. **Complete component.** Import the package and pass application-owned data
   and state through its public API.
2. **Composable parts.** Build a custom appearance from the same package parts
   used by the complete wrapper.
3. **Behavior or source copy.** Use `alicorn:kit/selection` without a UI, or
   follow a component’s `copy` recipe in the registry to copy its complete source
   closure. A copy becomes application code.

The [Quick Starts](https://github.com/Carnival-Science/Alicorn/tree/master/kit/examples)
show complete application call sites. External-consumer fixtures and copy
recipes are maintained alongside the packages under `kit/`.

## Choosing a result-list path

The command palette and Palette Parts intentionally overlap:

- Use `alicorn:kit/command_palette` for a complete modal palette with built-in
  substring filtering, a query field, focus restoration, and a virtualized
  result list.
- Use `alicorn:kit/palette_parts` when the application already owns the query
  field, matching, ranking, modal shell, dismissal, and focus restoration.
- Use `alicorn:kit/palette_model` alone for filtering and selection behavior
  without Alicorn presentation.

See [Palette Parts](palette-parts/) for the parts-based result list.

## Not available in Kit yet

Calendars, color pickers, split panes, terminals, and rich editors are not
available components. Tables and data grids are non-spanned; row/column spans,
built-in sorting/filtering, submenus, and cell editing are application policy
or future work. Scroll Area exposes an optional per-region scrollbar thumb role;
per-region track/corner overrides are not exposed. Add a component when a real application need demonstrates
reusable behavior; keep application-specific data and policy in the
application.

## Authoring conventions

AliKit components are ordinary Odin procedures. Keep persistent interaction
state in an explicit caller-owned `State` only when the component needs it; add
`init`/`destroy` only when it owns resources. Return `bool` for a simple value
change, a typed event when callers must distinguish several actions, and an
explicit status/result for fallible operations.

Components use Alicorn’s semantic theme roles by default. A component with
optional extension roles exposes a recipe; applications validate that contract
once during initialization. Follow Alicorn’s
[five-point component-authoring standard](https://github.com/Carnival-Science/Alicorn/blob/master/docs/component-authoring.md).
