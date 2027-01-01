# Architecture

Alicorn is **direct to write, retained to run**. Application code describes
the interface procedurally; the runtime retains only the UI facts and products
that need to survive between descriptions.

```text
application-owned Odin state
              │
              ▼
       UI description
              │
              ▼
identity → reconcile → layout → paint → presentation
              │
              ▼
      native host / SDL_GPU or opt-in WebGPU
```

## Ownership

The application owns its model and changes it directly. Alicorn owns
retained node identity, interaction state, geometry, text products, paint
products, and GPU-facing runtime resources. It does not observe arbitrary Odin
memory or keep application pointers in retained nodes. The host knows when state
may have changed, because every application callback runs through it.

The native host owns the window, input pump, application loop, GPU submission,
and resource lifetime. The app supplies ordinary callbacks and typed UI
descriptions; it never receives an SDL command buffer or render-pass pointer.

## Identity

A source location identifies a structural call site. A `UI_Key` distinguishes
repeated logical items at that site. Reusable components add a keyed identity
scope. Identity therefore remains stable when a keyed item moves, while a
duplicate key is reported rather than guessed from its current position.

Runtime node IDs are implementation identity, not persistent IDs for saving
data across program versions.

`Runtime` remains a public Odin struct for now, so its fields are technically
reachable by importing applications. They are implementation details, not a
supported compatibility surface. Applications should use documented runtime
queries and commands; the package exposes read-only node snapshots and text
geometry queries rather than retained node or shaping storage.

## Work and invalidation

Two layers share this work. Keep them apart when reading the rest of the docs.

**Hosted applications** use `ui.run`, `ui/webgpu.run`, the browser `run`,
`ui.open_window`, or `testui.open`. The host requests a description after the
events that can change application state:

- a description that consumed a control result is followed by one more
  (unless `explicit_interaction_updates` is set);
- `on_wake`, `on_scheduled_wake`, `on_dialog` and a deferred close request one
  (unless `explicit_wake_updates` is set);
- handled keys, text edits, pointer buttons, commands and file drops always
  request one;
- any of these in one window also requests one in the application's other window.

