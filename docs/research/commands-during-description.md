# Commands run during a description (`from_build`)

Investigated against Alicorn `98c7e0e2` and Scratchpad `10343d5`. No behaviour or
API was changed.

**Follow-up:** the recommendation was implemented in Scratchpad on the branch
`refactor/description-safe-commands`, and the rule is now in the
[guide](../guide.md#keep-borrowed-data-alive-until-the-description-ends). The
text below describes the code as it was.

## Finding

Scratchpad can drop `from_build` without any new Alicorn API. Alicorn already
provides what the flag stands in for:

- `alicorn.description_is_open(rt)` (`runtime/public_queries.odin`) says whether
  a description is running.
- `ui.after_frame(ctx, state, callback)` runs a callback after the description
  has reconciled and laid out. It queues every registration.

A temporary `testui` probe confirmed that `description_is_open` is true inside a
`ui.button` handler and false inside an `after_frame` callback, and that two
callbacks registered in one frame both ran.

## Why the app defers

`bridge.backend_command` reads the newest backend state before it returns, and
`backend_read_latest` calls `state_destroy` on the old one
(`frontends/alicorn/bridge/session.odin`). A description holds strings and slices
borrowed from that state, so a command run from a button handler can free data
the rest of the description still reads. The application owns this data, so
Alicorn cannot protect it.

Two smaller effects also apply. Widgets described before the command show the old
state until the next description, which `invalidate_root` already requests. Calls
such as `alicorn.focus` act on the previous frame's tree.

## What the app built

| Mechanism | Where |
| --- | --- |
| `from_build` / `during_description` parameters | `command_palette.odin`, `quick_open.odin`, `quick_open_view.odin` |
| `app.ui_description_runtime == rt` | `pinned_surface.odin`, `semantic_zoom.odin`, `editor_folding.odin` |
| `frame_deferred_action_schedule` | 25 call sites in 11 files |

Both flags answer the question `description_is_open` answers.

`frame_deferred_action_schedule` holds **one** action. A second one in the same
frame is refused. `semantic_zoom.odin` can schedule one from the description
itself, so a click in that frame could be refused. This was not observed.

## Paths that do not defer

These reach `backend_command` from inside a description today:

- A Go to Symbol row: `symbol_picker.odin` → `projection_sidebar_navigate`.
- The Save As overwrite dialog: `save_as_confirm_overwrite` and
  `save_as_cancel_overwrite` (`app_dialogs.odin`), called from `app_layout.odin`.

No failure was reproduced. In the symbol picker, closing the surface empties the
list the loop is reading, and a length check then skips the remaining rows.

## Other consumers

Acetate's `host-spike` keeps a `pending_action` "applied on the next tick, never
while building". That is the same rule with a third mechanism. `ui.after_frame`
would serve it.

## Recommendation

1. **Scratchpad.** In each command that reaches the backend, ask
   `description_is_open(rt)` and defer there, so callers pass nothing. Delete
   `from_build`, `during_description` and the `ui_description_runtime`
   comparisons. Make the frame queue hold more than one action. Send the two
   paths above through it.
2. **Alicorn.** Add no API. Document the rule in `docs/guide.md`: a handler that
   runs during a description must not free data the description borrows; defer
   with `ui.after_frame`. The guide does not say this today.

A payload-carrying `after_frame` would remove the app's own queue. It would have
to own copies of arbitrary data, and nothing yet needs it enough to justify that.

**Not evaluated:** the bridge could keep replaced state alive until the next
description instead of freeing it at once. Commands could then run inline and
most of the 25 deferrals might go. The focus and partial-state effects above
would need testing first.

## Regression tests needed

- **Alicorn (`testui`).** `description_is_open` is true for button activation and
  scoped events, and false in `on_key`, `on_command` and `after_frame`. Every
  `after_frame` registration runs.
- **Scratchpad.** For Quick Open, the command palette, Go to Symbol and Save As:
  activating from the description leaves backend state untouched until the frame
  ends, then runs once. Two deferred actions in one frame both run. The same
  command from a menu or key runs at once.
