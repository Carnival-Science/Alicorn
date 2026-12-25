# Correctness by default

Question: can an ordinary Alicorn application stay correct without calling
`invalidate_root`, so that invalidation becomes an optimization?

**Decision: GO**, in the order given under [Recommendation](#recommendation).
Measured on 2026-12-22, Windows, against Scratchpad `0ab87ed` with its own
backend. Scratchpad's 360 `invalidate_root` calls were counted and dropped
through one wrapper. The Scratchpad changes are an experiment and were not
merged.

## Findings

1. **No exercised callback needed its manual call.** With automatic updates on,
   dropping every invalidation a callback made left exactly the stale screens
   that Scratchpad has today, finding for finding. Without automatic updates,
   dropping the manual calls left 148 stale turns out of 359.
2. **Automatic updates cost about 12% more descriptions** and no measurable
   time. The extra ones follow wakes that changed nothing.
3. **Changing the policy alone is not safe.** One Scratchpad view starts a
   backend read each time it is described. The read's completion wakes the
   application, an automatic wake describes again, and the application spins.
4. **The work found three Alicorn bugs and two Scratchpad bugs.** The check
   found the Alicorn ones; running the workloads found the Scratchpad ones.

Only 66 of the 360 calls ran in these workloads. Nothing here says what the
other 294 do.

## The stale description check

`alicorn.stale_description_check` describes a settled Runtime once more, with
region reuse turned off, and reports what reconciliation changed. A correct
application changes nothing.

```text
Alicorn: stale application description (1)
  after: application wake event

  alicorn.ui.root/search/result-count
    described at .../main.odin:9
    retained Text: "0 results"
    fresh Text:    "1 results"

  last declared invalidation: "SDL application initial frame"
```

The questions the design had to answer:

| Case | Answer |
| --- | --- |
| Focus, scroll, text editing, native resources | The check uses the live Runtime, never a second one. |
| Consumed clicks and actions | Events are cleared when read, so a second description cannot repeat them. |
| Clocks, counters, state changed while describing | A difference is confirmed by a third description. If that differs too, it is reported as unstable, not as a forgotten update. |
| Animation | Motion samples are retained presentation, not description. The check injects the host's clock as usual. |
| A region whose revision did not move | Reuse is off during the check, so its content is compared and the revision is named. |
| Side effects while describing | They happen, as they do on a window resize. The check exposes them; it cannot undo them. |

The check repairs what it finds. Each fault is therefore reported at the event
that caused it, and later turns start from a correct screen.

- **Tests:** `testui.open(..., check_stale=true)`, or
  `-define:ALICORN_TESTUI_CHECK_STALE=true` for a whole suite.
- **Running application:** `-define:ALICORN_CHECK_STALE=true` with the SDL_GPU
  or SDL3/WebGPU host. It runs when a window is about to wait for input, at most
  four times a second, and only after something was delivered. It has to run there: a
  forgotten invalidation never causes the description that would reveal it.

## Method

A `testui` harness ran Scratchpad's real render procedures, callbacks, worker
threads and backend library on a small Git workspace: startup, opening files,
typing, caret movement, undo, save, scrolling, find, workspace search, command
palette, settings, tabs, zoom, wrap, pins, hover, clicks and an external file
change. A second pass ran 45 commands and pressed every control on the
workbench, Git, search, settings and find screens.

| Configuration | Policies | Manual calls |
| --- | --- | --- |
| Explicit | Scratchpad today | kept |
| Automatic | `ui.run` defaults | kept |
| Automatic, callbacks dropped | `ui.run` defaults | dropped unless made while describing |
| Automatic, all dropped | `ui.run` defaults | all dropped |
| Explicit, all dropped | Scratchpad today | all dropped |

## Results

Stale turns, from one build with every Alicorn fix and both Scratchpad fixes
below. The crawl columns include the workloads:

| Configuration | Workloads | With command crawl | With control crawl |
| --- | ---: | ---: | ---: |
| Explicit | 2 | 6 | 3 |
| Automatic | 2 | 6 | 3 |
| Automatic, callbacks dropped | 2 | 6 | 3 |
| Automatic, all dropped | 8 | 13 | 9 |
| Explicit, all dropped | 148 | 151 | 217 |

The first three rows report the same events and the same source lines. All of
them are the Scratchpad focus and caret fault described below.

The extra stale turns when everything is dropped all come from work that ran
while describing or straight after the frame: a queued file open, a queued tab
change, and closing Quick Open.

Work for the workloads without a crawl, two runs each with the check off,
about 370 events and 200 wakes:

| Configuration | Descriptions | Time in input and wake turns |
| --- | ---: | ---: |
| Explicit | 361, 371 | 561, 768 ms |
| Automatic | 416, 407 | 571, 497 ms |
| Automatic, callbacks dropped | 423, 432 | 551, 591 ms |

Run-to-run variation is larger than any difference in time. The number of wakes
also varies between runs, because the workers are real.

In the real SDL_GPU application, the editing scene took 12 descriptions under
every configuration. Quick Open took 6 or 7 and Git history 5 or 6. The native
check independently reported the same focus fault as the harness.

## Bugs found

Fixed in Alicorn, each with a regression test:

- **Select showed the wrong rows.** In a list longer than its popup, the active
  option was drawn hundreds of pixels outside the list after an arrow key, End
  or any later update.
- **Menus highlighted the wrong row.** The highlight stayed behind when the
  keyboard moved to another item.
- **Waiting notices did not come back.** A notice held back by a dialog stayed
  hidden after the dialog closed, until something else updated the window.

In Scratchpad, fixed only in the experiment:

- **Structural views reload on every description.**
  `projection_sidebar_prepare` clears its cached revision and does not set it
  again, so Go to Symbol and the Tasks and Links views do a synchronous backend
  read each time. This is the loop in finding 3.
- **Two selected tabs.** With split panes, opening Workspace Search selects both
  the document and the Search tab, which Alicorn rejects as a hard error.

Still present in Scratchpad: the "Editor focused" status text and the editor
caret can lag by one update. Both are described from focus or caret geometry
that the same frame then changes. The
[follow-up](runtime-state-read-while-describing.md) found two different causes.

## The rule that remains

An application on automatic policies needs a manual request in one case: state
that changes **while describing, or in after-frame work**. The host cannot infer
that one without describing forever.

The matching rule for work: **a description may start background work only if it
remembers having started it.** Otherwise each result asks for it again.

## What is not automatic yet

`on_wake`, consumed control results, handled keys, application text input,
pointer buttons, commands, menu commands and file drops already request a
description. These did not when measured:

| Callback | Frequency |
| --- | --- |
| `on_dialog`, `on_close_requested`, `on_scheduled_wake` | low |
| `on_drag`, `on_scroll`, pointer movement | up to once per input event |
| `on_tick` | every display frame |

The first row is now covered by `wake_update_policy`. The other two rows stay
explicit. Debug builds also report a wake loop (step 3 below).

## Recommendation

1. **Extend automatic updates to the low-frequency callbacks before v0.3.0.**
   They have the same cost profile as `on_wake`, and nothing about them tells an
   author that they differ.
2. **Leave the high-frequency callbacks explicit until measured.** Describing on
   every scroll event would undo retained scrolling.
3. **Report a wake loop.** Automatic wakes turn a harmless repeated request into
   a busy application. The host can count descriptions that follow only wakes
   and name the pattern.
4. **Move Scratchpad to the automatic policies** after its structural-view fix,
   then remove manual calls file by file with the check on. Start with the 66
   covered calls.
5. **Then describe `.Explicit` as an optimization** for applications whose wakes
   mostly change nothing.

## Acceptance for v0.3.0

Correctness by default is a v0.3.0 release criterion, next to the
[WebGPU migration](../webgpu-migration.md):

> Write ordinary Odin code and change your application state. Alicorn keeps the
> interface current, reuses unchanged work and diagnoses stale output during
> development.

| Criterion | State |
| --- | --- |
| Low-frequency callbacks update the screen without a manual call | Done |
| The stale check runs in tests and in the WebGPU host | Done |
| Scratchpad runs on the automatic policies and returns to idle | Done |
| Scratchpad needs no manual call in an ordinary handler | On a branch; see below |
| Reading focus while describing does not leave stale output | Done |
| Reading geometry while describing is documented as last-layout data | Done; Scratchpad still misreads it once |
| Scroll, drag and tick policies are measured and documented | Not started |

Track progress in Scratchpad with four numbers: remaining manual invalidation
calls, stale updates, redundant descriptions, and application CPU time with idle
activity.

## Removing the manual calls from Scratchpad

Scratchpad had 363 manual calls. On its `simplify-updates` branch 29 remain, and
none is in an ordinary key, command, control, wake or dialog handler.

| Remaining calls | Count |
| --- | --- |
| Text measured or loaded while describing | 10 |
| State the other window shows | 9 |
| Work that runs after a frame | 5 |
| Drags, pointer movement and the wheel | 5 |

Test walks with the stale check on run the commands that need no native dialog or
clipboard, the visible controls and the main gestures. They reach 11 of the 29. Dropping those one
at a time left a stale screen for 8. The other 18 were kept by reading the code.

This needed one fix here: input delivered to an interaction scope, a Select choice
and a notice action did not count as consumed interactions, so nothing described
again after them.

What the remaining calls suggest:

- `on_drag` reports transitions, not every movement, so a policy could cover it
  without describing on each pointer event.
- Neither host kept two windows current. The SDL3/WebGPU host never described the
  other window. This page first said that the SDL_GPU host did, but it described
  the second window before the main window had handled its input, so a click in the
  main window left the second one behind. Both are fixed: see
  [#317](issue-317-shared-windows.md).
- `ui.after_frame` runs its callback once but does not ask for a description, so
  an application that defers a command must ask for itself. Scratchpad does so in
  one place. Wait for a second consumer before adding an API.

## Not covered

- The browser and plugin hosts have no sampled check. The SDL3/WebGPU host has
  one; it was added after these measurements.
- The SDL_GPU host checks the main window, not secondary windows. The
  SDL3/WebGPU host checks both.
- Drag, dialog, scheduled-wake and secondary-window paths were not exercised.
- Region revisions were tested in fixtures only. Scratchpad uses no regions.
- Other platforms were not measured.
