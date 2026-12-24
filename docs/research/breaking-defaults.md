# Breaking changes after v0.2.7: defaults and the authoring surface

Status: partly implemented, 2026-12-24. The first section audits a list of
recommended defaults against `master` at `ef0eda26` (v0.2.7). The
[outcome](#outcome-designing-from-ideal-programs) records what was built after
changing method, and replaces the proposed breaks where they differ.

## Summary

`ui.run(&app, render, title="My Application")` already compiles and already
gives automatic updates, skipped redundant frames and an idle application that
does no work. Most recommended runtime **behaviour** is in place. What is worth
breaking is the **surface around that line**:

- `ui.run` takes 38 parameters and is written out three times (SDL_GPU,
  WebGPU, browser), with 39 on WebGPU.
- 17 of its callbacks hand the application a `^alicorn.Runtime`.
- 20 of the 24 example directories import `alicorn:runtime` somewhere. Some are
  host examples, but ordinary styling, keys and custom surfaces need it too.
- Choosing native WebGPU means importing `alicorn:ui/webgpu` in application
  code.

## Where each default stands

| Area | Recommended | Today | Change needed |
| --- | --- | --- | --- |
| Application state | Ordinary structs | Met | None |
| Entry | One `ui.run` | Three signatures, one name | Break |
| Updates | Automatic | Met for clicks, wakes, dialogs. `on_tick`, drag, scroll and pointer movement are explicit by design | None |
| Presentation | Skip redundant frames | Met | None |
| Idle | No continuous work | Met. `on_tick` opts into 60 Hz | None |
| Identity | Automatic, keys for data | Met. A repeated identity is a reported error | None |
| Modal focus | Initial focus and restore | Met | None |
| Keyboard, accessibility | Shared and on by default | Met for built-in controls | None |
| Text | Multilingual shaping and fallback | Built in. Acceptance coverage not re-audited here | None |
| Memory | `MemoryUsage` once validated | Waiting on wgpu-native | Later |
| Renderer | WebGPU after acceptance | SDL_GPU default, chosen by import | Break (mechanism now, default later) |
| Headless tooling | In development builds | `testui` ships with the package | None |
| Stale checking | Standard in correctness testing | `testui` default off | Break |
| Skipped-frame verification | Development validation | Opt-in define | Turn on in CI |
| Regions | Optional | Met | None |
| Layout | Predictable intrinsic sizing, explicit flex | `grow=0`, typed sizing still labelled a prototype | Decide |
| Host integration | Separate path | Mixed into `ui.run` and `alicorn:runtime` | Break |
| Diagnostics | Actionable, located, machine-readable | Located text and a text sink. No structured form found | Additive |

## Proposed breaks, in order

### 1. A small `ui.run`

Keep `state`, `render`, `title`, `width` and `height`. Group the rest by who
needs it. The names below are a sketch.

```odin
ui.run(&app, render, title="My Application")

ui.run(&app, render, title="My Application",
    events={on_start=start, on_wake=wake, on_stop=stop},
    commands={bindings=bindings, menus=menus, on_command=command},
    host={window_decorations=.Integrated},
)
```

One definition of these records serves all three hosts, so a hook is added once.

### 2. Callbacks without `Runtime`

Give callbacks a `ui` context that exposes what applications do there: request
a description, move focus, use services. Keep the raw Runtime reachable through
one explicit call for advanced hosts and diagnostics.

### 3. A complete `ui` package

The goal is that an ordinary application imports `alicorn:ui` and
`alicorn:testui` only. Move keys, colors, text styles, painted surfaces and
node queries across. Treat `alicorn:runtime` as the advanced host layer. The
examples are the measure: each ordinary one should stop importing the runtime.

This and item 2 are the large items. They touch most consumers.

### 4. Renderer as a build choice

Application code should import `alicorn:ui` for every backend. Odin rejects
`import` inside `when` (checked on `dev-2026-12`), so a `-define` cannot select
it. The likely route is a renderer collection or file path chosen by
`tools/run.sh` and `tools/build.sh`. It needs a prototype that proves only the
selected backend links and that WASM builds stay free of native packages, which
is the condition [WGPU-002](../webgpu-architecture-decisions.md) sets.

Changing the **default** to WebGPU stays behind the acceptance gate in
WGPU-004. These are two separate changes.

### 5. Stale checking on by default in `testui`

`testui.open` would default to `check_stale=true`, with `false` as the opt-out.
It describes once more after each settled turn, so large suites get slower and
some will start failing on real faults. Measure both on Scratchpad first.

## Not proposed

- Automatic identity for dynamic data. A positional fallback would move focus
  and text state to the wrong record after a sort.
- Automatic updates for `on_tick`, drag, scroll and pointer movement. They run
  often and usually change nothing.
- A component framework or a new state model.

## Open decisions

1. **Forwarding.** The [compatibility policy](../api-compatibility.md) asks for
   deprecated forwarding for one release where practical. A clean break for
   `ui.run` is simpler; keeping 38 parameters beside the new ones is not worth
   it. The policy should say so.
2. **Release shape.** One breaking release (v0.3.0) with a single migration
   note, rather than a break in each patch release.
3. **Layout defaults.** Finish typed sizing as the only sizing form, or leave
   layout alone in v0.3.0. This audit did not measure enough to recommend one.
4. **Consumers.** Port one real application alongside items 1 to 3 to check the
   result before release.

## Outcome: designing from ideal programs

An inventory of parameters was the wrong starting point. Ten programs were
written first as they should read, and the library was changed until they
compiled and their headless tests passed: [tests/ideal](../../tests/ideal). A
break had to remove a responsibility or a concept, not rename one.

| Program | What it forced | What still costs the reader |
| --- | --- | --- |
| counter | Nothing. It already compiled | |
| settings | Nothing new | The caller creates and destroys the text buffer |
| search | Nothing new | The same buffer pair |
| files | `ui.text` and layout options | No tree control: indentation is a spacer box |
| confirm | `ui.dialog` | It is described from `render_overlays`, not beside the button that opens it |
| async | `Application_Context`, `ui.waker`, `Program` | A mutex, a join and a waker are the application's, by design |
| editor | `ui.open_window(ctx, ...)`, `ui.close_window`, `ui.quit` | State shown in two windows still needs a waker to update the other |
| meter | `ui.geometry_surface`, `ui.schedule_after` | A retained node ID and a deadline the application re-arms |
| component | Nothing new | |
| headless | `testui.open(&app, program)`, `press_key` | `bindings={bindings=...}` repeats a word |

The six questions, across all ten:

- **Is every line necessary?** Yes, apart from the costs in the table.
- **Is ownership obvious?** State is a local struct in `main`. Text buffers and
  workers are released by whoever created them. A browser build still needs
  package storage, which no native program here shows.
- **Can the reader predict when code executes?** `render` may run more than once
  for an event, and the stale check in tests adds a run. Effects belong in
  handlers.
- **Can a component be extracted without changing behavior?** Yes. Identity comes
  from the caller's key, and omitting it is a reported error.
- **Are runtime internals needed?** No. None of the ten imports
  `alicorn:runtime`.
- **Could an agent change one from the public documentation?** Not measured. No
  agent trial was run against this surface.

Not done:

- Renderer selection is still an import.
- Dialogs still live in a separate overlay pass, because a modal root must
  follow the application root.
- A tree control, and an owning text value that needs no destroy call.
- Keys and typed styling were not all moved into `ui`. Larger examples still
  import `alicorn:runtime`.
- No application outside this repository has been ported.
