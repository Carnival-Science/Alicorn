# Runtime state read while describing

Question: can an application observe the previous frame's interaction state
(focus, geometry, scroll) while it describes itself, and is there a small
framework fix?

Measured 2026-12-23 on `c9473d7` with Odin on Windows.

## Decision

Yes, it can. Two different things go wrong.

- **Focus: GO, a small fix.** A read of the focused node is current when made,
  but the same frame can then move focus. If an application has read focus while
  describing and the Runtime moves it, the Runtime now asks for one more
  description, at most two in a row
  ([`described_focus.odin`](../../runtime/described_focus.odin)).
- **Geometry: NO-GO for an automatic fix.** Geometry reads answer from the last
  layout. Applications that need the new layout should decide after it.

The focus fix does **not** change the Scratchpad stale counts. Its one remaining
finding is geometry, and its focus finding was already fixed by modal focus
ownership. The fix covers cases Scratchpad's experiment does not reach: a focus
owner that is removed or disabled, a context menu that opens or closes, and arrow
keys inside a menu. Without it, the fixtures for those cases fail.

Reopen geometry if a second application needs it, or if it cannot decide after
layout.

## Causes of the Scratchpad findings

Each comes from describing a settled Scratchpad a second time
([stale check](../application-mutation-diagnostics.md#stale-description-check)).

| Finding | Seen after | Cause | State |
| --- | --- | --- | --- |
| "Editor focused" status text | a wake that opens a document, select all then Down, duplicate line | Geometry. The cue shows when the caret is off screen. The application treats "caret geometry not valid" as off screen, and the caret's row is new, so it has not been laid out. Layout then puts it on screen and nothing describes again. | Open, in Scratchpad |
| Caret row (`text_interaction_show_caret`, `visual_row_text_node`) | an overlay opening over the editor, a document closing | Focus. The row is described while the editor has focus; reconciliation then moves focus off it. | Gone since modal focus ownership (`8dcb332`), which describes again |

One line in Scratchpad removes the first: answer "not off screen" when the
caret geometry is not valid. The cost is that a caret that really is off screen
shows its cue one description late.

## Public reads while describing

"Current" means the value at the moment of the call.

| Read | Answers from | Can change later in the same frame | Corrected |
| --- | --- | --- | --- |
| `focused_node`, `Node_Info.focused`, `Text_Field_Interaction.focused` | current | Yes: focus owner removed, hidden or disabled; modal overlay; context menu | Yes |
| `captured_node`, `pointer_capture_owner` | current | Yes, if the node is removed or disabled | No |
| `semantic_focus_state` | current | Yes, if the owner is removed | No |
| `text_field_value` | current | No | — |
| `viewport_bounds`, `display_scale` | current, from the host | No | — |
| `scroll_region_state`, `scroll_region_offset` | offsets current; sizes from the last layout | Yes, at layout | No |
| `node_info` bounds and scroll metrics, `split_state`, `adaptive_selection_state` | the last layout | Yes, at layout | No |
| `text_node_caret_geometry`, `text_field_caret_geometry`, line geometry and hit tests | the last layout; not valid for a new node | Yes, at layout | No |

A reused region does not run its body, so anything its body reads must be in its
revision. A correction does not change that.

Only reads made between `begin_frame` and `end_frame` count. A focus value that a
callback copies into application state is the application's to invalidate.

## Options

| Option | Covers | Cost | Outcome |
| --- | --- | --- | --- |
| **A. General read log.** Note every focus and geometry read with its answer; describe again if an answer changed. | Both findings, with no application change when geometry reads are on | 238 lines plus a hook in each query and in regions; a capped log per description. With geometry on, 24–32 extra descriptions in a run of about 1,000; with focus only, 1–2, and the "Editor focused" finding stays. | NO-GO |
| **B. Focus only.** One flag and the focus owner at the start of the description. | Focus moved by the Runtime | 61 lines; 1–2 extra descriptions per Scratchpad run; none for an application that never reads focus | **GO** |
| Presentation keyed on focus in the Runtime, like `.Owner_Focus_Visible` visual parts | Appearance that only depends on focus | No extra description. A new API for each kind of thing shown; not text content or geometry. Not built. | Not pursued |
| Documentation only | Nothing by itself | None at run time; removed and disabled owners and menus stay stale | NO-GO |

A was measured earlier on a base without this record's final code; it is kept on
the local branch `research-described-reads-log`.

## Geometry reads

Do not build what you show from geometry that the same description may be
replacing.

- Treat "not valid yet" as unknown, not as an answer.
- Where the screen depends on the new layout, read it in `ui.after_frame`, which
  runs after layout, keep the answer in application state, and invalidate only
  when it changes.

A moving caret changes geometry on most keystrokes, so an automatic rule would
describe a text editor twice for much of its typing.

## Measurements

Scratchpad's experiment harness in TestUI, automatic update policies, stale check
on, two crawls, two runs each. "App fix" is the one line above. Run-to-run event
counts differ because worker wakes coalesce differently.

| Build | Crawl A stale / descriptions | Crawl B stale / descriptions |
| --- | --- | --- |
| Before (`c9473d7`) | 4 / 1069, 5 / 1119 | 2 / 1248, 2 / 1275 |
| With B | 4 / 1077, 5 / 1089 | 2 / 1247, 2 / 1258 |
| With B and the app fix | 0 / 1076, 0 / 1094 | 0 / 1266, 0 / 1288 |
| App fix without B (one run) | 0 / 1054 | 0 / 1214 |
| Before modal focus ownership (one run) | 6 / 1110 | 3 / 1308 |

B made one correction in each crawl A run and two in each crawl B run. It never
reached its limit. Every remaining finding with B was the "Editor focused" text;
the last row also shows the caret row.

The fixtures are in [`testui`](../../testui/described_focus_test.odin) and
[`runtime`](../../runtime/described_focus_test.odin). With B disabled, five of the
`testui` cases fail.

## Not tested

- A real window: everything here ran in TestUI or unit tests. The browser build
  was compiled, not run.
- macOS and Linux, secondary windows, and focus moved by an adaptive region.
- The `ui.after_frame` advice for geometry, in Scratchpad.
- B without modal focus ownership, against the caret row.
