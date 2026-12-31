# Issue #343: a file is dragged from what it is described on

**Recorded:** 2026-12-30
**Decision:** **GO**, experimental: `ui.drag_file` and `ui.can_drag_files`. See the
[reference](../reference.md#dragging-files-out).

**Question.** Can a row, picture or marker say which file it stands for, and leave the
press, the threshold, the native drag and its cleanup to Alicorn?

## What it replaces

Punks kept a candidate row, its path in a fixed buffer, where the press began and a
five-unit threshold in its window-wide pointer handler, and gave up the capture itself
after the drag. Only rows could be dragged. That is one call for each thing now.

## Answers

| Question | Answer |
| --- | --- |
| When does the drag start? | In the pointer event that crosses the threshold. The platform takes the pointer at once and runs its own loop, so it cannot start while the interface is described. The files are therefore part of the description, and are there before the press. |
| What does it return? | How the last drag from here ended, once, like a press: copied, refused, cancelled, unavailable or failed. That it began is not worth telling: nothing is described until it ends. |
| Is "moved" an outcome? | No. The Windows source offers a copy only, so no target may take the original away. |
| Is an outcome reliable? | `.Refused` and `.Cancelled` are as OLE tells them. A target may take a file and say it did not, so nothing should be deleted because of an answer. |
| Several files | Several paths, in one drop. |
| A file that does not exist yet | Make it first. A file promised at the drop needs another transfer format (`CFSTR_FILECONTENTS`), which audio programs often do not take. No consumer asks for it. The Windows source answers `.Failed` for a missing file, since a target would otherwise be given a name with nothing behind it. |
| Beside `ui.drag_source` | One press has one meaning. The nearest source wins; a node with both is dragged inside the window. Turning one into the other at the window's edge has no consumer. |
| Lists that scroll by dragging | Alicorn has none; the scrollbar takes its own press first. |
| Things that are not controls | A panel, heading or picture can be a source. A control inside keeps its press, and positioned content over it hides it. |
| Parts of a canvas | The canvas is the source, for the part named by `target`. A press on another part is the canvas's own. The part is compared when the drag begins, so a file described for another marker is never dragged. |
| Keyboard and assistive technology | Neither can drag. The guide asks for a Copy command beside it. |

Before the platform takes over, Alicorn ends the press as Escape would: capture, pressed
state and activation are cleared, a canvas gets `.Cancel`, and `on_pointer` gets a cancel
event. So the outcome cannot leave anything held.

## Evidence

- Threshold, press, every outcome, Escape, and a source that is removed, disabled or loses
  its file during the press: `runtime/file_drag_test.odin`.
- A canvas part: `test_canvas_target_offers_a_file_and_the_ground_still_drags`.
- A whole program, in a region that is reused, and on a host that cannot drag:
  `testui/file_drag_test.odin`.
- What a Windows target receives, and how OLE's answers are read:
  `host/sdl3/file_drag/file_drag_windows_test.odin`.

Real drags on 2026-12-30 (Windows 10 build 19045, Punks on WebGPU/D3D12, mouse input sent
by a tool): a row and the name in the deck, each dropped on the window of a second Punks
process, which opened the right file. The row was not chosen, and the next click worked.

At first a drag from a window that was not active came to nothing: SDL drops the press that
activates a window. That is the usual case, since the target program is the active one. The
hosts now set `SDL_HINT_MOUSE_FOCUS_CLICKTHROUGH` except on macOS, and the same drag then
worked. No automated test covers this; it needs a real pointer and two windows. Linux was
not tried.

Reading the code after that test showed that Punks offers canonical paths
(`\\?\C:\...`). Punks opens those, but not every program does, so the Windows source now
offers the ordinary form. No target was seen to refuse one.

**Not tried:** Explorer and an audio program. To try Explorer, run example 16 with
`--file-drag-demo` and drag its button there; it prints how the drag ended. Escape during a
real drag is only tested through the OLE interfaces.

## Before this is stable

A second application, and a native source on macOS or Linux, which may change what the
outcomes mean.
