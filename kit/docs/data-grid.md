# Data Grid

`alicorn:kit/data_grid` is the interactive dataset grid split out of the P0 table.
It owns roving cell focus, row reveal, accepted-selection
publication, and cell activation proposals. The application owns columns, rows,
stable keys, sorting, filtering, and the accepted selection.

Use it for an application-owned dataset with cell navigation. Use
[Table](table.md) for static document-style presentation with intrinsic wrapped
rows and ordinary document navigation.

## Responsibility split

| Layer | Responsibility |
| --- | --- |
| Alicorn | Grid tracks, virtual list, semantic collections, table roles, focus traversal, pointer hit testing, `semantic_collection_virtual_item`. |
| `table_core` | Shared `Column`/`Cell`/`Row`/`Alignment`/`Sort_State` shapes, column tracks, header surface/row/cell scaffolding, cell semantics, and surface fallback. |
| `data_grid` | Interactive body composition, nested row/cell collections, roving cell coordinates, row reveal, sort-header proposals, one activation proposal, theme contract. |
| Application | Columns, rows, stable keys, comparators, filters, accepted selection, dispatch, editing policy. |

The component retains only ephemeral focus/proposal state. It publishes
`Selected`/`Current` from caller values and never mutates selection.

The Quick Start imports `alicorn:ui` and `alicorn:kit/data_grid`. The reference
application additionally imports `alicorn:runtime` to route app-owned
accessibility requests: a virtual row's `.Reveal` request must be mapped to the
application's current row projection, and the filter's `.Set_Value` request
must update its owned text buffer. The component exposes
`handle_semantic_reveal_request` for the row mapping; the application drains
the shared semantic request queue so requests for other controls remain under
application policy. The reference app also owns the 200-row fixture, search
projection, sorting, and responsive column widths. It reads the viewport
through the UI callback context to choose a bounded visible-row count.

## Runnable examples

- [Quick Start](../examples/data_grid_quick_start/main.odin): three caller-owned
  rows, two columns, and controlled selection. It is the smallest complete
  consumer and imports only `alicorn:ui` and `alicorn:kit/data_grid`.
- [Reference application](../examples/data_grid/main.odin): a filterable,
  sortable 200-row project list used by the authoring-reliability benchmark.

`alicorn:kit/table_core` is the shared presentation layer used by both this grid and
[Table](table.md). It owns the common data shapes, column tracks, header parts,
and cell semantic scaffolding; `data_grid` keeps its distinct managed-focus,
roving, reveal, and proposal layer.

For a long virtualized body, the shared header track grid reserves Alicorn's
`SCROLLBAR_THICKNESS` inside the full-width header surface. This keeps its
decoration continuous while header and body calculate fractional columns from
the same usable width. `data_grid` requests that gutter only when the row count
exceeds `max_visible_rows`; short datasets do not leave a blank scrollbar
strip. Both components use the same header slot in `table_core`.

## Package example and source-copy recipe

Production source closure: `data_grid/data_grid.odin`, `table_core/table_core.odin`,
`theme_contract/contract.odin`. The complete recipe is in
[`components.json`](../components.json); place copied files in sibling packages and apply
its `importRewrites`. The copied source uses local package imports instead of `alicorn:kit/...`.
For native SDL_GPU builds, follow Alicorn’s [Getting Started guide](../../docs/getting-started.md). Tests and examples live under `kit/`. The import
snippet below shows ordinary collection-based package use.


```odin
import ui "alicorn:ui"
import data_grid "alicorn:kit/data_grid"

event := data_grid.data_grid(
	ctx,
	&app.view,
	app.columns[:],
	app.projection[:app.visible_count],
	app.selection,
	data_grid.Options{accessible_label="Documents", row_header=true,
		max_visible_rows=10, row_height=30},
	key=ui.key_string("documents"),
	instance_id=1,
	recipe=app.recipe,
)
switch event.kind {
case .Activated:
	app.selection = data_grid.Selection{row_key=event.row_key, column_key=event.column_key}
case .Sort_Proposed:
	app.toggle_sort(event.column_key)
}
```

Call `data_grid.request_focus(&state)` to focus the active cell, or the grid root while the active row is unrealized.

