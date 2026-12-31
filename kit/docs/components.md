# AliKit components

AliKit is Alicorn’s collection of reusable, source-level Odin packages. It lives
under `kit/` in the same repository and source distribution as Alicorn UI. It adds
no second runtime, component lifecycle, or application state store. This catalog
describes the packages available in the current checkout.

## Available packages

| Package | Use it for | Ownership |
| --- | --- | --- |
| `alicorn:kit/palette_model` | Filtering and navigating a caller-owned list without UI dependencies | The application owns items, stable IDs, ranking, and activation. The model borrows item text and stores selection by ID. |
| `alicorn:kit/command_palette` | An accessible modal palette with a controlled query, selection, keyboard navigation, virtualized results, public result parts, and focus restoration | The application owns command discovery and dispatch. AliKit owns palette interaction and presentation. |
| `alicorn:kit/tree_model` | UI-independent tree-row validation, keyboard navigation, stable focus/selection, and paged-window reconciliation | The application owns the hierarchy, visible projection, loaded data, and commands. |
| `alicorn:kit/tree_view` | Accessible virtualized tree rows, indentation, focus reveal, keyboard navigation, and optional row-anchored context menus | The application owns expansion/loading policy, mutation, activation, selection policy, and context-menu actions. |
| `alicorn:kit/palette_parts` | A copyable, parts-based result list: retained virtual rows, `List_Box` semantics, enabled-row navigation, reveal, groups, optional row visuals, and one activation event | The application owns the query, matching/ranking, commands, modal shell, dismissal, and focus restoration. |
| `alicorn:kit/icon_picker` | A complete copyable composite built from search/grid/choice parts: virtualized grid or list, roving focus, selection proposal, two appearances, and one application-authored focus interaction | The application owns choices, accepted selection, commands, and any surrounding dialog. |
| `alicorn:kit/radio_group` | Composable radio parts and a wrapper: `Radio_Group`/`Radio_Button` semantics, one Tab stop, roving arrows, disabled skipping, keyboard/pointer/semantic activation parity, and replaceable item rendering | The application owns the selected value and mutual exclusion. The component owns ephemeral focus and one proposed selection event. |
| `alicorn:kit/progress` | Composable determinate and indeterminate progress with `Progress` semantics, numeric range, linear or ring parts, and optional caller-driven pulse | The application owns the value/range and indeterminate phase. The component owns presentation and semantic range projection. |
| `alicorn:kit/segmented` | Single selection over equal-width segments with `Tab_List`/`Tab` semantics, one Tab stop, roving arrows, a moving indicator, and reduced-motion snapping | The application owns the selected view/mode and content. The component owns ephemeral focus, indicator motion, and one proposed value. |
| `alicorn:kit/selection` | Pure, allocation-free single-selection policy over a borrowed keyed item set | The application owns the item set and accepted selection. The helper owns focus repair, disabled skipping, at-most-one publication, and mode proposals. |
| `alicorn:kit/notices` | Runtime toast helpers plus copyable card/stack parts for inline banners and application-hosted snackbars, with reveal/retire motion | Alicorn owns the notice queue, deadlines, actions, and built-in toast overlay. The application owns card items and resolution policy. |
| `alicorn:kit/sidebar` | A flat navigation rail built from rail/item parts: expanded/collapsed presentations, `List_Box`/`List_Box_Option` semantics, roving focus, optional visuals, and one proposed route | The application owns accepted routes, content, router/history, badges, row rendering, and disabled policy. |
| `alicorn:kit/table` | A static, non-spanned presentation table with intrinsic wrapped row heights, inline detail/icon formatting, shared header/cell scaffolding, and optional fixed-row virtualization | The application owns columns, rows, stable keys, sorting, filtering, formatting, and data lifetime. The table owns no focus, selection, or activation. |
| `alicorn:kit/data_grid` | An interactive dataset grid with one Tab stop, roving cell focus, row/cell selection, sort-header proposals, and essential virtualization | The application owns columns, rows, comparators, filters, accepted selection, and dispatch. AliKit owns ephemeral focus and one proposal. |
| `alicorn:kit/dialog` | Composable Dialog / Alert_Dialog parts with Escape and backdrop policy, initial focus, focus restoration, Alert live semantics, and nested overlays | The application owns when to open, action meaning, content, and dispatch. AliKit owns dismissal/focus policy. |
| `alicorn:kit/menu` | An anchored component-level dropdown with Menu/Menu_Item semantics, checked/disabled/separator rows, roving navigation, Escape/outside dismissal, and reveal | The application owns items, command identity, checked state, and dispatch. The runtime context menu remains the native-integration path. |
| `alicorn:kit/scroll_area` | A focusable, bounded or intrinsic scroll container with keyboard/wheel scrolling, Scroll_View semantics, and bar-part geometry | The application owns content extents/lines and theme registration. Alicorn owns the retained scroll region and bars. |
| `alicorn:kit/number_field` | A number that is dragged, stepped or typed: a drag threshold, fine and coarse steps, units and sums in the entry, Escape to take back, and one event for each step to undo | The application owns the value, its unit and range, and what it does. The component owns the gesture and the text being typed. |
| `alicorn:kit/xy_pad` | Two values set together by one point on a plane, each also a number field of its own for the keyboard and assistive technology | The application owns both values, their meaning, and what follows from a change. |
| `alicorn:kit/table_core` | Shared presentation for Table and Data Grid: column/cell/row shapes, tracks, header parts, and cell semantic scaffolding | Components own their interaction layers; applications own data and policy. The shared package owns no focus, selection, or activation. |
| `alicorn:kit/theme_contract` | Bounded setup-time validation for namespaced component theme roles | Components own their role names and core fallbacks; applications register and validate a theme once. |

