# Choosing Alicorn

Alicorn is an experimental, Odin-native runtime for small-to-medium native
desktop tools. Its central trade-off is unusual: you write the interface with
ordinary procedural Odin code, while the runtime retains UI identity,
interaction, layout, text, and rendering products between descriptions. This
is not a promise that Alicorn is the best GUI approach in general.

## The mental model: direct to write, retained to run

```text
application-owned data
        │ a handler or worker result changes it
        ▼
the host schedules a description when needed
        │ only after something happened
        ▼
ordinary Odin UI description
        │ stable call sites + keys
        ▼
retained identity, focus, geometry, text and paint products
        │ dirty stages only
        ▼
native host presents; when idle, it waits for input or a deadline
```

The application owns domain state and changes it with ordinary assignments.
Alicorn does not watch Odin memory. `ui.run` describes the interface again after
a consumed control action and compares the result with what it retained.
It keeps the UI state and derived
products needed to preserve focus, scroll, geometry, shaping, paint, and
bounded GPU resources. The native SDL3 host owns the window, input pump,
platform services, GPU submission, and event-driven loop.

### State and description

**Problem:** Keep application logic ordinary without reconstructing all UI
execution work on every host iteration.

**Use it when:** State changes should produce a new description, while idle
frames or small interactions should reuse unchanged runtime work.

```odin
ui.text(ctx, "Saved" if app.saved else "Unsaved")
if ui.button(ctx, "Save") {
    app.saved = true
}
```

That is the whole update. The text above the button is correct too, because
`ui.run` describes once more after a control was used. With the default policies, handled keys,
menu commands, worker results adopted in `on_wake`, dialog results and
`on_scheduled_wake` also trigger updates. If `on_tick` changes displayed
state, request the update explicitly.

