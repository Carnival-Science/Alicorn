# Layout in Alicorn

Alicorn layout is a negotiation between the space a parent can provide and the
space its children need. Children are measured, the parent allocates space, and
the runtime resolves their final positions and sizes. Most layouts can be
understood by asking four questions:

1. **How much space does this element need?** Its explicit size, natural
   content size, or a fit-content rule supplies the answer.
2. **Can it grow?** A positive `grow` weight shares surplus along the parent's
   main axis.
3. **Can it shrink?** `compress_weight` lets a child surrender space from its
   measured ideal toward a hard minimum.
4. **Where does it go?** Alignment and justification place children inside
   their allocated space.

Start with `ui.row` and `ui.column`. Reach for the other tools when a specific
layout problem asks for them. Layout sizes, gaps, padding, split positions and
positioned coordinates are **logical units**; do not multiply them by the
display scale. The snippets assume `ctx: ^ui.UI` and imports named `ui` for
`alicorn:ui` and `alicorn` for `alicorn:runtime`; app-specific values and helper
procedures are identified in their examples.

## Find the layout tool by the problem

| I want to… | Use |
| --- | --- |
| Arrange controls horizontally or vertically | `ui.row` and `ui.column` |
| Fill the remaining space | Weighted `grow` |
| Shrink gracefully in a narrow window | `compress_weight` and minimum sizes |
| Size a panel around its contents | `LAYOUT_SIZE_FIT_CONTENT` on a Row or Column Container |
| Make adjacent panels equally tall | A fit-content Row with `.Stretch` alignment |
| Align labels across independent rows | Shared-track Grid |
| Make a resizable sidebar | Split |
| Change composition when a component gets narrow | Adaptive region |
| Place labels on a waveform or timeline | Positioned children |
| Limit a content-sized list's viewport | Fit-content Scroll Region with `max_height` |
| Display thousands of fixed-height records | `ui.virtual_list` |
| Keep descendant layout changes inside stable bounds | Layout boundary (advanced) |

## Start with Row and Column

`ui.row` lays children out horizontally; `ui.column` lays them out vertically.
Both are ordinary retained containers. Their default height is fit-content,
their width fills the allocated width, and their children use the same layout
rules as any other container. Scoped calls belong directly in an `if`
condition so Odin closes the scope at the end of the block:

```odin
if ui.column(ctx, padding=16, gap=12) {
	ui.text(ctx, "Project settings")
	if ui.row(ctx, gap=8) {
		ui.button(ctx, "Cancel")
		ui.button(ctx, "Save")
	}
}
```

Use `gap` for equal space between children and `padding` for space inside the
container. `align` controls placement across the cross axis; `justify` controls
the main axis. A Row's main axis is horizontal; a Column's is vertical. The
default `align=.Stretch` fills an available cross axis for children whose
dimension is unspecified.

## How a Row shares width

A Row uses one allocation order for its inner width:

1. **Reserve padding and gaps.** The available width is the Row's inner width
   minus the gaps between children.
2. **Size explicit and rigid children first.** Children with an explicit
   `width >= 0`, boxes and images with explicit sizes, and rigid content-sized
   leaves such as buttons keep their size, clamped by `min_width` and
   `max_width`. An explicit `LAYOUT_SIZE_FIT_CONTENT` container is also
   content-sized here, not flexible.
3. **Share the remaining width between unsized flow containers.** A `ui.column`,
   `ui.row` or `ui.panel` in a Row whose `width` is unspecified (`-1`) is
   flexible with a default weight of 1. Remaining width is divided by these
   weights, not by content: two equivalent unsized columns in a 300-unit Row
   with a 10-unit gap each receive 145 units, even when one contains much more
   text than the other. The longer text wraps inside its share.
4. **Apply explicit weights.** A positive `grow` weight replaces that child's
   default weight of 1. `grow=2` beside an unsized column takes two shares to
   one; explicit `width` or `FIT_CONTENT` keeps a child out of the flexible
   pool. Supplying `compress_weight` opts a child out of the default flexible
   weight and uses the existing shrink-from-content rule instead.
