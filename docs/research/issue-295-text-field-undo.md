# Issue #295: undo/redo and remaining editing actions for `Text_Field`

Research record, 2026-12-07; implemented the same day (#295, #297). The current
contract is in [the reference](../reference.md).

## Storage policy: lazy per-field history under a shared budget

The first proposal kept history for the focused field only. That loses undo
after a short visit to another control, so it was measured against lazy
per-field history with `benchmarks/text_undo` (macOS arm64, `-o:speed`; live
bytes are the tracking allocator's, history on minus off).

| Workload | Focused only | Per field, 256 KiB budget |
| --- | --- | --- |
| 500 fields, none edited | 0 B | 0 B |
| 20-field form, 40 edits each | 1.5 KB; undo on 1 of 10 revisits | 24 KB; 10 of 10 |
| 500 fields, all edited | 1.5 KB; 1 of 20 | 274 KB; 20 of 20 most recent |
| 20 fields of 160-byte inserts | 18 KB; 1 of 10 | 263 KB; 10 of 10 |

Per field was chosen. Untouched fields cost nothing, a typical edited field
about 1 KB, and the budget bounds the rest. The budget counts what a history
keeps allocated, including the spare capacity of its entry list; only the map
from field to history is outside it. A first version counted live entries and
text, and a list cut short kept its capacity: 200 fields held 3.3 MB under a
64 KiB budget. `runtime/text_history_test.odin` now checks the tracking
allocator over a long session. Per-edit time for small
fields was within run-to-run noise, including 500 histories over budget. For
values near 10 KB, recording added about a tenth to the edit, most of which is
reshaping. These figures belong to the footprint work in #292.

## Model

An entry is a delta, the selection before it, and the length and hash of the
text before and after. It applies only to matching text, so the history is never
a second source of truth. Each description that changes a field's value is
checked as it arrives:

- the value the application held before the edits it is answering refuses them,
  and earlier steps still work;
- any other value is a replacement, and the history is discarded at once. Waiting
  for the next edit to notice would let a restored string bring stale history
  back, and Undo would then rewrite a value the user never typed over;
- an application that rewrites every edit, for example upper-casing, gets no
  undo.

Undo is an ordinary edit delivered as a `Text_Change`. Preedit is never recorded.
Grouping, bounds and keys are as described in the reference. A single edit too
large for the budget leaves no history for that field.

## Pointer selection

Double-click word selection, triple-click line selection and word-granularity
dragging already existed in the runtime; the browser host lacked a click count
(#293).

## Context menu

Implemented in #297 as an ordinary transient context menu that the Runtime
describes, as it does for Select. Items run during the input event that chose
them, which browsers require for clipboard access. Shortcuts are spelled out
(`Cmd+Z`) because the bundled fonts have no Command or Shift symbols. In the
browser, menu Paste uses the asynchronous clipboard read, which can prompt or be
refused; a refusal changes nothing. Physical prompt behavior and non-Chromium
engines remain in #210.