Application code does not invalidate for any of these. High-rate callbacks and
after-frame work do ask, because the host cannot tell cheaply whether they
changed anything. The guide has the [full
table](guide.md#when-the-interface-updates).

**The lower-level runtime** serves embedders: `host.Application`,
`Hosted_Runtime_Config`, and a bare `Runtime` driven with `begin_frame` and
`end_frame`. Both policies default to `.Explicit` there. `begin_frame` skips the
application description unless the root is invalidated, and the code that owns
the loop decides when to call `invalidate_root` or `invalidate_region`, or opts
in to the policies above.

In both layers a region's revision belongs to the application. It lets Alicorn
skip describing an unchanged subtree, and the application must advance it when
the output changes. No policy does that for you. The
[stale description check](application-mutation-diagnostics.md#stale-description-check)
finds both kinds of mistake: a missing request and a revision that did not move.

Description, reconciliation, layout, paint, and presentation have distinct
dirty state. An input-only change can update retained presentation without
asking the application to describe the whole UI again. Changed constraints
can require layout even when the description itself is reused. A frame reaches
the GPU only when the finalized display list, or something else a renderer
reads, may have changed. Every writer of that list marks it; see
`runtime/presentation_need.odin` and
[when a step needs a frame](hosted-runtime.md#when-a-step-needs-a-frame).

The #25 axis allocator is a deterministic primitive over `Layout_Unit`
participants and drives Row/Column main-axis allocation, Split panes, and
Grid tracks. Fixed
and natural children enter as measured extents; a grow child retains the legacy
minimum-start behavior and maps `grow` to a normalized expansion weight.
Explicit compression weights shrink measured ideals only toward hard minima.
Maxima saturate and release their share for redistribution; hard minima remain
intact, and unresolved overflow or unused surplus stays explicit. Row/Column
main-axis justification uses exact fixed-point shares, while baseline and
logical writing direction affect placement. Split keeps its absolute logical
preferred position through resize and drag, constrained by pane bounds. Text
shaping remains in the measure stage and allocation never initiates it. These
primitives alone do not make a container content-sized. Row and Column
Containers and Scroll_Region opt into the bounded fit-content policies below;
content-sized outer Grids remain unsupported. A bounded adaptive region is a
separate policy: it retains exactly two ordered
presentations and selects one during layout from the owner's actual parent-
assigned inner width. Its fixed outer bounds prevent selection feedback; only
the selected branch participates in geometry, paint, input, focus, and semantic
bounds. Both branches are described and reconciled in the normal application
pass, so the inactive branch still incurs reconciliation and retained-node
costs; the current API is intended for modest alternatives. Selection uses no
callback-driven or whole-window stabilization loop.

`Style_Environment` is the inherited dependency surface for a compact theme ID,
density, normalized text scale, accent override, and backend-neutral
`Accessibility_Appearance_Preferences`. Applications can provide increased
contrast, reduced motion/transparency, and non-color state differentiation.
These preferences alter only resolved paint/material; they never add or rewrite
semantic roles, names, values, actions, or states. Immutable typed palettes
resolve semantic color roles without copying them into every retained node.
Environment changes map to retained domains: density to metrics, text scale to
metrics and typography, theme/accent and contrast/non-color preferences to
paint, and preference-aware analytic materials to material. A style scope and a
layout boundary are separate: style scopes supply inherited inputs, while a
container opts into local layout invalidation with `layout_boundary=true` when
its parent-assigned bounds can remain stable. Measurement invalidation alone
does not propagate layout; the runtime compares retained measure results and
propagates changed output axes through the parent's placement dependencies.
`layout_boundary=true` remains the source-compatible shorthand for containing
both axes. Use `layout_boundary_axes={.Width}` or `{.Height}` when only one
outer dimension is stable. A boundary only contains axes declared by the
caller; an axis using `LAYOUT_SIZE_FIT_CONTENT` always propagates because its
outer extent depends on its children. Layout traces identify changed axes,
each ancestor visited, and whether a boundary stopped or passed the
invalidation onward. A full boundary is a caller promise that both
parent-assigned outer dimensions stay stable while descendants relayout.

Layout propagation is dependency-bounded rather than universal. The supported
direction is:

| Layout change | Expected propagation |
| --- | --- |
| Fixed-size child changes width | Affected ancestors and siblings |
| Intrinsic-size child changes | Dependent ancestors |
| Parent resizes | Dependent descendants |
| Independent subtree | None |
| Root viewport changes | Potentially global (full reference path) |

Inside a single Column with rigid child main sizes, milestone 1 of issue #230
retains resolved child main sizes, offsets, bounds, and clips in a sparse
`Runtime` sidecar. A single child's main-size change then skips the unchanged
leading siblings entirely and processes the suffix; unchanged children inside
the suffix are left untouched. The snapshot must match the container's bounds,
padding, gap, alignment, writing direction, layout hash, and exact child list,
and free-space distribution and grow/compress sharing still take the full
placement path. The full path remains the reference oracle
(`Runtime.force_full_layout` / `ALICORN_FULL_LAYOUT`) and the randomized
geometry comparison is the acceptance rule.

The [v0.2 acceptance audit](archive/validation/layout-v0.2-acceptance.md) records the
supported per-axis matrix, cross-axis reflow/replay and locality evidence,
diagnostic chain, and measured benchmark comparison at that release. Later
work added bounded fit-content width and constraint-aware content sizing for
Row and Column Containers; fit-content width is no longer deferred.
Constraint-validity certificates remain deferred.
`Parent_Size_Dependencies` records the child-output-to-parent-output mapping,
and opt-in content sizing consumes that contract for Row and Column Containers
and Scroll_Region viewports. `LAYOUT_SIZE_FIT_CONTENT` requests measured
dimensions from realized flow children (or the declared virtual scroll
extent), then applies min/max and parent constraints. A Column takes the
widest child for content width and sums child heights, gaps, and padding for
content height. A Row sums child widths and gaps for content width; for height,
it measures children after normal main-axis width allocation and takes the
tallest resolved child plus vertical padding. Row measurement is bounded to an
intrinsic-width pass and one exact-assigned-width pass, so wrapped content
responds to allocated width without a stabilization loop. Under an explicit
fit-content boundary, nested Row/Column Containers also derive natural sizes
from direct flow children; outside that subtree, ordinary `-1` allocation and
Row cross-axis stretch remain unchanged. Positioned children and unrealized
virtual rows do not contribute. This follows the retained description tree
without a general constraint solver. A content-sized Scroll_Region caps its
viewport and keeps its full logical extent for internal scrolling. Parent size
propagation remains axis-mapped; boundaries stop only declared stable axes.

Grid (#26) is a bounded two-dimensional consumer of the same allocator. It
uses explicit Fixed, Auto, Fraction, and MinMax tracks, direct-child cell
placement, spans, and logical alignment. Its staged path allocates columns,
remeasures width-dependent children, then allocates rows and places them; it
has no open-ended convergence pass. Track/span decisions are available in the
Layout trace. A Grid can opt into `layout_boundary=true` when both
parent-assigned outer bounds remain stable, or use `layout_boundary_axes` to
contain only stable dimensions. Automatic placement,
content-sized outer Grids, and arbitrary cyclic sizing remain unsupported.
`style_metric` leaves the meaning and use of each dimension with the
application. This is explicit dependency tracking, not a general cascade or
implicit observation of app state. The
button component has an explicit recipe family for default, primary, toolbar,
quiet, and tab intent. Checkbox and Slider resolve semantic recipes over their
distinct visual parts. Selected/checked, hover, press, and disabled transforms
compose in a fixed order; focus remains a separate overlay.
Typed color and logical-length tokens now have a small compiler/runtime path,
including namespaced application/vendor roles. Retained nodes keep compact
per-domain style generations; scope updates advance only affected nodes.
Button, Checkbox, Slider, Text Field, Scrollbar, and Semantic Surface
`Computed_Style` entries live in Runtime side storage keyed by `Node_ID`,
keeping the retained `Node` under its byte budget. Each entry records its
recipe family, semantic inputs, dependency domains, and only the matching
generation snapshots. Buttons, Checkboxes, Sliders, Text Fields, and
Scrollbars depend on Paint; opt-in Button surface treatments additionally
depend on Material; Semantic Surfaces depend on Paint
for role color and Material for shape/material/height/group. Inspector
provenance reports these retained results, including optional compiled token
names and alias chains. Node retirement and runtime destruction release
sidecar entries. Token aliases are flattened in runtime values; readable names
and immediate alias edges are optional runtime diagnostic metadata while
source locations remain compiler-only. Surface geometry supports a flat
rectangle fast path, source-compatible uniform corner radii, and independent
four-corner radii normalized against the resolved bounds. Radius changes
invalidate surface presentation without changing text measurement or layout.
A general cascade and metric-token dependencies remain outside this slice.

Product-specific presentation composes over retained owners. `button_begin` /
`button_end` let an application describe ordinary layout children under a
Button; `visual_part_attach` records a typed core or namespaced extension
identity, owner, and optional owner-state visibility rule in Runtime side
storage. Any retained owner can own always-visible parts; state-dependent
visibility is validated against the owner control's supported states, and
Button recipe inheritance remains Button-specific. `button_begin` can opt into
`.Custom` presentation, preserving interaction and accessible identity while
suppressing Button-owned paint and label measurement. A retained
`.Owner_Focus_Visible` part follows keyboard focus modality. The runtime validates
that each part is retained beneath its owner. The sidecar is available to the
inspector and is deleted when the retained node retires. It does not add a
second event model or geometry language: layout remains responsible for order,
bounds, and clipping, while interactive owners remain responsible for
activation and state. TabBar is the first built-in consumer; its close child
is independently actionable and its paint uses the same generic primitive
stream as other controls.

Theme/accent changes are Paint-only for retained recipes because current
recipes consume color roles only. No theme length token drives recipe metrics,
typography, or material selection. Same-ID theme replacement also requests a
description when a cached keyed region was described under that theme, since
application code inside the region may have resolved and retained theme values.
An affected Text node's description-resolved ink records that it came
from the theme's Text role, so a color-only `style_theme_replace` recomputes that
baked color in the same per-node walk that advances paint generations; explicit
caller colors stay caller-owned. A text-scale scope advances Metrics and
Typography only for its subtree and triggers layout there, while the color-only
computed-style cache remains valid. Material-only surface description changes
advance Material,
preserve Paint and leave layout/hit geometry untouched. Themes/materials are
immutable after registration, and semantic recipe or surface description
inputs participate in cache signatures. Optional authored token names,
immediate alias edges, and qualified extension-role names flow into the runtime
inspector; source spans remain compiler-only. Runtime work counters expose
computed-style resolutions and retained cache hits, and inspector reads do not
alter those counts.

Region reuse is explicit, not automatic dependency tracking. A region whose
revision does not move keeps its old content.

Runtime trace records can share a monotonic cause ID from input or another
external cause through semantic action, invalidation, retained work, and GPU submit.
The ring stays bounded. When separate causes collapse into one pending frame,
the frame's stage records are deliberately unassigned; the runtime does not
guess which input was responsible. An idle runtime creates no causes.

Applications publish stable action identity and explicit enabled/checked state
to their Alicorn runtime. The application still owns dispatch and behavior;
menus, shortcuts, direct controls, and palettes can share the same `Action_ID`
without introducing a global command registry or reactive state system.

### A description that delivered input is discarded

Controls answer where they are called, so input arrives in the middle of a
description. What was described before it is already out of date, and the handler
may have returned early or deleted what the rest would show. Under
`.Correct_After_Interaction`, `end_frame` therefore drops that description before
reconciliation, and the host describes again from the updated state. The dropped
output never reaches retained identity, layout, paint, accessibility or
`on_after_frame`. Repeated keys and unclosed scopes in it are not errors either,
because the next description reports real ones.

Input is consumed when it is read, so it is never delivered twice. Changes to
retained state happen at once and stay: moving focus, setting a scroll offset, the
clipboard, opening a window. Requests that wait for a finished description are
carried to the next one, because the application may already have cleared the flag
that made them:

| Request | Carried |
| --- | --- |
| `ui.after_frame` | Runs once, after the description that is laid out. Registering it again does not run it twice |
| `ui.motion` | Kept, unless its owner is no longer described or has a newer request |
| `ui.initial_focus` | Kept; a control named by the next description comes first |
| Scrolling into view, `restore` | Kept in retained state |

Everything else a description says is output, and the next one says it again.

Work after layout may change application state without asking for an update. The
description that used to show such a change is the one now dropped, so when
`ui.after_frame` or `on_after_frame` ran after a discard, the host describes once
more.

**Limits.** `runtime/description_turn.odin` holds one loop that every host shares.
It lays out at most `DESCRIPTION_TURN_LIMIT` (4) descriptions before the host does
other work. Discards do not count, since each consumed input and input is finite.
When `DESCRIPTION_DISCARD_LIMIT` (8) were dropped in a row, input that is ready
waits for one description, which is then complete, and delivery continues. That
keeps a window drawing while a long queue empties. A partial description is never
laid out, and neither number changes what an application sees.

An application that asks for another description every time runs into the first
limit. Development builds then print one report, until the interface settles
again:

```text
[alicorn] interface did not settle (native window)
The app asked for another description after each of 4 complete ones, so Alicorn stopped. It continues on the next frame.
Started by: activation of "Start" (app.odin:41)
  1. discarded, because it delivered input: activation of "Start" (app.odin:41)
  2. complete; the ui.after_frame callback scheduled at app.odin:52 asked again: measured the panel
  ...
```

`.Explicit` hosts, and custom hosts that call `begin_frame` and `end_frame`
themselves, do not discard. They lay out the description that delivered input.

## Backend-neutral semantics and bounded collections

Semantic entities are retained independently from visual nodes; they are not a
platform accessibility tree. Ordinary controls can contribute roles, names,
values, state, actions, and relationships. The composite Tab Bar illustrates
the boundary: a TabList contains Tab entities and close actions, while
underlines, dirty markers, and hover/selection paint remain presentation only.

Large virtual collections retain collection metadata and only the item
descriptions in the application's semantic working set. Applications may
describe realized rows and logical-only items; they should submit a bounded
visible range plus any useful navigation horizon. Items that leave that set
are pruned unless they are current, selected, or the logical semantic-focus
target. Retiring a visual node removes its semantic entity unless it is
explicitly logical (a virtual collection item, a row named by a live
collection's selection/current metadata, or a semantic-focus target); an
ordinary control that merely carries `.Selected` does not leave a detached
ghost, including while a motion-presence exit paints its picture. This keeps
semantic identity independent of visual realization without allocating one
retained descriptor per logical row. The million-item fixture tests
visible-only, horizon, and pinned-item policies; it does not demonstrate
screen-reader traversal across a native tree's unexported gaps.

The internal runtime API can return an owned `semantic_snapshot` or the single
newest `semantic_update_since` transition. Deltas carry `from_revision` and
`to_revision`; a caller already at the current revision gets an empty update,
while any other base must match the retained transition or request a snapshot.
The backend-neutral snapshot/delta API feeds native AccessKit adapters on
Windows, macOS, and Linux (through AccessKit's AT-SPI Unix adapter);
platform nodes are derived and never become Alicorn's semantic source of
truth. `semantic_action_request` routes
supported realized Press/Select/Focus actions through Alicorn's existing
interaction path; logical-only and other domain actions queue app-owned Perform
events. `semantic_reveal_request` separately queues an app-owned Reveal event
for a collection item. For any other realized node, and for paging a
`Scroll_View`, the runtime moves its own retained scroll offset instead.
Apps drain queued events with `semantic_request_pop` and decide how to perform
the domain action or reveal an item; Reveal is not a synthetic click. The
AccessKit bridge requests a bounded full snapshot on activation and applies
revision-exact deltas, falling back to a full snapshot when the base differs.
Semantic state is dirty-driven and introduces no idle polling; activation can
request one bounded host wake. Real platform assistive-technology navigation
remains an explicit validation gate.

The pinned AccessKit C ABI, typed node/tree-update ownership helpers, and
Windows/macOS subclassing adapter bindings live in the standalone repository
[odin-accesskit](https://github.com/samanshaiza004/odin-accesskit). On Linux
the same pinned AccessKit C archive supplies the Unix AT-SPI adapter; Alicorn
declares that small ABI locally because the pinned binding wrapper does not
expose it. Both paths are covered by the
[issue #167 research record](research/issue-167-linux-accesskit.md). The
binding has no Alicorn semantic or SDL dependency. Alicorn imports
`accesskit:accesskit` from the exact commit in
[`dependencies/odin-accesskit.json`](../dependencies/odin-accesskit.json).
The SDL host maps Alicorn's semantic projection into that package's tree
updates, discovers and owns native window integration, and routes resulting
actions back through Alicorn's existing semantic request path. The standalone
repository owns the binding tests, external consumer example, and C-header ABI
contract probes; Alicorn's checks invoke its check scripts. This boundary does
not imply screen-reader acceptance.

## Native and text boundaries

The runtime is platform-neutral Odin code. `native/sdl_gpu` adapts SDL3 input,
window metrics, native text input, and SDL_GPU composition. Text shaping and
layout products are kept separate from DPI-specific GPU glyph residency.
Bundled fonts and their licenses are documented in
[`assets/fonts/README.md`](../assets/fonts/README.md).

Paint producers include runtime widgets, retained overlays, and native host
chrome. They resolve their presentation decisions into a small generic paint
stream: `Surface_Paint`, `Text_Paint`, and `Geometry_Paint`. Every command carries
its bounds, clip, opacity, and translation; `owner` identifies the producer
for diagnostics, transient cleanup, and retained sidecar resolution. It does
not select widget drawing behavior. Translation and opacity affect composition
only, never layout or hit testing.

Text and geometry handles are generation-checked references to payloads. Their
resolvers return shaped text or surface geometry data only; placement, clipping,
and other presentation state stay on the command. Stale handles are skipped.
The retained stream order is authoritative: the SDL compositor batches adjacent
surface primitives and treats text and geometry as ordering barriers. It does
not sort by primitive family or inspect `Node_Kind` to decide how to draw.

Semantic surfaces carry a registered material ID, optical height, and group in
their generic paint command. The native renderer expands flat or analytic
relief into bounded ordinary vertices, including independent surface corner
radii. Per-corner values stay in the retained semantic or computed-style
sidecar; renderers resolve them with `surface_paint_shape_resolve` using the
command owner. Circles, arcs, and cubic Beziers use the same compact command
and bounded SDL solid-batch tessellation; their normalized path data stays in
the retained semantic sidecar. This keeps `Paint_Command` at its 128-byte budget while keeping
the authored values at full `f32` precision. Optical height never affects
layout or stacking order. Analytic relief uses a fixed upper-left light and
scales/reverses edge shading with signed physical height. Flat materials and
zero-height surfaces emit the same single quad as ordinary solid paint; they
need no auxiliary buffer, blur, compute pass, or continuing redraw. Application
images decode into Runtime-owned RGBA8 resources and enter the same ordered
retained paint stream as surfaces, icons, text, and geometry. The SDL_GPU host
uploads a visible image on first use, caches its texture for that device, and
recreates it from Runtime pixels after device recreation. Image pixels remain
owned by the Runtime until the application releases the handle or destroys the
Runtime. Applications author semantic widgets and host integrations; the
generic paint payload union is an internal renderer boundary, not a replacement
UI authoring API.

`Paint_Display_List_View` is a synchronous borrow, not a retained GPU packet.
Custom SDL_GPU hosts can use `Sdl_GPU_Presenter` to resolve that view into their
own command buffer and target, then transfer a successful submission fence back
to the presenter for resource retirement and Runtime acknowledgement. The
Runtime and GPU device remain host-owned and must outlive the presenter. This
bounded integration does not provide the standalone host's input, window,
accessibility, menu, or retained-effects services; see the
[#162 presentation boundary](research/issue-162-host-owned-presentation.md).

Two-stop horizontal or vertical semantic surface gradients remain in the
computed-style sidecar as well. Their paint command carries only an opt-in
marker, so gradient endpoints do not enlarge every retained command. The SDL
GPU renderer evaluates the field into the existing vertex colors: rectangles
stay six vertices, rounded surfaces retain their bounded contour and antialias
fringe, and clipping is applied after the surface-local field is evaluated.
Gradient strokes remain independent solid colors. Equal stop alpha keeps
interpolation compatible with the existing straight-alpha source-over path;
Increased Contrast flattens the fill and Reduce Transparency makes both stops
opaque. Theme changes invalidate paint only. The surface APIs stay renderer
neutral; native SDL_GPU and the hosted WebGPU path (Windows D3D12 and browser
readback) resolve the same semantic surface product. Other renderer
implementations must do the same before they can display the gradient.

The host waits for events when idle. Worker completions can wake it through an
opaque `Application_Waker`; the UI remains on the window thread. The runtime
does not create application threads or observe external state.

Interactive window sizing is the one case where the platform does not return to
the host's wait. Windows (and macOS live-resize sessions) run a modal loop while
the pointer holds a frame edge or caption, so event polling only resumes on
release. Both SDL3 renderers therefore share one dispatch core,
`host/sdl3/live_resize`: an SDL event watch for direct `WINDOW_EXPOSED` redraws,
an opt-in queued-resize dispatch (so the hosted renderer adopts a new drawable at
the size message rather than at the compositor's next exposure), a Windows
message hook and per-window timer for the modal move/size loop, slot state for a
primary and one secondary window, and the re-entrancy guards that keep a frame
from nesting inside another. Renderers plug their frame policy in through `Ops`;
the windowing, scheduling, and input mechanism is not duplicated per backend. See
[`hosted-runtime.md`](hosted-runtime.md#live-resize-and-window-movement).

Applications that need delayed refreshes can use the host's two-slot
`Application_Scheduler`. A slot is either `Frequent` or `Opportunistic`; each
class owns one replaceable deadline, and callbacks run on the UI thread with a
`Scheduled_Wake` cause. Opportunistic deadlines wait until 150 ms after the
last keyboard or pointer input. The host sleeps until the next deadline or
native event, and no callback rearms itself automatically, so canceling both
slots returns the application to true idle. This is for bounded refresh
cadences, not animations or general-purpose task queues.

## Boundaries and current scope

The current surface API supports typed retained presentation data; it is not
an application shader API. The runtime's keyboard focus, semantic focus, and
action IDs are exported through an experimental AccessKit bridge on Windows
and macOS and an experimental AT-SPI adapter on Linux; representative real
screen-reader behavior has been physically validated on Windows and macOS.
Linux has automated AT-SPI client contract evidence, with documented AccessKit
Unix adapter limits and physical Orca validation still pending. This is not
comprehensive accessibility conformance. See the
[final acceptance matrix](validation/issue-103-final.md), the
[Linux #167 research](research/issue-167-linux-accesskit.md), and the guide's
[accessibility status](guide.md#accessibility-status).
Broader platform validation and additional advanced text behavior remain
future work. The project is experimental, and its API may change.