5. **Clamp and redistribute.** Each flexible share respects `min_width` and
   `max_width`. A child that reaches its maximum leaves the rest for remaining
   flexible siblings; if all reach their maximum, `justify` distributes the
   leftover space. Hard minima are never violated: when they cannot all fit,
   the Row overflows and reports it.
6. **Keep text reachable beside rigid actions.** Ordinary short labels and
   buttons stay content-sized. In a Row that has a rigid companion, a
   default-width `ui.text` or `ui.text_field` leaf gives up width under a
   deficit, down to its `min_width` (0 unless set), so the companion stays
   readable and clickable. Short labels do not grow; explicit widths,
   `max_width` or a sibling flexible text field leave the text at its content
   size. A default `ui.text` wraps; with `overflow=.Ellipsis` it stays on one
   line and ellipsizes. Either way the node's semantic value remains the full
   string, and a text field keeps its full committed value.

```odin
// Two flexible columns share the remaining width equally.
if ui.row(ctx, key="pair", gap=10) {
	if ui.column(ctx, key="left") {
		ui.text(ctx, "Short label")
	}
	if ui.column(ctx, key="right") {
		ui.text(ctx, "A longer paragraph wraps inside its equal share.")
	}
}

// A long destination path yields to the trailing action.
if ui.row(ctx, key="destination-row", gap=8, align=.Center) {
	ui.text(ctx, app.destination)
	if ui.button(ctx, "Change") { open_destination_picker(app) }
}
```

### Migration from fixed defaults

Unsized columns used to measure as 80-unit content boxes. Choose deliberately
now:

```odin
// Deliberate fixed columns: each keeps exactly 80 units.
if ui.row(ctx, gap=10) {
	if ui.column(ctx, width=80) { ui.text(ctx, "Fixed") }
	if ui.column(ctx, width=80) { ui.text(ctx, "Fixed too") }
}

// Deliberate content-sized columns: each hugs its own widest content.
if ui.row(ctx, gap=10) {
	if ui.column(ctx, width=alicorn.LAYOUT_SIZE_FIT_CONTENT) { ui.text(ctx, "Short") }
	if ui.column(ctx, width=alicorn.LAYOUT_SIZE_FIT_CONTENT) { ui.text(ctx, "A longer label") }
}

// Unequal flexible shares: 2/3 and 1/3 of the remaining width.
if ui.row(ctx, gap=10) {
	if ui.column(ctx, grow=2) { ui.text(ctx, "Main") }
	if ui.column(ctx) { ui.text(ctx, "Side") }
}
```

A `fit-content` column ignores equal sharing and measures its natural content.
An explicit-width column leaves any unused space to `justify` and the other
flexible children. Ordinary buttons, checkboxes, sliders and short labels keep
their content size; only unsized flow containers and the shrinking text leaf
rule above are flexible by default.

To line up a label with the controls beside it, center the Row:

```odin
if ui.row(ctx, height=44, gap=8, align=.Center) {
	ui.text(ctx, "Volume")
	ui.button(ctx, "Mute")
}
```

A Row places text by its line box, which comes from the font and not from the
letters, so `ABC`, `gyp` and `123` sit at the same height. Give the text no
height: a text with its own `height` is placed as that whole box and draws from
its top. Use `.Baseline` instead when texts of different sizes should share a
line.

A Column works the same way across its width. `align=.Center` centers a caption
under a control, and `.End` moves it to the trailing edge. Text too long for the
Column still wraps or is cut at the Column's width.

### Choose what happens when content overflows

Choose the layout direction first, then the axes that can scroll.
The same options work with `ui.row_begin` and `ui.column_begin`.

```odin
if ui.row(ctx, height=56, overflow=.Scroll_X, gap=8) {
    ui.button(ctx, "Open project")
    ui.button(ctx, "Export selection")
}

if ui.column(ctx, key="settings", height=-1, grow=1, gap=14,
    overflow=.Scroll_Y, label="Settings") {
    ui.text_field(ctx, "Name", &app.name)
    ui.checkbox(ctx, "Show grid", &app.show_grid)
}
```

