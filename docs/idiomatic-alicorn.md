# Idiomatic Alicorn

Start with [Hello](../examples/01_hello/main.odin). Put the values you would
save to a file in an ordinary Odin struct. Pass it to `ui.run` with a procedure
that describes the current interface. The same procedure works in
[TestUI](../examples/01_hello/main_test.odin).

## A checklist you can run

In a fresh [independent project](getting-started.md#start-an-independent-project),
save this as the only Odin file, `main.odin`. Run it with
`./vendor/alicorn/tools/run.sh .` or `./vendor/alicorn/tools/run.ps1 .`.

```odin
package main

import "core:fmt"
import ui "alicorn:ui"

Task :: struct {
    id: u64,
    title: string,
    done: bool,
}

App :: struct {
    tasks: [3]Task,
    hide_done: bool,
}

task_row :: proc(ctx: ^ui.UI, task: ^Task) {
    if ui.key_scope(ctx, task.id) {
        ui.checkbox(ctx, task.title, &task.done)
    }
}

render :: proc(app: ^App, ctx: ^ui.UI) {
    if ui.column(ctx, grow=1, padding=20, gap=12) {
        remaining := 0
        for task in app.tasks {
            if !task.done { remaining += 1 }
        }
        ui.text(ctx, fmt.tprintf("%d remaining", remaining), size=22)
        ui.checkbox(ctx, "Hide completed", &app.hide_done)
        if ui.column(ctx, grow=1, gap=8, overflow=.Scroll_Y) {
            for &task in app.tasks {
                if app.hide_done && task.done { continue }
                task_row(ctx, &task)
            }
            if app.hide_done && remaining == 0 {
                ui.text(ctx, "All done")
            }
        }
    }
}

main :: proc() {
    app := App{tasks={{17, "Edit", false}, {42, "Review", false}, {83, "Publish", false}}}
    ui.run(&app, render, title="Checklist", width=420, height=340)
}
```

Tick **Review**, then **Hide completed**. The count should read **2 remaining**.
Show completed tasks again and check that only **Review** is checked. Try the
same interaction with Tab and Space. Shrink the window until the tasks scroll.
The count and filter stay above the scrolling area.

<details>
<summary>Check the filter without opening a window</summary>

Save this beside the checklist as `main_test.odin`. Run
`./vendor/alicorn/tools/test.sh .` or `./vendor/alicorn/tools/test.ps1 .`.

```odin
package main

import "core:testing"
import "alicorn:testui"

@(test)
test_hide_completed :: proc(t: ^testing.T) {
    app := App{tasks={{17, "Edit", false}, {42, "Review", false}, {83, "Publish", false}}}
    h, status := testui.open(&app, render, width=420, height=340, check_stale=true)
    if !testing.expect_value(t, status, testui.Status.Ok) { return }
    defer testui.close(&h)

    for name in ([]string{"Review", "Hide completed"}) {
        item := testui.find(&h, {name=name, match_name=true})
        defer testui.destroy_find_result(&item)
        if !testing.expect(t, item.match == .Unique) { return }
        if !testing.expect_value(t, testui.click(&h, &item.element), testui.Status.Ok) { return }
    }
    testing.expect(t, app.tasks[1].done && app.hide_done)
    testing.expect(t, testui.expect_text(&h, "2 remaining").ok)
    hidden := testui.find(&h, {name="Review", match_name=true})
    defer testui.destroy_find_result(&hidden)
    testing.expect(t, hidden.match == .None)
}
```

</details>

## What to keep as the application grows

- **State.** The checkbox writes through a pointer. Use a button's boolean
  result for a one-time action. Under the default hosted policies the summary
  updates even though it appears before the checkbox. Keep side effects inside
  handlers because a description can run again. See [update exceptions](guide.md#when-the-interface-updates).
- **Identity.** The filter has one stable call site. Each task shares a call
  site with its siblings, so give it an ID that survives sorting and renaming.
  The ID belongs to the record. Filtering a row out can retire its UI state.
  Its checked value survives because the application still owns the record.
- **Composition.** Extract a procedure when a section has a clear job.
  Keep children inside the block that calls `ui.column`, `ui.row` or `ui.panel`.
  For an explicit scope, pair [begin and end](guide.md#procedures-that-own-a-container).
- **Interaction.** Use the control's keyboard behavior. For a confirmation,
  describe the modal in `render_overlays` and mark Cancel with `ui.initial_focus`.
  See [Recording Review](../examples/20_responsive_overlays/main.odin) for Escape and restoration.
- **Ownership.** Keep borrowed labels and slices alive through the entire
  description. Stage deletions that would free them until after the frame.
  [Form](../examples/02_form/main.odin) owns an editable buffer.
  [Portable Lifetime](../examples/21_portable_lifetime/main.odin) shows where to
  acquire and release resources when the browser can outlive `main`.
- **Verification.** Check the model and visible result separately. Use
  `testui.open(&app, render, check_stale=true)` during correctness testing.
  Check visible text at small sizes, then try real keyboard input, assistive
  technology and display scaling on the target host. See [Hello's visibility check](../examples/01_hello/visible_text_test.odin).
- **Performance.** Start with the loop. Measure [what a click costs](../examples/22_state_and_reuse/README.md)
  before adding a region. For thousands of fixed-height rows, consider a
  [virtual list](recipes.md#a-virtualized-list-with-selection).
