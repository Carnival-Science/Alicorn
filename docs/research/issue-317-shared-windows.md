# Windows that show the same state (#317)

December 2026, macOS 27 on Apple silicon, Odin dev-2026-12.

**Decision.** When application code runs in one window, the host describes the
application's other windows once. There is nothing to call, register or observe.

## What was wrong

`tests/fixtures/shared_windows` opens two real windows on one counter and clicks in
each while the other sleeps.

| Step | SDL_GPU before | SDL3/WebGPU before | Both now |
| --- | --- | --- | --- |
| Click in the main window | second window stale | second window stale | current |
| Click in the second window | current | main window stale | current |
| Background wake | current | second window stale | current |
| Second window's `on_stop` changes state | current | main window stale | current |
| 50 pointer moves in the second window | 50 descriptions of the main window | 0 | 0 |

The SDL_GPU host told the second window about input before the main window had
handled it, and told the main window about every event. "Input arrived" was the
wrong signal. The right one is "application code ran that may have changed state".

## The rule

A Runtime counts application changes: input delivered to a description, a callback
covered by the update policies, and `invalidate_root` or `invalidate_region` outside
a description. The runtime's own requests, such as a resize, focus or a pressed
pointer, use `invalidate_window` and do not count. After stepping a window the host
calls `application_windows_update` with its windows.

- **It settles.** Describing a window for another's change is not a change. A test
  covers two windows that each ask again after every change.
- **It coalesces.** Several changes in one turn cost each window one description.
- **Applications stay apart.** Only the windows a host passes together are related.

## Three ways to do it

`tests/fixtures/window_updates_benchmark`, `-o:speed`, median. Each window is a
production `Hosted_Runtime` with real text layout. "First" is when the window in use
is ready to draw; the table shows when every window is. Drawing is not included.

One edit, windows with 40 rows (80 texts):

| Windows | Same document: all windows | explicit | by owner | Separate documents: all windows | explicit | by owner |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 99 µs | | | 97 µs | | |
| 2 | 169 µs | 169 µs | 170 µs | 147 µs | 102 µs | 102 µs |
| 4 | 313 µs | 330 µs | 310 µs | 237 µs | 102 µs | 103 µs |
| 8 | 690 µs | 644 µs | 632 µs | 445 µs | 103 µs | 106 µs |

- **First is unchanged** by the policy: 99 µs to 117 µs throughout.
- **Shared state costs about the same however it is updated.** The windows have to
  change.
- **The price is unrelated windows:** about 45 µs each, and no drawing. With 1,000
  rows (2,000 texts, not virtualized) it is about 1.5 ms each.
- **A preference that changes every row** takes 1.7 ms for two 40-row windows and
  46 ms for two 1,000-row windows, again the same for each approach.
- **Hover and idle cost nothing:** no descriptions at any window count.
- **Opening or closing** describes each remaining window once.

Without any update, every shared case was stale after every edit.

Explicit updates saved those 45 µs but bring back the forgotten call. Updating by
owner needs the application to declare which windows share what, and application-wide
state such as a preference or theme still belongs to all of them. Neither is worth it
for the one secondary window the hosts support.

## Scratchpad

Scratchpad's floating document window shares almost everything with its main window.
Eight of its nine calls that updated the other window were removed. The ninth stays:
`set_error` reports failures from places the host does not see, such as input that
nothing handled, and it updates its own window as well.

A new test floats a document, zooms from each window, changes theme, types, saves and
closes, with the stale check on. Without the calls it fails on the previous Alicorn
and passes now. The 324 existing tests pass too. Describing the floating window with
a 400-line document takes about 0.2 ms.

## Limits

- State changed while describing, without using a control, updates only that window.
  Counting it would let two windows that settle by measuring keep each other busy.
- `on_drag`, `on_scroll`, `on_tick` and pointer movement still have to ask. One
  request updates every window.
- The native hosts still open one secondary window. Four and eight windows were
  measured without a host. If that limit is raised, a window that is expensive to
  describe would be the reason to look at owners again.
- A minimized or hidden window is described too.
- GPU time and input latency on a display were not measured. Windows and Linux were
  not run with real windows.