A few places still ask for an update themselves, such as drag callbacks and
after-frame work. The guide [lists them
all](guide.md#when-the-interface-updates).

### Stable identity

**Problem:** Row positions and labels change; focus and retained state should
still belong to the same logical item.

**Use it when:** Emitting repeated items that may be inserted, removed,
filtered, or reordered.

```odin
for item in app.items {
    if ui.key_scope(ctx, item.id) {
        ui.text(ctx, item.name)
    }
}
```

Use the item's durable key, not its current index. Duplicate keys are a
diagnostic, not a request for positional fallback. See
[identity and repeated UI](guide.md#give-repeated-data-stable-identity).

### Finding a stale screen

**Problem:** A cache that was not refreshed, or a callback that forgot to ask for
an update, leaves old data on screen. Nothing crashes, so it is easy to miss.

**Use it when:** Always, in tests. Also in a running development build.

```odin
h, status := testui.open(&app, program) // the check is on by default
```

After each settled event the check describes the application once more and
compares. If anything differs, it names the node, its source line, and the old
and new values. [State and Reuse](../examples/22_state_and_reuse/README.md)
contains one deliberate mistake and the report it produces. See the
[stale description check](application-mutation-diagnostics.md#stale-description-check).

### Regions and revisions

**Problem:** Describing a very large subtree can cost too much, even though
Alicorn already reuses its layout, text and paint.

**Use it when:** A profile shows that cost. Most applications need no regions.

`region_begin/end` skips describing a subtree while its revision stays the same.
You own the revision, so you must advance it whenever the content changes. A
revision that does not move means stale content, even after a root description.
Do not use time or pointer identity as a revision.

See [regions and revisions](reference.md#frame-and-invalidation) and
[Selection without waking every row](recipes.md#selection-without-waking-every-row).

### Hosted applications and your own host

`ui.run`, `ui/webgpu.run`, the browser `run`, `ui.open_window` and `testui.open`
request descriptions for you. The lower-level `host.Application`,
`Hosted_Runtime_Config` and a bare `Runtime` do not: their policies default to
`.Explicit`, and the code that owns the loop calls `invalidate_root` or sets the
policies. See the
[architecture overview](architecture.md#work-and-invalidation).

### Retained focus, scroll, and layout

**Problem:** Keyboard focus and scroll position should not disappear just
because a description is rebuilt.

**Use it when:** Building forms, split panes, virtualized views, or transient
modal/context UI. For example, a virtual list told its current row with
`current=ui.current_row(selected)` keeps that row in view.

Focusable nodes retain keyboard focus; stable semantic focus can keep a
logical item focused while its row is temporarily virtualized away. Ordinary
layout is described in logical window coordinates. The host separately handles
physical drawable pixels and DPI. A common mistake is to use a current row
index as the identity for focus or selection.

Do not identify a row by its visible position, or assume keyboard focus,
application selection, and logical semantic focus are the same state. See
[layout and virtualization](guide.md#grow-only-when-the-app-needs-it),
[semantic focus](reference.md#semantic-focus-in-virtualized-views), and
[modal/context-menu APIs](reference.md#transient-modal-surfaces).

### Idle and scheduled work

**Problem:** A display-rate loop wastes work for tools that have no continuous
animation.

**Use it when:** The UI mostly changes on input or on a bounded refresh
deadline.

The native host waits for events when there is no work. Apps may request
one-shot frequent or opportunistic deadlines through
`application_schedule_after(scheduler, .Frequent, delay_ns)`; callbacks run on
the UI thread and are not automatically rearmed. Do not use this scheduler as
an animation clock or a general task system. A worker may compute an owned
result and wake the UI through `Application_Waker`; it must not mutate the
runtime from the worker.

See [scheduler and native lifecycle](reference.md#native-application-host) and
[architecture](architecture.md#native-and-text-boundaries).

### Virtual lists and custom surfaces

**Problem:** Large logical data sets and high-frequency visualizations should
not require one retained node or ordinary description per item/sample.

**Use it when:** Showing a bounded visible window of rows, or embedding a
bounded graph/spectrum-like surface beside normal controls.

`virtual_list_begin/end` asks the app to emit only the visible fixed-height
rows, each with a stable data key. A waveform surface declaration has the
shape `gpu_surface(&ui, key, logical_bounds, pixel_width, pixel_height,
dpi_scale)`, while layout-sized geometry uses
`gpu_geometry_surface(&ui, key, style, dpi_scale)`. Declarations have no
payload revision: call `gpu_surface_update` or
`gpu_surface_update_geometry` to atomically publish new retained data, and use
the explicitly versioned variants only when an asynchronous producer needs
latest-wins ordering. Surfaces are inert to pointer input by default; opt in to
`.Pointer` interaction only for a surface that behaves as a control/canvas.
For filled geometry, `gpu_surface_update_geometry_with_rectangles` adds a
bounded rectangle batch that paints beneath segments and circles in stable
submission order. Dense plots can use `gpu_surface_update_geometry_with_markers`
to draw compact antialiased circular markers without tessellating each point as
a full circle. Use `gpu_surface_update_geometry_with_rectangles_and_markers`
when the same payload also needs rectangle fills.
For a continuous trace, `gpu_surface_update_geometry_with_rectangles_and_stroke_path`
adds one connected stroke with bounded joins and antialiased edges; keep
independent grid lines as ordinary segments. The versioned variant supports
latest-wins updates for asynchronous producers.
All geometry contributes to one vertex limit.
The surface API carries typed, bounded presentation data; it does not expose
SDL command buffers or an application shader API. Keep platform/GPU handles
in the host boundary. Do not emit every logical row or move GPU sizing into
application-private renderer code.

See the [collections reference](reference.md#collections-and-panes), the
[surface reference](reference.md#text-runtime-and-presentation), and the
[Crucible validation fixture](../tests/fixtures/crucible/main.odin). Crucible is a
headless runtime fixture, not proof of native GPU presentation.

### Actions, semantic focus, and causality

`action_update` publishes an `Action_ID`'s current label/enabled state;
`Semantic_ID` names a logical app entity independently of its current retained
node. For example, publish command state after it changes:

```odin
_ = alicorn.action_update(rt,
    alicorn.Action_Descriptor{id=alicorn.Action_ID(1), name="file.open", label="Open"},
    alicorn.Action_State{enabled=true},
)
```

Cause IDs can connect an input or external event through the resulting
description, runtime work, and successful GPU submit. These are explicit
runtime contracts, not hidden application-state observation or a screen-reader
accessibility tree. Do not treat a semantic identity as an accessibility role
or export it as if it were a complete platform element.

See [actions and trace](reference.md#native-application-host),
[semantic focus](reference.md#semantic-focus-in-virtualized-views), and
[the accessibility boundary](guide.md#accessibility-status).

## When Alicorn is a reasonable fit

Alicorn may fit well when:

- the application is written in Odin and is a native desktop tool;
- you want app-owned data and procedural descriptions, with the runtime
  retaining interaction and derived UI products;
- your interface changes in response to events, not on every display frame;
- you need a small set of controls, retained virtualization, editable text,
  menus/dialogs, or bounded custom GPU surfaces;
- you are comfortable working with an experimental API and helping discover
  missing capabilities.

Alicorn is probably not the right fit yet when:

- you require a mature, broad widget ecosystem or stable long-term API;
- screen-reader/platform accessibility-tree support is a release requirement;
- you need a web page, a mobile UI, or a large set of native platform widgets
  (the browser target draws the same Alicorn UI with WebGPU in Chromium-family
  browsers only);
- a production application depends on complete native text/editor behavior,
  extensive accessibility, or established third-party tooling;
- your team does not want to own Odin or participate in early-stage runtime
  integration.

## Trade-offs by approach

These are differences in default model and ecosystem, not a scorecard. Qt
Widgets, Dear ImGui, and Electron each support many architectures and can be
customized beyond these summaries.

| Dimension | Alicorn | Dear ImGui | Qt Widgets | Electron |
|---|---|---|---|---|
| Authoring | Procedural Odin description; retained runtime execution | Immediate-mode API designed to reduce user-managed UI state duplication | Usually a hierarchy of `QWidget` objects; Qt also provides model/view abstractions | Web UI in Chromium renderer processes, with a Node.js main process |
| State | App owns domain state; Alicorn retains UI identity and derived products | Application owns values; the API recomputes UI declarations for frames | Objects/signals and model/view can own or present longer-lived state | Web application state plus main/renderer process messaging |
| Idle | Host can wait for native events and explicit one-shot deadlines | Commonly embedded in an application's own frame/render loop; integration determines scheduling | Event-loop driven; timers and updates are available | Event-loop and process model inherited from Chromium/Electron |
| Native/GPU seam | SDL3 host, OS services, typed retained surface path | Renderer backends and application-owned integration | Broad Qt platform/widget facilities | Chromium web platform and Electron OS APIs |
| Accessibility | Experimental Windows UIA/macOS Accessibility bridge with representative physical screen-reader checks including editable controls and bounded virtualized traversal; experimental Linux AT-SPI adapter with automated client contract checks and documented Unix-adapter limits | Depends on the chosen application/backend integration; verify the exact setup | Built-in widgets expose Qt accessibility interfaces; custom UI still needs correct metadata/interfaces | Chromium accessibility is available to Electron apps; verify the rendered structure and app behavior |
| Ecosystem | Small and experimental; Odin-specific | Established C++ ecosystem, including embedded debug UI | Broad desktop toolkit and commercial/open-source ecosystem | JavaScript/web ecosystem with Chromium renderer and Node.js main-process model |

For primary descriptions of those projects' models, see the
[Dear ImGui overview](https://github.com/ocornut/imgui#how-it-works),
[Qt Widgets tutorial](https://doc.qt.io/qt-6/widgets-tutorial.html),
[Qt's model/view overview](https://doc.qt.io/qt-6/model-view-programming.html),
and [Qt accessibility](https://doc.qt.io/qt-6/accessible.html), plus
[Electron's process model](https://www.electronjs.org/docs/latest/tutorial/process-model)
and [Electron accessibility](https://www.electronjs.org/docs/latest/tutorial/accessibility).
These links explain project architecture; they are not comparative
performance claims or certification of a particular application.

## Translating a familiar mental model

| Coming from | Familiar assumption | Alicorn translation |
|---|---|---|
| Dear ImGui | Call widgets while building each frame; keep values in app state | Keep values in app state and call widgets the same way. Alicorn runs that code after events, not every frame, and reuses identity and derived work |
| Qt Widgets | Create widget objects, connect signals, and update them over time | Keep domain data in Odin structs, emit controls from procedures, and change your data in handlers; there are no widgets to update. Give repeated items stable keys |
| React/Electron | Components describe a tree from application state; browser owns DOM/rendering and process boundaries | Describe with Odin control flow and change state directly; there is no setter to call. Alicorn retains its own node/runtime products, while SDL host owns native services and GPU presentation |

These are translations, not automatic porting recipes. Keep application
behavior and domain models in the application. Let Alicorn own only the
retained interaction and presentation state described by its public API.

## Maturity and evidence

Alicorn is experimental; public APIs may change and the widget set is
intentionally small. Windows and macOS native paths are exercised. Linux has
a conditional validation record from one NixOS/Mango machine, not broad native
support. Accessibility limitations are
documented in the [guide](guide.md#accessibility-status). The opt-in visual
inspector is available to native apps launched with `--inspector`; follow
[example 05](../examples/05_inspector/main.odin) and the
[Development diagnostics guide](development.md#native-diagnostics).

Performance numbers are machine- and workload-specific. The published
[text-layout benchmark](benchmarks/text-layout.md) separates Windows and Mac
headless measurements; the [Mac native hello sample](benchmarks/native-hello-macos.md)
is a limited single-machine host observation. Neither is a cross-framework
claim or a guarantee for an application workload.

Update behavior is measured, not asserted. The
[sparse-updates benchmark](benchmarks/issue190-sparse-updates-windows-2026-11-21.md)
compares three authoring modes for the same tree — plain root invalidation,
keyed per-row regions, and a hand-optimized app-owned revision path — across
100 to 3,000 live controls and a 100k-logical-row virtualized list, with
per-stage counters, fresh-runtime correctness checks, and true-idle proofs.
It shows what regions buy and what they do not: a changed label
costs 8.98 ms under root invalidation versus 1.48 ms under keyed regions at
1,000 controls (with measure, layout, paint, and composition staying O(1)),
an identical-value write returns to true idle in 0.2 ms under regions, and
hover is runtime-owned in every mode. It is equally explicit about the
stages that scaled with the whole tree on that date, so developers can judge
both the win and the cost before adopting region bookkeeping. Ordinary root
rebuilds have become about 40% cheaper since; see the
[December campaign](benchmarks/ordinary-path-campaign-dec-2026-macos-arm64.md). A later matched Scratchpad A/B
([keyed-region pilot](benchmarks/scratchpad-region-pilot-windows-2026-11-21.md))
measures the same trade-off on a real application: about -6% cumulative
application build during text editing, no reliable gain in a command sequence,
and an explicit authoring-burden table. Raw samples and the fixture source
are committed; the measurements are machine-specific by design, not
cross-framework rankings.

Start with [Getting Started](getting-started.md), then follow the currently
available [example progression](../examples/README.md). The more detailed
[application guide](guide.md) and [API reference](reference.md) remain the
source for how to use individual capabilities.