For virtualized rows, drain Alicorn's semantic request queue from the
application and dispatch each request to its owner. The reference app also
adopts `.Set_Value` into its filter buffer:

```odin
import ui "alicorn:ui"
import data_grid "alicorn:kit/data_grid"
import alicorn "alicorn:runtime"

filter_node, filter_found := alicorn.node_by_key(
	ctx.runtime, ui.key_string("grid-example-filter"), .Text_Field)
filter_id: alicorn.Semantic_ID
if filter_found { filter_id = alicorn.semantic_visual_id(filter_node) }
for {
	request, found := alicorn.semantic_request_pop(ctx.runtime)
	if !found { break }
	if request.kind == .Perform && request.id == filter_id && request.action == .Set_Value {
		_ = ui.text_buffer_set(&app.query, request.text_value)
	} else if request.kind == .Reveal {
		_ = data_grid.handle_semantic_reveal_request(
			&app.view, ctx.runtime,
			app.projection[:app.visible_count], 1, request)
	}
	alicorn.semantic_request_event_destroy(ctx.runtime, &request)
}
```

The queue is shared by the whole application. Keep draining until empty and
dispatch other `.Perform` and `.Reveal` requests to their owning controls
before destroying each event.

## Parts and identities

| Part | Identity | What can be omitted or replaced |
| --- | --- | --- |
| Grid | `grid_semantic_id(instance_id)` | Always present. Publishes `Table` (grid roles are pending in Alicorn). |
| Header row | `header_row_semantic_id(instance_id)` | Omit with `Options.hide_header`. |
| Header cell | `header_cell_semantic_id(instance_id, column_key)` | Publishes `Table_Column_Header`; `Column.sortable` adds a Press action and `Sort_Proposed`. |
| Body row | `row_semantic_id(instance_id, row_key)` | Nested `Table_Row`. |
| Body cell | `cell_semantic_id(instance_id, row_key, column_key)` | `Table_Cell` / `Table_Row_Header`; selected/current states. |

`Column`, `Cell`, `Row`, `Alignment`, and `Sort_State` are aliases of
`alicorn:kit/table_core` shapes. `Column.sort` is presentation input only: the application changes its
projection and the accepted direction. Separator rows do not exist here; the
grid is a dataset.

## Styling, motion, and theme

`Recipe` declares four optional namespaced roles: header surface, row surface,
selected row surface, and selected cell surface. `Style` carries corner radius,
focus outline width, and selected-cell outline width. `Options` carries row and
header heights, visible rows, gaps, padding, and text sizes.

Selection is shown by row fill plus a selected-cell surface and accent outline,
not color alone. Roving focus and reveal are immediate; there is no animation.

## Keyboard and accessibility contract

- **Tab** reaches the grid once. Body cells are not separate Tab stops.
- **Up/Down** move the focused row, skipping disabled rows and preserving the
  column. **Page Up/Down** move by `max_visible_rows` and clamp to the first/last
  enabled row. **Left/Right** move the cell coordinate within the row;
  **Home/End** target the first/last column.
- **Return/Space** propose the active cell; pointer activation and semantic
  activation use the same proposal path.
- Disabled rows publish `Disabled`, skip navigation, and do not activate.
- The collection publishes `Table` with accessible name, logical row count,
  selected row, and current row. Rows publish `Table_Row`, `Selected`,
  `Current`, and `Disabled`. Header cells publish `Table_Column_Header` with
  sort direction and a Press action when sortable.
- Focus stays on the grid owner; the cell coordinate moves through the roving
  model.
- Not claimed: cell spans, editing, multi-select, column resizing/reordering,
  built-in sorting/filtering, or a composite grid role.

### Grid-role decision

Alicorn’s current `Semantic_Role` enum contains `Table`, `Table_Row`,
`Table_Cell`, `Table_Column_Header`, and `Table_Row_Header`, but **no** `Grid`
or `Grid_Cell`, even though AccessKit has `ROLE_GRID`/`ROLE_GRID_CELL`. v1 uses
the table roles and records the grid-role question as an Alicorn-side proposal:
adding `.Grid`/`.Grid_Cell` plus collection support is an Alicorn change, not an
AliKit private semantic layer.

