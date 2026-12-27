# Component recipes

Start with the [checklist](idiomatic-alicorn.md) for a complete small program.
Most recipes below adapt code from the
[Control Gallery](../examples/08_control_gallery/main.odin). The gallery is the
runnable source of truth: each recipe names the file and section that implements
it end to end. Use the [API reference](reference.md) for every parameter and
contract.

A recipe is an excerpt, not a complete component contract. When a recipe grows
into a reusable component, follow the [component authoring
standard](component-authoring.md): complete copyable source, composable parts,
styling and motion, keyboard/accessibility contracts, and `testui` conformance.
The excerpts below are not standalone programs. Use this source map when you
need complete imports, state, initialization, teardown, host hooks, and tests.
The reduced consumer archive includes complete examples 04, 12, 18, 20, 21 and 22,
plus the Hello, Form and WebGPU entry examples. Rows that point into the Control
Gallery, other maintainer examples, or `docs/validation` describe sources in a
full repository checkout; those files are deliberately omitted from the
reduced archive. See [`docs/consumer.md`](consumer.md) for the exact bundle.

## Complete source map

| Task | Complete implementation | Tests and reference |
| --- | --- | --- |
| Use built-in Button, Checkbox, Slider, Select, text, and overlays | [`examples/08_control_gallery/controls.odin`](../examples/08_control_gallery/controls.odin) | [`interaction_test.odin`](../examples/08_control_gallery/interaction_test.odin), [`showcase_test.odin`](../examples/08_control_gallery/showcase_test.odin), [reference](reference.md) |
| Restyle built-in and composed controls | [`treatments.odin`](../examples/08_control_gallery/treatments.odin), [`motion_themes.odin`](../examples/08_control_gallery/motion_themes.odin), [`theme.json`](../examples/08_control_gallery/theme.json) | [`theme_path_test.odin`](../examples/08_control_gallery/theme_path_test.odin), [typed themes](themes.md) |
| Compose public parts while retaining built-in behavior | [`examples/12_custom_segmented_control/`](../examples/12_custom_segmented_control/README.md) | [`main_test.odin`](../examples/12_custom_segmented_control/main_test.odin); Button group contract and explicit non-claims |
| Compose a larger control from public parts | [`examples/18_composable_select_parts/select_parts/`](../examples/18_composable_select_parts/README.md) | [`main_test.odin`](../examples/18_composable_select_parts/main_test.odin), [`select_parts_test.odin`](../examples/18_composable_select_parts/select_parts/select_parts_test.odin) |
| Author pointer capture, keyboard, and value actions | [`rotary.odin`](../examples/08_control_gallery/rotary.odin), [`workbench.odin`](../examples/08_control_gallery/workbench.odin) | [`showcase_test.odin`](../examples/08_control_gallery/showcase_test.odin); [scoped input](reference.md#scoped-component-input) |
| Preserve app state, stable keys, and semantic IDs across reorder | [`segmented.odin`](../examples/12_custom_segmented_control/segmented/segmented.odin), [`select_parts.odin`](../examples/18_composable_select_parts/select_parts/select_parts.odin) | Their `main_test.odin` files exercise reorder, focus, and identity |
| Build a compact multi-select filter with stable semantics | [Issue #216 Event Filter Bar](validation/issue-216-authoring-trial/condition-b/main.odin) | [Complete `testui` suite](validation/issue-216-authoring-trial/condition-b/main_test.odin), [matched trial report](validation/issue-216-authoring-trial/README.md) |
| Choose natural, constrained, or scrolling layout | [Problem-first layout guide](layout.md) | Runnable specimens are linked from the guide and gallery README |
| Add settling motion and reduced-motion behavior | [`segmented.odin`](../examples/12_custom_segmented_control/segmented/segmented.odin), [`09_retained_motion/main.odin`](../examples/09_retained_motion/main.odin) | [`12_custom_segmented_control/main_test.odin`](../examples/12_custom_segmented_control/main_test.odin), [motion recipe](#retained-motion-for-a-decorative-marker) |
| Publish semantics and validate deterministic interaction | [`testui/README.md`](../testui/README.md), [component authoring standard](component-authoring.md) | [pattern checks](reference.md#pattern-conformance-checks-testui), [gallery test suite](../examples/08_control_gallery/showcase_test.odin) |
| Review a real native window and diagnose runtime work | [Control Gallery run and review flags](../examples/08_control_gallery/README.md#smoke-tests-and-review-flags) | [#181 screenshots and capture method](validation/issue-181-control-gallery-2026-12-01.md), [mutation diagnostics](application-mutation-diagnostics.md) |

For optional higher-level source components, start with the Gallery's
[`alikit_showcase.odin`](../examples/08_control_gallery/alikit_showcase.odin)
and [run instructions](../examples/08_control_gallery/README.md), then consult
the [AliKit component catalog](https://github.com/samanshaiza004/alicorn-kit/blob/58e8e0166d8e3f2fc414326ca7fc92c362cfb033/docs/components.md)
and the matching component guide/source at the consumer's pinned revision. The
catalog and Alicorn Gallery are separate sources; Alicorn never imports AliKit.

For a complete application shell, compile
[`examples/01_hello/main.odin`](../examples/01_hello/main.odin). The code blocks
below are scoped recipe excerpts; each task above links to complete source and
tests where a runnable implementation exists.

The gallery's shell adds a sidebar (a top bar in narrow windows), an
appearance picker, and one scrollable page per section. See `shell.odin`
(`render`, `gallery_sidebar`, `gallery_top_bar`).

## A form with application validation

`ui.text_field` emits a visible label and binds it to the field's accessible
name. The app owns the value and decides whether an empty value is invalid.
Add the `.Invalid` semantic state immediately after the field, before describing
the next control.

```odin
name: ui.Text_Buffer
name_invalid: bool
notifications: bool

// In render:
_ = ui.text_field(ctx, "Display name", &app.name, key="display-name", height=34)
if app.name_invalid {
	_ = alicorn.semantic_augment(
		ctx,
		description="Display name is required.",
		states_add=alicorn.semantic_states_add({}, .Invalid),
	)
}
if ui.button(ctx, "Validate", variant=.Primary, width=100) {
	app.name_invalid = len(app.name.text) == 0
}
ui.checkbox(ctx, "Email me about updates", &app.notifications)
```

Initialize and destroy the buffer once:

```odin
name, ok := ui.text_buffer("Alicorn")
if !ok { return }
app := App{name=name}
defer ui.text_buffer_destroy(&app.name)
```

Source: `controls.odin`. Reference:
[text fields and controls](reference.md#small-native-applications), [semantic
model](reference.md#semantic-model-and-collections), [checkbox and slider
recipes](reference.md#checkbox-and-slider-recipes).

## A slider with a human-readable value

`ui.slider_f32` adopts user changes directly. If the numeric value is not the
best thing to announce, call `semantic_range_value_text` immediately after the
slider; the numeric range, minimum, maximum, and step are preserved.

```odin
gain: f32

_ = ui.slider_f32(ctx, "Gain", &app.gain, 0, 1, step=0.05, key="gain", height=40)
_ = alicorn.semantic_range_value_text(ctx, fmt.tprintf("%.0f percent", app.gain*100))
```

Source: `controls.odin`. Reference:
[checkbox and slider recipes](reference.md#checkbox-and-slider-recipes),
[semantic model](reference.md#semantic-model-and-collections).

## A select (combo box) with a disabled option

The application stores the selected key and applies the controlled result on
the next description. The runtime owns the popup, type-ahead, scrolling, focus
restoration, and Combo_Box/List_Box semantics.

```odin
density_key: u64

options := [4]alicorn.Select_Option{
	{key=1, label="Compact"},
	{key=2, label="Comfortable"},
	{key=3, label="Spacious"},
	{key=4, label="Custom theme only", disabled=true},
}
choice := alicorn.select_control(
	ctx,
	"settings-density",
	"Density",
	options[:],
	app.density_key,
	style=ui.layout_style(width=-1, height=36),
)
if choice.changed { app.density_key = choice.selected_key }
```

Source: `controls.odin`. Reference:
[select controls](reference.md#select-controls).

## A virtualized list with selection

For a short list, loop over records and use the same button shown below.
For a large list, keep the records and selection in your application.

```odin
Record :: struct { id: u64, title: string }
App :: struct {
    records: []Record,
    selected_id: u64, // Zero means no selection. Assign unique nonzero IDs.
}
```

Use the position only to fetch a record. Sorting changes its position while
its key and selection follow the ID. Describe exactly the requested range
and keep every row at the declared height.

```odin
if list, ok := ui.virtual_list(
    ctx, len(app.records), 28, key="records", height=260, grow=0,
    label="Records", focusable=true,
); ok {
    for position in list.first..<list.last {
        record := app.records[position]
        if ui.button(ctx, record.title, key=ui.key_u64(record.id), height=28,
            state=alicorn.Button_State{selected=record.id == app.selected_id}) {
            app.selected_id = record.id
        }
    }
}
```

Use `focusable=true` when the viewport needs its own keyboard scrolling stop.
If the items already handle all navigation and reveal, use `focusable=false`
to avoid an extra Tab stop. Check that keyboard users can still reach rows
outside the initial viewport.

Adapted from `collections.odin`. Reference:
[collections and panes](reference.md#collections-and-panes),
[semantic focus in virtualized views](reference.md#semantic-focus-in-virtualized-views).

## A searchable list

Type to filter, arrows to move, Enter or a click to choose. Focus stays in the
search field, so the application keeps the highlighted row as an index.

```odin
App :: struct {
	query:   ui.Text_Buffer,
	items:   []string,
	current: int, // the highlighted match
	chosen:  string,
}

matches :: proc(app: ^App) -> []string {
	found := make([dynamic]string, context.temp_allocator)
	for item in app.items {
		if strings.contains(item, app.query.text) { append(&found, item) }
	}
	return found[:]
}

on_key :: proc(app: ^App, _: ui.Application_Context, key: alicorn.Application_Key) -> bool {
	found := matches(app)
	#partial switch key {
	case .Up, .Down:
		move, _ := alicorn.roving_move_for_key(key)
		if next := alicorn.roving_propose({count=len(found)}, app.current, move); next >= 0 { app.current = next }
	case .Return:
		if app.current < len(found) { app.chosen = found[app.current] }
	case:
		return false
	}
	return true
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=20, gap=12) {
		field := ui.text_field(ctx, "Search", &app.query)
		_ = ui.initial_focus(ctx, field.node)
		if field.changed { app.current = 0 } // the best match for the new text
		found := matches(app)
		if len(found) == 0 { ui.text(ctx, "No matches") }
		if list, ok := ui.virtual_list(ctx, len(found), 32, current=ui.current_row(app.current, app.query.text, field=field.node)); ok {
			for row in list.first..<list.last {
				if ui.button(ctx, found[row], key=found[row], height=32, state={selected=row == app.current}) {
					app.current = row
					app.chosen = found[row]
				}
			}
		}
	}
}
```

Four things to keep:

- Set the highlight to the first match when `field.changed`. Keeping the old one
  makes Enter act on something the new text did not ask for.
- Pass `current` with the search text. The list then shows the highlighted row
  after every arrow and every new search, and you save no node and request no
  scroll.
- Pass `field` too. The keyboard never leaves the search field, so this is how
  assistive technology learns which row Enter will choose.
- Let Tab and the editing keys through by returning `false`.

For a dialog, put the same column in `ui.dialog`. Skip unavailable rows with
`Roving_View.enabled`. No screen reader has been heard reading this yet; see
[searchable lists](research/searchable-lists.md#hearing-the-highlighted-row).

From [`tests/ideal/search`](../tests/ideal/search/main.odin), which has a headless
test. Reference: [roving focus](reference.md#roving-focus-model),
[collections and panes](reference.md#collections-and-panes).

## Selection without waking every row

When a selection changes, only the row that lost it and the row that gained it
change. Give each row a keyed region with an application-owned revision, and on
a selection change advance just those two revisions. Selection stays an
ordinary application field; Alicorn retains no pointer to it.

This is an optimization. Plain rows need no revision: start there, and add
regions when a profile shows the cost of describing the list. Test the result
with `testui`, whose stale check reports a row whose revision you forgot.

```odin
Row :: struct {
	id:       int,
	label:    string,
	revision: u64, // advanced whenever this row's output changes
}

row_key :: proc(id: int) -> string {
	return fmt.tprintf("row-%04d", id) // use a durable id, never the position
}

select_row :: proc(rt: ^alicorn.Runtime, app: ^App, id: int) {
	if id == app.selected { return }
	previous := app.selected
	app.selected = id
	for candidate in ([2]int{previous, id}) {
		row := find_row(app, candidate) // nil when the key left the list
		if row == nil { continue }
		row.revision += 1
		alicorn.invalidate_region(rt, row_key(row.id), row.revision)
	}
}

// In the description, for every row:
region, reused := alicorn.region_begin(ctx, row_key(row.id), row.revision,
	style=ui.layout_style(.Row, height=28))
if region != 0 && !reused {
	describe_row(ctx, row, selected=row.id == app.selected)
}
alicorn.region_end(ctx, region, reused, 0)
```

What this does and does not buy, measured in the
[#191/#192 record](research/issue-191-192-observed-regions.md):

- Work drops from re-describing every row to describing two. The enclosing loop
  still calls `region_begin` once per live row, so the cost is **O(live rows)
  of cheap skips**, not O(changed rows). For a list large enough for that to
  matter, virtualize it with `ui.virtual_list` so only visible rows are live.
- A key that is not currently described must not be passed to
  `invalidate_region`: it reports a diagnostic. Advance its stored revision
  anyway and invalidate only the rows the last description realized; the row is
  rebuilt with its new state when it scrolls into view.
- Do **not** make every row read one shared "selected id" value and invalidate
  all of them when it changes. That wakes N regions for a two-row change and was
  measured slower than invalidating the root.
- A button inside a row works without help: a row is described when one of its
  controls has input waiting. Its handler advances `row.revision` when it changes
  the row.
- A row region nested inside another region needs its parent invalidated too.
  See [Frame and invalidation](reference.md#frame-and-invalidation).

## Tabs with close and dirty state

`tab_bar` reports one requested action by item index. The app owns the document
list, order, dirty flags, and close policy. Item keys stay stable across
reordering.

```odin
Doc :: struct { title: string, open: bool, dirty: bool }
docs: [3]Doc

items: [3]alicorn.Tab_Bar_Item
count := 0
for doc, index in app.docs {
	if !doc.open { continue }
	items[count] = alicorn.Tab_Bar_Item{
		key=ui.key_u64(u64(index+1)),
		label=doc.title,
		selected=index == app.active_doc,
		closable=true,
		dirty=doc.dirty,
	}
	count += 1
}
result := alicorn.tab_bar(ctx, "document-tabs", items[:count])
switch result.action {
case .Select: // map the open-tab position back to a document
case .Close:  // mark that document closed and choose a new active document
case .None:
}
```

Source: `collections.odin` (`gallery_document_tabs`). Reference:
[tab bars](reference.md#tab-bars).

## Drag to reorder a list

Annotate the most recently described node. The app chooses a nonzero
`Drag_Type` and stable `Semantic_ID`s; Alicorn reports started, target-changed,
dropped, and cancelled events but never decides what a drop means.

```odin
owner, activated := alicorn.button_begin(ctx, item.label, key=ui.key_u64(item.id),
	style=ui.layout_style(.Row, height=30))
if owner != 0 {
	_ = alicorn.semantic_bind(ctx, item.identity)
	_ = alicorn.drag_source(ctx, DRAG_TYPE, item.identity, .Label)
	_ = alicorn.drop_target(ctx, DRAG_TYPE, item.identity, .Between_Vertical)
	if activated { app.selected = item.id }
	alicorn.button_end(ctx)
}

// ui.Program(App){on_drag=...}
if event.kind == .Dropped {
	// Find source and target in application state, then apply Before/After.
	alicorn.invalidate_root(rt, "reorder adopted")
}
```

`on_drag` runs for every move of the pointer, so it asks for a description only
when it changed something. A button or key handler [does not need
to](guide.md#when-the-interface-updates).

Source: `collections.odin` (`gallery_reorder_list`) and `main.odin`
(`gallery_drag`). Reference:
[local drag and drop](reference.md#local-drag-and-drop).

## Split panes, Grid, and positioned labels

A split owns a preferred extent; the app does not recompute pane geometry while
the user drags. Grid cells are explicit. Positioned labels use the owner's
content-box coordinates and do not consume flow space.

```odin
split := alicorn.split_begin(ctx, "editor-split", .Horizontal, 220,
	min_first=132, min_second=180, style=ui.layout_style(.Row, height=178))
if split.id != 0 {
	if alicorn.split_first_begin(ctx, split) != 0 {
		ui.text(ctx, "Navigator")
		alicorn.split_first_end(ctx, split)
	}
	_ = alicorn.split_divider(ctx, split, 2, 10)
	if alicorn.split_second_begin(ctx, split) != 0 {
		ui.text(ctx, "Preview")
		alicorn.split_second_end(ctx, split)
	}
	alicorn.split_end(ctx, split)
}

if ui.column(ctx, key="ruler", width=360, height=62, clip=true) {
	_ = ui.box(ctx, width=352, height=1, fill=alicorn.style_color(ctx, .Border))
	for second in 0..=6 {
		x := f32(second)/6*352
		_ = ui.positioned_text(ctx, fmt.tprintf("%ds", second), x, 8,
			key=ui.key_u64(u64(second+1)), size=11)
	}
}
```

Source: `layout_surfaces.odin`. Reference:
[collections and panes](reference.md#collections-and-panes),
[shared-track Grid](reference.md#shared-track-grid),
[positioned labels](reference.md#positioned-labels).

## A modal with focus restoration

Describe the workspace first, close its root, then describe the modal overlay.
The app owns the open flag. Alicorn moves focus to the marked control when the
modal opens and back to the opener when it closes.

```odin
if ui.button(ctx, "Open dialog", key="open-dialog", width=220, height=32, variant=.Primary) {
	app.dialog_open = true
}

// ui.run(render_overlays=...)
if !app.dialog_open { return }
modal, ok := ui.modal_begin(ctx, "confirm-modal",
	ui.layout_style(.Column, align=.Center, justify=.Center))
if !ok { return }
defer ui.modal_end(ctx, modal)
if ui.panel(ctx, width=440, height=218, padding=22, gap=12) {
	_ = alicorn.semantic_description(ctx, .Dialog, "Confirm deletion")
	if ui.button(ctx, "Delete", key="delete", width=110, height=32, variant=.Danger) {
		app.dialog_open = false
	}
	if ui.button(ctx, "Cancel", key="cancel", width=110, height=32) {
		app.dialog_open = false
	}
	_ = ui.initial_focus(ctx) // Cancel, not the destructive action.
}
```

Escape needs an interaction scope on the modal; see `gallery_dialog_overlay` in
`overlays.odin`. Reference:
[focus in modal overlays](reference.md#focus-in-modal-overlays).

## Tooltip and single-level context menu

The runnable [Recording review example](../examples/20_responsive_overlays/README.md)
shows both button and secondary-pointer menu activation, a confirmation dialog,
Escape dismissal, and focus restoration. Put the trigger in `render` and use
`ui.run(render_overlays=...)` to describe the menu and dialog after the ordinary
root closes. Pass the same overlay callback to TestUI.

Attach help immediately after the control. Open a context menu from the focused
control, then describe it after the ordinary root.

```odin
_ = ui.button(ctx, "Hover for help", key="tooltip-target", width=160, height=30)
_ = alicorn.tooltip(ctx, "Tooltips wait for a one-shot hover deadline.", 350)

if ui.button(ctx, "Open context menu", key="open-menu") {
	_ = alicorn.context_menu_open_for_focused(ctx.runtime)
}

// In render_overlays:
if alicorn.context_menu_begin(ctx, "row-menu", width=232) {
	alicorn.context_menu_item(ctx, RENAME, "Rename record")
	alicorn.context_menu_item(ctx, DUPLICATE, "Duplicate record")
	alicorn.context_menu_separator(ctx)
	alicorn.context_menu_item(ctx, DELETE, "Delete record", enabled=false)
	action := alicorn.context_menu_end(ctx)
	if action != 0 { app_handle_command(action) }
}
```

Source: `overlays.odin`. Reference:
[tooltips](reference.md#tooltips), [context menus](reference.md#context-menus).

## Application notices

Post notices between frames. Use stable IDs for conditions that update in place
and let the application dismiss or resolve persistent failures.

```odin
// After end_frame, for example from ui.Program(App){on_after_frame=...}:
_ = alicorn.notice_post(rt, alicorn.Notice{
	id="workspace-failure",
	title="Couldn't refresh folder",
	message="The folder's contents may be out of date.",
	severity=.Warning,
	lifetime=.Persistent,
	placement=.Toast,
}, 0)

// Later, when app state resolves the condition:
_ = alicorn.notice_dismiss(rt, "workspace-failure")
```

Source: `main.odin` (`gallery_after_frame`). To replace only the card's
contents, install `notice_set_presentation` between frames; see
`gallery_notice_card` in `overlays.odin`. Reference:
[notices](reference.md#notices).

## Theme variants and a scoped accent

Copy and register a typed theme once, then select it with a scoped
`Style_Environment`. A zero theme ID inherits the default.

```odin
// on_initialize(app, window), with rt := ui.runtime_of(window):
light := alicorn.DEFAULT_STYLE_THEME
light.colors = /* replace the semantic color roles */
app.light_theme = alicorn.style_theme_register(rt, light)

// In render, immediately after a described container boundary:
scope := alicorn.style_environment_push(ctx,
	alicorn.Style_Environment{theme=app.light_theme})
if ui.button(ctx, "Primary action", variant=.Primary) { /* ... */ }
if scope.active { alicorn.style_environment_pop(ctx, scope) }

// A subtree-local accent does not need a theme registration:
accent := alicorn.style_environment_push(ctx, alicorn.Style_Environment{
	accent=alicorn.style_accent(ui.rgb(0xE07A3F)),
})
```

Source: `treatments.odin` (`gallery_register_treatments`), `shell.odin`
(`render`, `gallery_theme_picker_select`), and `appearance_editor.odin`
(`gallery_accent_demo`).
Reference: [scoped style environment](reference.md#scoped-style-environment),
[typed themes](themes.md).

For live JSON color editing, compile off the application thread, validate that
the candidate keeps the same structure, then register or replace it between
frames. See [experimental live color editing](themes.md#experimental-live-color-editing)
and `gallery_theme_output_adopt` in `main.odin`.

## A rotary control with scoped pointer capture

A custom control keeps Button focus and identity, takes a circular pointer
target, and claims the drag it started. The drag keeps arriving after the
pointer leaves the knob; `.Cancel` (focus loss, a modal, a context menu)
restores the starting value. Apply input first, then publish semantics and
paint from the updated value, so the indicator, caption, and accessible value
always agree.

```odin
owner, _ := alicorn.button_begin(ctx, "Gain", key="gain",
	style=ui.layout_style(.Column, width=64, height=64),
	presentation=.Custom, pointer_hit_shape=.Circle)
_ = ui.interaction_scope(ctx, owner, rawptr(app), ui.Interaction_Scope_Options{
	keys={.Left, .Right, .Up, .Down, .Home, .End}, pointers={.Primary_Down},
	semantic_actions={.Increment, .Decrement, .Set_Value},
})
for {
	event, found := ui.interaction_event_next(ctx, owner)
	if !found { break }
	if event.kind == .Key && (event.key == .Up || event.key == .Right) { app.gain += 0.01 }
	if event.kind != .Pointer { continue }
	#partial switch event.pointer.kind {
	case .Down:
		if ui.pointer_capture_begin(ctx, owner) { app.drag = {true, event.pointer.y, app.gain} }
	case .Move:
		if app.drag.active { app.gain = app.drag.start_value + (app.drag.start_y-event.pointer.y)/180 }
	case .Up:
		app.drag = {}
	case .Cancel:
		app.gain = app.drag.start_value
		app.drag = {}
	}
}
// Screen-reader adjust gestures arrive through the same scope.
for {
	request, found := ui.interaction_semantic_action_next(ctx, owner)
	if !found { break }
	#partial switch request.action {
	case .Increment: app.gain += 0.01
	case .Decrement: app.gain -= 0.01
	case .Set_Value: app.gain = f32(request.numeric_value)
	}
}
app.gain = clamp(app.gain, 0, 1)
_ = alicorn.semantic_description(ctx, .Slider, "Gain", value=fmt.tprintf("%.2f", app.gain), actions={.Focus})
_ = alicorn.semantic_numeric_range(ctx, f64(app.gain), 0, 1, 0.01)
// Describe the face, arcs, and pointer as children; tag the focus ring with
// visual_part_attach(..., .Owner_Focus_Visible).
alicorn.button_end(ctx)
```

Other views of the same value stay current, including those described earlier in
the frame. Reading an event from the scope counts as using a control, so the host
describes once more. The next pass consumes no input and settles.

Listing `semantic_actions` publishes Increment, Decrement, and Set_Value on
the knob's Slider semantics, so it is adjustable from a screen reader as well
as the keyboard and pointer. A request the scope accepts but cannot receive
fails rather than reaching the application queue (see
[scoped component input](reference.md#scoped-component-input)).

To size the knob's column by its captions, give it
`width=alicorn.LAYOUT_SIZE_FIT_CONTENT` and centre the caption Rows; the column
is then as wide as the wider of the knob and its text.

Source: `rotary.odin` (`gallery_knob`, `gallery_xy_pad`) and `workbench.odin`
(the scrubbable playhead). Reference:
[scoped component input](reference.md#scoped-component-input),
[visual parts](reference.md#visual-parts).

## Retained motion for a decorative marker

Declare a target during ordinary description. Layout, hit geometry, and
semantics remain authoritative; only presentation moves.

```odin
counter := alicorn.container_begin(ctx, .Container,
	key="selection-indicator",
	style=ui.layout_style(.Row, width=112, height=4),
	color=alicorn.style_color(ctx, .Accent))
_ = ui.motion(ctx, counter,
	ui.Motion_Target{
		translation=ui.Motion_Vector2{f64(app.selected)*(112+8), 0},
		has_translation=true,
	})
alicorn.container_end(ctx)
```

Source: `motion_themes.odin` (`gallery_motion_demo`) and `shell.odin`
(`gallery_nav_indicator`). Reference:
[text, runtime, and presentation](reference.md#text-runtime-and-presentation)
and the [retained motion example](../examples/09_retained_motion/main.odin).

## Test without a native window

Import `alicorn:testui`, open the same render procedure the application uses, and
send pointer or keyboard input. Assert the application's own result first, then
what the user can read. `expect_text` only proves a string was published;
`expect_visible_text` checks the glyphs inside the clip, so use it at your smallest
window and with enlarged text. A `testui` handle also fails a turn that
leaves old data on screen. Complete tests:
[Hello](../examples/01_hello/visible_text_test.odin),
[State and Reuse](../examples/22_state_and_reuse/main_test.odin) and
[Recording Review](../examples/20_responsive_overlays/main_test.odin). Reference:
[TestUI](../testui/README.md).

## Target both native and the browser

Keep the application in package storage, acquire in `on_start`, release in
`on_stop`, and adopt worker or Promise results in `on_wake`. The complete program,
with its browser build script, is
[Portable Lifetime](../examples/21_portable_lifetime/README.md). A native-only
application can keep its state local to the blocking `ui.run` call. Reference:
[lifetime on every target](guide.md#own-your-state-and-its-lifetime-on-every-target).

## Where to go next

- [Control Gallery](../examples/08_control_gallery/README.md) — the complete,
  runnable inventory behind these recipes.
- [Component authoring](component-authoring.md) — the standard for complete
  reusable components, parts, contracts, and conformance tests.
- [Progressive application guide](guide.md) — the longer form of each concept.
- [API reference](reference.md) — public Odin signatures and behavior limits.
- [Typed themes](themes.md) — authoring, validation, materials, and live reload.
- [Examples](../examples/README.md) — focused lessons for workers, custom
  surfaces, motion, secondary windows, and host-owned presentation.