## Importing, composing, and copying

Kit is part of the Alicorn source tree under `kit/`. Import a component with the
`alicorn:kit/` package path and the same `alicorn` collection used for Alicorn UI:

```odin
import ui      "alicorn:ui"
import palette "alicorn:kit/command_palette"
```

A consumer configures one collection:

```sh
odin build . -collection:alicorn=<alicorn-checkout>
```

The same command works when Alicorn is vendored at a path such as
`vendor/alicorn`. There is no separate Kit checkout, collection, or revision
pin. Native host prerequisites and AccessKit setup are covered by
[Alicorn Getting Started](../../docs/getting-started.md).

Choose how much of a component to use:

1. **Use the complete component.** Import its package and pass application-owned
   data and state through its public API.
2. **Compose the parts.** Use the same package’s public `*_begin`, part, and
   `*_end` procedures. The complete wrapper is built from those same parts.
3. **Own a behavior or source copy.** `alicorn:kit/selection` is pure behavior
   with no UI dependency. A copied component becomes application code; use its
   `copy` recipe in `components.json` for the complete source closure and import
   rewrites. Copying one file may omit dependencies.

The external-consumer fixtures live in `tests/external_consumer/`. The registry
records every component’s package dependencies, examples, tests, and copy
recipe. From the repository root, run
`./kit/tools/validate_external_consumer.ps1` to build every package import and
all 14 source-copy recipes outside this checkout.

The [Command Palette Quick Start](../examples/command_palette_quick_start/main.odin)
is the shortest complete example of an application using AliKit. The separate
[Command Palette reference application](../examples/command_palette/main.odin)
shows a custom presentation, optional appearance settings, and a full workspace
scene. The [Dialog](../examples/dialog_quick_start/main.odin) and
[Data Grid](../examples/data_grid_quick_start/main.odin) guides also link to
small runnable examples alongside their larger reference applications. The
[Icon Picker Quick Start](../examples/icon_picker_quick_start/main.odin) shows
the stock inline composite without importing `alicorn:runtime`.

The tree example shows how an application builds a visible preorder projection
and handles expansion while AliKit owns reusable navigation and presentation:
[`examples/tree_view`](../examples/tree_view/main.odin).

## Choosing palette search behavior

Use the built-in substring mode when each whitespace-separated query term
should match contiguously in an item's title, description, or keywords. ASCII
letters compare without case; non-ASCII UTF-8 bytes compare exactly.

Use `Search_Mode.Caller_Filtered` when the application already has a matcher,
aliases, ranking, or recency policy. Build a fresh result slice for each
description and input turn, preserving stable, unique, nonzero `Item_ID` values.
The palette keeps selection by item ID rather than filtered row index.

