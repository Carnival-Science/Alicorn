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
| 20-field form, 40 edits each | 1.4 KB; undo on 1 of 10 revisits | 23 KB; 10 of 10 |
| 500 fields, all edited | 1.4 KB; 1 of 20 | 328 KB; 20 of 20 most recent |
| 20 fields of 160-byte inserts | 18 KB; 1 of 10 | 275 KB; 10 of 10 |

Per field was chosen. Untouched fields cost nothing, a typical edited field
about 1 KB, and the budget bounds the rest. The budget counts entry and text
bytes; live memory at the cap was about 1.25 times that. Per-edit time for small
fields was within run-to-run noise, including 500 histories over budget. For
values near 10 KB, recording added about a tenth to the edit, most of which is
reshaping. These figures belong to the footprint work in #292.

## Model

An entry is a delta, the selection before it, and the length and hash of the
text before and after. It applies only to matching text, so the history cannot
disagree with the application and is never a second source of truth:

- an application that rejects a keystroke or an undo leaves text matching an
  earlier point in the list, which becomes current;
- one that replaces the value leaves text matching nothing, and the list is
  discarded;
- one that rewrites every edit, for example upper-casing, gets no undo.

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
