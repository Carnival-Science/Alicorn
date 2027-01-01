# Building Alicorn applications

An Alicorn application owns its data and describes its UI with ordinary Odin
control flow. The [native starter](../examples/01_hello/main.odin) uses the
typed `alicorn:ui` entry point; this guide shows how to grow from that path to
the lower-level runtime.

## Learn Alicorn progressively

[Run Hello](getting-started.md) or copy the [complete checklist](idiomatic-alicorn.md).
Choose the level that matches the problem you have today.

1. **Write an application.** [Change state](#keep-state-in-your-application),
   [arrange controls](#describe-layout-with-containers), [identify repeated rows](#give-repeated-data-stable-identity)
   and [test the result](#test-the-application-headlessly).
2. **Build a larger application.** [Compose sections](#procedures-that-own-a-container),
   [follow system appearance](#follow-the-users-appearance-settings),
   [manage resources](#own-your-state-and-its-lifetime-on-every-target) and
   [load data in the background](#add-a-worker-and-a-bounded-list).
3. **Investigate runtime behavior.** [Diagnose stale output](#when-something-looks-wrong),
   [measure before adding regions](#grow-only-when-the-app-needs-it) and
   [route keys within a custom control](#handle-keys-for-a-whole-compound-control).

## Keep state in your application

Use normal structs, slices, maps, and procedures for domain state. A button
returns `true` when activated, so ordinary control flow updates that state:

```odin
if ui.button(ctx, "Pause") {
	app.paused = !app.paused
}
```

For ordinary forms, the pointer-bound `ui.checkbox` and `ui.slider_f32` adopt
user changes directly into application-owned values:

```odin
ui.checkbox(ctx, "Show grid", &app.show_grid)
ui.slider_f32(ctx, "Gain", &app.gain, 0, 1, step=0.05)
```

Their boolean results are optional change indicators. The runtime-level
value-returning controls remain available when an application needs to
validate or transform a proposed value before storing it. Import
`alicorn:runtime` alongside `alicorn:ui` for that lower-level path:

```odin
enabled := alicorn.checkbox(ctx, "Show grid", app.show_grid)
if enabled.changed {
	app.show_grid = enabled.value
}

gain := alicorn.slider_f32(ctx, "Gain", app.gain, 0, 1, 0.05)
if gain.changed {
	app.gain = gain.value
}
```

The lower-level controls report a proposed value; the application stores it.
A slider's optional step is `0` for continuous input or a positive snapping
increment.

Neither form needs an update call: the interface is described again after a
control was used. See [When the interface updates](#when-the-interface-updates).

For an ordinary form, start with `alicorn:ui`: `ui.text_buffer` owns committed
text, `ui.text_field` supplies a visible/accessibility label, and pointer-bound
`ui.checkbox` and `ui.slider_f32` adopt user changes into app-owned values.
Destroy each text buffer once with `ui.text_buffer_destroy`. This path keeps
buffer ownership explicit and exposes standard-control semantics by default.

The lower-level `Text_Field_Buffer` API offers the same explicit ownership
contract without the convenience layer. Initialize it once with an allocator
and destroy it with the app; describe it with `text_field_controlled` and use
the returned `changed` flag to update dependent state. IME preedit remains
transient runtime state. Programmatic replacements use
`text_field_buffer_set`; the event that made the change updates the screen, as
for any other state. The
lower-level `text_field` and host edit callback remain available when that
fits the application better.

### When the interface updates

In ordinary handlers, change your state and return. Alicorn updates the interface.

These tables describe the default update policies for applications started with
`ui.run`, `ui/webgpu.run`, the browser `run` or `ui.window_open`. The interface
is described again after each of these, with no call from you:

| Your code ran because of | Described again |
| --- | --- |
| A button, checkbox, slider, text field, Select, tab, menu item or notice action used while describing | yes |
| An event read from an interaction scope while describing | yes |
| `on_key` or `on_text_key` returning `true`, text input, an edit in a text field | yes |
| `on_command`, `on_menu_command`, `on_file_drop`, a pointer button in `on_pointer` | yes |
| `on_wake`, `on_scheduled_wake`, `on_dialog`, `on_close_requested` returning `.Defer` | yes |
| A resize, a display change, a new theme or a changed system appearance | yes |
| Your code ran in another window of the application, for any reason above except the last | yes |

So two windows may show the same state. Change it in either one and both are
current; neither needs to know about the other. A window that ends up looking the
same is not drawn again.

Ask for the update yourself in these places, and only when something changed:

| Where the change happened | Why |
| --- | --- |
| `on_drag` | Drag transitions are delivered separately from pointer motion. Request an update when adopting a change such as a reorder. |
| `on_scroll`, `on_scroll_capture`, `on_tick`, pointer movement | These run at a high rate and often change nothing |
| `on_after_frame` or `ui.after_frame` | The description they follow is already finished |
| While describing, when no control was used | The host cannot tell that state changed |

```odin
app.zoom = next_zoom
alicorn.invalidate_root(rt, "zoom changed") // from on_scroll_capture
```

A request made from a callback updates every window. One made while describing
updates only that window. The reason is text for diagnostics. A [region](#grow-only-when-the-app-needs-it)
also needs its revision advanced, whatever caused the change.

An extra request costs one description. A missing one leaves old data on screen,
so let a tool look for it: open tests with `check_stale=true`, and see the
[stale description check](application-mutation-diagnostics.md#stale-description-check).
[State and Reuse](../examples/22_state_and_reuse/README.md) shows ordinary
updates, reuse, and a diagnosed mistake in one program.

Code that owns its loop through `host.Application`, `Hosted_Runtime_Config` or a
bare `Runtime` gets none of this by default. See
[the lower-level policies](reference.md#frame-and-invalidation).

### Delete what you are describing

Change your application state directly when a control returns an action. Alicorn
will describe the updated interface before presenting it.

If you destroy data that the remainder of your procedure would use, return.

```odin
// Reports whether the note is gone, so that the caller stops reading it.
note_row :: proc(app: ^App, ctx: ^ui.UI, note: Note) -> (deleted: bool) {
	if ui.row(ctx, key=note.id, gap=8) {
		if ui.button(ctx, fmt.tprintf("Delete %s", note.text)) {
			delete_note(app, note.id)
			return true
		}
		ui.text(ctx, note.text)
	}
	return false
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=12, gap=8) {
		if ui.text_field(ctx, "New note", &app.field).submitted { add_note(app) }
		for note in app.notes {
			if note_row(app, ctx, note) { return }
		}
	}
}
```

The complete program is [tested](../tests/ideal/notes/main.odin). To replace a
whole model from deep inside helpers, see [Replace a whole
model](#replace-a-whole-model).

### Make describing safe to repeat

Alicorn may describe your interface at any time: after a click, a wake, a resize
or a diagnostic check. Describing it twice without a state change must give the
same result and start no extra work.

Wrong: this starts a request on every description. Each result wakes the
application, which describes again and starts another request, so it never idles.

```odin
render :: proc(app: ^App, ctx: ^ui.UI) {
	request_symbols(app, app.document) // reads the backend every time
	symbol_list(app, ctx)
}
```

Right: remember what was asked for, and ask again only when the inputs change.
Record it before the request, so that a failure is not retried forever.

```odin
render :: proc(app: ^App, ctx: ^ui.UI) {
	wanted := Symbols_Key{app.document, app.document_revision}
	if app.symbols_requested != wanted {
		app.symbols_requested = wanted
		request_symbols(app, app.document)
	}
	symbol_list(app, ctx)
}
```

Starting the work from the event that needs it, such as opening the panel, is
simpler when there is one such event.

The [stale description check](application-mutation-diagnostics.md#stale-description-check)
describes a settled screen again and reports what changed. To catch repeated
work, count the requests in a test and assert that a second description adds
none.

## Describe layout with containers

Scoped layout calls are intended to appear directly in an `if` condition:

```odin
if ui.column(ctx, padding=12, gap=8) {
	ui.text(ctx, "Settings")
	if ui.row(ctx, gap=8) {
		// children
	}
}
```

Convenience sizing is local to `ui`: the application root fills the viewport;
rows and columns use their allocated width and fit their children's height;
text uses normal text measurement; buttons keep their existing intrinsic
control size; and a `ui.box` defaults to 24 by 24 logical units. Pass `grow=1`
when a row, column, or panel should take a share of its parent's remaining
main-axis space. Explicit box width or height overrides its square `size`;
explicit row or column dimensions and `grow` are passed to the existing layout
rules.

A Row allocates its inner width in one order: padding and gaps are reserved
first; explicitly sized children and rigid content-sized leaves such as
buttons keep their size; then unsized flow containers (`ui.column`, `ui.row`
or `ui.panel` with `width=-1`) share the remaining width equally, regardless
of their content. An explicit `grow` weight replaces the default weight of 1
for that child (`grow=2` beside an unsized column takes two shares to one).
`min_width` and `max_width` clamp each share and leftover capacity flows to
the other flexible siblings; hard minima are preserved and overflow is
reported if they cannot all fit. `justify` receives any space left after
growth maxima. Unequal content wraps inside an equal share; use
`width=LAYOUT_SIZE_FIT_CONTENT` (or `sizing(width=fit_content())`) for
content-based width, or an explicit `width=80` for a deliberate fixed column.

Ordinary short labels and buttons stay content-sized. In a Row that also has
a rigid companion, such as a trailing `Change` action after a destination
path, a default-width text or text-field leaf gives up width toward
`min_width` when needed so the companion stays inside the Row and clickable.
The path wraps by default, or stays on one line and ellipsizes with
`overflow=.Ellipsis`; its semantic text value remains the full path either
way. See the [layout guide](layout.md#how-a-row-shares-width) for the complete
contract and fixed-sizing migration examples.

An omitted background on a `.Root` uses the active theme's
`.Window_Background` role. Pass `color=` to a root container to provide an
explicit background; ordinary layout containers remain transparent unless
their color is supplied. Replacing a theme updates retained implicit root
backgrounds through paint, without changing root identity or scheduling
measurement.

For an exact layout escape route, use `ui.layout(ctx, style,
label="Inspector") { ... }`. It scopes one plain container with the supplied
`ui.Layout_Style`, including constraints, without changing defaults. Rows,
columns, and panels also accept diagnostic labels.
`ui.text` forwards typed `style`, `font`, and `text_style`; a positive `size`
overrides only the font size. `ui.button` forwards typed styling, state, content
alignment, and variants; `width=96, height=28` can replace a layout constructor,
and nonnegative `grow` overrides that style field. Omitted sizing overrides
leave the supplied style intact. These helpers share the same context and
one-shot control behavior as direct runtime calls.

`ui.text` inherits the active theme's Text role unless a color is passed
explicitly. The typed `ui.run` path exposes worker lifecycle callbacks. Use
`host.Run` for runtime/font initialization and additional native host services.

`ui.panel` is a column layout with a retained surface. An omitted fill uses
the active theme's Surface role; `fill`, `radius`, and `stroke` provide direct
appearance options. `ui.border(width, color)` places the stroke inside the
resolved bounds by default; pass `.Centered` or `.Outside` as its third
argument to change placement. Use `ui.row` and `ui.column` for arranging content,
`ui.box` for a colored leaf, and `ui.panel` when children need a surface.
Advanced materials and GPU surfaces remain in the runtime API.

See the [layout guide](layout.md) for sizing and alignment, and
[Appearance](../examples/07_simple_appearance/main.odin) for a complete example.

## Give repeated data stable identity

For a repeated item, its logical key lets focus and other retained state follow
it through reordering. A single widget can use `key=item.id`. For a reusable
component, one `ui.key_scope` identifies all its children:

```odin
render_record :: proc(app: ^App, ctx: ^ui.UI, item: ^Item) {
	if ui.key_scope(ctx, item.id) {
		ui.text(ctx, item.name)
		ui.checkbox(ctx, "Enabled", &item.enabled)
		if ui.button(ctx, "Details") {
			app.selected_id = item.id
		}
	}
}
```

Pass a string or `u64` data ID directly as `key`; use `key_pair` when identity
depends on two numeric values. The call site identifies the kind of UI; the
key identifies the data item. Use a durable ID, rather than an array index or
editable label. The same helper called twice under one parent needs distinct
keys even when the calls themselves are on different lines: its widgets still
come from the same locations inside the helper.

Use `ui.key_scope` directly in an `if` condition, just like `ui.row`. It closes
on block exit, including `return`, `break`, and `continue`, and adds no layout
node. Nested scopes may reuse local keys beneath different component instances.
Keys remain relative to their call site and enclosing identity parent; moving
a component to a different parent or changing its call site changes identity.
The [Async List](../examples/03_async_list/main.odin) shows a reusable row whose
text and button share one record key.

Ambiguous declarations fail with **Repeated widget identity**, explaining
whether keys are missing or duplicated and showing both declarations. Add
`key=item.id` or use a unique `ui.key_scope(ctx, item.id)` around each component.
The runtime never assigns positional identities to recover from a collision:
the first declaration keeps the identity, the later one is rejected, and the
frame is marked as a hard authoring error.

A reusable helper called twice is the usual way to hit this:

```odin
// Wrong: both calls reach the same button location with the same key.
status_row :: proc(ctx: ^ui.UI, label: string) {
	ui.button(ctx, label, key=ui.key_string("status"))
}
status_row(ctx, "Build")
status_row(ctx, "Deploy")

// Right: the caller supplies the identity of each instance.
status_row :: proc(ctx: ^ui.UI, id: string, label: string) {
	if ui.key_scope(ctx, id) {
		ui.button(ctx, label)
	}
}
status_row(ctx, "build", "Build")
status_row(ctx, "deploy", "Deploy")
```

Where you see the diagnostic depends on how the app is running, and does not
require the inspector:

- A native `ui.run` window, a browser or plugin host, and the other hosted
  runtimes print one `[alicorn] hard authoring error (<host>)` report to
  standard error (the developer console, via `console.error`, in the browser) in debug and unoptimized builds (and wherever the
  `ALICORN_HARD_ERROR_OUTPUT` define is set). The same mistake is reported once
  per episode, not once per frame, and again if it returns after a clean frame.
  An application that wants the text elsewhere installs a sink with
  `hard_error_set_sink`.
- A fully optimized release build stays quiet unless it opts in, but behaves
  identically: the same deterministic first-declaration-wins rejection, never
  positional identity, with the latest message available from the inspector and
  `hard_error_outcome`.
- A hard error clears itself on the first clean description, so fixing the code
  and reloading (or the next valid frame) restores normal output without
  restarting. Valid frames pay no cost.
- `testui` fails the turn with `Status.Hard_Error` and keeps the diagnostic text;
  see [Test the application](#test-the-application-headlessly).

If keyboard operation must stay with a logical item while its row is
virtualized or replaced by another presentation, use semantic focus; the
[reference](reference.md#semantic-focus-in-virtualized-views) explains the
small identity/binding API.

## Test the application headlessly

`alicorn:testui` runs your unmodified render procedure against the real retained
runtime without a window or GPU. By default it behaves like `ui.run`: after a
description that consumed a button activation or a controlled-text change it
describes once more, so a label placed before its control shows the new state.
For [Hello](../examples/01_hello/main_test.odin), find the button by its current
name, click once, then look for its new name. Import `core:testing` and
`alicorn:testui` in a separate `main_test.odin` file.

```odin
@(test)
test_increment :: proc(t: ^testing.T) {
	app := App{}
	h, status := testui.open(&app, render)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	defer testui.close(&h)

	testing.expect_value(t, testui.click(&h, "Count: 0"), testui.Status.Ok)
	testing.expect_value(t, app.count, 1)

	updated := testui.find(&h, {role=.Button, name="Count: 1", match_role=true, match_name=true})
	defer testui.destroy_find_result(&updated)
	testing.expect(t, updated.match == .Unique)
}
```

`expect_text` and `find_text` match the exact text a `ui.text` publishes, not a
button's accessible name, and report none/unique/ambiguous instead of guessing.
Published text can still be clipped: use `expect_visible_text` for a string the
user must be able to read, at the smallest window and largest text you support.
A hard authoring error at `open` or on any later turn fails with
`Status.Hard_Error`, keeps the diagnostic in `hard_error_text(&h)`, and refuses
queries and clicks until the app is repaired and `testui.refresh(&h)` returns
`.Ok`. Any turn that leaves old data on screen also fails, and `stale_text(&h)`
names the node and its source line; pass `check_stale=false` to a test that
counts description passes. An application with callbacks or overlays declares a
`ui.Program(App)` and passes it to `testui.open` as it does to `ui.run`.
`testui.wake(&h)` delivers its `on_wake` and describes once afterward; a program
with `explicit_wake_updates` or `explicit_interaction_updates` behaves in the
test as it does in the window. Menu shortcuts, file dialogs, close requests,
timers and second windows work there too: press the shortcut, then
`testui.accept_dialog(&h, path)`, `testui.request_close(&h)` or
`testui.advance_time(&h, ns)`. The
[testui README](../testui/README.md) lists the full vocabulary.

To look at the application without a window, add one line to `main` and ask for a
picture after a few steps. The [capture guide](../testui/capture/README.md) covers
the options, the JSON beside the picture, and testing pixels:

```odin
if capture.command_line(&app, render) { return }
```

```sh
./my-app --capture out/clicked --click "Count: 0"   # out/clicked.png and .json
```

## Compose a larger application

Use [recipes](recipes.md) for individual tasks and the [Control Gallery](../examples/08_control_gallery/README.md)
to see how controls work together. For reusable controls, see the
[component authoring standard](component-authoring.md).

`ui.row`, `ui.column`, `ui.panel`, and other deferred-scope helpers must be
invoked directly in the block that describes their children. Do not wrap their
opening calls in procedures or describe children after the invocation block.
These helpers open an `@(deferred_in_out)` scope that closes at the end of the
invocation block, not at the end of the enclosing procedure. The compiler accepts
the wrapped form, but the children then lay out as siblings in the parent and a
padded fit-content container measures padding only. See the
[#206 research record](research/issue-206-fit-content-panel.md) for the full
evidence.

Odin's [deferred procedure attributes](https://odin-lang.org/docs/attributes/)
close the scope at the end of the surrounding lexical scope. An early `return`,
`break`, or `continue` still closes it. Keep a scoped call as the direct
condition: assigning its result defers cleanup to the containing scope, and
short-circuit expressions can prevent a deferred call from being registered.

### Procedures that own a container

A reusable procedure that opens a container and describes its own children
should use the explicit form, not a wrapped lexical helper. `ui.row_begin`,
`ui.column_begin` and `ui.panel_begin` take the same arguments as `ui.row`,
`ui.column` and `ui.panel` and open the same container with the same defaults,
identity, style and diagnostics. They return a `ui.Scope` and whether anything
opened; close it with the matching `_end`, normally through `defer`:

```odin
settings_section :: proc(ctx: ^ui.UI, app: ^App) {
	section, ok := ui.panel_begin(ctx, key="settings", padding=12, gap=8)
	defer ui.panel_end(ctx, section)
	if !ok { return } // a repeated identity or invalid sizing was reported
	ui.text(ctx, "Settings", size=18)
	{
		row, row_ok := ui.row_begin(ctx, key="actions", gap=8)
		defer ui.row_end(ctx, row)
		if row_ok { _ = ui.button(ctx, "Reset", key="reset") }
	}
}
```

A procedure can also hand its open scope to the caller, which describes the
children before ending it. That shape is impossible with the lexical helpers
(see `tests/fixtures/composition_consumer/card.odin`).

- **Motion and semantics.** `Scope.node` is the retained container, so
  `ui.motion(ctx, section.node, ...)` and `ui.motion_continuity` attach through
  the supported handle. For a lexical helper, `ui.current_container(ctx)` returns
  the innermost open container inside its block. Neither reads Runtime state.
- **Early exits.** `defer` closes the scope on `return`, `break` and `continue`.
  A failed begin returns a zero `Scope`; its `_end` is a no-op, so
  `defer ui.panel_end(ctx, section)` is correct before checking `ok`.
- **Misuse is reported, never repaired by guessing.** Ending a scope twice, out of
  order, with an unclosed inner container or `key_scope`, or after its
  description is a hard authoring error that closes nothing, so a stray end can
  never pop a container it does not own. A begin that is never ended is reported
  once when the description ends (`unbalanced container or identity scope at
  end_frame`) and repaired for the next description. Ending a scope with the wrong
  helper (`ui.row_end` on a panel) is the same rejected end: a hard error that
  closes nothing.
- **Do not store a `Scope` across descriptions or share one between contexts.**
  It belongs to the Runtime and the description that created it. Ending one in a
  later description is a hard error that closes nothing, even when the same keyed
  container is open again at the same depth.

Alicorn does not try to diagnose a lexical helper wrapped in a procedure. At run
time that shape is identical to a valid empty container followed by siblings
(a swatch, a divider, a spacer panel), which authors write on purpose; any
automatic check would either miss the mistake or reject valid code. The measure
trace names the symptom for fit-content containers ("fit-content container has no
realized children"). For a procedure that owns its children, this is the
broken pattern:

```odin
open_section :: proc(ctx: ^ui.UI) -> bool {
    return ui.panel(ctx, padding=12)
}

if open_section(ctx) { // the panel scope has already closed on return
    ui.text(ctx, "Settings") // this is a sibling, not a panel child
}
```

Use an explicit scope so the owner procedure keeps it open while describing
children:

```odin
settings_section :: proc(ctx: ^ui.UI) {
    panel, ok := ui.panel_begin(ctx, padding=12)
    defer ui.panel_end(ctx, panel)
    if !ok { return }
    ui.text(ctx, "Settings")
}
```

Splits, surfaces, scroll regions, virtual lists, modals, menus, grids, custom
buttons and style scopes have `_begin`/`_end` forms too; see
[composition beyond rows and columns](reference.md#composition-beyond-rows-and-columns).
A procedure that returns with several of them open can hand the caller one
struct of scopes to close.

For non-reusable inline layout, keep the lexical form directly around its
children: `if ui.panel(ctx, padding=12) { ui.text(ctx, "Settings") }`. See
[issue #303 research](research/issue-303-explicit-composition.md).

## Follow the user's appearance settings

The host applies the user's text size, contrast, reduced motion and reduced
transparency for you. Light or dark is the one choice you make, because only your
application knows its themes. Alicorn's default theme is dark, so register a light
one and choose during description:

```odin
initialize :: proc(app: ^App, rt: ^alicorn.Runtime) {
	light := alicorn.DEFAULT_STYLE_THEME
	// Set every color role; see the complete example below.
	app.light_theme = alicorn.style_theme_register(rt, light)
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	theme := alicorn.DEFAULT_STYLE_THEME_ID
	if ui.system_color_scheme(ctx) == .Light { theme = app.light_theme }
	scope := alicorn.style_environment_push(ctx, {theme=theme})
	defer alicorn.style_environment_pop(ctx, scope)

	if ui.panel(ctx, grow=1, padding=24, fill=alicorn.style_color(ctx, .Window_Background)) {
		// Describe the interface.
	}
}
```

A change while the application runs describes the root once; there is nothing to
subscribe to. `ui.system_color_scheme` returns `.Unknown` when the host cannot
tell, so make that case your default. To offer an in-app override, keep the user's
choice in `App` and check it first.

Menus, tooltips and dialogs need no theme of their own. A context menu, the text
editing menu, a Select popup and a tooltip wear the theme of the control they belong to, including a
nested one. A modal dialog wears the application's theme when one scope covers the
whole window, as above. To give a dialog a different theme, push it after
`modal_overlay_begin`; a push needs an open container, so it cannot go at the top of
`render_overlays`.

[Portable Lifetime](../examples/21_portable_lifetime/appearance.odin) has the full
light palette and runs unchanged on native and in the browser. Test both with
[`testui.set_appearance`](../testui/README.md).

**In the browser** the page needs no script for any of this. Two declarations in
the page itself are worth having, and the example's `web/index.html` includes both:

- `<meta name="text-scale" content="scale">` adds the operating system's text size
  to the browser's own setting. Browsers that do not know it ignore it.
- `color-scheme: light dark` in CSS colors the page around the canvas.

The page needs no keyboard script either. Tab enters the application from the page
and leaves it at either end, and every control receives the same keys whether it was
clicked or reached with Tab.

Page zoom is already part of the canvas size and does not change the text scale.
[Themes](themes.md#accessibility-appearance-inputs) lists what each host reports.

## Select a value

Use `select_control` when the user chooses one value from a fixed set. Keep the
selected key in application state and apply the returned change:

```odin
theme_options := [2]alicorn.Select_Option{
	{key=1, label="Warm"},
	{key=2, label="Cool Light"},
}
theme := alicorn.select_control(
	&ui,
	"settings-theme",
	"Theme",
	theme_options[:],
	app.theme_key,
)
if theme.changed {
	app.theme_key = theme.selected_key
}
```

The control supplies an anchored, scrollable listbox, keyboard navigation,
type-ahead, focus restoration, and Combo_Box/List_Box accessibility semantics.
Keep keys stable when the option order changes. The popup is an Alicorn overlay
and is added automatically when `end_frame` describes the retained frame. The
[select recipe](recipes.md#a-select-combo-box-with-a-disabled-option) and the
Control Gallery's Controls section include a disabled option.

Use `select_control_grouped` when the choices belong to named sections, such as
Audacity's Snap-to registry. Groups are single-level; keep one flat list of
stable keys and let the control render the section headers:

```odin
content_options := [2]alicorn.Select_Option{{key=1, label="Clips"}, {key=2, label="Markers"}}
grid_options := [2]alicorn.Select_Option{{key=3, label="Seconds"}, {key=4, label="Triplets"}}
snap_groups := [2]alicorn.Select_Group{
	{label="Content", options=content_options[:]},
	{label="Grid", options=grid_options[:]},
}
snap := alicorn.select_control_grouped(
	&ui,
	"toolbar-snap-to",
	"Snap to",
	snap_groups[:],
	app.snap_key,
)
if snap.changed {
	app.snap_key = snap.selected_key
}
```

Group headers are not focusable; arrow keys, Home/End, and type-ahead move
directly between options across group boundaries. Empty groups are skipped, and
`disabled=true` on a group disables all of its options.

### Roving focus for item sets

A list, toolbar, or icon grid usually has one Tab stop even though it has many
items. Keep the focused index in application state and use the pure
`alicorn:runtime` roving model for the index math:

```odin
context := My_Roving_Context{items=app.items[:]}
view := alicorn.Roving_View{
	count=len(app.items),
	columns=6,                    // list: 0 or 1
	enabled=my_enabled_at,
	data=rawptr(&context),
	home_end=.Row,                // grid row; use .All for a list
}
if move, mapped := alicorn.roving_move_for_key(key); mapped {
	if index := alicorn.roving_propose(view, app.focused, move); index >= 0 {
		app.focused = index
		return true                // from on_key: handled, so describe again
	}
}
```

The model only proposes an enabled index; it returns `-1` at a boundary, when
every remaining item in that direction is disabled, or when the application's
focused index no longer fits the current item count. You still own selection,
whether focus selects, activation, and focus restoration. A virtual list scrolls to
the row when you describe it with `current=ui.current_row(app.focused)`; see the
[searchable list recipe](recipes.md#a-searchable-list). After items
are added or removed, re-clamp with `roving_clamp` and repair with
`roving_nearest_enabled`. When an item is pressed, set `app.focused` to it as
well, or the next arrow key starts from the old item.

For accessibility, make exactly one representative the Tab stop: either the
container (its collection `current_id` names the active item) or the active item
itself. Disabled items stay non-focusable and publish no `Focus`/`Select`
actions. `select_parts` uses the item shape; `alicorn:kit/icon_picker` uses the
focusable container plus an active semantic identity. See the
[reference](reference.md#roving-focus-model) for the full move table, policy
fields, and the `Roving_List`/`Roving_Grid` testui checks.

## Own your state and its lifetime on every target

The [Portable Lifetime example](../examples/21_portable_lifetime/README.md)
runs with the same application model on both targets. It acquires the text
buffer in `on_start`, releases it in `on_stop`, and illustrates native worker
completion and browser Promise completion. A native-only application can keep
its state local to the blocking `ui.run` call.


`ui.run` is the one entry point on native and browser targets, but the two do
not end at the same place. The native `ui.run` blocks: it returns after the
window closes and `on_stop` has run, so a local variable in `main` and a
`defer` after the call both work. The browser `ui.run` cannot block. WebGPU
setup, input and frames are browser events, so `main` returns first and the
session runs later from those events until the page is hidden for good. A
program that looks native-correct then keeps a pointer to a stack frame that is
gone, and a `defer destroy` runs before the first description.

Write the application so that one shape is correct on both:

```odin
app: App // package-level: lives as long as the program, which a browser needs

start :: proc(app: ^App, window: ui.Application_Context) {
	waker := ui.waker(window)
	app.waker = waker
	// Acquire what the app owns. The host pairs this with on_stop.
	app.palette_ok = palette.init(&app.palette)
}

stop :: proc(app: ^App) {
	// Release it here, exactly once. The state is still valid inside on_stop.
	if app.palette_ok { palette.destroy(&app.palette) }
}

main :: proc() {
	app = App{items = SAMPLE_ITEMS}
	ui.run(
		&app,
		ui.Program(App){
			render=render, on_start=start, on_stop=stop, render_overlays=overlays,
		},
	)
}
```

The rules, which the browser host enforces or tests where it can:

| Question | Contract |
| --- | --- |
| Who owns the state? | You. Pass a pointer to package-level or heap storage that lives until `on_stop` returns. The browser `ui.run` panics, naming this rule, if the pointer is into `main`'s stack. It cannot detect a heap value you free early. |
| Who owns the allocator and logger? | You. Callbacks run with the `context` captured at the `ui.run` call, so a tracking allocator, arena or logger declared in `main` must also outlive `on_stop` in the browser. |
| Who destroys components? | `on_stop`, exactly once, for a session that started. Do not destroy with `defer` after `ui.run`: in the browser it runs first. On native, `on_stop` has already run by the time `ui.run` returns, so destroying again would double-destroy. |
| Where do I initialize? | Before `ui.run` (plain data) or, for anything that must be released, in `on_start`. `on_start` and `on_stop` are paired by the host, so a startup that fails before the app starts acquires nothing and releases nothing. Anything you initialize in `main` before a browser startup failure is never stopped; the page is unusable and reload discards it. `on_initialize` runs before `on_start`, so state that `on_initialize` uses (for example a palette it opens) must be initialized before `ui.run`, not in `on_start`. |
| What can arrive after `ui.run` returns? | Input, frames, `on_wake`, and asynchronous clipboard completions, all on the one browser thread. They are only ever delivered between `on_start` and `on_stop`. |
| How does a browser completion update the UI? | Store the completion, call `ui.wake`, and register `on_wake` to adopt it. The ordinary wake policy invalidates the root after that callback runs. |
| What happens to pending work at shutdown? | Clipboard requests still in flight complete once with `.Cancelled`, before `on_stop`, while your state is live. Do not wake or mutate on `.Cancelled`. |
| What happens to wakers? | The waker from `on_start` is borrowed. After `on_stop` returns it is cancelled: `ui.wake` becomes a no-op. Stop and join your own producers inside `on_stop` regardless. |
| What is the shutdown order? | Pending clipboard requests are cancelled, input and the accessibility projection detach, the GPU presenter drains, then the wake gate closes, `on_stop` runs, the runtime is destroyed, and the waker is cancelled. The host calls nothing of yours afterwards. |
| Can I call `ui.run` again? | Not in the same page. A browser page runs one application; reload for another. |

The browser stack check is a diagnostic safeguard, not lifetime enforcement. It
catches the common mistake of passing a local of `main`. It cannot detect
heap storage that was freed too early, a context allocator or logger that does
not outlive `on_stop`, or any other lifetime error. Following the rules above
remains your responsibility.

Browser pages can be torn down without running `on_stop`: a crash, a killed tab
or a mobile page discard do not deliver `pagehide`. Treat `on_stop` as cleanup
of memory and resources, not as the only chance to save user data. A page that
enters the back/forward cache is suspended and resumed, not stopped.

There are no Odin worker threads in the browser target. `on_wake` and
asynchronous results (clipboard promises) are delivered on the same thread as
the UI, so the mutex and `thread.join` steps in the worker example below
describe the native host.

The [browser lifetime fixture](../tests/fixtures/web_lifetime/main.odin) compiles
this shape for native and browser, and
[tools/test_web_lifetime.js](../tools/test_web_lifetime.js) runs it in a real
browser through startup, input, an asynchronous result, suspension, shutdown
with a request pending, and late callbacks. The
[#305 record](research/issue-305-ui-run-ownership-and-lifetime.md) states the
decision and what was not tested.

## Add a worker and a bounded list

[Async List](../examples/03_async_list/main.odin) continues the Form example
with the same typed `render(app, ctx)` and one `alicorn:ui` import. Add callbacks
to the existing runner:

```odin
ui.run(
		&app,
		ui.Program(App){
			render=render, on_start=start_worker, on_wake=receive_completion, on_stop=stop_worker,
		},
		title="Async List",
	)
```

`start_worker(app: ^App, window: ui.Application_Context)` starts the app's ordinary
Odin thread and gives it `ui.waker(window)`. Publish completion data
through app-owned synchronization, then call `ui.wake(waker)`. The wake requests
an event; the mutex or other synchronization publishes the result bytes.

`receive_completion(app: ^App, window: ui.Application_Context)` runs on the
application thread. Read and adopt any completed result and return: after an
ordinary `on_wake` callback the host requests one root description
(unless the program sets `explicit_wake_updates`), so the text the
callback changed is on screen without a manual `ui.invalidate`. The rule is
conservative and bounded:

- Every host keeps at most one wake queued per window. `ui.wake` calls made
  while one is queued share its `on_wake` call, so adopt everything that is
  ready, not one result per callback. A request made after delivery starts, even
  from inside the callback, queues a new wake. Wakes delivered in separate
  turns, with a description between them, each get a description. An
  invalidation the callback requested itself (`ui.invalidate`, or a narrower
  region invalidation) is never overridden.
- A wake whose callback adopts nothing still costs one root description. For a
  1000-row list that is about 0.4 ms per delivered wake, and for a region-cached
  scene about 20 µs, because unchanged regions replay their cached output. If
  your producer wakes at a high rate or most wakes have nothing to adopt, set
  `explicit_wake_updates` and call `ui.invalidate(ctx, reason)` (or
  invalidate the changed region) only when something changed.
- The same policy covers `on_scheduled_wake` and `on_dialog`, and a close
  request that `on_close_requested` defers. An allowed close is not described.
  A timer is described once per delivery. If your timer only moves a GPU surface
  or retained motion, set `explicit_wake_updates`.
- `on_tick`, `on_drag`, `on_scroll` and pointer movement keep the explicit
  contract, and presentation-only deadlines (caret blink, tooltips, motion)
  never call the application or describe it.
- A description may start background work only if it remembers having started
  it. Otherwise each completion wakes the application, which describes, which
  starts the work again. A debug build reports this once as a possible wake
  loop, after about 256 wakes in quick succession that change nothing. It does
  not slow or stop them.
- Queued application-owned accessibility actions also reach `on_wake`, on the
  native, WebGPU, browser and plugin hosts and in TestUI. One call can serve a
  worker result and an action together. Drain the whole request queue: requests
  left in it do not call `on_wake` again until another wake or request arrives.

Focus you read while describing is covered too: if the same frame then moves
focus, the Runtime describes once more. Geometry is not. Bounds and caret
positions come from the last layout, and a new node has none yet, so do not turn
"not valid" into an answer on screen. See [frame and
invalidation](reference.md#frame-and-invalidation).

The host's async cause records the callback and the resulting description in
diagnostics. Keep this borrowed callback context on the application thread and
within the callback. Workers receive only the waker and the app's own
result-storage references. The
[#304 research record](research/issue-304-wake-invalidation.md) has the
before/after timings.

`stop_worker(app: ^App)` stops and joins every producer before returning. The
host keeps the waker alive throughout this callback and retires it afterward.
Release shared result storage after joining; no copy of the waker may be used
after `on_stop` returns. On native the app and callback state stay alive until
`ui.run` returns; in the browser `ui.run` returns earlier, so keep them alive
until `on_stop` as described in [Own your state and its
lifetime](#own-your-state-and-its-lifetime-on-every-target).

Render large fixed-height collections using a scoped visible range:

```odin
if list, ok := ui.virtual_list(ctx, len(app.items), row_height=30, key="records"); ok {
	for position in list.first..<list.last {
		render_record(app, ctx, &app.items[position])
	}
}
```

The list fills its allocated width and grows into remaining height by default;
explicit `width`, `height`, and `grow` remain available. It owns the retained
scroll/clip scopes and closes both at the end of the `if`, including early
exits. Use the call directly in the `if` initializer. Each row must occupy
exactly `row_height`, with a stable key such as `ui.key_scope(ctx, item.id)`.
Keep that fixed geometry even when the row's content is short: it is the
virtualization contract used to calculate the visible range.

## Report an application notice

Choose a notice presentation based on what the user needs to do. A brief
success message can expire automatically; a failed save or retryable workspace
operation should remain until the application resolves or dismisses it. A
blocking decision still belongs in a modal dialog. For example:

```odin
retry_action := [1]alicorn.Notice_Action{{id=RETRY_SCAN, label="Retry"}}
_ = alicorn.notice_post(rt, alicorn.Notice{
	id="workspace-scan-failure",
	title="Couldn't refresh folder",
	message="The folder's contents may be out of date.",
	details=original_error,
	severity=.Warning,
	lifetime=.Persistent,
	placement=.Toast,
	actions=retry_action[:],
}, monotonic_now_ns)

if event, ok := alicorn.notice_take_action(rt); ok {
	if event.action == RETRY_SCAN {
		start_workspace_scan(app)
	}
}
```

Alicorn keeps notice text and action storage bounded, deduplicates by stable
ID, draws notices in an independent overlay, and schedules a one-shot wake for
transient expiry. The app owns severity, lifetime, retry behavior, and
dismissal. Notices do not take editor focus or move the main layout. See the
[Notice reference](reference.md#notices) for queue limits and accessibility
announcements, and the [notice recipe](recipes.md#application-notices) for the
gallery's `on_after_frame` posting path.

## Configurable command bindings

The built-in `Application_Key` vocabulary is convenient for ordinary apps and
intentionally small. An application with a large or user-editable command
surface opts into application-owned bindings instead:

```odin
shortcuts := alicorn.Binding_Table{
    bindings = []alicorn.Command_Binding{
        {
            command = app_command(.Save),
            strokes = [][]alicorn.Binding_Key{{{key = .S, modifiers = {.Primary}}}},
            scope = "Global",
        },
    },
}
ui.run(
		&app,
		ui.Program(App){
			render=render, bindings=shortcuts, on_command=dispatch_command,
		},
	)
```

`Action_ID` is the only command identity; no new Alicorn enum case is needed.
Native menu accelerators still resolve first, then the application binding
resolver, then the existing `Application_Key` and text paths. An unmatched key
therefore behaves exactly as before, and omitting `bindings` leaves `ui.run`
unchanged.

A binding can list a multi-stroke chord such as Ctrl+K Ctrl+S. Pending strokes
are host-owned, cancellable, and complete through a scheduled wake rather than a
polling loop. While a text field has focus or an IME is composing, bindings
yield unless they explicitly declare `preempt_text` or
`allow_during_composition`.

Shortcuts can be changed at runtime by mutating the borrowed binding table. If
the same shortcut is also shown in a native menu, update the description and
rebuild or refresh the menu adapter so the visible accelerator follows dispatch.
Use `alicorn.binding_conflicts` to report duplicate, prefix-ambiguous, or
cross-scope shortcuts in a keymap editor. Alicorn does not take ownership of
command names, keymap persistence, or conflict policy; this is the boundary
Audacity-style applications need.

## Accessibility status

Alicorn has keyboard-level interaction support: Tab and Shift+Tab traverse
focusable controls, buttons activate from the keyboard, checkboxes toggle with
Space, sliders respond to their documented keys, and text fields use the
native text-input path, including composition events. Focus has a visible
runtime presentation. Applications can also publish stable `Action_ID`s for
commands and use `Semantic_ID` to keep logical focus attached to an item whose
visual row may be virtualized; these APIs keep app behavior and identity
explicit. The runtime can retain semantic entities separately from visual
nodes, publish a full `semantic_snapshot`, or expose the newest
`semantic_update_since` delta. Deltas describe one `from_revision` →
`to_revision` transition; only the latest transition is retained. If a consumer
asks from a different base revision, it must obtain a new snapshot rather than
apply a discontinuous delta. A caller already at the current revision gets an
empty update; any other base must match the single retained transition or
requires a snapshot. The native host projects these snapshots and deltas through
AccessKit on Windows and macOS and AccessKit's AT-SPI (Unix) adapter on Linux;
the semantic runtime remains the source of truth.
Select controls expose Combo_Box, List_Box, and List_Box_Option semantics.
Notices expose polite Status or assertive Alert live regions and never steal
keyboard focus. Representative controls have been manually exercised with
VoiceOver on macOS and a screen reader on Windows; see the
[screen-reader validation record](validation/accessibility-screen-reader.md).
Linux has automated AT-SPI client coverage for common controls, focus, text
setting/selection, and bounded tree export; physical Orca speech and traversal
remain unverified, and the [Linux #167 research](research/issue-167-linux-accesskit.md)
records the adapter's platform limits.

The low-level runtime `text()` call remains visual-only unless followed by
`semantic_static_text`. The beginner-facing `ui.text()` marks standalone
informational text as `Static_Text` by default; pass `decorative=true` for
ornament or glyph-like text. Text that names a control stays part of that
control's semantic name rather than being annotated a second time. Rich
editor/document text uses a specialized semantic model: a `Text_Area` with
logical `Text_Run` children. Alicorn's
native AccessKit projection publishes selectable-unit byte lengths, text
selection, `SetTextSelection`, and `ReplaceSelectedText`. Application code must
still publish a complete, revision-consistent text projection and apply queued
requests through its normal editor mutation path. AccessKit stores each
selectable unit's UTF-8 length in an 8-bit field, so a single unit longer than
255 bytes cannot be represented directly.

Built-in single-line `Text_Field` controls publish committed text as a stable
`Text_Run` child and keep its grapheme-based caret/selection synchronized with
typing, pointer placement, and caret movement. IME preedit remains transient
until committed. The native host converts logical control bounds to
window-relative physical pixels for AccessKit and refreshes them when the
window's backing scale changes. These contracts support VoiceOver text
feedback and focus-ring placement; representative text interaction has been
manually validated on macOS (see the validation record above).

Sliders retain their numeric value, range, and step for assistive technology.
If the normalized number is not meaningful to users, call
`semantic_range_value_text(&ui, "65%")` immediately after `slider_f32` to add
an optional human-readable value such as a percentage, decibels, or a formatted
frequency without replacing the numeric range. The application owns formatting
and locale; `02_form` demonstrates this for its sliders.

In `ui.run`, assistive-technology Increment, Decrement, and numeric Set_Value
actions on built-in sliders use the same staged-value path as pointer and
keyboard input. The next `slider_f32` call reports the normalized result through
`Control_Change_F32`, so ordinary applications do not need an accessibility
callback. Low-level Runtime users retain the semantic request queue contract
and can apply slider actions themselves with `semantic_request_pop`. For a
continuous slider (`step=0`), semantic metadata reports the effective one-percent
range increment used by keyboard and accessibility Increment/Decrement; numeric
Set_Value and pointer input remain continuous.

This automatic `ui.run` handling applies only while the slider uses its default
semantic identity. If an application assigns a custom `Semantic_ID` with
`semantic_describe_as`, its actions remain application-owned and are delivered
through the semantic request queue to `on_wake`, even when the visual control is
a built-in slider. This lets applications use stable domain identities and
retain their own operation policy.

Virtual collections use `semantic_collection_begin` with
`semantic_collection_item` for realized rows and `semantic_collection_virtual_item`
for logical items that need description without visual realization. Pass the
collection's `parent` when its owner does not sit inside the semantic ancestor
it belongs to, such as a popup list owned by a trigger; zero keeps the nearest
described semantic ancestor. The application supplies only its semantic working set; Alicorn retains collection
metadata rather than eagerly constructing one semantic record for every
logical item. Items described for a collection are pruned as its working set
moves, except items pinned as current, selected, or semantic-focus targets.
Collection item records carry their logical position and total set size. A
selected control that leaves the UI is removed from the semantic tree
immediately—even if a motion exit still paints its picture—unless it is an
explicitly logical item (a virtual collection item, a row still named by the
live collection's `selected_id`/`current_id`, or a `semantic_focus_set`
entity). Keeping a selected row `.Selected` is not enough to keep it
offscreen; describe it as a virtual item or keep the collection's selection
metadata pointed at it. When filtering an item out of the logical collection,
clear or move `selected_id`/`current_id` to a surviving row so no stale
Selected control remains. The
application remains responsible for describing useful items and for handling
requests: `semantic_action_request` can route supported realized actions
through Alicorn's normal activation/focus paths or queue a logical Perform
event; `semantic_reveal_request` queues a distinct Reveal event for a collection
item. A region described as `Scroll_View` needs neither: the runtime scrolls it
(see the [reference](reference.md)). During the
resulting application wake, the app drains queued events with
`semantic_request_pop` and releases transferred event data with
`semantic_request_event_destroy`.

Tests exercise a million-item collection while retaining a small working set,
including visible-only, horizon, and current/selected/focused-pinned cases.
This is an implementation and bounded-memory proof, not evidence that an
assistive-technology client can navigate gaps in a platform accessibility
tree.

The native host currently links AccessKit 0.23.1 on Windows, macOS, and Linux
and projects common controls, text fields, text areas/runs, tabs, and the
bounded semantic collection working set. On Linux the pinned AccessKit C
archive provides its Unix AT-SPI adapter; the pinned `odin-accesskit` binding
still wraps only the Windows and macOS adapters, so Alicorn declares that small
Unix C boundary itself. AccessKit activation requests a full bounded snapshot;
later updates are applied only from the adapter's exact revision, otherwise a
full snapshot is sent. Native actions route through Alicorn's semantic
action/reveal APIs on the UI thread, not synthetic pointer events. Text-run
action payloads are validated against the current semantic projection before
they enter the application queue. The Linux adapter follows AccessKit Unix
0.24.0's limits: AT-SPI `EditableText` supports `SetTextContents` and
selection/caret movement but not `insertText`/`deleteText`; AT-SPI `Action`
exposes `click` rather than paging actions; live announcements carry the node
name rather than a separate string value; and Wayland provides no global window
bounds. The final #103 acceptance matrix records maintainer-confirmed physical
screen-reader checks on Windows and macOS, including editable controls, modal
boundaries, and bounded virtualized content traversal. The matrix also records
the missing per-session details and the limits of the automated blend probe;
this is not comprehensive accessibility conformance. See the
[final acceptance matrix](validation/issue-103-final.md) and the
[Linux #167 research](research/issue-167-linux-accesskit.md).

`Style_Environment` can separately carry normalized accessibility appearance
preferences such as increased contrast, reduced transparency, reduced motion,
and non-color state cues. These inputs affect visual recipes/materials only;
they do not create, rename, or modify semantic entities. Both native SDL3 hosts
(SDL_GPU and WebGPU) share the Windows/macOS platform detection, and the browser
host imports its matching media preferences, as a persistent base refreshed by
change notifications without polling. Application
scopes may explicitly override that base.

This remains an **experimental integration**, not a certification of
comprehensive screen-reader support. The final physical matrix confirms
representative Windows and macOS screen-reader behavior, including traversal
of bounded virtualized content. Exact versions, display scales, and some traces
were not recorded; Linux has an experimental AT-SPI adapter with automated
client contract coverage but no physical Orca session yet. The Alicorn runtime
and native bridge support a Text_Area/Text_Run projection and queued text
selection/replacement actions; applications still need to supply a complete
text model and handle those requests. Alicorn-rendered context menus publish
menu and menu-item roles, but have not been checked with a physical screen
reader. Some custom controls may have incomplete platform semantics. Native menus and
dialogs continue to use OS facilities. See the
[final acceptance matrix](validation/issue-103-final.md),
[Linux #167 research](research/issue-167-linux-accesskit.md), and the
[screen-reader validation record](validation/accessibility-screen-reader.md).

Semantic updates are dirty-driven and do not start an idle polling loop.
Accessibility activation may cause a one-shot host wake to build a bounded
initial projection; it does not start a timer. Keyboard reachability and
screen-reader behavior remain separate capabilities. See the
[reference](reference.md#semantic-model-and-collections) for the API boundary
and the [final acceptance matrix](validation/issue-103-final.md) for tested
platform behavior and limitations.

## Host callbacks and input routing

A native-only application can keep a local `App` in `main` and a `defer` after
`ui.run`: the native `ui.run` blocks until the window closes, so the examples in
this guide stay valid on native. The portable shape in [Own your state and its
lifetime on every target](#own-your-state-and-its-lifetime-on-every-target) is
needed only when the same program also builds for the browser.

The simple package does not own application state or retain a second widget
tree. `ui.run` covers the routine single-window frame lifecycle and typed
worker start, wake and shutdown callbacks. Applications that need additional
native services can use `host.Run` and pass the same `^alicorn.UI` description
context to both convenience helpers and direct runtime calls.

`ui.run` uses Alicorn's existing bounded correction policy after consumed UI
actions. The description can therefore run again after a click: keep file I/O,
worker submissions, and other external side effects behind consumed actions
or explicit application transitions. Worker completions are adopted in
`on_wake`; the host describes the application again after that callback
returns, so no `ui.invalidate` is needed
([details](#add-a-worker-and-a-bounded-list)).
Built-in `ui.slider_f32` value actions in `ui.run` are applied through the
slider's retained pending-value path, then returned as the ordinary
`Control_Change_F32` result on the next description. They do not enter the
application semantic-request queue, so an `on_wake` handler cannot apply the
same slider action twice. Other queued application-owned accessibility actions
reach `on_wake` on every host: drain them there with `semantic_request_pop`,
apply them to application state, and release each event with
`semantic_request_event_destroy`.
Use `host.Run` for runtime/font initialization and additional native events
or host services.

Basic key handling can stay in `alicorn:ui`: callbacks receive a
`ui.Application_Context` and `ui.Application_Key`, and `ui.key_string` constructs an explicit string
identity. A single control at a stable description call site normally needs no
explicit key; use data keys when a repeated item can move, be inserted, or be
removed. Import `alicorn:runtime` when the application uses runtime queries
that do not have a `ui` wrapper.

### Handle keys for a whole compound control

An `on_key` callback should decide whether a command belongs to a compound
control by checking the focused node and its ancestors. Checking only whether
the currently focused child is the first or last option fails as soon as focus
is on another child. `focused_node` and `node_info` are read-only public runtime
queries; they do not require reaching into `Runtime` fields.

```odin
focus_is_inside :: proc(rt: ^alicorn.Runtime, focused, owner: alicorn.Node_ID) -> bool {
    for node := focused; node != 0; {
        if node == owner { return true }
        info, found := alicorn.node_info(rt, node)
        if !found { return false }
        node = info.parent
    }
    return false
}

move_selection_to_boundary :: proc(app: ^App, window: ui.Application_Context, key: alicorn.Application_Key) -> bool {
    rt := ui.runtime_of(window)
    if key != .Home && key != .End { return false }
    if !focus_is_inside(rt, alicorn.focused_node(rt), app.options_scope) { return false }
    if key == .Home { app.selected = 0 } else { app.selected = len(app.options)-1 }
    return true
}
```

Save `options_scope` from the `Scope.node` returned by `ui.column_begin` or
`ui.panel_begin` while describing the control, and pass the callback to
`ui.Program(App){on_key=move_selection_to_boundary}`. Returning `true` tells the
host that the command was handled and requests the normal bounded description;
do not also call `invalidate_root`. Keep editing keys with the focused text
field; this example claims only Home/End for its focused control.
The `test_control_wide_home_end_works_from_any_focused_child` TestUI conformance
test keeps focus on one child while moving selection with both keys, then
verifies the same keys are left alone when focus is outside the control.

### Replace a whole model

Returning is enough when one procedure, or its caller, can stop. A command that
replaces everything, such as opening another project, may be called from deep
inside helpers that all go on to read the old data. Put it off until the
description is over with `ui.after_frame`.

Put the decision in the command, not in each caller.
`alicorn.description_is_open` (import `alicorn:runtime` as `alicorn`) tells it
where it was called from, so a button, a key handler and a menu all make the
same call.

```odin
App :: struct {
	project:      Project,
	pending_open: string, // a copy
}

open_project :: proc(app: ^App, rt: ^alicorn.Runtime, path: string) {
	if alicorn.description_is_open(rt) {
		delete(app.pending_open)
		app.pending_open = strings.clone(path)
		return
	}
	project_destroy(&app.project)
	app.project = project_load(path)
	alicorn.invalidate_root(rt, "project opened")
}

open_pending :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^App)state
	if app.pending_open == "" { return }
	path := app.pending_open
	app.pending_open = ""
	defer delete(path)
	open_project(app, rt, path)
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	project_view(app, ctx) // calls open_project somewhere inside
	_ = ui.after_frame(ctx, app, open_pending)
}
```

- `open_project` asks for a description because `open_pending` runs it after
  the frame, where [nothing asks for you](#when-the-interface-updates).
- Keep copies or stable ids, never pointers or slices into the data being
  replaced.
- `after_frame` is one-shot, so register it in every description.
- Free a pending copy when the application shuts down.
- Read anything transient, such as which item a context menu was opened on, when
  the command is called. It may be gone by the time it runs.

## Load application fonts and images

Load app-owned fonts in `on_initialize`, with `rt := ui.runtime_of(window)`. The
examples below use the lower-level host signature. It runs after Alicorn
creates the Runtime and before the native host installs its default faces or
creates renderer resources. Font loading copies the input, replaces the
selected face only after validation succeeds, and invalidates shaped text and
glyph resources. The callback runs on the application thread:

```odin
Demo_App :: struct {
	logo: alicorn.Image_Handle,
}

APP_UI_FONT :: #load("assets/StudioSans.ttf")
APP_LOGO_PNG :: #load("assets/studio-logo.png")

initialize :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Demo_App)state
	if !alicorn.font_load_bytes(rt, .UI, APP_UI_FONT) {
		// Keep the host default face if the app asset is invalid.
	}
	logo, err := alicorn.image_load_bytes(rt, APP_LOGO_PNG)
	if err == .None { app.logo = logo }
}
```

Use `.Monospace` for code-oriented text. Optional italic and fallback faces
for these built-in roles can be installed with `font_load_italic_bytes` and
`font_load_fallback_bytes`. Those convenience loaders accept `.UI` and
`.Monospace`.

For a distinct type family, register its faces and bind the resulting immutable
family ID to a theme role. `.Display` defaults to the same face as `.UI` until a
theme supplies a family. Load the family during `on_initialize`, before the
first description:

```odin
Display_App :: struct { theme: alicorn.Style_Theme_ID }

DISPLAY_FONT :: #load("assets/StudioSans.ttf")
DISPLAY_ITALIC_FONT :: #load("assets/StudioSans-Italic.ttf")

initialize :: proc(app: ^Display_App, rt: ^alicorn.Runtime) {
	file := alicorn.font_file_load_bytes(rt, DISPLAY_FONT)
	italic_file := alicorn.font_file_load_bytes(rt, DISPLAY_ITALIC_FONT)
	regular := alicorn.font_face_load(rt, file, 0)
	italic := alicorn.font_face_load(rt, italic_file, 0)
	family := alicorn.font_family_register(rt, alicorn.Font_Family{
		regular=regular,
		italic=italic,
	})
	if family == 0 { return }
	theme := alicorn.DEFAULT_STYLE_THEME
	theme.font_families[.Display] = family
	app.theme = alicorn.style_theme_register(rt, theme)
}

// Inside render, after opening a container:
scope := alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=app.theme})
ui.text(ctx, "Studio", font=.Display,
	text_style=ui.Text_Style{font_size=30, font_weight=600, slant=.Italic})
alicorn.style_environment_pop(ctx, scope)
```

`Font_Family` takes one required regular face, optional authentic italic and
oblique faces, and an optional ordered `fallbacks` slice of registered face
IDs. Registration copies that slice; font files, faces, and families remain
owned by the Runtime until it is destroyed. Each extended grapheme cluster is
resolved on one face. The family fallback slice is tried before role-level
fallbacks; `.Display` also inherits the host's `.UI` fallback registrations. A
missing style face stays upright, and a style face that does not cover a
cluster falls through to the regular fallback stack; Alicorn does not
synthesize slant. Applications are responsible for font licensing and
redistribution rights.

Replacing a theme's family mapping requests the next description so retained
text is reshaped and measured with the new face. Alicorn invalidates only text
nodes using a changed role; it does not clear the shared shaping cache. The
legacy `font_load_bytes` face replacement path remains global because it
replaces a built-in role's font resource.

Fallback resolves one face per extended grapheme cluster. Combining sequences,
variation selectors, modifiers, keycaps, flags, and ZWJ text stay on one face,
and adjacent clusters with compatible face, script, and style are shaped
together so contextual shaping is retained. This is cmap coverage, not proof
that a font has a color-glyph substitution for every emoji sequence. Adding a
fallback face reshapes only retained runs for that role that previously
contained uncovered clusters.

The app supplies the font license and distribution rights. Call these APIs on
the application thread; loading a face invalidates text shaping and paint so
retained content is rebuilt with the new font.

When an application does not supply a fallback, the desktop hosts seed an
optional stack through `alicorn:host/fonts`. Windows uses DirectWrite
`MapCharacters` to copy bounded local SFNT/TTC faces, macOS adds the system
face, and Linux resolves a symbol fallback through Fontconfig and verifies its
coverage. The SDL_GPU reference, `ui.run`'s native path, and hosted
`ui/webgpu.run` install the same stack. The browser host loads bundled defaults
only because a page cannot read local font files.

`image_load_bytes` currently decodes PNG and QOI into Runtime-owned RGBA8
pixels. It copies decoded pixels, so a disk buffer can be released as soon as
the call returns. The image widget is a regular retained paint node, with
intrinsic pixel dimensions when no size is specified and an aspect ratio
preserved when only width or height is set:

```odin
// In build, among the other retained children:
alicorn.image(&ui, app.logo, alt_text="Studio logo", key="logo")
```

The `initialize` procedure is assigned to `host.Application.on_initialize`.
For a file loaded from disk, pass its bytes to the same APIs and release that
temporary buffer after the call; Alicorn retains its own copy.

Image handles belong to one Runtime and are never reused. Release them with
`image_release` after removing ordinary image widgets and custom-surface image
layers from the app's next presentation. The native renderer creates a texture
the first time an image is visible, retains it for the GPU-device lifetime,
and recreates it after device recreation. DPI changes scale retained bounds
through the ordinary layout and compositor path. A custom surface can retain a
bounded set of image layers with `gpu_surface_update_images`; each layer uses
surface-local logical bounds and paints above its background and below its
app-authored geometry.

```odin
layers := [1]alicorn.GPU_Surface_Image{
	alicorn.gpu_surface_image(app.logo, alicorn.Rect{8, 6, 32, 24}, opacity=0.9),
}
_ = alicorn.gpu_surface_update_images(rt, app.preview_surface, layers[:])
```

The surface must already be retained. The update copies its descriptors,
allows at most 256 layers, and schedules paint/presentation work without
re-describing application layout. Call it on the Runtime's owning thread.

The built-in decoder is intentionally small: PNG and QOI only, bounded to
128 MiB encoded input and 64 MiB decoded RGBA8 data. Host font seeding is
limited to the platform mappings above; Alicorn does not scan font directories,
download fonts, or infer licenses. Keep third-party attribution with the
application's distributed assets.

## Lower-level layout and custom controls

Calls are nested in the same order as the layout. Choose `.Row` for horizontal
children and `.Column` for vertical children; name only the constraints you
need with `layout_style`:

```odin
alicorn.container_begin(
	&ui,
	.Container,
	label="toolbar",
	style=alicorn.layout_style(.Row, padding=8, gap=6, align=.Center),
)
alicorn.button(&ui, "Open", style=alicorn.layout_style(.Row, width=100, height=32), variant=.Toolbar)
alicorn.button(&ui, "Save", style=alicorn.layout_style(.Row, width=100, height=32), variant=.Primary)
alicorn.button(&ui, "Dismiss", style=alicorn.layout_style(.Row, width=100, height=32), variant=.Quiet)
alicorn.container_end(&ui)
```

`layout_style` is a small constructor, not a stylesheet. Button label alignment
and inner padding use `button_content_style`; parent layout padding controls
space around the button. Button variants express intent explicitly: the
default and `.Toolbar` are neutral, `.Primary` uses the theme accent, `.Quiet`
has no idle fill, `.Tab` provides a selection treatment, and `.Danger` marks
destructive actions. Recipes define
their semantic colors and state transforms; selected, hovered, pressed, then
disabled transforms apply in that order. Focus remains a separate outline.

For a product-specific visual control, keep the existing Button as the
interaction owner and describe its retained pieces as ordinary children:

```odin
owner, activated := alicorn.button_begin(
	&ui,
	"Fix editor layout",
	key="commit-row",
	style=alicorn.layout_style(.Row, height=32),
	presentation=.Custom,
)
label_id := alicorn.text(&ui, "4f19c2a  Fix editor layout", key="label")
_ = alicorn.visual_part_attach(
	&ui,
	label_id,
	owner,
	alicorn.visual_part_extension_id("app.history", "commit.subject"),
)
alicorn.button_end(&ui)
if activated { app.selected_commit = commit.id }
```

`button_begin` / `button_end` preserve Button focus and activation. Use
`presentation=.Surface` with a [look](reference.md#looks-of-your-own) when only the
content is yours: Alicorn then paints the background, selection and focus. With
`presentation=.Custom`, the label remains the accessible name but Alicorn omits
all Button-owned paint and label measurement. The component supplies its own
visible focus cue; visual parts tagged `.Owner_Focus_Visible` track keyboard
focus without rebuilding the description. Visual-part identity adds
inspectable owner/state metadata; ordinary retained layout still controls
ordering, bounds, and clipping. Use visual parts to describe presentation, not
to create another interaction system.
See [Visual parts](reference.md#visual-parts)
for attachment validation, core roles, namespaced identities, and owner-state
visibility policies.

For document-style tabs, use the composite `tab_bar` contract rather than
assembling a tab button beside a separate close button. Each item has a stable
`UI_Key`; the application still owns the selected item, document lifecycle,
and item order. See the [Tab Bar reference](reference.md#tab-bars) for sizing,
close policies, navigation semantics, and drag/drop behavior. The `.Tab`
button variant remains appropriate for a standalone selectable button.

The Tab Bar reports selection and close requests by item index. Apply those
requests to application state and describe the updated items on the next build:

```odin
result := alicorn.tab_bar(
	&ui,
	"document-tabs",
	items,
	options,
	style,
)
if result.action == .Select {
	app.active_tab_key = items[result.item_index].key
} else if result.action == .Close {
	request_close(items[result.item_index].key)
}
```

`items` supplies each tab's selected, closable, and dirty state. Use
`tab_bar_navigate(item_count, selected_index, navigation)` from the
application's command handling to share the component's
Next/Previous/index/Last navigation semantics. It returns `(index, found)`;
apply `index` only when `found` is true. Choose Ctrl/Cmd bindings in the
application rather than assuming the runtime installs them. The Control Gallery
Collections section implements close and dirty handling in
[`gallery_document_tabs`](../examples/08_control_gallery/collections.odin); the
[tab recipe](recipes.md#tabs-with-close-and-dirty-state) is the condensed form.

For reordering, consume the existing drag/drop events and update the
application-owned order. The
[drag-reorder recipe](recipes.md#drag-to-reorder-a-list) matches the gallery's
`gallery_reorder_list` and `gallery_drag` implementation. `Semantic_ID` is also used by Alicorn's backend-neutral
semantic model; it is not a native screen-reader accessibility interface.

## Draw something of your own

Start with `ui.canvas`. Describe the drawing where you describe controls, from the
data you have now. There is nothing to invalidate, cache or resize:

```odin
level_meter :: proc(ctx: ^ui.UI, levels: []f32, color: ui.Color) {
	if c := ui.canvas(ctx, "levels", height=80); c.open {
		ui.canvas_inset_push(&c, 4, 4)
		for level, i in levels {
			x := (f32(i)+0.5)/f32(len(levels))
			ui.line(&c, {x, 1}, {x, 1-level}, color, 3)
		}
		ui.canvas_inset_pop(&c)
	}
}
```

Positions run from 0 to 1 across the canvas, y downward; thickness is in logical
units. Say what the shape is and leave how it is drawn to Alicorn: lines, circles,
`ui.ring` and `ui.arc` are smooth at every size and display scale, and level or upright
lines are sharp. Do not build a circle from lines or round positions yourself.

Three habits keep it simple:

- Use `ui.canvas_waveform` for audio, at any file length. It picks what the width can
  show.
- Put what moves on its own canvas over what does not, in one `grid` cell. A playhead
  then leaves a large waveform alone, and a selection leaves the points under it.
- Say what can be pointed at with `ui.canvas_target`, where you draw it. Alicorn finds
  what is under the pointer and handles drags, arrow keys and screen readers. A canvas
  without [targets](reference.md#canvas-targets) takes no input and says nothing, so
  pair it with the control that owns the interaction, such as a slider.

Use `ui.geometry_surface` when data changes without a description, such as a meter fed
by an audio thread. `ui.canvas` is experimental; see its
[limits](reference.md#described-drawing-experimental) and the
[equalizer](../examples/23_equalizer/README.md).

## Place labels at surface-local coordinates

Rulers, meters, timelines, and similar visualizations often need labels at
domain positions rather than in a row of fixed-width cells. `ui.positioned_text`
places an ordinary text node at explicit logical coordinates owned by its
parent's content box:

```odin
time_to_pixel :: proc(time, start, duration, width: f32) -> f32 {
	return (time-start)/duration*width
}

if ui.column(ctx, key="ruler", width=900, height=44, clip=true) {
	ticks = alicorn.gpu_geometry_surface(ctx, "ruler-ticks",
		ui.layout_style(width=-1, height=44), dpi_scale)
	for second in 0 ..= 60 {
		x := time_to_pixel(f32(second), 0, 60, 900)
		ui.positioned_text(ctx, fmt.tprintf("%ds", second), x, 8,
			key=u64(second), size=11)
	}
}
```

The same transform drives the retained tick geometry and the labels, so there
is no spacer cell or separate label-row layout to keep in sync. Choose
`horizontal = .Center` or `.End` when the coordinate denotes a tick rather than
a leading edge; `vertical = .Baseline` aligns text on its shaped baseline.
`width`, `height`, and `max_width` are optional hard constraints, and
`clip = true` clips to the owner's rectangle.

Positioned labels are ordinary retained Text nodes. Their shaping is retained
across moves, and a label edit does not rebuild a retained geometry surface.
They are decorative by default and are not hit-testable, so they do not steal
pointer gestures or enter tab order. Pass `decorative = false` when a label is
meaningful standalone information that should appear as `Static_Text`.

A positioned child does not size a fit-content owner. Give the owner a definite
height (as above) instead of relying on its labels. `alicorn.position_child`
exposes the same placement seam for non-text children, and the lower-level
runtime API remains the place to combine it with custom-surface geometry
updates. The Control Gallery's Layout section has a runnable ruler; see the
[positioned-label recipe](recipes.md#split-panes-grid-and-positioned-labels).

## Typed sizing prototype

For declarations that should stay independent of the legacy float sentinels, `ui.sizing` builds a typed value and `ui.sizing_layout` lowers it to the same `Layout_Style` fields. This normalization adds no retained node fields or layout pass:

```odin
form_sizing := ui.sizing(
    width=ui.logical(360),
    height=ui.fit_content(),
    min_width=ui.logical(280),
    max_width=ui.logical(520),
    grow=ui.expand(1),
)
form_style, valid := ui.sizing_layout(.Column, form_sizing, padding=24, gap=14)
if valid && ui.layout(ctx, form_style, label="Form") {
    // children
}
```

`ui.logical` accepts a finite nonnegative logical extent. `fit_content` maps to the existing fit-content sentinel for width or height; the supported container and parent-constraint rules are described in the [layout guide](layout.md#size-a-container-to-its-contents). `expand` maps to the existing weighted main-axis grow value. Min/max slots accept fixed extents only. Invalid bounds, nonfinite values, or conflicting values in the base `Layout_Style` return `valid=false`; they are not silently normalized. Aspect ratios remain deferred.

Standard controls also have theme-provided preferred and minimum target heights. They apply when height is omitted; measured text and vertical content padding can increase the result. A deliberate `height=` still overrides the theme target; `min_height=` can enforce a stricter application minimum, and `max_height=` can cap the implicit theme target. See [theme control metrics](themes.md#control-metrics).

### Percentage-width prototype

The opt-in `ui.layout_sized` scope currently supports percentage width only:

```odin
if ui.layout_sized(ctx,
    ui.layout_style(.Column, height=48),
    ui.sizing(width=ui.percent(0.75)),
    key="reference-card",
) {
    // children
}
```

`ui.percent(1)` means 100%. Resolution uses the current description's parent input: the host-assigned Root viewport, the viewport-sized modal overlay, or a fixed, non-growing, non-compressible parent width. The reference is the parent's inner width after padding; sibling gaps remain the existing allocator's responsibility. A maximum width by itself, content-sized parent, growing parent, or compressible parent is not definite and produces a source-located diagnostic. The resolved width is lowered into the existing `Layout_Style` before retention, so changing it preserves `Node_ID` and uses ordinary min/max, overflow, layout hashing, and measurement behavior. A viewport or definite-parent change is reflected on the next application description or retained layout pass; prior-frame bounds are not used. Percentage height, aspect ratio, and other allocated-parent cases remain unsupported.

Percentage relationships may nest. A percentage child resolves to a definite width, so its own percentage descendants use that resolved inner width. Retained updates resolve outer relationships before inner ones, so a cached region or a retained-only resize does not leave a nested child on the previous frame's basis.

Paint-bearing panels accept the same declaration without adding a wrapper node:

```odin
if ui.panel(ctx,
    sizing=ui.sizing(width=ui.percent(1), max_width=ui.logical(520)),
    padding=24,
    gap=12,
) {
    // children
}
```

Percentages are preferred extents, not proportional shares. In a 400-unit row, two `ui.percent(0.5)` children each request 200 units:

```odin
if ui.row(ctx, width=400, gap=16) {
    if ui.layout_sized(ctx, ui.layout_style(.Column, height=24),
        ui.sizing(width=ui.percent(0.5)), key="first-half") {
        ui.text(ctx, "First")
    }
    if ui.layout_sized(ctx, ui.layout_style(.Column, height=24),
        ui.sizing(width=ui.percent(0.5)), key="second-half") {
        ui.text(ctx, "Second")
    }
}
```

Their total preferred width is 416 units, so they overflow the row by 16 units when compression is unavailable. The percentages are not renormalized to 48% each. The ordinary allocator and its min/max and compression rules determine the final geometry.

## Grow only when the app needs it

Start with the root description. Add more specialized mechanisms for a real
need:

- `ui.virtual_list` for a large, fixed-height collection, or the lower-level
  `virtual_list_begin/end` for additional scroll configuration;
- `region_begin/end` with an application-owned revision when an unchanged
  subtree is expensive to describe;
- `split_begin/end` for retained, draggable panes;
- `text_field` and the host text-change callback for editable text. Text
  fields also own normal mouse selection: click-drag selects graphemes,
  double-click selects a word, triple-click selects a logical line, and
  Shift-click extends the current selection;
- `Text_Field_Buffer` and `text_field_controlled` when an app-owned form or
  search string should adopt committed input through one explicit allocator
  contract. The host never retains the application's buffer pointer;
- a custom GPU surface for a bounded, high-frequency visualization;
- `host.Application` or `Hosted_Runtime_Config` when you own the window or the
  loop. Both start with `interaction_update_policy` and `wake_update_policy` set
  to `.Explicit`, so nothing is described until your code calls
  `invalidate_root`. Set `.Correct_After_Interaction` and `.Invalidate_Root` to
  get the behavior of `ui.run`.

A region needs its revision advanced in every case. During development, the
[stale description check](application-mutation-diagnostics.md#stale-description-check)
finds a region or callback you forgot.

For aligned label/value layouts, use the small retained Grid rather than
nesting Rows to reproduce the same columns:

```odin
columns := [2]alicorn.Grid_Track{alicorn.grid_fixed(88), alicorn.grid_fraction(1)}
rows := [3]alicorn.Grid_Track{alicorn.grid_auto(), alicorn.grid_auto(), alicorn.grid_auto()}
alicorn.grid_begin(&ui, "commit-details", columns[:], rows[:],
	style=alicorn.layout_style(width=480, height=120), gap_x=8, gap_y=4)
author_label := alicorn.text(&ui, "Author")
_ = alicorn.grid_cell(&ui, author_label, 0, 0)
author_value := alicorn.text(&ui, commit.author)
_ = alicorn.grid_cell(&ui, author_value, 0, 1)
// Emit and place each remaining label/value pair in its own row.
alicorn.grid_end(&ui)
```

Every Grid child has an explicit cell. The supported track and span behavior,
and the fixed width-before-height solve order, are described in the
[layout reference](reference.md#shared-track-grid).
For fixed parent-assigned Grid bounds whose cell content may reflow locally,
pass `layout_boundary=true` to contain both axes, or `layout_boundary_axes`
to contain only stable dimensions. FIT_CONTENT dimensions always propagate
to the Grid's parent.

These APIs do not replace application state. In particular, Alicorn does not
infer that a region changed: increment its revision when its logical content
changes. A change inside a nested region must also invalidate each enclosing
region (see the [reference](reference.md#frame-and-invalidation)). Observing
reads to do this automatically was prototyped and measured and is not
provided: it removed no description work, moved the same stale-output mistakes
to a different line, and cost far more metadata per live row than a revision
([#191](research/issue-191-192-observed-regions.md)). For a selection in a long
list, advance the revisions of the previously and newly selected rows only; see
[Selection without waking every row](recipes.md#selection-without-waking-every-row).
See the [reference](reference.md) for the relevant APIs and details.

For a transient modal surface such as a command picker, describe the normal
workspace first, close its root, then add `modal_overlay_begin/end` as a second
top-level root. It paints above the workspace and confines pointer, wheel, and
tab-focus handling until omitted from a later description. The application owns
dismissal. Alicorn focuses the control marked with `ui.initial_focus` (or the
first one) and returns focus to the opener on close. The overlay fills the
viewport, but its child panels follow normal layout rules: generic containers do
not size themselves to their descendants, so give transient panels an explicit
or application-computed height. See the API
[reference](reference.md#transient-modal-surfaces) and the [modal
recipe](recipes.md#a-modal-with-focus-restoration).

Attach delayed help to a just-described control with `tooltip(&ui, text)`. The
native host waits for the hover deadline; the popup remains pointer-transparent
and does not change focus. See the
[tooltip reference](reference.md#tooltips) for dismissal and placement behavior.

Let a file be dragged from the control that stands for it with
`ui.drag_file(ctx, path)`, in the same place as a tooltip. Dragging needs a pointer, so
put a Copy command beside it, in the row's menu or as a shortcut. See
[dragging files out](reference.md#dragging-files-out).

For a single-level context menu, handle secondary-click (or the host's
Shift+F10 `Application_Key.Context_Menu`) in the application and open it with
`context_menu_open`. Keep the semantic context target in application state.
After describing the ordinary root, add the menu with
`context_menu_begin/item/separator/end`; dispatch the `Action_ID` returned by
`context_menu_end` through the app's existing command handler. The popup owns
navigation, placement, outside-click dismissal, and focus restoration. See the
[context-menu reference](reference.md#context-menus) and the
[tooltip/context-menu recipe](recipes.md#tooltip-and-single-level-context-menu).

## When something looks wrong

A hard authoring error (for example a repeated widget identity) is printed to
standard error by the host in debug builds without any flag; see
[Give repeated data stable identity](#give-repeated-data-stable-identity).

Launch a native app with `--inspector` and press `F9` for the built-in visual
inspector, or use `--inspector-open` to show it at startup. Its tree, focus,
work, and causality tabs read retained runtime truth; Pick selects an app node
without activating it. While the inspector is open, clicks and scrolling
outside its panel still reach the app. The app keeps keyboard and IME input
until you click inside the inspector; clicking the app returns that input to
it, except that Pick temporarily intercepts app clicks for selection. Close
returns input to the application's existing focus. The native host also has
diagnostic captures; see
[Development](development.md#native-diagnostics). For the design boundaries,
see [Architecture](architecture.md).