See [the command-palette guide](command-palette.md) for the complete API,
ownership and lifetime rules, native callback wiring, presentation options,
and IME limitations.

See [the Tree View guide](tree-view.md) for stable row identity, full and paged
visible-row windows, keyboard behavior, context-menu targeting, and the
application-owned data contract.

See [the icon picker guide](icon-picker.md) for a complete copyable custom
composite with two appearances and named parts,
[the palette-parts guide](palette-parts.md) for the parts-based result-list
variant and its ownership boundary, [the radio group guide](radio-group.md)
for a small controlled compound control with explicit radio semantics and
composable item rendering, [the progress guide](progress.md) for determinate and
indeterminate progress with a published numeric range and linear/ring parts,
[the segmented guide](segmented.md) for the shared single-selection behavior's
second consumer and its moving indicator, [the notices guide](notices.md) for runtime
toast helpers and copyable inline card parts, [the sidebar guide](sidebar.md)
for the flat navigation rail and its collapsed presentation, and
[the table guide](table.md) for the static presentation table, [the data grid guide](data-grid.md) for the interactive dataset grid, [the dialog guide](dialog.md) for modal contracts, [the menu guide](menu.md) for anchored dropdowns, [the scroll area guide](scroll-area.md) for bounded scrolling, [the number field guide](number-field.md) for precise values, and [the XY pad guide](xy-pad.md) for two values at once. The measured stock-vs-parts comparison,
contract coverage, and core-requirement list live in
[the issue 3 research record](research/issue-003-parts-pilot.md) and\n[the issue 5 shared-behavior record](research/issue-005-selection-and-shared-behaviors.md).

## Published catalog

The static catalog in [`website/`](../website/) renders every component page
with a runnable example link, copyable source, ownership and input contracts,
theme roles, API reference, test coverage, and an authored SVG reference target.
The targets describe intended composition; they are not desktop captures or
proof of native pixel output. Desktop application screenshots are not included
in the documentation. Rebuild it from the repository root with
`cd kit/website && npm ci && npm run build`. The machine-readable registry seed is
[`components.json`](../components.json).

## Not available in Kit yet

Calendars, color pickers, split panes, terminals, and rich editors are not
available AliKit components. Tables and data grids are non-spanned; row/column spans, built-in sorting/filtering, submenus, and cell editing are P1 or application policy. Scroll Area exposes an optional per-region scrollbar thumb role; per-region track/corner overrides are not exposed. A tree-style sidebar with nested sections is a later Sidebar variant. Add a
component when a real application need demonstrates reusable behavior; keep
application-specific data and policy in the application, and keep independent
domain engines outside the UI runtime where practical.

Copyable source components are intentionally small enough to copy and change:
start from `icon_picker/icon_picker.odin` and its example, or from the
`palette_parts` result list. A copy is application code; it may edit drawing,
omit optional parts, and add bespoke interactions with ordinary state and
scoped input. Do not copy a second runtime, state store, or modal policy.

## Authoring conventions

For practical sizing, alignment, virtual-list, and text-overflow patterns, see the
[layout cookbook](layout-cookbook.md).
The component-by-component coverage and validation limits are recorded in the
[authoring-quality sweep](research/authoring-quality-sweep.md).

AliKit components are ordinary Odin procedures. Keep persistent interaction
state in an explicit caller-owned `State` only when the component needs it;
add `init`/`destroy` only when it owns resources. Return `bool` for a simple
value change, a typed event when callers must distinguish several actions,
and an explicit status/result for fallible operations. Presentation-only
components return no value.

Components should use Alicorn's built-in semantic theme roles by default, so
first use needs no JSON compilation or theme registration. A component with
optional extension roles can expose its own recipe or appearance values.
Applications that install a custom theme validate component contracts once
during initialization; contract setup does not belong in each widget call.

For input, register the component's retained owner and handled keys/pointers
during `build`. Alicorn delivers those events to the next description, where
the component can read fresh application data. Prefer this scoped routing with
`ui.run`; use manual `Application` callbacks and `handle_key` helpers only
when an application needs a lower-level host loop. Preserve Alicorn's IME,
focus, modal, and event-ordering rules rather than keeping a second event loop
inside a component.
