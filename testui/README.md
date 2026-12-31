# Headless application interaction tests

`alicorn:testui` runs an application's ordinary Alicorn description and state
callbacks against the real retained runtime, without creating a native window
or GPU device. Use it to test interactions that depend on focus, semantics,
hit testing, layout, virtualization, and scroll reveal.

```odin
package example_test

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"

@(test)
test_save_button :: proc(t: ^testing.T) {
    app := Example_App{}
    h, status := testui.open(&app, example_describe, width=480, height=320)
    defer if h.runtime != nil { testui.close(&h) }
    if !testing.expect(t, status == .Ok, testui.last_turn_diagnostic(&h)) { return }

    save := testui.find(&h, testui.Query{
        role=.Button,
        name="Save",
        match_role=true,
        match_name=true,
    })
    defer testui.destroy_find_result(&save)
    testing.expect(t, save.match == .Unique && save.element.has_bounds,
        "Save should have one semantic node and finalized bounds")
    testing.expect(t, testui.click(&h, &save.element) == .Ok,
        "coordinate input should activate Save through normal hit testing")
    testing.expect(t, app.save_count == 1, "the application should observe the click")
}
```

The render procedure is the one `ui.run` receives, unmodified. This is the
Getting Started counter, including the text described after the button (it works
the same when the text comes first):

```odin
Counter :: struct { count: int }

render :: proc(app: ^Counter, ctx: ^ui.UI) {
    if ui.column(ctx, padding=24, gap=12) {
        if ui.button(ctx, "Increment") { app.count += 1 }
        ui.text(ctx, fmt.tprintf("Count: %d", app.count))
    }
}

@(test)
test_counter :: proc(t: ^testing.T) {
    app := Counter{}
    h, status := testui.open(&app, render)
    defer testui.close(&h)
    if !testing.expect_value(t, status, testui.Status.Ok) { return }

    inc := testui.find(&h, testui.Query{role=.Button, name="Increment", match_role=true, match_name=true})
    defer testui.destroy_find_result(&inc)
    testing.expect_value(t, testui.click(&h, &inc.element), testui.Status.Ok)

    shown := testui.expect_text(&h, "Count: 1")
    testing.expect(t, shown.ok, testui.text_diagnostic(&h, "Count: 1", shown))
}
```