`Overflow.Default` preserves the existing `clip` argument. `Visible` allows
content outside the bounds; `Clip` clips without scrolling; `Scroll_Y` creates
the existing focusable, retained vertical Scroll View. A fixed `height` makes a
fixed viewport. `grow=1` gives the column a share of remaining parent space.
With fit-content sizing, content determines the height; a typed `sizing`
constraint such as `sizing(max_height=ui.logical(280))` caps that height and
scrolls the excess.

Use `.Scroll_Both` for content that can exceed either dimension.
With horizontal scrolling, text takes its natural width. Give wrapping text
a width or maximum width to bound its lines. A fit-height container includes
the horizontal bar when needed. With fixed dimensions, bars take space
inside the viewport and can cause each other to appear in the same frame.

The legacy `clip=true` conflicts with `.Visible` and is redundant with
`.Clip` or any scroll mode. Panels also accept `overflow` and keep their surface while their contents scroll. See the
[overflow decision and phase tracker](decisions/overflow-properties.md).

### Find accidental overflow

In development (`-debug`) and test builds (`odin test`), Alicorn audits the
settled layout and reports accidental overflow with source locations; release
builds compile the audit out. The finding names the offending child and its key
or identity, the constraining parent, the child's description call site, the
axis, available and required extents, and a suggested fix. `TestUI` returns
`Status.Layout_Overflow` for a settled turn with a finding and exposes the
report through `testui.overflow_text(&h)`; `alicorn.layout_overflow_report`
returns the same list headlessly. Disable the audit for a development/test
build with `-define:ALICORN_LAYOUT_OVERFLOW_DIAGNOSTICS=false`, or the TestUI
turn check with `-define:ALICORN_TESTUI_CHECK_OVERFLOW=false` or
`check_overflow=false` on one handle. The full rules and query API are in the
[diagnostics guide](application-mutation-diagnostics.md#layout-overflow-diagnostics).

Intentional overflow is quiet: scrolling regions and virtual lists,
`clip=true` containers and ancestors, single-line `.Ellipsis`/`.Clip` text
leaves, overlays, and transient motion. A 0.5-unit rounding excess is not
reported. Findings are deduplicated by offending node and axis, cleared after a
viewport resize, and re-reported only if the next settled layout still fails.

The Export fixture ([`testui/overflow_fixture_test.odin`](../testui/overflow_fixture_test.odin))
keeps an impossible explicit path minimum so the diagnostic is exercised even
after the Row defaults make the ordinary long-path case fit. A real report:

```text
Alicorn: layout overflow (1)

  alicorn.ui.root/export/destination-row/destination
    constraining parent: alicorn.ui.root/export/destination-row
    described at .../testui/overflow_fixture_test.odin:34:4 (text)
    axis: horizontal; available 380.00, required 429.86 (overflow 49.86)
    suggestion: reduce destination min_width to <= 310.14
```

## Fill the space left over with grow

A positive `grow` weight receives a share of **surplus main-axis space** after
padding, gaps and rigid children have been accounted for. In a Row, an unsized
flow container has the same default weight of 1 without an explicit `grow`; an
explicit `grow` value replaces that default weight for the child. Weights are
ratios; they are not percentages of the parent's full width or height. A
grower starts at its minimum and grows up to its maximum. If every grower
reaches its maximum, the remaining space is handled by `justify`.

![A Row's remaining space is split between grow weights 1 and 2.](assets/layout/grow-allocation.svg)

```odin
if ui.row(ctx, width=590, padding=8, gap=8) {
	ui.box(ctx, width=100, height=56)
	if ui.panel(ctx, grow=1, height=56) {}
	if ui.panel(ctx, grow=2, height=56) {}
}
```

In this example, the fixed child takes 100 units, padding takes 16, and the two
gaps take 16. The remaining 458 units are divided approximately 153 to 305.
Use `grow` when an element should consume available room, such as a main editor
beside a fixed-width sidebar.

## Grow and compression solve different problems

Grow starts at a minimum and receives surplus. Compression starts at the
measured ideal and gives up space only when the parent is short. Leaf controls
such as buttons are rigid by default, while unsized flow containers in a Row
are flexible with default weight 1 and a text leaf beside a rigid action can
yield width under a deficit (see
[How a Row shares width](#how-a-row-shares-width)). Set a positive
`compress_weight` to opt any child into explicit compression from its measured
ideal, and set `min_width` or `min_height` when the smallest acceptable size
matters.

![A compressible child gives up space toward its minimum while rigid siblings keep their sizes.](assets/layout/compress-allocation.svg)

```odin
if ui.row(ctx, width=240, gap=8) {
	ui.box(ctx, width=72, height=40)
	if ui.layout(ctx, ui.layout_style(.Column,
		width=120, height=40, min_width=48, compress_weight=1),
		key="description") {
		ui.text(ctx, "Long description that can wrap")
	}
	ui.box(ctx, width=72, height=40)
}
```

Here the preferred widths plus gaps total 280 units, so the middle child gives
up 40 units. It stops at its 48-unit minimum. Alicorn preserves hard minimums;
if they cannot all fit, the layout overflows and the runtime reports the
unresolved extent. It does not silently shrink content below its declared
minimum.

## Size a container to its contents

`FIT_CONTENT` asks a supported container to measure its realized flow children
and derive that axis from their content. It is different from an unspecified
size (`-1`), which follows the parent's allocation policy. Row and Column
Containers support fit-content width and height; a Scroll Region can use
fit-content height to size its viewport from its declared content extent.
Constraints from `min_*`, `max_*`, and the parent still apply.

For a Column, fit-content width is its widest flow child and fit-content height
sums child heights, gaps and padding. For a Row, fit-content width sums child
widths, gaps and padding. Its fit-content height is the tallest child after
the Row assigns widths, so wrapped text contributes its actual height. These
are bounded measurements, not a general constraint solver. Positioned
children and unrealized virtual rows do not contribute to a container's
fit-content size.

### Equal-height panels

A fit-content Row measures to its tallest child. With the default
`align=.Stretch`, a child Container whose height is unspecified (`-1`) stretches
to that resolved Row height. An explicitly fit-content child stays at its
natural height. This is useful for settings cards, channel strips and
side-by-side inspectors with different amounts of content.

![In a fit-content Row, unspecified-height children stretch while explicit fit-content children remain natural.](assets/layout/fit-content-row.svg)

```odin
if ui.row(ctx, width=520,
	height=alicorn.LAYOUT_SIZE_FIT_CONTENT,
	gap=12, align=.Stretch) {
	if ui.panel(ctx, width=248, height=-1, padding=12) {
		ui.text(ctx, "Short panel")
	}
	if ui.panel(ctx, width=248,
		height=alicorn.LAYOUT_SIZE_FIT_CONTENT, padding=12) {
		ui.text(ctx, "A taller panel with more content")
		ui.text(ctx, "Another line")
	}
}
```

The first panel's unspecified height stretches to the Row's resolved height.
The second explicitly asks for its natural fit-content height. Use the
[typed sizing helpers](guide.md#typed-sizing-prototype) when declarations
should avoid float sentinels; their fit-content values lower to these same
runtime rules.

## Align columns across rows with Grid

Separate Rows measure their children independently. If labels have different
widths, the values in each Row can start at different positions. A shared-track
Grid defines each column once and aligns cells across all rows—particularly
useful for property inspectors and settings forms.

![A shared Grid track keeps labels and values aligned across rows.](assets/layout/shared-grid-tracks.svg)

```odin
columns := [2]alicorn.Grid_Track{
	alicorn.grid_auto(),
	alicorn.grid_fraction(1),
}
rows := [3]alicorn.Grid_Track{
	alicorn.grid_auto(), alicorn.grid_auto(), alicorn.grid_auto(),
}
if alicorn.grid_begin(ctx, "properties", columns[:], rows[:],
	style=ui.layout_style(width=480, height=120), gap_x=8, gap_y=4) != 0 {
	name := ui.text(ctx, "Name")
	_ = alicorn.grid_cell(ctx, name, 0, 0)
	name_value := ui.text(ctx, "Room tone")
	_ = alicorn.grid_cell(ctx, name_value, 0, 1)

	duration := ui.text(ctx, "Duration")
	_ = alicorn.grid_cell(ctx, duration, 1, 0)
	duration_value := ui.text(ctx, "00:42.5")
	_ = alicorn.grid_cell(ctx, duration_value, 1, 1)
	// Assign every remaining direct child to its own Grid cell.
	alicorn.grid_end(ctx)
}
```

Tracks can be fixed, auto-sized, fractional, or bounded with `grid_min_max`.
Every child must be emitted directly inside the Grid and assigned a cell with
`grid_cell`; v1 has no automatic placement. The solve has a bounded number of
stages, supports width-dependent content such as wrapped text, and does not
iterate to convergence. Content-sized outer Grids and arbitrary cyclic sizing
are not supported.

## Let the user resize a pane with Split

Use Split for a draggable divider between two regions, such as a navigation
sidebar and an editor. The initial position is an absolute logical-unit
preference. Resizing can temporarily clamp the resolved divider to satisfy
available space and pane minimums; when space returns, the preference is
restored. Dragging updates the preference. Nest two-pane Splits to make more
panes.

```odin
split := alicorn.split_begin(ctx, "workspace-split", .Horizontal, 240,
	min_first=160, min_second=280,
	style=ui.layout_style(.Row, height=480, clip=true),
	label="Workspace panes")
if split.id != 0 {
	if alicorn.split_first_begin(ctx, split) != 0 {
		// Describe the navigation sidebar.
		alicorn.split_first_end(ctx, split)
	}
	_ = alicorn.split_divider(ctx, split, thickness=1, hit_size=10)
	if alicorn.split_second_begin(ctx, split) != 0 {
		// Describe the main editor.
		alicorn.split_second_end(ctx, split)
	}
	alicorn.split_end(ctx, split)
}
```

The divider's hit target can be wider than its painted line. Its resting color
uses the active theme's `Border` role; hover and drag use `Accent_Hover` and
`Accent_Pressed`. Override the resting appearance with a semantic role or an
explicit color when describing the divider:

```odin
_ = alicorn.split_divider(ctx, split, role=alicorn.Style_Color_Role.Accent)
_ = alicorn.split_divider(ctx, split, color=alicorn.Color{0.28, 0.42, 0.58, 1})
```

An explicit color takes precedence over `role` for the resting state. Theme
roles continue to control hover and drag feedback. If pane minimums exceed the
available width or height, Alicorn preserves the minimums and reports/clips
overflow rather than violating the constraints.

## Adapt composition to the space a component receives

An adaptive region chooses between two authored presentations based on its
actual assigned **inner width**. This is not a window-size breakpoint: the same
component can choose a compact presentation inside a narrow sidebar while
another instance in the main window stays wide.

![The adaptive region chooses from its parent-assigned inner width.](assets/layout/adaptive-width.svg)

```odin
alicorn.adaptive_begin(ctx, "metadata",
	style=ui.layout_style(.Column, width=420, height=116),
	label="Metadata")

alicorn.adaptive_alternative_begin(ctx, "metadata-wide", "Wide",
	minimum_width=380, style=ui.layout_style(.Column))
// Describe the preferred wide presentation.
alicorn.adaptive_alternative_end(ctx)

alicorn.adaptive_alternative_begin(ctx, "metadata-compact", "Compact",
	minimum_width=0, style=ui.layout_style(.Column))
// Describe the compact fallback.
alicorn.adaptive_alternative_end(ctx)
alicorn.adaptive_end(ctx)
```

The bounded v1 API takes a preferred alternative with a positive minimum
width, followed by a zero-width fallback. Both alternatives are described,
reconciled and retained; only the selected alternative participates in layout,
paint, hit testing, focus and semantic bounds. Keep alternatives modest. The
runtime does not use hysteresis or repeatedly re-describe the application to
stabilize the selection.

### See a real narrow-window result

![The Control Gallery Workbench in its 520-logical-unit narrow layout.](assets/layout/control-gallery-narrow-windows.png)

This is an actual native Windows SDL_GPU capture, not a diagram. At this width,
the Gallery changes its sidebar to a compact top bar and stacks its panels. The
image is a still from the [reproducible showcase recording](../examples/08_control_gallery/media/showcase-manifest.md),
captured at 100% display scale with the D3D12 backend. It demonstrates the
complete application composition; the Odin specimens below remain the source
for individual layout behaviors.

## Place content at application-defined coordinates

Flow layout is not the right fit for every interface. A waveform ruler,
playhead label, plot annotation or badge may belong at a domain-specific
position. Positioned children use logical coordinates relative to their
owner's content box:

```odin
if ui.column(ctx, key="ruler", width=900, height=44, clip=true) {
	for second in 0 ..= 60 {
		x := f32(second) / 60 * 900
		ui.positioned_text(ctx, fmt.tprintf("%ds", second), x, 8,
			key=u64(second), size=11, horizontal=.Center)
	}
}
```

The owner needs explicit or allocated bounds. A positioned child is outside
normal flow and does not increase its owner's fit-content size. It remains an
ordinary retained child with text measurement, paint and semantic behavior.
Use `clip=true` when content must stay within the owner. See the full
[positioned text recipe](guide.md#place-labels-at-surface-local-coordinates)
for aligning labels to custom geometry.

## Bound a scroll viewport or virtualize a large collection

### Keep actions available in a compact window

Put only the moving content in a Column with `.Scroll_Y`. The heading and
actions keep their natural height. The fields get the space between them.

```odin
if ui.column(ctx, grow=1, padding=20, gap=12) {
    ui.text(ctx, "Settings", size=24)
    if ui.column(ctx, key="fields", height=-1, grow=1, gap=14,
        overflow=.Scroll_Y, label="Fields") {
        ui.text_field(ctx, "Name", &app.name)
        ui.checkbox(ctx, "Show grid", &app.show_grid)
    }
    if ui.button(ctx, "Reset") { app.show_grid = true }
}
```

See the [complete form](../examples/02_form/main.odin) and its
[short-window test](../examples/02_form/main_test.odin).
[Recording review](../examples/20_responsive_overlays/README.md) applies the
same layout to wrapping note cards at 430 × 540 with 1.5× text.

`ui.scroll_column` remains a convenience for the same vertical Scroll View. It
defaults to taking remaining height and lets the author set the arrow-key
`line_height`. `ui.column(overflow=.Scroll_Y)` instead keeps ordinary Column
sizing defaults; set `height`, `grow`, and optional typed `sizing` explicitly.
Both use the same retained scroll runtime.

Use `expect_text` to verify that a static string is published. Use
`expect_visible_text` when the user needs to read that string without
scrolling. The specimen tests both checks on a note below the clip, then
scrolls and verifies that the glyphs become visible. Review the native window
as well to verify its rendered appearance.


For a modest list whose rows are all described as retained children, a
fit-content Scroll Region can size itself to the content and cap its viewport
with `max_height`. Content beyond that cap remains scrollable:

```odin
region := alicorn.scroll_region_begin(ctx,
	key="recent-files",
	content_height_auto=true,
	style=ui.layout_style(.Column,
		height=alicorn.LAYOUT_SIZE_FIT_CONTENT,
		max_height=280, clip=true),
	axes=.Vertical)
if region.id != 0 {
	if ui.column(ctx, gap=4) {
		for file in app.recent_files {
			ui.text(ctx, file.name, key=ui.key_string(file.id))
		}
	}
	alicorn.scroll_region_end(ctx)
}
```

`content_height_auto=true` measures the children you describe. It is not a
substitute for virtualization when the data is large. For thousands of
fixed-height records, `ui.virtual_list` emits only the visible range and
requires each row to occupy exactly `row_height`:

```odin
if list, ok := ui.virtual_list(ctx, len(app.records),
	row_height=30, key="records"); ok {
	for position in list.first ..< list.last {
		record := &app.records[position]
		render_record(ctx, record, key=ui.key_string(record.id))
	}
}
```

Use the first approach for a small, natural-height contents list; use the
second when the logical item count is large and row height is fixed. Variable
height and custom scroll layouts use the lower-level scroll and virtual-list
APIs described in the [reference](reference.md#collections-and-panes).

## Advanced: keep layout work inside a stable region

A layout boundary is a promise that the boundary's parent-assigned outer size
on the selected axis stays stable while descendants change. It can keep
descendant measurement and layout changes local instead of propagating them
through unrelated ancestors. Use `layout_boundary=true` when both axes are
stable or `layout_boundary_axes` to declare only the stable axes. A
fit-content axis cannot be contained because its outer size depends on its
children. Do not add boundaries as a general optimization hint; first make sure
the parent really can preserve those bounds.

Text wrapping creates a width-to-height dependency: a width change can change
the measured height. The runtime retains measurement products against their
constraints and propagates only output changes that affect parent sizing or
placement. The native visual inspector and layout trace can show assigned
constraints, measured outputs, ancestor propagation and boundary decisions.
Ordinary applications do not need to manage those products themselves; use
the diagnostics when investigating a concrete layout issue.

## Common layout surprises

| What happened | Why | What to try |
| --- | --- | --- |
| Text overflows a Row | Rigid controls keep their content size; unsized columns share remaining space, and text only yields beside a rigid companion. | Use a flexible container (`ui.column` with no width) or give the child `compress_weight` and a useful `min_width`. |
| Two unsized columns each stay 80 units wide | That was the old content box; unsized flow containers are now flexible. | Leave `width` unspecified to share, set `width=80` for fixed, or use `LAYOUT_SIZE_FIT_CONTENT` for content sizing. |
| A panel does not fit its contents | Unspecified (`-1`) sizing follows allocation; it does not mean fit-content. | Set `FIT_CONTENT` on a supported Row or Column Container. |
| Two 50% panels overflow their Row | Percentages request preferred widths; they do not subtract sibling gaps or normalize to the remaining width. | Account for the gaps, or use `grow` to divide surplus. |
| A label sits above the control beside it | The Row uses the default `.Stretch`, or the text has its own `height`. Text draws from the top of its box. | Set `align=.Center` on the Row and remove the text's height. |
| A dialog is wider than expected | Natural width, maximum width, parent constraints and cross-axis alignment all participate. | Bound the width with `max_width`; inspect the assigned parent width and child minima. |
| A Grid will not size itself around its contents | Content-sized outer Grids are not supported. | Give the Grid explicit or parent-assigned bounds; size its tracks within them. |
| An adaptive region does not switch | The threshold uses assigned inner width, not the window's outer width. | Check parent padding, constraints and the region's actual assigned width in the inspector. |
| A positioned label does not increase panel height | Positioned children are outside normal flow. | Give the owner a definite height or include a flow child that establishes the size. |
| A layout looks different at different DPI scales | Layout values are logical units; the host maps them to drawable pixels. | Keep logical geometry independent of display scale and inspect the final snapped bounds. |

## Runnable specimens

The [Control Gallery](../examples/08_control_gallery/README.md) is the runtime
source of truth for actual behavior. Its [layout surfaces](../examples/08_control_gallery/layout_surfaces.odin)
show a resizable Split, shared-track Grid and positioned waveform labels; its
[collections](../examples/08_control_gallery/collections.odin) show a
virtualized list and Scroll Region. The
[Mode Rail example](../examples/11_third_party_component/README.md) demonstrates
a reusable component responding to its own available width.

The SVG diagrams above are explanatory geometry. The Gallery image is actual
native output. Each section links the rule to a runnable Odin pattern so you can
adjust the constraints and inspect the result in the Gallery.
