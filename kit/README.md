# AliKit

AliKit is Alicorn’s collection of reusable application components for Odin. It lives in this repository under `kit/` and uses the same retained runtime, public UI APIs, semantics, layout, and host input as the rest of Alicorn. It adds no second UI tree, state store, or application lifecycle.

Applications can start with a complete component, compose its public parts, or copy a source closure and make it application code. The application owns domain state, ranking, routing, and dispatch; Kit owns reusable interaction behavior and presentation parts.

```odin
import ui      "alicorn:ui"
import tree    "alicorn:kit/tree_view"
import palette "alicorn:kit/command_palette"
```

All imports resolve through the single Alicorn collection:

```sh
odin build . -collection:alicorn=/path/to/alicorn
```

There is no separate Kit checkout, revision pin, or Odin collection. The same import paths work from an Alicorn source checkout or a vendored Alicorn directory. Native setup, including AccessKit, is documented in [Getting Started](../docs/getting-started.md).

## Start here

- [Component catalog](docs/components.md) — package inventory, ownership, and when to use each component.
- [Command Palette guide](docs/command-palette.md) — caller-owned commands, search, focus, and result parts.
- [Tree View guide](docs/tree-view.md) — stable identities, visible-row projections, and keyboard navigation.
- [Icon Picker guide](docs/icon-picker.md) — a complete copyable custom composite.
- [Radio Group guide](docs/radio-group.md) — controlled radio behavior and composable item rendering.
- [Segmented Control guide](docs/segmented.md) — single-selection behavior and a moving indicator.
- [Data Grid guide](docs/data-grid.md) — virtualized cells, focus, selection, and sort proposals.
- [Dialog guide](docs/dialog.md) and [Menu guide](docs/menu.md) — modal and anchored surfaces.
- [Component authoring standard](../docs/component-authoring.md) — the five-point contract for reusable components.
- [Catalog website](website/README.md) — local development and publication notes.

## Packages

The 14 user-facing components are Command Palette, Palette Parts, Tree View, Icon Picker, Radio Group, Progress, Segmented Control, Notices, Sidebar, Table, Data Grid, Dialog, Menu, and Scroll Area.

Supporting packages expose pure or shared behavior and presentation:

- `palette_model/` and `tree_model/` — UI-independent models for palette and tree interactions.
- `selection/` — reusable single-selection behavior over borrowed keyed items.
- `table_core/` — shared Table and Data Grid presentation shapes.
- `theme_contract/` — setup-time validation for namespaced theme roles.

The full package list, responsibilities, examples, and copyable-source details are in the [catalog](docs/components.md). `components.json` records each component’s source closure, dependencies, public contracts, examples, and conformance tests.

## Develop and validate

Run commands from the Alicorn repository root:

```sh
./tools/test.sh kit/command_palette
./tools/test.sh kit/tree_view
```

On Windows, `kit/tools/test.ps1 -Odin odin` runs the Kit package and example suite. The repository-wide test and check entry points are documented in [Development](../docs/development.md).

To work on the static catalog:

```sh
cd kit/website
npm ci
npm run dev
npm run build
```

The website is generated from the Kit package pages and the repository’s component registry. It documents the Odin implementation; it does not recreate components in JavaScript.

## Architecture

- Alicorn owns runtime, UI, layout, rendering, host input, focus infrastructure, and TestUI.
- Kit owns reusable component behavior and presentation built on Alicorn’s public APIs.
- Applications own domain data, accepted values, product policy, and command dispatch.
- Pure behavior packages stay usable without creating a UI or window.

Do not add a second component framework or reach into private runtime storage. Apply the [two-consumer rule](../docs/component-authoring.md) before extracting shared interaction policy into Alicorn.
