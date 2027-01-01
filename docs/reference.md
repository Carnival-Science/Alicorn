# API reference

For supported API tiers, compatibility policy, and migration guidance, see
[API compatibility](api-compatibility.md).

This is a map of Alicorn's public programming surface. The compiler's package
definitions in [`runtime/runtime.odin`](../runtime/runtime.odin) are the source
of truth for exact parameter types and defaults.

## Small native applications

Import `alicorn:ui` for the short path. `ui.run` owns the routine single-window
host and frame lifecycle; render receives typed, app-owned state and the same
`UI` description context used by the lower-level runtime:

```odin
import "core:fmt"
import ui "alicorn:ui"

App :: struct { count: int }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, "Hello, Alicorn", size=24)
		ui.text(ctx, fmt.tprintf("Count: %d", app.count))
		if ui.button(ctx, "Increment") { app.count += 1 }
	}
}

main :: proc() {
	app := App{}
	ui.run(&app, render, title="Alicorn", width=720, height=480)
}
```

An application that needs more than `render` declares a `ui.Program(App)` and
passes that instead. See [Programs](#programs).

`ui.row`, `ui.column`, `ui.panel`, and `ui.layout` are lexical scopes. Use each directly in
an `if` condition so Odin closes the scope at the end of that block. Describe
their children in that same block: wrapping the opening call in a procedure or
describing children after the block leaves them as siblings in the parent, and
a padded fit-content scope then measures only its padding. A procedure that owns
its container uses the explicit form instead (see
[Explicit composition scopes](#explicit-composition-scopes)). Stable keys are
optional for one-off controls and should be supplied for repeated items that
can reorder. `ui.run` selects the native host's bounded corrective
description policy for consumed UI actions; render may run again after an
interaction, so keep unrelated side effects out of the description.

Rows, columns, and panels accept a diagnostic `label`, defaulting to their
helper name. `ui.layout(ctx, style, key=..., label="layout")` scopes an exact
`ui.Layout_Style` on one plain `.Container`; it adds no paint, node-kind
choice, hierarchy, sizing defaults, or style normalization. All scoped helpers
close on ordinary block exit, `return`, `break`, and `continue`, and preserve
the caller's source location.

### Explicit composition scopes

`ui.row_begin`, `ui.column_begin` and `ui.panel_begin` are the procedure-owned
counterparts of `ui.row`, `ui.column` and `ui.panel`. They take exactly the same
arguments, open the same node with the same defaults, caller-location identity,
style and diagnostics (the lexical helpers call the same implementation), and
return `(scope: ui.Scope, ok: bool)`. Close with `ui.row_end(ctx, scope)`,
`ui.column_end(ctx, scope)` or `ui.panel_end(ctx, scope)`, normally through
`defer`.

| Name | Contract |
| --- | --- |
| `ui.Scope` | A value: `node` (the retained container, usable as a motion owner), `kind`, and the stack position its end verifies. Belongs to the Runtime and description that created it; do not store it or share it between contexts. |
| `ui.scope_is_open(scope)` | True when a begin opened a scope. |
| `ui.current_container(ctx)` | The innermost open container of the description in progress, or zero. The read-only way to reach the node a lexical helper just opened, for `ui.motion` or `ui.motion_continuity`. |
| `*_end` on a zero `Scope` | No-op. A failed begin (repeated identity, invalid sizing) already reported its hard error. |
| `*_end` on a scope that is not the innermost open container, is already closed, has an unclosed inner container or `key_scope`, outlived its description, was begun in an earlier description (even if the same keyed container is open again), or belongs to another Runtime | Hard authoring error naming the call and the stack depth; closes nothing. |
| `*_end` with the wrong helper | Hard authoring error; closes nothing, so the matching end still finds the scope. |
| A begin never ended | Reported once at `end_frame` (`unbalanced container or identity scope`); the stacks are repaired for the next description. |

The explicit form adds no allocation or retained state: a `Scope` is a small
value (node, kind and two stack depths), and the checks read two stack lengths.
`interaction_scope` and `key_scope` keep their own begin/end forms. A
custom-role surface can use `alicorn.surface_begin` with `ui.surface_end`.

### Composition beyond rows and columns

Each of these is the `ui.*` form of a runtime description call, so an
application does not have to drop to `alicorn:runtime` to build an application
frame. The `_begin`/`_end` pairs follow the same `ui.Scope` rules as the table
above.

| Need | Lexical form | Explicit form |
| --- | --- | --- |
| A container with an exact `Layout_Style` and no added padding or gap, unpainted or one flat `color` | `ui.layout` | `ui.layout_begin` / `ui.layout_end` |
| A painted surface: theme role, `fill`, material, shape, stroke, height | `ui.surface` | `ui.surface_begin` / `ui.surface_end` |
| Content that follows a scroll offset (gutters, sticky lanes, canvases) | `ui.scroll_content` | `ui.scroll_content_begin` / `ui.scroll_content_end` |
| A scroll region with its own content | | `ui.scroll_region_begin` / `ui.scroll_region_end` |
| A virtual list with a style, or variable item heights | `ui.virtual_list` | `ui.virtual_list_begin`, `ui.virtual_list_variable_begin` / `ui.virtual_list_end` |
| A resizable split | `ui.split_first`, `ui.split_second` | `ui.split_begin` / `ui.split_end`, `ui.split_first_begin` / `_end`, `ui.split_second_begin` / `_end`, `ui.split_divider` |
| A modal overlay | | `ui.modal_begin` / `ui.modal_end`, `ui.initial_focus` |
| A context menu | | `ui.context_menu_begin`, `_item`, `_separator`, `_end` |
| A button with its own children | | `ui.button_begin` / `ui.button_end` |
| Shared-track grid | | `ui.grid_begin`, `ui.grid_cell`, `ui.grid_end` |
| Constraint-driven alternatives | | `ui.adaptive_begin` / `_end`, `ui.adaptive_alternative_begin` / `_end` |
| A scoped style environment | | `ui.style_begin` / `ui.style_end` |

`ui.scroll_content` sizes itself as a Row or Column container does, so it
accepts `LAYOUT_SIZE_FIT_CONTENT` and it gives an auto-height scroll region its
extent. The region does not move it: pass the offset it should follow, such as
`offset_y=region.offset_y`. When nothing needs the offset, use a plain
`ui.column`, which the region scrolls itself. A list that describes only its
visible rows has no full height to measure, so give its region an explicit
`content_height`. One difference from a container: a width left unspecified is
never derived from the children, even inside a content-width owner, so state
`width=LAYOUT_SIZE_FIT_CONTENT` for that.

`ui.tooltip`, `ui.select`, `ui.tab_bar`, `ui.image`, `ui.gpu_surface`,
`ui.text_paint_spans`, `ui.text_style_spans`, `ui.visual_row_background`,
`ui.drag_source`, `ui.drop_target` and `ui.drag_file` are the matching single calls.

A boolean control such as `ui.button` or `ui.icon_button` does not return its
node. `ui.last_node(ctx)` returns the node described last under the current
parent, which is what focus requests, chrome regions and visual parts need.
`ui.semantic_describe` sets the role, name, description, value, states and
actions of the node described last (pass `id` for a stable semantic identity),
and `ui.semantic_bind` binds an entity to an explicit node.
`ui.scratch_allocator(ctx)` owns values that only have to live until the
description ends.

Modal overlays and context menus are described outside the ordinary root, in
`render_overlays`. They take the application's theme from the one outermost
style scope on the root (or on its only child), so that pass needs no
`ui.style_begin` of its own, and cannot open one outside a container.

### Public read seams

These value or boolean queries replace reads of `Runtime` fields. None exposes a
pending array, node map, the mutable style environment or the text engine.

| Query | Returns |
| --- | --- |
| `alicorn.description_is_open(rt)` | Whether an application description is in progress. |
| `alicorn.description_requested(rt)` | Whether another description is queued (the root was invalidated). Idle assertions use it. |
| `alicorn.accessibility_preferences(rt)` / `ui.accessibility_preferences(ctx)` | The accessibility appearance preferences resolved for the current scope, as a value. |
| `alicorn.system_color_scheme(rt)` / `ui.system_color_scheme(ctx)` | `.Light`, `.Dark`, or `.Unknown` when the host cannot report it. Use it to choose a theme. |
| `alicorn.style_environment_snapshot(rt)` | A copy of the style environment in effect, for `style_environment_push` into an overlay described outside the scope. |
| `alicorn.style_active_theme(rt)` | The theme in effect, with an unset theme resolved to the default. |
| `alicorn.modal_overlay_pending(rt, except)` | Whether a modal overlay other than `except` was already described in this description; `modal_overlay_root` answers for the retained tree. |
| `alicorn.frame_stats_snapshot(rt)`, `alicorn.viewport_bounds(rt)`, `alicorn.paint_display_list(rt)`, `alicorn.node_info(rt, id)` | Existing snapshots for work counters, viewport, last completed paint and per-node geometry. |
| `alicorn.node_presentation(rt, id)` | For traces and inspectors: the node's label, text, parent, bounds and clip, typography, style environment, spans, shaped-text summary, color, interaction state, `paint_hash` and `text_cut` (`.Ellipsized`, `.Width`, `.Height`: how the node's own box cuts off its text or label; empty when it fits). Strings and slices borrow runtime storage until the next mutation. |
| `alicorn.retained_node_order(rt)` | The retained node ids in tree order, parents first. Borrowed; fails while a description is open, as `paint_display_list` does. |
| `alicorn.node_is_within(rt, id, ancestor)` | Whether `id` is `ancestor` or a descendant of it. |

| Helper | Additional options |
| --- | --- |
| `ui.text` | `style: Layout_Style`, `font: Font_Role`, `text_style: Text_Style`, `decorative: bool`. Informational text is semantic by default; `decorative=true` opts it out. A positive `size` overrides only `text_style.font_size`; otherwise the supplied typography is preserved. |
| `ui.button` | `style: Layout_Style`, `state: Button_State`, `text_style: Text_Style`, `content_style: Button_Content_Style`, `variant: Button_Variant`, `look: Button_Look`. Nonnegative `width`, `height`, and `grow` override those style fields; their `-1` defaults leave the style unchanged. |
| `ui.text_field` | Draws a visible label and a controlled `ui.Text_Buffer`; the semantic field retains its name, current value, selection, and edit actions. |
| `ui.checkbox` | Takes `^bool` and adopts only a real activation into application state. |
| `ui.slider_f32` | Takes `^f32` plus `minimum`, `maximum`, and optional `step`; adopts only user-produced values, not initial range normalization. |
| `ui.icon`, `ui.icon_button` | Font-independent icon and named icon button helpers. |
| `ui.positioned_text` | Places one Text label at explicit owner-local `x`, `y` coordinates with `horizontal`, `vertical`, `width_mode`, `width`, `height`, `max_width`, `clip`, and `opacity`. Decorative by default; pass `decorative=false` for a Static_Text entity. See [Positioned labels](#positioned-labels). |

Create persistent edit storage with `ui.text_buffer(initial)` and release it
with `ui.text_buffer_destroy`. A zero `Text_Buffer` is not an empty one: passing
it to a field is a hard authoring error. The buffer owns its text through an allocator
that must outlive it; a normal Odin `context.allocator` is suitable for a
buffer whose lifetime is the application. For repeated data or widgets that
move, supply stable explicit keys. Static one-off controls use their forwarded
application call site as identity and need no key.

Common layout, text, and button style types are re-exported by `alicorn:ui`;
`ui.layout_style` keeps explicit sizing available without importing the lower
level package. Existing button positional arguments, including `key` and
`loc`, retain their positions; use named arguments for the added options.
Arguments are borrowed as described in [How long arguments must
live](#how-long-arguments-must-live), and buttons retain their existing one-shot
activation behavior.

#### How long arguments must live

Alicorn reads text, labels, keys, tooltips and accessibility strings when the
description ends. They must live until then, with one exception: **once a control
has returned input, Alicorn no longer reads any string it was given in that
description**, before or after the control. A handler can free them.

| Argument | Must live until |
| --- | --- |
| Text, labels, string keys, tooltips, semantic labels, descriptions and values | The description ends, or a control returns input |
| Text and style spans, grid tracks, select options | The call returns; Alicorn copies them |
| `Text_Buffer` pointer | The call returns; pass it again in the next description |
| State passed to `interaction_scope` | The scope is no longer described, or the Runtime is destroyed |
| State passed to `ui.after_frame` | The callback has run |
| Trace, invalidation and diagnostic reasons; notice text | The call returns; Alicorn copies them |

This covers what Alicorn reads. Your own code still must not read what it freed:
an `item` copied before the delete holds a dangling title after it, and a saved
count, index, pointer or slice of the list is out of date. If the remainder of
your procedure would use them, [return](guide.md#delete-what-you-are-describing).
A helper that deleted something tells its caller, for example with a `bool`.

Returning does not undo what the handler did. What it skipped keeps its scroll
position, focus and caret, because that description [is
discarded](architecture.md#a-description-that-delivered-input-is-discarded). With
`explicit_interaction_updates` it is not, so an early return there loses them:
[put the change off](guide.md#replace-a-whole-model) instead.

`Frame_Stats.described_strings_copied` and `described_string_bytes_copied` count
the copies. They do not change in a description without input.

The convenience package includes `key_scope`, `text`, `text_field`, `checkbox`, `slider_f32`,
`icon`, `icon_button`, `button`, `row`, `column`, `panel`, `layout`, `box`,
`virtual_list`, `border`, basic colors, `rgb`, invalidation, and worker wakes. It writes ordinary
retained nodes and surface paint through the same Runtime; it does not add an
application state store or a second tree. `ui.run` supports typed worker
lifecycle callbacks; use `host.Run` for additional native events, services and
runtime/font initialization. Both paths can call the lower-level runtime API
with the same `UI`.

See [Getting Started](getting-started.md) for the first window and the
[application guide](guide.md) for sizing defaults and the progressive path to
identity, virtual collections, regions, async wakes, surfaces, and diagnostics.

### Positioned labels

`ui.positioned_text` authors an ordinary `.Text` node whose placement is
explicit instead of consuming flow space. Coordinates are logical units
relative to the owner's content box (its bounds inset by padding), so a
zero-padded visualization owner shares one origin between a full-bleed custom
surface's retained geometry and its labels:

```odin
if ui.column(ctx, key="ruler", width=900, height=44, clip=true) {
	ticks = alicorn.gpu_geometry_surface(ctx, "ruler-ticks",
		ui.layout_style(width=-1, height=44), dpi_scale)
	for second in 0 ..= 60 {
		// The application owns this one time-to-pixel transform and applies it
		// to both retained ticks and their labels.
		x := f32(second)/60*900
		ui.positioned_text(ctx, fmt.tprintf("%ds", second), x, 8,
			key=u64(second), size=11)
	}
}
```

Placement options are independent of text shaping:

- `horizontal` is `.Start`, `.Center`, or `.End`; it decides whether `x` is
  the label's leading edge, center, or trailing edge.
- `width_mode` is `.Authored` by default. `.Fill_Available` fills from the
  placement's `x` offset to the trailing edge of the owner's content box;
  use `.Start` horizontal alignment with this mode. It supplies the measured
  width instead of the child's authored width; child min/max width still
  applies, and the mode is included in retained layout invalidation.
- `vertical` is `.Top`, `.Middle`, `.Bottom`, or `.Baseline`. `.Baseline` uses
  the shaped text baseline; a child with no retained baseline product falls
  back to its bottom edge, matching Row baseline alignment for non-text
  visuals.
- `width` and `height` are hard boxes; omitting them measures the child.
  `max_width` bounds wrapping or ellipsis. A supplied width is a measurement
  input for that child only.
- `clip=true` intersects the label with its owner's rectangle; `false`
  inherits the owner's effective clip exactly like a flow child.
- `opacity` scales every paint command the label emits.

Positioned children are ordinary retained nodes: they reuse text shaping,
`Paint_Command`, clipping, and the semantic model. Text labels are not
hit-testable unless they are an explicit text-input target, so decorative
labels never intercept pointer gestures and never enter tab order.
`decorative=false` exports the same `Static_Text` entity as `ui.text`.

A positioned child does not contribute to a fit-content owner's measured size.
Give such an owner a definite width or height (or keep ordinary flow content in
it); otherwise the owner measures its padding and flow content only.

The lower-level runtime seam is `alicorn.position_child(ui, id,
`alicorn.positioned(x, y, width_mode=.Fill_Available))`, which can position
any already-described direct child, not just text. This is useful for
owner-relative decoration such as a full-width highlight; the default
`.Authored` mode keeps existing intrinsic sizing. `.Grid`, `.Split`, adaptive
owners, and context menus keep their specialized layout policy and do not
honor placement.

### Programs

`ui.Program(T)` is everything an application tells a host, apart from its state
and window options. One value drives `ui.run`, `ui/webgpu.run`, the browser
`run`, `ui.open_window` and `testui.open`:

```odin
program := ui.Program(App){
	render          = render,
	render_overlays = overlays,
	on_start        = start,
	on_wake         = receive,
	on_stop         = stop,
}

main :: proc() {
	app: App
	ui.run(&app, program, title="Async List")
}
```

`render` is required. The zero value of every other field is the ordinary
behavior. Every callback borrows the same `^App` passed to `run`, runs on the
application thread, and receives a `ui.Application_Context` naming the window it
belongs to. A context is borrowed for that call: do not retain it or pass it to a
worker. [Host services](#host-services) are reached through it.

| Field | Signature | Responsibility |
| --- | --- | --- |
| `render` | `proc(app: ^App, ctx: ^ui.UI)` | Describe the window. |
| `render_overlays` | `proc(app: ^App, ctx: ^ui.UI)` | Describe dialogs and popups. They follow the whole main description. |
| `on_initialize` | `proc(app: ^App, window: ui.Application_Context)` | Register themes, fonts and resources before the first description. |
| `on_start` | `proc(app: ^App, window: ui.Application_Context)` | Start app-owned producers. `ui.waker(window)` returns the borrowed thread-safe waker. Runs before the first description. |
| `on_wake` | `proc(app: ^App, window: ui.Application_Context)` | Adopt every synchronized result that is ready and drain queued accessibility actions. One call can serve both. |
| `on_stop` | `proc(app: ^App)` | Stop and join every producer before returning; release app-owned components here, exactly once. |
| `on_open_failed` | `proc(app: ^App)` | A secondary window that was accepted never started. |
| `explicit_wake_updates` | `bool` | By default the root is described once after `on_wake`, `on_scheduled_wake` or `on_dialog` returns, and after `on_close_requested` returns `.Defer`. Set this to describe only when a callback calls `ui.invalidate`. |
| `explicit_interaction_updates` | `bool` | By default a description that consumed a widget activation or controlled-value change is described once more. Set this to opt out. |

Wakes delivered before the next description share it, each window keeps at most
one wake queued, and an invalidation already pending is never overridden.
`on_tick`, `on_drag`, `on_scroll` and pointer movement never request a
description by themselves. Debug builds report a [wake loop](#wake-loop-report)
once.

`ui.wake(waker)` forwards to the existing host event request. The application
supplies result storage and synchronization; a waker does not publish bytes,
transfer ownership, or itself invalidate: the description request comes from the
host after the delivered `on_wake` callback returns, unless the program sets
`explicit_wake_updates` (a `Frame_Stats` pair, `application_wake_callbacks` and
`wake_root_invalidations`, counts callbacks and policy invalidations).
`host.Application` and `Hosted_Runtime_Config`, for embedders, keep their
`wake_update_policy` field, whose zero value is `.Explicit`. The host preserves
async causal tracing around `on_wake`. `ui.invalidate` accepts either an
`Application_Context` or `^ui.UI`.

The borrowed waker remains valid through `on_stop`, then the host retires its
backing state; a `ui.wake` on a waker from `on_start` after `on_stop` has
returned is an inert no-op for the hosted runners (the browser `ui.run` and
`ui/webgpu.run`). All producer calls must finish before `on_stop` returns. Hooks
default to `nil`, preserving existing simple apps without polling or synthetic
callbacks. The bridge uses `host.Application` and the existing native loop.
An optional `smoke=true` uses the host's bounded smoke mode for example tests.
The run succeeds after one presented frame with no GPU work in flight and fails
after 15 seconds, printing the unmet condition. On macOS a window the system
reports as hidden never presents, so the smoke window stays above other windows
and refuses keyboard focus; a run with `--smoke-hold-ms` stays an ordinary
window. A locked or sleeping display, or another application's full-screen
Space, can still hide it.

The input and host-capability fields are optional too. In this table `window`
is a `ui.Application_Context`:

| Field | Signature | Responsibility |
| --- | --- | --- |
| `on_key` | `proc(app, window, key: alicorn.Application_Key) -> bool` | Handle a key before generic behavior. |
| `on_text_change` | `proc(app, window, change: ui.Text_Change)` | Adopt a change to retained text. |
| `on_text_key` | `proc(app, window, owner: Node_ID, event: alicorn.Application_Text_Key_Event) -> bool` | Handle a key in a focused text input. |
| `on_text_input` | `proc(app, window, owner: Node_ID, event: alicorn.Hosted_Text_Input_Event)` | Receive text for an application-owned text-input target. Offsets are UTF-8 bytes. |
| `on_pointer` | `proc(app, window, event: ui.Pointer_Event, target: Node_ID)` | Observe pointer input. |
| `on_drag` | `proc(app, window, event: ui.Drag_Event)` | Adopt application drag state. Call `ui.invalidate` when it changed. |
| `on_scroll_capture` | `proc(app, window, event: ui.Scroll_Event, target: Node_ID) -> bool` | Claim a scroll before retained scrolling. |
| `on_scroll` | `proc(app, window, event: ui.Scroll_Event)` | Receive scrolling no region or capture handler claimed. |
| `on_tick` | `proc(app, window)` | Run after input processing on each active loop turn. |
| `on_scheduled_wake` | `proc(app, window, class: ui.Scheduled_Wake_Class)` | Service a deadline requested with `ui.schedule_after`. |
| `on_file_drop` | `proc(app, window, path: string)` | Receive a dropped file. The path is borrowed. |
| `on_dialog` | `proc(app, window, result: ^alicorn.File_Dialog_Result)` | Adopt one file-dialog completion. Result strings are borrowed. |
| `on_close_requested` | `proc(app, window) -> alicorn.Hosted_Close_Result` | `.Allow` closes; `.Defer` finishes app-owned save or discard work first. |
| `on_after_frame` | `proc(app, window)` | Run after a frame is laid out. |
| `bindings`, `on_command` | `ui.Binding_Table`, `proc(app, window, command: alicorn.Action_ID)` | Opt-in [command bindings](#command-bindings). |
| `menus`, `menu_presentation`, `on_menu_command` | `[]ui.Menu`, `alicorn.Menu_Presentation`, `proc(app, window, command)` | Native menus. |
| `window_decorations`, `window_chrome_height`, `window_chrome_metrics`, `window_chrome_layout`, `window_chrome_appearance` | | Integrated title bar. |

See [03_async_list](../examples/03_async_list/main.odin) for an app-owned Odin
thread, mutex-protected completion, typed adoption and explicit shutdown join.

### Host services

Each takes a `^ui.UI` inside a description or a `ui.Application_Context` inside a
callback. An application stores no service record. A host that does not offer a
service returns `false` or does nothing.

| Procedure | Effect |
| --- | --- |
| `ui.quit` | Finish a deferred close and let the host tear down. |
| `ui.open_window` | Open a secondary window. |
| `ui.close_window`, `ui.set_window_title`, `ui.set_window_always_on_top` | Close or change the open secondary window, from either window. They never act on the primary window; `ui.quit` closes that. |
| `ui.set_primary_window_always_on_top` | Keep the primary window above others, or stop. Returns whether the window is now as asked: `false` leaves it as it was, so show that and not the request. The browser host always returns `false`. |
| `ui.open_file_dialog` | Submit a `ui.UI_File_Dialog_Request`; `on_dialog` receives the result. The browser host has no dialogs. |
| `ui.clipboard_get`, `ui.clipboard_set` | Synchronous text clipboard, where the host has one. |
| `ui.clipboard_read`, `ui.clipboard_write` | Asynchronous clipboard; works in a browser. |
| `ui.drag_file`, `ui.can_drag_files` | Drag files out from a described control, into another application. See [dragging files out](#dragging-files-out). |
| `ui.start_file_drag` | Start an operating-system file drag yourself, from a pointer callback. |
| `ui.schedule_after`, `ui.cancel_scheduled_wake`, `ui.scheduler_stats` | One-shot deadlines delivered to `on_scheduled_wake`. Each class holds one, and a new call replaces it. Call it from a handler or a callback, not on every description: the wake describes again, so the window may never sleep. |
| `ui.rebind_shortcuts` | Re-read `bindings` and menus after the application changed them. |
| `ui.waker` | The thread-safe waker for this window. |
| `ui.runtime_of` | The window's `^ui.Runtime`, for lower-level APIs. |

### Dialogs and custom drawing

`ui.dialog(ctx, label, &open)` is a modal panel with a backdrop, the dialog role,
initial focus, Escape to close and focus restoration. Describe it from
`render_overlays`, directly as an `if` condition; it describes nothing while
`open` is false.

`ui.geometry_surface(ctx, key)` declares a bounded custom-painted area.
`ui.surface_size(window, node)` returns its laid-out size and
`ui.geometry_update(window, node, segments, circles)` replaces its content
without describing. `ui.open_context_menu(window, position, node)` opens a
context menu described for `node`.

#### Described drawing (experimental)

`ui.canvas` draws from the description, like any other control. Alicorn copies the
commands, redraws only when they differ, and reports a stale drawing by its first
differing command. The API may change; see the
[#164 research record](research/issue-164-gpu-canvas.md).

```odin
if c := ui.canvas(ctx, "waveform", height=66); c.open {
	ui.rectangle(&c, {0, 0, 1, 1}, background)
	ui.canvas_inset_push(&c, 8, 5)
	ui.canvas_waveform(&c, peaks, start, span, accent)
	ui.canvas_inset_pop(&c)
}
```

- You describe shapes; Alicorn draws them as faithfully as the screen allows. Edges
  are smooth at every angle and display scale, and there is no quality to choose: no
  antialiasing switch, segment count or tolerance.
- Positions run from 0 to 1 on both axes and are resolved after layout, so a
  resize is right in its first frame and asks for no extra description.
- Line thickness and circle radius are logical units. `ui.canvas_inset_push` adds
  a margin in logical units that holds at every size.
- `ui.line`, `ui.polyline`, `ui.rectangle`, `ui.circle`, `ui.ring`, `ui.arc` and
  `ui.canvas_waveform` paint in the order you call them. `ui.canvas_clip_push` and
  `ui.canvas_transform_push` nest and need a matching pop.
- `ui.polyline` is one stroke. Its pieces meet without a gap or an overlap, sharp
  turns are rounded, and it closes when its last point equals its first.
- `ui.ring(&c, center, radius, color, thickness)` and `ui.arc(&c, center, radius,
  start, sweep, color, thickness)` run along the middle of their thickness. Angles are
  radians, clockwise from the right.
- What is level or upright is sharp: rectangles, clips, bars, and lines and paths that
  only run along the axes are put on whole physical pixels, at least one thick. What
  slopes or curves is put exactly where you say, so it moves smoothly in steps smaller
  than a pixel. For a small round mark that moves, use `ui.circle` and not a rectangle.
- `ui.canvas_waveform` takes min/max pairs and fills one column for each physical
  pixel of the final width, up to 8,192. No pair is skipped, so a single loud sample
  shows at every size. A pair whose ends are equal is one sample; where samples are
  further apart than pixels, a line joins them. Other pairs stay an envelope, because
  what lies between them is not known. The outline of an envelope is smooth and its
  peaks keep their exact height. `style=.Bars` draws separate bars for thumbnails, all
  equally wide and equally far apart, about half a bar. Silence, where both ends are
  zero, has no bar; put a `ui.line` along the middle to show it. Prefer this style to
  one `ui.line` per peak: a line costs about 12 ns every time you describe, even when
  nothing changed.
- One canvas holds `GPU_SURFACE_DRAWING_MAX_VERTICES` (262,144) vertices: about 43,000
  rectangles or circles of up to 7 physical pixels in radius, 6,000 sloping lines, or
  450 rings of 18. What does not fit is not drawn, and the
  description records a hard error with the canvas, its source line, the first dropped
  command and the number dropped. `testui` returns `.Hard_Error` for that turn. A test
  that expects it checks for that status.
- A canvas is inert to the pointer and to assistive technology until you give it
  [targets](#canvas-targets). Otherwise pair it with the control that owns the
  interaction.
- `ui.canvas_gradient_push(&c, from, to, stops)` multiplies the color of what is
  drawn until the matching pop by two to four evenly spaced stops. One call makes a
  two-tone fill, a stroke that changes color, or, with a stop without alpha, a soft
  edge. Up to four nest. `ui.glow(&c, center, radius, color)` is a round light that
  fades to nothing.
- Gradients and glows are decoration. With increased contrast, or reduced
  transparency where they are see-through, the flat colors are drawn, so choose those
  to stand alone. A gradient on a line or curve cuts it in at least
  eight, so it takes more vertices.
- There is no filled polygon. The
  [#247 trial](research/issue-247-canvas-shapes/main.odin) has a ten-line helper.
- How this is drawn, checked and what it costs is in the
  [quality record](research/canvas-rendering-quality.md).
- Direct updates (`ui.geometry_update`) to a canvas are refused. Use
  `ui.geometry_surface` for data that changes without a description, such as a
  meter fed by an audio thread. Alicorn cannot tell when that data is stale.
- Text and images are not drawn on a canvas yet. Overlay ordinary controls.

<a id="canvas-targets"></a>**Targets** make parts of a drawing something to point at,
press and reach by keyboard, without a control for each:

```odin
if c := ui.canvas(ctx, "map", grow=1); c.open {
	state := ui.canvas_targets(&c, {label="Sounds", current=app.current, reach=12})
	for event in ui.canvas_event_next(&c) {
		#partial switch event.kind {
		case .Press, .Current: if event.target != 0 { app.current = event.target }
		case .Activate: play(app, event.target)
		}
	}
	for sound in app.sounds {
		ui.circle(&c, sound.at, 5, HOVER if sound.id == state.hovered else INK)
		ui.canvas_target(&c, sound.id, sound.at, 5, sound.name)
	}
}
```

- Call `ui.canvas_targets` first, then read `ui.canvas_event_next` until there is
  none, then draw. What an event changes is then in the same drawing.
- `id` is your own number for a thing, not 0, and stays the same in whatever order you
  describe it. Hover and a press go by it.
- `ui.canvas_target` is a disc, `ui.canvas_target_area` a rectangle and
  `ui.canvas_target_line` a line. Their places are under the transforms, insets and
  clips that are open, like that of a drawing.
- The nearest target within `reach` is meant. Where several lie under the pointer, it
  is of discs the one with the nearest center, then the one of the highest `layer`,
  then the last described. Target 0 is the ground between them.
- A press keeps the pointer until it is let go. `.Drag` starts after 4 units and says
  where the pointer is (`at`) and where it was pressed (`from`), in logical units from
  the canvas's corner. Escape or a lost pointer is `.Cancel`: put back what you moved.
- `current` is yours, like a selection. The arrow keys propose the nearest target in
  that direction, Home and End the first and last, Page Up and Page Down the one before
  and after, each as `.Current`; Return and Space are `.Activate`. The canvas is one
  Tab stop. Draw something for `state.focused`.
- Assistive technology gets a list with the label, the number of targets, and the
  current one with eight on each side, by name and place. A target that is
  `pointer_only` is left out for it and for the keyboard, so offer what it does in
  another way.
- `tooltips=true` shows the name of the target under the pointer.
- A target can be a file to [drag out](#dragging-files-out). Its press then ends with
  `.Cancel`, so do what a plain press does on `.Release` when `dragged` is false.
- The canvas is described again when another target is pointed at, not for each
  movement. With tens of thousands of targets, put the canvas in a `region` and draw
  what the pointer changes on a second canvas over it, from `ui.canvas_hovered(ctx)`.
  See [what it costs](research/issue-339-canvas-targets.md).

<a id="canvas-area"></a>**An area** selects several targets at once (experimental). Say so
with the targets, and take the event:

```odin
_ = ui.canvas_targets(&c, {label="Sounds", area={shape=.Outline, with_modifier=true}})
for event in ui.canvas_event_next(&c) {
	if event.kind == .Area && event.done {
		inside := ui.canvas_area_targets(&c)
		// event.operation is .Replace, .Add (Shift) or .Remove (Ctrl or Cmd)
	}
}
```

- A press on the ground that moves draws a `.Rectangle` or a free `.Outline`. Alicorn paints it
  over the canvas in the focus colour, or `color`, and describes nothing for its movements. The
  application gets one event when it is finished. Escape takes it back, and gives `.Cancel`.
- `with_modifier` leaves a plain drag to the application, as for a ground that pans, and
  lets an area begin on a target too. A press with a modifier that goes nowhere is a click:
  its `.Press` and `.Release` come together.
- `live` also gives an event, with `done` false, each time other targets are inside.
- A target is inside when its middle is, by where it is seen. The pointer may leave the canvas,
  but what cannot be seen is not selected. Targets for the pointer only are among them.
- What is selected, how it looks, undo, and saying the count once in a
  `ui.semantic_live_region` are the application's.
- An area needs a pointer. Offer another way as well:
  `ui.canvas_targets_within(ctx, canvas, id, distance)` is what lies within a distance
  of a target, for a number that a person can type.
- In `testui`, `drag_through(&h, points, modifiers)` makes the gesture. See
  [what it costs](research/issue-345-canvas-area.md).

<a id="canvas-parts"></a>**Parts** go from one place to another (experimental). Draw what
belongs to one thing between a push and a pop, under your own number for it:

```odin
ui.canvas_part_push(&c, sound.id, sound.at)
ui.circle(&c, sound.at, 5, color)
ui.canvas_target(&c, sound.id, sound.at, 5, sound.name)
ui.canvas_part_pop(&c)
```

- Always draw it where it belongs. When a later description has the part somewhere
  else, Alicorn shows it going there from where it was seen. Nothing is described for
  the frames between, and the drawing is uploaded once. A third place in the middle of
  that goes on from where the part is, as fast as it is.
- The pointer goes by what is seen: a press on a part on its way means that part.
  The keyboard, assistive technology and the stale check go by where parts end.
- A part that is new is at its place, and one that is no longer described is gone.
  `moves=false` puts a part there without a way, as under a hand that pans or a wheel;
  what it still had to go it keeps. Reduced Motion, `ui.motion_cut(ctx)` and another size
  of the canvas put everything in its place at once.
- `ui.canvas_part_between_push(&c, a, b)` lets a line, a gradient or a target line begin
  with one part and end with another; 0 is the ground. Say where both are with
  `ui.canvas_part` first. Such a canvas is built again for each frame of a
  movement, so join a few things on a small canvas over the many, and call
  `ui.canvas_parts_with(&c, below.node)` there. Its parts are then where the canvas below
  shows them.
- `ui.motion_with_part(ctx, node, canvas, part)` keeps an ordinary control, such as a
  name, beside a part. `ui.canvas_part(..., with=mark)` starts a new name where its mark is.
- `ui.canvas_part_push(..., show=ui.canvas_part_reveal(delay, duration, scale, offset))` lets
  a part that is new come in: it fades, grows from `scale` and goes from `offset` to where
  it is described. One that was there before is not shown again. What is `with` a new part,
  and the same part in a canvas over it, comes in along with it.
- `ui.canvas_part_pulse(duration, every, delay, opacity, scale)` begins at that opacity and
  scale and ends unseen at its full size, each `every` milliseconds. Give a pulse without
  `every` when it is over: what has begun is finished in that duration, what waits is not
  seen, and nothing asks for frames any more.
- Times are in milliseconds. Reduced Motion and `ui.motion_cut(ctx)` show what comes in at
  once and no pulse. A canvas is built again for each frame while something in it is shown.
- A clip pushed around a part cuts it where it ends. See the records of
  [#340](research/issue-340-canvas-motion.md) and [#354](research/issue-354-canvas-parts-appear.md).

### Ownership and lifetime by target

`ui.run`'s signature is identical on native and `js_wasm32`; its lifetime is not.

| | Native (`ui.run`, `ui/webgpu.run`) | Browser (`ui.run` on `js_wasm32`) |
| --- | --- | --- |
| Return | After the window closes and `on_stop` has run. | Immediately, before the WebGPU device exists and before `on_initialize`, `on_start` or any frame. |
| `state` pointer | Borrowed until `ui.run` returns; a local is valid. | Borrowed until `on_stop` returns; must be package-level or heap storage. A pointer into `main`'s stack panics with an explanatory message. |
| `defer destroy` after `ui.run` | Runs after `on_stop`. | Runs before the session starts. Do not use. |
| Component destroy | `on_stop`, or after `ui.run` returns, not both. | `on_stop`. |
| `on_stop` runs | Once, when the application loop started. | Once, when the runtime started and the page shuts down (`pagehide` that is not entering the back/forward cache, or `alicorn_browser_shutdown`). Not when startup fails before the runtime exists, and not for a page killed without `pagehide`. |
| Allocator, logger | `context` of the `ui.run` caller. | `context` captured at the `ui.run` call, kept for every callback; its allocator data must outlive `on_stop`. |
| Pending clipboard requests | Completed synchronously. | Completed once, `.Cancelled`, before `on_stop`. A promise that settles later is ignored. |
| Waker after `on_stop` | Retired by the host; do not use. | Cancelled: `ui.wake` is a no-op. |
| Second `ui.run` | After the first returns. | Not in the same page. |

Startup failure in the browser (no adapter, no device, no surface) is reported
through `alicorn_browser_status()` and `alicorn_browser_failure_code()` and the
page status line, after `ui.run` has returned. No application callback runs and
`on_stop` does not. Initialize components that must be released in `on_start`,
not in `main`, and the failed startup leaves nothing to release.

The portable shape, and the reasons, are in the
[guide](guide.md#own-your-state-and-its-lifetime-on-every-target). Evidence and
limits are in the [#305 record](research/issue-305-ui-run-ownership-and-lifetime.md).

### Secondary windows

`ui.open_window(owner, &state, program)` opens a second window described the way
`ui.run` describes the first. `owner` is the requesting window: its `^ui.UI` in a
description, or its `ui.Application_Context` in a callback. A `render` procedure
may be passed in place of a program.

```odin
if !ui.open_window(ctx, note, ui.Program(Note){
	render = note_render, on_stop = note_closed, on_open_failed = note_closed,
}, title="Note", width=640, height=480) {
	free(note) // refused: no callback runs
}
```

| Outcome | What the application gets |
| --- | --- |
| `false` | No window service, or the host refused (one secondary window already exists). No callback runs; `state` is still the caller's. |
| `true`, then the window closes | Its callbacks, ending with `on_stop`. |
| `true`, but the window never started, including a close before the host created it | `on_open_failed` only. |

`on_stop` or `on_open_failed` is the last call made with `state`, so free it
there. Callbacks receive the window's state, and a context for its own Runtime,
never the primary's. Window title, size and `always_on_top` are arguments of
`ui.open_window` (the size defaults to 640 by 480); menus, bindings, chrome,
close policy and update policies come from its program. `ui.close_window`,
`ui.set_window_title` and `ui.set_window_always_on_top` act on that secondary
window, whichever window calls them.

Windows may show the same application state. When application code runs in one
window, the others are described once too, after it:

| In one window | The others |
| --- | --- |
| A control used, a handled key, text input, a command, a file drop, a wake, a timer, a dialog result, a deferred close | Described once |
| `ui.invalidate` or `invalidate_root` from any callback | Described once |
| A window opens or closes (`on_start`, `on_stop`, `on_open_failed`) | Described once |
| Resizing, focus, hover, scrolling, motion, a caret | Not described |
| State changed while describing without using a control | Not described; use `ui.invalidate` with that window's `Application_Context` |

An update for another window is never passed on again, and a window whose
description did not change is not drawn. State stays ordinary Odin data: nothing
is registered or observed. Cost and alternatives are in the
[#317 record](research/issue-317-shared-windows.md).

A browser host has no secondary windows, so the call returns `false`.

### Application command bindings

Applications that need a configurable keymap opt in by passing a borrowed
`alicorn.Binding_Table` and an `on_command` callback to `ui.run`,
`ui/webgpu.run`, or the browser `run`:

```odin
bindings := alicorn.Binding_Table{
    bindings = []alicorn.Command_Binding{
        {
            command = alicorn.Action_ID(9001), // no Alicorn enum case required
            strokes = [][]alicorn.Binding_Key{
                {{key = .S, modifiers = {.Primary}}},
                {{key = .K, modifiers = {.Primary}}, {key = .S, modifiers = {.Primary}}},
            },
            scope = "Global",
            description = "Save project",
        },
    },
    chord_timeout_ns = 800_000_000,
}
ui.run(&app, ui.Program(App){render = render, bindings = bindings, on_command = on_command})
```

**Resolution order.** A key-down first reaches native menu accelerators (the
existing order), then host diagnostics (the reference SDL_GPU host), then the
binding resolver, then the built-in `Application_Key` vocabulary, interaction
scopes, focused controls, and text editing. The resolver is additive: a miss
falls through to the unchanged path, and an empty table creates no resolver
state and arms no wake. `ui.run` without bindings is byte-identical to the
previous behavior.

**One event contract.** Native SDL and headless `testui` input both produce one
`alicorn.Key_Event`: host `scancode` (diagnostic only), host-neutral
`Key_Spec`, normalized `Key_Modifiers` (the native-menu vocabulary, so
`Primary` is Ctrl on Windows/Linux and Command on macOS), repeat, composition
and text-focus context, `produces_text`, a timestamp, and an optional
`application_key` bridge for the legacy enum. `input_modifiers` separately
preserves the physical Shift, Control, Alt, and Super/Command flags supplied by
the host. Do not derive this snapshot from `Key_Modifiers`: browser shortcut
normalization follows the browser's platform, which may differ from the
`js_wasm32` compiler target. `host/sdl3/input` owns native SDL normalization;
the browser host maps `KeyboardEvent.code` and the physical modifier booleans
into the same struct. Unknown logical keys cannot match a binding but still
reach the existing host policy.

**Text and IME precedence.** Bindings are suppressed while a text-input owner
has focus or a character is expected, unless the binding sets `preempt_text`.
Active IME composition suppresses every binding unless it sets
`allow_during_composition`; composition also cancels a pending chord. Focus
loss, committed/preedit/canceled text, pointer-down, and a non-continuation key
cancel pending state.

**Chords.** `Command_Binding.strokes` lists alternative chord sequences; each
inner sequence is an ordered list of `Binding_Key` strokes. A single-stroke
binding fires immediately when no longer binding shares its prefix. Otherwise
the host holds the first stroke pending and reports a deadline through its
scheduled-wake path (Frequent class); it never polls. A later stroke completes
a binding or cancels and reprocesses itself from the first stroke. At the
deadline, a pending sequence that exactly equals a complete binding dispatches
the shorter exact match; any other pending sequence cancels. `scope` is an
authoring label only; table order decides dispatch. `alicorn.binding_conflicts`
reports `Duplicate_Stroke`, `Prefix_Ambiguity`, and `Scope_Overlap` in stable
table order so a keymap editor can surface overlaps without changing runtime
precedence.

**Runtime remap.** The table, its strokes, and menu item shortcuts are
borrowed. Mutating the same storage changes dispatch immediately. Then call the
host's rebind point: `application_request_rebind(services.rebind)` on the
explicit SDL_GPU override (`ui.run_sdl_gpu`), or `ui.rebind_shortcuts` from
`ui.run` on either native renderer. The call has two guarantees:

- **Synchronously**, before the call returns, the host cancels any pending
  chord and adopts the remapped table. No later key transition, not even one
  already queued in the same event batch, can complete a chord armed under the
  old table. The call is safe from inside a binding or menu command callback.
- **At the next event-loop safe point**, always before the host waits for input
  again, it refreshes native menu accelerator text (Windows) and key
  equivalents (macOS) in place, so the menu shows and fires the remapped
  shortcut.

Menu structure stays as it was at startup. Embedders that drive
`host/menus` directly use `hosted_runtime_bindings_update`, then
`host_menus.menu_service_update` plus `native_menu_adapter_rebuild` for a
structural change or `native_menu_adapter_refresh_accelerators` when only
accelerators changed. Windows defers a rebuild while the native menu owns input
and drains it when the menu loop closes. Execute-bound commands use the same enabled gate as
menu commands: a command disabled by a borrowed menu item or registered
`Action_State` is consumed without dispatch.

**Audacity compatibility.** Alicorn contributes only normalization, resolver
state, text/IME precedence, and menu refresh. The application owns command names,
descriptions, keymap persistence, conflict policy, localization, and the
`Action_ID` namespace. Audacity can therefore keep its keymap editor and import
existing shortcuts into `Binding_Table` without Alicorn enumerating its command
surface.

### Scoped component input

Components that need keyboard, pointer, or text input can register a retained
scope while building, instead of requiring the application to forward each
native callback. `ui.interaction_scope` associates the handled input with a
stable retained owner. Matching key and pointer events are delivered once by
`ui.interaction_event_next` during the next description, so the component reads
the application's current data projection. A modal scope takes priority over
focused scopes; otherwise, keyboard input follows the focused node's ancestor
chain and pointer input follows the hit target's ancestor chain. Native text
composition keeps priority for keys listed in `composition_yield_keys`.

Applications and dialogs do not need to decline Enter or Space for a focused
control. Unmodified, both keys press a focused button, and Space toggles a
focused checkbox, before `on_key` sees them when either:

- the control is inside a modal overlay, however it got focus, or
- its keyboard focus indicator is showing.

A modal scope that lists these keys still lets a button inside its owner have
them. A scope that is not modal keeps them, because a composite component owns
the controls it contains. Outside a dialog, a button that was only clicked leaves
Space and Enter to `on_key`. Declare a shortcut that must win everywhere, such as
Space for playback, as a binding or menu accelerator; both run first. The web
host treats any key press as keyboard input, so there a focused button always
answers.

A held Enter or Space presses a control once. Key repeats never press a focused
button or checkbox, never choose from an open context menu or select, and never
deliver Enter to a modal scope, so the key that opened a dialog cannot also
accept it. A custom host passes the transition's `repeat` flag to
`application_dispatch_overlay_key`, `application_dispatch_key`, and
`application_route_focused_control_key`. `application_route_key_down` applies
the whole key order the SDL3 and web hosts use.

For a key event, `event.modifiers` is the host-normalized `Input_Modifiers`
snapshot from that key transition, so a scope can distinguish Right from
Shift+Right. The flags use the same physical-key vocabulary as
`Pointer_Event.modifiers` (on macOS, Command is `super` and Control is
`control`). Pointer events keep their snapshot at `event.pointer.modifiers`.
Modifiers do not change which keys a scope matches or the text/IME precedence
described below; they are available to the component after the key has routed.

A focused text-input owner (a built-in `Text_Field` or any
`ui.text_input_target`) normally keeps editing keys even when a scope also
declares them. `text_preempt_keys` is the opt-in exception: list the scope's
command keys that should still reach the scope while a text owner *inside that
scope* has focus. The key must also appear in `keys`. The default empty set
preserves the command-vocabulary precedence, so existing fields, selects, and
editors are unchanged.

```odin
// A search field and a roving grid share one scope. While the field is
// focused, arrows and Space drive the grid; characters and Backspace still
// edit the query.
grid_keys := alicorn.Interaction_Key_Set{
    .Left, .Right, .Up, .Down, .Home, .End, .Page_Up, .Page_Down, .Return, .Toggle,
}
_ = ui.interaction_scope(ctx, grid_owner, rawptr(app), ui.Interaction_Scope_Options{
    keys=grid_keys,
    text_preempt_keys={.Left, .Right, .Up, .Down, .Home, .End, .Page_Up, .Page_Down, .Toggle},
})
```

`text_preempt_keys` never overrides active IME composition: a key that the
command policy would not normally preempt stays with the text owner until the
composition ends. Add it to `composition_yield_keys` when a declared key should
also remain with the text owner during composition (for example, arrows inside
a multiline editor). Composition, character input, Backspace/Delete, and other
`Application_Text_Key_Event` values are not `Application_Key` values and are
never affected. Plain Tab continues to use the text-key and focus-traversal
routes; `Tab_Next`/`Tab_Previous` are ordinary command keys.

Text changes can use the scope's typed `on_text_change` callback; return `true`
only when the component consumed the change. This callback runs during native
event dispatch, and the change's text is borrowed until it returns. The owner
state passed to a scope is borrowed by Alicorn while that scope is retained,
and must remain alive until a later description replaces or removes it.

```odin
_ = ui.interaction_scope(ctx, list_node, rawptr(app),
    ui.Interaction_Scope_Options{keys={.Up, .Down, .Escape}})
if event, found := ui.interaction_event_next(ctx, list_node); found {
    if event.kind == .Key && event.key == .Down {
        app.selection += 1
    }
}
```

A custom control that publishes `.Slider` semantics can also accept
assistive-technology value actions through its scope. List them in
`Interaction_Scope_Options.semantic_actions`: `Increment`, `Decrement`, and
`Set_Value` (other actions keep their existing routes and are ignored there).
Registering the scope on the owner publishes those actions on the owner's
semantic description, in either call order, so the control advertises exactly
what it accepts. Each request then arrives through
`ui.interaction_semantic_action_next` during the next description. Increment and
Decrement carry no step, so the component applies its own.

An action the scope accepts belongs to the scope. A request for it that cannot
be delivered (a `Set_Value` without a numeric value, a NaN or infinite value,
or a full queue) makes `semantic_action_request` return `false`; it never
falls through to the application queue. An action the scope does not accept
keeps its existing route. Permission is checked again when the request is
read: if the scope registered in the current description no longer lists the
action, the queued request is dropped rather than delivered. Read the queue after `interaction_event_next` and
publish the semantic value afterwards, so the announced value is the one the
control applied:

```odin
_ = ui.interaction_scope(ctx, knob, rawptr(app), ui.Interaction_Scope_Options{
    keys={.Left, .Right}, pointers={.Primary_Down},
    semantic_actions={.Increment, .Decrement, .Set_Value},
})
// ... keys and pointer capture through ui.interaction_event_next ...
for {
    request, found := ui.interaction_semantic_action_next(ctx, knob)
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
```

In `ui.run`, built-in slider `Increment`, `Decrement`, and numeric `Set_Value`
actions use the normal staged-value path and appear in the next
`slider_f32` result. They are consumed before an optional application `on_wake`
handler, so an app that drains other semantic requests cannot double-apply a
slider action. Low-level Runtime users keep the existing domain-operation queue
contract for built-in slider actions. A request for a scope that is no longer
registered is dropped, like its input.
For a built-in slider authored with `step=0`, the reported semantic increment is
one percent of its range, matching Alicorn's keyboard and accessibility
Increment/Decrement behavior; numeric Set_Value remains continuous.
Automatic handling is limited to the slider's default `semantic_visual_id`.
When an application assigns a custom `Semantic_ID` with `semantic_describe_as`,
slider actions keep the application-owned queue contract and are delivered to
`on_wake` for application handling. Raw Runtime callers also retain that queue
contract.

An interaction scope can explicitly capture a pointer sequence after consuming
its `Pointer.Down` event. Call `ui.pointer_capture_begin(ctx, owner)` during
that same description. The scope then receives the matching `Move`, `Up`, and
`Cancel` events even when the pointer leaves its bounds; captured events name
the scope owner as their target. `Up` and `Cancel` release capture
automatically. Call `ui.pointer_capture_release(ctx, owner)` to stop receiving
the sequence without synthesizing an `Up`. The initial Down has already passed
through hit testing; any immediate behavior performed by the hit control on
Down is retained. Claiming clears its built-in press/drag capture so subsequent
motion belongs to the scope. A native cancel, focus loss, new pointer press,
context-menu takeover, or a newly published modal outside the owner ends the
capture with one `Cancel` event. Once claimed, the scoped sequence takes
precedence over Alicorn's drag-source recognition while overlay arbitration
remains in force.

If the host delivers more pointer events before the next description, Alicorn
holds the candidate `Move`/terminal event until the component either claims the
Down or completes that description without claiming it. Claiming replays the
buffered events in order to the scope, including a terminal Up that arrived in
the same native event batch. If the scope declines capture, those buffered
events are discarded and the ordinary built-in press/drag behavior remains in
effect. Built-in Down-side effects already performed before the description
cannot be rolled back.

```odin
if event, found := ui.interaction_event_next(ctx, canvas); found && event.kind == .Pointer {
    switch event.pointer.kind {
    case .Down:
        app.dragging = ui.pointer_capture_begin(ctx, canvas)
    case .Move:
        if app.dragging { canvas_update(app, event.pointer.x, event.pointer.y) }
    case .Up, .Cancel:
        app.dragging = false
    }
}
```

`ui.after_frame` schedules a one-shot callback after the next completed
description has reconciled and laid out. It is safe to call from a button handler:
a description that delivered input is
[described again before layout](architecture.md#a-description-that-delivered-input-is-discarded),
and the request is kept until then. Keep its callback state alive until it
runs. `ui.run` also accepts optional typed `on_key`, `on_text_change`, and
`on_pointer` callbacks for application-specific input; scoped components do
not require those callbacks. Use the lower-level `host.Run` loop when custom
event ordering or native services are needed.

`ui.run`, `ui/webgpu.run`, and the browser `run` also accept `on_after_frame`,
a per-frame hook that runs after `end_frame` of the same description and before
presentation. Unlike `ui.after_frame`, it is not one-shot: it runs on every
frame that is laid out, including the last one before idle, and may invalidate the
Runtime to request a same-step corrective description. `ui.run`,
`ui/webgpu.run`, the browser `run` and `testui.open` share one root contract: the
host opens a column root, `render` describes content inside it, and
`render_overlays` is described after the root closes.

## Native application host

Import `native/sdl_gpu` as a host package and pass an `Application` to `Run`.
The application state pointer is borrowed for the duration of `Run`; keep the
state alive until it returns. See the complete
[native starter](../examples/01_hello/main.odin).

Native `ui.run` uses the shared SDL3/WebGPU host by default. The former opt-in
package `alicorn:ui/webgpu` (`webgpu.run`) remains as a compatibility alias for
the same application callback vocabulary and shared `Hosted_Runtime`. Build
with `-define:ALICORN_RENDERER=sdl_gpu` or call `ui.run_sdl_gpu` for the
explicit SDL_GPU host, or use the `hosted_runtime_*` API
directly when the application owns its window and event loop. By default the
native host initializes only the platform primary backend (Windows D3D12 with a
lazy Vulkan fallback, macOS Metal, Linux Vulkan with a lazy GL fallback) and
requests `maxNonSamplerBindings = 16_384`; `ui.run` and `webgpu.run` also accept an optional
`webgpu_memory: alicorn.WebGPU_Memory_Config` argument and
`Hosted_Runtime_Config.webgpu_memory` carries the same config. See
[Host-owned UI loops](hosted-runtime.md), the
[WebGPU status page](webgpu-migration.md), and the
[#292 P1 validation record](validation/issue-292-wgpu-limits-2026-12-08.md).

Native `ui.run` (and the `webgpu.run` compatibility alias) returns `.Ok` when the
application closes on the WebGPU host. If the GPU is lost and four attempts to
replace it fail, it returns `.Device_Lost` after `on_stop`, with your state
untouched, so you can save it, show a message or call `run` again. Any other
failure on the WebGPU host panics, and so does every failure with
`smoke=true`, and `ui.run` under the explicit SDL_GPU override returns `.Ok`.

### Host-owned SDL_GPU presentation

For a host that owns its own SDL event loop, create an `Sdl_GPU_Presenter` with
the host's `GPUDevice`, window swapchain format, and borrowed `Runtime`. For
window presentation, call `Sdl_GPU_Presenter_Encode_Window` with the host's
command buffer, claimed window, and logical-to-pixel scales. It completes all
fallible rendering into a presenter-owned offscreen texture before acquiring
the swapchain texture, then records a single final blit. Every false return
occurs before a non-nil swapchain texture is acquired, so the host may cancel
the command buffer and then call `Sdl_GPU_Presenter_Cancel_Frame` when a frame
is pending. A true return means a drawable swapchain texture is held: submit
that command buffer and do not cancel it. `Cancel_Frame` rejects cancellation
after acquisition. The lower-level `Sdl_GPU_Presenter_Encode` accepts an
arbitrary target and is for offscreen targets only; do not pass it an acquired
swapchain texture.

The host submits the command buffer, then passes the acquired fence to
`Sdl_GPU_Presenter_Submission_Succeeded`; this transfers fence ownership to the
presenter and returns a `Sdl_GPU_Submission` token. For offscreen encoding, if
a submit failure leaves GPU ownership ambiguous, wait for GPU idle before
canceling the presenter frame. A window frame that returned successfully has
already acquired a swapchain texture and cannot be rolled back through
`Cancel_Frame`; treat a subsequent native submission failure as a host/GPU
failure. Use
`Sdl_GPU_Presenter_Wait` or `Sdl_GPU_Presenter_Poll` to retire submitted work,
and `Sdl_GPU_Presenter_Destroy` before destroying the Runtime or device.
Call presenter functions on the Runtime's owning host thread. The host must
submit a fence acquired from that same GPU device. If submission fails and it
is unclear whether GPU work was queued, wait for GPU idle before canceling the
presenter frame.

An event-loop host can pair this renderer with [`Hosted_Runtime`](hosted-runtime.md):
borrow its Runtime with `hosted_runtime_borrow` when creating the presenter.
`Sdl_GPU_Presenter_Submission_Succeeded` acknowledges the Runtime frame itself;
do not also call `hosted_runtime_frame_submission_succeeded` for that frame.

The Runtime/device, window, and command buffers remain host-owned. The Runtime
display list is borrowed and consumed synchronously by encode. An offscreen
target supplied to `Sdl_GPU_Presenter_Encode` must match the format supplied at
presenter creation and remain alive until its submission token completes. The
window path owns only its reusable intermediate texture; it retires submitted
work before replacing that texture on resize. Both paths render surfaces, text,
icons, images, and custom geometry; they reject backdrop effects and do not
provide native input, accessibility, menu, titlebar, or event-loop integration.
See the
[host-owned presentation research note](research/issue-162-host-owned-presentation.md)
and [external host fixture](../examples/15_host_owned_sdl_gpu/main.odin).

The required callback is `build(state, runtime, logical_width,
logical_height, dpi_scale) -> Node_ID`. The final `SDL application PASS` host
summary includes `application_build_ns` (cumulative description-callback CPU
work) and `first_application_submit_ns` (time from the host application-loop
timing origin to the first successful GPU submission that consumes an
application frame). Submission timing is not a measurement of when pixels
become visible on screen.

A typical callback calls
`begin_frame`, emits a `.Root` container and its children, then calls
`end_frame`. Return early if `begin_frame` says there is no application build
to do. Optional callbacks handle text changes, keys, pointer/scroll input,
drag/drop transitions, scheduled wakes, dialogs, worker wakeups, and lifecycle
events.

`Application.on_file_drop` receives one path for each native SDL file-drop
event. The path is borrowed only for the callback; copy it before retaining it
or passing it to asynchronous work. File-drop events are also copied when the
host queues input for a secondary window.

`Application_Services.file_drag` can start a native drag that offers filesystem
paths to another application; describe a source with
[`ui.drag_file`](#dragging-files-out) and Alicorn calls it for you. `File_Drag_Service` is defined in
`alicorn:runtime`; the Windows implementation in `alicorn:host/sdl3/file_drag`
is shared by the reference SDL_GPU host and the hosted SDL3/WebGPU host, so the
same `application_file_drag_start(service, path)` call works on both renderers.
`application_file_drag_run(service, paths)` takes several and says how it ended.
It uses OLE as a `CF_HDROP` file transfer. The drag operation runs synchronously
inside the initiating UI-thread pointer callback and ends when the user drops or
cancels it; while it runs, hosts defer nested retained presentation. Hosts
without a native source implementation return `false`; SDL file drops into an
Alicorn window remain a separate, cross-platform input path.

`Application_Waker` is a borrowed, backend-provided wake callback. You may
copy it to worker threads while `Run` is active, but `on_stop` must stop and
join every worker that can call it before returning. Do not call a copied
waker after `on_stop` returns; the host retires its backing state after that
callback.

`Application.on_initialize` is called after Runtime creation and before the
host's default font faces and GPU renderers initialize. Use it for
`font_load_bytes`, `font_load_italic_bytes`, and `font_load_fallback_bytes`.
Each font call copies and validates the bytes before replacing a face; the
application thread owns subsequent font changes. A successful replacement
invalidates shaping products and glyph residency. The application is
responsible for the font's license and redistribution terms.

`on_pointer` receives a platform-neutral `Pointer_Event` with the pointer kind,
logical window coordinates, button number, `Input_Modifiers`, and a native
`click_count`. The modifier flags describe the host's best event-time keyboard
state. SDL mouse-button events do not include a modifier snapshot, so the SDL
host tracks keyboard modifier events in queue order. `click_count` is the
platform-reported click sequence count (for example, 1 for a single click and 2
for a double-click); it is zero on non-button events or when the host cannot
provide a count. Application-level selection behavior should treat a zero
count on a button-down event as one click.
Native hosts also populate `Pointer_Event.target_key` from the hit or captured
node when it has an explicit key. Direct callers of `process_pointer` receive
the target `Node_ID` and can query `node_identity_key` themselves.

`POINTER_BUTTON_BACK` (4) and `POINTER_BUTTON_FORWARD` (5) identify the
auxiliary navigation buttons. The SDL host maps SDL's `X1`/`X2` buttons and the
web host maps DOM mouse-button indices 3 and 4 to them. Like the secondary and
middle buttons, they do not press, focus, or activate retained controls; the
`Pointer_Event` reaches `on_pointer` unchanged so the application can implement
its own history navigation.

`Runtime`'s fields are exported for Odin interoperability, but are internal
implementation details and are not a supported application API. Use
`node_info`, `text_field_value`, `focused_node`, `captured_node`,
`pointer_capture_owner`, `viewport_bounds`, `display_scale`,
`runtime_monotonic_now_ns`, `focusable_descendants`,
`runtime_scratch_allocator`, `description_is_open`, `description_requested`,
`accessibility_preferences`, `style_environment_snapshot`, `style_active_theme`,
`modal_overlay_pending`, `frame_stats_snapshot`, and retained text geometry
procedures for read access (see [Public read seams](#public-read-seams)). `display_scale` is host-provided UI/text scale, separate from
presentation pixel density. `runtime_monotonic_now_ns` returns the latest
timestamp supplied by the owning host in the same monotonic domain used by
runtime deadlines. `focusable_descendants(runtime, root, destination)` writes
visible, enabled focus candidates below (not including) `root` in retained
traversal order without allocating; it returns both the number written and the
full candidate count. Call it between descriptions, such as from an after-frame
hook, so it observes the last completed tree. `Node_Info.parent` identifies the immediate
retained layout parent and is zero for top-level nodes. Borrowed strings
remain valid until the next
mutation of the referenced value, application description, or runtime
destruction. Scratch allocations must not outlive the next runtime scratch
reset.

`ui.display_scale(ctx)` and `ui.viewport_bounds(ctx)` expose the current host
metrics during a normal `ui.run` render callback. The display scale is updated
on resize and monitor changes; use it for custom surface backing resolution
and other display-aware geometry while keeping layout in logical units.
`ui.monotonic_now_ns(ctx)` returns the latest host clock sample for deadline
math; outside a render callback, use the runtime-level
`runtime_monotonic_now_ns(runtime)` query.

For periodic refreshes, read `Application_Services.scheduler` in
`on_services`. `application_schedule_after` and
`application_cancel_scheduled_wake` operate on one-shot `Frequent` and
`Opportunistic` deadlines; rearm explicitly from `on_scheduled_wake`. These
callbacks run on the UI thread. Opportunistic work is held until 150 ms after
the last keyboard or pointer event. `application_scheduler_stats` exposes
scheduled/coalesced counts, runs, deferrals, pending state, and maximum
lateness. Prefer this over display-cadence `on_tick` for live data refresh.

Use `Application.on_close_requested` to defer an OS/window close while an
application handles unsaved work. Return `.Allow` to close immediately or
`.Defer` to keep the window running. After the user resolves the application's
save/discard flow, call `application_request_quit` with
`Application_Services.quit`; this service is UI-thread-only and valid until
`Run` returns.

`Application_Services.clipboard` is the UI-thread-only OS text clipboard
service. `ClipboardGetText(service, allocator)` returns an owned UTF-8 string
that the caller must release with the same allocator; an empty clipboard is a
successful empty string, while `ok == false` reports an unavailable service or
host error. `ClipboardSetText(service, text)` copies UTF-8 text synchronously
and rejects embedded NUL bytes. Clipboard and dialog operations belong in the
native host boundary; application code decides selection and edit semantics.

On macOS, `window_decorations=.Content_Title_Bar` opts into full-size content
under the native titlebar. On Windows, keep `.Integrated_Title_Bar` and supply
both `window_chrome_metrics` and `window_chrome_layout` to put retained nodes
in the native menu/titlebar band. Windows metrics report measured native-menu
and caption-control reservations through `content_start_x` and `content_end_x`.
macOS applications also set `window_chrome_height`; their metrics report the
traffic-light reservation and safe header rectangle. In both modes, the
application emits the header with ordinary Alicorn nodes. After layout,
`window_chrome_layout` identifies that header and up to
`WINDOW_CHROME_REGION_CAPACITY` ordinary retained nodes as `.Interactive` or
`.Window_Drag`. The host copies their resolved rectangles; it does not retain
the callback's slice or application state. Native controls and menus take
priority, followed by interactive regions and explicit drag regions. Gesture
ownership is latched at pointer-down until release or cancellation.

```odin
host.Run(host.Application{
    state=rawptr(&app),
    window_decorations=.Content_Title_Bar,
    window_chrome_height=42,
    window_chrome_metrics=app_chrome_metrics,
    window_chrome_layout=app_chrome_layout,
    build=app_build,
})
```

See [native menus and integrated titlebar](native-menus-and-integrated-titlebar.md)
for the callback contract and native fixture.

For an application that owns its event loop, see
[host-owned UI loops](hosted-runtime.md) for the nonblocking retained Runtime
session, UI-thread event ingress, wake/deadline handling, resize/DPI, close
contract, per-surface scheduler, synchronous clipboard, file-drop, and tick
callbacks. This API does not provide a wxWidgets or native renderer adapter.

## Wake loop report

A debug build reports a possible wake loop once per window. It counts
`on_wake` deliveries, at most 250 ms apart, that each caused one description
which changed no node, layout, paint, semantics or GPU surface. It reports at
256. A wake that shows a new result takes eight off the count, so streaming
results do not reach it. It never throttles. Release builds leave it out;
`-define:ALICORN_WAKE_LOOP_DIAGNOSTIC` turns it on or off.

It can miss a loop whose output differs each time. It can name deliberate
wakes that show nothing, such as progress for a hidden view; use
`explicit_wake_updates=true` for those.

## Frame and invalidation

Applications started with `ui.run` rarely call these. The guide lists [what is
described again without a call](guide.md#when-the-interface-updates). Code that
owns its loop uses them directly, because both policies below default to
`.Explicit` there.

| API | Use |
| --- | --- |
| `begin_frame` / `end_frame` | Open and complete an application description when invalidated. |
| `invalidate_root` | Request a new description. Under `ui.run`, needed only after a change made in a high-rate callback, in after-frame work, or while describing without using a control. |
| `invalidate_region` | Mark a revisioned region as changed. |
| `invalidate_window` | Request a description of this window only, for something no other window can show, such as its size. `invalidate_root` and `invalidate_region` called outside a description also count as an application change for `application_windows_update`. |
| `application_windows_update` | For a host with several windows of one application: call it after stepping a window, with every window's Runtime. The others are described once if application code ran in one. `application_windows_changed` notes a change made as a window opened or closed. |
| `Presentation_Output_ID` / `presentation_output_*` | Register disjoint retained roots as independently visible native outputs, inspect exact pending revisions, and acknowledge only after each target submits successfully. |
| `region_begin` / `region_end` | Reuse an unchanged described subtree using an application-owned revision. |
| `Application.wake_update_policy` (`Program.explicit_wake_updates`) | Opt a native app into one root description after `on_wake`, `on_scheduled_wake` or `on_dialog` returns, or after `on_close_requested` defers (`.Invalidate_Root`). `.Explicit` is the default on the lower-level `Application` struct; `ui.run` and the other `ui.run` entry points default to `.Invalidate_Root`. Wakes delivered before the next description share it; an invalidation already pending is not overridden. |
| `Application.interaction_update_policy` (`Program.explicit_interaction_updates`) | Opt a native app into a corrective description after a description that consumed a control result: a widget activation, a controlled-value change, a Select choice, a notice action, or a key, pointer event or value action read from an interaction scope. On the lower-level `Application` struct `.Explicit` is the default, while `ui.run`, the hosted runtimes and `testui.open` default to `.Correct_After_Interaction`; `.Correct_After_Interaction` uses the existing bounded stabilization loop and does not bypass region revisions: a region is described to [deliver input](#input-inside-a-region), and the corrective description reuses it unless the handler advanced its revision. |

A description may read which node has focus (`focused_node`, `Node_Info.focused`,
`Text_Field_Interaction.focused`), and the same frame may then move it: the focus
owner is removed or disabled, or a context menu or modal overlay takes focus. The
Runtime then asks for one more description, so no invalidation is needed. It does
this at most twice in a row; a description that keeps moving the focus it reads
is left as described (`Frame_Stats.described_focus_limit_hits`). A reused region
still needs a new revision, and a focus value your callbacks copy into
application state is yours to invalidate.

Geometry reads (bounds, caret and line geometry, scroll sizes, split positions)
answer from the last layout and are **not** corrected. A node that is new has no
valid geometry yet: treat that as unknown. If the screen depends on the new
layout, read it in `ui.after_frame`, store the answer and invalidate only when it
changes. See the
[research record](research/runtime-state-read-while-describing.md).

The runtime does not watch Odin memory. A revision is a promise from the
application: update it when the region's logical output changes. Revisions are
monotonic: `invalidate_region` accepts an equal or greater revision and forces
the matching live region instances to rebuild; a lower revision is rejected.
Invalidating an unknown key is also rejected. The key must match a region that
has already been described. If the same key is used in several component
instances, invalidation applies to each matching instance. Region keys are
resolved through a maintained index of live regions, so an invalidation visit
is O(changed keys and their instances), not O(all retained nodes); the
diagnostics, monotonic revision contract, and multi-instance behavior are
unchanged. `region_begin` also rejects a revision lower than the retained
high-water mark. These checks are
always enabled, including release builds; `inspect(runtime)` exposes the hard
error and its correction hint.

Regions nest, and a reused region does not visit its descendants. An inner
region is therefore described only when every enclosing region is described
too. To change an inner region while its parent is cached, invalidate the inner
region **and** each enclosing region key at that enclosing region's *current*
revision: an equal revision is accepted and rebuilds the region. Forgetting the
enclosing call leaves the old output on screen and raises no diagnostic. The
seeded `Skip_Ancestor_Clear` case in `tests/fixtures/observed_regions` and the
[#191/#192 record](research/issue-191-192-observed-regions.md) show it. Reads
that feed `region_begin`'s own arguments (its style, for example) belong to the
enclosing scope, not to the region body.

To find a request or revision you forgot, use the
[stale description check](application-mutation-diagnostics.md#stale-description-check).
It compares the screen with a fresh description. Mutation scopes, on the same
page, check only the changes you bracket.

### Input inside a region

A control receives its input when it is described. While a control inside a region
has input waiting, `region_begin` returns `reused=false` for that region and for
every region around it, even though no revision moved. This covers:

- presses of buttons, checkboxes and Select triggers by pointer, keyboard or
  assistive technology;
- new slider values, text field edits and submits, and Select choices;
- keys, pointer events and value actions for an interaction scope;
- a Select whose list is open, and the description after it closes.

Regions without waiting input are still skipped. Delivering input does not advance
a revision: when the handler changes what the region shows, it must advance the
revision of that region and invalidate each enclosing one, as for any other change.
`region_begin` may therefore describe a region at a revision it has already
described; do not treat that as a change.

An interaction scope registered inside a region stays registered while the region
is reused. Its `state` pointer must stay valid until the region is described without
the scope, or is removed.

Input that belongs to no control does not cause a region to be described. Call
`notice_take_action` outside regions, or the action waits until the region is next
described.

## Content and layout

| API | Use |
| --- | --- |
| `text` | Emit a text label. |
| `image` | Emit a retained, noninteractive image with intrinsic dimensions, optional logical sizing, and optional alternate text. |
| `image_load_bytes` / `image_release` | Decode PNG or QOI into Runtime-owned RGBA8 pixels, then release a Runtime-local handle after its widgets or surface layers are removed. |
| `GPU_Surface_Image` / `gpu_surface_image` / `gpu_surface_update_images` | Retain up to 256 Runtime-owned image handles as surface-local layers above the background and below custom geometry. |
| `Image_Handle` / `Image_Load_Error` | Identify a retained image resource and report bounded decode failures. |
| `font_load_bytes` / `font_load_italic_bytes` / `font_load_fallback_bytes` | Install app-owned `.UI` or `.Monospace` fonts; the host keeps defaults for faces not supplied. Use registered families for `.Display`. |
| `font_file_load_bytes` / `font_face_load` | Register a bounded, Runtime-owned SFNT/TTC file and parse one face by collection index, returning stable `Font_File_ID` / `Font_Face_ID` values. |
| `text_engine_font_file_adopt` | For a custom host: register a read-only mapping without copying it. The engine calls the given release proc exactly once. |
| `font_registry_stats` / `font_report_rejection` | Read copied bytes, mapped bytes and rejection counts by reason; a host reports a platform font it could not read. Each rejection is also a `.Font_Diagnostic` trace event. |
| `Font_Family` / `font_family_register` | Register an immutable family from a regular face, optional authentic italic/oblique faces, and an ordered fallback slice. The Runtime copies fallback IDs and owns all font resources until destruction. Family fallbacks precede role fallbacks; `.Display` inherits host `.UI` fallbacks. |
| `Style_Theme.font_families` | Bind a registered family to `.UI`, `.Monospace`, or `.Display`. Unbound roles keep their existing built-in font behavior; `.Display` defaults to `.UI`. |
| `font_face_add_fallback` | Append a registered face to a built-in role's ordered fallback stack; a candidate must cover every non-ignorable scalar in an extended grapheme cluster, and only unresolved retained runs for that role are reshaped. |
| `button` | Emit an interactive button; returns `bool` when activated. |
| `checkbox` | Emit a controlled checkbox; returns `{value, changed}`. |
| `slider_f32` | Emit a controlled horizontal `f32` slider; returns `{value, changed}`. |
| `text_field` | Emit an editable text field. It supports caret placement, Shift-click, grapheme drag selection, double-click word selection, triple-click logical-line selection, and word/line-granularity dragging. Keyboard editing follows the platform: Option (macOS) or Control moves and deletes by word, Command moves and deletes to line edges on macOS, and the primary modifier selects all, copies, cuts and pastes. Pasted line breaks become spaces. The primary modifier with Z undoes and with Shift+Z redoes (Ctrl+Y also redoes outside macOS). A secondary click or the Context Menu key opens a standard editing menu. The host reports committed edits through `on_text_change`, including cut, paste, undo and redo. |
| `Text_Field_Buffer` | App-owned committed text with an explicit allocator. Initialize and destroy it with the matching helpers; keep one owner and do not copy the owning struct. |
| `text_field_buffer_init` / `text_field_buffer_destroy` | Copy initial text into the chosen allocator and release the owned text when the application is done with the buffer. The allocator must outlive the buffer. |
| `text_field_controlled` | Bind a retained text field to a `Text_Field_Buffer`. The buffer pointer is borrowed only during the call; committed input is adopted on the next description, while IME preedit remains transient. Returns `changed` and one-shot `submitted` flags. |
| `text_field_buffer_set` | Replace a controlled buffer's value using its stored allocator. The screen follows [as for any other state](guide.md#when-the-interface-updates). |
| `Text_Field_Response` | Return the retained node ID and one-description `changed` / `submitted` events from a controlled text field. |
| `text_field_value` | Read the borrowed current value of an active retained text field. |
| `alicorn:text_interaction` | Import `Text_Selection_Range` and `text_selection_*` for Unicode word/line selection ranges and drag-extension rules in application-owned editors. |
| `node_info` / `node_identity_key` / `node_by_key` | Read a node's geometry, interaction state, scroll metrics, and explicit identity. |
| `text_node_line_geometry` / `text_node_hit_test_line` | Query retained visual-line geometry and hit-test without exposing its shaped run. |
| `runtime_text_run_build` | Shape temporary application text through Alicorn's retained text engine without exposing the engine. |
| `container_begin` / `container_begin_ex` / `container_end` | Group children and define their layout; an omitted `.Root` background resolves from the active theme's `Window_Background`, explicit colors remain caller-owned, and ordinary layout containers remain transparent. `layout_boundary=true` contains both stable axes, while `layout_boundary_axes={.Width}` or `{.Height}` opts into axis-selective invalidation containment. `FIT_CONTENT` axes always propagate. |
| `layout_style` | Set direction, size constraints, growth, padding, gap, alignment, and clipping. |
| `adaptive_begin` / `adaptive_end` | Describe a bounded two-alternative region selected from the actual parent-assigned inner width. |
| `adaptive_alternative_begin` / `adaptive_alternative_end` | Begin an ordered presentation with a minimum-width requirement; v1 supports a preferred candidate and a zero-width fallback. |
| `adaptive_selection_state` | Inspect the selected candidate, actual available width, rejected alternative, and selection reason. |
| `grid_begin` / `grid_end` | Describe a bounded two-dimensional container with explicit row/column tracks; `layout_boundary=true` contains both axes or `layout_boundary_axes` selects stable axes. |
| `grid_fixed` / `grid_auto` / `grid_fraction` / `grid_min_max` | Declare fixed, measured, weighted, or bounded-flexible Grid tracks. |
| `grid_cell` | Assign an already-emitted direct Grid child to a row/column and optional spans/alignment. |
| `LAYOUT_SIZE_FIT_CONTENT` | Opt a Row or Column `Container` (or `ui.scroll_content`) into measured height or width, or a `Scroll_Region` into a content-sized, max-capped viewport. |
| `button_content_style` | Set label alignment and padding inside a button. |
| `Text_Style` / `Text_Slant` | Select weight, overflow, and upright/italic/oblique presentation. `font_size` is a logical-unit override; the active text scale still applies. Slant uses an authentic registered face when available and otherwise remains upright. |
| `Style_Appearance_Revision` / `style_appearance_revision` | Read an exact equality snapshot of the active resolved style environment for application-owned appearance caches; it is not an ordered revision counter. |
| `Style_Theme` / `style_theme_register` / `style_theme_replace` | Register a typed theme, then replace a non-default runtime theme between frames; changed style domains determine paint, layout, and description invalidation. |
| `style_theme_replace_prepare` / `style_theme_replace_commit` / `style_theme_replace_abort` | Stage fallible theme snapshots across runtimes before committing each between frames; abort prepared snapshots if any target rejects its candidate. |
| `Style_Control_State` / `Style_Control_States` | Shared selected, hovered, pressed, and disabled recipe-transform vocabulary. |
| `style_color` / `style_metric` | Resolve a semantic color or scale an app-owned metric in the active environment. |
| `Style_Color_Token_ID` / `Style_Length_Token_ID` | Address theme-local typed token arrays without string lookup. |
| `style_token_color` / `style_token_length` | Resolve a typed token against its registered theme ID. |
| `Style_Extension_*_Role_ID` / `style_extension_*` | Resolve namespaced app/vendor roles during setup, then retain the typed token ID. |
| `Button_Variant` / `Button_Recipe` | Select an explicit button recipe such as `.Toolbar`, `.Primary`, `.Quiet`, `.Tab`, or `.Danger`. |
| `Button_Look` / `button_look` / `button_override` | An appearance a component or application owns, and its replacement in a theme. See [looks of your own](#looks-of-your-own). |
| `Checkbox_Recipe` / `Slider_Recipe` | Theme independent control-part roles and their selected/hovered/pressed/disabled transforms. |

`text_field` owns its pointer-selection gesture from primary down through
release or cancellation. Application-owned editors can import
`alicorn:text_interaction` and use `text_selection_drag_begin` /
`text_selection_drag_extend` for character, word, and line selection, or
`text_selection_word_range_at`,
`text_selection_line_range_at`, and `text_selection_range_extend` when display
positions must first pass through an application-owned source map. The helpers
use UTF-8 byte offsets with grapheme-safe boundaries; the application still
owns hit-testing, source mapping, viewport scrolling, and edits.

`text_interaction` paints selection by shaped-line bounds by default. Editors
that allocate a taller node per source row can pass
`selection_background=.Fill_Node_When_Single_Line` to extend a one-line
selection vertically to that text node's bounds. Horizontal selection
geometry remains shaped; multiline text keeps its shaped-line bounds.

The default layout direction is column. Use `.Row` for horizontal children.
A Row reserves padding and gaps, then sizes explicit children and rigid
content-sized leaves (buttons, boxes and other controls) first. Unsized flow
containers (a Row, Column or panel with `width=-1`) share the remaining width
equally by default with an implicit weight of 1, independent of their content;
unequal content wraps inside its share unless `LAYOUT_SIZE_FIT_CONTENT` asks for
content-based width. A positive `grow` replaces that child's default weight and
shares the remaining width by weight, starting at its minimum and respecting
each child's maximum. `min_width` and `max_width` clamp shares and redistribute
leftover capacity to other flexible siblings. Set `compress_weight` to opt a
child into shrinking from its measured ideal toward its hard minimum when the
axis is short; this also opts an unsized container out of the default flexible
weight. Minima are never violated; if they do not fit, the children overflow
and Alicorn records the unresolved extent. If all growers reach their maximum,
unallocated space remains available to the selected `justify` policy. In a Row
with a rigid companion, a default-width Text or Text_Field leaf may give up
width toward `min_width` under a deficit so the companion remains reachable;
ordinary short labels and buttons stay content-sized. Text wraps by default, or
ellipsizes on one line with `overflow=.Ellipsis`, while its full semantic value
is preserved.
`justify` supports `.Start`, `.Center`, `.End`, `.Space_Between`, and
`.Space_Around`, distributing only positive leftover space. `align=.Baseline`
aligns first text baselines in Rows; non-text children use their bottom edge.
A Row with `.Start`, `.Center`, `.End` or `.Baseline` gives a text without a
height its own line box: every line at the font's line height, whatever the
letters. That box is also the text's hit, selection and accessibility bounds.
Text taller than the Row keeps its height and overflows as the alignment says, so
`.Center` overflows both edges. `.Stretch` gives the text the Row's height, and
an authored height is always kept; text draws from the top of either.
A Column with `.Center` or `.End` does the same for a text without a width: its box
is as wide as its widest line. The Column's width still limits it, so long text
wraps or is cut where it was. Lines in one text always share a left edge; to center
each line, use one text per line. `.Stretch`, `.Start` and `.Baseline` Columns give
the text their full width, and an authored width is always kept.
`writing_direction` inherits by default and can be set to `.Left_To_Right` or
`.Right_To_Left`; horizontal Rows resolve logical order accordingly, and
cross-axis Start/End in Columns follows that direction. Layout is in logical
window coordinates.

Split panes use the same bounded axis allocator. Their initial position is an
absolute logical-unit preference that remains stable as the Split resizes.
When the available extent temporarily clamps the resolved divider, the
preferred position is retained and restored when space returns; dragging the
divider updates the preference. Pane min/max bounds constrain the resolved
position. When pane minima exceed the available extent, Alicorn preserves
them, clips their overflow to the Split, and reports it. Horizontal Split placement and drag
direction follow inherited writing direction. These flow controls do not make
arbitrary containers content-sized: Row and Column `FIT_CONTENT` behavior is
described below, and Grid tracks are a separate facility.
Style scopes do not implicitly create layout boundaries. A layout boundary keeps
its parent-assigned bounds stable and lets changed descendants relayout locally;
use it when the application can preserve that geometry contract. This is a
full-containment boundary, not a per-axis promise.

### Content-sized height

Set `height=LAYOUT_SIZE_FIT_CONTENT` on a Column `Container` to derive its
height from realized direct children, their measured heights, gaps, and
padding. On a Row `Container`, children are first measured at natural main-axis
widths, then the existing Row allocator assigns widths under the actual
incoming constraint and width-dependent children are measured again at those
exact widths. The Row height is the greatest resulting child height plus its
vertical padding; horizontal gaps affect width allocation, not height. Width
is parent-provided or explicit unless the container also opts into
content-sized width (below). Within an explicit fit-content subtree,
nested Row and Column Containers with an unspecified (`-1`) height also derive
their natural height from direct flow children. `ui.scroll_content` follows
these height rules too. Wrapped text in a Row keeps its
natural measured height while the Row resolves its own height, then is placed
against the resolved cross axis. In a fit-content Row whose `align` is
`.Stretch` (the default), a child Container with an unspecified (`-1`) height
is placed at the Row's resolved height. The Row measured that height from its
children, so the child is never shorter than its own content, and any `grow`
children inside it share the extra space. Panels side by side therefore match
the tallest one. A child with an explicit `LAYOUT_SIZE_FIT_CONTENT` height, or
any child of a Row with another alignment, keeps its natural height. Outside that
subtree, a Row's text still does unless the Row stretches, and other ordinary `-1`
externally allocated dimensions keep their existing policy. `min_height` and
`max_height` clamp measured results deterministically; parent constraints can
also cap them. This bounded tree measurement does not size unrealized virtual
items.

### Content-sized width

Set `width=LAYOUT_SIZE_FIT_CONTENT` on a Row or Column `Container` (or
`sizing(width=fit_content())`) to derive its width from its realized direct
flow children. A Column takes its widest child; a Row takes the sum of its
children plus gaps; both add horizontal padding. Each child reports its natural
width: an explicit width, a text's one-line width, a control's intrinsic width,
or, for a nested Row or Column with an unspecified (`-1`) width, that
container's own natural width. Inside the boundary such containers derive their
width the same way, mirroring the height rule above. Positioned children never
contribute.

`min_width` and `max_width` always clamp the result. Whether the parent's
width caps it depends on the parent's direction, because width is a Column's
cross axis but a Row's main axis:

| Parent | Content-width child | Resolved width |
|---|---|---|
| Column | any (`grow` and `compress_weight` act on the Column's height) | natural width, capped by the Column's available width |
| Row | rigid (no `grow`, no `compress_weight`) | natural width, even if that overflows the Row, as for any rigid Row child |
| Row | `compress_weight > 0` | natural width as the allocator's ideal, shrunk toward `min_width` when the Row is short |
| Row | `grow > 0` | allocated by the Row's grow policy (starting at `min_width`), not by content |

The container's height is then measured at its resolved width, so text inside a
capped or shrunk container wraps (text in a Row inside it wraps only if that
text can shrink: `grow` or `compress_weight`). A Column parent with `.Center`,
`.Start`, or `.End` alignment places a content-width child at its natural
width. With `.Stretch`, an unspecified (`-1`) width still fills the Column, so
sibling Rows inside a content-width Column all match the widest. When a
descendant's text changes, the container resizes from the new natural width,
narrower as well as wider.

```odin
// A knob column as wide as the wider of the knob and its centred captions.
if ui.column(ctx, key="gain", width=alicorn.LAYOUT_SIZE_FIT_CONTENT, align=.Center, gap=6) {
    ui.box(ctx, key="knob", width=64, height=64)
    ui.text(ctx, value_text, key="value")
}
```

For a `Scroll_Region`, the same sentinel derives the viewport from its declared
`content_height`, then applies `min_height`/`max_height` and parent constraints.
The viewport can stop growing at `max_height` while the full logical content
remains scrollable. Virtual-list realization stays bounded to the resolved
viewport. Applications still own scroll behavior and any internal scrolling
policy.

Child measured-size changes use `Parent_Size_Dependencies` to decide whether a
content-sized parent's measured height changes. A changed measurement with an
identical output does not by itself trigger ancestor layout. Diagnostics record
the content contribution and final measured height. The retained result
preserves exact incoming constraints and reports the width-to-height dependency
when wrapped descendants make a content Row depend on available width. This is
opt-in; ordinary Row/Column sizing and growth remain unchanged.

### Constraint-driven adaptive regions

Use an adaptive region when a component has two intentional spatial
presentations. The owner must have explicit or parent-assigned outer bounds;
`FIT_CONTENT` is rejected because a presentation must not change the width used
to choose itself. Selection uses the owner's actual assigned inner width during
layout, after its parent has allocated space.

V1 accepts exactly two ordered alternatives: a preferred first alternative
with a positive minimum width, then a zero-width fallback. The application
describes both alternatives in the ordinary retained tree, but only the
selected alternative is laid out, painted, hit-tested, focusable, and given
semantic bounds. The owner retains one node identity across switches and can carry the component's stable semantic entity.
If equivalent
interactive descendants in both alternatives use the same `Semantic_ID`, focus
can transfer to the selected peer; application-owned state remains outside the
physical presentation subtree.

```odin
alicorn.adaptive_begin(&ui, "commit-metadata",
	style=alicorn.layout_style(.Column, height=116),
	label="commit-metadata")

alicorn.adaptive_alternative_begin(&ui,
	"commit-metadata-wide", "Wide",
	minimum_width=380, style=alicorn.layout_style(.Column))
// Describe a Grid or other wide presentation.
alicorn.adaptive_alternative_end(&ui)

alicorn.adaptive_alternative_begin(&ui,
	"commit-metadata-compact", "Compact",
	minimum_width=0, style=alicorn.layout_style(.Column))
// Describe a compact Row/Column presentation.
alicorn.adaptive_alternative_end(&ui)
alicorn.adaptive_end(&ui)
```

The threshold is an explicit minimum-fit requirement, not a global device
breakpoint. There is no hysteresis or iterative solver: one bounded selection
chooses one of two retained alternatives from the incoming width. Both branch
descriptions are reconciled with the application description, so inactive
alternatives still consume description, reconciliation, and retained-node
cost. Keep alternatives modest and measure large or expensive branches before
considering lazy description. Constraint changes do not invoke callbacks or
trigger whole-window re-description loops.
The Layout trace and visual inspector report available width, selected
alternative, rejected alternative, and selection reason. Applications can
query the same data with `adaptive_selection_state`. An unchanged selection
does not reconstruct either branch and preserves true idle behavior.

### Shared-track Grid

Use Grid for aligned property rows and other small desktop-tool layouts. Track
declarations are explicit and map to the same `Layout_Unit` allocator used by
Row, Column, and Split:

```odin
columns := [2]alicorn.Grid_Track{
	alicorn.grid_fixed(88),
	alicorn.grid_fraction(1),
}
rows := [3]alicorn.Grid_Track{
	alicorn.grid_auto(),
	alicorn.grid_auto(),
	alicorn.grid_auto(),
}
alicorn.grid_begin(&ui, "commit-properties", columns[:], rows[:],
	style=alicorn.layout_style(width=480, height=120), gap_x=8, gap_y=4)
author := alicorn.text(&ui, "Author")
_ = alicorn.grid_cell(&ui, author, 0, 0)
author_value := alicorn.text(&ui, commit.author)
_ = alicorn.grid_cell(&ui, author_value, 0, 1)
// Emit the remaining direct children and assign each with grid_cell.
alicorn.grid_end(&ui)
```

`grid_fixed(px)` reserves an extent, `grid_auto()` uses measured item
contributions, `grid_fraction(weight)` shares available space, and
`grid_min_max(minimum, maximum)` is a bounded flexible track (a negative
maximum is unbounded). Auto/Fraction begin with a zero track minimum; explicit
child min constraints and spanning-item min contributions raise flexible track
minima, subject to hard track maxima. Min/max constraints and unresolved
overflow follow the shared allocator. `grid_cell` applies only to a direct
child already emitted inside the open Grid; every child needs an explicit
cell. Indices are 16-bit, so a Grid can declare at most 65,536 tracks per
axis. Rows, columns, gaps, spans, and Start/End/Baseline alignment are
retained.

Pass `layout_boundary=true` when both Grid outer bounds are stable, or set
`layout_boundary_axes` for only the stable dimensions. FIT_CONTENT axes are
not contained. This uses the same invalidation contract as other layout
boundaries.

The solve has a fixed number of stages: collect non-spanning column
contributions, allocate columns, apply one bounded span adjustment, measure
children at their final cell width, then resolve rows and place children. It
does not loop to convergence. Width-dependent text is supported; arbitrary
cyclic sizing and content-sized outer Grids are not. Fixed-row virtual lists
stay virtualized inside a cell because Grid visits only described children.
The inspector's Layout trace records declared, minimum, ideal, maximum, and
resolved values per track, allocator overflow/unused space and redistribution
passes, plus span ranges, contributions, constraint failures, and tracked
Grid traversal work units.

### Scoped style environment

`Style_Environment` carries a compact theme ID, density, normalized text scale,
packed accent override (`style_accent` quantizes RGB to 8 bits per channel), and
`Accessibility_Appearance_Preferences`. Register an immutable `Style_Theme`
with `style_theme_register`; its typed `Style_Color_Role` entries provide
semantic colors, and `font_families` binds semantic font roles to Runtime-local
families. `style_color` resolves a role in the current scope, and
`style_metric` scales a logical metric by the active density. The application
still chooses which app-authored dimensions and paint surfaces use those
values.

Place `style_environment_push` immediately after beginning a container, describe
the subtree, then pair it with `style_environment_pop` before ending that
container. Zero-valued fields in the pushed value inherit from the enclosing
scope, so focused overrides such as `Style_Environment{text_scale=1.25}` remain
composable. Set `accessibility_set=true` when supplying a preference bundle;
otherwise it inherits. Density must be in `[0.5, 3]`; text scale must be
positive and below 100; theme colors use normalized RGBA channels with nonzero
alpha. Accent overrides are opaque and quantized to 8-bit RGB.

Both SDL3 hosts — the SDL_GPU reference host and the hosted SDL3/WebGPU path —
consume the same platform detection in `alicorn:host/sdl3/appearance` and import
supported Windows/macOS accessibility-appearance preferences into a persistent
runtime base. Windows also maps its system `UISettings.TextScaleFactor` to
Alicorn's normalized text scale; macOS reports non-color cues (no general text
scale); Linux reports light/dark when SDL's desktop theme does. The browser host
imports the matching media preferences and the browser's default text size, and
every windowed host reports the color scheme. Applications
that host their own preference source can update appearance preferences
between frames with `style_root_accessibility_set(&runtime, preferences)`, or
pass a known-field `Accessibility_Appearance_Observation` to
`style_root_accessibility_observation_set` when they also have a system text
scale or color scheme. The observation setter returns `false` when the normalized value is
unchanged, invalid, or a frame is open. A pushed scope can explicitly override
text scale or the accessibility bundle for its subtree.

Text scale invalidates typography and metrics. Density invalidates metrics.
Theme and accent invalidate Paint. Increased contrast invalidates Paint and
Material; reduced transparency invalidates Paint and Material; non-color
differentiation invalidates Paint; reduced motion invalidates Material. These
changes do not alter the semantic projection, and unrelated siblings are not
laid out or repainted. Text products shape at
`DEFAULT_TEXT_SIZE * text_scale`. Increased contrast strengthens semantic text,
focus/border, selection-edge, and analytic-relief treatment. Built-in control
recipes apply a final contrast fallback to resolved text, focus, and selection
indicators so a custom theme's role choices cannot silently remove those
signals. Reduced transparency makes semantic theme surfaces opaque and
suppresses translucent analytic outer shadows. Non-color differentiation adds
selected-button underlines; Checkbox checkmarks and Slider thumb outlines use
geometric state markers. `reduce_motion` is available to material/style
producers. Ordinary Buttons can opt focused, selected, hovered, pressed, and
disabled states into bounded fill, opacity, and decorative-translation
transitions; Reduced Motion snaps active tracks, while contrast-sensitive fill
changes remain immediate. They are declared on Button recipes instead of
through `ui.motion`, while sharing the retained owner, clock, and scheduler.
Timed opacity and translation compose with explicit motion; spring-backed style
responses share its property response slot. The scope container must keep
parent-assigned bounds stable while its contents reflow. Theme IDs are immutable
and local to a runtime; do not reuse IDs across runtimes.

`style_appearance_revision(rt)` returns a Runtime-local equality snapshot of
the resolved theme ID and content generation, density, text scale, accent,
accessibility appearance preferences, and system color scheme. Compare it only within that Runtime when an
application caches values it resolved from the active style scope.
`region_begin`
records this snapshot in sparse region side storage and reuses a cached region
only when both its logical content revision and appearance snapshot match.
Changing a host preference or scoped style input therefore rebuilds only the
affected region. Same-ID theme replacement advances that theme's appearance
generation; if a cached region was described under the replaced theme, Alicorn
requests a root description so application-resolved values can be refreshed,
while unaffected regions remain reusable. The snapshot map is keyed by region
ID and does not add storage to every retained node.

`style_theme_replace` updates a registered non-default theme in place between
frames. A replacement that changes only color roles is Paint-only: retained
control recipes, semantic surfaces, and description-resolved text colors are
recomputed for affected nodes without layout. A root description is also
requested when a cached keyed region was described under that theme, so
application-owned values captured inside it can be recomputed. Text,
Text_Field, and Text_Composition ink that defaulted to the theme's `Text` role
is recomputed by the replacement walk; an explicit caller color is never
modified. Metric changes still invalidate the root so application-authored
metric consumers re-describe, and motion-policy changes re-describe declarative
motion requests.

The separate [`theme` compiler contract](themes.md) compiles typed color and
logical-length tokens, aliases, core roles, and namespaced extension roles.
This is not a general selector/cascade system. Button, Checkbox, Slider, Text
Field, and Scrollbar recipes describe semantic color treatment and use retained
`Computed_Style` caches. Semantic surfaces support the flat rectangle fast
path, a source-compatible uniform `corner_radius`, and independent logical
top-left, top-right, bottom-right, and bottom-left radii with flat or analytic-
relief materials. Opposing radii are proportionally reduced together when
they exceed the resolved bounds. Radius changes invalidate surface paint but
do not reshape text or rerun layout. General property resolution and
metric-token dependencies remain outside the current contract. Composable
recipe, fragment, and explicit-context styling remains a private prototype;
see the [#245 research record](research/issue-245-composable-styles.md) for its
precedence model and the decision gate before a public API.

### Experimental scene-local lighting

A prototype experiment (issue #105) can shade a `material_group`'s non-flat
surfaces with one declared point-light set. It is **not** part of the v0.3.0
shipping contract, has no WebGPU/browser host support, and its measured outcome
is a NO-GO (see the
[validation record](validation/issue-105-lighting-proto-2026-11-22.md)). The
API is per frame and paint-stream only:

```odin
alicorn.lighting_group(&ui, group_id, lights[:], ambient=0.48, shadows=true)
```

The runtime emits a single `Lighting_Group_Paint` boundary after the group's last
painted command when the frame has a declaration and at least one non-flat
surface for that group; a frame with a backdrop boundary emits none. Lighting
changes pixels only: layout, clips, painter order, hit testing, focus, semantics,
and input routing never change. One group (8 surfaces, 4 lights) per frame; text
is never a shadow caster. Hosts that do not understand the marker paint the group
normally. The full boundary and determinism contract is in
[the research record](research/issue-105-lighting.md).

The ergonomic `ui.panel` and `ui.box` helpers accept `corner_radii` while
preserving their existing uniform `radius` argument. A nonzero `corner_radii`
value takes precedence when both are supplied. Existing named
`Surface_Shape{kind=.Rounded_Rectangle, corner_radius=...}` literals remain
valid; migrate positional shape literals to
`surface_shape_uniform_corner_radius(radius)`.

`ui.panel`, `ui.panel_begin` and `alicorn.surface_begin` take a `shadow`, for what
floats over other content: `shadow={offset={0, 4}, softness=9, color={0, 0, 0, 0.6}}`.
`softness` is the blur in logical units, 0.5 to 16. The surface must be a rectangle,
rounded or not, with a fill. A shadow takes no space or input and leaves with its
surface. Increased contrast and reduced transparency omit it, so give an edge that
must be seen a stroke too. A shadow hardly shows on a near-black background.

### Button variants and recipes

Buttons use one recipe family with explicit intent rather than inferring their
appearance from their parent container. The default and `.Toolbar` variants
use neutral surfaces; `.Primary` uses the theme accent; `.Quiet` has no idle
surface; `.Tab` keeps an idle tab quiet, then marks the selected tab with
both a surface treatment and an underline; and `.Danger` uses the semantic
danger role for destructive actions, with a danger fill on hover.
Select them at the call site:

```odin
alicorn.button(&ui, "Open", variant=.Toolbar)
alicorn.button(&ui, "Save", variant=.Primary)
alicorn.button(&ui, "Dismiss", variant=.Quiet)
alicorn.button(&ui, "Delete", variant=.Danger)
alicorn.button(&ui, "Files", state=alicorn.Button_State{selected=true}, variant=.Tab)
```

Each `Button_Recipe` names semantic surface/text roles and defines transforms
for focus, selection, hover, press, and disabled state. Transforms blend
semantic roles in this order: focused, selected, hovered, pressed, then
disabled. Later states therefore take precedence while composing with earlier
ones. Focus and semantic-active indicators remain independent overlays. A
recipe may show its focus indicator always or only under keyboard focus
modality. The inspector reports the selected variant, base recipe, active
state transforms, focus policy, and overlay roles.

An immutable `Style_Theme` may override any variant in its
`button_recipes.recipes` array; an undefined variant uses Alicorn's built-in
recipe for that intent, resolved against the active palette. Theme registration
validates transform roles and blend amounts. `Button_State.quiet` remains as a
compatibility spelling for `.Quiet`; new call sites should use `variant`.

#### Looks of your own

An appearance that belongs to your application or component is a `ui.Button_Look`: a
name and a recipe. Declare it once at package scope and pass it to `ui.button`,
`ui.button_begin` or `ui.icon_button`:

```odin
PLAY := ui.button_look("app.transport.play", ui.Button_Recipe{
	surface_visible=true, surface_role=.Accent, text_role=.Accent_Text,
	hovered={surface_role=.Accent_Hover, surface_mix=1},
	pressed={surface_role=.Accent_Pressed, surface_mix=1},
	focus_role=.Focus, semantic_active_role=.Semantic_Focus,
})

if ui.button(ctx, "Play", look=PLAY) { play(app) }
```

Nothing is registered. `look` is the appearance and `style` is the layout. Every state
is mixed as for the built-in variants, and increased contrast and reduced motion apply.

- **The name needs a namespace,** as in `kit.palette.row`. Two packages can then use the
  same last word. Use color roles in the recipe so that it follows every theme.
- **Derive with procedures.** `ui.default_button_recipe(PLAY)`, or of a variant such as
  `alicorn.Button_Variant.Toolbar`, returns a copy to change. A procedure called from a
  package-scope declaration must be `"contextless"`; that is an Odin rule.
- **A theme replaces the whole recipe,** and a look without an entry keeps its own:

```odin
theme.button_looks = []ui.Button_Look_Override{
	ui.button_override(palette_parts.ROW, my_row_recipe),
}
```

`style_theme_register` and `style_theme_replace` copy the entries. Until then the slice is
yours: a procedure that returns the theme must not return a slice literal of its own. They reject two entries
for one look and invalid recipes, and the theme before stays in force.

A button reports a hard error, and draws, in these cases:

| Case | Draws |
| --- | --- |
| A name without a namespace, an invalid recipe, or a material this Runtime lacks | `.Default` |
| The same name declared with two recipes | The first |
| Two names with one ID | The first; the second is `.Default` |
| Both `look` and `variant` | The look |
| More than `BUTTON_LOOK_LIMIT` (1024) looks, which means names are made up at run time | `.Default` for the rest |

Prefer a look to a second theme pushed around some buttons: a theme also changes whatever
opens from inside it, such as a context menu. `Button_Recipe.outline` draws a line inside
the edge, under the focus indicator, with its own role when selected or disabled. The
inspector and `testui` captures name the look and say whether the component or the theme
supplied its recipe; `alicorn.node_button_look` returns the same.

#### Buttons with content of your own

`button_begin(presentation=.Surface)` paints the look (surface, outline, selected marker
and focus indicator, in every state) and leaves the content to the children you describe.
The label is only the accessible name, and the owner needs an explicit size. Use it for
rows and cells. `palette_parts` and `tree_view` do.

`presentation=.Custom` is for compound controls that
need Button's hit testing, keyboard focus, disabled behavior, and accessibility
identity while supplying every visible part themselves. In this mode Alicorn
does not paint the Button recipe, label, selected marker, icon, or focus outline,
and the label remains its accessible name without shaping or affecting
intrinsic layout. Size the owner explicitly and draw its retained children.
Custom presentations should provide a visible keyboard-focus cue; tag its
surface with `.Owner_Focus_Visible` so it follows retained keyboard modality.
For rotary controls, `button_begin` also accepts `pointer_hit_shape=.Circle`.
The pointer target becomes the inscribed circle of the Button bounds;
`.Bounds` preserves rectangular pointer targeting. Focus, keyboard activation,
layout geometry, and accessibility bounds remain the ordinary Button contract.

For example, copy a built-in toolbar recipe, adjust its hover transform, then
register the containing immutable theme:

```odin
theme := alicorn.DEFAULT_STYLE_THEME
toolbar := theme.button_recipes.recipes[int(alicorn.Button_Variant.Toolbar)]
toolbar.hovered = alicorn.Style_Transform{surface_role=.Accent, surface_mix=0.08}
theme.button_recipes.recipes[int(alicorn.Button_Variant.Toolbar)] = toolbar
theme_id := alicorn.style_theme_register(&rt, theme)
```

An ordinary Button recipe can opt individual state properties into retained
transitions. State visuals and transition policies are independent per
property; omitted visuals remain at their ordinary target. Omitted or
zero-duration Timed policies are unspecified during precedence lookup; an
explicit `.Immediate` policy snaps and masks lower-precedence policies:

```odin
import "core:time"

recipe := theme.button_recipes.recipes[int(alicorn.Button_Variant.Default)]
recipe.state_visuals.hovered = alicorn.Button_State_Visual{
    opacity=0.96,
    translation=alicorn.Motion_Vector2{0, -2},
    has_opacity=true,
    has_translation=true,
}
recipe.state_transitions.hovered = alicorn.Button_Property_Transitions{
    surface=alicorn.Style_Transition{duration=180 * time.Millisecond, easing=.Ease},
    opacity=alicorn.Style_Transition{duration=120 * time.Millisecond, easing=.Linear},
    translation=alicorn.Style_Transition{
        response=.Spring,
        spring=alicorn.Motion_Config{omega=18, position_tolerance=0.001, velocity_tolerance=0.001},
    },
}
theme.button_recipes.recipes[int(alicorn.Button_Variant.Default)] = recipe
```

The policy for a state applies both when entering and leaving that state.
When multiple states change in one description, each property uses the
highest-precedence changed state that declares a policy for that property:
disabled, pressed, hovered, selected, then focused. The default zero-duration
Timed policy continues lookup; `.Immediate` stops lookup and snaps. This lets a
simultaneous hover fill change and selection translation change use their own
state policies. Timed responses accept `.Linear` and `.Ease`; a spring response
uses Alicorn's existing critically damped `Motion_Config`. Each property has
its own policy and shares the retained motion owner, clock, and native window
scheduler.

The initial animated properties are the resolved surface fill, opacity, and
decorative translation. Fill interpolation runs only for compatible flat,
opaque surfaces with unchanged text and geometry, and snaps when accessibility
preferences require an immediate/high-contrast result. Timed style opacity
multiplies explicit opacity motion, and timed style translation adds to explicit
translation motion. A style spring uses that property's retained response
slot: explicit motion retargeting an active style spring takes over from its
current sample without a jump; a new style spring snaps while explicit motion
already owns the property. A translation at rest is painted at the nearest whole
device pixel, so its text stays sharp; a moving one is not rounded. Translation
affects paint only; hit testing, layout and accessibility bounds remain logical.
Theme or recipe replacement
establishes a fresh target baseline. Reduced Motion enabled during an active
transition snaps to the newly resolved target.
Gradients, shadows, scale and animated layout remain outside this contract.
The legacy `hover_fill_transition` field remains source-compatible; prefer the
per-state `state_transitions` table for new recipes.

### Checkbox and Slider recipes

Checkbox and Slider each have one semantic recipe family rather than
widget-state color tables. Checkbox parts are `box`, `checkmark`, and `label`;
Slider parts are `track`, `fill`, `thumb`, and `label`. Each part has base
surface, text, and border roles, plus independent state transforms. Transforms
apply in the order selected (checked for Checkbox), hovered, pressed, then
disabled. Focus color and focus-indicator policy are separate overlays, so a
focused checked or hovered control retains its state styling.

Themes can override parts independently without changing control behavior:

```odin
theme := alicorn.DEFAULT_STYLE_THEME
theme.checkbox_recipe.box.border_role = .Focus
theme.checkbox_recipe.checkmark.selected.text_role = .Accent_Text
theme.checkbox_recipe.checkmark.selected.text_mix = 1
theme.slider_recipe.fill.pressed.surface_role = .Accent_Pressed
theme.slider_recipe.fill.pressed.surface_mix = 0.6
theme_id := alicorn.style_theme_register(&rt, theme)
```

The runtime inspector reports each control's state, active transforms, focus
overlay, part roles, and theme-token provenance. Geometry and input remain
owned by the existing controls.

Checkboxes toggle by pointer or Space; Enter is reserved for button activation.
Sliders drag with the pointer, adjust down with Left/Down and up with Right/Up,
and jump to their exact minimum/maximum with Home/End. A slider's `step=0` means
continuous pointer input and one-percent-of-range keyboard steps; a positive
step snaps to the nearest increment from the minimum while keeping both
endpoints reachable. Both controls clamp values to their range and ignore
input while disabled. They do not own application state: store the returned
`value` when `changed` is true. Their default sizes are content-aware; set
`Layout_Style` when a specific size is desired.

### Visual parts

Visual parts compose appearance under an existing retained owner. They do not
create a second interaction model: a static container or semantic surface can
own always-visible parts, while actionable pieces such as a close affordance
remain ordinary nested controls. Use `button_begin` / `button_end` when the
owner needs Button interaction, then tag described descendants with
`visual_part_attach`. Layout, clipping, hit-testing, activation, and focus
continue to come from the normal retained tree and control APIs.

Core part roles include `.Surface`, `.Content`, `.Label`, `.Icon`,
`.Indicator`, `.Selected_Indicator`, `.Overlay`, and `.Focus_Indicator`.
Applications can use `visual_part_extension_id(namespace, name)` for stable,
namespaced parts such as `app.history/ref-badge`; app-specific IDs do not add
new renderer primitives. All retained owners support always-visible parts.
Hover policies require a Button, Checkbox, Slider, Text_Field, or pointer-
interactive custom surface; selected-or-hovered and keyboard-focus-visible
policies currently require a Button. `.Owner_Focus_Visible` is true only while
its owner has keyboard-visible focus; pointer focus does not show it. Button
focus-visible parts suppress their own paint while hidden but keep their
retained children composed, so a themed frame can wrap a custom control's
content. Label parts may inherit the Button's resolved recipe color, while
non-Button owners keep the text style declared by their label node. Inspector
output reports the role, owner, and visibility policy. Keep positioning in
ordinary layout rather than encoding coordinates in a visual-part identity.

### Tab bars

`tab_bar(ui, key, items, options, style)` describes a complete tab bar as one
composite control and returns a `Tab_Bar_Result`. Internally, the retained
tree uses a `Scroll_Region` labelled `tab-bar`, a `Virtual_List`, and one
ordinary `.Tab` Button owner per item. Its label, selected underline, dirty
indicator, and close action are retained descendants tagged as visual parts.
The close action is an independent Button whose activation leaves tab selection
to the application. Part bounds and clipping come from normal layout, and
renderer consumers see generic surface, text, and icon commands.

Each `Tab_Bar_Item` contains:

| Field | Meaning |
| --- | --- |
| `key: UI_Key` | Required, unique, stable identity for this item across descriptions and reordering. |
| `label: string` | Display label for the tab. |
| `selected: bool` | Application-provided selected state. |
| `closable: bool` | Whether the tab presents its internal close action. |
| `dirty: bool` | Whether the tab presents its dirty-state indicator. |
| `semantic_id: Semantic_ID` | Stable logical identity used by the existing semantic drag/drop events. |

`Tab_Bar_Options` supplies `min_tab_width`, `max_tab_width`, `height`, `gap`,
`close_policy`, `drag_type`, and optional `presentation`. Width, height, and gap are in logical window
units. Tabs shrink by equal amounts from the maximum width toward the minimum
width as space becomes constrained. If the bar is still too narrow when tabs
reach their minimum width, it uses horizontal overflow; the selected tab is
kept visible. Accessible Scroll tabs left/right controls appear while the bar
overflows, and the bar also accepts horizontal wheel/trackpad scrolling. The
close affordance is internal to the tab surface, retains a 24×24 logical hit
target, and its hover visibility does not change tab layout or width. The
centered close icon takes its ink from the tab and gets a small flat highlight
under the pointer. Dirty state uses the reserved trailing slot, so switching
between its marker and close icon does not shift the title. For dirty tabs, the
marker remains visible while hovering the tab body and gives way to the close icon when the
pointer enters the close action itself (or while that action is pressed).
Moving into a hidden close slot reveals it, but clicking the invisible slot
without first hovering does not activate Close. `Always` explicitly shows the
close glyph even for dirty tabs. Selection remains visible independently of
the keyboard-focus ring; pointer focus does not add a second focus outline.

`presentation = .Compact` opts into horizontally inset, vertically centered
intrinsic labels and a one-unit selection indicator. It keeps the same 24×24
close target and reserved trailing slot. The default `.Standard` presentation
is unchanged. Typography and colors still come from the ordinary scoped style
environment; the compact variant does not select a platform font or theme.
For example, a compact document header can use:

```odin
options := alicorn.DEFAULT_TAB_BAR_OPTIONS
options.presentation = .Compact
options.height = 32
options.min_tab_width, options.max_tab_width = 150, 180
options.close_policy = .Selected_Or_Hover
result := alicorn.tab_bar(ui, "documents", tabs, options)
```

The close policies are `Always`, `Hover`, `Selected_Or_Hover`, and `Auto`.
`Auto` delegates close-affordance visibility to the component's responsive
policy; applications should not depend on a particular width breakpoint.
`Tab_Bar_Result.action` is `None`, `Select`, or `Close`; for `Select` and
`Close`, `item_index` identifies the corresponding item in the input `items`
slice. The result is a request: the application updates its own selected state
or performs its own close workflow, then describes the resulting state on the
next build.

Provide a nonzero `drag_type` and stable item `semantic_id`s to participate in
Alicorn's existing drag/drop events. The bar identifies semantic sources and
reorder targets, paints a clear insertion marker, and edge-autoscrolls while a
drag is held near an overflowing edge; the application handles the events and
changes its own item order. The widget does not mutate the supplied slice or
own application data.

A dragged tab previews itself. `Tab_Bar_Options.drag_preview_mode` defaults to
`Drag_Preview_Mode.Auto`, which a tab bar resolves to `.Source_Subtree`: when the
drag threshold is crossed the runtime captures the source tab's current paint
commands and moves that inert visual copy with the pointer. Its original visual
slot is hidden during the drag, while its retained node, semantic identity,
logical hit bounds, and drop targets remain in place. The copy is appended to
the end of the display list, so it stays above the strip, the insertion marker,
and neighboring tabs, and it is clipped only by the window viewport. If the
bounded snapshot cannot be captured (more than 512 commands or 2048 text spans,
or a source that painted nothing), the runtime falls back to the label preview;
`.Label` forces that compact card for applications that prefer it.

A label preview names its source. When the drag source node has no label or text
of its own - as with a tab, list row, or icon button, whose visible name lives
in a child text node - the runtime borrows the first painted descendant text
run's value, size, font and style spans and shapes its own copy. An empty
96x28 card therefore only remains for a source that paints no text at all.

`Drag_Preview_Mode.Label` and `.Source_Subtree` still select one presentation
explicitly for any `drag_source`; `Auto` means "the declaring widget's default",
which for a non-tab source is the label card.

`animate_drag_reorder = true` returns `Tab_Bar_Result.item_nodes`, a frame-local
slice mapping each input item to its retained tab root. An application can
retarget `ui.motion` translations on neighboring roots when the proposed
insertion slot changes, then commit the authoritative order on drop. These
translations affect paint only: layout, close targets, semantic bounds, focus,
and native caption hit regions continue to use their immediate logical
geometry. Set `Motion_Target.clip_policy` to
`Motion_Clip_Policy.Follow_Visual` when translated descendants have local clips
that should move with them. Clips outside the animated subtree, including its
scroll viewport and window bounds, remain fixed. The slice is valid only
through the current frame and should not be retained. Ordinary tab bars
allocate and return no item-node slice.

`layout_continuity = true` declares [layout continuity](#layout-continuity) on
the tab strip, so tabs that keep their width slide to their new slot when the
items are reordered, inserted or removed. A change that also resizes the tabs
snaps. Use it or your own `animate_drag_reorder` translations, not both.

`tab_bar_navigate(item_count, selected_index, navigation) -> (index, found)`
computes a navigation target using `Next`, `Previous`, `Index_1` through
`Index_8`, or `Last`. When `found` is true, `index` identifies the target in
the item sequence; otherwise there is no navigation target. Applications
apply a found index to their own state. This helper does not install global
key bindings: Ctrl/Cmd shortcuts and their platform policy remain application
commands.

The retained node kinds distinguish tabs and their close actions internally.
The experimental AccessKit bridge projects a TabList, tabs, and close actions
to Windows/macOS platform accessibility APIs and to Linux AT-SPI. The final
physical acceptance matrix records representative screen-reader checks; see it
for scope and remaining conformance limitations; Linux is covered by automated
AT-SPI contract checks plus the [issue #167 research](research/issue-167-linux-accesskit.md).

## Identity and repeated UI

Identity keys accept common Odin values directly:

- a string such as `key="document-tabs"` for a stable named item;
- a `u64` such as `key=item.id` for a numeric item identity;
- `key_pair(first, second)` when identity depends on two numeric values.

`ui.key_string`, `ui.key_u64`, and `ui.key_pair` construct explicit `UI_Key`
values when a public API asks for one. `ui.Runtime` and `ui.Application_Key`
are aliases for the types used by `ui.run` callbacks; they do not create a
second runtime or input model.

Use `if ui.key_scope(ctx, item.id) { ... }` to identify a reusable component
and all its children. Its required `UI_Key` accepts strings, `u64` values and
`ui.key_pair(a, b)`. It forwards the application call site to the existing
runtime key scope, adds no layout node, and closes on block exit, including
early `return`, `break` and `continue`. Use it directly as an `if` condition;
assigning its result or combining it with short-circuit conditions changes the
deferred cleanup scope. Nested scopes are relative to their enclosing identity
parent. The lower-level `component_begin` / `component_end` and
`key_scope_begin` / `key_scope_end` remain available for manual scope control.

Keys follow logical items through filtering, insertion, and reorder; indices
and labels are not durable identities. Duplicate keys in one scope are
diagnostics, not an implicit request to use position. A duplicate identity
diagnostic reports the first and conflicting declaration, their call sites,
keys, and enclosing scope path, with a suggested correction. These diagnostics
are always enabled in all build configurations; they do not fall back to
position-based identity. See [Hard authoring errors](#hard-authoring-errors)
for how a host reports them.

### Hard authoring errors

A hard authoring error is a mistake in an application's description that the
runtime rejects deterministically: repeated or ambiguous widget identity,
unbalanced key scopes and component scopes, and invalid arguments to a
component. Every hard error flows through one producer, so every host and
`testui` shares one contract:

- **Rejection is deterministic and identical in every build.** The first
  declaration keeps the identity and the conflicting later one is rejected
  (its `emit` returns `0`). The runtime never invents a positional identity.
  Release builds differ only in whether the report is printed.
- **Hosts report without the inspector.** `ui.run` native windows (primary and
  secondary), the SDL3 WebGPU, browser and plugin hosts call
  `hard_error_flush(rt, host)` after each description and print one
  `[alicorn] hard authoring error (<host>)` block to standard error, or to the
  browser console as one `console.error` on js targets.
  Output is on when `ALICORN_HARD_ERROR_OUTPUT` is true; its default is true for
  `-debug` and `-o:none`/`-o:minimal` builds and false for `-o:speed`/`-o:size`.
  Override it with `-define:ALICORN_HARD_ERROR_OUTPUT=true|false`.
- **Reports are bounded.** Messages are deduplicated within an *episode*, the
  run of frames from the first error to the first clean frame. At most
  `HARD_ERROR_EPISODE_LIMIT` (8) distinct messages are kept; further
  messages are counted in one overflow line (a lower bound, "at least N", once
  more than 32 are seen in an episode). The same collision repeated every
  frame prints once, and a recurrence after a clean frame prints again. A valid
  frame compares two counters and allocates nothing.
- **The state recovers.** `Runtime.hard_error` and `Runtime.diagnostic` are cleared
  by the first description that completes without a new hard error, so fixing the
  code restores normal behavior without restarting. Counters, retained identity
  and idle behavior of valid frames are unchanged.
- **Hosts may redirect.** `hard_error_set_sink(rt, data, proc(data, text))` sends
  each report to a log, HUD or test recorder in every build configuration.
  `hard_error_outcome(rt)` returns `{active, sequence, diagnostic}`;
  `hard_error_sequence(rt)` lets a caller test "did a hard error occur during this
  step"; `hard_error_drain` and `hard_error_pending` let a host assemble its own
  report.

Existing hard errors are inventoried in
[issue-301-302-hard-errors-and-testui](research/issue-301-302-hard-errors-and-testui.md).
Recoverable conditions that already substitute a documented value remain hard
errors as before, and advisory trace events (mutation and continuity
diagnostics) remain non-hard; this contract does not promote them.

## Collections and panes

- `ui.row`, `ui.column`, `ui.panel` and their begin/end forms accept
  `overflow: ui.Overflow` and typed `sizing`. `.Default` preserves `clip`,
  `.Visible` permits overflow and `.Clip` clips. Combining `clip=true` with
  `.Visible` is an error. `.Scroll_X`, `.Scroll_Y` and `.Scroll_Both` create
  a focusable Scroll View with the container's identity and accessible label.
  Changing axes preserves offsets on shared axes, resets disabled axes and
  releases a dragged scrollbar if it disappears. Sizing remains independent.
  See [layout examples](layout.md#choose-what-happens-when-content-overflows).
- `if ui.scroll_column(ctx, "Settings", gap=12) { ... }` opens one vertical,
  clipped, keyboard-focusable region. It is published as a named Scroll View;
  `label` is its accessible name and its semantic Focus action targets the same
  retained region. Describe all its children directly in the block. Alicorn
  measures them at the available width and closes the region on block exit. It
  takes the remaining height by default (`height=-1`, `grow=1`). Set a positive
  `height` for a fixed viewport. `gap` defaults to zero and `line_height` to 24
  logical units per arrow-key step. Use a stable `key` for repeated regions.
  Prefer `column(overflow=.Scroll_Y)` when sizing should follow the ordinary
  Column rules. [Form example](../examples/02_form/main.odin).
- `if list, ok := ui.virtual_list(ctx, item_count, row_height, key=...); ok { ... }`
  opens the existing retained fixed-height list and closes both scroll/content
  scopes automatically on block exit, including `return`, `break` and
  `continue`. Emit only `[list.first, list.last)` and key rows by data identity.
  Each row must occupy exactly `row_height`; counts are nonnegative, and heights
  and the resulting content extent must be finite and positive (an empty list
  is valid). `width=-1`, `height=-1`, `grow=1` are the defaults; `label` and caller
  location preserve diagnostic context. The `ui.Virtual_List` handle aliases
  the runtime's `Virtual_List_Handle` and is borrowed for this description.
  `list.content` is the container whose direct children are the realized rows,
  for example to declare [layout continuity](#layout-continuity). Use the call
  directly in the `if` initializer and let its deferred cleanup close the
  scopes.
- `virtual_list_begin` / `virtual_list_end` return the visible row range for a
  fixed-height list. Emit only those rows, and key each row by its data identity.
- `current=ui.current_row(row, query)` on `ui.virtual_list` and
  `virtual_list_begin` names the row the person is on. The list scrolls just far
  enough to show it when it opens and when `row` or `query` changes; a row that has
  not arrived yet is shown when it does. A resize keeps the row in view if it was
  in view. Otherwise the person may scroll away. Pass the search text as `query`, so
  a new search shows its first result. A negative row names none, and a `restore`
  position wins when the list opens. It follows an index: in a list that gains rows
  in the background, use `virtual_list_ensure_visible` when the person moves.
- `field=` on `ui.current_row` is the node of the text field that keeps the keyboard
  while the person moves through the rows, usually `field.node`. The field then tells
  assistive technology which row it points at: the row's own semantics, or the first
  control inside a row that is only layout. Describe each row as one direct child of
  the list, keyed by its data. A row that does not exist, or is scrolled out of view,
  is not named. While a row is named, macOS and Windows report that row as focused
  instead of the field; keyboard focus does not move. Tests read
  `testui.Element.active_descendant_id` on the field.
- `virtual_list_ensure_visible` scrolls a fixed-row item into view once, for
  example to show something other than the current row. Lists of variable-height
  rows use `virtual_list_variable_ensure_visible`.
- **A keyboard-focused control's focus indicator stays visible above its own
  content**, subject to clipping and to higher layers. A focused scroll region or
  virtual list therefore outlines itself after its rows and scrollbars, along its
  rounded contour if it has one, and a focused button outlines itself after its
  children. Later siblings, menus and modal overlays still
  cover it. An outline from pointer or programmatic focus stays in the region's
  background, under its content. A composite control that draws its own focus
  indicator must keep the same guarantee.
- `scroll_region_begin/end` and `virtual_list_metrics` are lower-level tools
  for custom or variable-height scrolling layouts.
  Use `content_height_auto=true` with `scroll_region_begin` when all content is
  described as retained children; Alicorn measures those children at the
  assigned width and derives the scroll extent (including text wrapping). Keep
  an explicit `content_height` for virtualized or otherwise unrealized content.
  For a horizontal viewport use `axes=.Horizontal, content_width_auto=true`
  with a Row or Column style. For two axes use `axes=.Both` and enable
  both `content_width_auto` and `content_height_auto`.
  A Row sums natural widths and gaps. A Column takes the widest child.
  Padding reduces the viewport once. Positioned children do not contribute.
  Text uses its single-line width unless bounded by an authored width or
  maximum. Row growers start at measured widths and share surplus.
  Stretch fills the larger of viewport and content widths within child bounds.
  Percentages still require a definite parent and use its inner width.
  Automatic width requires a horizontal axis and rejects a nonzero
  `content_width`. The opening handle uses the previous
  extent (zero initially). Read `scroll_region_state` after layout for current
  geometry. Keep explicit extents for unrealized content.

  ```odin
  strip := alicorn.scroll_region_begin(ctx, key="tools", axes=.Horizontal,
      content_width_auto=true, focusable=true,
      style=ui.layout_style(.Row, height=56, gap=8, clip=true))
  if strip.id != 0 {
      ui.button(ctx, "Open project")
      ui.button(ctx, "Export selection")
      alicorn.scroll_region_end(ctx)
  }
  ```

  Set `focusable=true` to enable keyboard scrolling: arrows move by one line,
  Page Up/Down move by one viewport, and Home/End jump to the content bounds.
  `scroll_region_begin(..., focus_visual=.Content)` opts one region out of the
  generic rectangular focus outline. The public `Scroll_Focus_Visual` enum has
  `Outline` (the default for every existing scroll region and list) and `Content`.
  With `Content`, the caller must provide a visible focus indication within the
  content, such as an editor caret or active line, and a visible fallback when
  those cues are outside the viewport. This is presentation only:
  focusability, keyboard focus and traversal, native text input, semantic focus,
  and accessibility are unchanged. Changing the option rebuilds paint without
  triggering measurement or layout. Cached subtree reuse retains the policy;
  an explicit description that omits the option restores `Outline`.
  `scrollbar_thumb_role` optionally selects a namespaced theme extension color
  for that region's thumb; a missing role falls back to the theme's ordinary
  scrollbar recipe. Hover and pressed transforms still apply. This affects
  paint/style resolution only, not the reserved track, logical scroll width,
  drag mapping, or layout.
- `split_begin`, `split_first_begin/end`, `split_divider`,
  `split_second_begin/end`, and `split_end` compose a retained two-pane split.
  Nest splits for additional panes; nesting direction determines how resizing
  propagates.

### Semantic focus in virtualized views

Keyboard focus, application selection, and the logical entity being operated
on are separate state. Use `Semantic_ID{namespace, value}` to identify an
entity without tying it to a retained node. Set it with
`semantic_focus_set(runtime, id, owner)`, then call `semantic_bind(ui, id)`
immediately after describing a node that currently presents it. Use a stable,
focusable ancestor as owner, such as a virtual list (`focusable=true`).

When the bound row is virtualized away, the runtime retains the semantic ID,
clears its realized node, and keeps keyboard focus at the list owner if focus was
on that row. A later matching `semantic_bind` reconnects the presentation.
Resolution is scoped to the requested owner; a duplicate ID elsewhere is never
used as an implicit fallback.
`semantic_focus_clear` clears the logical identity; this does not change the
application's selected item. `semantic_focus_state` and `inspect(runtime)` show
the identity, owner, and current realization.

### Durable UI restoration

Applications persist logical presentation values such as a preferred split
extent, a scroll offset, or a `Semantic_ID`. They create a fresh runtime-local
request token with `restore_token_next(runtime)` when applying those values to
a new Runtime. Tokens and retained `Node_ID` values are transient; do not write
them to a session file.

`split_state(runtime, id) -> (Split_State, bool)` is passive readback for a
currently active split. `preferred_position` is the application's logical-unit
preference; `position` is the allocated first-pane extent and may be clamped.
`bounds` describes the current split box. Persist the preference, rather than a
temporarily clamped allocation. Applications choosing a ratio schema perform
that conversion themselves using their declared split geometry. Scroll offsets
from `scroll_region_state` are logical content coordinates, bounded by the final
content extent minus viewport extent; they are not physical pixels.

Pass `Split_Restore_Request{token, preferred_position}` to `split_begin`, or
`Scroll_Restore_Request{token, offset_x, offset_y}` to `scroll_region_begin`,
`virtual_list_begin`, or `virtual_list_begin_variable`. A split keeps the
preferred position separately from the size that current pane constraints
allow. A virtual list seeds its first range from the requested offset, then the
native host may run one corrective description if final viewport geometry
changes the range before presentation.

Use `semantic_focus_restore_request(runtime, id, owner, token)` to restore a
logical virtual-list target. It never moves native keyboard focus and it only
realizes a matching `semantic_bind` under the requested owner. It remains
deferred while the row is virtualized or unavailable under that owner.

`restore_state_query(runtime, control, target, token)` reports Requested or
Deferred progress and one terminal Applied, Clamped, Cancelled, or Superseded
outcome. Readback is passive. `restore_cancel` cancels a matching pending token.
A newer request supersedes an older pending request for the same control;
direct scroll input cancels pending scroll restoration. When geometry clamps a
value, the report retains both the application preference and resolved value.
`inspect(runtime)` and the bounded restore trace show the request values,
outcome, reason, and layout generation.

See [durable restoration](durable-ui-restoration.md) for a process-restart
fixture, lifecycle guidance, and the Scratchpad consumer contract.

### Semantic model and collections

The runtime maintains backend-neutral semantic entities independently of
retained visual nodes. Built-in controls receive semantic descriptions, and
applications can describe additional roles, labels, values, states, actions,
and parent relationships. The first composite proof is the Tab Bar: its
TabList contains semantic Tab items and per-tab close actions; underline,
dirty marker, hover surface, and other paint-only parts do not become separate
semantic entities.

`semantic_augment(ui, description, states_add, actions_add)` adds metadata to
the most recently described control without replacing its role, name, value,
existing states, or advertised actions. Built-in defaults are projected first
when the control has no custom semantic role. State and action sets are
unioned, so a component can add a spoken description or an extra action without
reconstructing the Button or losing its disabled/selected contract. A requested
`Press` action is not appended when the described control is disabled or its
semantic state already includes `Disabled`.

`semantic_live_region(ui, announcement, atomic=true)` annotates the most
recent semantic description for screen-reader announcements without moving
focus. Apply it immediately after describing a custom `Status` or `Alert`;
pass `.Polite`, `.Assertive`, or `.Off` to set or clear the announcement policy.

The low-level runtime `text()` description does not create a semantic entity
by default; call `semantic_static_text(ui)` immediately after it for standalone
informational copy. In contrast, the beginner-facing `ui.text()` exposes
informational text as `Static_Text` by default, with `decorative=true` as the
visual-only escape hatch. The AccessKit adapter maps static text to Label and
uses the entity's value as its spoken content. Do not separately annotate text
that already names a control, or the accessible name may be announced twice.

Editable document text uses one `Text_Area` with logical `Text_Run` children,
independent of the rows realized by the visual editor. Describe the area on its
focusable viewport, then publish ordered text runs with
`semantic_text_run_set(runtime, run_id, area_id, value, character_lengths,
tree_order)`. Each `character_lengths` entry is the UTF-8 byte length of one
selectable unit; entries must be positive and sum to the run's value length.
Publish the current directional caret/selection with
`semantic_text_area_selection_set`, using `Semantic_Text_Position` endpoints
that refer to run IDs and selectable-unit indices. The position conversion
helpers `semantic_text_run_byte_offset` and
`semantic_text_run_character_index` translate only exact selectable
boundaries; offsets inside a unit are rejected. `semantic_text_area_remove`
retires a closed editor's area and its direct text-run children.

Advertise `Set_Text_Selection` and `Replace_Selected_Text` on an editable area
as needed. The native AccessKit adapter validates and queues these actions; the
application drains them with `semantic_request_pop` and applies them through
its normal editor selection/edit path. `Replace_Selected_Text` carries the
replacement string in the ordinary owned `text_value` event payload. The
AccessKit C ABI stores each selectable unit's byte length in `uint8`, so a
single unit longer than 255 bytes cannot be represented directly. Word starts
and per-character geometry are not yet projected. These APIs provide a
runtime/bridge contract; application-level text projection and screen-reader
behavior still need end-to-end validation.

Built-in single-line `Text_Field` controls create one stable `Text_Run` child
internally. The runtime publishes committed text and caret/selection positions
as one semantic update, including updates caused by typing, pointer placement,
and keyboard caret movement. Native text-selection actions update the retained
field directly. IME preedit is not exposed as committed text. Native AccessKit
bounds are transformed from logical Alicorn rectangles to window-relative
physical pixels, and backing-scale changes force a geometry refresh.

For a slider whose numeric value needs a human-readable representation, call
`semantic_range_value_text(ui, value)` immediately after `slider_f32`. This sets
the optional semantic string value while preserving numeric value/minimum/
maximum/step. The application owns units, precision, and locale; for example,
a normalized `0.65` may be described as `65%`. The string is exposed alongside
the numeric range through the native accessibility adapter.

`semantic_snapshot(runtime, allocator)` returns an owned full snapshot; release
it with `semantic_snapshot_destroy`. `semantic_snapshot_borrow` does not copy text:
its strings belong to the runtime and are valid until the runtime next changes.
Release it with `delete(snapshot.nodes)`. `semantic_update_since(runtime, from_revision)`
exposes the current keyboard-focus ID and at most the newest revision
transition (`from_revision` → `to_revision`). A consumer can apply a delta
only when its base equals `from_revision`. A caller already at the current
revision gets an empty update; any other base must match the single retained
transition or requires a full snapshot. Delta ID slices are runtime-owned and
valid only until the next semantic commit or runtime destruction. These APIs
belong to the internal runtime package; the native host AccessKit adapters on
Windows, macOS, and Linux consume their snapshots and deltas without becoming
the semantic source of truth.
The snapshot's keyboard-focus ID is distinct from application selection and
logical semantic focus; Alicorn does not currently define a separate
screen-reader review-focus state.

For a large collection, `semantic_collection_begin` describes the collection
and its logical count, realized range, selected ID, current ID, and optional
semantic parent. Passing `parent` names the collection's place directly, which
is how a popup `List_Box` belongs to its `Combo_Box` trigger when the visual
ancestry does not express that relationship; leaving it zero keeps the default
nearest described semantic ancestor. `semantic_collection_item` attaches
semantics to a presented row, while
`semantic_collection_virtual_item` records a logical item without creating a
visual node. An item's own `parent` names a subgroup such as a labeled Select
group, so collection-level and item-level parenting compose. `semantic_collection_begin` can also advertise collection actions
such as forward/backward scrolling; applications handle those through the same
semantic request queue. `semantic_collection_selection_set` updates the collection's
selected/current identities during description. Virtual items include their
logical position and total set size. Describe only a bounded working set—such
as visible rows plus a small navigation horizon—and let Alicorn prune items
that leave it. Current, selected, and semantic-focused items remain pinned
outside that range. Applications own the logical identities and must describe
the items they want retained; this is not a callback that can discover an
arbitrary item on demand.

**Removed from the UI versus not currently materialized.** Removing a visual
node removes its semantic entity in the same reconciliation unless the entity
is explicitly logical: a virtual item created with
`semantic_collection_virtual_item`, a realized collection row still named by a
live collection's `selected_id` or `current_id`, or the target of an explicit
`semantic_focus_set` identity. A realized control that merely carries the
`.Selected` or `.Current` state bit is not made logical by that bit; when its
node retires or is filtered out, its `Selected` control, selection references,
and stale actions disappear immediately. Removing an entity also clears any
collection `selected_id`/`current_id` and semantic-focus reference that named
it, and closing a collection drops its members. A visible motion exit (#142)
is presentation only: the picture may linger while the semantic node is
already gone.

Filtering or deleting an item from a logical collection is the application's
update boundary. If the item really left the logical collection, remove it
from the described working set and clear or update the collection's
`selected_id`/`current_id` to a surviving item (or zero); keyboard focus moves
to a surviving control through the normal focus fallback. If the deleted item
was an explicit `semantic_focus_set` target, also call `semantic_focus_clear`
or point `semantic_focus_set` at a surviving logical entity; logical focus is
application-owned and otherwise reconnects to the same `Semantic_ID`. If it is only
outside the virtualized viewport, keep it logically represented—describe it
with `semantic_collection_virtual_item` each frame or keep it named in the
collection's selection/current metadata—so valid offscreen selection stays
exported. This keeps bounded export (#253) without retaining a detached
Selected ghost after removal.

`semantic_action_request` requests an advertised action. Supported realized
Press/Select/Focus operations use Alicorn's existing activation or focus path;
`Press` on a button activates it whatever role the button publishes, so a tree
row or list option reports the press as its ordinary button result;
logical-only operations and other domain actions are queued for the
application. `semantic_reveal_request` is separate: it queues a Reveal request
for a logical collection item and does not synthesize a click or require that
item to have a visual node. Drain queued events with `semantic_request_pop`
during the application wake and release an event's transferred text value with
`semantic_request_event_destroy`. The application decides how to perform the
operation or reveal/scroll the item and then describes the resulting state.

Describe a scroll region as a `Scroll_View` to make it accessible:

```odin
region := alicorn.scroll_region_begin(ctx, key=alicorn.key_string("log"), content_height_auto=true)
_ = alicorn.semantic_description(ctx, .Scroll_View, "Build log")
```

The runtime then does the following without application code:

- It publishes `Semantic_Node.scroll`: the position and maximum for each axis
  whose content overflows. Any described node on a scroll region gets this,
  including a virtual list's collection.
- It advertises and performs `Scroll_Forward` and `Scroll_Backward`, one
  viewport at a time, while the content overflows. A region that overflows only
  horizontally pages left and right; one that overflows both ways pages up and
  down. A collection's scroll actions still reach the
  application as requests.
- It adds `Scroll_Into_View` to the controls described inside. For those,
  `semantic_reveal_request` scrolls every region around the control directly
  and queues no event. Collection items still queue Reveal.

An undescribed region behaves as before. Assistive technology uses only part of
this today: on Windows and macOS it can request `Scroll_Into_View`, but
AccessKit's adapters there do not expose scroll position or paging (see the
[research record](research/accesskit-scroll-upstream.md)). The browser host does
not export scroll position.

`focusable_descendants(runtime, root, destination)` is an allocation-free
query for dialog initial focus and focus-cycle validation. It returns active,
enabled, visible focus candidates under the retained root in traversal order,
filtered by the current modal boundary. The output buffer is caller-owned;
`written` is its filled prefix and `total` reports the full count. The query
observes the last completed description, so use it between frames (for example,
in an after-frame callback) before choosing a focus target.

The million-item tests exercise bounded retained semantics with visible-only,
visible-plus-horizon, and current/selected/focused-pinned policies. The
AccessKit adapter exports that bounded working set. Those tests alone do not
prove real screen-reader navigation across gaps. The final Windows/macOS
physical acceptance separately confirms representative bounded virtualized
traversal; the Linux #167 research confirms bounded AT-SPI tree export but not
AT-SPI paging/action traversal across gaps. See the
[acceptance matrix](validation/issue-103-final.md) and
[Linux #167 research](research/issue-167-linux-accesskit.md) for the tested
scope and record limitations.

#### Compound roles: menus, grids, radios, progress, and tables

These compound families publish explicitly; Alicorn supplies no hidden defaults
for them. `Menu_Item` items may live in a `Menu` collection. `Grid_Cell` items
may live in a `Grid` collection and remain distinct from static-table cells.
`Radio_Button` items live in a `Radio_Group` collection. `Progress` presents a
value through the shared numeric fields. `Table` contains `Table_Row`
collections, and each row contains `Table_Cell`, `Table_Column_Header`, or
`Table_Row_Header` items.

| Semantic role | AccessKit role |
| --- | --- |
| `Menu` | Menu |
| `Grid` | Grid |
| `Grid_Cell` | GridCell |
| `Radio_Button` | RadioButton (16) |
| `Radio_Group` | RadioGroup (102) |
| `Progress` | ProgressIndicator (101) |
| `Table` | Table (25) |
| `Table_Row` | Row (6) |
| `Table_Cell` | Cell (2) |
| `Table_Column_Header` | ColumnHeader (22) |
| `Table_Row_Header` | RowHeader (21) |

`Menu`, `Grid`, `Radio_Group`, `Table`, and `Table_Row` are collection owners,
so `semantic_collection_begin` accepts them. `Grid_Cell` is the interactive
grid-cell role; use `Table_Cell` when describing static document data. A radio
publishes its own role,
`Checked` state, and `Press`/`Focus` actions; `semantic_action_request` routes
`Press` through the same retained control activation as a Button. A table row is
itself a collection, so a cell's `position_in_set` is its column coordinate and
its `collection_id`/`parent` name the row. An item's own `parent` can name a
group inside the row (for example a shared column-header group) exactly as it
can inside a list box. Publish header rows and cells with the same APIs; use
`semantic_collection_virtual_item` with a `Table_Row` role for logical rows that
are outside the realized window. `semantic_numeric_range(ui, value, minimum,
maximum, step)` supplies numeric properties for a `Progress` or `Slider`; the
human-readable value stays in the description's `value`.

### Accessibility boundary

The semantic store and snapshot/delta API are backend-neutral runtime data;
the native host projects them through AccessKit 0.23.1 on Windows and macOS
and through AccessKit's AT-SPI (Unix) adapter on Linux.
Activation produces a bounded full snapshot, while later updates require an
exact base revision and fall back to a snapshot on mismatch. Removed semantic
entities arrive as explicit delta removals, and their former parents are
republished with updated child lists; selection and keyboard-focus references
to a removed entity are not exported (see "Removed from the UI versus not
currently materialized" above). Actions route by stable `Semantic_ID` through
semantic action/reveal requests, never fake pointer input; an action addressed
to a removed entity is rejected instead of lingering as a detached control.
The adapter covers common controls, text fields/areas/runs,
SetTextSelection and ReplaceSelectedText actions, Tab/TabList, list boxes and
options, combo boxes, radio groups and radios, progress indicators, tables with
row/cell/header roles, status and alert live regions, and the bounded-collection
slice. On Linux the AccessKit Unix 0.24.0 transport currently limits AT-SPI
`EditableText` to `SetTextContents` and selection/caret changes, exposes
`click` rather than paging through the Action interface, announces the node
name rather than a separate string value, and has no Wayland window position;
see the [Linux #167 research](research/issue-167-linux-accesskit.md).

The final physical acceptance matrix confirms representative Windows and macOS
screen-reader behavior, including bounded virtualized traversal. Exact reader
versions and some per-session traces were not recorded. This remains
experimental rather than comprehensive accessibility conformance; Linux has
automated AT-SPI client contract coverage but no physical Orca session yet,
and custom context-menu semantics may be incomplete.
Semantic updates remain dirty-driven; activation can cause a bounded one-shot
wake but never starts idle polling. Native host menus and dialogs are OS-owned
services. See the [final acceptance matrix](validation/issue-103-final.md),
[Linux #167 research](research/issue-167-linux-accesskit.md),
[screen-reader validation record](validation/accessibility-screen-reader.md),
and the [guide's accessibility status](guide.md#accessibility-status).

## Transient modal surfaces

`modal_overlay_begin(ui, key, style, backdrop_color)` and
`modal_overlay_end(ui)` describe a viewport-sized modal root after the normal
workspace root has been closed. Its subtree paints above the workspace and
owns hit testing, wheel input, and focus traversal while present. The app
handles dismissal; Alicorn moves focus in when the overlay opens and returns it
when the overlay closes. Use a stable key so retained input state survives
rebuilds. The
overlay fills the viewport, but generic child containers do not auto-size to
their descendants; transient panels need an explicit or application-computed
height.

### Focus in modal overlays

Opening an overlay focuses its first focusable control. To choose another, call
`ui.initial_focus(ctx)` right after describing it, or pass its node. The
runtime form is `alicorn.modal_initial_focus(ui, node)`.

```odin
_ = ui.text_field(ctx, "Find a file", &app.query, key="query")
_ = ui.initial_focus(ctx)
```

- Call it on every description. A flag that you clear after one call works too.
  It acts only while the overlay opens, so it never takes focus back later. That includes a control added by a corrective
  description in the same turn, but not one that arrives after a load; use
  `alicorn.focus` for that.
- If the node cannot take focus, its first focusable descendant does. With
  several calls, the first control that can take focus wins, so a disabled one
  falls through to the next.
- Outside a modal overlay it does nothing.

Closing an overlay returns focus to the control that had it, in the same frame:

| Case | Focus goes to |
| --- | --- |
| Nested overlays | The control in the overlay beneath, then the original opener |
| One overlay replaces another | The original opener, once the replacement closes |
| Opened from a context menu | The control the menu was opened from |
| Opened by an assistive press | The control that was pressed, as after a click |
| The opener is gone or disabled | The control beside it, as [below](#when-a-focused-control-goes-away) |
| The app wants somewhere else | Call `alicorn.focus` from `ui.after_frame` or `on_after_frame`, once the overlay has left the tree |

Each window keeps its own record. When an overlay takes or returns focus,
Alicorn requests one more description, as `alicorn.focus` does, because an
application may describe from the focused node.

### When a focused control goes away

A focused control that is disabled or removed hands focus on in the same frame,
to the first of these that can take it:

1. the next control beside it, then the previous one;
2. its container, if that is focusable;
3. the same again around the container, and so on outwards;
4. the first control in the window.

Focus therefore stays in the group it was in while anything there can take it.
A disabled group member may be followed by a control that does something quite
different, so call `alicorn.focus` if another one suits the task better. The
removed control's semantic entity leaves the accessibility tree in the same
frame and rejects stale actions; a motion-presence exit can still paint its
picture, but that ghost has no semantic node or focus reference.

A virtual list row that is removed or scrolls out of the realized range hands
focus only to a focusable container, never to another row. Use
[semantic focus](#semantic-focus-in-virtualized-views) to keep it on the item.
Closing a dialog is different: if the row that opened it was deleted, focus
returns to the row beside it.

### Tooltips

Call `tooltip(ui, text, delay_ms)` immediately after describing the control that
owns the help text. The default delay is 500 ms; Alicorn retains the label with
that node and anchors a small popup to its bounds. The native event loop waits
for the one-shot hover deadline instead of polling. The popup flips and clamps
to the viewport, remains hit-test transparent, and never takes keyboard focus.
Pointer exit, a press, keyboard input, focus loss, or a modal/context menu
dismisses it. Once shown or dismissed, no recurring timer remains armed.

A tooltip wears the theme in scope where its control is described, including a
nested one: `.Surface` for the background, `.Border` and `.Text`. A visible
tooltip follows a theme change. Without a theme of your own, or under the default
theme, it is dark blue-grey. A translucent `.Surface` is flattened over
`.Window_Background`, so what lies under the tooltip does not show through. If
the theme's text has less than 4.5:1 contrast with that background, the text is
black or white instead; increased contrast also gives the border at least 3:1.

### Text field undo and editing menu

Each edited `Text_Field` keeps bounded undo history under its stable identity.
Nothing is allocated for a field until it is edited, history survives focus
changes, and it is released with the node. All fields share 256 KiB of retained
allocations, the least recently edited giving up space first;
`text_history_set_budget` changes that, and a negative budget turns history
off. A run of typing or deleting is one step
per word, ended by a caret move or a one-second pause; word and line deletion,
cut, paste and a composition commit are single steps.

The application still owns the value, and the description that follows an edit
answers it. The new text accepts the edit. The previous text refuses it, and
earlier undo steps still work. Any other change to the value, then or later,
discards the field's history, and restoring an earlier string does not bring it
back. An application that rewrites input, or adopts it only after a delay,
therefore gets no undo. Reusing one field identity for unrelated content that
holds the same text cannot be detected; call `text_history_release` then.

The default editing menu offers Undo, Redo, Cut, Copy, Paste, Delete and Select
All. It opens only after the application has declined: a menu opened from
`on_pointer` or `on_key`, or a later `context_menu_open`, replaces it, and an
interaction scope that claims the secondary press keeps it. Suppress it for one
field with `ui.text_field(..., context_menu=false)` or
`text_field_context_menu_suppress`. A generic `text_input_target` never gets it.
It needs a host that delivers edits (`ui.run`, the hosted runtimes and `testui`
do; a bare Runtime does not until `text_field_change_sink_bind`).

The caret of a focused field blinks (`caret_blink_next_deadline`,
`caret_blink_advance`; hosts include the deadline in their wait, as for
tooltips). It stays solid while the field has a selection or composition, under
reduced motion, in an inactive window (`text_caret_blink_set_window_active`), or
when the platform disables blinking (`text_caret_blink_configure`). The pointer
shows a text cursor over editable fields and selectable text (`pointer_cursor`;
hosts apply it). `text_field_focus_visual(ui, node, .Content)` or
`ui.text_field(..., focus_visual=.Content)` draws no focus ring, focused border
or browser focus marker for a field whose caret and surrounding panel already
show focus, such as a palette's search field; keyboard and accessibility focus
are unchanged.

### Context menus

`context_menu_open(runtime, anchor, restore_focus_to, width, item_height)` opens
one retained, single-level menu at a logical viewport rectangle. For a
pointer-anchored menu, pass `Rect{x, y, 0, 0}`; for keyboard invocation, pass the
focused control's bounds (or use `context_menu_open_for_focused`). The runtime
places the menu beside the anchor, flips it when space is short, and clamps it
to the viewport. Describe the ordinary root first, then, while the menu is
open, call `context_menu_begin`, add `context_menu_item` and
`context_menu_separator` entries, and finish with `context_menu_end`.

The app owns the context entity and command handler. Menu items use the same
`Action_ID` registry as native menus and return the selected ID from
`context_menu_end`; Alicorn never invokes application callbacks. A registered
disabled action is not focusable or activatable. Up/Down, Home/End, Enter/Space,
Escape, outside-click dismissal, focus restoration, and the full-viewport input
blocker are runtime behavior. If the app omits the menu on the next description,
the runtime closes it. The host exposes `POINTER_BUTTON_SECONDARY` for secondary
click and maps Shift+F10 to `Application_Key.Context_Menu`; the app should open
the menu from its focused/semantic target and call `context_menu_open`.

The popup is a top-level transient layer, so it is not clipped by its invoking
pane. This first primitive is single-level and has no submenu, checkmark, or
embedded-widget model.

### Select controls

`select_control(ui, key, label, options, selected_key, style)` describes a
single-choice control. Each `Select_Option` has a stable `key`, a nonempty
`label`, and an optional `disabled` flag. Keys must be unique, the
current value must be present, and one control accepts at most 128 options.
The returned `Select_Result` is controlled: when `changed` is true, store
`selected_key` in application state and pass it to the next description.

Select describes a semantic Combo_Box trigger and an anchored List_Box popup
with List_Box_Option children. It reuses Alicorn's retained popup placement,
clamping, scrolling, keyboard focus, outside-click dismissal, and focus
restoration. Up/Down move the active option, Home/End find the first/last
enabled option, committed text input performs prefix type-ahead, Enter/Space
chooses the active value, Escape closes, and Tab closes and advances focus.
Disabled options are skipped. Accessibility Expand/Collapse and option Select
requests use the same retained state and controlled result path. The popup is
described automatically at `end_frame`; applications do not calculate popup
coordinates or add overlay roots themselves.

`select_control_grouped(ui, key, label, groups, selected_key, style)` is the
opt-in grouped form and keeps the same controlled result. `Select_Group` carries
a group `label`, its `options`, and an optional `disabled` flag that disables
every option the group owns. Grouping is intentionally single-level: applications
adapt deeper registries by flattening them into one level of groups. Empty
groups render nothing, an unlabeled group renders its options without a header,
and option keys must stay unique across every group. At most 128 options and 32
groups are accepted.

```odin
snap_content := [2]alicorn.Select_Option{
	{key=1, label="Clips"},
	{key=2, label="Markers"},
}
snap_grid := [2]alicorn.Select_Option{
	{key=3, label="Seconds"},
	{key=4, label="Triplets"},
}
snap_groups := [2]alicorn.Select_Group{
	{label="Content", options=snap_content[:]},
	{label="Grid", options=snap_grid[:]},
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

Labeled group headers are noninteractive rows. They expose semantic `Group`
nodes under the List_Box, and each option remains a List_Box_Option whose parent
is its group; options in unlabeled groups stay direct List_Box children. The
List_Box still counts options rather than headers. Up/Down, Home/End, type-ahead,
pointer activation, focus restoration, and scroll reveal cross group boundaries
in declared order while skipping disabled options and headers.

### Roving focus model

`alicorn:runtime` exports a pure index model for non-Tab-stop item sets. It owns
no runtime state, allocates nothing, and never changes application state: a
caller supplies a value view of its current items and asks where a navigation
key proposes focus to go.

```odin
context: My_Roving_Context
view := alicorn.Roving_View{
    count=len(matches),
    columns=6,                 // 0/1 = linear list; >1 = grid stride
    enabled=my_enabled_at,     // proc(data: rawptr, index: int) -> bool
    data=rawptr(&context),
    page=30,                   // optional Page_Up/Page_Down distance
    wrap=false,                // stop at the boundary instead of wrapping
    row_bounded=true,          // Left/Right stop at row edges
    home_end=.Row,             // or .All
}
move, mapped := alicorn.roving_move_for_key(key)
if mapped {
    if index := alicorn.roving_propose(view, app.focused_index, move); index >= 0 {
        app.focused_index = index       // caller applies the proposal; on_key returns true
    }
}
```

Pressing an item, by pointer or assistive technology, focuses it without going
through the model. Store its index when it is activated, or the next arrow key
starts from the old one.

The model proposes only indexes. The application still owns the focused index,
selection policy, whether focus changes selection, activation, and focus
restoration. A virtual list given `current=ui.current_row(...)` reveals the row.
`roving_propose` returns `-1` when there is no move (a disabled-only direction,
a boundary without wrap, a page size of zero, or a current index that is outside
the view). It never returns a disabled index or the current index.

| Move | Linear | Grid (`columns > 1`) |
| --- | --- | --- |
| `Left` / `Right` | `-1` / `+1` | `-1` / `+1`; `row_bounded` and `wrap=false` stop at the row edge |
| `Up` / `Down` | `-1` / `+1` | `-columns` / `+columns` |
| `Page_Up` / `Page_Down` | `-page` / `+page`; no proposal when `page <= 0` | same |
| `Home` / `End` | first/last enabled item | row first/last when `home_end=.Row`, otherwise the whole set |

Disabled items are skipped in the direction of travel. With `wrap=true`, a move
past an edge continues from the opposite edge, and for a grid it may cross row
edges even when `row_bounded` is set. The defaults reproduce the shipped
icon-picker behavior: linear order, no wrap, no row bound, and whole-set
Home/End; grid consumers pass `columns`, `page`, and `home_end=.Row`.

`roving_clamp(view, index)` maps an index into the current count without
consulting disabled state. `roving_first_enabled`, `roving_last_enabled`,
`roving_first_enabled_from`, and `roving_nearest_enabled` repair focus after
items are removed, reordered, or disabled. Callers re-clamp after a count
change; the model deliberately does not hide dynamic membership behind
retained state.

`roving_move_for_key` maps `Application_Key` navigation values and
`roving_move_for_text_key` maps `Application_Text_Navigation_Key` values. They
do not map Return, Toggle, or editing keys: activation stays an application
policy.

Roving focus is an accessibility contract, not a new semantic tree. Publish one
representative tab stop, either a focusable container whose collection
`current_id` names the active item (the icon-picker and tree shape) or the
active item itself (the `select_parts` popup shape). Keep disabled items
non-focusable and without `Focus`/`Select` actions. The model changes index math
only; it does not alter the published semantic structure.

The copyable `select_parts` example and `alicorn:kit/icon_picker` both consume the
model. `select_parts` projects its flat option order and wraps in declared order;
the icon picker projects filtered matches, uses `columns` for the grid stride,
and keeps its row-scoped Home/End. `alicorn:kit/tree_view` remains on
`alicorn:kit/tree_model`: that model owns stable item identities, loaded-window range
requests, expansion, and parent focus, which a pure fully-known index view
cannot express. The [issue #225 validation
record](validation/issue-225-roving-focus-2026-11-21.md) has the adoption
measurements and the boundary decision.

### Transient popup item policy

Popup controls can reuse `Roving_View` for enabled-item navigation and
`Popup_Typeahead_State` for bounded, Unicode case-insensitive prefix search.
`Popup_Item_View` pairs the navigation projection with a borrowed label
procedure; its `data` is the same pointer used by `navigation.enabled`.

```odin
Popup_Items :: struct {
    labels: []string,
    disabled: []bool,
}

popup_enabled :: proc(data: rawptr, index: int) -> bool {
    items := cast(^Popup_Items)data
    return index >= 0 && index < len(items.labels) &&
        index < len(items.disabled) && !items.disabled[index]
}

popup_label :: proc(data: rawptr, index: int) -> string {
    items := cast(^Popup_Items)data
    if index < 0 || index >= len(items.labels) { return "" }
    return items.labels[index]
}

items := Popup_Items{labels=labels, disabled=disabled}
view := alicorn.Popup_Item_View{
    navigation=alicorn.Roving_View{
        count=len(labels), enabled=popup_enabled, data=rawptr(&items), wrap=true,
    },
    label=popup_label,
}
typeahead: alicorn.Popup_Typeahead_State
if index := alicorn.popup_typeahead_input(&typeahead, view, committed_text, active_index); index >= 0 {
    active_index = index
    reveal_pending = true
}
```

`popup_typeahead_input` appends committed text and restarts the prefix when the
accumulated query no longer matches but the new input does. It skips disabled
items, wraps after the current index, allocates nothing, and returns only an
index proposal. The caller still owns active identity, focus, reveal,
activation, and when to call `popup_typeahead_reset` (normally on
close and reopen). Apply a returned index immediately so activation arriving
before the next description uses the matched item. `-1` means there is no
current match; it must not be replayed as a pending navigation request. If no
whole UTF-8 code point fits in the remaining buffer, a new matching prefix can
still replace the full query; otherwise the prior query is left intact.
Matching lowercases Unicode code points but does not apply locale-specific
collation or canonical normalization.

This is a policy helper, not a popup lifecycle or event router. Built-in
Select and context menus share Alicorn's retained context-menu layer; the
copyable `select_parts` control uses a modal overlay, scoped input, and its own
after-frame focus restoration. Command palettes keep their application search
semantics (including caller-filtered ranking) rather than being forced into
prefix matching. Those ownership differences remain with their controls.

### Performance attribution

`alicorn.frame_stats_snapshot` includes cumulative
`stage_timings_ns: [Runtime_Timing_Stage]u64`. The timers are always enabled
and allocation-free. `Runtime_Timing_Stage` names description, whole reconcile,
per-node reconcile hash and copy, structure diff, measure, text shaping,
layout, semantic sync, paint, composition, and finalize. `Description` brackets
the whole application pass; `Reconcile` contains measure/layout/semantic/paint/
composition/finalize, while hash/copy/structure are reconcile sub-stages. Text
shaping (`Measure_Text`) can be reached from both measure and layout and is a
shared bucket rather than a strict subset.

The stage marks use a cycle counter calibrated once per process against
`core:time`; a platform without a usable cycle counter falls back to
`time.tick_now`. Instrumentation cost is measured in the issue #229 baseline
record. `testui.Turn_Work.stage_timings_ns` exposes the same deltas per
headless turn.

### Description reuse

`reconcile` keeps the last applied description on the retained node and
compares the next pending description against it before doing any hashing or
copying. The comparison is exact: it reads every field `copy_node_description`
writes and every runtime-owned value that copy derives, so a match cannot be a
hash collision. On a match the runtime skips the description hash, the field
copy, dirty marking, measurement observation, layout-ancestor propagation, paint
queueing, and the retained text-run decision; only the descriptor-dependent tail
(semantic publication for nodes that own an entity, restore requests, region
index, pointer-hit shape, and grid tracks) still runs. A description that
differs in any field never reuses a product; it takes the ordinary copy path
and refreshes measure, layout, paint, and semantics as before.

The same pass also compares the emitted `(kind, id, parent)` sequence with the
last reconciled sequence. A match proves every desired child list and the
top-level root list are unchanged, so retirement, child-list reconciliation,
and the order rebuild are skipped without hashing.

`Frame_Stats.descriptions_retained_match` and
`Frame_Stats.structure_sequence_matches` count those two gates; they are also
exposed per headless turn through `testui.Turn_Work`. Building with
`-define:ALICORN_DESCRIPTION_REUSE=0` compiles the same source with the
pre-phase-2 copy-everything path for paired measurement or defect bisection.
The [issue #229 phase 2 validation record](validation/issue-229-phase2-description-reuse-2026-11-21.md)
has the field-coverage audit, the test matrix, and the before/after numbers.

### Ordinary-host testing (testui)

`testui.open(&app, program)` drives the same `ui.Program` that `ui.run` does:
every callback, the overlays and both update policies, with `on_initialize` and
`on_start` run before the first description. `testui.open(&app, render)` is the
short form. `testui.click(&h, "Save")` clicks the one element with that
accessible name (`.Element_Not_Found` or `.Ambiguous_Element` otherwise), and
`testui.press_key(&h, .S, primary=true)` sends a shortcut. Every handle checks
after each turn that describing again would change nothing; pass
`check_stale=false` when a test counts description passes, because the check
adds one. A description that calls `ui.schedule_after` again with no input fails the turn
with [`.Repeating_Wake`](../testui/README.md#a-wake-that-repeats).

`testui.open` runs the program on the hosted runtime that the SDL3 and browser
hosts drive, with the clock, clipboard, file panel, window system and event queue
replaced. `choose_menu`, `pending_dialog`, `accept_dialog`, `cancel_dialog`,
`fail_dialog`, `request_close`, `closed`, `secondary_window`, `activate`,
`deactivate`, `drop_file`, `dragged_files`, `wake_pending`, `clipboard_text` and
`set_clipboard_text` stand for the platform. Time moves only through
`advance_time(&h, 530*time.Millisecond)`, and `scheduled_work(&h)` names what is
waiting for it. See
[TestUI](../testui/README.md#menus-dialogs-windows-and-time).

`testui.open_host` takes the lower-level host callbacks one by one, for
embedders. By default it corrects after interaction as `ui.run` does: after a
description that consumed a control result (a widget activation, a
controlled-value change, a Select choice, a notice action or scoped input) the
harness discards that description and describes again inside the same turn, still
bounded by `MAX_DESCRIPTIONS_PER_TURN` (4) for descriptions that are laid out and
the same bound for retained presentation frames. `last_turn(&h).descriptions`
counts all of them and `.discarded` the ones thrown away. A turn that does not
settle returns `Did_Not_Stabilize`, and `last_turn_diagnostic(&h)` lists each
description, the input that started it and what asked for the next. The consumed event is cleared when read, so the corrective
pass cannot activate a control twice, and the turn report stays attributed to the
input that caused it. `.Explicit` keeps the earlier guarantee: a description runs
only when the application or runtime invalidated one, and `refresh(&h)` is the
public way to request one.

`testui.wake(&h)` delivers the callback
in an `.Async_Wake` cause on the test thread, then describes the root once
unless the callback already invalidated; it returns `.Unsupported_Input` when
the program has no `on_wake`. `Input_Kind.Wake` records and replays like any
other input. `explicit_wake_updates=true` is the negative control: data adopted
in the callback is not shown until `refresh(&h)`. A `.Semantic_Action` input that
queues an application-owned request delivers `on_wake` in the same turn, as the
hosts do.

- **Hard errors.** `Status.Hard_Error` is returned by `open` or any later turn
  that recorded a hard authoring error, even one a later pass in the same turn
  repaired. `hard_error_text(&h)` and `last_turn_diagnostic(&h)` preserve the
  diagnostic text. `find`, `find_text` and `click` return/report `Hard_Error`
  until a turn completes cleanly (`refresh` after repairing the application), so a
  test cannot interact with the first-declaration-wins tree of a mistaken frame.
- **Visible text.** `find_text(&h, text)` returns the unique `Static_Text` whose
  published value equals `text`; `expect_text(&h, text)` returns
  `Text_Report{ok, failure}` with `Not_Found`, `Ambiguous`, `Hard_Error`,
  `Invalid_Handle` or `Allocation_Failed`; `text_diagnostic` lists the published
  static texts. Matching is exact and case-sensitive, reads published semantics
  only, never picks between duplicates, ignores decorative and virtualized-out
  text, and makes no pixel or OCR claim (`expect_visible_text` gives shaped-paint
  evidence). `Query.value`/`match_value` add a value axis to `find`.
- **Paint.** Text and layout queries cannot see a surface that hides what is
  behind it. `node_fill(&h, node)` returns the color of the last visible surface
  fill the node itself paints, with `painted=false` for a container that shows
  its parent through. `paint_commands(&h, node, out, subtree)` copies the node's
  retained commands, optionally with its descendants', into a caller buffer and
  returns the full count, so a short buffer is detectable. Take `node` from
  `element.visual_node` or `alicorn.node_by_key(h.runtime, key, kind)`. Both read
  the display list, not pixels.
- **Freshness.** An `Element` is a value snapshot tied to the handle generation and
  the description epoch; after any turn it must be re-queried. `click` on a stale
  element returns `.Stale_Snapshot`. A turn that cannot settle returns
  `.Did_Not_Stabilize` with `bounded UI turn limit reached` in the diagnostic.
- **Key vocabulary.** The editing, navigation, letter, digit and function keys are
  generic. `Fit_Selection`, `Open_Repository`, `Workspace_Search`,
  `Workspace_Rename`, `Open_Command_Palette`, `Find`, `Find_Next`, `Find_Previous`,
  `Context_Menu`, `Command_1..3`, `Toggle`, `Tab_Next`, `Tab_Previous` and `Zoom_*`
  are retained deprecated compatibility aliases for one application's shortcuts;
  they still map to the same `Application_Key` values. Prefer a physical key with
  modifiers through an application `Binding_Table` and `on_command`, or a
  semantic action.

### Pattern conformance checks (testui)

`alicorn:testui` includes opt-in pattern checks for reusable interaction
contracts. They are test-only assertions over the semantics an application
actually publishes. There is no runtime metadata, registry, or control marker:
a checker resolves named parts from the semantic tree, verifies the static
contract, then drives the same keyboard, pointer, and semantic paths a host
uses. The first violated rule stops with `Pattern_Failure` containing the
pattern, step, expected/actual values, part, `Semantic_ID`, retained key, causal
ID/kind/action, and the bounded `Turn_Report`.

```odin
import "core:testing"
import alicorn "alicorn:runtime"
import testui  "alicorn:testui"

parts := []testui.Pattern_Part{
    {id=.Trigger, query=testui.Query{role=.Combo_Box, name="Theme", match_role=true, match_name=true}},
    {id=.List, query=testui.Query{role=.List_Box, name="Theme", match_role=true, match_name=true}},
    {id=.Target_Option, query=testui.Query{role=.List_Box_Option, name="Dark", match_role=true, match_name=true}},
}
report := testui.pattern_check(&h, testui.Pattern_Config{
    kind=.Combobox_Listbox,
    parts=parts,
    expected_selected_key=2,
    expect_selected_key=true,
    expected_option_count=3,
    expect_option_count=true,
    expect_virtual_reveal=true,
    support_semantic_expand=true,
})
testing.expect(t, report.ok, testui.pattern_failure_diagnostic(&report.failure))
```

Offsets are ordinary `Query` filters. Supply an explicit `semantic_id` with
`semantic_id_valid=true` when the composition owns a deterministic ID, or a
retained `key` with `key_valid=true` when that is the stable identity. A part
may be omitted when the consumer does not publish that relationship; optional
drive phases are then skipped. Seven kinds are defined:

| Kind | Required parts | Drive contract |
| --- | --- | --- |
| `.Combobox_Listbox` | `Trigger`, `Target_Option`; `List` optional but recommended | keyboard open (Space), Down/Up/Home/End with disabled skipping and wrap, Enter selection with focus restoration, Escape cancel, Tab close, pointer open/click parity, semantic Expand/Select parity, disabled-option rejection and type-ahead skipping, virtual reveal, distinct option identity across two owners (`Peer_Trigger`), selected identity across an option reorder (`Extra_Action`), and modal rejection (`Modal_Action` + `Dialog`) |
| `.Modal_Dialog` | `Trigger`, `Dialog`, `Background_Action` | focus inside the opened dialog, Tab traversal wrap within its bounds, covered pointer and semantic activation rejection, Escape dismissal with opener focus restoration, pointer/keyboard/semantic primary-action parity (`Primary_Action`), mid-dialog focus recovery after a child is removed (`Transient_Action` + `Extra_Action`), and nested overlay ownership (`Nested_Action` + `Nested_Dialog`) |
| `.Roving_List` | `Container`, optional `Trigger` and `Target_Option` | one Current item, one focus representative (container or item), arrow navigation and disabled skipping, wrap or boundary policy, Home/End scope, reveal, keyboard/pointer activation parity, optional popup close and Escape focus restoration |
| `.Roving_Grid` | `Container`, optional `Trigger` and `Target_Option` | the same contract with `roving.columns` stride, `row_bounded` Left/Right, and row-scoped Home/End |
| `.Radio_Group` | `Group`, optional `Target_Option` | at most one Checked/Selected item, Checked/`selected_id` agreement (or initial no selection), disabled radios non-focusable and non-activatable, arrow focus movement with disabled skipping and optional wrap, and Space/Return/pointer/semantic-Press activation parity with the previously checked item cleared |
| `.Table` | `Table`, optional `Header_Row`, `Row`, `Cell` | the static table contract only: roles, row/cell nesting, unique column coordinates and `size_of_set`, header grouping via `item.parent`, logical counts, optional virtual rows and realized window, and ordinary document Page Down realization. No managed focus or roving requirement |
| `.Data_Grid` | `Table`, optional `Cell` | the interactive table contract: exactly one focused cell at rest, directional cell/row movement with disabled skipping, Home/End, containment, reveal on move, row/cell selection with `Selected`/`selected_id` agreement, and activation parity |

The roving kinds require every logical item to be realized, because navigation
between unrealized rows would otherwise look like a missing contract. Supply the
consumer's own policy in `Pattern_Config.roving`:

```odin
report := testui.pattern_check(&h, testui.Pattern_Config{
    kind=.Roving_Grid,
    parts=parts, // Container, Target_Option, optional Trigger/Disabled_Option
    roving=testui.Pattern_Roving_Config{
        focus=.Container,       // or .Item
        columns=6,
        row_bounded=true,
        home_end_row=true,
        expect_reveal=true,
        expect_selection=true,
    },
})
```

The checker asserts one Current item and one focused representative after every
turn. `Focus_Contract` covers a disabled item that is focusable and a set with no
focusable representative; `Containment` covers focus leaving the roving
container on an arrow key. A popup composition sets `activation_closes=true`;
the checker then verifies the container is no longer realized and the Trigger
regains focus, and `expect_escape_restore=true` adds the Escape path.

#### Radio group, static table, and data grid

The compound kinds exist because the authoring obligations differ, not because
the roles differ. A radio group is a roving set with app-owned mutual exclusion;
a static table is a document structure; an interactive grid adds managed focus
and selection on top of the table roles.

Radio groups may legitimately start with **no selection**. The checker enforces
**at most one** `Checked` (or `Selected`) radio, and when one exists the group's
`selected_id` must name it. It never requires exactly one unless the consumer
opts in:

```odin
report := testui.pattern_check(&h, testui.Pattern_Config{
    kind=.Radio_Group,
    parts=parts, // Group, optional Target_Option/Disabled_Option
    radio=testui.Pattern_Radio_Config{
        wrap=true,
        require_initial_selection=false, // the W3C default
    },
})
```

A radio group's enabled items are focused one at a time; arrows move focus with
disabled skipping and optional wrap. Space, Return, a pointer click, and a
semantic `Press` each move the one checked radio and clear the previous one.

`Table` and `Data_Grid` are deliberately separate checkers. The founder's
2026-11-22 revision table is the contract boundary:

| Capability | Table (static) | Data Grid (interactive) |
| --- | --- | --- |
| Consumer | Scratchpad Markdown | Punks, Acetate |
| Cell content | Rich text, inline formatting, custom content | Text, controls, custom renderers |
| Row height | Intrinsic | Fixed or variable |
| Keyboard | Ordinary document navigation | Roving cell navigation (managed focus) |
| Selection | Optional text selection | Row/cell selection |
| Virtualization | Optional | Essential |
| Sorting/filtering/editing | Not required | Composable/optional |

The static `Table` checker asserts the `.Table` collection, `.Table_Row` child
collections at unique row coordinates, and `.Table_Cell`/`.Table_Column_Header`/
`.Table_Row_Header` cells collected by and parented to their row. Every realized
row publishes the same contiguous column coordinates, `size_of_set` agrees with
the row's logical count, and a configured `Header_Row` owns its column headers.
Optional virtual rows publish their own logical row items plus a realized window;
`Table_Config.expect_virtual_reveal` presses ordinary Page Down and requires the
window to advance. There is no managed-focus assertion: the static table may have
no focusable cell at all.

```odin
report := testui.pattern_check(&h, testui.Pattern_Config{
    kind=.Table,
    parts=parts, // Table, optional Header_Row/Row/Cell
    table=testui.Pattern_Table_Config{
        expected_row_count=3,
        expect_row_count=true,
        expected_column_count=2,
        expect_column_count=true,
        expect_virtual_reveal=false,
    },
})
```

The interactive `Data_Grid` checker reuses the same structural collection
validation and adds the managed contract:

```odin
report := testui.pattern_check(&h, testui.Pattern_Config{
    kind=.Data_Grid,
    parts=parts, // Table, optional Cell target
    grid=testui.Pattern_Grid_Config{
        columns=4,
        wrap=false,
        row_bounded=true,
        home_end_row=true,
        expect_reveal=true,
        selection=.Cell, // .None, .Cell, or .Row
    },
})
```

It requires exactly one focused cell (or row) at rest, moves cells on
Left/Right and rows on Up/Down with disabled cells and rows skipped, uses
row-scoped or whole-set Home/End, keeps focus inside the grid, and requires the
focused cell to intersect the grid viewport when `expect_reveal` is set. When
`selection` is `.Cell` or `.Row`, the activated target carries `Selected` and the
grid's `selected_id` names the same identity.

`Table` roles are the v1 carrier for both kinds. The interactive grid uses
`.Table`/`.Table_Row`/`.Table_Cell` (or row-header) roles rather than a new
grid-only role. That role choice, and the runtime routing findings below, are
recorded rather than changed in this slice.

#### Action parity

Every action a composition advertises must be performable. The radio and data
grid checkers perform each advertised `Focus`, `Press`, and `Select`; an
advertised action the runtime rejects stops the check with
`Semantic_Action_Parity` and is never treated as a skipped optional phase.

This surfaced two runtime behaviors while the checkers were built:

- `semantic_action_request(.Focus)` rejects a semantic item whose visual node is
  not focusable. A non-Tab-stop roving row that advertises `Focus` therefore
  fails action parity. This is the AliKit sidebar finding carried from the
  #218/AliKit-#3 core asks; the runtime-side fix is not part of this slice.
- `semantic_action_request(.Press)` routes as control activation only for
  `Button`, `Checkbox`, and `Radio_Button`. A `Table_Cell` advertising `Press`
  is queued as a logical `Perform` request instead. A composition that advertises
  `Press` on table roles must consume that request; otherwise the checker sees an
  advertised action with no effect.

`semantic_collection_begin` also adds `Focus` to every collection, including a
non-focusable static table and its rows. The static `Table` kind does not assert
action parity because it has no activation contract, but that advertised Focus
is a candidate for the same runtime fix.

The combobox static contract covers the trigger role, `Focus`/`Expand` versus
`Expanded`/`Collapse`, a realized `List_Box` parented to the trigger, a collection
whose `logical_count` includes option count rather than headers, option
`Selected`/`Disabled`/`Select`/`Focus` consistency, labeled-group parents,
unique option keys and semantic identities, trigger value agreement, and the
selected_id/selected-state agreement. The modal contract relies on the
application's composed `Dialog` semantics plus the runtime's modal input and
focus scope; it does not inspect private runtime modal state.

Every interaction re-queries semantics after the turn. A stale `Element` is a
failure, never a crash; `Did_Not_Stabilize` is reported with the turn
diagnostics. Virtual time is explicit only. Some composed controls settle the
popup on the description after the one that consumed activation; the checker
uses `pattern_settle_description`, which forces one ordinary follow-up
description without sleeping or advancing the clock.

For a custom composition the negative recipe is the same API with a deliberately
broken fixture:

```odin
report := testui.pattern_check(&negative_handle, config)
testing.expect(t, !report.ok, "fault variant unexpectedly conformed")
// Also assert the contract that must break: .Static_Contract, .Containment, or .Reorder_Identity.
testing.expect(t, report.failure.step == .Static_Contract, testui.pattern_failure_diagnostic(&report.failure))
```

A control that publishes its own `Combo_Box` but does not adopt the stock Select
accessibility handler sets `support_semantic_expand=false`. The checker then
opens through pointer input while still verifying semantic option `Select`
parity: the stock handler currently owns `Combo_Box` Expand requests, so a custom
composition cannot receive that particular request. All other keyboard,
pointer, type-ahead, disabled, identity, and static checks remain active.

`testui.Element` now exposes relationship snapshots copied from the published
semantic entity: `parent_semantic_id`, `collection_id`, `position_in_set`,
`size_of_set`, `logical_count`, `realized_first`, `realized_last`, `tree_order`,
`is_collection`, `is_virtual_item`, `collection_selected`, `collection_current`,
and the owning collection's `collection_selected_id`/`collection_current_id`.
`active_descendant_id` is the row a text field points at.
These are value snapshots like every other `Element` field.

The checks consume only published semantics and logical input. They do not
simulate a platform accessibility bridge, OS IME candidate window, native menu
or dialog, device driver, or pixels, and they are not a WCAG conformance suite
or proof of native assistive-technology behavior. Keep those claims with the
physical checks in `tools/validate_native_webgpu_ui.ps1`. The checks live in
`odin test testui`, so external packages and applications composing
`alicorn:kit/...` can import `alicorn:testui` and apply the same API to their
own composition. The [component authoring
standard](component-authoring.md#the-verification-story-for-ai-assisted-development)
places these checks in the full copy, restyle, parity, and idle-settle loop for
reusable components.

### Icons

Built-in indicators use embedded antialiased Reicon filled coverage masks and
do not depend on text-font glyph coverage. `icon(ui, icon_id, key, size, color_role)` adds a decorative icon to
ordinary layout; the surrounding control or adjacent text remains responsible
for its accessible name. `icon_button(ui, accessible_label, icon_id, key,
style, variant, disabled, selected)` creates an icon-only button with an
explicit semantic name. `selected` is controlled application state: it changes
the retained button paint through the same recipe and state transforms as a
regular button and adds the semantic `Selected` state, while activation stays a
one-shot press and identity does not change. Keep the flag in application state
and pass it on the next description:

```odin
if ui.icon_button(ctx, "Selection tool", .Settings,
	key="selection-tool", selected=app.selection_tool) {
	app.selection_tool = !app.selection_tool
}
```

Available
IDs include check, chevrons, close, minus, radio, warning, info, folder-open and
folder-closed, file, search, settings, terminal, and more-horizontal.
`More_Horizontal` is the font-independent three-dot "more actions" affordance:
use it instead of a text glyph such as U+22EF HORIZONTAL MIDLINE ELLIPSIS, which
the bundled faces do not cover. Icon paint is theme tinted
and sized at the host rendering boundary. Each integer physical size from 8
through 64 pixels has its own offline rasterization; sizes outside that range
resample the nearest endpoint. Atlas pages are uploaded once per device
lifetime. Theme, hover and disabled colors change only the tint, and no SVG
parser or rasterizer ships in the runtime. See [icon assets](icon-assets.md)
for regeneration and native validation.

### Notices

`notice_post(runtime, notice, now_ns)` copies an application-owned notice into
Alicorn's bounded retained queue. `now_ns` uses the host's monotonic clock;
transient notices default to five seconds and may specify up to 60 seconds.
`notice_next_deadline` exposes the next expiration so the host can wait once,
and `notice_advance` expires due notices without a recurring timer. Stable IDs
deduplicate/update repeated failures. Use `notice_emit` for independent events
that should stack even when their text is identical; it returns a
`Notice_Handle` for dismissing that occurrence with `notice_dismiss_handle`.
The queue retains at most four notices;
when full it evicts the oldest transient notice, and rejects a new notice when
all retained entries are persistent. Action-bearing notices are persistent so
an action cannot expire before the user can reach it.

Applications may install `notice_set_presentation(runtime, state, callback)`
outside a description to replace only each card's contents. The callback gets
a synchronous borrowed `Notice_Presentation_View` with its text, severity,
placement, handle, and bounded action list, then returns `.Dismiss`, `.Action`,
or `.None`. Alicorn keeps the overlay placement, expiration, action validation
and delivery, queue behavior, and the card's `Status`/`Alert` live-region
announcement. The callback runs whenever a card is described; it should only
describe children in the card's already-open content container and must not
close that container. Its strings and action labels are borrowed until it
returns. Callback state is borrowed until replacement or Runtime destruction.
Pass a nil callback to restore the built-in card.

Notices are described as independent overlay roots after the app's normal
roots, so they do not change workspace geometry or keyboard focus. Toasts are
click-through outside their controls. A Select popup paints above notices and
owns pointer input where the overlays overlap; modal dialogs and ordinary
context menus take precedence over notices. Contextual notices require an
anchor node. Informational/success/warning notices announce through a polite Status
region; errors use an assertive Alert. Alicorn renders and queues action IDs but
does not decide whether an error should be transient, persistent, contextual,
or blocking, and never performs a Retry operation itself.

Call `notice_dismiss` when app state resolves or the user dismisses a stable-ID
notice. Drain user actions with `notice_take_action`; its `notice` handle
identifies the occurrence and its `Action_ID` selects the application-owned
operation. Run that operation, then update or dismiss the notice as
appropriate. Posting, dismissing, and expiring notices invalidate presentation
but never alter the application's ordinary layout tree.

### Dragging files out

`ui.drag_file` (experimental) makes the control, picture or panel just described one
that files are dragged from, into Explorer or another application:

```odin
if ui.button(ctx, sample.name) { audition(app, sample) }
if ui.drag_file(ctx, sample.path) == .Copied { remember_export(app, sample) }
```

- A press that moves about five units is a drag. It does not activate the control, and
  one that moves less still does. No pointer callback is needed.
- The answer is how a drag from here ended, once: `.Copied`, `.Refused` (let go where
  nothing takes files), `.Cancelled` (Escape), `.Unavailable` (this host cannot) or
  `.Failed` (a file is not there, or the platform would not begin). It is `.None`
  otherwise. Some targets do not say that they took a file, so do not delete anything
  because of an answer.
- Whatever the answer, nothing stays pressed or captured. If the control went away
  meanwhile, nobody is told.
- Pass several paths to drag them together: `ui.drag_file(ctx, ..paths)`.
- The files must exist when the press comes, because the platform takes the pointer at
  once. Make a rendered file first and describe the source when it is there.
- On a panel, a press on its headings, pictures and ground drags. The buttons and fields
  in it keep their own press.
- A node with `ui.drag_source` is dragged inside the window and not out of it. Give a
  row that is reordered a separate grip for the files.
- For what a [canvas](#canvas-targets) draws, call it right after `ui.canvas` with the
  part under the pointer:
  `ui.drag_file(ctx, path, target=hovered)`, where `hovered` is from
  `ui.canvas_hovered(ctx)`. Other parts, and the ground, are dragged as before.
- Windows targets get an ordinary path with backslashes, also for a canonical `\\?\` one,
  which not every program opens.
- The press that activates a window can start a drag on Windows and Linux. On macOS the
  window has to be active first.
- Only Windows has a native source today. `ui.can_drag_files(ctx)` says whether the host
  can, so a tip does not promise what will not work.
- A keyboard and a screen reader cannot drag. Offer a Copy command beside it.

A drag runs the platform's own loop inside the pointer event: the application's window
is not described again until it ends.

In a test, `testui.dragged_files(&h)` is what was dragged out,
`testui.set_file_drag_outcome(&h, .Refused)` says how it ends, and
`testui.refuse_file_drags(&h)` is a host that cannot.

### Local drag and drop

`drag_source(ui, drag_type, semantic_id)` and
`drop_target(ui, drag_type, semantic_id, mode)` annotate the most recently
described node. The application chooses a nonzero `Drag_Type`, supplies stable
`Semantic_ID`s, and interprets the event payload; Alicorn never stores an
application pointer or decides whether a drop means move, copy, or reorder.
Use `.On` for a destination surface and `.Between_Horizontal` or
`.Between_Vertical` for Before/After insertion targets. Hit testing resolves a
child control to its nearest accepting retained ancestor. During an active
drag, an annotated background surface can also receive drops in its blank
space.

The host recognizes a drag after the pointer moves at least five logical
pixels from a primary-button press on a declared source. Below that threshold,
ordinary click activation is unchanged. `Application.on_drag` receives
`.Started`, `.Target_Changed`, `.Dropped`, and `.Cancelled` events, identified
by semantic source/target IDs. Target-change events are emitted only when the
semantic target or Before/After side changes; same-target pointer motion stays
in retained runtime presentation and does not rebuild the application. A
virtualized source may disappear after `.Started`; the semantic source ID
remains valid for the rest of the session. Escape, native pointer cancellation,
and focus loss cancel and release the drag.

Escape ends one interaction per press: an input-method composition, then a live
drag, then an open popup, and only then reaches interaction scopes and the
application. A drag cancelled inside a dialog leaves the dialog open, and holding
the key ends nothing further. The application receives `.Cancelled` through
`on_drag` and a `.Cancel` pointer event through `on_pointer`.

While a local drag is held inside the 24-logical-pixel edge zone of a
scrollable viewport, the native host schedules bounded 16 ms autoscroll ticks.
The runtime changes only the retained scroll offset; the application rebuilds
the virtualized viewport only when that offset advances. Releasing, canceling,
or reaching the scroll limit stops the timer.

Dragging also presents a small runtime-owned preview: Alicorn captures a
bounded shaped copy of the source label (falling back to its text), offsets it
from the pointer, and dims the realized source to 55% opacity. The preview is
presentation-only and hit-test-transparent. Its label remains available if
virtualization retires the source node; pointer motion updates the preview
position without rebuilding application descriptions.

This is an in-window, single-source primitive. It does not transport operating
system file drops or arbitrary MIME payloads.

## Text, runtime, and presentation

- `Text_Style` and `Font_Role` choose text weight, overflow, slant, and the
  `.UI`, `.Monospace`, or `.Display` semantic role. A `Style_Theme` can bind
  roles to Runtime-local `Font_Family` registrations with authentic regular,
  italic, and oblique faces plus ordered cluster-safe fallback faces. Missing
  style faces remain upright; Alicorn does not synthesize slant. A family
  replacement reshapes and measures only retained text using changed roles.
  `Text_Style.font_size` can set a control-specific logical size without
  changing the default for labels and buttons; the active accessibility text
  scale multiplies either size. Text fields use a theme-recipe horizontal
  inset and center the shaped run vertically, while their declared height
  remains independent of font size. The native host bundles Atkinson
  Hyperlegible Next and Mono; font notices and file details are in
  [`assets/fonts/README.md`](../assets/fonts/README.md).
- `text_style_spans(ui, id, spans)` applies shaping-aware typography to the
  just-described `.Text` node. Each `Text_Style_Span` uses a half-open UTF-8
  byte range. Weight and slant are independently optional; the legacy
  `italic`/`italic_set` fields remain supported, and later spans that set an
  attribute win. These styles participate in shaping and can change glyph
  advances or line metrics, so they invalidate text layout and editor
  geometry. Registered families can provide authentic italic and oblique
  faces; a missing style face remains upright. The bundled faces use real
  variable weights and separate italic fonts. Keep color, backgrounds,
  underline, and strikethrough in `Text_Paint_Span` when geometry must remain
  unchanged.
- `text_paint_spans(ui, id, spans)` decorates the just-described `.Text` node.
  Each `Text_Paint_Span` uses a half-open UTF-8 byte range (`start`, `end`) in
  the displayed `Text_Run.value`. Set `color_set` to use `color`; set
  `background_set` to use `background`; `underline` and `strikethrough` add
  those decorations. Empty spans clear all span paint on the node. The runtime
  copies the supplied slice during reconciliation, so its source can be
  temporary. Span edits repaint the retained run but do not reshape it or
  change its caret, hit-test, or layout geometry.
- Overlapping foreground spans use the last matching span in input order.
  Backgrounds draw in input order, so later backgrounds cover earlier ones;
  underline and strike are additive. Foreground color applies to a complete
  shaped glyph cluster when the range touches it. This preserves ligatures and
  cluster shaping; a span inside a ligature colors that whole glyph. Background
  and decoration bounds expand to intersecting grapheme geometry and use the
  text command's clip.
- `visual_row_background(ui, row, text, position, color)` paints the complete
  shaped visual row behind an editor row container. `row` may be the source
  lane or a separate gutter; `text` supplies the retained shaped geometry and
  `position` chooses the wrapped visual row. The background spans the row
  container's width and uses the text row's Y and height, so it does not stop
  at the last glyph. This is row geometry, not a text paint span, and therefore
  remains correct when a wrapped row is active.
- Example, immediately after emitting a Text node:

  ```odin
  id := alicorn.text(&ui, "Save draft")
  spans := []alicorn.Text_Paint_Span{{
      start=0, end=4,
      color=alicorn.Color{0.35, 0.78, 1, 1}, color_set=true,
      underline=true,
  }}
  _ = alicorn.text_paint_spans(&ui, id, spans)
  ```
- A generic `text_input_target` receives `Application_Text_Key_Event` values
  whose key is a normalized editing intent (`Word_Left`, `Line_Start`,
  `Document_End`, `Select_All`, `Copy`, `Cut`, `Paste`, and so on), not an SDL
  keycode/modifier combination. The SDL and browser hosts apply platform
  conventions (Ctrl/Option word movement, Command line movement, platform
  document-edge keys and clipboard shortcuts). A browser paste into a generic
  target arrives as committed text. A focused generic text owner gets
  first refusal on Tab; declining it preserves normal focus traversal. Global
  menu shortcuts are checked before generic text keys. `ui.run` applications
  can handle these events through its optional `on_text_key` callback; the
  callback receives the focused owner so editor caret and selection state stay
  application-owned.
- `Runtime_Config` optionally configures persistent and scratch backing
  allocators when calling `new_runtime`.
- The analytic motion kernel stores scalar and 2D responses by value and
  accepts an explicit `Motion_Time` in signed monotonic nanoseconds. Sampling
  evaluates the critically damped residual directly, without integrating
  frames:

  ```text
  R(t) = (r0 + (v0 + omega*r0) * t) * exp(-omega*t)
  P(t) = target + R(t)
  ```

  Between explicit target changes, the target is stationary. `Settle` samples
  the old response at the supplied time, then rebases the residual while
  preserving presented position and velocity; assigning its current target is
  an exact no-op. `Direct` follows each supplied target without spring lag, and
  `Snap` commits one target immediately. `omega` is reciprocal seconds.
  Position and velocity tolerances use the animated property's units, and both
  must be satisfied before settlement. The runtime uses a conservative bound
  on both residual envelopes, not an exact spring-settlement time; a response
  without a certified bounded deadline stays active for the host's bounded
  fallback. The sampler uses `f64` math and has no allocator calls. Numerical
  tests use stated absolute tolerances, so replay aims for numerical agreement
  rather than bit-identical `exp` results across platforms. Underdamped springs
  and continuously moving-target velocity are not part of this response model.
- The beginner-facing `ui.motion` declaration queues a target and response
  intent during the node's description; Alicorn applies it after reconciliation
  has the complete current subtree and style environment. The application
  doesn't acquire a motion handle, query the current presentation, or read a
  clock. The native host injects its monotonic timestamp before each
  description; deterministic/custom hosts can use `motion_clock_set_time`.
  `Motion_Intent.Settle` preserves presentation velocity while retargeting,
  `Direct` tracks the declared target without residual velocity, and `Snap`
  commits immediately. `Reveal` initializes a newly retained decorative owner
  from an optional translation offset and/or zero opacity, then settles toward
  its target. Reveal is accepted only for structurally noninteractive subtrees:
  layout, hit testing, focus, drag/drop, and accessibility remain authoritative
  from the first description, so don't reveal controls or focusable/navigation
  content.
  `Motion_Target.clip_policy` defaults to `Motion_Clip_Policy.Static`, which
  keeps the existing logical clip geometry. `Follow_Visual` translates clips
  inside the motion subtree with their visual owners while retaining stationary
  clipping from ancestors outside that subtree. This is useful for animated
  tab slots and other translated content inside a clipped viewport; it does not
  change hit testing or accessibility bounds.
  A repeated `ui.motion` declaration for the same node in one description uses
  the last target. Failed deferred applications are reported in runtime
  diagnostics.
- <a id="layout-continuity"></a>`ui.motion_continuity(ctx, container)` opts the
  direct children of one container into layout continuity. Layout solves the
  new order once; a child that kept its identity, parent and size but moved is
  painted from its previous position and settles onto the new one with the
  theme's translation response. Moving it again mid-flight preserves position
  and velocity.

  ```odin
  if ui.row(ctx, height=32, gap=8) {
      ui.motion_continuity(ctx, ui.current_container(ctx))
      for document in documents {
          ui.button(ctx, document.name, key=ui.key_u64(document.id), width=120)
      }
  }
  ```

  Declare it each time the container is described. Describing the container
  without it ends the scope and snaps; a memoized subtree that is not
  re-described keeps its declaration. Hit testing, focus, clips outside the
  child and accessibility bounds use the new layout immediately
  (`Target_Static`). Positions are parent-local and content-space, so scrolling
  the container or moving the container itself is not movement; a
  right-to-left container anchors to its right edge.

  These snap instead: a changed size, a new, newly virtualized or reparented
  child, layout without an application description, a viewport change, an
  active splitter, slider or scrollbar drag, Reduced Motion, a disabled child,
  and a runtime without a motion clock. Each is recorded as a
  `Continuity_Snap` diagnostic where it drops movement. Crossing siblings
  overlap in ordinary paint order, so give rows that can cross an opaque
  surface. `ui.motion_continuity(ctx, container, .Slide)` lets a child that also
  changed size move: it is painted at its new size, on its way from its old top
  left corner. Use it for panes whose content reads well at the new size at
  once; nothing is scaled or laid out again on the way. The supported class and its known defects are in the
  [#143 record](research/issue-143-layout-continuity.md).
- <a id="presence"></a>`ui.motion_presence(ctx, node, offset={x, y})` lets a node
  enter and leave visibly. Declare it each time the node is described. When a
  description adds the node under a parent that was already there, it fades in
  from `offset`. When a description leaves it out, it fades out towards
  `offset`. The application changes its state at once and keeps nothing for the
  transition:

  ```odin
  if app.sidebar_open {
      if ui.panel(ctx, key="sidebar", width=230) {
          ui.motion_presence(ctx, ui.current_container(ctx), {-230, 0})
          render_sidebar(app, ctx)
      }
  }
  ```

  A node that leaves is retired in that same description: layout, focus,
  pointer capture, hit testing, actions and accessibility never see it again.
  What fades is the picture it last presented, drawn in its old place among its
  siblings, inside its parent's clip, moving along if the parent moves. Focus
  outlines are left out. Described again before the exit ends, the node starts
  from the opacity, position and speed the exit had, with its new content.
  A node that enters can be used immediately. `delay` holds an entrance back,
  for example until rows that slide have cleared the place a new row takes:
  `ui.motion_presence(ctx, row, delay=120*time.Millisecond)`.

  Exits use the theme's motion policy and end after 600 ms at the latest. At
  most 64 exits, 4,096 paint commands and 4 MiB run at once. Over a limit, with
  Reduced Motion, without a motion clock, when the viewport changes, when the
  parent goes too, during a drag, and for a whole window or content with backdrops,
  lighting, materials or layered effects, the node just disappears.
  `alicorn.motion_exit_stats(rt)` counts what runs, what it holds and what was
  dropped. In a virtual list, rows enter and leave when the items change, not
  when it scrolls, and a list with no row in common with the last one is
  replaced whole. The [#142 record](research/issue-142-bounded-visual-exits.md)
  has the design and its limits.
- <a id="follow"></a>`ui.motion_follow(ctx, node, source, from, to)` places a node
  by a value that can be worked out from the time, such as the playhead of a sound,
  on the application's own clock. `ui.Motion_Source` says where the value was, how
  long ago (`age_ns`), its `rate` a second, and where it ends or `loops`. As the value goes from `from` to `to`, the node goes to
  the right by its own width less `inset` on each side. Nothing is described or
  drawn again for it:

  ```odin
  source := ui.Motion_Source{position=heard.seconds, age_ns=clock_now()-heard.at,
      rate=1, playing=true, last=duration}
  ui.motion_follow(ctx, playhead.node, source, view_start, view_start+view_length)
  ```

  Publish a new position when the old one no longer foretells the truth: at a
  start, a pause or a seek, or when the clocks have drifted apart. A difference of
  up to 50 ms is spread over 200 ms and a larger one shows at once. With
  `playing=false` the node is at `position` in the same turn, so a playhead that is
  dragged never lags. It goes on with Reduced Motion, because it is information. For text made from the same source use
  `alicorn.motion_source_value(source)`, described as often as the text should
  change. The [#145 record](research/issue-145-motion-qos.md) has the measurements.
- <a id="meter"></a>A level meter is a followed value too: a peak that is held and
  then falls is a place and a rate that has not begun yet. Put a bar as wide as the
  meter to the left of it in a clipped box, and let it come in:

  ```odin
  now := i64(alicorn.runtime_monotonic_now_ns(ctx.runtime))
  level := ui.Motion_Source{position=peak.db, age_ns=now-peak.heard_ns-HOLD_NS,
      rate=-FALL_DB, playing=peak.db > FLOOR_DB, first=FLOOR_DB, last=peak.db}
  alicorn.position_child(ctx, bar, alicorn.positioned(-METER_WIDTH, 0))
  ui.motion_follow(ctx, bar, level, FLOOR_DB, 0)
  ```

  Look at every block, but keep and describe one only when it is louder than the bar
  would be by then. No peak is lost at any frame rate, and nothing is scheduled once the
  bar is at the floor. `testui/level_meter_test.odin` has all of it, and the
  [#344 record](research/issue-344-level-meter.md) why there is no value of its own.
- <a id="travel"></a>`ui.motion_travel(ctx, canvas, identity)` (experimental) shows
  that what a canvas shows was somewhere else a moment ago. `identity` is your
  number for it. When a canvas appears, or gets another number, in the description
  in which the canvas that had this number leaves or gets another, it starts at the
  place and size that one had and goes to its own. Nothing is moved from one parent
  to another: the new node has its place, input, focus and accessibility from its
  first description, and only its painting is on the way, above everything else so
  that no pane cuts it off. Nothing travels while the other canvas stays, when
  several had the number, when less than half of it was in view, when the viewport
  changes, after `ui.motion_cut(ctx)`, or with Reduced Motion. At most 16 travel at once.
  Only canvases can: text is not scaled. The SDL_GPU host moves the drawing but
  shows it at its new size throughout. See the
  [#328 record](research/issue-328-presentation-continuity.md).
- `ui.motion_cut(ctx)` makes the description in progress a cut: it shows another
  document or tab in the same place, not a change of the one shown. Nothing
  enters, leaves or slides because of it, and running exits end.
  `ui.motion_cut(ctx, container)` cuts only the children of one container, such
  as the rows of a list that now lists something else while its pane slides.
- `Style_Theme.motion_policy` controls default settling responses separately
  for translation, opacity, and semantic-surface color. An unset policy
  resolves to the library default without animating any node implicitly;
  applications still opt in with `ui.motion`. Reduce Motion snaps spatial and
  color changes by default. A theme may opt into an opacity-only response;
  while Reduce Motion is active, Alicorn accepts
  it only when its conservative settlement bound is established and no longer
  than 250 ms. A slower or uncertified fade snaps and records the rewrite. The
  preference is reevaluated on each description, so enabling Reduce Motion
  mid-flight snaps spatial and color motion (or uses the bounded opacity
  response) deterministically.
- Low-level retained motion remains available. It is bound to a live `Node_ID` through
  `motion_owner_begin`; the returned handle carries a process-unique runtime
  lifetime identity and runtime-local owner generation, so cross-runtime use,
  retirement, release, and identity reuse invalidate old handles.
  `motion_owner_release` cancels and removes an owner's sidecar while keeping
  the node alive; it resets translation and opacity and restores style-resolved
  semantic-surface fill on the next composition. Commit a different resting
  presentation before release if snapping back to neutral is not appropriate.
  Omitting a motion declaration from a later description leaves a still-retained owner moving toward its last
  target; omission is not cancellation. Retiring its node removes the record.
  `motion_opacity`, `motion_translation`, and `motion_surface_color` accept
  typed targets, a `Motion_Config`, an explicit `Settle` / `Direct` / `Snap`
  mode, and an injected `Motion_Time`. The first `Settle` starts opacity at 1
  and translation at zero; color starts from the resolved semantic-surface
  fill. Use `Snap` for an initial state that should already be at its target.
  `motion_presentation` reports target and last-presented values separately.
  Translation accumulates through painted descendants in parent-local logical
  units; opacity multiplies through the subtree. A typed surface-color target
  affects only the solid semantic-surface fill command owned by that node.
  RGB interpolates componentwise in `Color`'s
  [sRGB-encoded channels](themes.md#color-and-length-runtime-contract); straight
  alpha remains constant and must equal
  the currently resolved fill alpha. RGB and alpha must remain in `[0,1]`;
  gradients and non-surface paint are unsupported. Color motion may require
  renderer paint/material upload work and is not a compositor-only guarantee.
  `Motion_Interaction_Policy.Target_Static` is the explicit initial interaction
  contract: layout, clips, hit regions, semantic/accessibility bounds, and focus
  identity remain at their logical target geometry. Pointer-down capture stays
  latched to that logical target, and release activation uses the ordinary
  logical hit target. Parent-local translations are composed before the host
  applies DPI scaling. Reparenting drops the old owner's motion sidecar so no
  old-parent residual transfers into new local coordinates.
  Reveal is a paint-only entrance intent, distinct from an exit/tombstone
  lifecycle. It is limited to structurally noninteractive subtrees. Visual
  opacity does not defer semantic or accessibility exposure, so reveal must
  not hide essential instructions or controls; it never removes nodes or
  defers their hit/accessibility registration.
  `motion_tick` samples the retained responses and requests a presentation-only
  frame when visible values change. Motion-only frames do not invoke app
  description, reconciliation, measurement, or layout; translation/opacity
  composition remains retained, while color changes still update the surface
  paint value and may require backend upload. A custom host flushes that work
  with `begin_presentation_frame` / `end_presentation_frame`. Alicorn keeps no
  maintained spatial hit index: `hit_test` scans the retained order. Motion
  presentation changes no logical hit geometry, and `Frame_Stats` reports
  `hit_test_queries`, `hit_test_nodes_examined`, `hit_geometry_updates`, and
  `hit_index_updates` separately from paint/composition counters, so a
  motion-only frame is never charged for hit-index maintenance. The
  SDL host schedules one coalesced presentation deadline per native window and
  samples at a bounded display-like cadence using its monotonic nanosecond
  clock. `Application_Services.motion_clock` supplies that same clock through
  `application_motion_time_now`; callers still pass the timestamp explicitly,
  so tests and replay can inject their own values. The native scheduler drops
  missed intervals, suspends deadlines while a window is hidden, minimized, or
  occluded, and samples once at current time after restore. A response whose
  settlement deadline remains uncertified is snapped to its exact target when
  the window's five-second motion-work budget expires. This is deliberately a
  per-window budget, not a five-second guarantee for every response: the first
  observed uncertified response starts the budget, and all uncertified
  responses active at expiry are snapped together. The requested cadence is
  not a claim about compositor present timestamps. The native `SDL application
  PASS` summary reports `motion_lateness_p50_ns`, `motion_lateness_p95_ns`,
  and `motion_lateness_p99_ns` over a bounded 256-sample ring alongside the
  historical maximum. These are scheduler deadline-to-sample lateness values,
  not compositor present timestamps or input-to-photon latency.
  Unopted nodes retain their existing behavior.
- The inspector Motion tab reads a passive copy of retained owner state. It
  reports declaration source, triggering cause, intent, target, last presented
  values, residual and velocity evaluated at each property's last sample time,
  tolerances, clock source, and certified settle bound. The current injected
  clock and the last presentation sample timestamp are shown separately. A
  bounded transition ring records retargets, no-ops, mode changes,
  Reveal, reduced-motion rewrites, release, retirement, settlement, host
  suspension/restore, bounded snaps, opacity clamping, and failures; routine
  samples are represented by aggregate work counters instead of individual
  trace entries. The inspector does not sample or schedule the inspected
  runtime. Work counters distinguish motion presentation requests and
  coalescing from acknowledged app submissions, host timer wakes, and separate
  inspector submissions. `odin test runtime` includes deterministic virtual
  replay at uneven sample cadences and verifies that opening the Motion tab
  changes no application state or work counters.
- `inspect(runtime)` and `trace_snapshot(runtime)` expose retained state and
  recent invalidation/stage events for diagnostics.
  `trace_snapshot` returns a shallow copy: callers own the event slice, not its
  reason strings. Treat reasons as borrowed and clone them if they must outlive
  the corresponding trace entry; ring-backed reasons are valid only until that
  entry is overwritten or the runtime is destroyed.
- `Style_Node_Inspect(runtime, node_id)` returns a fixed-size diagnostic value
  for one retained node. It resolves the current target without writing the
  computed-style cache, and reports cache validity, style provenance,
  dependency generations, the last retained paint-list colors, and passive
  Button transition samples. “Presented” means the Runtime's latest retained
  presentation values; it does not imply that a GPU or display server showed
  that sample. The source-site strings are borrowed while the node remains
  retained. The formatted `inspect(runtime)` report uses this same read-only
  path.
- Debug builds capture a bounded invalidation frontier per cause
  (`ALICORN_INVALIDATION_FRONTIER`, default on in debug;
  `-define:ALICORN_INVALIDATION_FRONTIER=false` disables it).
  `frontier_inspect(runtime, cause_id)` renders the declared region, revision,
  resolved subscribers and ancestors, changed-output vs visit counts, sampled
  nodes, fallbacks, and where work stopped.
  `frontier_why_touched(runtime, cause_id, node_id)` explains one node's
  relationship to that frontier. `inspect(runtime)` includes a bounded
  `frontiers:` section. Release builds expose the same query but report that
  capture is unavailable; they add no per-frame work, allocations, or trace
  events. See [application mutation diagnostics](application-mutation-diagnostics.md#invalidation-frontier-issue-193)
  and the [issue #193 validation record](validation/issue-193-invalidation-frontier-2026-11-21.md).
- The native `Run` host accepts `--inspector` (enable `F9`) and
  `--inspector-open` (enable and show immediately). Its built-in visual
  inspector uses a separate Alicorn runtime above the application, preserving
  app focus and keeping inspector work out of application stage counters.
  `Escape` closes it. Tree selection and Pick inspect retained nodes without
  invoking app controls. No app-private data or callback is required. See
  [Native diagnostics](development.md#native-diagnostics) for usage and capture.
- `cause_begin` / `cause_end` bracket an input, async completion, or other
  external action. Use `cause_resume` only to continue a saved cause across a
  genuinely dependent asynchronous step; unrelated completions need new IDs.
  `pointer_cause_begin` keeps pointer press, captured motion, and release
  together while leaving uncaptured hover motion ungrouped.
- `Action_ID`, `Action_Descriptor`, and `Action_State` describe an
  application-owned operation without moving its handler into Alicorn.
  `action_update` explicitly publishes its stable machine name, readable label,
  and current enabled/checked state; `action_lookup` reads that state without
  polling or hidden reactivity. `trace_action` and `trace_mutation` attach the
  action identity and readable state-change reasons. `Trace_Event` carries the
  cause, origin, and action through runtime stages and successful host
  submission. IDs are monotonic; trace history remains bounded by
  `Runtime_Config.trace_capacity`.
  If distinct causes coalesce into one frame, its stage records are left
  unattributed rather than assigned to the most recent input.
- `gpu_surface` / `gpu_surface_update` provide the current bounded custom
  surface path. Waveform updates accept at most
  `GPU_SURFACE_MAX_WAVEFORM_SAMPLES` (1,365) samples; larger updates return
  `false` without changing the current payload. Declarations do not take a
  revision; ordinary waveform and geometry updates advance the retained
  payload revision internally. `gpu_surface_update_versioned` and
  `gpu_surface_update_geometry_versioned` are for callers that need strict
  latest-wins ordering, and reject equal or stale revisions. Update APIs must
  run on the runtime's owning/UI thread. `gpu_surface_clear` explicitly
  removes the payload while retaining the surface node. Surfaces do not
  participate in retained hit testing, focus, or pointer capture unless their
  declaration opts in with `GPU_Surface_Interaction.Pointer`. The sample limit
  accounts for the background quad and six vertices per adjacent sample pair
  within `GPU_SURFACE_MAX_VERTICES`. Keep GPU handles and rendering callbacks
  inside the host; the application supplies typed data, not SDL command
  buffers.

  Geometry surfaces accept line segments and filled circles through
  `gpu_surface_update_geometry`, or those primitives plus filled rectangles
  through `gpu_surface_update_geometry_with_rectangles`. The
  `gpu_surface_update_geometry_with_markers` and
  `gpu_surface_update_geometry_with_rectangles_and_markers` variants also
  accept compact circular point markers, with or without rectangle fills.
  `gpu_surface_update_geometry_with_rectangles_and_stroke_path` adds one
  connected open stroke to a rectangle/segment/circle payload. A stroke path
  copies its surface-local points into runtime-owned storage, uses bounded
  miter joins and antialiased butt caps, and contributes its complete expanded
  mesh to the shared vertex budget. The versioned rectangle-and-stroke-path
  variant provides the same geometry with latest-wins ordering. Rectangles
  paint first, then ordinary segments, the connected stroke, circles, and
  point markers. Use independent line segments for grids and disconnected
  decorations; use a stroke path when the points describe one continuous line.
  Marker centers and diameters are
  surface-local logical units; native SDL_GPU renders each marker from a
  six-vertex masked quad, while ordinary filled circles retain their existing
  tessellation quality. One payload holds at most 1,365 markers. A host
  reproducing wxWidgets ellipses must account for the platform's pen: see the
  [macOS marker mapping](validation/issue-201-markers-macos-2026-12-07.md#the-pen-changes-the-marker-size-on-macos).
  Rectangles paint in supplied order, before segments,
  the connected stroke, circles, and point markers. All geometry types share
  the `GPU_SURFACE_MAX_VERTICES` budget. The corresponding versioned rectangle,
  marker, and stroke-path APIs provide latest-wins ordering for asynchronous
  producers. Invalid or over-budget geometry is rejected atomically, leaving
  the last accepted payload intact.

For the ownership and lifecycle model behind these calls, see
[Architecture](architecture.md).