The founder's #238 revision proposes separate `.Table` vs `.Data_Grid` pattern
kinds in `testui`. Until that lands, tests use explicit drive assertions and the
existing `.Roving_Grid`-style navigation expectations are documented rather than
claimed as a pattern.

## Conformance tests

`data_grid/data_grid_test.odin` covers:

- identities, column tracks, and theme diagnostics;
- the `.Data_Grid` `testui.pattern_check` positive run over focused-cell
  navigation, disabled-row skipping, reveal, and activation/selection parity;
- `Table` logical count, nested row/cell collections, row-header cells,
  selected/current coordinates;
- Up skipping a disabled row, Down, Home/End columns, Return activation, and
  pointer activation parity;
- sortable header semantics, direction description, Press action, and
  `Sort_Proposed`;
- 200-row virtualization with virtual semantic rows and Page Down reveal;
- semantic Table bounds covering the header and realized virtual-list rows;
- shared header/body tracks with and without a scrollbar, first-row clipping,
  visible cell text at 1280, 960, and 760 px widths, and retained header
  identity across scrollbar appearance/disappearance;
- fractional TestUI presentation scales at 1×, 1.25×, 1.5×, and 2×;
- the full 200-row reference application's visible first row, table bounds,
  toolbar separation, and viewport containment at 1280 × 800, 960 × 720, and
  760 × 640;
- the runnable example build against the Alicorn checkout and its standard native build setup.

The `.Data_Grid` `testui.pattern_check` (from #238) is wired into
`data_grid/data_grid_test.odin` over a fully realized headerless fixture, because
the checker requires every logical row realized and uses the Table-role carrier.
Existing explicit assertions cover headered grids, virtualization, and sortable
headers.

## Limits

- Headless tests do not prove a physical screen-reader grid session or pixels.
- TestUI fractional-scale checks do not replace native DPI captures; no native
  pixel comparison is claimed by the reference authoring result.
- Non-spanned only; columns cap at 64. Virtual rows publish cells only when
  realized.
- Every logical row still gets a virtual `Table_Row` semantic description so
  assistive technology can navigate rows outside the viewport. The component
  therefore walks all rows when it is described, and Alicorn retains row-level
  semantic entities for the logical dataset. Visual work is viewport-bounded;
  total semantic work and storage are not. The current 200-row checks do not
  establish CPU or memory behavior for much larger datasets.
- Treat `max_visible_rows` as a visual realization limit, not a bound on total
  dataset cost. In the 2026-11 retained-description probe, a fixed 1280 × 800
  view with 12 realized rows took 1.259 ms p50 to describe 10,000 logical rows
  and 30.277 ms p50 for 100,000 rows; the 100,000-row child process peaked at
  273.0 MB RSS. These CPU-only measurements include the application callback,
  retained reconciliation, and semantic synchronization, and RSS includes the
  application-owned data and TestUI. They are not renderer or GPU timings. See
  the [Data Grid scaling report](research/authoring-reliability/results/data-grid.md#follow-up-retained-description-scaling)
  for the method, per-stage samples, idle checks, and comparison limits.
- Pass the actual collection represented by this grid. Filtering or sorting
  should produce that collection's current projection before calling
  `data_grid`; avoid including unrelated rows merely to imply a larger result
  count. Pagination can bound the grid's logical page when that page is the
  collection presented to the user, but applications must expose the broader
  result context and navigation themselves. For a single accessible grid with
  very large logical row counts, include semantic-row work in the benchmark.
  Preserving offscreen row access without materializing one virtual semantic
  row per logical row would require an Alicorn-side collection-level provider
  or equivalent lazy query API; AliKit must not hide that cost by dropping
  offscreen semantics.
- Sorting and filtering are application callbacks over the projection.

## Compatibility

This reference is built and tested with the Alicorn source revision in the
same checkout. The supported compiler and native prerequisites are recorded
in [Alicorn Getting Started](../../docs/getting-started.md).

## Source map

- [Package](../data_grid/data_grid.odin)
- [Shared presentation](../table_core/table_core.odin)
- [Tests](../data_grid/data_grid_test.odin)
- [Example](../examples/data_grid/main.odin)
- [Theme JSON](../examples/data_grid/theme.json)