This example has one button at a fixed description call site, so its default
call-site identity is sufficient. Add an explicit stable key when rendering
repeated data that may reorder, or a reusable helper under one parent more than
once; see [stable identity](../docs/guide.md#give-repeated-data-stable-identity).
The counter tests include a negative stale-text check so a test cannot pass
merely because the application state changed.

For an application whose native build callback owns `begin_frame` and
`end_frame`, pass that full callback instead of a subtree renderer:

```odin
h, status := testui.open_host(
    &app,
    width=480,
    height=320,
    build_application=application_build,
    on_key=application_on_key,
)
```

`build_application` receives the borrowed state pointer, test runtime, logical
viewport size, and display scale. It lets an integration test exercise the
same application composition, focus setup, semantic descriptions, and callbacks
as the native host without creating an SDL window or GPU device. Supplying both
`render` and `build_application`, or neither, returns `.Invalid_Application`.

## Menus, dialogs, windows and time

`open` runs the program on the same host code as `ui.run`, `runtime/hosted.odin`.
Which callback an event reaches, and in what order, is decided there and not by
testui. Only the platform is replaced: the clock, the clipboard, the file panel,
the window system and the event queue. A test never waits.

| Event | In a test | Then |
| --- | --- | --- |
| Menu shortcut | `press_key(&h, .S, primary=true)` | `on_menu_command` runs once; a held key does not repeat it |
| Menu item | `choose_menu(&h, COMMAND)` | `.Command_Disabled` when its item is disabled |
| File dialog | `accept_dialog(&h, "/notes/plan.txt")`, `cancel_dialog`, `fail_dialog` | `on_dialog` runs; `pending_dialog(&h)` is the request |
| Close button | `request_close(&h)` | `closed(&h)` tells whether the application allowed it |
| Timer | `advance_time(&h, 150*time.Millisecond)` | everything due on the way runs, in order, at its own time |
| Second window | `secondary_window(&h)` | a handle that `click`, `press_key` and the rest accept |
| Switching windows | `activate(&h)`, `deactivate(&h)` | focus stays; an unfinished composition ends |
| Held drag | a `.Move` near the edge, then `advance_time` | the list scrolls while the pointer rests |
| Worker result | `wake_pending(&h)`, then `wake(&h)` | `on_wake` runs |
| File dragged out | `dragged_files(&h)`, `set_file_drag_outcome(&h, .Refused)`, `refuse_file_drags(&h)` | without the second, another application takes the files |
| File drop, clipboard | `drop_file`, `set_clipboard_text`, `clipboard_text` | the clipboard belongs to the test |

An unsaved document, from typing to the end of the application:

```odin
testing.expect_value(t, testui.click(&h, "Document"), testui.Status.Ok)
testing.expect_value(t, testui.type_text(&h, "draft"), testui.Status.Ok)
testing.expect_value(t, testui.request_close(&h), testui.Status.Ok)
testing.expect(t, !testui.closed(&h))
testing.expect_value(t, testui.click(&h, "Save"), testui.Status.Ok)
testing.expect_value(t, testui.accept_dialog(&h, path), testui.Status.Ok)
testing.expect(t, testui.closed(&h))
```

After `closed`, input returns `.Window_Closed`; `on_stop` runs from `close(&h)`,
so a test can still read the application's state. A save panel asks about
replacing a file itself, so `accept_dialog` with an existing path means the
person agreed. A wake is delivered only when the test calls `wake`, so it can look
at the screen before and after. The stale description check covers every open
window, which finds an application that updated one window and forgot the other.

**Time stands still until a test moves it.** Timers, animations, tooltips, key
chords and the caret share one clock, and only `advance_time` moves it. When an
input returns, everything that was ready has run. `scheduled_work(&h)` tells what
is left: work that runs only when time passes.

```odin
work := testui.scheduled_work(&h)
testing.expect(t, .Scheduled_Wake in work.kinds)          // the debounce is waiting
testing.expect(t, work.kinds <= {.Caret_Blink})           // idle, apart from the caret
```

`work.next` and `work.next_ns` are the first of them and how long until it runs.
A focused text field always waits for `.Caret_Blink`, every 530 ms, as in a
window. So a test that advances time to show that nothing happens should check
`scheduled_work` instead, or expect the caret's repaint. To hold the caret solid,
call `alicorn.text_caret_blink_configure(h.runtime, 0, false)`.

### Motion

A moment is where everything is drawn right now, with what moves it. Compare two of
them, or use the checks built on that:

```odin
before := testui.moment(&h)
defer testui.moment_destroy(&before)
_ = testui.click(&h, "Find similar")

testui.expect_still(t, &h, "audition-deck", during=200*time.Millisecond, since=&before)
testui.expect_settled(t, &h, within=600*time.Millisecond, idle=true)
```

| Check | Fails when |
| --- | --- |
| `expect_still(t, &h, "deck", "tools", during=…)` | one of the parts is drawn elsewhere, at another size, fades or leaves, in any frame. `deck: moved (0.0, 1.0) after 48 ms` |
| `expect_settled(t, &h, within=…)` | something still moves then, with its name. `idle=true` also refuses timers and a caret |
| `expect_no_jump(t, &h, limit=24, during=…, since=&before)` | something goes farther than `limit` from one frame to the next. With `since`, taken right before a change is turned round, what happens at once counts too |

Each lets time pass itself, a sixtieth of a second at a time. Parts are named by their
key. One without a key is named by its label or source line, as `moment_compare` and
`change_text` report it.

`moment_compare(a, b)` lists what appeared, is leaving, is gone, moved, was resized,
faded or was redrawn, and nothing for two equal moments. A change with `inside` set only
repeats what happened to the part it is in. `moment_ghosts(m)` lists what cannot be seen
and still has the focus or can be read by a screen reader.

For pictures of the same, use [`--frames`](capture/README.md#several-moments-of-one-change).

### A wake that repeats

```odin
render :: proc(app: ^App, ctx: ^ui.UI) {
    _ = ui.schedule_after(ctx, .Frequent, 1_000_000_000) // .Repeating_Wake
```

A turn that returns `.Repeating_Wake` delivered its input; `stale_text(&h)` names the
class, the delay and the line that called `ui.schedule_after`. If a helper makes the
call, that is the helper's line unless it passes its own `loc := #caller_location`
on. It is reported once, and again if it stops and comes back. No
time passes and no callback runs, so timers in the test are not disturbed.

Arm the wake where the need begins: in the handler, in `on_start`, or again from
`on_scheduled_wake`. A clock, a poll or an animation written that way passes. 
The check proves that describing armed a wake, not what follows. Two things can:

- **The window never sleeps**, if nothing stops the next wake from being armed.
- **The wake never runs**, if updates keep coming. Each class holds one deadline, and
  every description moves it.

So a wake armed only while something is pending, such as
`if app.dirty { ui.schedule_after(...) }`, is reported although it may end by itself.

The check does not see a callback that arms its own next wake for ever, or work that
is not a scheduled wake. For those, check `scheduled_work(&h)` in each state a
person can leave the window in. `check_stale=false` turns both checks off.

What this does not prove: that AppKit or Windows shows the menu, that the real
panel returns the path, or that the window system sends the event. Keep a native
check for those. `open_host` has none of these events; its input kinds in a
replay log are limited to those `step` accepts.

## Input and queries

- `Key` is Alicorn's logical application-key vocabulary after platform
  translation. The generic part is the editing, navigation, letter, digit and
  function keys. `Fit_Selection`, `Open_Repository`, `Workspace_Search`,
  `Workspace_Rename`, `Open_Command_Palette`, `Find`, `Find_Next/Previous`,
  `Context_Menu`, `Command_1..3`, `Toggle`, `Tab_Next/Previous` and `Zoom_*` are
  **deprecated** compatibility aliases for one application's shortcuts: they keep
  working, but new tests should send the physical key plus modifiers through an
  application `Binding_Table` and `on_command` (see the command-binding tests),
  or a semantic action, so the test does not depend on testui knowing the
  application's commands. It tests shared routing and callbacks; it does not simulate OS
  scancodes or a platform's own menu tracking.
  Text-editing keys such as `Word_Left` and `Delete_Word_Backward` directly
  express the normalized intent delivered to a generic editor callback.
- `step` delivers one typed input turn. A turn includes up to four normal
  application descriptions while Alicorn's root is invalidated (and up to four
  retained presentation frames); it does not keep describing until arbitrary
  application work stops. A turn that cannot settle returns `.Did_Not_Stabilize`.
- `open(&app, program)` drives the `ui.Program` that `ui.run` does; `open(&app,
  render)` is the short form; `open_host` takes lower-level host callbacks one by
  one. `click(&h, "Save")` clicks the one element with that accessible name, and
  `press_key(&h, .S, primary=true)` sends a shortcut.
- `open_host(..., interaction_update_policy=)` defaults to `.Correct_After_Interaction`,
  the same policy and default as `ui.run`: after a description that consumed a
  widget activation or controlled-value change, the harness describes once more
  in the same turn, so text described before a control shows the new state and
  the unmodified Getting Started render logic works as written. Select
  `.Explicit` to keep the lower-level guarantee that a description happens only
  when something invalidated one; `refresh(&h)` requests one explicitly (for
  example after state changed outside an input, or after repairing a hard error).
- A program's `on_wake` and `wake(&h)` cover the worker
  pattern: `wake` delivers `on_wake` in an `.Async_Wake` cause, then the harness
  describes the root once (default `.Invalidate_Root`, like `ui.run`) unless the
  callback already invalidated. `wake_update_policy=.Explicit` is the negative
  control, `explicit_wake_updates` in a program. `wake`
  returns `.Unsupported_Input` without an `on_wake`. An application-owned
  semantic action also reaches `on_wake`, in the turn that queued it.
- Every handle describes the application once more after each
  settled turn and fails the turn with `Status.Stale_Description` if anything
  changed: an update was never requested, or a region kept its revision while its
  content changed. `stale_text(&h)` names each node, its source line and both
  values. A test that counts descriptions opens with `check_stale=false`, or
  builds with `-define:ALICORN_TESTUI_CHECK_STALE=false`. See the
  [stale description check](../docs/application-mutation-diagnostics.md#stale-description-check).
- The same extra description finds a window that may never sleep. If it calls
  `ui.schedule_after`, with no input, the turn fails with `Status.Repeating_Wake`:
  a wake describes, and describing can arm the next. See
  [a wake that repeats](#a-wake-that-repeats).
- `set_appearance(&h, {color_scheme=.Light, text_scale=1.5, text_scale_known=true})`
  reports the user preferences a host would. Use it to test a light theme and
  enlarged text. The harness starts with `.Unknown` and a text scale of 1.
- A hard authoring error (a repeated widget identity, an unbalanced scope, an
  invalid component argument) fails `open` or the turn with `Status.Hard_Error`.
  `hard_error_text(&h)` and `last_turn_diagnostic(&h)` keep the diagnostic, and
  `find`, `find_text`, `expect_text` and `click` refuse to run against the mistaken
  tree until a clean turn (`refresh`) restores `.Ok`. Hosts print the same text to
  standard error; the harness consumes it instead so a test run stays quiet.
- `open` performs an initialization description before returning. Its turn
  report says `input=initialization` and `key=none`; `.Initial_Description` is
  reserved for that report and is rejected if passed to `step`.
- `click_at` injects pointer down/up at logical window coordinates. `click`
  uses a current `Element` snapshot, rejects stale snapshots, checks hit-test
  ownership, and then sends ordinary pointer input.
- `Input{kind=.Semantic_Action}` sends an advertised semantic action. This
  tests the semantic contract and is deliberately distinct from a coordinate
  click. A virtual semantic item can accept logical actions without being
  physically clickable.
- `find` reads semantics published by the application/runtime. It never
  guesses accessible names from visible text. Name, role, value, and explicit key
  filters can be combined; results distinguish none, unique, and ambiguous.
  `Query.value` with `match_value` matches a published value (a text field's
  contents, a slider's reading, or a static text's string).
- `find_text(&h, "Count: 1")` and `expect_text(&h, "Count: 1")` assert text
  publication: exactly one published `Static_Text` whose string equals the argument. A
  button's label is its accessible name, so find it with `Query.name`. Matching is
  exact and case-sensitive; two equal texts are `Ambiguous`, decorative and
  virtualized-out text is not found, and the result is about published
  semantics, not pixels. `text_diagnostic` explains a failure and lists the
  published texts. For a note that must be readable at a compact size,
  pair it with the glyph assertion below. See the [responsive specimen tests](../examples/20_responsive_overlays/main_test.odin).
- Geometry assertions operate on current `Element` snapshots. They check
  finalized logical bounds, so tolerances are logical pixels rather than
  physical display pixels. `expect_no_overflow` checks an element against its
  immediate retained parent; use `expect_inside` when the intended container
  is a different ancestor.
- `expect_visible_text` requires the expected bytes in a current shaped run,
  a retained text-paint command owned by the element or one of its descendants,
  nontransparent glyph paint, and matching glyph bounds intersecting the text
  owner's bounds, the queried element bounds, and the paint clip. This catches
  missing or stale shaped output in headless tests, but does not prove that a
  GPU rasterizer produced pixels. Keep native capture/readback tests for font
  residency, shader, antialiasing, and platform-renderer failures.
- Each returned `Element` owns its strings and remains a value snapshot. Call
  `destroy_element` or `destroy_find_result` when finished. After an input or
  description, query again before using its bounds to interact.
- `Text_Commit`, `Text_Preedit`, and `Text_Cancel` exercise retained text-field
  input/composition state. For a focused generic `text_input_target`, these
  events reach the same application text-input callback as the native host;
  preedit selection offsets are UTF-8 byte offsets. The text-change and
  text-input callbacks borrow their strings for that callback; clone data the
  application retains. A preedit may give its selection as characters
  (`composition_start_char`, `composition_length_char`), as an input method does.
- A `Key` that names a physical key is translated with its modifiers as the SDL3
  host translates it: the primary modifier with `.A` is Select All, and `.F2` is
  `.Workspace_Rename`. `Key` values such as `.Word_Left` or `.Paste` name an
  intent directly. Pass `on_drag` to `open` to receive drag events.
- `advance_time` advances the harness's monotonic virtual clock explicitly.
  After `open` it wakes at each deadline on the way, as a window's host does, and
  draws one motion frame exactly at the end; after `open_host` it ticks retained
  motion once. No real sleep or automatic time advancement occurs. `last_turn` and `last_turn_diagnostic` explain bounded-turn failures.
  `Turn_Report.key_valid` distinguishes an actual key input from other turns,
  and `pointer_target` retains the physical hit-test result after corrective
  descriptions finish.

## Bounded replay logs

`replay_log_create`, `replay_log_step`, `replay_log_encode`,
`replay_log_decode`, and `replay_log_play` record and replay up to 256 typed
input turns. Each turn records the input kind, stable semantic pointer/focus
IDs, semantic revision before and after the turn, causal ID/kind/action, and
deterministic retained-work deltas for descriptions, reconciliation, measure,
layout, paint, composition, text shaping, and semantic publication. Application
tests still assert their own model state; the harness does not reflect
arbitrary application memory.

Committed text, preedit text, and semantic-action text are **redacted by
default**. The log keeps byte counts and refuses replay if a required text
payload was omitted. Pass `include_text=true` only for fixture data that is
safe to store: opted-in logs contain those exact strings. The recorder caps
logs at 256 turns and 64 KiB of captured text; encoded files are limited to
1 MiB. Treat text-enabled recordings as source documents.

```odin
log := testui.replay_log_create()
defer testui.replay_log_destroy(&log)

status, log_error := testui.replay_log_step(&log, &handle,
    testui.Input{kind=.Key, key=.Page_Down})
if status != .Ok || log_error != .None { return }

data, log_error := testui.replay_log_encode(&log)
defer delete(data) // bytes belong to the allocator passed to encode
if log_error != .None { return }
```

Decode the artifact and call `replay_log_play` on a fresh handle initialized
with the same fixture state. Playback checks semantic identity, focus,
revision, stabilization, and cause metadata. `compare_work=true` also requires
exact retained-work counters, which is useful for same-build regression runs
and may intentionally differ across Alicorn revisions.

Replay logs are CPU-only and do not contain pixels. For a native visual
artifact, run the same fixture through the native host's
`--diagnostics --capture-after=N --capture-dir=...` path; it writes a PPM
screenshot alongside platform/runtime diagnostics. Keep pixel baselines
specific to the backend and display scale. See the
[native diagnostics guide](../docs/development.md#native-diagnostics).

## Pattern conformance checks

`pattern_checks.odin` adds opt-in, reusable contract checks for composed
interaction patterns: a single-select list/combobox, a modal dialog, roving
lists and grids, radio groups, static tables, and interactive data grids. They
are assertions over published semantics and normal input, not a runtime
registry. Resolve the parts by `Query`, an explicit `Semantic_ID`, or a stable
key, then call `pattern_check`; a failed report carries the failing step,
expected/actual values, part, semantic/key identity, causal metadata, and the
bounded turn.

Combobox checks cover the trigger/list/option contract, keyboard and pointer
open and selection, navigation including disabled skipping and wrap, Escape and
Tab dismissal, type-ahead, virtual reveal, two-owner identity, and selected
identity across reordering. Modal checks cover focus containment and traversal
wrap, covered pointer/semantic activation rejection, Escape and primary-action
parity, focus recovery after a child is removed, and nested overlay ownership.
Roving checks cover one Current item and one focus representative, linear or
grid-stride navigation, disabled skipping, boundary/wrap policy, Home/End scope,
reveal, keyboard/pointer activation parity, popup close, and optional Escape
focus restoration. Radio checks cover at-most-one `Checked` (initial no
selection is permitted), `selected_id` agreement, disabled non-focusability,
arrow focus movement, and Space/Return/pointer/semantic-Press activation parity.
Static `Table` checks cover the role/nesting/coordinate/header/logical-count
contract and optional virtual-row windows without requiring managed focus.
`Data_Grid` checks add one focused cell, directional navigation, disabled-row and
disabled-cell skipping, containment, reveal, row/cell selection agreement, and
activation parity. The two table kinds stay separate: see the [reference
section](../docs/reference.md#radio-group-static-table-and-data-grid) for the
Table-versus-Data-Grid distinction and the action-parity rule. Optional parts
skip phases a composition does not publish. See the [reference
section](../docs/reference.md#pattern-conformance-checks-testui) for the API,
the roving configuration, and the negative-control recipe.

`Element` also snapshots `parent_semantic_id`, `collection_id`,
`position_in_set`, `size_of_set`, `logical_count`, `realized_first`,
`realized_last`, `tree_order`, `is_collection`, `is_virtual_item`,
`collection_selected`, `collection_current`, `collection_selected_id`, and
`collection_current_id`. On a text field, `active_descendant_id` is the row it tells
assistive technology it points at.

The checks remain subject to the guarantee boundary below: no platform
accessibility bridge, native IME candidate window, or pixel verification.

## Layout and visible-text assertions

These helpers turn common visual intentions into checks over the real
finalized layout and text-paint stream:

```odin
panel := testui.find(&h, testui.Query{
    role=.Dialog, name="Search", match_role=true, match_name=true,
})
query := testui.find(&h, testui.Query{
    role=.Text_Field, name="Search commands", match_role=true, match_name=true,
})
defer testui.destroy_find_result(&panel)
defer testui.destroy_find_result(&query)

fills := testui.expect_fills_width(&h, &query.element, &panel.element)
testing.expect(t, fills.ok, testui.layout_check_diagnostic(fills))

contained := testui.expect_no_overflow(&h, &query.element)
testing.expect(t, contained.ok, testui.layout_check_diagnostic(contained))

visible := testui.expect_visible_text(&h, &query.element, "build")
testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
```

`expect_aligned` compares centers or edges (`.Center_X`, `.Center_Y`, `.Left`,
`.Right`, `.Top`, `.Bottom`) of two elements. `expect_inside` checks one
element against an explicitly selected container. Every check rejects stale
element snapshots; query the elements again after an input or description.

## Cut off text and labels

Bounds checks cannot see a truncated label. A button with a fixed width smaller
than its text is exactly where the layout put it, and its label is still
ellipsized. Ask about the text itself:

```odin
report := testui.expect_no_cut_text(&h)
testing.expect(t, report.ok, testui.cut_text_diagnostic(&h, report))
```

A node is cut off when its shaped text or label does not fit the box the node
gives it:

- `.Ellipsized`: a shortened value ending in an ellipsis is shown.
- `.Width`: the shaped run is wider than the box.
- `.Height`: glyph ink reaches above or below the box. A box only a little
  shorter than the line spacing passes when every glyph still shows, so in a
  22-unit button a label with descenders can fail where another passes.

A button's box is its bounds inside its padding, less the icon slot; a checkbox
or slider keeps room for its mark or track. Wrapping text that fits passes.
Wrapping text taller or wider than its node is reported even though it spills
rather than clips.

The check covers the whole scene by default. Pass `within` (an
`element.visual_node`, or `alicorn.node_by_key`) for one subtree, and `except`
for truncation you intend:

```odin
files, _ := alicorn.node_by_key(h.runtime, "changed-files", .Scroll_Region)
report := testui.expect_no_cut_text(&h, except={files})
```

`report.count`, `node`, `cut` and `text` identify the failures, and
`alicorn.node_presentation(rt, id).text_cut` answers for any single node.

Each node is compared with its own box only. Clipping by an ancestor or the
window is a layout question (`expect_inside`), so rows scrolled out of view
pass. Text fields scroll their value and are not checked. Run the check at each
viewport size you care about, with `resize`.

## Invalidation-frontier checks

`frontier_checks.odin` adds an opt-in per-cause assertion over the runtime's
debug invalidation frontier. `frontier_check` selects the last turn's
`Turn_Report.cause_id` (or an explicit cause), then checks stage visit counts,
changed-output counts, sampled nodes, changed-vs-unchanged, fallback presence,
and resolved region subscribers. A failed `Frontier_Report` carries the first
violated step, stage/cause/node identity, expected and actual values, and the
bounded turn; `frontier_failure_diagnostic` formats it like
`pattern_failure_diagnostic`.

The helper requires a debug build with `ALICORN_INVALIDATION_FRONTIER` enabled
(the debug default). In release builds, or with
`-define:ALICORN_INVALIDATION_FRONTIER=false`, it returns a clean
`.Capture_Available` failure rather than passing silently. See the
[issue #193 validation record](../docs/validation/issue-193-invalidation-frontier-2026-11-21.md).

## Guarantee boundary

The harness uses Alicorn's standard runtime, bundled fonts, semantic queries,
layout, and the input-routing order of the SDL3 and web hosts
(`runtime/input_routing.odin`). Pointer input is logical window input, so it
exercises hit testing and clipping; it does not model an OS device driver, window
focus, host chrome, or native menu accelerators.

It does not create SDL, a GPU device, or a platform accessibility bridge. To see
or test pixels, use [`testui/capture`](capture/README.md), which draws the same
handle offscreen. `testui` alone cannot verify rendered pixels,
shaders/backdrop effects, native menus/dialogs,
window chrome, physical input latency, OS IME candidate windows, or native
text-input activation. Those remain native-host validation responsibilities.
Synthetic preedit only tests Alicorn's composition handling.

The package has no SDL or AccessKit link requirement. Run its suite with the
repository toolchain:

```sh
odin test testui -collection:alicorn=/path/to/alicorn
```

The standard `tools/test.sh`, `tools/check.sh`, `tools/test.ps1`, and
`tools/check.ps1` commands include this suite.
