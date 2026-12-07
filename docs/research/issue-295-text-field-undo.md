# Issue #295: undo/redo and remaining editing actions for `Text_Field`

Research record, 2026-12-07. Nothing here is implemented.

## Where edits happen

Every runtime mutation of a `Text_Field` goes through `process_text_edit`:
typing, composition commit (`process_text_input`), grapheme, word and line
deletion, cut and paste. That is the one place to record history.

The application owns the value. The runtime holds a projection that the next
description overwrites, so an application can reject or rewrite any edit.

## Proposed model

Keep a bounded history of deltas for the **focused** field only. Do not keep
values.

```
entry = { start, removed, inserted, anchor_before, focus_before, result_hash }
```

- Undo is available only while the current value hashes to the top entry's
  `result_hash`. If the application rejected, rewrote or replaced the value, the
  hash differs and the whole history is discarded. The history can therefore
  never disagree with the application, and is never a second source of truth.
- Undo does not restore state itself. It proposes the inverse edit through
  `process_text_edit` and the ordinary `Text_Change`, so the application may
  refuse it, which in turn clears the history.
- Redo is the mirror list, cleared by any new edit.

A rewriting application (for example one that upper-cases input) loses undo for
that field. That is the safe outcome; supporting it would need the application
to take part, which should wait for a consumer that asks.

## Bounds and lifetime

- 100 entries and 64 KiB of `removed` + `inserted` bytes, dropping the oldest. A
  single edit larger than the byte bound clears the history instead.
- Freed on focus change, node removal and `destroy_runtime`. Native fields
  usually keep history across focus changes; keeping one history avoids per-node
  memory until a consumer needs more.
- No work when idle: recording happens only inside an edit.

## Grouping

- A typing run is one entry: consecutive single-grapheme insertions at the end
  of the previous one. Whitespace after non-whitespace, a caret or selection
  move, any other command, or a pause over one second starts a new entry.
- Consecutive single-grapheme deletions in one direction group the same way.
- Word and line deletion, cut, paste and a composition commit are each one entry.
- Preedit is never recorded, and undo is ignored while composing.

## Keys

Primary+Z undoes; Primary+Shift+Z redoes; Ctrl+Y also redoes outside macOS. They
join `Application_Text_Navigation_Key`, so bindings and menus keep precedence.
The browser host must prevent default when it handles them, or the hidden
textarea runs its own undo.

## Open questions before implementation

- Whether the hash needs a collision check (a length plus 64-bit hash seems
  enough for an editor affordance).
- Whether `ui.text_field` applications that set the buffer from outside need an
  explicit way to reset history, or the hash check is sufficient.
- A generic `text_input_target` keeps owning its own history; it should only
  receive the intents.

## Pointer selection

Double-click word selection, triple-click line selection and word-granularity
dragging already exist in the runtime. The browser host lacked a click count;
with it, `tools/test_web_text_editing.js` verifies all three with real pointer
events (#293). No further runtime work is needed.

## Context-menu editing actions

Not present. The runtime has a transient context menu
(`context_menu_open`), but its contents and invocation belong to the
application, `Text_Field` opens none by default, and the browser host does not
intercept `contextmenu`, so a right-click shows the browser's own menu over the
canvas, where it cannot act on the field.

A default menu would need:

- a decision on whether the runtime may open a menu the application did not ask
  for, and how an application replaces or suppresses it;
- Cut, Copy, Paste and Select All items calling the same procedures as the keys
  (`text_field_cut`, `text_field_copy`, `text_field_paste`);
- in the browser, Paste through the asynchronous read, which can show a
  permission prompt or be refused (Safari shows its own confirmation), so the
  item must tolerate doing nothing;
- keeping the selection when the secondary button is pressed inside it.

The first point is an API-ownership question, so this should be its own issue
once someone decides it.
